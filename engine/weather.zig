//! The island calendar from scripts/season.gd and weather spells from
//! scripts/events.gd. Rebuild just this year's forecast from a separate
//! random stream so pause, seek and reload need no saved weather state.
const std = @import("std");
const park = @import("park");
const HZ = @import("clock.zig").HZ;
const days = 24;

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

fn swing(day: f64) f64 {
    return @sin(day * (2 * std.math.pi / @as(f64, days)));
}

const Rain = struct {
    kind: Kind,
    peak: f64,
    stop: f64,

    fn roll(rng: *park.rng.Rng, start: f64, day: f64) Rain {
        const r = rng.float();
        const duration = rng.range(40, 70);
        if (r < 0.5) return .{ .kind = .shower, .peak = rng.range(0.30, 0.45), .stop = start + duration };
        if (r >= 0.87 and start + 1.5 * duration <= 12 * day) {
            return .{ .kind = .severe, .peak = rng.range(0.90, 1.00), .stop = start + 1.5 * duration };
        }
        return .{ .kind = .storm, .peak = rng.range(0.60, 0.80), .stop = start + duration };
    }
};

pub fn at(seed: u64, tick: u64, alpha: f64, day_ticks: u64) State {
    const year_ticks = day_ticks * days;
    const day = @as(f64, @floatFromInt(day_ticks)) / HZ;
    const now = (@as(f64, @floatFromInt(tick % year_ticks)) + alpha) / HZ;
    const date = tick % year_ticks / day_ticks;
    const season = swing(now / day);
    var state = State{
        .wet = date < 12,
        .day = @intCast(date % 12 + 1),
        .rate = @floatCast(1 + 0.6 * season),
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
            const allowed = start >= day and rain_day < days - 1 and rain_day - last_rain_day > 2;
            if (allowed and rng.float() < 0.3 * (1 + 0.6 * swing(start / day))) {
                const rain = Rain.roll(&rng, end, day);
                if (rain.stop + 18 <= days * day) {
                    last_rain_day = rain_day;
                    if (now < end) {
                        if (rain.kind != .shower and end - now < 25) state.warning = rain.kind;
                    } else if (now < rain.stop) {
                        state.kind = rain.kind;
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
        cloudy = rng.float() < 0.65 + 0.2 * swing(clear / day);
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
