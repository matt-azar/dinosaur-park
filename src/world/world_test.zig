//! A two-by-two park written byte by byte, independent of the game capture.
const std = @import("std");
const map = @import("park").map;
const load = @import("world.zig").load;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const expectError = testing.expectError;

fn put(bytes: []u8, at: usize, comptime T: type, value: T) void {
    const UInt = if (@sizeOf(T) == 4) u32 else u64;
    std.mem.writeInt(UInt, bytes[at..][0..@sizeOf(T)], @bitCast(value), .little);
}

// Two-meter cells at elevation 1. There is a footbridge over a road, an open
// gate across a horizontal fence, a vertical fence and a building with stairs.
fn sample() [284]u8 {
    var b: [284]u8 = @splat(0);
    put(&b, 0, u32, 2);
    put(&b, 8, i32, -1);
    put(&b, 12, u32, 1); // one bus link, one hand gate, one open gate
    put(&b, 16, u32, 1);
    put(&b, 20, u32, 1);
    put(&b, 24, f64, 2);
    put(&b, 40, u32, 1); // one probe
    put(&b, 44, u32, 4); // cells per grass block
    put(&b, 48, f64, 2);
    put(&b, 56, f64, 0.55);
    put(&b, 64, f64, 0.9);
    for (0..9) |i| put(&b, 72 + 4 * i, f32, 1);
    b[108 + 2] = 1; // water
    b[112] = 1; // path
    b[112 + 1] = 1;
    b[116 + 1] = 1; // road
    b[120 + 3] = 1; // track
    b[124 + 3] = 1; // track center
    b[128 + 1] = 9; // pedestrian overpass
    b[132 + 2] = 2; // giant tree
    b[136 + 1] = 1; // bollard
    b[140 + 3] = 2; // building
    put(&b, 144 + 4, f32, 5); // deck
    put(&b, 160, f32, 0.25); // litter
    put(&b, 176, f32, 3); // last cut
    put(&b, 180 + 8, f32, 2400); // horizontal
    put(&b, 204 + 4, f32, 400); // vertical
    b[228 + 2] = 1; // high-security
    put(&b, 240, i64, 4096); // hand gate
    put(&b, 248, i64, 4096); // open gate
    put(&b, 256, i32, 1); // bus link
    put(&b, 268, f64, 1); // ground and road at cell 0, region 0
    put(&b, 276, f64, 1);
    return b;
}

test "all map layers survive unaligned input, release of the bytes and a region flood" {
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    var bytes = [_]u8{0} ++ sample();
    try load(&m, bytes[1..], testing.allocator);
    @memset(&bytes, 0);
    try expectEqual(2, m.n);
    try expectEqual(5, m.groundY(3, 1));
    try expectEqual(1, m.roadY(3, 1));
    try expectEqual(1, m.groundY(-1, 9));
    try expect(m.isWater(0, 1) and m.isGiant(0, 1));
    try expect(m.isRoad(1, 0) and m.isPath(1, 0) and m.hasBollard(1, 0));
    try expect(!m.isVisitorCell(1, 0) and m.isStaffCell(1, 0));
    try expect(m.isTrack(1, 1) and m.isBuilt(1, 1) and m.flags[3] & map.TRACK_MID != 0);
    try expectEqual(1, m.hole[3]);
    try expectEqual(map.FENCE_HIGH, m.fenceBetween(0, 0, 0, 1));
    try expectEqual(map.FENCE_BASIC, m.fenceBetween(0, 0, 1, 0));
    try expect(m.gateBetween(0, 0, 0, 1) and m.open_h[2] == 1);
    try expectEqual([2]i32{ 0, -1 }, m.gate);
    try testing.expectEqualSlices(i32, &.{1}, m.links.items());
    try expectEqual(0, m.regionAt(0, 0));
    try expectEqual(1, m.regionAt(1, 0));
    try expectEqual(-1, m.regionAt(0, 1));
    try expectEqual(0.25, m.upkeep.litter.values[0]);
    try expectEqual(0.5, m.upkeep.length(0, 4));
    try expectError(error.MapNotEmpty, load(&m, bytes[1..], testing.allocator));
}

test "malformed map sections fail before allocation" {
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    const data = sample();
    var empty = std.heap.FixedBufferAllocator.init(&.{});
    const alloc = empty.allocator();
    for (0..data.len) |length| try expectError(error.WrongMapLength, load(&m, data[0..length], alloc));
    try expectError(error.WrongMapLength, load(&m, &(data ++ [_]u8{0}), alloc));
    const Case = struct { at: usize, value: u32, failure: anyerror };
    for ([_]Case{
        .{ .at = 0, .value = 0, .failure = error.InvalidMapDimensions },
        .{ .at = 0, .value = 1025, .failure = error.InvalidMapDimensions },
        .{ .at = 4, .value = 4, .failure = error.InvalidMapHeader },
        .{ .at = 16, .value = 13, .failure = error.InvalidMapHeader },
        .{ .at = 28, .value = 0x7ff00000, .failure = error.InvalidCellSize },
        .{ .at = 40, .value = 129, .failure = error.InvalidMapHeader },
        .{ .at = 44, .value = 0, .failure = error.InvalidMapDimensions },
        .{ .at = 72, .value = 0x7fc00000, .failure = error.InvalidMapFloat },
        .{ .at = 108, .value = 2, .failure = error.InvalidMapFlag },
        .{ .at = 128, .value = 4, .failure = error.InvalidBridge },
        .{ .at = 240, .value = 2, .failure = error.InvalidGate },
        .{ .at = 248, .value = (1 << 24) | (2 << 12), .failure = error.InvalidGate },
        .{ .at = 256, .value = 4, .failure = error.InvalidBusLink },
        .{ .at = 260, .value = 4, .failure = error.InvalidMapProbe },
    }) |case| {
        var bytes = data;
        put(&bytes, case.at, u32, case.value);
        try expectError(case.failure, load(&m, &bytes, alloc));
    }
    try expect(!m.hasCells() and !m.hasHeights());
}

test "meter-based spatial index bounds are enforced before allocation" {
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    var empty = std.heap.FixedBufferAllocator.init(&.{});
    var bytes = sample();
    for ([_]f64{ 0.009, 32.1, std.math.nan(f64) }) |cell| {
        put(&bytes, 24, f64, cell);
        try expectError(error.InvalidCellSize, load(&m, &bytes, empty.allocator()));
    }
    put(&bytes, 0, u32, 1024);
    put(&bytes, 24, f64, 4.01);
    try expectError(error.InvalidCellSize, load(&m, &bytes, empty.allocator()));
    put(&bytes, 24, f64, 4.0);
    try expectError(error.WrongMapLength, load(&m, &bytes, empty.allocator()));
    try expect(!m.hasCells() and !m.hasHeights());
}

test "mismatches in either height or region leave the map empty for a retry" {
    var m: map.Map = undefined;
    m.init();
    defer m.deinit();
    for ([_]usize{ 264, 268, 276 }) |at| {
        var bad = sample();
        bad[at] = 1;
        try expectError(error.MapProbeMismatch, load(&m, &bad, testing.allocator));
        try expect(!m.hasCells() and !m.hasHeights());
    }
    try load(&m, &sample(), testing.allocator);
}

test "MAP1 in-place damage and a partial grass block match a fresh bake" {
    const park = @import("park");
    const edit = @import("edit.zig");
    const fence = @import("edit_fence.zig");
    const services = @import("../game/visitors/services.zig");
    const Simulation = @import("../game/simulation/simulation.zig").Simulation;
    const a = testing.allocator;
    park.world.reset();
    defer park.world.shutdown();
    var g = try @import("world_grid.zig").Grid.init(a, 5, 2, 0);
    defer g.deinit();
    const horizontal = fence.Edge{ .x = 4, .z = 4, .axis = .x };
    const vertical = fence.Edge{ .x = 3, .z = 2, .axis = .z };
    horizontal.hp(&g).* = 400;
    vertical.hp(&g).* = 2400;
    vertical.kind(&g).* = 1;
    g.hand = &.{vertical.id()};
    const original = try g.bake(a, &park.world.get().map);
    defer a.free(original);
    var s = Simulation{
        .allocator = a,
        .time = .{},
        .input = .{ .kind = .save, .seed = 1, .tick = 0, .graph_version = 0, .time = .{}, .map = original, .guests = &.{}, .routes = &.{} },
        .visitors = try @import("../game/visitors/guests.zig").GuestBatch.empty(0),
        .scenery = try @import("../presentation/scenery.zig").Scenery.init(a, "\x00\x00\x00\x00"),
        .population = null,
    };
    defer s.deinit();
    s.catalog = try @import("../integration/catalog.zig").Catalog.defaults(a);
    try edit.damageFence(&s, horizontal, 15);
    try edit.damageFence(&s, vertical, 71);
    try services.mow(&s, 24);
    horizontal.hp(&g).* -= 15;
    vertical.hp(&g).* -= 71;
    g.cuts[3] = @floatCast(services.growingClock(&s));
    const planes = @import("../game/staff/operation_fence.zig").Planes.read(s.input.map);
    try expectEqual(385, planes.health(horizontal.index(5)));
    try expectEqual(2329, planes.health(planes.len + vertical.index(5)));
    try expectEqual(1, planes.kinds[planes.len + vertical.index(5)]);
    try expectEqual(8, fence.Site.read(s.input.map).manual.len);
    var fresh: map.Map = undefined;
    fresh.init();
    defer fresh.deinit();
    const expected = try g.bake(a, &fresh);
    defer a.free(expected);
    try testing.expectEqualSlices(u8, expected, s.input.map);
}
