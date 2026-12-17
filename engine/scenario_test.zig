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
