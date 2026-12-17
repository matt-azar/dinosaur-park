const std = @import("std");
const t = std.testing;
const park = @import("park");
const scene = @import("scenario.zig");
const sim = @import("simulation.zig");
const Simulation = sim.Simulation;
const Capture = @import("format.zig").Capture;
const Catalog = @import("catalog.zig").Catalog;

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
            const n = @import("stock_birth.zig").census(&s.population.?.herd);
            try t.expectEqual(100, n.dinosaurs);
            try t.expectEqual(33, n.stock);
            try t.expectEqual(132 + 38 * 192, s.scenario.spawn);
            try t.expectEqual(44 + 146 * 192, s.scenario.goal);
            try t.expectApproxEqAbs(@as(f64, 58.43619), scene.marker(&s).?.y, 0.001);
            try t.expectApproxEqAbs(@as(f64, 267.23553), s.population.?.herd.kernel.dinoRow(0).x, 0.001);
        } else if (!def.id.mission()) {
            try t.expectEqual(def.money, s.economy.?.cash);
            try t.expectEqual(def.fee, s.economy.?.prices.fee);
            try t.expectEqual(def.id == .breakout, @import("exercise.zig").progress(&s).loose > 0);
        }
        try s.step();
        try t.expectEqual(0, s.time.tick);
        try t.expectError(error.ScenarioPaused, s.submit(.{ .open = false }));
        try s.submit(.{ .scenario = .begin });
        try s.step();
        try t.expectEqual(1, s.scenario.elapsed);
        try t.expectEqual(.running, s.scenario.status);
        var line: [180]u8 = undefined;
        try t.expect(scene.line(&s, &line).len > 0);
        try t.expectEqual(def.id.mission() and def.id != .pig, scene.marker(&s) != null);
    }
}

const HZ = @import("clock.zig").HZ;
const mission = @import("mission.zig");
const exercise = @import("exercise.zig");
const owner = @import("owner.zig");

const Fixture = struct {
    bytes: []const u8,
    s: Simulation,
    fn init(id: scene.Id, editor: bool) !Fixture {
        var catalog = try Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const island = try scene.start(t.allocator, &catalog, id, editor);
        errdefer t.allocator.free(island.bytes);
        const s = try Simulation.init(try Capture.parse(island.bytes), t.allocator);
        return .{ .bytes = island.bytes, .s = s };
    }
    fn deinit(self: *Fixture) void {
        self.s.deinit();
        t.allocator.free(self.bytes);
        park.world.shutdown();
    }
    fn restart(self: *Fixture) !void {
        const bytes = try self.s.checkpoint(t.allocator);
        self.s.deinit();
        t.allocator.free(self.bytes);
        self.bytes = bytes;
        self.s = try Simulation.init(try Capture.parse(bytes), t.allocator);
    }
};

test "scenario editor preserves the controlled animals and runs only on Begin" {
    for ([_]scene.Id{ .rex, .pig, .cull, .stray, .summit, .apex }) |id| {
        var game = try Fixture.init(id, true);
        defer game.deinit();
        const s = &game.s;
        try s.step();
        try t.expectEqual(0, s.time.tick);
        if (id.mission()) {
            if (s.scenario.subject) |h| try t.expectError(error.MissionAnimalRequired, s.submit(.{ .remove = h }));
            if (id == .pig) try t.expectError(error.MissionAnimalRequired, s.submit(.{ .scenario = .{ .remove_stock = s.scenario.stock } }));
            try s.submit(.{ .scenario = .clear });
            const n = @import("stock_birth.zig").census(&s.population.?.herd);
            try t.expectEqual(@as(usize, if (id == .summit or id == .cull) 0 else 1), n.dinosaurs + n.stock);
            try s.submit(.{ .scenario = .{ .spawn = s.scenario.spawn } });
            if (id == .summit or id == .stray) try s.submit(.{ .scenario = .{ .goal = s.scenario.goal } });
        } else try t.expectEqual(10_000_000, s.economy.?.cash);
        try game.restart();
        try s.submit(.{ .scenario = .playtest });
        try t.expect(s.scenario.practice);
        if (!id.mission()) try t.expectEqual(id.definition().money, s.economy.?.cash);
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
                while (scene.marker(s)) |mark| {
                    s.owner.x = mark.x;
                    s.owner.z = mark.z;
                    try s.submit(.{ .scenario = .relocate });
                }
            },
            .rex => {
                const hero = scene.body(s).?;
                s.scenario.runner.x = hero.x + 2;
                s.scenario.runner.z = hero.z;
                try s.submit(.{ .scenario = .{ .input = .{ .yaw = std.math.pi / 2.0, .ticks = 0 } } });
                try s.submit(.{ .scenario = .catch_owner });
            },
            .pig => {
                try s.submit(.{ .scenario = .view });
                try t.expect(s.scenario.first);
                try s.submit(.{ .scenario = .{ .input = .{ .forward = 1, .ticks = 1 } } });
                try s.step();
                try t.expectEqual(0, s.scenario.input.ticks);
                s.scenario.elapsed = @import("economy.zig").dayTicks(s.catalog.?.data()) - 1;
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
