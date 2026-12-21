//! Small maps with known answers independent of the recorded game queries.
const std = @import("std");
const testing = std.testing;
const map = @import("park").map;
const routes = @import("routes.zig");

fn plainMap() !map.Map {
    var m: map.Map = undefined;
    m.init();
    errdefer m.deinit();
    const empty: [25]u8 = @splat(0);
    const deck: [25]f32 = @splat(0);
    try testing.expect(m.setCells(5, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    return m;
}

test "both endpoints, same cell, outside map and invalid weights" {
    var m = try plainMap();
    defer m.deinit();
    var search: routes.Search = .{};
    defer search.deinit();
    try testing.expectEqualSlices(i32, &.{ 0, 6, 12, 18, 24 }, try search.find(&m, .dinosaur, 0, 24, 1));
    try testing.expectEqual(5, search.expanded());
    try testing.expectEqualSlices(i32, &.{12}, try search.find(&m, .bus, 12, 12, 12));
    try testing.expectEqual(0, search.expanded());
    try testing.expectError(error.InvalidEndpoint, search.find(&m, .vehicle, -1, 0, 12));
    try testing.expectError(error.InvalidEndpoint, search.find(&m, .bus, 0, 25, 12));
    try testing.expectError(error.InvalidWeight, search.find(&m, .bus, 0, 1, 0));
    try testing.expectError(error.InvalidWeight, search.find(&m, .vehicle, 0, 1, 1001));
    try testing.expectError(error.InvalidWeight, search.find(&m, .dinosaur, 0, 1, 2));
}

test "replacing a map at the same address clears the road cache" {
    var m: map.Map = undefined;
    m.init();
    var search: routes.Search = .{};
    try testing.expectError(error.InvalidRouteMap, search.find(&m, .vehicle, 0, 1, 1));
    m.deinit();

    for ([_]usize{ 5, 15 }) |row| {
        m = try plainMap();
        defer m.deinit();
        defer search.deinit();
        try testing.expect(search.scratch.far_of == null);
        for (row..row + 5) |i| _ = m.setCell(@intCast(i), map.ROAD, 0, 0, 0, false);
        const path = try search.find(&m, .vehicle, 10, 14, 12);
        try testing.expectEqual(@as(i32, @intCast(row + 2)), path[2]);
    }
}

test "a gate admits only vehicles and removing a fence reconnects regions" {
    var m = try plainMap();
    defer m.deinit();
    var search: routes.Search = .{};
    defer search.deinit();
    const across = [_]i32{ 10, 11, 12, 13, 14 };
    try testing.expectEqualSlices(i32, &across, try search.find(&m, .dinosaur, 10, 14, 1));
    for (0..5) |z| try testing.expect(m.setEdge(1, @intCast(z * 6 + 2), map.FENCE_BASIC));
    try testing.expectEqual(0, (try search.find(&m, .vehicle, 10, 14, 12)).len);
    m.setGates(&.{2 | 2 << 12 | 1 << 24});
    try testing.expectEqualSlices(i32, &across, try search.find(&m, .vehicle, 10, 14, 12));
    try testing.expectEqual(0, (try search.find(&m, .bus, 10, 14, 12)).len);
    try testing.expectEqual(0, (try search.find(&m, .dinosaur, 10, 14, 1)).len);
    try testing.expectEqual(0, search.expanded());
    try testing.expect(m.setEdge(1, 14, map.FENCE_NONE));
    try testing.expectEqualSlices(i32, &across, try search.find(&m, .dinosaur, 10, 14, 1));
    try testing.expectEqualSlices(i32, &across, try search.find(&m, .bus, 10, 14, 12));
}

test "a path cannot squeeze diagonally between water and a building" {
    var m = try plainMap();
    defer m.deinit();
    var search: routes.Search = .{};
    defer search.deinit();
    _ = m.setCell(1, map.WATER, 0, 0, 0, false);
    _ = m.setCell(5, map.BUILT, 0, 0, 0, false);
    inline for (.{ .vehicle, .bus, .dinosaur }) |kind| {
        try testing.expectEqual(0, (try search.find(&m, kind, 0, 6, 1)).len);
    }
    _ = m.setCell(1, map.WATER | map.ROAD, map.BRIDGE_ROAD, 0, 3, false);
    try testing.expectEqualSlices(i32, &.{ 0, 1, 6 }, try search.find(&m, .vehicle, 0, 6, 12));
    try testing.expectEqual(0, (try search.find(&m, .dinosaur, 0, 6, 1)).len);
}

test "road edits refresh the distance cache and weights can favor a detour" {
    var m = try plainMap();
    defer m.deinit();
    var search: routes.Search = .{};
    defer search.deinit();
    const straight = [_]i32{ 10, 11, 12, 13, 14 };
    try testing.expectEqualSlices(i32, &straight, try search.find(&m, .vehicle, 10, 14, 12));
    for (5..10) |i| _ = m.setCell(@intCast(i), map.ROAD, 0, 0, 0, false);
    try testing.expectEqualSlices(i32, &.{ 10, 6, 7, 8, 9, 14 }, try search.find(&m, .vehicle, 10, 14, 1000));
    try testing.expectEqual(m.road_rev, search.scratch.far_rev);
    try testing.expectEqualSlices(i32, &straight, try search.find(&m, .vehicle, 10, 14, 1));
    for (5..10) |i| _ = m.setCell(@intCast(i), 0, 0, 0, 0, false);
    try testing.expectEqualSlices(i32, &straight, try search.find(&m, .vehicle, 10, 14, 1000));

    // A building at (2,1) makes the cell at (2,2) cost twice as much to
    // drive onto, so the vehicle takes two diagonal steps past it.
    _ = m.setCell(7, map.BUILT, 0, 0, 0, false);
    const detour = try search.find(&m, .bus, 10, 14, 12);
    try testing.expect(std.mem.indexOfScalar(i32, detour, 12) == null);
    try testing.expectEqual(5, detour.len);
    try testing.expectEqualSlices(i32, &straight, try search.find(&m, .dinosaur, 10, 14, 1));
    _ = m.setCell(12, map.ROAD, 0, 0, 0, false);
    try testing.expectEqualSlices(i32, &straight, try search.find(&m, .bus, 10, 14, 12));
}

test "replay rejects malformed records and changes to a captured answer" {
    var m = try plainMap();
    defer m.deinit();
    const alloc = testing.allocator;
    // One diagonal from 0 to 6. Record the path separately from the query.
    var bytes: [45]u8 = @splat(0);
    bytes[0] = 1; // count
    bytes[12] = 6; // goal
    bytes[16] = 1; // weight
    bytes[20] = 2; // expanded
    bytes[24] = 2; // length
    std.mem.writeInt(u64, bytes[28..36], @bitCast(@as(f64, std.math.sqrt2)), .little);
    bytes[40] = 6;
    const valid = bytes[0..44];
    try routes.verify(&m, valid, alloc);
    try testing.expectError(error.TrailingRouteData, routes.verify(&m, &bytes, alloc));
    for (0..44) |length| {
        const failure = if (length < 36) error.InvalidRouteCount else error.InvalidRouteLength;
        try testing.expectError(failure, routes.verify(&m, bytes[0..length], alloc));
    }
    bytes[0] = 0;
    try testing.expectError(error.InvalidRouteCount, routes.verify(&m, valid, alloc));
    bytes[0] = 1;
    bytes[4] = 3;
    try testing.expectError(error.InvalidRouteKind, routes.verify(&m, valid, alloc));
    bytes[4] = 0;
    bytes[40] = 5;
    try testing.expectError(error.RouteMismatch, routes.verify(&m, valid, alloc));
    bytes[40] = 6;
    bytes[20] = 3;
    try testing.expectError(error.RouteMismatch, routes.verify(&m, valid, alloc));
    bytes[20] = 2;
    bytes[28] ^= 1;
    try testing.expectError(error.RouteMismatch, routes.verify(&m, valid, alloc));
    std.mem.writeInt(u64, bytes[28..36], @bitCast(std.math.nan(f64)), .little);
    try testing.expectError(error.InvalidRouteCost, routes.verify(&m, valid, alloc));
}

test "a wader crosses water inside its region but never lands on another" {
    var m = try plainMap();
    defer m.deinit();
    var search: routes.Search = .{};
    defer search.deinit();
    // Water down the middle column splits the map into two regions.
    for (0..5) |z| try testing.expect(m.setCell(@intCast(z * 5 + 2), map.WATER, 0, 0, 0, false));
    m.settle();
    const left = m.regionOf(0, 2);
    try testing.expect(left >= 0 and left != m.regionOf(4, 2));
    const wet: map.Wet = .{ .wade = 1, .region = left };
    // Dry only, the water is no route at all.
    try testing.expectEqual(0, (try search.find(&m, .dinosaur, 10, 12, 1)).len);
    try testing.expectEqualSlices(i32, &.{ 10, 11, 12 }, try search.findWet(&m, .dinosaur, 10, 12, 1, wet));
    try testing.expectEqual(0, (try search.findWet(&m, .dinosaur, 10, 14, 1, wet)).len);
    // The walker steps into the water and back, never onto the far bank.
    try testing.expect(m.wetStep(wet, 1, 2, 2, 2));
    try testing.expect(m.wetStep(wet, 2, 2, 1, 2));
    try testing.expect(!m.wetStep(wet, 2, 2, 3, 2));
    try testing.expect(!m.wetStep(wet, 2, 2, 3, 3));
    // Too deep for it: water above its reach is shut.
    m.water_level = 2;
    try testing.expect(!m.wetStep(wet, 1, 2, 2, 2));
    try testing.expect(m.wetStep(.{ .swims = true, .region = left }, 1, 2, 2, 2));
}
