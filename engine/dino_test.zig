//! Exercise herd scheduling, growth, movement and continuation on small
//! maps where every row and waypoint has a known owner.
const std = @import("std");
const testing = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const sim = @import("dinos.zig");
const dt = @import("clock.zig").TICK;

fn plainMap() !void {
    const m = &park.world.get().map;
    const empty: [16 * 16]u8 = @splat(0);
    const deck: [16 * 16]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(17 * 17);
    try testing.expect(m.setHeights(&heights, 16, 2));
    try testing.expect(m.setCells(16, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.settle();
}

fn animal(number: usize) an.Dino {
    var d = sim.defaultRow();
    d.number = @floatFromInt(number);
    d.x = 7;
    d.z = 9;
    d.thirst_rate = 0.01;
    return d;
}

test "growth and death are handled before due, holes and next ID survive restore" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    {
        var batch = try sim.DinoBatch.empty(&.{});
        defer batch.deinit();
        var young = animal(1);
        young.growth = 0.99999;
        young.shown = 0.99999;
        const dimensions: [9]f64 = .{ 2, 1, 1, 4, 0.5, 3, 0.8, 1, 1 };
        _ = try batch.add(young, .{ .growth = .{ .body = dimensions } });
        _ = try batch.add(animal(2), .{});
        var old = animal(3);
        old.age = old.life;
        old.speed = 3;
        old.dflags = an.DF.DF_SICK;
        _ = try batch.add(old, .{});
        _ = try batch.add(animal(4), .{});
        try batch.remove(1);
        try batch.remove(3);
        try testing.expectError(error.InvalidDinoId, batch.remove(1));
        batch.begin(1, dt);
        const k = batch.kernel;
        try testing.expectEqualSlices(i32, &.{ 0, an.DE.DE_GREW, 2, an.DE.DE_END }, k.d_events.slice());
        try testing.expectEqualSlices(f32, &.{ 0, @floatCast(dt) }, k.d_due.slice());
        const grown = k.dinoRow(0);
        try testing.expectEqual(1, grown.growth);
        try testing.expectEqual(0.75, grown.trunk_half);
        try testing.expectEqual(4, grown.head_front);
        try testing.expectEqual(dt / 480, grown.hunger);
        try testing.expectEqual(0.01 * dt, grown.thirst);
        try testing.expectEqual(dt / 480, grown.age);
        const carcass = k.dinoRow(2);
        try testing.expect(carcass.has(sp.DEAD));
        try testing.expectEqual(0, carcass.speed);
        try testing.expectEqual(0, carcass.health);
        try testing.expectEqual(0, carcass.dflags);
        _ = try batch.walkRoutes(dt);
        try batch.writeState(&out.writer);
    }
    var copy = try sim.DinoBatch.restore(out.written());
    defer copy.deinit();
    try testing.expectEqual(4, copy.slots);
    try testing.expectEqual(2, copy.kernel.dinos.used);
    try testing.expect(copy.kernel.dinoAt(1) == null);
    try testing.expectEqual(1, try copy.add(animal(5), .{}));
    try testing.expectEqual(3, try copy.add(animal(6), .{}));
    try testing.expect(copy.kernel.dinoRow(2).has(sp.DEAD));
    for (2..13) |tick| copy.begin(tick, dt);
    const due = copy.kernel.d_due.slice();
    try testing.expectEqual(8, due.len);
    try testing.expectEqual(2, due[4]);
    try testing.expectApproxEqAbs(12 * dt, @as(f64, due[5]), 1e-6);
}
