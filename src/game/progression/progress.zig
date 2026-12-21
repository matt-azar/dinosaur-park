//! Saved game rules and one-time objectives. The same progress values feed
//! the management screens, the CLI and the decision to issue each reward.
const flags = @import("../simulation/saved_flags.zig");
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Data = @import("../../integration/catalog.zig").Data;
const Writer = std.Io.Writer;
const HZ = @import("../../integration/clock.zig").HZ;
const Line = @import("../economy/finance.zig").Line;

pub const Mode = enum { park, sandbox, reserve, survival, mission };
pub const Goal = enum { open, first_dino, guests30, guests100, expedition, tech1, species3, species6, species_all, rating3, rating45, profit5k };
const mask = flags.mask(Goal, u16);

pub const State = struct {
    mode: Mode = .sandbox,
    completed: u16 = 0,
    // Achievements this park can never earn, as bits of achievements.Id.
    // The title's example parks start with every award they already meet.
    waived: ?u32 = null,

    pub fn restore(a: std.mem.Allocator, bytes: []const u8, research: bool) !State {
        if (bytes.len == 0) return .{ .mode = if (research) .park else .sandbox };
        if (bytes.len > 4096) return error.InvalidProgress;
        const parsed = try std.json.parseFromSlice(State, a, bytes, .{});
        defer parsed.deinit();
        const result = parsed.value;
        if (result.completed > mask or (result.mode != .park and result.completed != 0) or
            (result.mode == .park) != research) return error.InvalidProgress;
        if ((result.waived orelse 0) >> @intCast(@import("achievements.zig").catalog.len) != 0) return error.InvalidProgress;
        return result;
    }

    pub fn write(self: State, out: *Writer) !void {
        if (self.mode == .sandbox and self.completed == 0 and self.waived == null) return;
        try std.json.Stringify.value(self, .{ .emit_null_optional_fields = false }, out);
    }

    pub fn done(self: State, goal: Goal) bool {
        return self.completed & bit(goal) != 0;
    }

    pub fn next(self: State, data: *const Data) ?usize {
        if (self.mode != .park) return null;
        for (data.objectives, 0..) |row, i| {
            const goal = std.meta.stringToEnum(Goal, row.id) orelse continue;
            if (!self.done(goal)) return i;
        }
        return null;
    }
};

fn bit(g: Goal) u16 {
    return @as(u16, 1) << @backingInt(g);
}

pub const Measure = struct {
    value: f64,
    target: f64 = 1,
    unit: []const u8 = "",
    raters_missing: u16 = 0,

    pub fn met(m: Measure) bool {
        return m.value >= m.target and m.raters_missing == 0;
    }
};

// A finished entrance establishes the park in both the objective list and
// the player's awards. Closing admissions temporarily doesn't undo it.
pub fn hasEntrance(s: *const Simulation) bool {
    return s.buildings.count(s.catalog.?.data(), .entrance, s.time.tick) > 0;
}

pub const Report = struct {
    alive: u32 = 0,
    species: u16 = 0,
    developed: bool = false,

    pub fn collect(s: *const Simulation) Report {
        var report = Report{};
        const herd = &s.population.?.herd;
        var seen: std.StaticBitSet(256) = .empty;
        for (herd.kernel.d_live, 0..) |live, i| {
            if (live == 0 or herd.kernel.dinoRow(i).has(park.spatial.DEAD | park.spatial.GONE)) continue;
            report.alive += 1;
            if (!@import("../visitors/exhibits.zig").onDisplay(s, i)) continue;
            seen.set(herd.plans[i].wild.species);
        }
        report.species = @intCast(seen.count());
        if (s.research) |*r| report.developed = std.mem.indexOfScalar(bool, r.r.unlocked, true) != null;
        return report;
    }

    pub fn measure(self: Report, s: *const Simulation, g: Goal) Measure {
        const data = s.catalog.?.data();
        return switch (g) {
            .open => .{ .value = if (hasEntrance(s)) 1 else 0 },
            .first_dino => .{ .value = @floatFromInt(self.alive) },
            .guests30, .guests100 => .{ .value = @floatFromInt(s.visits.count()), .target = if (g == .guests30) 30 else 100, .unit = "guests" },
            .expedition => .{ .value = if (s.research) |*r| @floatFromInt(r.r.completed) else 0 },
            .tech1 => .{ .value = if (self.developed) 1 else 0 },
            .species3, .species6, .species_all => .{
                .value = @floatFromInt(self.species),
                .target = if (g == .species3) 3 else if (g == .species6) 6 else @floatFromInt(data.species.len),
                .unit = "species",
            },
            .rating3, .rating45 => .{
                .value = 5 * (s.visits.rating() orelse 0),
                .target = if (g == .rating3) 3 else 4.5,
                .unit = "stars",
                .raters_missing = @as(u16, if (g == .rating3) 20 else 40) -| s.visits.stats.recent_count,
            },
            .profit5k => .{ .value = @floatFromInt(@max(0, s.economy.?.lastProfit())), .target = 10000, .unit = "profit" },
        };
    }
};

pub fn advance(s: *Simulation) !void {
    if (s.progress.mode != .park or s.time.tick % (HZ * 2) != 0 or s.progress.completed == mask) return;
    const report = Report.collect(s);
    for (s.catalog.?.data().objectives) |o| {
        const g = std.meta.stringToEnum(Goal, o.id) orelse continue;
        if (s.progress.done(g) or !report.measure(s, g).met()) continue;
        // The first entrance already announces the opening. A zero-dollar
        // objective still counts toward the full set without a second alert.
        if (o.reward == 0) {
            s.progress.completed |= bit(g);
            continue;
        }
        const line = Line{ .category = .rewards, .amount = o.reward };
        try s.economy.?.check(line);
        s.progress.completed |= bit(g);
        s.economy.?.record(line, &s.events, s.time.tick, 0);
        s.events.emit(.{ .tick = s.time.tick, .kind = .objective, .value = o.reward, .detail = o.id });
    }
}

pub fn inspect(s: *const Simulation, w: *Writer) !void {
    if (s.catalog == null) return error.GeneratedParkRequired;
    const report = Report.collect(s);
    try w.print("GOALS mode={s} completed={d} living={d} species={d}\n", .{ @tagName(s.progress.mode), @popCount(s.progress.completed), report.alive, report.species });
    if (s.progress.mode != .park) return;
    for (s.catalog.?.data().objectives) |o| {
        const goal = std.meta.stringToEnum(Goal, o.id) orelse continue;
        const row = report.measure(s, goal);
        try w.print("GOAL id={s} done={} reward={d} value={d:.2} target={d:.2} raters_missing={d}\n", .{ o.id, s.progress.done(goal), o.reward, row.value, row.target, row.raters_missing });
    }
}

test "saved Goal ordinals" {
    try flags.expectOrder(Goal, "open first_dino guests30 guests100 expedition tech1 species3 species6 species_all" ++
        " rating3 rating45 profit5k");
}

test "research-story all twelve objective boundaries and one-time awards" {
    const t = std.testing;
    var p = try @import("../research/program_test.zig").Park.init();
    defer p.deinit();
    const s = &p.sim;
    var report = Report{};
    const goals = std.enums.values(Goal);
    var all: u16 = 0;
    for (goals) |g| {
        const initial = report.measure(s, g);
        switch (g) {
            .open => {},
            .first_dino => report.alive = 0,
            .guests30, .guests100 => s.visits.stats.admissions = @as(u32, @intFromFloat(initial.target)) - 1,
            .expedition => s.research.?.r.completed = 0,
            .tech1 => report.developed = false,
            .species3, .species6, .species_all => report.species = @as(u16, @intFromFloat(initial.target)) - 1,
            .rating3, .rating45 => {
                s.visits.stats.recent_count = if (g == .rating3) 20 else 40;
                s.visits.stats.recent_rating = (initial.target - 0.01) / 5;
                try t.expect(!report.measure(s, g).met());
                s.visits.stats.recent_rating = initial.target / 5;
                s.visits.stats.recent_count -= 1;
            },
            .profit5k => {
                s.economy.?.day = 2;
                s.economy.?.history.append(.{ .day = 1, .cash = 250000, .debt = 0, .fee = 300, .peak = 0, .totals = .{} });
                s.economy.?.history.entries[0].totals.record(.{ .category = .tickets, .amount = 9999 });
            },
        }
        try t.expect(!report.measure(s, g).met());
        switch (g) {
            .open => try p.place("entrance"),
            .first_dino => report.alive += 1,
            .guests30, .guests100 => s.visits.stats.admissions += 1,
            .expedition => s.research.?.r.completed += 1,
            .tech1 => report.developed = true,
            .species3, .species6, .species_all => report.species += 1,
            .rating3, .rating45 => s.visits.stats.recent_count += 1,
            .profit5k => s.economy.?.history.entries[0].totals.record(.{ .category = .tickets, .amount = 1 }),
        }
        try t.expect(report.measure(s, g).met());
        all |= bit(g);
    }
    try t.expectEqual(mask, all);
    s.research.?.r.unlocked[0] = true;
    s.time.tick += (2 * HZ) - s.time.tick % (2 * HZ);
    const cash = s.economy.?.cash;
    try advance(s);
    var count: u8 = 0;
    var sum: i64 = 0;
    while (s.events.pop()) |e| if (e.kind == .objective) {
        try t.expect(e.value > 0);
        count += 1;
        sum += e.value;
    };
    try t.expectEqual(7, count);
    try t.expect(s.progress.done(.open));
    try t.expectEqual(cash + sum, s.economy.?.cash);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try s.progress.write(&saved.writer);
    s.progress = try State.restore(t.allocator, saved.written(), true);
    s.time.tick += 2 * HZ;
    try advance(s);
    try t.expectEqual(count + 1, @popCount(s.progress.completed));
    try t.expectEqual(cash + sum, s.economy.?.cash);
    try t.expect(s.events.pop() == null);
}
