const std = @import("std");
const t = std.testing;
const park = @import("park");
const scene = @import("scenario.zig");
const sim = @import("../simulation/simulation.zig");
const Simulation = sim.Simulation;
const Capture = @import("../../saves/format.zig").Capture;
const Catalog = @import("../../integration/catalog.zig").Catalog;

test "scenario starts, briefings and restrictions" {
    var c = try Catalog.defaults(t.allocator);
    defer c.deinit();
    for (scene.list) |def| {
        defer park.world.shutdown();

        const island = try scene.start(t.allocator, &c, def.id, false);
        defer t.allocator.free(island.bytes);
        var s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        defer s.deinit();
        try t.expectEqual(.ready, s.scenario.status);
        if (def.id == .summit) {
            const n = @import("../wildlife/stock_birth.zig").census(&s.population.?.herd);
            try t.expectEqual(100, n.dinosaurs);
            try t.expectEqual(33, n.stock);
            try t.expectEqual(132 + 38 * 192, s.scenario.spawn);
            try t.expectEqual(44 + 146 * 192, s.scenario.goal);
            try t.expectApproxEqAbs(@as(f64, 58.43619), scene.marker(&s).?.y, 0.001);
            try t.expectApproxEqAbs(@as(f64, 267.23553), s.population.?.herd.kernel.dinoRow(0).x, 0.001);
        }
        try s.step();
        try t.expectEqual(0, s.time.tick);
        try t.expectError(error.ScenarioPaused, s.submit(.{ .open = false }));
        try s.submit(.{ .scenario = .begin });
        try s.step();
        try t.expectEqual(1, s.scenario.elapsed);
        try t.expectEqual(.running, s.scenario.status);
        if (!s.scenario.playingAnimal()) try t.expect(s.owner.first);
        var line: [180]u8 = undefined;
        try t.expect(scene.line(&s, &line).len > 0);
        try t.expectEqual(def.id != .pig, scene.marker(&s) != null);
    }
}

const HZ = @import("../../integration/clock.zig").HZ;
const mission = @import("mission.zig");
const owner = @import("../player/owner.zig");

pub const Fixture = struct {
    bytes: []const u8,
    s: Simulation,
    loaded: bool = true,
    pub fn init(id: scene.Id, editor: bool) !Fixture {
        var catalog = try Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const island = try scene.start(t.allocator, &catalog, id, editor);
        errdefer t.allocator.free(island.bytes);
        const s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        return .{ .bytes = island.bytes, .s = s };
    }
    /// The mission with its island unstocked: only the mission's own
    /// animals, for duels that other hunters would interrupt.
    pub fn unstocked(id: scene.Id) !Fixture {
        var catalog = try Catalog.defaults(t.allocator);
        defer catalog.deinit();
        var spec = scene.custom.Spec.init(id);
        var options = @import("scenarios/expedition.zig").Options.init(spec.definition(id));
        options.stock = false;
        spec.extra.options = options;
        const island = try scene.startVariant(t.allocator, &catalog, id, false, 1, spec);
        errdefer t.allocator.free(island.bytes);
        const s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        return .{ .bytes = island.bytes, .s = s };
    }
    pub fn deinit(self: *Fixture) void {
        if (self.loaded) self.s.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }
    pub fn restart(self: *Fixture) !void {
        const bytes = try self.s.checkpoint(t.allocator);
        self.s.deinit();
        t.allocator.free(self.bytes);
        self.bytes = bytes;
        self.loaded = false;
        self.s = try Simulation.init(try Capture.parse(bytes), t.allocator);
        self.loaded = true;
    }
};

test "scenario editor preserves the controlled animals and runs only on Begin" {
    for ([_]scene.Id{ .rex, .pig, .cull, .stray, .summit, .ridge }) |id| {
        var game = try Fixture.init(id, true);
        defer game.deinit();
        const s = &game.s;
        try s.step();
        try t.expectEqual(0, s.time.tick);
        if (s.scenario.subject) |h| try t.expectError(error.MissionAnimalRequired, s.submit(.{ .remove = h }));
        if (id == .pig) try t.expectError(error.MissionAnimalRequired, s.submit(.{ .scenario = .{ .remove_stock = s.scenario.stock } }));
        if (id == .cull) {
            try s.submit(.{ .remove = mission.hunters(s).nearest.? });
            try t.expectEqual(11, mission.hunters(s).count);
        }
        try s.submit(.{ .scenario = .clear });
        const n = @import("../wildlife/stock_birth.zig").census(&s.population.?.herd);
        try t.expectEqual(@as(usize, if (id == .summit or id == .cull) 0 else 1), n.dinosaurs + n.stock);
        try s.submit(.{ .scenario = .{ .spawn = s.scenario.spawn } });
        if (id == .summit or id == .stray) try s.submit(.{ .scenario = .{ .goal = s.scenario.goal } });
        try game.restart();
        try s.submit(.{ .scenario = .playtest });
        try t.expect(s.scenario.practice);
        try s.submit(.{ .scenario = .begin });
        try s.step();
        try t.expectEqual(1, s.scenario.elapsed);
        if (id == .cull) try t.expectEqual(12, mission.hunters(s).count);
    }
}

test "scenario mission objectives freeze the time trial and reject park actions" {
    for ([_]scene.Id{ .summit, .cull, .rex, .pig }) |id| {
        var game = try Fixture.init(id, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        try t.expectError(error.MissionRestricted, s.submit(.{ .open = false }));
        switch (id) {
            .summit => {
                const goal = scene.marker(s).?;
                try owner.place(s, goal.x, goal.z, 0);
            },
            .cull => {
                try t.expectEqual(12, mission.hunters(s).count);
                try t.expectError(error.MissionRestricted, s.submit(.{ .remove = mission.hunters(s).nearest.? }));
                try game.restart();
                try t.expectEqual(55, s.survival.gear.spare);
                try t.expectError(error.PlayableAnimalRequired, s.submit(.{ .scenario = .interact }));
                // Position each target in view and use only game ammunition.
                // Feed cooldown and reload ticks without running the wildlife AI.
                while (mission.hunters(s).nearest) |h| {
                    const g = &s.survival.gear;
                    for (0..64) |_| if (g.cycle > 0 or g.loaded == 0) {
                        @import("../survival/survival_gear.zig").advance(s);
                    };
                    try placeForShot(s, h.index);
                    try s.submit(.{ .survival = .{ .fire = .sights } });
                    @import("../survival/survival_gear.zig").advance(s);
                }
                try t.expectEqual(12, s.survival.gear.current.quarry);
            },
            .rex => {
                const hero = scene.body(s).?;
                s.scenario.runner.x = hero.x + 2;
                s.scenario.runner.z = hero.z;
                try s.submit(.{ .scenario = .{ .input = .{ .yaw = std.math.pi / 2.0, .ticks = 0 } } });
                try s.submit(.{ .scenario = .catch_owner });
                // Full-size Tyrannosaurus closes its jaws on tick six.
                for (0..5) |_| try s.step();
                try t.expectEqual(.running, s.scenario.status);
                try t.expect(!s.scenario.runner.caught);
                try game.restart();
            },
            .pig => {
                try s.submit(.{ .scenario = .view });
                try t.expect(s.scenario.first);
                try s.submit(.{ .scenario = .{ .input = .{ .forward = 1, .ticks = 1 } } });
                try s.step();
                try t.expectEqual(0, s.scenario.input.ticks);
                s.scenario.elapsed = @import("../economy/economy.zig").dayTicks(s.catalog.?.data()) - 1;
            },
            else => unreachable,
        }
        try s.step();
        try t.expectEqual(.won, s.scenario.status);
        const stop = s.time.tick;
        try s.step();
        try t.expectEqual(stop, s.time.tick);
    }
}

test "scenario rex opponent fires at the chosen elevation without a chase camera" {
    var game = try Fixture.init(.rex, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const runner = s.scenario.runner;
    const who: owner.State = .{
        .mode = .foot,
        .stance = .crouch,
        .x = runner.x,
        .y = park.world.get().map.groundY(runner.x, runner.z),
        .z = runner.z,
        .pitch = 0.07,
    };
    const gear = @import("../survival/survival_gear.zig");
    try t.expect(gear.evade(s, &who));
    const shot = s.survival.gear.air[0].?;
    const angle = std.math.asin(shot.velocity[1] / 820);
    // Include the small compensation for gravity at the zeroing distance.
    try t.expectApproxEqAbs(who.pitch, angle, gear.spreadAngle(&who, false) + 0.001);
}

test "scenario rex turning away during a bite leaves the runner free" {
    var game = try Fixture.init(.rex, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    const player = scene.body(s).?;
    s.scenario.runner.x = player.x + 2;
    s.scenario.runner.z = player.z;
    try s.submit(.{ .scenario = .{ .input = .{ .yaw = std.math.pi / 2.0, .ticks = 0 } } });
    try s.submit(.{ .scenario = .catch_owner });
    for (0..3) |_| try s.step();
    try s.submit(.{ .scenario = .{ .input = .{ .yaw = -std.math.pi / 2.0, .ticks = 0 } } });
    for (0..15) |_| try s.step();
    try t.expectEqual(.running, s.scenario.status);
    try t.expect(!s.scenario.runner.caught);
    const row = s.scenario.subject.?.index;
    try t.expectEqual(.none, s.population.?.herd.plans[row].wild.manual.action);
}

// Set only the test camera from the visible skull. A real shot still
// has to clear the terrain and intersect the pose using the game controls.
pub fn head(s: *Simulation, i: usize) ![3]f64 {
    const actor = try @import("../../presentation/wild_pose.zig").sample(s, i);
    var total: @Vector(3, f64) = @splat(0);
    var count: f64 = 0;
    for (actor.mesh.vertices, actor.mesh.scratch) |v, pt| {
        if (v.zone != .head) continue;
        const position = @import("../../presentation/rendering/bounds.zig").point(actor.world, pt);
        total += @floatCast(@as(@Vector(3, f32), position));
        count += 1;
    }
    try t.expect(count > 0);
    return total / @as(@Vector(3, f64), @splat(count));
}

pub fn placeForShot(s: *Simulation, i: usize) !void {
    const d = s.population.?.herd.kernel.dinoRow(i);
    const p = &s.owner;
    const m = &park.world.get().map;
    // The animal turns its head to a person this close. Step up to it
    // first, then aim at the head where it is now.
    for (0..2) |_| {
        const point = try head(s, i);
        p.x = point[0] + @cos(d.heading) * 3;
        p.z = point[2] - @sin(d.heading) * 3;
        p.y = @max(m.groundY(p.x, p.z), d.y, m.water_level);
        p.yaw = std.math.atan2(point[0] - p.x, point[2] - p.z);
        p.pitch = std.math.atan2(point[1] - p.y - p.eye(), 3.0);
    }
}

test "scenario collar rescue lasts six seconds to settle and two minutes with the rangers" {
    var game = try Fixture.init(.stray, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    try t.expect(scene.marker(s).?.approximate);
    try s.submit(.{ .survival = .{ .chamber = true } });
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .dart = .sights } }));
    for (0..38) |_| @import("../survival/survival_gear.zig").advance(s);
    s.owner.pitch = 1.5;
    try s.submit(.{ .survival = .{ .dart = .sights } });
    try t.expectEqual(3, s.scenario.attempts);
    try t.expectEqual(.find, s.scenario.phase);
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .dart = .sights } }));
    try t.expectEqual(3, s.scenario.attempts);
    for (0..38) |_| @import("../survival/survival_gear.zig").advance(s);
    // Clear incidental predators so the timer test does not depend on
    // which hunter notices the stationary owner first.
    while (mission.hunters(s).nearest) |h| {
        try t.expect(try s.population.?.remove(&s.visitors, h));
    }
    try placeForShot(s, s.scenario.subject.?.index);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    try t.expectEqual(2, s.scenario.attempts);
    try t.expectEqual(.find, s.scenario.phase);
    try t.expect(s.survival.gear.air[1] != null);
    try game.restart();
    try t.expectEqual(38, s.survival.gear.dart_cycle);
    @import("../survival/survival_gear.zig").advance(s);
    try t.expectEqual(.settling, s.scenario.phase);
    try t.expect(s.survival.gear.air[1] == null);
    try owner.place(s, 125, 187, 0);
    for (0..6 * HZ) |_| try s.step();
    try t.expectEqual(.waiting, s.scenario.phase);
    try t.expectEqual(0, scene.marker(s).?.radius);
    try t.expectEqual(120 * HZ, s.scenario.remaining);
    var notices: usize = 0;
    while (s.events.pop()) |event| {
        if (event.kind == .survival_action and std.mem.eql(u8, event.detail, "stray_asleep")) notices += 1;
    }
    try t.expectEqual(1, notices);
    try game.restart();
    for (0..120 * HZ) |_| try s.step();
    try t.expectEqual(.won, s.scenario.status);
    try t.expect(scene.marker(s) == null);
    try t.expectEqual(126 * HZ, s.time.tick);
    try game.restart();
    try t.expect(scene.marker(s) == null and s.scenario.locked());
}

test "developer missions use the selected herd, subject, supplies and cells" {
    const edit = @import("scenarios/expedition.zig");
    const editor = @import("mission_editor.zig");
    var c = try Catalog.defaults(t.allocator);
    defer c.deinit();
    const cases = [_]struct { id: scene.Id, options: []const u8, herd: ?[]const u8 = null }{
        .{ .id = .stray, .options =
        \\{"stray":"edmontosaurus","name":"Fern","stock":false,"stray_from":40,"stray_to":80,"darts":11}
        },
        .{ .id = .cull, .options =
        \\{"spare_rounds":0,"hunger":0.8}
        , .herd =
        \\{"deinonychus":33}
        },
        .{ .id = .rex, .options =
        \\{"animal":"allosaurus","start_cell":[64,32],"stock":false}
        , .herd =
        \\{"triceratops":2}
        },
        .{ .id = .pig, .options =
        \\{"animal":"goat","hunger":0.7}
        , .herd =
        \\{"allosaurus":1}
        },
        .{ .id = .summit, .options =
        \\{"island":"generated","stock":false,"start_cell":[],"goal_cell":[],"summit_least":10}
        },
    };
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    for (cases) |case| {
        defer park.world.shutdown();
        const id = case.id;
        const a = arena.allocator();
        var spec = scene.custom.Spec.init(id);
        if (id == .summit) {
            spec.extra.cells = 128;
            spec.extra.seed = 8;
        }
        spec.extra.options = try edit.Options.parse(try std.json.parseFromSliceLeaky(std.json.Value, a, case.options, .{}), spec.definition(id));
        if (case.herd) |h| spec.extra.herd = try edit.Herd.parse(try std.json.parseFromSliceLeaky(std.json.Value, a, h, .{}));
        const island = try scene.startVariant(t.allocator, &c, id, true, 1, spec);
        defer t.allocator.free(island.bytes);
        var s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        defer s.deinit();
        const st = &s.scenario;
        if (id == .pig) try editor.clear(&s);
        try s.submit(.{ .scenario = .playtest });
        try s.submit(.{ .scenario = .begin });
        const n = @import("../wildlife/stock_birth.zig").census(&s.population.?.herd);
        switch (id) {
            .stray => {
                try t.expectEqual(11, st.attempts);
                try t.expectEqual(1, n.dinosaurs);
                try t.expectEqualStrings("Fern", st.strayName());
                const bio = &s.population.?.herd.plans[st.subject.?.index].wild;
                try t.expectEqualStrings("Fern", bio.label());
                try t.expectEqualStrings("edmontosaurus", s.catalog.?.data().species[bio.species].id);
            },
            .cull => {
                try t.expectEqual(0, s.survival.gear.spare);
                try t.expectEqual(33, mission.hunters(&s).count);
                try t.expect(s.population.?.herd.kernel.dinoRow(0).hunger >= 0.8);
            },
            .rex => {
                try t.expectEqual(3, n.dinosaurs);
                const bio = &s.population.?.herd.plans[st.subject.?.index].wild;
                try t.expectEqualStrings("allosaurus", s.catalog.?.data().species[bio.species].id);
                try t.expectEqual(64 + 32 * 128, st.spawn);
            },
            .pig => {
                try t.expectEqual(1, n.dinosaurs);
                try t.expectEqual(@as(f64, park.spatial.GOAT), @import("../wildlife/wildlife.zig").stockAt(&s, st.stock).?.kind);
            },
            .summit => {
                try t.expectEqual(0, n.dinosaurs);
                try t.expect(st.goal != st.spawn);
                try t.expect(scene.marker(&s).?.meters > 0);
            },
            else => unreachable,
        }
        try s.step();
        try scene.validate(&s);
    }
}

test "rifle reload starts during the bolt cycle, survives a checkpoint and charges one round" {
    const gear = @import("../survival/survival_gear.zig");
    var game = try Fixture.init(.stray, false);
    defer game.deinit();
    const s = &game.s;
    try s.submit(.{ .scenario = .begin });
    s.owner.pitch = 1.5;
    const g = &s.survival.gear;
    const reserve = g.spare;
    try s.submit(.{ .survival = .{ .fire = .eye } });
    try t.expectEqual(gear.cycle_ticks, g.cycle);
    try s.submit(.{ .survival = .reload });
    try t.expectEqual(gear.refill_ticks, g.reload);
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .reload }));
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .fire = .eye } }));
    try game.restart();
    for (1..gear.refill_ticks) |_| gear.advance(s);
    try t.expectEqual(4, g.loaded);
    try t.expectEqual(reserve, g.spare);
    gear.advance(s);
    try t.expectEqual(5, g.loaded);
    try t.expectEqual(reserve - 1, g.spare);
    try t.expectEqual(1, g.current.shots);
    try t.expectEqual(0, g.reload);
}

test "mission replay returns to briefing with fresh ammunition after a named attacker kills the owner" {
    {
        var game = try Fixture.init(.cull, false);
        defer game.deinit();
        const s = &game.s;
        try s.submit(.{ .scenario = .begin });
        const hunter = mission.hunters(s).nearest.?;
        const b = &s.population.?.herd;
        const name = try t.allocator.dupe(u8, s.catalog.?.data().species[b.plans[hunter.index].wild.species].name);
        defer t.allocator.free(name);
        s.survival.gear.loaded = 2;
        @import("../survival/survival_health.zig").bite(s, hunter.index, 1);
        try s.step();
        try t.expectEqual(.lost, s.scenario.status);
        var buf: [196]u8 = undefined;
        const result = scene.line(s, &buf);
        try t.expect(std.mem.startsWith(u8, result, name));
        try t.expect(std.mem.endsWith(u8, result, " killed you."));
        try t.expectError(error.ScenarioPaused, s.submit(.{ .survival = .respawn }));
        try game.restart();
        try t.expectEqual(.lost, s.scenario.status);
        try t.expect(std.mem.startsWith(u8, scene.line(s, &buf), name));
    }
    var retry = try Fixture.init(.cull, false);
    defer retry.deinit();
    const s = &retry.s;
    try t.expectEqual(.ready, s.scenario.status);
    try t.expectEqual(0, s.time.tick);
    try t.expectEqual(0, s.scenario.elapsed);
    try s.submit(.{ .scenario = .begin });
    try t.expectEqual(.running, s.scenario.status);
    try t.expectEqual(5, s.survival.gear.loaded);
    try t.expectEqual(55, s.survival.gear.spare);
    try t.expectEqual(12, mission.hunters(s).count);
    try t.expect(!s.owner.dead and s.owner.health == 1);
}

test {
    _ = @import("../../tests/win_retry_test.zig");
}
