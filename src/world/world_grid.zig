//! Editable source data for one MAP1. The native map derives its movement
//! flags, heights, regions, gates and connectivity from these planes.
const std = @import("std");
const park = @import("park");
const world = @import("world.zig");
const Allocator = std.mem.Allocator;

pub const Grid = struct {
    arena: std.heap.ArenaAllocator,
    h: world.Header,
    heights: []f32 = &.{},
    water: []u8 = &.{},
    path: []u8 = &.{},
    road: []u8 = &.{},
    track: []u8 = &.{},
    mid: []u8 = &.{},
    bridge: []u8 = &.{},
    tree: []u8 = &.{},
    bollard: []u8 = &.{},
    built: []u8 = &.{},
    deck: []f32 = &.{},
    litter: []f32 = &.{},
    cuts: []f32 = &.{},
    hp_h: []f32 = &.{},
    hp_v: []f32 = &.{},
    kind_h: []u8 = &.{},
    kind_v: []u8 = &.{},
    hand: []const i64 = &.{},
    opened: []const i64 = &.{},
    links: []const i32 = &.{},
    // Draft-only record of grading included in the price of a bridge.
    // Explicit sculpting before or after it must still be billed.
    bank_grades: std.AutoHashMapUnmanaged(usize, struct { before: f32, after: f32 }) = .empty,

    comptime {
        for (std.meta.fieldNames(Grid)) |name| {
            const T = @FieldType(Grid, name);
            if ((T == []f32 or T == []u8) and !@hasField(@TypeOf(world.layers), name))
                @compileError("Missing MAP1 layer " ++ name);
        }
    }

    pub fn init(allocator: Allocator, n: u32, cell: f64, level: f64) !Grid {
        if (n == 0 or n > 1024) return error.InvalidMapDimensions;
        const header: world.Header = .{
            .n = n,
            .entrance = -1,
            .entrance2 = -1,
            .links = 0,
            .hand = 0,
            .opened = 0,
            .cell = cell,
            .level = level,
            .probes = @min(65, n * n),
            // scripts/world/grounds.gd
            .block_size = 4,
            .grow_days = 2,
            .untidy_from = 0.55,
            .untidy_full = 0.9,
        };
        try header.check(header.byteLength());
        return blank(allocator, header);
    }

    /// Make an editable copy of the source layers already validated by
    /// world.load. The native flags alone cannot recover a fence's health,
    /// a missing fence, or the manual state of a closed gate.
    pub fn restore(allocator: Allocator, section: []const u8) !Grid {
        var in = std.Io.Reader.fixed(section);
        const h = try in.takeStruct(world.Header, .little);
        try h.check(section.len);
        var result = try blank(allocator, h);
        errdefer result.deinit();
        const a = result.arena.allocator();
        inline for (world.layer_names) |name| {
            const values = @field(result, name);
            if (@TypeOf(values) == []u8)
                @memcpy(values, try in.take(values.len))
            else
                try in.readSliceEndian(f32, values, .little);
        }
        result.hand = try in.readSliceEndianAlloc(a, i64, h.hand, .little);
        result.opened = try in.readSliceEndianAlloc(a, i64, h.opened, .little);
        result.links = try in.readSliceEndianAlloc(a, i32, h.links, .little);
        if (in.bufferedLen() != h.probes * @sizeOf(world.Probe)) return error.WrongMapLength;
        return result;
    }

    fn blank(allocator: Allocator, h: world.Header) !Grid {
        var grid: Grid = .{ .arena = .init(allocator), .h = h };
        errdefer grid.deinit();
        const a = grid.arena.allocator();
        inline for (world.layer_names) |name| {
            const layer = @field(world.layers, name);
            const values = try a.alloc(layer.Element(), layer.count(h));
            @memset(values, 0);
            @field(grid, name) = values;
        }
        return grid;
    }

    pub fn deinit(self: *Grid) void {
        self.arena.deinit();
        self.* = undefined;
    }

    /// Use the game's four-corner water test. The terrain mesh itself
    /// interpolates the two triangles and can cross sea level inside a cell.
    pub fn height(self: *const Grid, index: usize) f64 {
        const step = self.h.n + 1;
        const i = index + index / self.h.n;
        const hs = self.heights;
        return (@as(f64, hs[i]) + hs[i + 1] + hs[i + step] + hs[i + step + 1]) * 0.25;
    }

    pub fn updateWater(self: *Grid) void {
        for (self.water, 0..) |*value, index| value.* = @intFromBool(self.height(index) < self.h.level);
    }

    /// Return a portable section and its settled map. The caller supplies
    /// an initialized empty destination and owns the returned bytes.
    pub fn bake(self: *const Grid, allocator: Allocator, map: *park.map.Map) ![]u8 {
        var h = self.h;
        if (self.hand.len > self.hp_h.len * 2 or self.opened.len > self.hp_h.len * 2 or
            self.links.len > self.path.len) return error.InvalidMapHeader;
        h.hand = @intCast(self.hand.len);
        h.opened = @intCast(self.opened.len);
        h.links = @intCast(self.links.len);
        const bytes = try allocator.alloc(u8, h.byteLength());
        errdefer allocator.free(bytes);
        var out = std.Io.Writer.fixed(bytes);
        try out.writeStruct(h, .little);
        inline for (world.layer_names) |name| {
            const values = @field(self, name);
            if (@TypeOf(values) == []u8)
                try out.writeAll(values)
            else
                try out.writeSliceEndian(u32, @ptrCast(values), .little);
        }
        try out.writeSliceEndian(i64, self.hand, .little);
        try out.writeSliceEndian(i64, self.opened, .little);
        try out.writeSliceEndian(i32, self.links, .little);
        for (0..h.probes) |i| {
            const at = i * (self.water.len - 1) / @max(1, h.probes - 1);
            try out.writeStruct(world.Probe{ .at = @intCast(at), .region = 0, .ground = 0, .road = 0 }, .little);
        }
        if (out.buffered().len != bytes.len) return error.WrongMapLength;
        try world.finish(map, bytes, allocator);
        return bytes;
    }
};

test "MAP1 layers retain the original wire order and fence offset" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 4, 2, 0);
    defer g.deinit();
    @memset(g.heights, 3.5);
    g.water[0] = 1;
    g.path[1] = 1;
    g.road[2] = 1;
    g.track[3] = 1;
    g.mid[4] = 1;
    g.bridge[5] = 9;
    g.tree[6] = 2;
    g.bollard[7] = 1;
    g.built[8] = 2;
    g.deck[5] = 4;
    g.litter[9] = 0.25;
    g.cuts[0] = 0.75;
    g.hp_h[10] = 100;
    g.hp_v[11] = 70;
    g.kind_h[10] = 1;
    g.kind_v[11] = 1;
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    const bytes = try g.bake(t.allocator, &map);
    defer t.allocator.free(bytes);
    // Exclude the generated navigation probes from this fixture.
    try t.expectEqual(444, g.h.offset(.cuts));
    try t.expectEqual(448, g.h.offset(.hp_h));
    try t.expectEqual(528, g.h.offset(.hp_v));
    try t.expectEqual(608, g.h.offset(.kind_h));
    try t.expectEqual(628, g.h.offset(.kind_v));
    try t.expectEqual(648, g.h.offset(null));
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes[72..648], &digest, .{});
    try t.expectEqualStrings("8be616a43ebe3ad70fe58b18e923035ba36cf50fdbf74debb37e4a3bfa809aa6", &std.fmt.bytesToHex(digest, .lower));
}

test "author all layers and rebuild navigation from a standalone map section" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    @memset(g.heights, 3.5);
    g.heights[0] = -12;
    g.updateWater();
    try t.expectEqual(1, g.water[0]);
    try t.expectEqual(0, g.water[1]);
    g.path[30] = 1;
    g.tree[65] = 2;
    g.hp_h[32] = 100;
    g.hp_v[35] = 70;
    g.kind_v[35] = 1;
    g.h.entrance = 30;
    g.hand = &.{2 << 12};
    g.opened = g.hand;
    g.links = &.{30};
    var m: park.map.Map = undefined;
    m.init();
    defer m.deinit();
    const bytes = try g.bake(t.allocator, &m);
    defer t.allocator.free(bytes);
    var loaded: park.map.Map = undefined;
    loaded.init();
    defer loaded.deinit();
    try world.load(&loaded, bytes, t.allocator);
    var copy = try Grid.restore(t.allocator, bytes);
    defer copy.deinit();
    var other: park.map.Map = undefined;
    other.init();
    defer other.deinit();
    const encoded = try copy.bake(t.allocator, &other);
    defer t.allocator.free(encoded);
    try t.expectEqualSlices(u8, bytes, encoded);
    try t.expectEqual(16, loaded.n);
    try t.expectEqual(1, loaded.flags[0] & park.map.WATER);
    try t.expect(loaded.flags[30] & park.map.PATH != 0);
    try t.expectEqual(2, loaded.tree[65]);
    try t.expectEqual(park.map.FENCE_HIGH, loaded.fence_v[35]);
    try t.expectEqual(1, loaded.open_h[32]);
    try t.expectEqualSlices(i32, m.region, loaded.region);
    try t.expectEqual(3.5, loaded.heightAt(10, 10));
    try t.expectError(error.MapNotEmpty, g.bake(t.allocator, &m));
}

fn createAndFree(allocator: Allocator) !void {
    var grid = try Grid.init(allocator, 16, 2, 0);
    grid.deinit();
}

test "new map dimensions, flags, and allocation failures" {
    const t = std.testing;
    try t.checkAllAllocationFailures(t.allocator, createAndFree, .{});
    try t.expectError(error.InvalidMapDimensions, Grid.init(t.allocator, 1025, 2, 0));
    try t.expectError(error.InvalidCellSize, Grid.init(t.allocator, 128, 0, 0));
    var g = try Grid.init(t.allocator, 2, 2, 0);
    defer g.deinit();
    var map: park.map.Map = undefined;
    map.init();
    defer map.deinit();
    g.path[1] = 255;
    try t.expectError(error.InvalidMapFlag, g.bake(t.allocator, &map));
    try t.expect(!map.hasCells());
}
