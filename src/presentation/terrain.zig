//! Reuse the terrain builder's corner positions, smooth normals, forest
//! cover, beach and rock weights. Add water, bridge decks and fence rails.
const std = @import("std");
const park = @import("park");
const ground = park.ground;
const cells = park.map;
const Map = cells.Map;
const gd = park.storage.host;
const geo = @import("rendering/mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const Climate = @import("../world/generation/climate.zig").Climate;
const limit = ground.CHUNK * ground.CHUNK * 6;

/// After the HUD upload, reuse the minimap's pigments for low-detail
/// reflections. Its origin is the far corner. Store bank height in eighths
/// of a meter, including negative heights so filtering keeps the shore.
pub fn shoreHeights(m: *const Map, pixels: []u8) void {
    const n: usize = @intCast(m.n);
    shoreRect(m, pixels, 0, 0, n, n);
}

/// `shoreHeights` for cells x0 <= x < x1, z0 <= z < z1 only.
pub fn shoreRect(m: *const Map, pixels: []u8, x0: usize, z0: usize, x1: usize, z1: usize) void {
    const n: usize = @intCast(m.n);
    for (z0..z1) |z| for (x0..x1) |x| {
        const i = z * n + x;
        const extra: f64 = if (m.flags[i] & cells.BUILT != 0) 4 else switch (m.tree[i]) {
            cells.TREE => cells.SIGHT_TREE_TOP,
            cells.TREE_GIANT => cells.GIANT_TOP,
            else => 0,
        };
        const y = if (m.bridge[i] != 0) m.deck[i] else m.cellHeight(@intCast(x), @intCast(z)) + extra;
        pixels[(n * n - i) * 4 - 1] = @intFromFloat(std.math.clamp(@round(8 * (y - m.levelAt(@intCast(x), @intCast(z)) + 3)), 0, 255));
    };
}

pub const Counts = struct {
    cells: usize = 0,
    water: usize = 0,
    paths: usize = 0,
    roads: usize = 0,
    tracks: usize = 0,
    bridges: usize = 0,
    fences: usize = 0,
    gates: usize = 0,
};

const soil = @import("soil.zig");
const chunks = @import("rendering/terrain_chunks.zig");
const Vertex = @import("rendering/types.zig").Vertex;
const tile_size = 16;

const Layer = struct {
    vertices: []const Vertex = &.{},
    box: chunks.Box = undefined,

    fn copy(a: std.mem.Allocator, vertices: []const Vertex) !Layer {
        return .{ .vertices = try a.dupe(Vertex, vertices), .box = chunks.Box.scan(vertices) };
    }

    fn range(self: Layer, first: *u32, key: u64) chunks.Range {
        const begin = first.*;
        const count: u32 = @intCast(self.vertices.len);
        first.* += count;
        return .{ .first = begin, .count = count, .box = self.box, .key = key };
    }
};

const Tile = struct {
    key: ?u64 = null,
    land: Layer = .{},
    water: Layer = .{},
    counts: Counts = .{},

    fn deinit(self: *Tile, a: std.mem.Allocator) void {
        a.free(self.land.vertices);
        a.free(self.water.vertices);
    }
};

/// Lives with the desktop park's model batch. Keep the previous vertices
/// so even a topology change can repack untouched chunks without remeshing.
pub const Cache = struct {
    allocator: std.mem.Allocator,
    tiles: []Tile = &.{},
    tint: []const f32 = &.{},
    /// `Climate.id` of the island the tiles were made for.
    climate: u64 = 0,
    pending: bool = false,
    /// Whether the tiles were built with the bridge parts left to the
    /// models (`Mesh.bridge_models`). A change rebuilds every tile.
    bridge_models: bool = false,
    land_start: u32 = 0,
    /// The meadow's patches (meadow.zig), kept the same way.
    cover: ?@import("meadow.zig").Cache = null,
    /// The map's ground inputs at the last build, to find the cells an
    /// edit changed (`compare`).
    last: Inputs = .{},
    /// The box of the cells whose ground inputs changed since the last
    /// build, or null for all. `last.moved` tells which blocks in it did: a
    /// lake step changes small places all over the island. Tiles and meadow
    /// patches far from them keep their vertices without even computing
    /// their keys.
    changed: ?Cells = null,
    /// The world box of every vertex removed or added since the last build:
    /// rebuilt tiles and patches, and changed triangles of the rest of the
    /// static scene. Null when everything must be compared.
    touched: ?chunks.Box = null,
    /// The boxes that make up `touched`, so that a change in many small
    /// places does not count for all the ground between them. Past
    /// `most_parts` they stop, and only `touched` holds.
    parts: std.ArrayList(chunks.Box) = .empty,
    parts_lost: bool = false,
    /// The lakes' level moved since the build before.
    lake_step: bool = false,
    /// The woods changed by themselves (woodland.zig), so the ground under
    /// them can change color over a few frames. Set after `compare`.
    woods: bool = false,
    /// Triangles of the static scene that no tile or patch makes (fences,
    /// scenery without a model, the open sea), as of the last build.
    rest: []Vertex = &.{},
    /// Counts builds. `finish` marks the last one complete: one that failed
    /// partway leaves the next to rebuild everything.
    builds: u64 = 0,
    finished: bool = false,
    /// The static scene's vertex buffers, kept between builds so a rebuild
    /// neither maps fresh memory nor grows a buffer (`borrow`, `keep`).
    spare: [2]std.ArrayList(Vertex) = .{ .empty, .empty },
    /// Set by a build for a renderer that takes `segments`: cached tiles and
    /// meadow patches stay in the cache instead of being copied into the
    /// static buffers (on a 768-cell island that copy alone was 35 ms).
    segmented: bool = false,
    runs: std.ArrayList(chunks.Segment) = .empty,

    /// The cached runs of a segmented build, in a fixed order: tile land,
    /// meadow patches, tile water.
    pub fn segments(self: *Cache) ![]const chunks.Segment {
        const a = self.allocator;
        const out = &self.runs;
        out.clearRetainingCapacity();
        for (self.tiles, 0..) |tile, i| if (tile.land.vertices.len != 0)
            try out.append(a, .{ .vertices = tile.land.vertices, .layer = 0, .id = segmentId(0, i, tile.key.?) });
        if (self.cover) |*c| for (c.patches, c.keys, 0..) |p, key, i| if (p.len != 0)
            try out.append(a, .{ .vertices = p, .layer = 1, .id = segmentId(1, i, key.?) });
        for (self.tiles, 0..) |tile, i| if (tile.water.vertices.len != 0)
            try out.append(a, .{ .vertices = tile.water.vertices, .layer = 2, .id = segmentId(2, i, tile.key.?) });
        return out.items;
    }

    pub fn meadow(self: *Cache) *@import("meadow.zig").Cache {
        if (self.cover == null) self.cover = .{ .allocator = self.allocator };
        return &self.cover.?;
    }

    pub fn borrow(self: *Cache, which: usize) Mesh {
        var mesh = Mesh.init(self.allocator);
        mesh.vertices = self.spare[which];
        self.spare[which] = .empty;
        return mesh;
    }

    pub fn keep(self: *Cache, which: usize, mesh: *Mesh) void {
        mesh.vertices.clearRetainingCapacity();
        self.spare[which].deinit(self.allocator);
        self.spare[which] = mesh.vertices;
        mesh.vertices = .empty;
        mesh.deinit();
    }

    pub fn deinit(self: *Cache) void {
        for (&self.spare) |*list| list.deinit(self.allocator);
        self.runs.deinit(self.allocator);
        if (self.cover) |*c| c.deinit();
        self.last.deinit(self.allocator);
        self.parts.deinit(self.allocator);
        self.allocator.free(self.rest);
        for (self.tiles) |*tile| tile.deinit(self.allocator);
        self.allocator.free(self.tiles);
        self.allocator.free(self.tint);
        self.* = .{ .allocator = self.allocator };
    }

    fn prepare(self: *Cache, n: usize, start: usize, climate: Climate) !void {
        self.pending = false;
        if (self.tint.len != (n + 1) * (n + 1) or self.climate != climate.id()) {
            // `compare` has just stored this map's inputs. Without them the
            // first change after opening a park would rebuild like a new one.
            var kept = Cache{ .allocator = self.allocator };
            inline for (.{ "segmented", "last", "builds", "lake_step" }) |name| @field(kept, name) = @field(self, name);
            self.last = .{};
            self.deinit();
            self.* = kept;
            const side = (n + tile_size - 1) / tile_size;
            self.tiles = try self.allocator.alloc(Tile, side * side);
            @memset(self.tiles, .{});
            self.tint = try makeTint(self.allocator, n);
            self.climate = climate.id();
        }
        self.land_start = @intCast(start);
    }

    /// Before a build: which cells changed since the last one.
    pub fn compare(self: *Cache, m: *const Map, seed: u64) !void {
        if (!self.finished) self.last.deinit(self.allocator);
        self.finished = false;
        self.woods = false;
        self.builds += 1;
        self.lake_step = self.last.n == @as(usize, @intCast(m.n)) and (self.last.drop != m.lake_drop or self.last.look != m.lake_look);
        self.parts.clearRetainingCapacity();
        self.parts_lost = false;
        self.changed = try self.last.update(self.allocator, m, seed);
        self.touched = if (self.changed == null) null else empty_box;
    }

    /// Whether the minimap and shore (`uploadMap`) read anything that
    /// changed since the last build.
    pub fn mapMoved(self: *const Cache) bool {
        const c = self.changed orelse return true;
        return self.last.fences_moved or c.x0 < c.x1;
    }

    /// The cells the minimap and shore must repaint, or null for all of
    /// them (a new map, or fences moved: those are not in `changed`).
    pub fn mapCells(self: *const Cache) ?Cells {
        const c = self.changed orelse return null;
        return if (self.last.fences_moved) null else c;
    }

    /// Whether one step of the lakes, a few centimeters, and trees are all
    /// that changed.
    pub fn gradual(self: *const Cache) bool {
        return (self.lake_step or self.woods) and self.last.only_step and !self.last.fences_moved;
    }

    /// Tell a renderer that keeps its chunks what the build changed.
    pub fn describe(self: *const Cache, renderer: anytype) void {
        const Renderer = @TypeOf(renderer.*);
        if (comptime !@hasField(Renderer, "touched")) return;
        renderer.touched = self.touched;
        if (comptime @hasField(Renderer, "touched_parts")) {
            renderer.touched_parts = self.touchedParts();
            renderer.lake_step = self.lake_step;
            renderer.gradual = self.gradual();
        }
        renderer.build = self.builds;
        renderer.map_moved = self.mapMoved();
        if (comptime @hasField(Renderer, "map_cells")) {
            renderer.map_cells = self.mapCells();
            renderer.map_blocks = self.mapBlocks();
        }
    }

    /// Which blocks of `mapCells` hold a changed cell, until the next build.
    pub fn mapBlocks(self: *const Cache) Blocks {
        return self.last.moved;
    }

    pub fn finish(self: *Cache) void {
        self.finished = true;
    }

    /// Whether the last build is whole and stays in pieces, so that the next
    /// can start from it.
    pub fn settled(self: *const Cache) bool {
        return self.finished and self.segmented and self.tiles.len != 0;
    }

    /// The triangles that stood in the static scene before the first tile.
    pub fn placed(self: *const Cache) []const Vertex {
        return self.rest[0..@min(self.land_start, self.rest.len)];
    }

    /// Whether a block of cells, read with `margin` cells around it, may
    /// have changed since the last build.
    pub fn near(self: *const Cache, x0: usize, z0: usize, size: usize, margin: usize) bool {
        const c = self.changed orelse return true;
        if (c.x0 >= x0 + size + margin or x0 >= c.x1 + margin or c.z0 >= z0 + size + margin or z0 >= c.z1 + margin) return false;
        return self.last.moved.any(.{ .x0 = x0 -| margin, .z0 = z0 -| margin, .x1 = x0 + size + margin, .z1 = z0 + size + margin });
    }

    pub fn touch(self: *Cache, box: chunks.Box) void {
        grow(&(self.touched orelse return), box);
        if (self.parts.items.len < most_parts) self.parts.append(self.allocator, box) catch {
            self.parts.clearAndFree(self.allocator);
            self.parts_lost = true;
        };
    }

    const most_parts = 4096;

    /// The boxes in `touched`, or none when only `touched` can tell.
    pub fn touchedParts(self: *const Cache) []const chunks.Box {
        return if (self.parts_lost or self.parts.items.len >= most_parts) &.{} else self.parts.items;
    }

    /// After a build: compare the static scene's other triangles with the
    /// last build's, as a set, and touch the box of each one that is new or
    /// gone. Their order within a chunk does not change the picture.
    pub fn compareRest(self: *Cache, parts: []const []const Vertex) !void {
        const a = self.allocator;
        var count: usize = 0;
        for (parts) |part| count += part.len;
        const now = try a.alloc(Vertex, count);
        errdefer a.free(now);
        var at: usize = 0;
        for (parts) |part| {
            @memcpy(now[at..][0..part.len], part);
            at += part.len;
        }
        if (self.touched != null) {
            const before = try triangleKeys(a, self.rest);
            defer a.free(before);
            const after = try triangleKeys(a, now);
            defer a.free(after);
            var i: usize = 0;
            var j: usize = 0;
            while (i < before.len or j < after.len) {
                if (j >= after.len or (i < before.len and before[i].hash < after[j].hash)) {
                    self.touch(chunks.Box.scan(self.rest[before[i].first..][0..3]));
                    i += 1;
                } else if (i >= before.len or after[j].hash < before[i].hash) {
                    self.touch(chunks.Box.scan(now[after[j].first..][0..3]));
                    j += 1;
                } else {
                    i += 1;
                    j += 1;
                }
            }
        }
        a.free(self.rest);
        self.rest = now;
    }

    /// Snapshot exactly once. The title screen also replaces the static
    /// buffer and has no terrain ranges.
    pub fn snapshot(self: *Cache, a: std.mem.Allocator, cover_start: u32, water_start: u32, end: usize) ![]const chunks.Range {
        if (!self.pending) return &.{};
        self.pending = false;
        const ranges = try a.alloc(chunks.Range, self.tiles.len * 2);
        var land = self.land_start;
        var water = water_start;
        for (self.tiles, 0..) |tile, i| {
            ranges[i] = tile.land.range(&land, tile.key.?);
            ranges[self.tiles.len + i] = tile.water.range(&water, tile.key.?);
        }
        if (land > cover_start or water != end) {
            a.free(ranges);
            return &.{};
        }
        return ranges;
    }
};

pub const Cells = struct { x0: usize, z0: usize, x1: usize, z1: usize };

/// One flag for each block of 8 by 8 cells.
pub const Blocks = struct {
    pub const size = 8;
    side: usize = 0,
    on: []bool = &.{},

    fn mark(self: Blocks, c: Cells) void {
        if (c.x0 >= c.x1 or c.z0 >= c.z1) return;
        for (c.z0 / size..(c.z1 - 1) / size + 1) |z| @memset(self.on[z * self.side ..][c.x0 / size .. (c.x1 - 1) / size + 1], true);
    }

    /// Whether a marked block reaches into these cells.
    fn any(self: Blocks, c: Cells) bool {
        const x1 = @min(self.side, (c.x1 - 1) / size + 1);
        for (c.z0 / size..@min(self.side, (c.z1 - 1) / size + 1)) |z| {
            for (self.on[z * self.side ..][c.x0 / size .. x1]) |on| if (on) return true;
        }
        return false;
    }
};

/// A cached run's identity: its kind, its place and the key of everything
/// it was built from, so the same id always means the same vertices.
pub fn segmentId(kind: u64, index: usize, key: u64) u64 {
    var h = std.hash.Wyhash.init(kind);
    h.update(std.mem.asBytes(&index));
    h.update(std.mem.asBytes(&key));
    return h.final();
}

fn grow(box: *chunks.Box, other: chunks.Box) void {
    inline for (0..3) |i| {
        box.lo[i] = @min(box.lo[i], other.lo[i]);
        box.hi[i] = @max(box.hi[i], other.hi[i]);
    }
}

const empty_box = chunks.Box{ .lo = @splat(std.math.inf(f32)), .hi = @splat(-std.math.inf(f32)) };

const Keyed = struct {
    hash: u64,
    first: usize,
    fn less(_: void, a: Keyed, b: Keyed) bool {
        return a.hash < b.hash;
    }
};

fn triangleKeys(a: std.mem.Allocator, vertices: []const Vertex) ![]Keyed {
    const keys = try a.alloc(Keyed, vertices.len / 3);
    for (keys, 0..) |*k, i| k.* = .{ .hash = std.hash.Wyhash.hash(0, std.mem.asBytes(vertices[i * 3 ..][0..3])), .first = i * 3 };
    std.mem.sort(Keyed, keys, {}, Keyed.less);
    return keys;
}

/// Everything a ground tile or meadow patch reads from the map, as of the
/// last build.
const Inputs = struct {
    n: usize = 0,
    cell: f64 = 0,
    water: f64 = 0,
    drop: f64 = 0,
    /// The look of each lake, and which numbering they are in (`Map.lake_map`).
    look: u32 = 0,
    lake_map: u32 = 0,
    lakes: []Surface = &.{},
    seed: u64 = 0,
    heights: []f32 = &.{},
    deck: []f32 = &.{},
    bytes: []u8 = &.{},
    /// The fence and gate planes, end to end: only the minimap reads them.
    fences: []u8 = &.{},
    fences_moved: bool = true,
    /// The blocks that `update` found changed cells in.
    moved: Blocks = .{},
    /// `update` found the lakes at most one step up or down and trees, but
    /// no other change.
    only_step: bool = false,

    const Surface = struct { steps: u8, murk: u8 };

    fn deinit(self: *Inputs, a: std.mem.Allocator) void {
        a.free(self.lakes);
        a.free(self.moved.on);
        a.free(self.fences);
        a.free(self.heights);
        a.free(self.deck);
        a.free(self.bytes);
        self.* = .{};
    }

    /// The cells that differ from the last build (an empty box when none
    /// do), or null when everything must be rebuilt. Then remember `m`.
    fn update(self: *Inputs, a: std.mem.Allocator, m: *const Map, seed: u64) !?Cells {
        const n: usize = @intCast(m.n);
        const same = self.n == n and self.cell == m.cellSize() and self.water == m.water_level and self.seed == seed and
            m.field.heights.len == (n + 1) * (n + 1);
        if (!same) {
            self.deinit(a);
            self.heights = try a.dupe(f32, m.field.heights);
            self.deck = try a.dupe(f32, m.deck);
            self.bytes = try a.alloc(u8, 5 * n * n);
            const side = (n + Blocks.size - 1) / Blocks.size;
            self.moved = .{ .side = side, .on = try a.alloc(bool, side * side) };
            try self.keepFences(a, &.{ m.fence_h, m.fence_v, m.gate_h, m.gate_v });
            self.fences_moved = true;
            self.n = n;
            self.cell = m.cellSize();
            self.water = m.water_level;
            self.drop = m.lake_drop;
            try self.keepLakes(a, m);
            self.seed = seed;
            self.store(m, 0, n);
            return null;
        }
        const parts = [_][]const u8{ m.fence_h, m.fence_v, m.gate_h, m.gate_v };
        var total: usize = 0;
        for (parts) |p| total += p.len;
        self.fences_moved = self.fences.len != total;
        if (!self.fences_moved) {
            var at: usize = 0;
            for (parts) |p| {
                if (!std.mem.eql(u8, self.fences[at..][0..p.len], p)) self.fences_moved = true;
                at += p.len;
            }
        }
        if (self.fences_moved) try self.keepFences(a, &parts);
        var box = Cells{ .x0 = n + 1, .z0 = n + 1, .x1 = 0, .z1 = 0 };
        @memset(self.moved.on, false);
        const low = self.lowered() or m.lowered();
        self.only_step = self.largest(m) < 1.5 * @import("../world/lakes.zig").step_m;
        if (self.drop != m.lake_drop or self.look != m.lake_look) {
            // Drinking moves or fouls one lake at a time.
            const all = self.drop != m.lake_drop or self.lake_map != m.lake_map or self.lakes.len != m.lakes.len;
            self.drop = m.lake_drop;
            // The surface moves over every lake, wet cells changed or not.
            // Its banks dip under it too.
            for (0..n) |z| for (0..n) |x| if ((all or self.altered(m, x, z)) and lakeAt(m, x, z)) self.widen(&box, x -| 1, z -| 1, @min(n, x + 2), @min(n, z + 2));
            try self.keepLakes(a, m);
        }
        // Corner (x, z) touches cells x - 1 and x.
        for (0..n + 1) |z| {
            const was = self.heights[z * (n + 1) ..][0 .. n + 1];
            const now = m.field.heights[z * (n + 1) ..][0 .. n + 1];
            if (std.mem.eql(f32, was, now)) continue;
            self.only_step = false;
            for (was, now, 0..) |p, q, x| if (p != q) self.widen(&box, x -| 1, z -| 1, @min(n, x + 1), @min(n, z + 1));
            @memcpy(was, now);
        }
        // Water that a channel joins to the sea, or a dam cuts off, changes
        // its level where nothing else does (`Map.levelAt`, which looks at
        // the cells around). Before `store` below takes in the row.
        const sea = self.bytes[4 * n * n ..][0 .. n * n];
        for (0..n) |z| {
            const was = sea[z * n ..][0..n];
            const now = m.sea[z * n ..][0..n];
            if (std.mem.eql(u8, was, now)) continue;
            self.only_step = false;
            if (low) for (was, now, 0..) |p, q, x| if (p != q) self.widen(&box, x -| 1, z -| 1, @min(n, x + 2), @min(n, z + 2));
            @memcpy(was, now);
        }
        for (0..n) |z| {
            const row = z * n;
            var differs = !std.mem.eql(f32, self.deck[row..][0..n], m.deck[row..][0..n]);
            inline for (.{ m.flags, m.tree, m.hole, m.bridge }, 0..) |field, k|
                differs = differs or !std.mem.eql(u8, self.bytes[(k * n + z) * n ..][0..n], field[row..][0..n]);
            if (!differs) continue;
            for (0..n) |x| {
                const tree = self.bytes[(1 * n + z) * n + x] != m.tree[row + x];
                var moved = self.deck[row + x] != m.deck[row + x];
                inline for (.{ m.flags, m.hole, m.bridge }, .{ 0, 2, 3 }) |field, k|
                    moved = moved or self.bytes[(k * n + z) * n + x] != field[row + x];
                if (!moved and !tree) continue;
                self.widen(&box, x, z, x + 1, z + 1);
                if (moved and !lakeAt(m, x, z)) self.only_step = false;
            }
            self.store(m, z, z + 1);
        }
        return box;
    }

    fn keepLakes(self: *Inputs, a: std.mem.Allocator, m: *const Map) !void {
        self.lakes = try a.realloc(self.lakes, m.lakes.len);
        for (self.lakes, m.lakes) |*to, *l| to.* = .{ .steps = l.steps, .murk = l.murk };
        self.look = m.lake_look;
        self.lake_map = m.lake_map;
    }

    fn lowered(self: *const Inputs) bool {
        return self.drop != 0 or for (self.lakes) |l| {
            if (l.steps != 0) break true;
        } else false;
    }

    /// Whether the lake at a cell looks different, in the same numbering.
    fn altered(self: *const Inputs, m: *const Map, x: usize, z: usize) bool {
        if (m.lake.len == 0) return false;
        const id = m.lake[z * @as(usize, @intCast(m.n)) + x];
        return id != 0 and !std.meta.eql(self.lakes[id - 1], Surface{ .steps = m.lakes[id - 1].steps, .murk = m.lakes[id - 1].murk });
    }

    /// The farthest a lake has moved, in meters.
    fn largest(self: *const Inputs, m: *const Map) f64 {
        const all = @abs(self.drop - m.lake_drop);
        if (self.lake_map != m.lake_map or self.lakes.len != m.lakes.len) return all;
        var most = all;
        for (self.lakes, m.lakes) |was, *l| {
            const now = m.lake_drop + l.extra();
            most = @max(most, @abs(self.drop + park.map.Lake.step * @as(f64, @floatFromInt(was.steps)) - now));
        }
        return most;
    }

    fn keepFences(self: *Inputs, a: std.mem.Allocator, parts: []const []const u8) !void {
        var total: usize = 0;
        for (parts) |p| total += p.len;
        self.fences = try a.realloc(self.fences, total);
        var at: usize = 0;
        for (parts) |p| {
            @memcpy(self.fences[at..][0..p.len], p);
            at += p.len;
        }
    }

    fn store(self: *Inputs, m: *const Map, z0: usize, z1: usize) void {
        const n = self.n;
        @memcpy(self.deck[z0 * n .. z1 * n], m.deck[z0 * n .. z1 * n]);
        inline for (.{ m.flags, m.tree, m.hole, m.bridge, m.sea }, 0..) |field, k|
            @memcpy(self.bytes[(k * n + z0) * n ..][0 .. (z1 - z0) * n], field[z0 * n .. z1 * n]);
    }

    fn widen(self: *Inputs, box: *Cells, x0: usize, z0: usize, x1: usize, z1: usize) void {
        self.moved.mark(.{ .x0 = x0, .z0 = z0, .x1 = x1, .z1 = z1 });
        box.x0 = @min(box.x0, x0);
        box.z0 = @min(box.z0, z0);
        box.x1 = @max(box.x1, x1);
        box.z1 = @max(box.z1, z1);
    }
};

/// Whether a full lake covers a corner of the cell or comes near enough to
/// its height to darken the ground there (`paintedGround`'s wet edge).
fn lakeAt(m: *const Map, x: usize, z: usize) bool {
    const stride: usize = @intCast(m.n + 1);
    if (m.sea[z * (stride - 1) + x] != 0) return false;
    const a = m.field.heights[z * stride + x ..][0..2];
    const b = m.field.heights[(z + 1) * stride + x ..][0..2];
    return @min(@min(a[0], a[1]), @min(b[0], b[1])) < m.water_level + 0.5;
}

// Include the one-corner halo for smooth normals and all eight cells
// consulted by lane markings. The same halo covers bends and bridge joins.
fn tileKey(m: *const Map, x: usize, z: usize) u64 {
    const n: usize = @intCast(m.n);
    const cell_size = m.cellSize();
    var h = std.hash.Wyhash.init(0);
    inline for (.{ n, x, z, cell_size, m.water_level }) |v| h.update(std.mem.asBytes(&v));
    for (z -| 1..@min(n + 1, z + tile_size + 2)) |row| {
        const heights = m.field.heights[row * (n + 1) ..][0 .. n + 1];
        h.update(std.mem.sliceAsBytes(heights[x -| 1..@min(n + 1, x + tile_size + 2)]));
    }
    for (z -| 8..@min(n, z + tile_size + 8)) |row| {
        const start = row * n + (x -| 8);
        const end = row * n + @min(n, x + tile_size + 8);
        inline for (.{ m.flags, m.tree, m.hole, m.bridge, m.deck }) |field|
            h.update(std.mem.sliceAsBytes(field[start..end]));
    }
    if (m.lowered() or m.lakes.len != 0) {
        var lake = false;
        var last: u16 = 0;
        for (z -| 2..@min(n, z + tile_size + 2)) |row| for (x -| 2..@min(n, x + tile_size + 2)) |col| {
            if (!lakeAt(m, col, row)) continue;
            lake = true;
            const id = if (m.lake.len != 0) m.lake[row * n + col] else 0;
            if (id == last) continue;
            last = id;
            const own = if (id != 0) [_]u8{ m.lakes[id - 1].steps, m.lakes[id - 1].murk } else [_]u8{ 0, 0 };
            h.update(&own);
        };
        if (lake) {
            h.update(std.mem.asBytes(&m.lake_drop));
            // The sea keeps its level beside a lake.
            for (z -| 2..@min(n, z + tile_size + 2)) |row| h.update(m.sea[row * n ..][x -| 2..@min(n, x + tile_size + 2)]);
        }
    }
    return h.final();
}

const Chunk = struct {
    scratch: ground.Scratch = .{},
    positions: [limit]gd.Vector3 = undefined,
    normals: [limit]gd.Vector3 = undefined,
    colors: [limit]gd.Color = undefined,
    weights: [limit]gd.Vector2 = undefined,
    codes: [limit]gd.Vector2 = undefined,
    /// `weather`'s soil at each corner of the tile.
    soils: [(ground.CHUNK + 1) * (ground.CHUNK + 1)]?soil.Soil = undefined,

    fn slice(self: *Chunk, len: usize) ground.Out {
        return .{
            .verts = self.positions[0..len],
            .normals = self.normals[0..len],
            .colors = self.colors[0..len],
            .uv = self.weights[0..len],
            .uv2 = self.codes[0..len],
        };
    }
};

// Most terrain fits in the existing positive material tags. Curves need
// both the original unpaved corner and the way code. Reserve negative tags
// below the overlays for a flat per-cell description, exact in 23 bits:
// surface (3), joins and markings (8), bend or diagonal line (12).
fn curveTag(chunk: *const Chunk, i: usize, surface: u8, m: *const Map, x: i64, z: i64) u32 {
    const way: u32 = @intFromFloat(chunk.codes[i].y);
    const other = (way >> 4) & 15;
    var bend = way >> 12;
    if ((surface == ground.SURFACE_TRACK or surface == ground.SURFACE_NONE) and (other == 3 or other == 12)) {
        // A signed line in meters replaces the tree weight on both the
        // gravel and the bare corners of a stair. Store in whole cells.
        bend = @intFromFloat(1024 + @round(chunk.weights[i].x / m.cellSize()));
    } else if (bend == 0) {
        // The kernel asks for bare bends at road verges only. Also fill
        // the inner notch where two arms of a tour track meet.
        if (way != 0 or (surface != ground.SURFACE_NONE and surface != ground.SURFACE_TREES) or
            !(m.isTrack(x - 1, z) or m.isTrack(x + 1, z)) or
            !(m.isTrack(x, z - 1) or m.isTrack(x, z + 1))) return 0;
        bend = @intCast(ground.bendCode(m, x, z));
        const start: u32 = if (bend >= 601) 601 else 401;
        if (bend < start or (bend - start) % 16 != 0) return 0;
    }
    return 16 + surface + ((way & 255) << 3) + (bend << 11);
}

fn coverCode(chunk: *const Chunk, i: usize) u32 {
    const cover = chunk.weights[i];
    const trees: u32 = @intFromFloat(@round(cover.x * 31));
    return trees | (weight(cover.y) << 5) | (weight(chunk.codes[i].x) << 11);
}

// Preserve the mesher's independent tint and dryness. Corner noise moves
// red and blue together. Subtract before interpolating, including on paving
// where the mesher reduces the tint and dryness to quarter strength.
fn paint(chunk: *const Chunk, i: usize, surface: u8, shore: f32, curve: u32) [4]f32 {
    const t = chunk.colors[i];
    const dry = std.math.clamp((t.r - t.b) / 0.16, 0, 1);
    const brightness = 1 + (t.g - 0.05 * dry - 0.5);
    const way: u32 = @intFromFloat(chunk.codes[i].y);
    if (curve != 0) {
        const other = (way >> 4) & 15;
        const ribbon = surface != ground.SURFACE_ROAD and (other == 3 or other == 12);
        const cover = if (ribbon) 0 else coverCode(chunk, i);
        const aridity: u32 = @intFromFloat(@round(dry * 127));
        return .{ @floatFromInt(cover | (aridity << 17)), brightness, shore, -@as(f32, @floatFromInt(curve)) };
    }
    var c = switch (surface) {
        ground.SURFACE_ROAD, ground.SURFACE_CROSSING => geo.color(0x817c72),
        ground.SURFACE_PATH => geo.color(0xd3c4a2),
        ground.SURFACE_TRACK => geo.color(0xa28766),
        else => {
            // Natural terrain blends in the fragment shader. Carry signed
            // height so the wet edge follows the same triangles as the lake.
            // Alpha fits in 24 bits: surface 3, trees 5, sand and rock 6
            // each, road verge 4. Tree cover never exceeds 0.88.
            const code = coverCode(chunk, i) | ((way & 15) << 17);
            return .{ dry, brightness, shore, @floatFromInt(2 + @as(u32, surface) + 8 * code) };
        },
    };
    for (0..3) |ch| c[ch] *= brightness;
    c[3] = @floatFromInt(2 + @as(u32, surface) + 8 * way);
    return c;
}

fn weight(value: f32) u32 {
    return @intFromFloat(@round(std.math.clamp(value, 0, 1) * 63));
}

fn cell(mesh: *Mesh, lakes: *Mesh, chunk: *const Chunk, first: usize, surface: u8, level: f32, foul: f32, curve: u32, counts: *Counts) !void {
    counts.cells += 1;
    if (surface == ground.SURFACE_HOLE) return;
    const land = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
    var wet = false;
    for (land, first..) |*v, k| {
        const p = chunk.positions[k];
        const n = chunk.normals[k];
        wet = wet or p.y < level;
        v.* = .{ .pos = .{ p.x, p.y, p.z }, .normal = .{ n.x, n.y, n.z }, .color = paint(chunk, k, surface, p.y - level, curve) };
    }
    if (wet) {
        counts.water += 1;
        const water = try lakes.vertices.addManyAsArray(lakes.allocator, 6);
        for (water, first..) |*v, k| {
            const p = chunk.positions[k];
            // Keep the dry corners negative for a true intersection with
            // the bed. Clamping at corners paints foam up the bank.
            v.* = .{ .pos = .{ p.x, level, p.z }, .normal = .{ 0, 1, 0 }, .color = .{ level - p.y, foul, 0, -3 } };
        }
    }
}

/// How foul a cell's water is drawn, 0 to 1.
fn murk(m: *const Map, x: i64, z: i64) f32 {
    const l = m.lakeAt(x, z) orelse return 0;
    return @as(f32, @floatFromInt(l.murk)) / 8;
}

fn point(m: *const Map, x: i64, z: i64) Vec {
    return .{ @floatCast(@as(f64, @floatFromInt(x)) * m.cellSize()), @floatCast(m.cornerHeight(x, z)), @floatCast(@as(f64, @floatFromInt(z)) * m.cellSize()) };
}

fn fence(mesh: ?*Mesh, m: *const Map, i: usize, vertical: bool, kind: u8, open: bool, counts: *Counts) !void {
    const stride: usize = @intCast(m.n + @as(i64, @intFromBool(vertical)));
    const x: i64 = @intCast(i % stride);
    const z: i64 = @intCast(i / stride);
    const dx: i64 = @intFromBool(!vertical);
    const dz: i64 = @intFromBool(vertical);
    const gate = m.gateBetween(x - dz, z - dx, x, z);
    counts.fences += 1;
    if (gate) counts.gates += 1;
    const out = mesh orelse return;
    var a = point(m, x, z);
    var b = point(m, x + dx, z + dz);
    a[1] = @max(a[1], @as(f32, @floatCast(m.levelAt(x, z))));
    b[1] = @max(b[1], @as(f32, @floatCast(m.levelAt(x, z))));
    const high = kind == cells.FENCE_HIGH;
    const height: f32 = if (high) 4.2 else 2.3;
    const post_color: u32 = if (gate) 0xc68a2e else if (high) 0x465b59 else 0x65503b;
    for ([_]Vec{ a, b }) |p| try out.box(geo.add(p, .{ 0, height * 0.5, 0 }), .{ 0.14, height, 0.14 }, 0, post_color);
    if (open) return;
    const rails: usize = if (high) 5 else 3;
    for (0..rails) |j| {
        const y = height * @as(f32, @floatFromInt(j + 1)) / @as(f32, @floatFromInt(rails)) - 0.14;
        const offset: Vec = .{ 0, y, 0 };
        const rail: u32 = if (gate and j + 1 == rails) 0xc68a2e else if (high) 0x738786 else 0x907052;
        try out.tube(geo.add(a, offset), geo.add(b, offset), 0.052, 0.052, 4, rail);
    }
}

// Follow ParkVisuals._bridge_cell. The perpendicular axis is the camera
// model's local X, which points toward -Z when the span runs along +X.
fn joined(m: *const Map, x: i64, z: i64, b: u8, road_below: bool) bool {
    return switch (b & 3) {
        cells.BRIDGE_ROAD => m.isRoad(x, z),
        cells.BRIDGE_TRACK => m.isTrack(x, z),
        else => m.bridgeAt(x, z) == b and m.isRoad(x, z) == road_below,
    };
}

const bounds = @import("rendering/bounds.zig");
const matrix = @import("../core/assets/model_data.zig").Mat4;

// Only the model pass casts directional shadows. Keep the static deck
// in the land mesh and batch its beams as one shadow-only unit cube.
pub const BridgeShadows = struct {
    pub const Shape = struct { world: matrix, sphere: bounds.Sphere };
    shapes: std.ArrayList(Shape) = .empty,
    ready: bool = false,

    /// With `modeled` the Blender parts cast their own shadows.
    pub fn rebuild(self: *BridgeShadows, a: std.mem.Allocator, m: *const Map, modeled: bool) !void {
        self.ready = false;
        self.shapes.clearRetainingCapacity();
        const draw = BridgeDraw{ .shade = .{ .a = a, .out = &self.shapes } };
        const n: usize = @intCast(m.n);
        for (m.bridge, 0..) |code, i| {
            if (code == 0) continue;
            try bridge(draw, m, @intCast(i % n), @intCast(i / n), code, modeled);
        }
        self.ready = true;
    }
};

/// The bridge parts modeled in Blender (tools/blender/props, `camp/`).
/// Deck, beam, rail and curb strips, the drain and the abutments stay in
/// the terrain mesh: they are sheared to meet the banks.
pub const BridgePart = enum {
    post,
    pile,
    pile_weed,
    crossbeam,
    brace,
    tread,
    riser,
    highway_post,
    pier_cap,
    pier_column,
    pier_weed,

    pub fn key(self: BridgePart) []const u8 {
        return switch (self) {
            .post => "camp/bridge_post",
            .pile => "camp/bridge_pile",
            .pile_weed => "camp/bridge_pile_weed",
            .crossbeam => "camp/bridge_crossbeam",
            .brace => "camp/bridge_brace",
            .tread => "camp/stair_tread",
            .riser => "camp/stair_riser",
            .highway_post => "camp/highway_post",
            .pier_cap => "camp/pier_cap",
            .pier_column => "camp/pier_column",
            .pier_weed => "camp/pier_weed",
        };
    }

    /// The modeled size of a box part, centered on its origin. A rod part
    /// (pile, its weed, brace) runs `size[1]` up +Y from its origin.
    pub fn size(self: BridgePart) Vec {
        return switch (self) {
            .post => .{ 0.1, 0.96, 0.1 },
            .pile => .{ 0.32, 1, 0.32 },
            .pile_weed => .{ 0.35, 0.3, 0.35 },
            .crossbeam => .{ 1.86, 0.18, 0.12 },
            .brace => .{ 0.14, 1, 0.14 },
            .tread => .{ 1.5, 0.06, 0.28 },
            .riser => .{ 1.5, 0.2, 0.03 },
            .highway_post => .{ 0.1, 0.84, 0.1 },
            .pier_cap => .{ 1.8, 0.4, 0.6 },
            .pier_column => .{ 1, 1, 0.5 },
            .pier_weed => .{ 1.04, 0.3, 0.54 },
        };
    }
};

pub const BridgePlaced = struct { part: BridgePart, world: matrix };

/// Every modeled part of every bridge, for the model library.
pub fn bridgeParts(a: std.mem.Allocator, m: *const Map, out: *std.ArrayList(BridgePlaced)) !void {
    const draw = BridgeDraw{ .place = .{ .a = a, .out = out } };
    const n: usize = @intCast(m.n);
    for (m.bridge, 0..) |code, i| {
        if (code == 0) continue;
        try bridge(draw, m, @intCast(i % n), @intCast(i / n), code, true);
    }
}

/// A rod part's frame: its +Y from `a` to `b`, stretched from the model's
/// length.
fn along(a: Vec, b: Vec, length: f32) matrix {
    const d = geo.sub(b, a);
    const u = geo.unit(d);
    const ref: Vec = if (@abs(u[1]) < 0.9) .{ 0, 1, 0 } else .{ 1, 0, 0 };
    const x = geo.unit(geo.cross(ref, u));
    const z = geo.cross(x, u);
    const y = geo.mul(d, 1 / length);
    return .{ x[0], x[1], x[2], 0, y[0], y[1], y[2], 0, z[0], z[1], z[2], 0, a[0], a[1], a[2], 1 };
}

const BridgeDraw = union(enum) {
    paint: *Mesh,
    shade: struct { a: std.mem.Allocator, out: *std.ArrayList(BridgeShadows.Shape) },
    /// Records only the modeled parts (`bridgeParts`).
    place: struct { a: std.mem.Allocator, out: *std.ArrayList(BridgePlaced) },

    fn cast(self: BridgeDraw, world: matrix) !void {
        const shape = bounds.Sphere.transformed(.{ .min = @splat(-0.5), .max = @splat(0.5) }, world);
        try self.shade.out.append(self.shade.a, .{ .world = world, .sphere = shape });
    }

    fn box(self: BridgeDraw, center: Vec, size: Vec, yaw: f32, rgb: u32) !void {
        switch (self) {
            .paint => |mesh| try mesh.box(center, size, yaw, rgb),
            .shade => if (@min(size[0], size[1], size[2]) > 0) try self.cast(bounds.world(center, yaw, size)),
            .place => {},
        }
    }

    fn tube(self: BridgeDraw, a: Vec, b: Vec, ra: f32, rb: f32, sides: usize, rgb: u32) !void {
        if (self == .paint) try self.paint.tube(a, b, ra, rb, sides, rgb);
    }
};

// The midpoint, two ends and bank samples are shared by every deck strip,
// curb and handrail. A laterally sloping bank can meet a wide bridge
// without a lip or a crack between neighboring lanes.
const Span = struct {
    draw: BridgeDraw,
    map: *const Map,
    along_z: bool,
    centers: [3]Vec,
    banks: [3]bool,
    half: f32,
    /// The parts in `BridgePart` are models: only `.place` draws them.
    modeled: bool = false,

    fn part(self: Span, which: BridgePart, center: Vec, size: Vec, turn: f32, rgb: u32) !void {
        if (!self.modeled) return self.draw.box(center, size, turn, rgb);
        if (self.draw == .place) try self.draw.place.out.append(self.draw.place.a, .{ .part = which, .world = bounds.world(center, turn, .{ size[0] / which.size()[0], size[1] / which.size()[1], size[2] / which.size()[2] }) });
    }

    fn rod(self: Span, which: BridgePart, a: Vec, b: Vec, ra: f32, rb: f32, sides: usize, rgb: u32) !void {
        if (!self.modeled) return self.draw.tube(a, b, ra, rb, sides, rgb);
        if (self.draw == .place) try self.draw.place.out.append(self.draw.place.a, .{ .part = which, .world = along(a, b, which.size()[1]) });
    }

    fn side(self: Span, x: f32) Vec {
        return if (self.along_z) .{ x, 0, 0 } else .{ 0, 0, -x };
    }

    fn forward(self: Span, z: f32) Vec {
        return if (self.along_z) .{ 0, 0, z } else .{ z, 0, 0 };
    }

    fn yaw(self: Span) f32 {
        return if (self.along_z) 0 else std.math.pi * 0.5;
    }

    fn at(self: Span, k: usize, x: f32, y: f32) Vec {
        var p = geo.add(self.centers[k], self.side(x));
        if (self.banks[k]) {
            const width = self.half - 0.01;
            const sample = geo.add(geo.add(self.centers[k], self.side(std.math.clamp(x, -width, width))), self.forward(if (k == 0) 0.01 else -0.01));
            p[1] = @as(f32, @floatCast(self.map.groundY(sample[0], sample[2]))) + 0.025;
        }
        p[1] += y;
        return p;
    }

    fn strip(self: Span, lo: f32, hi: f32, top: f32, depth: f32, color: u32, material: f32) !void {
        if (self.draw == .place) return;
        const drop = Vec{ 0, depth, 0 };
        for (0..2) |k| {
            const a = self.at(k, lo, top);
            const b = self.at(k + 1, lo, top);
            const c = self.at(k + 1, hi, top);
            const d = self.at(k, hi, top);
            if (self.draw == .shade) {
                if (depth <= 0) continue;
                // Shear each half independently to match the walkable deck.
                // At a bank the top four corners need not be coplanar.
                // Keep the proxy below the tread so it cannot shade itself.
                const y0 = @min(a[1], d[1]);
                const y1 = @min(b[1], c[1]);
                const x = geo.sub(d, a);
                const z = geo.sub(b, a);
                try self.draw.cast(.{
                    x[0],                0,                       x[2],                0,
                    0,                   depth,                   0,                   0,
                    z[0],                y1 - y0,                 z[2],                0,
                    0.5 * (a[0] + c[0]), 0.5 * (y0 + y1 - depth), 0.5 * (a[2] + c[2]), 1,
                });
                continue;
            }
            const mesh = self.draw.paint;
            const first = mesh.vertices.items.len;
            try mesh.quad(a, b, c, d, color);
            for (mesh.vertices.items[first..]) |*v| v.color[3] = material;
            if (depth <= 0) continue;
            try mesh.quad(a, geo.sub(a, drop), geo.sub(b, drop), b, color);
            try mesh.quad(c, geo.sub(c, drop), geo.sub(d, drop), d, color);
            try mesh.quad(geo.sub(d, drop), geo.sub(c, drop), geo.sub(b, drop), geo.sub(a, drop), color);
        }
    }

    fn stairs(self: Span, lo: f32, hi: f32) !void {
        const a = self.centers[0];
        const diff = geo.sub(self.centers[2], a);
        const side_shift = self.side((lo + hi) * 0.5);
        const rise = @abs(diff[1]) / 8;
        const tread = self.half * 0.25;
        for (0..8) |i| {
            const t = (@as(f32, @floatFromInt(i)) + 0.5) / 8;
            const p = geo.add(geo.add(a, side_shift), geo.mul(diff, t));
            try self.part(.tread, geo.sub(p, .{ 0, 0.03, 0 }), .{ hi - lo, 0.06, tread + 0.03 }, self.yaw(), wood);
            if (rise == 0) continue;
            const edge = geo.add(p, self.forward(if (diff[1] > 0) -tread * 0.5 else tread * 0.5));
            try self.part(.riser, geo.sub(edge, .{ 0, 0.06 + rise * 0.5, 0 }), .{ hi - lo, rise, 0.03 }, self.yaw(), 0x60402c);
        }
    }

    const wood = 0x80543c;
    const concrete = 0xa39e8d;
    const steel = 0x73787b;
    const weed = 0x405f48;

    fn timber(self: Span, edges: [2]f32, joins: [2]bool, depth: f32, over: bool, traffic: bool, bed: f32) !void {
        const steps = over and !traffic;
        if (steps) {
            const lo = if (joins[0]) edges[0] else edges[0] + 0.15;
            const hi = if (joins[1]) edges[1] else edges[1] - 0.15;
            try self.stairs(lo, hi);
        } else {
            // Tex.S_WOOD uses eight planks across two meters, with
            // the grain across the span. Rotate its axes with the deck.
            try self.strip(edges[0], edges[1], 0, depth, wood, if (self.along_z) -11 else -12);
        }

        const top = self.centers[1][1] - depth - 0.24;
        const water: f32 = @floatCast(self.map.water_level);
        const piles = top > bed and !(over and traffic) and (top - bed >= 0.9 or (!over and bed <= water - 0.3));
        for (edges, 0..) |edge, j| {
            if (joins[j]) continue;
            const sign: f32 = if (j == 0) -1 else 1;
            const beam = edge - sign * 0.07;
            const w: f32 = if (over) 0.07 else 0.06;
            try self.strip(beam - w, beam + w, -depth, if (over) 0.42 else 0.24, 0x604431, 1);
            const rail = edge - sign * 0.05;
            try self.strip(rail - 0.06, rail + 0.06, 1.03, 0.06, 0x835a3c, 1);
            try self.strip(rail - 0.025, rail + 0.025, 0.54, 0.08, 0x734e33, 1);
            for (0..2) |k| try self.part(.post, self.at(k, rail, 0.48), .{ 0.1, 0.96, 0.1 }, 0, 0x65452d);
            if (self.banks[2]) try self.part(.post, self.at(2, rail, 0.48), .{ 0.1, 0.96, 0.1 }, 0, 0x65452d);
            if (piles) {
                const p = self.at(1, beam, 0);
                try self.rod(.pile, .{ p[0], bed, p[2] }, .{ p[0], top, p[2] }, 0.16, 0.14, 6, 0x563b26);
                if (!over and bed < water - 0.25) try self.rod(.pile_weed, .{ p[0], water - 0.25, p[2] }, .{ p[0], water + 0.05, p[2] }, 0.175, 0.175, 6, weed);
            }
        }
        if (piles and !joins[0] and !joins[1]) {
            const a = self.at(1, edges[0] + 0.07, 0);
            const b = self.at(1, edges[1] - 0.07, 0);
            try self.part(.crossbeam, .{ self.centers[1][0], top - 0.05, self.centers[1][2] }, .{ edges[1] - edges[0] - 0.14, 0.18, 0.12 }, self.yaw(), 0x604431);
            if (top - bed > 1.2) try self.rod(.brace, .{ a[0], bed + 0.4, a[2] }, .{ b[0], top - 0.2, b[2] }, 0.07, 0.07, 4, 0x503824);
        }
    }

    fn highway(self: Span, edges: [2]f32, joins: [2]bool, bed: f32, lane: u32) !void {
        const mid = self.centers[1];
        // The bank and the deck use the same tarmac and line shader.
        // Only the slab and curb have thickness. No overlaid paint.
        try self.strip(edges[0], edges[1], -0.03, 0.45, concrete, 1);
        try self.strip(edges[0], edges[1], 0, 0, 0x817c72, @floatFromInt(2 + ground.SURFACE_ROAD + 8 * lane));
        for (edges, 0..) |edge, j| {
            if (joins[j]) continue;
            const sign: f32 = if (j == 0) -1 else 1;
            const curb = edge - sign * 0.28;
            try self.strip(@min(curb, edge), @max(curb, edge), 0.12, 0.15, 0xb4ae9e, 1);
            const rail = edge - sign * 0.08;
            try self.strip(rail - 0.025, rail + 0.025, 0.70, 0.3, 0xadb3b8, 1);
            try self.strip(rail - 0.035, rail + 0.035, 0.935, 0.07, 0x999ea3, 1);
            const post = rail - sign * 0.05;
            try self.part(.highway_post, self.at(0, post, 0.5), .{ 0.1, 0.84, 0.1 }, 0, steel);
            if (self.banks[2]) try self.part(.highway_post, self.at(2, post, 0.5), .{ 0.1, 0.84, 0.1 }, 0, steel);
        }
        for ([_]usize{ 0, 2 }) |k| {
            if (!self.banks[k]) continue;
            const lo = if (joins[0]) edges[0] else edges[0] + 0.28;
            const hi = if (joins[1]) edges[1] else edges[1] - 0.28;
            try self.draw.tube(self.at(k, lo, 0.015), self.at(k, hi, 0.015), 0.03, 0.03, 4, 0x25242a);
        }

        const under = mid[1] - 0.48;
        if (under <= bed + 0.4) return;
        try self.part(.pier_cap, .{ mid[0], under - 0.2, mid[2] }, .{ 2 * self.half - 0.2, 0.4, 0.6 }, self.yaw(), 0x969182);
        try self.part(.pier_column, .{ mid[0], (under - 0.4 + bed) * 0.5, mid[2] }, .{ 1, under - 0.4 - bed, 0.5 }, self.yaw(), 0x8b8678);
        const water: f32 = @floatCast(self.map.water_level);
        if (bed < water - 0.25) try self.part(.pier_weed, .{ mid[0], water - 0.1, mid[2] }, .{ 1.04, 0.3, 0.54 }, self.yaw(), weed);
    }
};

// The lane bits refer to world axes west/east and north/south, even
// when the bridge's local X axis points toward -Z.
fn roadMark(m: *const Map, x: i64, z: i64, along_z: bool) u32 {
    const dx: i64 = @intFromBool(along_z);
    const dz: i64 = @intFromBool(!along_z);
    var neg: i64 = 0;
    var pos: i64 = 0;
    while (neg < 8 and m.isRoad(x - dx * (neg + 1), z - dz * (neg + 1))) neg += 1;
    while (pos < 8 and m.isRoad(x + dx * (pos + 1), z + dz * (pos + 1))) pos += 1;
    const low: u32 = if (along_z) 1 else 4;
    const high = low * 2;
    var joined_edges: u32 = if (along_z) 12 else 3;
    if (neg > 0) joined_edges |= low;
    if (pos > 0) joined_edges |= high;
    const mark: u32 = if (neg == pos) low | high else if (neg + 1 == pos) high else if (pos + 1 == neg) low else 15;
    return joined_edges | (mark << 4);
}

fn bridge(draw: BridgeDraw, m: *const Map, x: i64, z: i64, bits: u8, modeled: bool) !void {
    const along_z = bits & cells.BRIDGE_ALONG_Z != 0;
    const road = bits & 3 == cells.BRIDGE_ROAD;
    const foot = bits & 3 == cells.BRIDGE_FOOT;
    const over = bits & cells.BRIDGE_OVER != 0;
    const half: f32 = @floatCast(m.cellSize() * 0.5);
    const a = point(m, x, z);
    const mid: Vec = .{ a[0] + half, m.deck[m.index(x, z)] + 0.025, a[2] + half };
    var span = Span{ .draw = draw, .map = m, .along_z = along_z, .centers = .{ mid, mid, mid }, .banks = @splat(false), .half = half, .modeled = modeled };
    var joins: [2]bool = undefined;
    var edges: [2]f32 = undefined;
    for ([_]i64{ -1, 1 }, 0..) |sign, j| {
        joins[j] = joined(m, if (along_z) x + sign else x, if (along_z) z else z - sign, bits, m.isRoad(x, z));
        const s: f32 = @floatFromInt(sign);
        edges[j] = s * half * (if (foot and !joins[j]) @as(f32, 0.9) else 1);
        const k = j * 2;
        span.banks[k] = !m.isBridge(if (along_z) x else x + sign, if (along_z) z + sign else z);
        span.centers[k] = geo.add(mid, span.forward(s * half));
        const sample = geo.add(mid, span.forward(s * (half - 0.01)));
        span.centers[k][1] = @as(f32, @floatCast(m.groundY(sample[0], sample[2]))) + 0.025;
    }
    const depth: f32 = if (road) 0.45 else if (foot) 0.14 else 0.26;
    for ([_]usize{ 0, 2 }) |k| {
        if (!span.banks[k]) continue;
        const p = span.centers[k];
        const base = @as(f32, @floatCast(m.heightAt(p[0], p[2]))) - 0.6;
        const top = @min(span.at(k, edges[0], 0)[1], span.at(k, edges[1], 0)[1]) - depth;
        if (top <= base) continue;
        const lo = if (joins[0]) edges[0] else edges[0] - 0.2;
        const hi = if (joins[1]) edges[1] else edges[1] + 0.2;
        const abutment = geo.add(span.at(k, (lo + hi) * 0.5, 0), span.forward(if (k == 0) 0.1 else -0.1));
        try draw.box(.{ abutment[0], (top + base) * 0.5, abutment[2] }, .{ hi - lo, top - base, 0.5 }, span.yaw(), 0x8c8a80);
    }
    const bed = @as(f32, @floatCast(m.heightAt(mid[0], mid[2]))) - 0.3;
    if (road) return span.highway(edges, joins, bed, roadMark(m, x, z, along_z));
    try span.timber(edges, joins, depth, over, m.isRoad(x, z), bed);
}

pub fn add(mesh: *Mesh, m: *const Map) !Counts {
    return addWithFences(mesh, m, true);
}

// The sky supplies the distant sea, but cannot paint over the bed
// already in the depth buffer. At an oblique angle the submerged rim
// projects past the final water tile. Bridge to open water with four
// opaque surfaces at sea level, drawn before the sky to avoid overdraw.
pub fn openSea(mesh: *Mesh, extent: f32, level: f32) !void {
    const pad = 2 * extent;
    const corners = [4][2]f32{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } };
    var inside: [4]Vec = undefined;
    var outside: [4]Vec = undefined;
    for (corners, 0..) |c, i| {
        inside[i] = .{ c[0] * extent, level, c[1] * extent };
        outside[i] = .{ c[0] * (extent + 2 * pad) - pad, level, c[1] * (extent + 2 * pad) - pad };
    }
    for (0..4) |i| {
        const j = (i + 1) % 4;
        const points = [_]Vec{ inside[i], outside[i], outside[j], inside[i], outside[j], inside[j] };
        const strip = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
        for (strip, points) |*v, at| v.* = .{ .pos = at, .normal = .{ 0, 1, 0 }, .color = .{ 4, 0, 0, -3 } };
    }
}

test "open sea covers all four rim gaps without drawing over the park" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    try openSea(&mesh, 384, 1.25);
    try t.expectEqual(24, mesh.vertices.items.len);
    for (0..4) |side| {
        const strip = mesh.vertices.items[6 * side ..][0..6];
        const axis: usize = if (side % 2 == 0) 0 else 2;
        const high = side == 1 or side == 2;
        const edge: f32 = if (high) 384 else 0;
        try t.expectEqual(edge, strip[0].pos[axis]);
        try t.expectEqual(edge, strip[5].pos[axis]);
        for (strip) |v| {
            try t.expect(if (high) v.pos[axis] >= edge else v.pos[axis] <= edge);
            try t.expectEqual(1.25, v.pos[1]);
            try t.expectEqual(-3, v.color[3]);
            try t.expectEqual(4, v.color[0]);
        }
        for ([_]usize{ 0, 3 }) |i| {
            const a = strip[i].pos;
            const ab = geo.sub(strip[i + 1].pos, a);
            const ac = geo.sub(strip[i + 2].pos, a);
            try t.expect(geo.cross(ab, ac)[1] > 0);
        }
    }
}

/// The model pass can supply the fence geometry. Keep reporting the same map
/// counts in either case, including gates formed by road or track crossings.
pub fn addWithFences(mesh: *Mesh, m: *const Map, draw_fences: bool) !Counts {
    return addLayers(mesh, mesh, m, draw_fences);
}

fn makeTint(a: std.mem.Allocator, n: usize) ![]const f32 {
    const tint = try a.alloc(f32, (n + 1) * (n + 1));
    // A gentle broad variation replaces the game's optional FastNoiseLite tint.
    for (tint, 0..) |*t, i| {
        const stride: usize = @intCast(n + 1);
        const x: f32 = @floatFromInt(i % stride);
        const z: f32 = @floatFromInt(i / stride);
        t.* = 0.27 * @sin(x * 0.124 + z * 0.07) + 0.19 * @cos(z * 0.17 - x * 0.054);
    }
    return tint;
}

/// Meters above the water where a mountain starts to show bare rock between
/// its scrub, and where little else is left.
const rock_from = 10.0;
const rock_full = 27.0;

/// On an island with a climate, dry out the savanna, lay rock and scree over
/// the high ground and sand up to the crest of the beach, all from the land
/// as it stands now. `ground.build` alone shows rock only on the steepest
/// faces. Paved cells carry no cover and stay as they are.
fn weather(chunk: *Chunk, m: *const Map, climate: Climate, tint: []const f32, count: usize) void {
    const stride: usize = @intCast(m.n + 1);
    // Six triangle corners share most places, so look at each place once.
    @memset(&chunk.soils, null);
    const x0 = chunk.positions[0].x / m.cellSize();
    const z0 = chunk.positions[0].z / m.cellSize();
    for (chunk.positions[0..count], chunk.weights[0..count], chunk.codes[0..count], chunk.colors[0..count], 0..) |p, *cover, *code, *color, k| {
        const first = chunk.positions[k - k % 6];
        const at = m.cellOf(first.x + 0.01, first.z + 0.01);
        switch (ground.surface(m, at.x, at.z)) {
            ground.SURFACE_NONE, ground.SURFACE_TREES, ground.SURFACE_WORN => {},
            else => continue,
        }
        const x = p.x / m.cellSize();
        const z = p.z / m.cellSize();
        const h = p.y - m.water_level;
        if (h > rock_from - 4) {
            const corner = @as(usize, @intFromFloat(@round(z))) * stride + @as(usize, @intFromFloat(@round(x)));
            const patchy: f64 = 5 * @as(f64, tint[corner]);
            const bare = std.math.clamp((h + patchy - rock_from) / (rock_full - rock_from), 0, 1);
            code.x = @max(code.x, @as(f32, @floatCast(0.95 * bare)));
        }
        // A diagonal track's ribbon keeps a signed line in place of its tree
        // weight (`curveTag`).
        const ribbon = @as(u32, @intFromFloat(code.y)) >> 4 & 15 != 0;
        // Dry sand up to the crest of a beach, where it breaks up into grass.
        if (!ribbon) {
            const crest = std.math.clamp((1.0 - h) / 0.35, 0, 1);
            cover.y = @max(cover.y, @as(f32, @floatCast(crest)));
        }
        const memo = &chunk.soils[@as(usize, @intFromFloat(@round(z - z0))) * @as(usize, ground.CHUNK + 1) + @as(usize, @intFromFloat(@round(x - x0)))];
        if (memo.* == null) memo.* = soil.at(m, climate, x, z);
        const here = memo.*.?;
        // Red over blue carries the dryness, 0 to 0.16 (`ground.build`).
        const was: f64 = std.math.clamp((color.r - color.b) / 0.16, 0, 1);
        const dry = std.math.clamp(was * (1 - 0.8 * here.shaded) + 1.05 * here.parched, 0, 1);
        const change: f32 = @floatCast(dry - was);
        color.r += 0.19 * change;
        color.g += 0.05 * change;
        color.b += 0.03 * change;
        // Litter gathers under a wood, not under a lone tree.
        if (!ribbon)
            cover.x = @min(0.88, cover.x * @as(f32, @floatCast(1 + 1.2 * here.shaded)));
    }
}

fn buildTile(mesh: *Mesh, lakes: *Mesh, m: *const Map, chunk: *Chunk, tint: []const f32, x0: i64, z0: i64, size: i64) !Counts {
    const n = m.n;
    const width = @min(n - x0, size);
    const depth = @min(n - z0, size);
    var counts: Counts = .{};
    const out = chunk.slice(@intCast(width * depth * 6));
    if (!ground.build(m, &chunk.scratch, n, m.cellSize(), x0, z0, width, depth, tint, m.water_level, ground.USE_SURFACE | ground.USE_BENDS, out))
        return error.TerrainBuild;
    if (mesh.climate.known()) weather(chunk, m, mesh.climate, tint, @intCast(width * depth * 6));
    for (0..@intCast(width * depth)) |at| {
        const w: usize = @intCast(width);
        const x = x0 + @as(i64, @intCast(at % w));
        const z = z0 + @as(i64, @intCast(at / w));
        const i = m.index(x, z);
        const surface = ground.surface(m, x, z);
        const curve = curveTag(chunk, at * 6, surface, m, x, z);
        try cell(mesh, lakes, chunk, at * 6, surface, @floatCast(m.levelAt(x, z)), murk(m, x, z), curve, &counts);
        if (m.flags[i] & cells.PATH != 0) counts.paths += 1;
        if (m.flags[i] & cells.ROAD != 0) counts.roads += 1;
        if (m.flags[i] & cells.TRACK != 0) counts.tracks += 1;
        if (m.bridge[i] != 0) {
            counts.bridges += 1;
            try bridge(.{ .paint = mesh }, m, x, z, m.bridge[i], mesh.bridge_models);
        }
    }
    return counts;
}

fn cachedTile(cache: *Cache, tile: *Tile, mesh: *Mesh, lakes: *Mesh, m: *const Map, chunk: *Chunk, x0: i64, z0: i64) !Counts {
    // tileKey reads 8 cells around the tile (one more for corner heights).
    const far = tile.key != null and !cache.near(@intCast(x0), @intCast(z0), tile_size, 9);
    const key = if (far) tile.key.? else tileKey(m, @intCast(x0), @intCast(z0)) ^ @as(u64, if (cache.bridge_models) 0x9e3779b97f4a7c15 else 0);
    if (tile.key == key) {
        if (!cache.segmented) {
            try mesh.vertices.appendSlice(mesh.allocator, tile.land.vertices);
            try lakes.vertices.appendSlice(lakes.allocator, tile.water.vertices);
        }
        return tile.counts;
    }
    const start = mesh.vertices.items.len;
    const wet = lakes.vertices.items.len;
    const counts = try buildTile(mesh, lakes, m, chunk, cache.tint, x0, z0, tile_size);
    const land = try Layer.copy(cache.allocator, mesh.vertices.items[start..]);
    errdefer cache.allocator.free(land.vertices);
    const water = try Layer.copy(cache.allocator, lakes.vertices.items[wet..]);
    var box = empty_box;
    for ([_]Layer{ tile.land, tile.water, land, water }) |layer| if (layer.vertices.len != 0) grow(&box, layer.box);
    if (box.lo[0] <= box.hi[0]) cache.touch(box);
    tile.deinit(cache.allocator);
    tile.* = .{ .key = key, .land = land, .water = water, .counts = counts };
    if (cache.segmented) {
        mesh.vertices.shrinkRetainingCapacity(start);
        lakes.vertices.shrinkRetainingCapacity(wet);
    }
    return counts;
}

pub fn addLayers(mesh: *Mesh, lakes: *Mesh, m: *const Map, draw_fences: bool) !Counts {
    const n = m.n;
    if (n <= 0 or n > 1024) return error.InvalidMapSize;
    const chunk = try mesh.allocator.create(Chunk);
    defer mesh.allocator.destroy(chunk);
    chunk.* = .{};
    if (m.field.n != n) return error.TerrainBuild;
    const cache = if (mesh != lakes) mesh.terrain_cache else null;
    if (cache) |c| try c.prepare(@intCast(n), mesh.vertices.items.len, mesh.climate);
    if (cache) |c| if (c.bridge_models != mesh.bridge_models) {
        c.bridge_models = mesh.bridge_models;
        c.changed = null;
        c.touched = null;
    };
    const tint = if (cache) |c| c.tint else try makeTint(mesh.allocator, @intCast(n));
    defer if (cache == null) mesh.allocator.free(tint);
    const size: i64 = if (cache != null) tile_size else ground.CHUNK;
    var counts: Counts = .{};
    var index: usize = 0;
    var z0: i64 = 0;
    while (z0 < n) : (z0 += size) {
        var x0: i64 = 0;
        while (x0 < n) : (x0 += size) {
            const part = if (cache) |c|
                try cachedTile(c, &c.tiles[index], mesh, lakes, m, chunk, x0, z0)
            else
                try buildTile(mesh, lakes, m, chunk, tint, x0, z0, size);
            inline for (@typeInfo(Counts).@"struct".field_names) |name| @field(counts, name) += @field(part, name);
            index += 1;
        }
    }
    const rails = if (draw_fences) mesh else null;
    for (m.fence_h, 0..) |kind, i| if (kind != cells.FENCE_NONE) try fence(rails, m, i, false, kind, m.open_h[i] != 0, &counts);
    for (m.fence_v, 0..) |kind, i| if (kind != cells.FENCE_NONE) try fence(rails, m, i, true, kind, m.open_v[i] != 0, &counts);
    if (cache) |c| c.pending = true;
    return counts;
}

/// The sea to the horizon and the sky, after the island's own ground.
pub fn addSurroundings(land: *Mesh, m: *const Map) !void {
    try openSea(land, @floatCast(@as(f64, @floatFromInt(m.n)) * m.cellSize()), @floatCast(m.water_level));
    // Draw the sky after land (far depth) but before transparent models.
    for ([_][2]f32{ .{ -1, -1 }, .{ 3, -1 }, .{ -1, 3 } }) |xy| {
        try land.vertices.append(land.allocator, .{
            .pos = .{ xy[0], xy[1], 1 },
            .normal = @splat(0),
            .color = .{ @floatCast(m.water_level), 0, 0, -2 },
        });
    }
}

/// The meadow's cover on top of a finished ground, and where it starts.
pub fn addMeadow(land: *Mesh, m: *const Map, seed: u64) !u32 {
    const cover_start: u32 = @intCast(land.vertices.items.len);
    const meadow = @import("meadow.zig");
    const tiles = land.terrain_cache orelse {
        try meadow.build(land, m, seed);
        return cover_start;
    };
    tiles.meadow().segmented = tiles.segmented;
    try meadow.buildCached(tiles.meadow(), tiles, land, m, seed);
    var ground_len: usize = 0;
    if (!tiles.segmented) for (tiles.tiles) |tile| {
        ground_len += tile.land.vertices.len;
    };
    const after = @min(cover_start, tiles.land_start + ground_len);
    try tiles.compareRest(&.{ land.vertices.items[0..@min(tiles.land_start, cover_start)], land.vertices.items[after..cover_start] });
    return cover_start;
}

test "terrain separates corner tint, dryness, shoreline and all four verge bits" {
    const t = std.testing;
    const chunk = try t.allocator.create(Chunk);
    defer t.allocator.destroy(chunk);
    // Half dry, plus the same noise in all three channels.
    for ([_]f32{ -0.05, 0.05 }) |noise| {
        chunk.colors[0] = .{ .r = 0.525 + noise, .g = 0.525 + noise, .b = 0.445 + noise, .a = 1 };
        chunk.weights[0] = .{ .x = 0.88, .y = 1 };
        chunk.codes[0] = .{ .x = 1, .y = 6 * 256 + 15 };
        const v = paint(chunk, 0, ground.SURFACE_TREES, -0.75, 0);
        try t.expectApproxEqAbs(@as(f32, 0.5), v[0], 0.00001);
        try t.expectApproxEqAbs(1 + noise, v[1], 0.00001);
        try t.expectEqual(@as(f32, -0.75), v[2]);
        const data = @as(u32, @intFromFloat(v[3])) - 2;
        try t.expectEqual(ground.SURFACE_TREES, data & 7);
        try t.expectEqual(27, (data >> 3) & 31);
        try t.expectEqual(63, (data >> 8) & 63);
        try t.expectEqual(63, (data >> 14) & 63);
        try t.expectEqual(15, data >> 20);
    }
}

test "reflection map follows the minimap axes and keeps underwater banks below the surface" {
    const t = std.testing;
    var m: Map = undefined;
    m.init();
    defer m.deinit();
    var heights = gd.PackedFloat32Array.fromSlice(&@as([9]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, 2, 2));
    const empty: [4]u8 = @splat(0);
    try t.expect(m.setCells(2, &empty, &empty, &empty, &empty, &empty, &.{ cells.BRIDGE_FOOT, 0, 0, 0 }, &.{ 0, cells.TREE, cells.TREE_GIANT, 0 }, &empty, &empty, &.{ 4, 0, 0, 0 }));
    m.water_level = 2;
    var pixels: [16]u8 = @splat(37);
    shoreHeights(&m, &pixels);
    try t.expectEqualSlices(u8, &.{ 37, 37, 37, 16, 37, 37, 37, 152, 37, 37, 37, 80, 37, 37, 37, 40 }, &pixels);
}

test "a partial chunk uses the shared terrain corners and a sloped bridge over water" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 33;
    var heights = gd.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((n + 1) * (n + 1));
    @memset(heights.itemsMut(), 1);
    heights.itemsMut()[0] = -1;
    try t.expect(m.setHeights(&heights, n, 2));
    const empty: [n * n]u8 = @splat(0);
    var path = empty;
    path[0] = 1;
    var deck: [n * n]f32 = @splat(0);
    deck[0] = 1.4;
    var decks = empty;
    decks[0] = cells.BRIDGE_FOOT;
    try t.expect(m.setCells(n, &empty, &path, &empty, &empty, &empty, &decks, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const counts = try add(&mesh, m);
    try t.expectEqual(n * n, counts.cells);
    try t.expectEqual(1, counts.water);
    try t.expectEqual(1, counts.bridges);
    try t.expectEqual(@as(f32, -1), mesh.vertices.items[0].pos[1]);
    try t.expectEqual(@as(f32, 0), mesh.vertices.items[6].pos[1]);
    try t.expectEqual(@as(f32, -3), mesh.vertices.items[6].color[3]);
    try t.expectEqual(@as(f32, 1), mesh.vertices.items[6].color[0]);
    try t.expect(mesh.vertices.items[7].color[0] < 0);
    for (mesh.vertices.items) |v| for (v.pos) |c| try t.expect(std.math.isFinite(c));
}

test "bridge markings meet between lanes on either axis, rails stay on the outside" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 9;
    var h = gd.PackedFloat32Array.init();
    defer h.deinit();
    h.resize((n + 1) * (n + 1));
    @memset(h.itemsMut(), -1);
    try t.expect(m.setHeights(&h, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0.5);
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]bool{ false, true }) |along_z| {
        var roads = empty;
        var spans = empty;
        const kind = cells.BRIDGE_ROAD | (if (along_z) cells.BRIDGE_ALONG_Z else @as(u8, 0));
        for (2..6) |i| for (1..8) |k| {
            const slot = if (along_z) k * n + i else i * n + k;
            roads[slot] = 1;
            spans[slot] = kind;
        };
        try t.expect(m.setCells(n, &empty, &empty, &roads, &empty, &empty, &spans, &empty, &empty, &empty, &deck));
        for ([_]u32{ 15, 2, 1, 15 }, 2..) |mark, lane| {
            const i: i64 = @intCast(lane);
            const x = if (along_z) i else 4;
            const z = if (along_z) 4 else i;
            const code = roadMark(m, x, z, along_z);
            try t.expectEqual(if (!along_z and mark != 15) mark * 4 else mark, code >> 4);
            mesh.clear();
            // With the Blender parts the terrain keeps only the strips, and
            // the posts go to the model library.
            try bridge(.{ .paint = &mesh }, m, x, z, kind, true);
            const strips = mesh.vertices.items.len;
            var placed: std.ArrayList(BridgePlaced) = .empty;
            defer placed.deinit(t.allocator);
            try bridge(.{ .place = .{ .a = t.allocator, .out = &placed } }, m, x, z, kind, true);
            try t.expectEqual(strips, mesh.vertices.items.len);
            try t.expect(placed.items.len >= 1);
            mesh.clear();
            try bridge(.{ .paint = &mesh }, m, x, z, kind, false);
            try t.expect(mesh.vertices.items.len > strips);
            var high = false;
            var marked: usize = 0;
            for (mesh.vertices.items) |v| {
                high = high or v.pos[1] > 1;
                if (v.color[3] == @as(f32, @floatFromInt(2 + ground.SURFACE_ROAD + 8 * code))) marked += 1;
            }
            try t.expectEqual(mark == 15, high);
            try t.expectEqual(12, marked);
        }
    }
}

test "bridge casters follow a sloping deck and clear on demolition" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 8;
    var h = gd.PackedFloat32Array.init();
    defer h.deinit();
    h.resize((n + 1) * (n + 1));
    @memset(h.itemsMut(), -1);
    try t.expect(m.setHeights(&h, n, 2));
    const empty: [n * n]u8 = @splat(0);
    var cache: BridgeShadows = .{};
    defer cache.shapes.deinit(t.allocator);
    for ([_]u8{ cells.BRIDGE_ROAD, cells.BRIDGE_TRACK, cells.BRIDGE_FOOT }) |kind| {
        for ([_]bool{ false, true }) |along_z| {
            const code = kind | (if (along_z) cells.BRIDGE_ALONG_Z else @as(u8, 0));
            const i = 3 * n + 3;
            const step: usize = if (along_z) n else 1;
            var spans = empty;
            spans[i - step] = code;
            spans[i] = code;
            spans[i + step] = code;
            var deck: [n * n]f32 = @splat(0.5);
            deck[i] = 1;
            deck[i + step] = 1.5;
            var ways = empty;
            for ([_]usize{ i - step, i, i + step }) |slot| ways[slot] = 1;
            try t.expect(m.setCells(n, &empty, if (kind == cells.BRIDGE_FOOT) &ways else &empty, if (kind == cells.BRIDGE_ROAD) &ways else &empty, if (kind == cells.BRIDGE_TRACK) &ways else &empty, &empty, &spans, &empty, &empty, &empty, &deck));
            try cache.rebuild(t.allocator, m, false);
            try t.expect(cache.ready);
            var middle: usize = 0;
            const axis: usize = if (along_z) 2 else 0;
            for (cache.shapes.items) |shape| {
                const w = shape.world;
                const center = shape.sphere.center;
                const len = @sqrt(geo.dot(w[0..3].*, w[0..3].*));
                // Two half-cell cuboids form the middle deck. Skip the
                // shorter cross-head and narrower rails, ties and piles.
                if (len < 1.7 or w[8 + axis] < 0.99 or center[axis] <= 6 or center[axis] >= 8) continue;
                const top = bounds.point(w, .{ 0, 0.5, 0 });
                const tip = bounds.point(w, .{ 0, 0.5, 0.5 });
                const slab: f32 = if (kind == cells.BRIDGE_ROAD) 0.03 else 0;
                try t.expectApproxEqAbs(@as(f32, 1.025) + (top[axis] - 7) * 0.25 - slab, top[1], 0.005);
                try t.expectApproxEqAbs(@as(f32, 0.125), tip[1] - top[1], 0.005);
                try t.expect(shape.sphere.radius > 1);
                middle += 1;
            }
            try t.expectEqual(2, middle);
            try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
            try cache.rebuild(t.allocator, m, false);
            try t.expectEqual(0, cache.shapes.items.len);
        }
    }
}

test "route tags retain cross-chunk curves, inner notches and both diagonal track lines" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 64;
    var heights = gd.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((n + 1) * (n + 1));
    @memset(heights.itemsMut(), 1);
    try t.expect(m.setHeights(&heights, n, 2));
    const empty: [n * n]u8 = @splat(0);
    var road = empty;
    var track = empty;
    var mid = empty;
    for (30..35) |z| {
        for (30..35) |x| road[z * n + x] = 1;
    }
    road[30 * n + 30] = 0;
    road[5 * n + 6] = 1;
    road[6 * n + 5] = 1;
    road[6 * n + 6] = 1;
    for (20..23) |z| {
        for (46..49) |x| track[z * n + x] = 1;
    }
    track[20 * n + 46] = 0;
    var tree = empty;
    tree[20 * n + 46] = 1; // the forest floor in the notch
    for (0..6) |i| {
        for ([_]usize{ (38 + i) * n + 4 + i, (50 - i) * n + 39 + i }) |anchor| {
            mid[anchor] = 1;
            for ([_]usize{ 0, 1, n, n + 1 }) |d| track[anchor + d] = 1;
        }
    }
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &road, &track, &mid, &empty, &tree, &empty, &empty, &deck));
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    _ = try addWithFences(&mesh, m, false);
    try t.expectEqual(n * n * 6, mesh.vertices.items.len);
    // A curve spans four independent chunks. Every corner must deliver
    // identical flat data, including on bare ground beside the pavement.
    const Sample = struct { x: usize, z: usize, surface: u8, bend: u32, axis: u32 = 0 };
    for ([_]Sample{
        .{ .x = 30, .z = 30, .surface = 0, .bend = 1 },
        .{ .x = 30, .z = 33, .surface = 5, .bend = 4 },
        .{ .x = 33, .z = 30, .surface = 5, .bend = 19 },
        .{ .x = 33, .z = 33, .surface = 5, .bend = 22 },
        .{ .x = 35, .z = 33, .surface = 0, .bend = 34 },
        .{ .x = 5, .z = 5, .surface = 0, .bend = 201 },
        .{ .x = 6, .z = 5, .surface = 5, .bend = 207 },
        .{ .x = 46, .z = 20, .surface = 3, .bend = 401 },
        .{ .x = 48, .z = 22, .surface = 2, .bend = 411 },
        .{ .x = 8, .z = 42, .surface = 2, .bend = 1024 - 34, .axis = 3 },
        .{ .x = 8, .z = 44, .surface = 0, .bend = 1024 - 34, .axis = 3 },
        .{ .x = 41, .z = 48, .surface = 2, .bend = 1024 + 91, .axis = 12 },
    }) |s| {
        const block = s.z / 32 * 2 + s.x / 32;
        const first = (block * 32 * 32 + s.z % 32 * 32 + s.x % 32) * 6;
        for (mesh.vertices.items[first..][0..6]) |v| {
            try t.expect(v.color[3] <= -16);
            const route = @as(u32, @intFromFloat(-v.color[3])) - 16;
            try t.expectEqual(s.surface, route & 7);
            try t.expectEqual(s.bend, route >> 11);
            if (s.axis != 0) try t.expectEqual(s.axis, (route >> 7) & 15);
        }
    }
}

test "terrain chunks rebuild edited borders and match a cold shoreline and bridge" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 2 * tile_size + 1;
    var heights = gd.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((n + 1) * (n + 1));
    @memset(heights.itemsMut(), 1);
    try t.expect(m.setHeights(&heights, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    var cache = Cache{ .allocator = t.allocator };
    defer cache.deinit();
    var land = Mesh.init(t.allocator);
    defer land.deinit();
    land.terrain_cache = &cache;
    var lakes = Mesh.init(t.allocator);
    defer lakes.deinit();
    const first = try addLayers(&land, &lakes, m, false);
    try t.expectEqual(n * n, first.cells);
    try t.expectEqual(9, cache.tiles.len);
    const distant = cache.tiles[8].land.vertices.ptr;
    const before: u32 = @intCast(land.vertices.items.len);
    const old = try cache.snapshot(t.allocator, before, before, before);
    defer t.allocator.free(old);
    try t.expectEqual(18, old.len);
    try t.expectEqual(0, (try cache.snapshot(t.allocator, 9, 9, 9)).len);
    // A corner on the first four tiles. Include a nearby deck and the
    // furthest cell that can affect a lane mark in the first column.
    const e = tile_size;
    heights.itemsMut()[e * (n + 1) + e] = -1;
    try t.expect(m.patchHeights(&heights, n, 2, e, e, e, e));
    try t.expect(m.setCell(n * e + e, cells.PATH, cells.BRIDGE_FOOT, 0, 1.5, false));
    const key = tileKey(m, 0, 0);
    _ = m.setCell(e + 7, cells.ROAD, 0, 0, 0, false);
    try t.expect(tileKey(m, 0, 0) != key);
    land.clear();
    lakes.clear();
    const edited = try addLayers(&land, &lakes, m, false);
    try t.expectEqual(4, edited.water);
    try t.expectEqual(1, edited.bridges);
    try t.expect(distant == cache.tiles[8].land.vertices.ptr);
    for (old[0..9], cache.tiles, 0..) |r, tile, i| {
        try t.expectEqual(i % 3 < 2 and i / 3 < 2, tile.key.? != r.key);
    }
    var cold = Cache{ .allocator = t.allocator };
    defer cold.deinit();
    var other = Mesh.init(t.allocator);
    defer other.deinit();
    other.terrain_cache = &cold;
    var water = Mesh.init(t.allocator);
    defer water.deinit();
    try t.expectEqual(edited, try addLayers(&other, &water, m, false));
    try t.expectEqualSlices(Vertex, other.vertices.items, land.vertices.items);
    try t.expectEqualSlices(Vertex, water.vertices.items, lakes.vertices.items);
    const old_key = cache.tiles[8].key;
    m.water_level = 2;
    try t.expect(old_key.? != tileKey(m, 2 * e, 2 * e));
}

test "a raised mountain turns to rock and a planted wood greens the savanna on the next build" {
    const t = std.testing;
    const n = 64;
    const m = try t.allocator.create(Map);
    defer t.allocator.destroy(m);
    m.init();
    defer m.deinit();
    const Packed = park.storage.host.PackedFloat32Array;
    var heights: [(n + 1) * (n + 1)]f32 = @splat(4);
    var low = Packed.fromSlice(&heights);
    defer low.deinit();
    try t.expect(m.setHeights(&low, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    const dry: [17 * 17]u8 = @splat(0);
    var cache = Cache{ .allocator = t.allocator };
    defer cache.deinit();
    const look = struct {
        fn at(c: *Cache, map: *Map, climate: Climate) ![2]u32 {
            var land = Mesh.init(t.allocator);
            defer land.deinit();
            var lakes = Mesh.init(t.allocator);
            defer lakes.deinit();
            land.terrain_cache = c;
            land.climate = climate;
            try c.compare(map, 1 ^ climate.id());
            _ = try addLayers(&land, &lakes, map, false);
            c.finish();
            // The first corner of cell (32, 32): dryness in percent, rock.
            for (land.vertices.items) |v| if (v.pos[0] == 64 and v.pos[2] == 64 and v.color[3] >= 2) {
                const data = @as(u32, @intFromFloat(v.color[3])) - 2;
                return .{ @intFromFloat(@round(v.color[0] * 100)), (data >> 14) & 63 };
            };
            return error.MissingGround;
        }
    }.at;
    const soft = try Climate.read(&dry, n);
    const plain = try look(&cache, m, .{});
    try t.expect(plain[0] < 60);
    const savanna = try look(&cache, m, soft);
    try t.expect(savanna[0] > 95 and savanna[1] == 0);
    // Trees no closer than four cells, in the neighboring tiles too.
    for (24..42) |z| for (24..42) |x| {
        if (@max(x, 33) - @min(x, 32) > 4 and (x + z) % 2 == 0) m.tree[z * n + x] = cells.TREE;
    };
    const wood = try look(&cache, m, soft);
    try t.expect(wood[0] < 40);
    @memset(m.tree, 0);
    @memset(&heights, 40);
    var high = Packed.fromSlice(&heights);
    defer high.deinit();
    try t.expect(m.setHeights(&high, n, 2));
    const mountain = try look(&cache, m, soft);
    try t.expect(mountain[1] > 50);
}

test "changed blocks cover every cell near a change and none far away" {
    const t = std.testing;
    var on: [9]bool = @splat(false);
    const blocks = Blocks{ .side = 3, .on = &on };
    blocks.mark(.{ .x0 = 7, .z0 = 17, .x1 = 9, .z1 = 18 });
    blocks.mark(.{ .x0 = 5, .z0 = 5, .x1 = 5, .z1 = 9 });
    try t.expectEqualSlices(bool, &.{ false, false, false, false, false, false, true, true, false }, &on);
    try t.expect(blocks.any(.{ .x0 = 0, .z0 = 10, .x1 = 1, .z1 = 17 }));
    try t.expect(blocks.any(.{ .x0 = 15, .z0 = 23, .x1 = 90, .z1 = 90 }));
    try t.expect(!blocks.any(.{ .x0 = 16, .z0 = 0, .x1 = 24, .z1 = 24 }));
    try t.expect(!blocks.any(.{ .x0 = 0, .z0 = 0, .x1 = 24, .z1 = 16 }));
}

test "a lake joined to the sea and cut off again takes the right level all over" {
    const t = std.testing;
    const n = 80;
    const m = try t.allocator.create(Map);
    defer t.allocator.destroy(m);
    m.init();
    defer m.deinit();
    const heights: [(n + 1) * (n + 1)]f32 = @splat(-3);
    var bed = park.storage.host.PackedFloat32Array.fromSlice(&heights);
    defer bed.deinit();
    try t.expect(m.setHeights(&bed, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    m.lake_drop = 1;
    @memset(m.flags, cells.WATER);
    @memset(m.sea, 0);
    var kept = Cache{ .allocator = t.allocator };
    defer kept.deinit();
    const build = struct {
        fn at(c: *Cache, map: *Map, lakes: *Mesh) !void {
            var land = Mesh.init(t.allocator);
            defer land.deinit();
            lakes.clear();
            land.terrain_cache = c;
            try c.compare(map, 1);
            _ = try addLayers(&land, lakes, map, false);
            c.finish();
        }
    }.at;
    var warm = Mesh.init(t.allocator);
    defer warm.deinit();
    try build(&kept, m, &warm);
    for ([_]usize{ n, n / 2 + 3, 0 }) |salt| {
        // The sea's reach changes, and the shore on one side gets wet or
        // dry. The middle stays as wet as it was.
        @memset(m.sea, 0);
        @memset(m.sea[0 .. salt * n], 1);
        for (0..n) |z| m.flags[z * n] ^= cells.WATER;
        try build(&kept, m, &warm);
        try t.expect(!kept.gradual());
        var cold = Cache{ .allocator = t.allocator };
        defer cold.deinit();
        var fresh = Mesh.init(t.allocator);
        defer fresh.deinit();
        try build(&cold, m, &fresh);
        try t.expectEqualSlices(Vertex, fresh.vertices.items, warm.vertices.items);
    }
    m.lake_drop += 0.05;
    try build(&kept, m, &warm);
    try t.expect(kept.gradual());
}

test "a lake step redraws its whole bank" {
    const t = std.testing;
    const n = 64;
    const m = try t.allocator.create(Map);
    defer t.allocator.destroy(m);
    m.init();
    defer m.deinit();
    var heights: [(n + 1) * (n + 1)]f32 = undefined;
    // A gentle, uneven bank: the water's edge crosses many tiles and leaves
    // cells with a single wet corner.
    for (&heights, 0..) |*h, i| {
        const x: f32 = @floatFromInt(i % (n + 1));
        const z: f32 = @floatFromInt(i / (n + 1));
        h.* = (x - 32) * 0.04 + 0.5 * @sin(x * 1.7) * @sin(z * 1.3);
    }
    var bed = park.storage.host.PackedFloat32Array.fromSlice(&heights);
    defer bed.deinit();
    try t.expect(m.setHeights(&bed, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    @memset(m.sea, 0);
    var kept = Cache{ .allocator = t.allocator };
    defer kept.deinit();
    for ([_]f64{ 0, 0.05, 0.1, 0.15, 0.1, 0.05, 0 }) |drop| {
        m.lake_drop = drop;
        for (0..n) |z| for (0..n) |x| {
            m.flags[z * n + x] = if (m.cellHeight(@intCast(x), @intCast(z)) < m.water_level - drop) cells.WATER else 0;
        };
        var cold = Cache{ .allocator = t.allocator };
        defer cold.deinit();
        var meshes: [4]Mesh = undefined;
        for (&meshes) |*mesh| mesh.* = Mesh.init(t.allocator);
        defer for (&meshes) |*mesh| mesh.deinit();
        for ([_]*Cache{ &kept, &cold }, 0..) |c, i| {
            meshes[i].terrain_cache = c;
            try c.compare(m, 1);
            _ = try addLayers(&meshes[i], &meshes[i + 2], m, false);
            c.finish();
        }
        try t.expectEqualSlices(Vertex, meshes[3].vertices.items, meshes[2].vertices.items);
        try t.expectEqual(meshes[1].vertices.items.len, meshes[0].vertices.items.len);
        for (meshes[1].vertices.items, meshes[0].vertices.items) |fresh, warm| {
            // Higher ground keeps an old height above the lakes, which only
            // darkens it below half a meter.
            var same = warm;
            if (@min(fresh.color[2], warm.color[2]) >= 0.5) same.color[2] = fresh.color[2];
            try t.expectEqual(fresh, same);
        }
    }
}
