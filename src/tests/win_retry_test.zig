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

test "win-retry rain intensity in custom lessons matches weather outside a lesson" {
    const weather = @import("../world/weather.zig");
    const settings = @import("../game/missions/scenarios/settings.zig");
    var game = try Fixture.init(.storm_season, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const day = @import("../game/economy/economy.zig").dayTicks(s.catalog.?.data());
    const start = day / 2;
    const cases = [_]struct { intensity: f32, kind: weather.Kind, demand: f64 }{
        .{ .intensity = 0.45, .kind = .shower, .demand = 1 },
        .{ .intensity = 0.84, .kind = .storm, .demand = 0.55 },
        .{ .intensity = 0.85, .kind = .severe, .demand = 0.3 },
        .{ .intensity = 0.90, .kind = .severe, .demand = 0.3 },
    };
    for (cases) |example| {
        var spec = scenario.custom.Spec.init(.storm_season);
        var schedule = settings.Storms{ .count = 1 };
        schedule.rows[0] = .{ .day = 1, .pct = 50, .intensity = example.intensity, .seconds = 60 };
        spec.extra.storms = schedule;
        s.scenario.practice = true;
        s.scenario.spec = spec;
        const warning = scenario.forecast(s, start - 20 * HZ, 0);
        try t.expectEqual(example.kind != .shower, warning.warning != null);
        try t.expectEqual(0, warning.rain);
        try t.expect(!scenario.forecast(s, start + 4 * HZ, 0).severe);
        const peak = scenario.forecast(s, start + 12 * HZ, 0);
        try t.expectEqual(example.kind, peak.kind);
        try t.expectApproxEqAbs(example.demand, peak.arrivalFactor(), 1e-6);
        try t.expectEqual(0, scenario.forecast(s, start + 68 * HZ, 0).rain);
    }
}

test "win-retry every mission and exercise has an independent result and ignores practice" {
    const Awards = @import("../game/progression/achievements.zig").State;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var medals = Awards{};
    for (scenario.list, 0..) |level, i| {
        const best: u64 = 2600 + i;
        var st = scenario.State{ .id = level.id, .status = .won, .elapsed = best + 200 };
        medals.finish(&st, 20041);
        if (level.id.mission()) try t.expectEqual(best + 200, medals.record(level.id));
        st.elapsed = best;
        medals.finish(&st, 20042);
        st.elapsed = best + 1;
        medals.finish(&st, 20043);
        st.elapsed = best - 1;
        st.status = .lost;
        medals.finish(&st, 20044);
        st.practice = true;
        st.status = .won;
        medals.finish(&st, 20045);
        try medals.save(t.allocator, t.io, tmp.dir);
        medals = try Awards.load(t.allocator, t.io, tmp.dir);
        if (level.id.mission()) try t.expectEqual(best, medals.record(level.id));
    }
    try t.expectEqual(20041, medals.earned(.exercise));
    for (scenario.list, 0..) |level, i| {
        if (level.id.mission()) try t.expectEqual(2600 + i, medals.record(level.id));
    }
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

test "win-retry all four storms and individual strikes survive a mid-storm restart" {
    const StormTrack = struct {
        start: u8 = 0,
        end: u8 = 0,
        warnings: u8 = 0,
        bolts: u16 = 0,
        damage: u16 = 0,
        trace: u64 = 0,
        graph: u64 = 0,
    };
    var plain = StormTrack{};
    for ([_]bool{ false, true }) |reloaded| {
        var game = try Fixture.init(.storm_season, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const strikes = s.scenario.definition().storms;
        const day = @import("../game/economy/economy.zig").dayTicks(s.catalog.?.data());
        try t.expectEqual(4, strikes.len);
        var track = StormTrack{};
        const restart = (day * 82 + 99) / 100 + 36 * HZ;
        // Stay at the briefing's initial layout while driving the actual
        // weather and fence damage systems. Independent visitor decisions
        // cannot finish the exercise ahead of the fourth scheduled storm.
        var tick: u64 = 1;
        // The 130-second final storm starts at day 2, 80%. It
        // continues for 34 seconds once day 3 begins.
        while (tick < day * 2 + 35 * HZ) : (tick += 1) {
            s.time.tick = tick;
            s.scenario.elapsed = tick;
            park.world.get().tick = tick;
            const graph = s.input.graph_version;
            try @import("../world/weather.zig").advance(s);
            if (s.input.graph_version != graph) track.damage += 1;
            while (s.events.pop()) |event| switch (event.kind) {
                .storm_warning => track.warnings += 1,
                .storm_started => {
                    const expected = strikes[track.start];
                    try t.expectEqual((expected.day - 1) * day + (day * expected.pct + 99) / 100, tick);
                    track.start += 1;
                },
                .storm_passed => track.end += 1,
                .lightning => {
                    track.bolts += 1;
                    track.trace = track.trace *% 31337 +% tick;
                },
                else => {},
            };
            if (tick == restart and reloaded) {
                const rain = s.forecast.?.rain;
                try t.expectApproxEqAbs(@as(f32, 0.95), rain, 1e-4);
                try game.restart();
                try t.expectEqual(rain, scenario.forecast(s, tick, 0).rain);
            }
        }
        track.graph = s.input.graph_version;
        try t.expectEqual(4, track.start);
        try t.expectEqual(4, track.end);
        try t.expectEqual(4, track.warnings);
        try t.expect(track.bolts > 10 and track.damage > 0);
        if (reloaded) try t.expectEqualDeep(plain, track) else plain = track;
    }
}

test "win-retry Red Ink burdens the ticket office with expensive stores and idle buildings" {
    const records = @import("../game/buildings/building_records.zig");
    var game = try Fixture.init(.turnaround, false);
    defer game.deinit();
    const s = &game.s;
    const data = s.catalog.?.data();
    const prices = &s.economy.?.prices;
    try t.expectEqual(52, prices.price(data, try records.typeIndex(data, "food_stand")));
    try t.expectEqual(28, prices.price(data, try records.typeIndex(data, "drinks_stand")));
    const shop = try records.typeIndex(data, "souvenir_shop");
    for ([_][]const u8{ "tshirt", "plush", "fossil" }, [_]u32{ 90, 100, 190 }) |key, cost| {
        for (data.buildings[shop].items, 0..) |item, i| {
            if (!std.mem.eql(u8, key, item.id)) continue;
            try t.expectEqual(cost, prices.item(data, shop, i));
            break;
        } else return error.MissingStock;
    }
    for ([_][]const u8{ "fossil_lab", "hatchery", "ranger_station" }, [_]u8{ 2, 2, 3 }) |key, expected| {
        const kind = try records.typeIndex(data, key);
        var count: usize = 0;
        for (s.buildings.rows.items) |lot| {
            if (lot.kind != kind) continue;
            count += 1;
            for (lot.eggs) |egg| try t.expect(egg == null);
        }
        try t.expectEqual(expected, count);
    }
    for (s.research.?.r.projects) |project| try t.expect(project == null);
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

pub fn displayTyrant(s: *@import("../game/simulation/simulation.zig").Simulation) !void {
    try t.expectEqual(.absent, exercise.progress(s).security);
    try s.submit(.{ .incubate = .{ .species = "tyrannosaurus" } });
    try t.expectEqual(34_000, s.economy.?.today.get(.incubation));
    for (0..30 * HZ) |_| try s.step();
    try s.submit(.{ .release_hatchling = .{ .species = "tyrannosaurus", .x = 84, .z = 32 } });
    try s.submit(.{ .edit = &.{
        .{ .tool = .high_fence, .x = 78, .z = 18, .axis = .x, .length = 16 },
        .{ .tool = .high_fence, .x = 78, .z = 38, .axis = .x, .length = 15 },
        .{ .tool = .high_fence, .x = 78, .z = 18, .axis = .z, .length = 20 },
        .{ .tool = .high_fence, .x = 94, .z = 18, .axis = .z, .length = 20 },
    } });
    try t.expectEqual(.weak, exercise.progress(s).security);
    try s.submit(.{ .edit = &.{
        .{ .tool = .high_fence, .x = 93, .z = 38, .axis = .x },
        .{ .tool = .high_fence, .x = 78, .z = 29, .axis = .x, .length = 16 },
    } });
    try t.expectEqual(.dry, exercise.progress(s).security);
    try s.submit(.{ .edit = &.{.{ .tool = .remove_fence, .x = 78, .z = 29, .axis = .x, .length = 16 }} });
    try t.expectEqual(.secure, exercise.progress(s).security);
}

test "win-retry Apex Exhibit loses on an escaped tyrant despite fifty-nine seconds in a secure pen" {
    var game = try Fixture.init(.apex, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    try displayTyrant(s);
    for (0..59) |_| try exercise.evaluate(s);
    try t.expectEqual(59 * HZ, s.scenario.hold);
    const map = &park.world.get().map;
    const gate = map.gate[0];
    const at = map.cellCenter(@mod(gate, map.n), @divTrunc(gate, map.n));
    const h = mission.hunters(s).nearest.?;
    const d = s.population.?.herd.kernel.dinoRow(h.index);
    d.x = at.x;
    d.z = at.z;
    try exercise.evaluate(s);
    try t.expectEqual(.escape, s.scenario.reason);
    try t.expectEqual(.lost, s.scenario.status);
}

// Arrange a cruising Quetzalcoatlus with a valid flight trajectory. Both
// hits use the actual aim, projectile, six-second onset and limp descent.
fn cruise(s: *@import("../game/simulation/simulation.zig").Simulation, i: usize) void {
    const b = &s.population.?.herd;
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    const cell = m.cellOf(d.x, d.z);
    const west = cell.x > @divTrunc(m.n, 2);
    const goal = m.index(cell.x + @as(i64, if (west) -28 else 28), cell.z);
    p.wild.airborne = true;
    p.wild.air = .{ .x = d.x, .z = d.z, .y = d.y, .top = d.y + 22, .span = 16, .elapsed = 6, .goal = @intCast(goal) };
    d.y += 22;
    d.heading = if (west) -std.math.pi / 2.0 else std.math.pi / 2.0;
    d.speed = 13;
    p.route.clear();
}

test "win-retry a darted Jessica starts the pickup clock in flight, stays asleep after a bite and needs another dose after waking" {
    const gear = @import("../game/survival/survival_gear.zig");
    const damage = @import("../game/dinosaurs/dino_damage.zig");
    const owner = @import("../game/player/owner.zig");
    var game = try Fixture.init(.stray, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const st = &s.scenario;
    const i = st.subject.?.index;
    const herd = &s.population.?.herd;
    const d = herd.kernel.dinoRow(i);
    const p = &herd.plans[i];
    const attacker = mission.hunters(s).nearest.?;
    try s.submit(.{ .survival = .{ .chamber = true } });
    for (0..38) |_| gear.advance(s);
    cruise(s, i);
    try trial.placeForShot(s, i);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    gear.advance(s);
    try t.expectEqual(.settling, st.phase);
    try t.expectEqual(3, st.attempts);
    try t.expectEqual(6 * HZ, st.remaining);
    // Hold the trajectory until onset so the descent starts at a known height.
    for (0..6 * HZ) |_| {
        gear.advance(s);
        try mission.step(s);
    }
    try t.expect(p.wild.airborne);
    try t.expectEqual(.drop, p.impact.fall);
    try t.expectEqual(.waiting, st.phase);
    try t.expectEqual(120 * HZ, st.remaining);
    try owner.place(s, 125, 187, 0);
    var descent: usize = 0;
    while (p.wild.airborne and descent < 5 * HZ) : (descent += 1) {
        try t.expectEqual(120 * HZ - descent, st.remaining);
        try s.step();
    }
    try t.expectEqual(120 * HZ - descent, st.remaining);
    try t.expect(!p.wild.airborne and descent > HZ);
    try t.expectEqual(.none, p.impact.fall);
    try t.expectEqual(park.animals.DS.DS_SLEEP, d.state);
    const before = d.health;
    try t.expect(!damage.bite(herd, attacker.index, i, 0.1));
    try t.expect(d.health < before);
    try s.step();
    try t.expectEqual(.waiting, st.phase);
    try t.expect(st.remaining < 120 * HZ);
    p.timer = 0.001;
    for (0..4) |_| if (st.phase == .waiting) try s.step();
    try t.expectEqual(.find, st.phase);
    try t.expectEqual(0, st.remaining);
    var awake: usize = 0;
    while (s.events.pop()) |e| {
        if (e.kind == .survival_action and std.mem.eql(u8, e.detail, "stray_awake")) awake += 1;
    }
    try t.expectEqual(1, awake);
    while (mission.hunters(s).nearest) |hunter| try t.expect(try s.population.?.remove(&s.visitors, hunter));
    try trial.placeForShot(s, i);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    gear.advance(s);
    try t.expectEqual(2, st.attempts);
    try t.expectEqual(.settling, st.phase);
    try owner.place(s, 125, 187, 0);
    for (0..6 * HZ) |_| try s.step();
    try t.expectEqual(.waiting, st.phase);
    try t.expectEqual(120 * HZ, st.remaining);
    for (0..125 * HZ) |_| {
        if (st.status == .won) break;
        try s.step();
    }
    try t.expectEqual(.won, st.status);
    try t.expect(d.has(park.spatial.CARRIED));
    try t.expect(scenario.marker(s) == null);
}

test "win-retry the hidden owner waits through an empty bolt and can fire a second magazine" {
    const layout = @import("../game/missions/mission_layout.zig");
    for ([_]bool{ false, true }) |frames| {
        var game = try Fixture.init(.rex, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const r = &s.scenario.runner;
        const m = &park.world.get().map;
        const d = s.population.?.herd.kernel.dinoRow(s.scenario.subject.?.index);
        const hide = m.cellOf(r.x, r.z);
        const start = m.cellOf(d.x, d.z);
        try t.expectEqual(m.regionAt(start.x, start.z), m.regionAt(hide.x, hide.z));
        try t.expect(layout.site(@intCast(m.index(hide.x, hide.z))));
        try t.expect(m.treeFraction(hide.x, hide.z, 3) > 0);
        try t.expect(std.math.hypot(r.x - d.x, r.z - d.z) > 40);
        try mission.step(s);
        const g = &s.survival.gear;
        try t.expectEqual(5, g.loaded);
        // A fixed 36 m range excludes the 34 m flight response.
        for (0..64) |n| {
            const theta = std.math.tau * @as(f64, @floatFromInt(n)) / 64;
            const x = d.x + @sin(theta) * 36;
            const z = d.z + @cos(theta) * 36;
            const c = m.cellOf(x, z);
            if (!layout.site(@intCast(m.index(c.x, c.z)))) continue;
            if (m.sight(.{ .x = @floatCast(x), .y = @floatCast(m.groundY(x, z) + 1), .z = @floatCast(z) }, .{ .x = @floatCast(d.x), .y = @floatCast(d.y + 2), .z = @floatCast(d.z) }) <= 0.1) continue;
            r.x = x;
            r.z = z;
            break;
        } else return error.NoClearShot;
        var times: [6]u64 = @splat(0);
        var shots: usize = 0;
        var reloading = false;
        while (s.time.tick < 20 * HZ and shots < times.len) {
            if (frames) try s.playerFrame(66_666_667) else try s.step();
            if (g.reload > 0) reloading = true;
            if (g.air[0] == null) continue;
            try t.expectEqual(2.5, r.pressure);
            times[shots] = s.time.tick;
            shots += 1;
            // Keep the aim and magazine clock, omit damage to a stationary rex.
            g.air[0] = null;
        }
        try t.expect(reloading);
        try t.expectEqual(times.len, shots);
        try t.expectEqual(4, g.loaded);
        try t.expectEqual(5, g.spare);
        for (1..5) |k| try t.expectEqual(38, times[k] - times[k - 1]);
        // An attempted shot during the automatic reload starts a new
        // 2.5-second pause in MissionOwner.evade even if the bolt was empty.
        try t.expectEqual(76, times[5] - times[4]);
    }
}

test "win-retry a swimming pig can be pursued into a lake and can leave the water by steering" {
    const control = @import("../game/dinosaurs/animal_control.zig");
    const wild = @import("../game/wildlife/wildlife.zig");
    for ([_]bool{ false, true }) |leave| {
        var game = try Fixture.init(.pig, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const m = &park.world.get().map;
        const b = &s.population.?.herd;
        const a = wild.stockAt(s, s.scenario.stock).?;
        var chosen: ?usize = null;
        var best: f64 = 0;
        // Keep all 32 hunters on their own islands with their normal hunger.
        // Find a straight channel from a Deinosuchus's home bank.
        for (b.kernel.d_live, 0..) |live, i| {
            if (live == 0 or b.plans[i].wild.kind != .deinosuchus) continue;
            const d = b.kernel.dinoRow(i);
            const bank = m.cellOf(d.x, d.z);
            for ([_]i64{ -1, 0, 1 }) |dx| {
                for ([_]i64{ -1, 0, 1 }) |dz| {
                    if (dx == 0 and dz == 0) continue;
                    var k: i64 = 1;
                    while (k <= 10) : (k += 1) {
                        const x = bank.x + k * dx;
                        const z = bank.z + k * dz;
                        if (!m.inBounds(x, z) or !m.isWater(x, z) or m.sea[m.index(x, z)] != 0) break;
                        const pos = m.cellCenter(x, z);
                        const distance = std.math.hypot(d.x - pos.x, d.z - pos.z);
                        if (distance > 21 or distance <= best) continue;
                        a.x = pos.x;
                        a.z = pos.z;
                        a.y = m.water_level - 0.4;
                        best = distance;
                        chosen = i;
                    }
                }
            }
        }
        const i = chosen orelse return error.NoSwimChannel;
        const d = b.kernel.dinoRow(i);
        const p = &b.plans[i];
        try t.expect(control.swimming(a));
        try t.expect(best > 18);
        if (leave) {
            // Cross beside a clear bank away from the ambushing hunters.
            const land = m.regionInfo(m.regionOf(62, 24)).?;
            const heading: f64 = at: for (land.fresh) |bank| {
                const x = @mod(bank, m.n);
                const z = @divTrunc(bank, m.n);
                const dry = m.cellCenter(x, z);
                if (m.treeAt(x, z) != 0 or s.footing.rockAt(s, .{ .x = x, .z = z })) continue;
                for (b.kernel.d_live, 0..) |live, j| {
                    if (live == 0) continue;
                    const h = b.kernel.dinoRow(j);
                    if (std.math.hypot(dry.x - h.x, dry.z - h.z) < 20) continue :at;
                }
                for ([_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |delta| {
                    if (!m.isWater(x + delta[0], z + delta[1])) continue;
                    const wet = m.cellCenter(x + delta[0], z + delta[1]);
                    a.x = wet.x;
                    a.z = wet.z;
                    break :at std.math.atan2(dry.x - a.x, dry.z - a.z);
                }
            } else return error.NoShore;
            try t.expect(control.swimming(a));
            try s.submit(.{ .scenario = .{ .input = .{ .yaw = heading, .forward = 1, .running = true, .ticks = 20 } } });
            try s.step();
            try t.expect(a.speed > 0 and a.speed <= 2.001);
            for (0..24) |_| {
                if (!control.swimming(a)) break;
                try s.step();
            }
            try t.expect(!control.swimming(a));
        } else {
            // Just outside the 18 m ambush distance, before a second
            // crocodilian can reach the swimmer from the opposite bank.
            const angle = std.math.atan2(d.x - a.x, d.z - a.z);
            a.x += @sin(angle) * (best - 18.5);
            a.z += @cos(angle) * (best - 18.5);
            try t.expect(control.swimming(a));
            var closest: f64 = 18.5;
            for (0..125) |_| {
                try s.step();
                if (s.scenario.locked()) break;
                if (p.wild.pursuit < 0 or d.state != park.animals.DS.DS_SWIM) continue;
                const at = m.cellOf(d.x, d.z);
                if (!m.isWater(at.x, at.z)) continue;
                closest = @min(closest, std.math.hypot(d.x - a.x, d.z - a.z));
                if (closest <= 8) break;
            }
            errdefer std.debug.print("swim bank {d} start {d} nearest {d} tick {d} state {d} pursuit {d}\n", .{ i, best, closest, s.time.tick, d.state, p.wild.pursuit });
            try t.expect(closest <= 8);
            try t.expect(control.swimming(a));
        }
        try t.expectEqual(.running, s.scenario.status);
    }
}
