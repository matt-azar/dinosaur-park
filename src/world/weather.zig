//! The island calendar from scripts/season.gd and weather spells from
//! scripts/events.gd. Rebuild just this year's forecast from a separate
//! random stream so pause, seek and reload need no saved weather state.
const std = @import("std");
const rules = @import("content").rules;
const park = @import("park");
const HZ = @import("../integration/clock.zig").HZ;
pub const days: comptime_int = @intFromFloat(rules.days);
const half = @divExact(days, 2);

pub const Kind = enum {
    clear,
    cloudy,
    shower,
    storm,
    severe,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .clear => "Clear",
            .cloudy => "Cloudy",
            .shower => "Shower",
            .storm => "Storm",
            .severe => "Severe storm",
        };
    }
};

pub const State = struct {
    wet: bool,
    day: u8, // 1..12 within the season
    rate: f32,
    dryness: f32,
    kind: Kind = .clear,
    warning: ?Kind = null,
    cloud: f32 = 0,
    rain: f32 = 0,

    // Events.is_stormy uses the eased intensity. Severity remains the
    // storm's original peak even while the clouds are clearing.
    severe: bool = false,
    rain_start: u64 = 0,

    pub fn stormy(self: State) bool {
        return self.rain > 0.5;
    }

    pub fn arrivalFactor(self: State) f64 {
        if (!self.stormy()) return 1;
        return if (self.severe) 0.30 else 0.55;
    }

    pub fn season(self: State) []const u8 {
        return if (self.wet) "Wet" else "Dry";
    }
};

/// The time of year, 1 at the height of the rains and -1 of the dry season.
pub fn swing(day: f64) f64 {
    return @sin(day * (2 * std.math.pi / @as(f64, days)));
}

/// Season.rate, for leaves, fruit, trees and fish (`Pasture.clock`). Keep old timestamps
/// meaningful by adding growth to the existing clock, including after load.
pub fn growthRate(tick: u64, day_ticks: u64) f64 {
    const date = @as(f64, @floatFromInt(tick % (days * day_ticks))) / @as(f64, @floatFromInt(day_ticks));
    return 1 + rules.swing * swing(date);
}

/// Whether a day falls in the rainy season, the first half of the year. Grass
/// grows only then.
pub fn rainy(tick: u64, day_ticks: u64) bool {
    return tick % (days * day_ticks) < half * day_ticks;
}

const Rain = struct {
    kind: Kind,
    peak: f64,
    stop: f64,

    fn roll(rng: *park.rng.Rng, start: f64, day: f64) Rain {
        const r = rng.float();
        const duration = rng.range(40, 70);
        const peak = if (r < 0.5) rng.range(0.30, 0.45) else if (r >= 0.87 and start + 1.5 * duration <= half * day)
            rng.range(0.90, 1.00)
        else
            rng.range(0.60, 0.80);
        const kind: Kind = if (peak < rules.shower_max) .shower else if (peak >= rules.severe_min) .severe else .storm;
        return .{ .kind = kind, .peak = peak, .stop = start + if (kind == .severe) 1.5 * duration else duration };
    }
};

pub fn at(seed: u64, tick: u64, alpha: f64, day_ticks: u64) State {
    return calendar(seed, tick, alpha, day_ticks, day_ticks);
}

// Events.sim_tick continues to run at night, while Game.day_time and
// Season.rate hold at dusk. Rain, lightning and clearing all use elapsed
// seconds. Only the seasonal curve should stay fixed until dawn.
pub fn reserveAt(s: *const @import("../game/simulation/simulation.zig").Simulation, tick: u64) State {
    const day = @import("../game/survival/reserve.zig").dayTicks(s);
    const light = @import("../game/economy/economy.zig").dayTicks(s.catalog.?.data());
    return calendar(s.input.seed, tick, 0, day, light);
}

fn seasonal(seconds: f64, day: f64, light: f64) f64 {
    if (day == light) return swing(seconds / day);
    const whole = @floor(seconds / day);
    const elapsed = @min(seconds - whole * day, light - @import("../integration/clock.zig").TICK);
    return swing(whole + elapsed / light);
}

fn calendar(seed: u64, tick: u64, alpha: f64, day_ticks: u64, light_ticks: u64) State {
    const light = @as(f64, @floatFromInt(light_ticks)) / HZ;
    const year_ticks = day_ticks * days;
    const day = @as(f64, @floatFromInt(day_ticks)) / HZ;
    const now = (@as(f64, @floatFromInt(tick % year_ticks)) + alpha) / HZ;
    const date = tick % year_ticks / day_ticks;
    const season = seasonal(now, day, light);
    var state = State{
        .wet = date < half,
        .day = @intCast(date % half + 1),
        .rate = @floatCast(1 + rules.swing * season),
        .dryness = @floatCast(@max(0, -season)),
    };
    var rng = park.rng.at(seed, tick / year_ticks, 0, 0x77656174686572);
    var end = rng.range(220, 380);
    var cloudy = true;
    var last_cloud: f64 = -10;
    var last_rain_day: f64 = -100;
    while (now >= end) {
        if (cloudy) {
            const start = end;
            end += rng.range(60, 140);
            const rain_day = @floor(end / day);
            // Reserve a fair day at either end of the year so the gap
            // between storms also holds across independent forecasts.
            const allowed = start >= (rules.first_storm_day - 1) * day and rain_day < days - 1 and
                rain_day - last_rain_day > rules.storm_gap_days;
            if (allowed and rng.float() < rules.storm_chance * (1 + rules.swing * seasonal(start, day, light))) {
                const rain = Rain.roll(&rng, end, day);
                if (rain.stop + 18 <= days * day) {
                    last_rain_day = rain_day;
                    if (now < end) {
                        if (rain.kind != .shower and end - now < 25) state.warning = rain.kind;
                    } else if (now < rain.stop) {
                        state.kind = rain.kind;
                        state.rain_start = tick - tick % year_ticks + @as(u64, @intFromFloat(@ceil(end * HZ)));
                        state.severe = rain.kind == .severe;
                        state.cloud = 1;
                        state.rain = @floatCast(@min(rain.peak, (now - end) / 8));
                        return state;
                    } else {
                        state.rain = @floatCast(@max(0, rain.peak - (now - rain.stop) / 8));
                        state.severe = state.stormy() and rain.kind == .severe;
                        end = rain.stop + rng.range(60, 140);
                    }
                }
            }
            if (now < end) {
                state.kind = .cloudy;
                state.cloud = @floatCast(@min(1, (now - start) / 10, (days * day - now) / 10));
                return state;
            }
            last_cloud = end;
        }
        const clear = end;
        end += rng.range(160, 400);
        cloudy = rng.float() < rules.cloudy_chance + rules.cloudy_swing * seasonal(clear, day, light);
    }
    state.cloud = @floatCast(@min(@max(0, 1 - (now - last_cloud) / 10), (days * day - now) / 10));
    return state;
}

test "a 24-day year peaks at the middle of each half" {
    const t = std.testing;
    const day = 480 * HZ;
    const wet = at(12345, 6 * day, 0, day);
    const dry = at(12345, 18 * day, 0, day);
    try t.expect(wet.wet and !dry.wet);
    try t.expectEqual(7, dry.day);
    try t.expectEqual(1.6, wet.rate);
    try t.expectEqual(0.4, dry.rate);
    try t.expectEqual(1, dry.dryness);
    try t.expectEqual(at(12345, 0, 0, day), at(12345, 24 * day, 0, day));
}

test "storm warning precedes steady rain and a cloudy recovery" {
    const t = std.testing;
    const day = 480 * HZ;
    const warning = at(12345, 2020 * HZ, 0, day);
    try t.expectEqual(.cloudy, warning.kind);
    try t.expectEqual(.storm, warning.warning.?);
    try t.expectEqual(0, warning.rain);
    const rain = at(12345, 2040 * HZ, 0, day);
    try t.expectEqual(.storm, rain.kind);
    try t.expect(rain.rain > 0.5);
    const after = at(12345, 2114 * HZ, 0, day);
    try t.expectEqual(.cloudy, after.kind);
    try t.expectEqual(0, after.rain);
}

// Events.sim_tick. Reconstruct the short sequence for this storm from its
// start tick, so saving during rain cannot repeat a warning or a strike.
fn bolt(seed: u64, now: u64, state: State) bool {
    if (state.rain <= 0.55 or (state.kind != .storm and state.kind != .severe)) return false;
    const elapsed = now - state.rain_start;
    var next: u64 = @intFromFloat(@ceil((0.55 * 8 + 6) * HZ));
    if (elapsed < next) return false;
    var rng = park.rng.at(seed, state.rain_start, 0, 0x626f6c74);
    const scale: f64 = if (state.severe) 0.6 else 1.6;
    while (next < elapsed) next += @intFromFloat(@ceil(rng.range(5, 11) * scale * HZ));
    return next == elapsed;
}

pub fn advance(s: *@import("../game/simulation/simulation.zig").Simulation) !void {
    const now = s.time.tick;
    const seed = s.input.seed;
    const forecast = @import("../game/missions/scenario.zig").forecast;
    const reserve = s.isReserve();
    const previous = s.forecast orelse if (reserve) reserveAt(s, now - 1) else forecast(s, now - 1, 0);
    const state = if (reserve) reserveAt(s, now) else forecast(s, now, 0);
    s.forecast = state;
    if (previous.wet != state.wet)
        s.events.emit(.{ .tick = now, .kind = .season, .detail = state.season(), .value = if (s.hasLakes()) 2 else @intFromBool(reserve) });
    if (state.warning) |kind| {
        if (previous.warning != kind)
            s.events.emit(.{ .tick = now, .kind = .storm_warning, .detail = @tagName(kind), .history_only = reserve });
    }
    if (previous.kind != state.kind) {
        if (state.kind == .shower)
            s.events.emit(.{ .tick = now, .kind = .rain_shower, .history_only = true });
        if (state.kind == .storm or state.kind == .severe)
            s.events.emit(.{ .tick = now, .kind = .storm_started, .detail = @tagName(state.kind) });
        if (previous.kind == .storm or previous.kind == .severe)
            s.events.emit(.{ .tick = now, .kind = .storm_passed, .detail = @tagName(previous.kind) });
    }
    if (!bolt(seed, now, state)) return;
    s.events.emit(.{ .tick = now, .kind = .lightning, .detail = @tagName(state.kind), .history_only = true });
    // Use the fresh spatial index and common routing budget in the herd turn.
    if (s.population) |*pop| pop.herd.ecology.lightning = true;
    var rng = park.rng.at(seed, state.rain_start, now, 0x66656e6365);
    const chance: f64 = if (state.severe) 0.5 else 0.25;
    if (rng.float() <= chance) {
        const scale: f64 = if (state.severe) 1.3 else 0.8;
        const damage: f32 = @floatCast(rng.range(120, 260) * scale);
        try @import("edit.zig").strike(s, &rng, damage);
    }
}

test "reserve rain crosses sunset and the same lightning returns from a night checkpoint" {
    const t = std.testing;
    const sim = @import("../game/simulation/simulation.zig");
    const Capture = @import("../saves/format.zig").Capture;
    const reserve = @import("../game/survival/reserve.zig");
    const books = @import("../game/economy/economy.zig");
    defer park.world.shutdown();
    var data = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer data.deinit();
    const island = try @import("island.zig").createMode(t.allocator, &data, 63, 128, .reserve);
    defer t.allocator.free(island.bytes);
    var s = try sim.Simulation.init(try Capture.parse(island.bytes), t.allocator);
    var initialized = true;
    defer if (initialized) s.deinit();
    const light = books.dayTicks(s.catalog.?.data());
    // The seventh evening on this island has a storm still passing at dusk.
    const dusk = 6 * reserve.dayTicks(&s) + light;
    s.time.tick = dusk - 1;
    park.world.get().tick = s.time.tick;
    s.economy = books.Economy.init(s.catalog.?.data(), s.time.tick);
    const before = reserve.season(&s);
    try t.expect(before.stormy());
    try s.step();
    try t.expectEqual(before.rain_start, s.forecast.?.rain_start);
    try t.expectEqual(before.rate, s.forecast.?.rate);
    const saved = try s.checkpoint(t.allocator);
    defer t.allocator.free(saved);
    var strikes: [16]u64 = @splat(0);
    var digest: [32]u8 = undefined;
    for (0..2) |pass| {
        s.events.clear();
        var bolts: [16]u64 = @splat(0);
        var count: usize = 0;
        while (s.time.tick < dusk + 60 * HZ) {
            try s.step();
            try t.expectEqual(reserve.season(&s), s.forecast.?);
            while (s.events.pop()) |e| {
                if (e.kind != .lightning) continue;
                try t.expect(s.forecast.?.stormy() and count < bolts.len);
                bolts[count] = e.tick;
                count += 1;
            }
        }
        try t.expect(count > 0);
        try t.expectEqual(0, s.forecast.?.rain);
        try t.expectEqual(before.rate, s.forecast.?.rate);
        if (pass == 1) {
            try t.expectEqual(strikes, bolts);
            try t.expectEqual(digest, try s.digest(t.allocator));
            break;
        }
        strikes = bolts;
        digest = try s.digest(t.allocator);
        s.deinit();
        initialized = false;
        park.world.reset();
        const capture = try Capture.parse(saved);
        try sim.loadMap(capture, t.allocator);
        s = try sim.Simulation.init(capture, t.allocator);
        initialized = true;
    }
}
