const std = @import("std");
const t = std.testing;
const park = @import("park");
const g = park.guests;
const map = park.map;
const GuestBatch = @import("guests.zig").GuestBatch;
const continueWalks = @import("guest_routes.zig").continueWalks;
const dt = @import("../../integration/clock.zig").TICK;
const n = 40;

fn setup(count: usize) !GuestBatch {
    const m = &park.world.get().map;
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, n, 2));
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    var b: GuestBatch = .{
        .kernel = undefined,
        .traffic = .init(),
        .version = 9,
        .slots = count,
        .starts = 3,
        .budget = 8,
        .every = 1,
        .space = 0.6,
        .most = 0.36,
    };
    b.kernel.init();
    for (0..count) |_| {
        const id = b.kernel.add();
        b.kernel.setFlag(id, g.IN_PARK, 1);
        b.kernel.place(id, &.{ .x = 3, .y = 1, .z = 5 });
    }
    return b;
}

fn advance(batch: *GuestBatch) usize {
    var events = batch.tickEvents(dt);
    defer events.deinit();
    return continueWalks(batch, events.steps.items());
}

test "the walk uses a bridge only lengthwise, stays behind the fence and follows the deck" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..9) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH | map.WATER, map.BRIDGE_FOOT, 0, 4, false);
    _ = m.setCell(n + 2, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2, map.PATH, 0, 0, 0, false);
    try t.expect(m.setEdge(1, 2 * (n + 1) + 5, map.FENCE_BASIC));
    const k = &b.kernel;
    k.setOpening(0, 1);
    try t.expectEqual(1, advance(&b));
    try t.expect(!k.crowd[0].opening);
    try t.expectEqualSlices(f32, &.{ 5, 5, 7, 5, 9, 5 }, k.routes[0].pts[0..6]);
    try t.expectEqual(3, k.getF(0, g.SX));
    try t.expectEqual(9, k.getF(0, g.ROUTE_VER));
    var deck = false;
    var again = false;
    for (1..100) |tick| {
        park.world.get().tick = tick;
        const before = k.getF(0, g.SX);
        if (advance(&b) == 1) again = true;
        const x = k.getF(0, g.SX);
        try t.expect(@abs(x - before) <= 1.4 * dt + 1e-12);
        try t.expect(x >= 3 and x <= 9);
        try t.expectEqual(m.groundY(x, 5), k.getF(0, g.SY));
        if (k.getF(0, g.SY) > 3.5) deck = true;
    }
    try t.expect(deck and again);
}

test "walks prefer a quieter destination and preserve party links and offsets" {
    defer park.world.shutdown();
    var b = try setup(3);
    defer b.deinit();
    const m = &park.world.get().map;
    for (0..5) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    const k = &b.kernel;
    k.place(0, &.{ .x = 5.25, .y = 1, .z = 5.5 });
    k.setFlag(0, g.GROUP, 1);
    k.setF(1, g.LEADER, 0);
    k.setFlag(2, g.FROZEN, 1);
    k.place(2, &.{ .x = 1, .y = 1, .z = 5 });
    try t.expectEqual(1, advance(&b));
    try t.expectEqualSlices(f32, &.{ 7.25, 5.5, 9.25, 5.5 }, k.routes[0].pts[0..4]);
    try t.expectEqual(0, k.getF(1, g.LEADER));
    try t.expectEqual(0, k.routes[1].left());
    try t.expectEqual(0, k.routes[2].left());
}

test "a path closure cancels the obsolete route without jumping or crossing a bollard" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    for (1..4) |x| _ = m.setCell(@intCast(2 * n + x), map.PATH, 0, 0, 0, false);
    try t.expectEqual(1, advance(&b));
    _ = m.setCell(2 * n + 2, map.PATH | map.BOLLARD, 0, 0, 0, false);
    b.version += 1;
    try t.expectEqual(0, advance(&b));
    try t.expectEqual(0, b.kernel.routes[0].left());
    try t.expectEqual(3, b.kernel.getF(0, g.SX));
    try t.expectEqual(g.S_PAUSE, g.int(b.kernel.getF(0, g.STATE)));
    try t.expect(b.kernel.getF(0, g.WAIT) > 0);
    _ = m.setCell(2 * n + 2, map.PATH, 0, 0, 0, false);
    var renewed: usize = 0;
    for (0..32) |_| renewed += advance(&b);
    try t.expectEqual(1, renewed);
}

test "a new walk crosses a road without stopping on it and yields at the curb" {
    defer park.world.shutdown();
    var b = try setup(1);
    defer b.deinit();
    const m = &park.world.get().map;
    _ = m.setCell(2 * n + 1, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH | map.ROAD, 0, 0, 0, false);
    _ = m.setCell(2 * n + 3, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 4, map.PATH | map.ROAD, 0, 0, 0, false);
    b.traffic = .fromSlice(&.{ 5, 1, 0, 4, 1 });
    try t.expectEqual(1, advance(&b));
    try t.expectEqual(2, b.kernel.routes[0].left());
    for (0..10) |_| try t.expectEqual(0, advance(&b));
    try t.expectEqual(3, b.kernel.getF(0, g.SX));
    try t.expectApproxEqAbs(10 * dt, b.kernel.getF(0, g.CURB_WAIT), 1e-12);
    b.traffic.resize(0);
    _ = advance(&b);
    try t.expect(b.kernel.getF(0, g.SX) > 3);
    try t.expectEqual(0, b.kernel.getF(0, g.CURB_WAIT));
}

test "no navigation decisions for passengers, service, followers, patients or departures" {
    defer park.world.shutdown();
    var b = try setup(2);
    defer b.deinit();
    const m = &park.world.get().map;
    _ = m.setCell(2 * n + 1, map.PATH, 0, 0, 0, false);
    _ = m.setCell(2 * n + 2, map.PATH, 0, 0, 0, false);
    const k = &b.kernel;
    const events = [_]i32{ 0, g.ARRIVED, 0, g.WAITED, 0, g.REROUTE };
    for ([_]i64{ g.S_USE, g.S_QUEUE, g.S_RIDE, g.S_WAIT_BUS, g.S_DOWN, g.S_LEAVE, g.S_FLEE }) |state| {
        k.setF(0, g.STATE, @floatFromInt(state));
        try t.expectEqual(0, continueWalks(&b, &events));
        try t.expectEqual(state, g.int(k.getF(0, g.STATE)));
    }
    k.setF(0, g.STATE, g.S_WALK);
    for ([_]i64{ g.HIDDEN, g.BUS_WALK, g.FROZEN, g.DEAD, g.DOWN, g.NO_NEEDS }) |flag| {
        k.setFlag(0, flag, 1);
        try t.expectEqual(0, continueWalks(&b, &events));
        k.setFlag(0, flag, 0);
    }
    for ([_]i64{ g.LEADER, g.STANDBY }) |field| {
        k.setF(0, field, 1);
        try t.expectEqual(0, continueWalks(&b, &events));
        try t.expectEqual(1, k.getF(0, field));
        k.setF(0, field, -1);
    }
    k.remove(1);
    try t.expectEqual(0, continueWalks(&b, &.{ -1, g.ARRIVED, 1, g.WAITED, 10000, g.WAITED, 0 }));
    try t.expectEqual(0, k.routes[0].left());
    try t.expectEqual(1, continueWalks(&b, &events));
}

test "a restart partway through a walk preserves future choices without saving search data" {
    defer park.world.shutdown();
    var b = try setup(2);
    defer b.deinit();
    const world = park.world.get();
    world.seed = 73;
    for (0..n * n) |i| _ = world.map.setCell(@intCast(i), map.PATH, 0, 0, 0, false);
    b.kernel.place(0, &.{ .x = 43, .y = 1, .z = 41 });
    b.kernel.place(1, &.{ .x = 79, .y = 1, .z = 79 });
    for (0..75) |i| {
        world.tick = i;
        _ = advance(&b);
    }
    var state = std.Io.Writer.Allocating.init(t.allocator);
    defer state.deinit();
    try b.writeState(&state.writer);
    var copy = try GuestBatch.restore(state.written());
    defer copy.deinit();
    var walks: usize = 0;
    for (75..500) |i| {
        world.tick = i;
        const started = advance(&b);
        try t.expectEqual(started, advance(&copy));
        walks += started;
    }
    try t.expect(walks >= 2);
    var straight = std.Io.Writer.Allocating.init(t.allocator);
    defer straight.deinit();
    var resumed = std.Io.Writer.Allocating.init(t.allocator);
    defer resumed.deinit();
    try b.writeState(&straight.writer);
    try copy.writeState(&resumed.writer);
    try t.expectEqualSlices(u8, straight.written(), resumed.written());
}
