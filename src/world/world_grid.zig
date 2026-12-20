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
    /// A copy of the section the planes are read and written in place
    /// (`restoreInto`). `bakeFrom` hands it on as the new section when the
    /// lists after the planes keep their lengths. Owned unless `borrowed`.
    buffer: []u8 = &.{},
    borrowed: bool = false,
    /// Whether the last `bakeFrom` changed the section beyond its probes,
    /// when the patch worked it out.
    changed: ?bool = null,
    /// The last `bakeFrom` handed `buffer` on as the section (`giveBack`).
    handed: bool = false,

    comptime {
        for (std.meta.fieldNames(Grid)) |name| {
            const T = @FieldType(Grid, name);
            if ((T == []f32 or T == []u8) and !@hasField(@TypeOf(world.layers), name) and !std.mem.eql(u8, name, "buffer") and !std.mem.eql(u8, name, "changed"))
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

    /// `restore` into `buffer` (owned by the grid from now on): a copy of
    /// `section` whose planes the grid uses in place, so the edit's bake has
    /// no planes to write. Falls back to `restore` where the planes cannot
    /// be used in place (a big-endian host, an odd width, a misaligned buffer).
    pub fn restoreInto(allocator: Allocator, section: []const u8, buffer: []u8) !Grid {
        if (!inPlace(section, buffer)) {
            allocator.free(buffer);
            return restore(allocator, section);
        }
        errdefer allocator.free(buffer);
        @memcpy(buffer, section);
        var grid = try overlay(allocator, buffer);
        grid.buffer = buffer;
        return grid;
    }

    /// The planes of `section` without a copy, for reading only (a price
    /// quote's view of the map before an edit). Falls back to `restore`.
    pub fn view(allocator: Allocator, section: []const u8) !Grid {
        if (!inPlace(section, section)) return restore(allocator, section);
        var grid = try overlay(allocator, @constCast(section));
        grid.buffer = @constCast(section);
        grid.borrowed = true;
        return grid;
    }

    fn inPlace(section: []const u8, buffer: []const u8) bool {
        if (@import("builtin").cpu.arch.endian() != .little or buffer.len != section.len or section.len < @sizeOf(world.Header)) return false;
        if (@intFromPtr(buffer.ptr) % @alignOf(f32) != 0) return false;
        const n = std.mem.readInt(u32, section[0..4], .little);
        return n % 2 == 0; // every f32 plane then starts on a multiple of four
    }

    fn overlay(allocator: Allocator, bytes: []u8) !Grid {
        var in = std.Io.Reader.fixed(bytes);
        const h = try in.takeStruct(world.Header, .little);
        try h.check(bytes.len);
        var result: Grid = .{ .arena = .init(allocator), .h = h };
        errdefer result.arena.deinit();
        const a = result.arena.allocator();
        var at: usize = @sizeOf(world.Header);
        inline for (world.layer_names) |name| {
            const layer = @field(world.layers, name);
            const E = layer.Element();
            const len = layer.count(h) * @sizeOf(E);
            std.debug.assert(at % @alignOf(E) == 0);
            @field(result, name) = @alignCast(std.mem.bytesAsSlice(E, bytes[at..][0..len]));
            at += len;
        }
        in.toss(at - @sizeOf(world.Header));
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

    /// Take back the buffer, if the grid still owns one.
    pub fn takeBuffer(self: *Grid) ?[]u8 {
        if (self.borrowed or self.buffer.len == 0) return null;
        defer self.buffer = &.{};
        return self.buffer;
    }

    pub fn deinit(self: *Grid) void {
        if (self.takeBuffer()) |b| self.arena.child_allocator.free(b);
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
        return (try self.encode(allocator, map, null, false)).bytes;
    }

    /// `bake` an edit of `from`: its section and the live map built from
    /// it. The new map shares the layers the edit left alone with that map
    /// (world.zig `patch`); free it with `releaseExcept` while that map lives.
    pub fn bakeFrom(self: *Grid, allocator: Allocator, map: *park.map.Map, from: ?Source) ![]u8 {
        // The planes are already in place in an owned buffer of this length.
        const in_place = !self.borrowed and self.buffer.len == self.length();
        self.changed = null;
        const baked = try self.encode(allocator, map, from, in_place);
        self.changed = baked.changed;
        // The caller owns the section now. The planes still read it.
        if (in_place) self.buffer = &.{};
        self.handed = in_place;
        return baked.bytes;
    }

    /// Release a section from `bakeFrom` that was not installed. One that
    /// is the grid's own buffer goes back to the grid, whose planes read it.
    pub fn giveBack(self: *Grid, allocator: Allocator, section: []u8) void {
        if (self.handed and self.buffer.len == 0) {
            self.buffer = section;
            self.handed = false;
        } else allocator.free(section);
    }

    fn sectionHeader(self: *const Grid) world.Header {
        var h = self.h;
        h.hand = @intCast(self.hand.len);
        h.opened = @intCast(self.opened.len);
        h.links = @intCast(self.links.len);
        return h;
    }

    fn length(self: *const Grid) usize {
        if (self.hand.len > self.hp_h.len * 2 or self.opened.len > self.hp_h.len * 2 or self.links.len > self.path.len) return 0;
        return self.sectionHeader().byteLength();
    }

    fn encode(self: *const Grid, allocator: Allocator, map: *park.map.Map, from: ?Source, in_place: bool) !struct { bytes: []u8, changed: ?bool } {
        if (self.hand.len > self.hp_h.len * 2 or self.opened.len > self.hp_h.len * 2 or
            self.links.len > self.path.len) return error.InvalidMapHeader;
        const h = self.sectionHeader();
        const bytes = if (in_place) self.buffer else try allocator.alloc(u8, h.byteLength());
        errdefer if (!in_place) allocator.free(bytes);
        var out = std.Io.Writer.fixed(bytes);
        try out.writeStruct(h, .little);
        if (in_place) {
            out.end = h.offset(null);
        } else inline for (world.layer_names) |name| {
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
        if (from) |old| return .{ .bytes = bytes, .changed = try world.patch(map, old.map, old.bytes, bytes, allocator) };
        try world.finish(map, bytes, allocator);
        return .{ .bytes = bytes, .changed = null };
    }

    pub const Source = struct { map: *park.map.Map, bytes: []const u8 };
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
