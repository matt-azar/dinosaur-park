//! Mission and exercise outcomes at the same input boundaries as 0.3.1.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const scenario = @import("../game/missions/scenario.zig");
const exercise = @import("../game/missions/exercise.zig");
const mission = @import("../game/missions/mission.zig");
const trial = @import("../game/missions/scenario_test.zig");
const Fixture = trial.Fixture;
const HZ = @import("../integration/clock.zig").HZ;

test "win-retry fixed Red Ink budget rejects new loans before and after a save" {
    var game = try Fixture.init(.turnaround, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    try t.expectEqual(9000, s.economy.?.cash);
    try t.expectEqual(630, s.economy.?.prices.fee);
    // The last family enters together, even when this exceeds the target.
    const families = s.visits.parties.items;
    try t.expect(s.visits.count() >= 12 and s.visits.count() - families[families.len - 1].size < 12);
    try t.expectEqual(0, s.economy.?.today.get(.tickets));
    try t.expectError(error.FixedExerciseBudget, s.submit(.{ .borrow = 10_000 }));
    try t.expectEqual(0, s.economy.?.debt);
    try t.expectEqual(9000, s.economy.?.cash);
    var panel = @import("../ui/management/finance.zig").Panel{};
    try t.expectError(error.FixedExerciseBudget, panel.submit(s, .borrow));
    try game.restart();
    try t.expectError(error.FixedExerciseBudget, s.submit(.{ .borrow = 10_000 }));
    s.economy.?.cash = -25_000;
    try exercise.evaluate(s);
    try t.expectEqual(.running, s.scenario.status);
    s.economy.?.cash -= 1;
    try exercise.evaluate(s);
    try t.expectEqual(.lost, s.scenario.status);
    try t.expectEqual(.debt, s.scenario.reason);
}

test "win-retry Jessica identifies the lethal shot, the actual hunter or a failed health need" {
    const damage = @import("../game/dinosaurs/dino_damage.zig");
    for ([_]enum { shot, hunter, thirst }{ .shot, .hunter, .thirst }) |cause| {
        var game = try Fixture.init(.stray, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        try s.step();
        const i = s.scenario.subject.?.index;
        const herd = &s.population.?.herd;
        const d = herd.kernel.dinoRow(i);
        const predator = mission.hunters(s).nearest.?.index;
        const species = s.catalog.?.data().species[herd.plans[predator].wild.species].name;
        var expected_buf: [200]u8 = undefined;
        const expected: []const u8 = switch (cause) {
            .shot => blk: {
                try trial.placeForShot(s, i);
                d.health = 0.01;
                try s.submit(.{ .survival = .{ .fire = .sights } });
                try s.step();
                break :blk "You shot Jessica.";
            },
            .hunter => blk: {
                try t.expect(damage.hurt(herd, i, 1e9, predator));
                try mission.step(s);
                break :blk try std.fmt.bufPrint(&expected_buf, "Jessica is dead (killed by {s} #{d:.0}).", .{ species, herd.kernel.dinoRow(predator).number });
            },
            .thirst => blk: {
                d.thirst = 1;
                try t.expect(damage.hurt(herd, i, 1e9, null));
                try mission.step(s);
                break :blk "Jessica is dead (dehydration).";
            },
        };
        try t.expectEqual(.lost, s.scenario.status);
        var buf: [220]u8 = undefined;
        try t.expectEqualStrings(expected, scenario.line(s, &buf));
        const frozen = s.time.tick;
        try s.step();
        try t.expectEqual(frozen, s.time.tick);
        try t.expectEqualStrings(expected, scenario.line(s, &buf));
    }
}

test "win-retry the last daily close counts $5000 in operations and excludes one-time sales" {
    for ([_]u32{ 4999, 5000 }) |margin| {
        var game = try Fixture.init(.turnaround, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        var totals = @import("../game/economy/finance.zig").Totals{};
        totals.record(.{ .category = .tickets, .amount = margin + 1200 });
        totals.record(.{ .category = .upkeep, .amount = 1200 });
        totals.record(.{ .category = .sales, .amount = 20000 });
        const book = &s.economy.?;
        book.history.append(.{ .day = 3, .cash = 10000, .debt = 0, .fee = 300, .peak = 13, .totals = totals });
        book.day = 4;
        try t.expectEqual(margin, exercise.progress(s).profit);
        try exercise.evaluate(s);
        try t.expectEqual(if (margin == 5000) scenario.Status.won else .lost, s.scenario.status);
        try t.expectEqual(if (margin == 5000) scenario.Reason.none else .time, s.scenario.reason);
        const count = s.events.log.total;
        for (0..HZ) |_| try s.step();
        var outcomes: u8 = 0;
        while (s.events.pop()) |ev| {
            if (ev.kind == .scenario_lost or ev.kind == .scenario_won) outcomes += 1;
        }
        try t.expectEqual(1, outcomes);
        try t.expect(s.events.log.total >= count);
    }
}

test "win-retry every loss threshold is strict for debt and inclusive for casualties" {
    for (scenario.list) |level| {
        if (level.id.mission()) continue;
        const st = scenario.State{ .id = level.id };
        var progress = std.mem.zeroes(exercise.Progress);
        const loss = st.criteria(true);
        for (loss.items()) |goal| switch (goal.kind) {
            .debt => {
                progress.cash = -@as(i64, goal.amount);
                try t.expect(!progress.meets(&st, goal));
                progress.cash -= 1;
                try t.expect(progress.meets(&st, goal));
            },
            .deaths => {
                progress.deaths = @intCast(goal.amount - 1);
                try t.expect(!progress.meets(&st, goal));
                progress.deaths += 1;
                try t.expect(progress.meets(&st, goal));
            },
            else => {},
        };
    }
}

test "win-retry Fence Down loses nineteen seconds of progress on a gap or a carried raptor" {
    const repair = @import("../game/staff/operation_fence.zig");
    const Edge = @import("../world/edit_fence.zig").Edge;
    for ([_]bool{ true, false }) |carry| {
        var game = try Fixture.init(.breakout, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const st = &s.scenario;
        try t.expect(exercise.progress(s).loose >= 3);
        const edge = s.ops.fences.gaps.items[0];
        for (s.ops.fences.gaps.items) |id| try t.expect(try repair.mend(s, id));
        try t.expectEqual(0, exercise.progress(s).loose);
        for (0..19 * HZ) |_| try s.step();
        try t.expectEqual(19 * HZ, st.hold);
        try game.restart();
        try t.expectEqual(19 * HZ, st.hold);
        try t.expectEqual(.running, st.status);
        if (carry) {
            const victim = s.population.?.herd.kernel.dinoRow(0);
            const flags = victim.flags;
            victim.flags = @floatFromInt(@as(u32, @intFromFloat(flags)) | park.spatial.CARRIED);
            try t.expectEqual(1, exercise.progress(s).carried);
            try exercise.evaluate(s);
            victim.flags = flags;
        } else {
            try @import("../world/edit.zig").damageFence(s, Edge.decode(edge), 3000);
            try t.expectEqual(1, exercise.progress(s).gaps);
            try exercise.evaluate(s);
            try t.expect(try repair.mend(s, edge));
        }
        try t.expectEqual(0, st.hold);
        for (0..20 * HZ) |_| try s.step();
        try t.expectEqual(.won, st.status);
        try t.expectEqual(20 * HZ, st.hold);
    }
}

test "win-retry Storm Season and Critics Week use complete unrounded reviews" {
    for ([_]scenario.Id{ .storm_season, .five_star }) |id| {
        var game = try Fixture.init(id, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const level = s.scenario.definition();
        const goal: f64 = @floatFromInt(level.stars);
        const stats = &s.visits.stats;
        stats.recent_count = level.reviews;
        stats.recent_rating = (goal - 0.01) / 5;
        s.economy.?.day = 3;
        if (id == .storm_season) {
            // This one has to meet the rating when the third day begins.
            s.economy.?.day = 2;
            try t.expect(!exercise.progress(s).met(s));
            s.economy.?.day = 3;
        }
        try t.expect(!exercise.progress(s).met(s));
        stats.recent_count -= 1;
        stats.recent_rating = goal / 5;
        try t.expect(!exercise.progress(s).met(s));
        stats.recent_count += 1;
        try exercise.evaluate(s);
        try t.expectEqual(.won, s.scenario.status);
    }
}

test "win-retry Storm Season measures uninterrupted escape time" {
    var game = try Fixture.init(.storm_season, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const map = &park.world.get().map;
    const d = s.population.?.herd.kernel.dinoRow(0);
    const before = d.*;
    const gate = map.gate[0];
    const at = map.cellCenter(@mod(gate, map.n), @divTrunc(gate, map.n));
    for ([_]u16{ 100, 150 }) |seconds| {
        d.x = at.x;
        d.z = at.z;
        try t.expectEqual(1, exercise.progress(s).loose);
        for (0..seconds) |_| try exercise.evaluate(s);
        try t.expectEqual(seconds * HZ, s.scenario.loose);
        try t.expectEqual(.running, s.scenario.status);
        if (seconds == 100) {
            d.* = before;
            try exercise.evaluate(s);
            try t.expectEqual(0, s.scenario.loose);
        }
    }
    try exercise.evaluate(s);
    try t.expectEqual(.lost, s.scenario.status);
    try t.expectEqual(.loose, s.scenario.reason);
}
