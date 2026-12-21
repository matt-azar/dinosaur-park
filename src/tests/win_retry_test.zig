//! Mission outcomes at the same input boundaries as 0.3.1.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const scenario = @import("../game/missions/scenario.zig");
const mission = @import("../game/missions/mission.zig");
const trial = @import("../game/missions/scenario_test.zig");
const Fixture = trial.Fixture;
const HZ = @import("../integration/clock.zig").HZ;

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

test "win-retry every mission has an independent result and ignores practice" {
    const Awards = @import("../game/progression/achievements.zig").State;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var medals = Awards{};
    for (scenario.list, 0..) |level, i| {
        const best: u64 = 2600 + i;
        var st = scenario.State{ .id = level.id, .status = .won, .elapsed = best + 200 };
        medals.finish(&st);
        try t.expectEqual(best + 200, medals.record(level.id));
        st.elapsed = best;
        medals.finish(&st);
        st.elapsed = best + 1;
        medals.finish(&st);
        st.elapsed = best - 1;
        st.status = .lost;
        medals.finish(&st);
        st.practice = true;
        st.status = .won;
        medals.finish(&st);
        try medals.save(t.allocator, t.io, tmp.dir);
        medals = try Awards.load(t.allocator, t.io, tmp.dir);
        try t.expectEqual(best, medals.record(level.id));
    }
    try t.expectEqual(0, medals.count());
    for (scenario.list, 0..) |level, i| try t.expectEqual(2600 + i, medals.record(level.id));
}

test "win-retry summit counts four horizontal metres on a slope after a retry" {
    const owner = @import("../game/player/owner.zig");
    for (0..2) |attempt| {
        var game = try Fixture.init(.summit, false);
        defer game.deinit();
        const s = &game.s;
        try t.expectEqual(132 + 38 * 192, s.scenario.spawn);
        try t.expectEqual(44 + 146 * 192, s.scenario.goal);
        try s.submit(.{ .scenario = .begin });
        try t.expectEqual(0, s.scenario.elapsed);
        const goal = scenario.marker(s).?;
        try t.expectEqualStrings("Flag", goal.label);
        try owner.place(s, goal.x + 4.01, goal.z, 0);
        try mission.step(s);
        try t.expectEqual(.running, s.scenario.status);
        if (attempt == 0) {
            s.owner.dead = true;
            try mission.step(s);
            try t.expectEqual(.owner_died, s.scenario.reason);
            continue;
        }
        try owner.place(s, goal.x + 4, goal.z, 0);
        try t.expect(s.owner.y != goal.y);
        try mission.step(s);
        try t.expectEqual(.won, s.scenario.status);
    }
}

test "win-retry Jessica's name, starting kit, six-second fixes and sixty metre collar reappear after failure" {
    const stock = @import("../game/survival/camp_supplies.zig");
    for (0..2) |attempt| {
        var game = try Fixture.init(.stray, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const st = &s.scenario;
        try t.expectEqual(96 + 10 * 192, st.spawn);
        try t.expectEqual(4, st.attempts);
        try t.expectEqual(5, s.survival.gear.loaded);
        try t.expectEqual(10, s.survival.gear.spare);
        try t.expectEqual(stock.water_max, s.survival.life.water);
        try t.expect(!s.survival.life.asleep and !s.survival.gear.dart_mode);
        const herd = &s.population.?.herd;
        const d = herd.kernel.dinoRow(st.subject.?.index);
        const wild = &herd.plans[st.subject.?.index].wild;
        try t.expectEqualStrings("Jessica", wild.name[0..wild.name_len]);
        const m = &park.world.get().map;
        const cell = m.cellOf(d.x, d.z);
        const land = m.regionInfo(m.regionOf(cell.x, cell.z)).?;
        try t.expect(std.mem.indexOfScalar(i32, land.fresh, st.goal) != null);
        const meters = std.math.hypot(d.x - s.owner.x, d.z - s.owner.z);
        try t.expect(meters >= 170 and meters <= 260);
        try t.expectApproxEqAbs(@mod(std.math.atan2(d.x - s.owner.x, d.z - s.owner.z), std.math.tau), s.owner.yaw, 1e-5);
        const first = scenario.marker(s).?;
        try t.expect(first.approximate);
        try t.expectEqual(@round(meters / 50) * 50, first.meters);
        try t.expectApproxEqAbs(meters * 0.15, first.radius, 1e-6);
        try t.expect(std.math.hypot(first.map_x - d.x, first.map_z - d.z) <= first.radius * 0.8);
        if (attempt == 0) {
            s.owner.dead = true;
            try mission.step(s);
            try t.expectEqual(.lost, st.status);
            continue;
        }
        s.owner.x = d.x - 60.1;
        s.owner.z = d.z;
        st.elapsed = 6 * HZ - 1;
        try mission.step(s);
        try t.expectEqual(first.map_x, scenario.marker(s).?.map_x);
        st.elapsed += 1;
        try mission.step(s);
        try t.expectEqual(12, scenario.marker(s).?.radius);
        try t.expect(scenario.marker(s).?.approximate);
        try t.expectEqual(12 * HZ, st.next);
        s.owner.x = d.x - 60.0;
        st.elapsed = st.next;
        try mission.step(s);
        const near = scenario.marker(s).?;
        try t.expect(!near.approximate);
        try t.expectEqual(0, near.radius);
        try t.expectEqual(d.x, near.map_x);
        try t.expectEqual(60, near.meters);
    }
}

test "win-retry Last Patrol follows each nearest hunter and a lethal final encounter still loses" {
    const damage = @import("../game/dinosaurs/dino_damage.zig");
    for ([_]bool{ true, false }) |fatal| {
        var game = try Fixture.init(.cull, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        try t.expectEqual(5, s.survival.gear.loaded);
        try t.expectEqual(55, s.survival.gear.spare);
        const herd = &s.population.?.herd;
        const data = s.catalog.?.data();
        var kinds = [6]u8{ 0, 0, 0, 0, 0, 0 };
        for (0..12) |i| {
            const census = mission.hunters(s);
            try t.expectEqual(12 - i, census.count);
            const h = census.nearest.?;
            const d = herd.kernel.dinoRow(h.index);
            const mark = scenario.marker(s).?;
            try t.expectEqualStrings("Nearest", mark.label);
            try t.expectEqual(d.x, mark.map_x);
            try t.expectEqual(d.z, mark.map_z);
            const species = data.species[herd.plans[h.index].wild.species].id;
            for ([_][]const u8{ "deinosuchus", "spinosaurus", "quetzalcoatlus", "deinonychus", "allosaurus", "tyrannosaurus" }, 0..) |key, k| {
                if (std.mem.eql(u8, key, species)) kinds[k] += 1;
            }
            try t.expect(damage.hurt(herd, h.index, 1e9, null));
            s.scenario.elapsed += 3;
            if (i == 11 and fatal) s.owner.dead = true;
            try mission.step(s);
            if (i < 11) try t.expectEqual(.running, s.scenario.status);
        }
        try t.expectEqual([_]u8{ 2, 1, 2, 4, 2, 1 }, kinds);
        try t.expect(scenario.marker(s) == null);
        try t.expectEqual(@as(scenario.Reason, if (fatal) .owner_died else .none), s.scenario.reason);
        try t.expectEqual(36, s.scenario.elapsed);
        try t.expect(s.time.paused);
        try s.step();
        var signals: u8 = 0;
        while (s.events.pop()) |event| {
            if (event.kind == .scenario_lost or event.kind == .scenario_won) {
                try t.expectEqual(fatal, event.kind == .scenario_lost);
                signals += 1;
            }
        }
        try t.expectEqual(1, signals);
    }
}

test "win-retry animal missions reject human actions and a pig must live through its final tick" {
    const wild = @import("../game/wildlife/wildlife.zig");
    for ([_]scenario.Id{ .pig, .pig, .rex, .rex }, 0..) |role, i| {
        var game = try Fixture.init(role, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const st = &s.scenario;
        try t.expectEqual(0, st.input.ticks);
        try t.expect(!st.first);
        try t.expectError(error.MissionRestricted, s.submit(.{ .owner = .map }));
        try t.expectError(error.MissionRestricted, s.submit(.{ .survival = .reload }));
        try t.expectError(error.MissionRestricted, s.submit(.{ .survival = .{ .fire = .sights } }));
        try s.submit(.{ .scenario = .view });
        try t.expect(st.first);
        try s.submit(.{ .scenario = .{ .input = .{ .yaw = 0.1, .forward = 0.9, .running = true, .ticks = 5 } } });
        try t.expectEqual(5, st.input.ticks);
        if (role == .pig) {
            try t.expectEqual(62 + 24 * 128, st.spawn);
            try t.expectEqual(32, mission.hunters(s).count);
            const deadline = st.survivalTicks(s);
            try t.expectEqual(480 * HZ, deadline);
            st.elapsed = deadline - 1;
            if (i == 0) wild.stockAt(s, st.stock).?.put(park.animals.SF.SF_DEAD, true);
            try mission.step(s);
            if (i == 0) {
                try t.expectEqual(.animal_died, st.reason);
            } else {
                try t.expectEqual(.running, st.status);
                st.elapsed = deadline;
                try mission.step(s);
                try t.expectEqual(.won, st.status);
            }
        } else {
            try t.expectEqual(64 + 32 * 128, st.spawn);
            const mark = scenario.marker(s).?;
            try t.expectEqualStrings("Owner", mark.label);
            try t.expectEqual(st.runner.x, mark.map_x);
            try t.expectEqual(st.runner.z, mark.map_z);
            const d = s.population.?.herd.kernel.dinoRow(st.subject.?.index);
            st.runner.x = d.x + 10;
            st.runner.z = d.z;
            try mission.step(s);
            try t.expect(st.runner.speed > 0);
            try t.expect(@import("../game/dinosaurs/dino_damage.zig").hurt(&s.population.?.herd, st.subject.?.index, 1e9, null));
            try mission.step(s);
            try t.expectEqual(.animal_died, st.reason);
        }
    }
}

test {
    _ = @import("../game/missions/mission_play_test.zig");
}
