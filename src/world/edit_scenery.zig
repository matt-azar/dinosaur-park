//! A sparse set of plant and rock changes, indexed by source cell. Untouched
//! scenery keeps the exact transforms of the original capture, including jitter.
const std = @import("std");
const park = @import("park");
const forest = @import("generation/forest.zig");
const scenery = @import("../presentation/scenery.zig");
const Grid = @import("world_grid.zig").Grid;
const Row = scenery.Row;
const Allocator = std.mem.Allocator;

pub const Tool = enum { tree, giant_tree, rock, low_plant, clear };
pub const Change = struct {
    /// `wild` puts a tree the caller made in place of what stands there.
    op: enum { keep, clear, plant, rock, wild } = .keep,
    shape: u8 = 0,
    size: u8 = 0,
    existing_rock: bool = false,
    /// A low plant shares its cell with a tree, so it changes by itself.
    low: enum { keep, clear, plant } = .keep,
    existing_low: bool = false,

    fn rock(self: Change) bool {
        return self.existing_rock or self.op == .rock;
    }

    fn undergrowth(self: Change) bool {
        return self.low == .plant or (self.low == .keep and self.existing_low);
    }

    /// Nothing stands here any more, neither tree, rock nor low plant.
    pub const cleared: Change = .{ .op = .clear, .low = .clear };
};

pub const Rock = struct {
    /// Shapes 0-4 are the code-built rocks. Neither the build menu nor
    /// island generation places them any more, but saves still hold them. The rest are
    /// Poly Haven scans (CC0, docs/handoffs/polyhaven-rocks.md). Append new
    /// shapes: saves store the number.
    pub const names = [_][]const u8{
        "Boulder",       "Slab",        "Standing stone",  "Outcrop",       "Crag",
        "Scanned rock",  "Fallen log",  "Scanned boulder", "Dark rock",     "Granite boulder",
        "Granite block", "Red stone",   "Mossy rock",      "Mossy outcrop", "Mossy stone",
        "Mossy boulder", "Mossy block", "Fallen trunk",    "Dry branches",
    };
    pub const scan = 5;
    /// What the Log brush offers, in R order, before "mixed": the dead wood.
    pub const logs = [_]u8{ 6, 17, 18 };
    /// What the Rocks brush offers.
    pub const menu = [_]u8{ 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    pub const mixed = names.len;
    pub const sizes = 8;

    comptime {
        std.debug.assert(names.len == forest.rock_shapes);
        for (logs) |log| std.debug.assert(log < names.len and std.mem.findScalar(u8, &menu, log) == null);
        for (menu) |shape| std.debug.assert(shape < names.len);
        std.debug.assert(std.mem.eql(u8, &menu, &forest.generated_shapes));
    }

    /// A brush's R key: step through its `shapes`, then "mixed".
    pub fn cycle(shapes: []const u8, selected: u8, by: i8) u8 {
        const count: i16 = @intCast(shapes.len);
        var at = count;
        for (shapes, 0..) |shape, i| {
            if (shape == selected) at = @intCast(i);
        }
        const next = @mod(at + by, count + 1);
        return if (next == count) mixed else shapes[@intCast(next)];
    }

    pub fn cost(size: u8) u64 {
        return 20 * (@as(u64, size) + 1);
    }

    pub fn width(size: u8) f32 {
        var meters: f32 = 0.6;
        for (0..size) |_| meters *= 1.4;
        return meters;
    }

    /// Rocks.mixed_shape uses Terrain._hash01. The preview and the final
    /// command need the same shape, without advancing a random stream.
    pub fn shapeAt(shapes: []const u8, selected: u8, x: i64, z: i64) u8 {
        if (selected != mixed) return selected;
        const h = ((x * 11 + 5) *% 73856093) ^ ((z * 17 + 3) *% 19349663);
        const bits = (h ^ (h >> 13)) *% 1274126177;
        const fraction = @as(f64, @floatFromInt(bits & 0xffff)) / 65535;
        return shapes[@intFromFloat(fraction * (@as(f64, @floatFromInt(shapes.len)) - 0.001))];
    }
};

/// Rows that low plants leave free, so saplings can still sprout beside them.
const low_room = 16384;

/// Rocks and low plants live in SCN1, outside the pathfinding map. Carry occupancy in
/// the draft so repeated stamps and a later clear see prior changes.
pub fn initChanges(g: *const Grid, changes: []Change, rows: []const Row) void {
    @memset(changes, .{});
    for (rows) |row| {
        if (row.kind != .rock and row.kind != .low_plant) continue;
        const x: usize = @intFromFloat(row.x / g.h.cell);
        const z: usize = @intFromFloat(row.z / g.h.cell);
        if (x >= g.h.n or z >= g.h.n) continue;
        const change = &changes[z * g.h.n + x];
        if (row.kind == .rock) change.existing_rock = true else change.existing_low = true;
    }
}

pub fn covered(g: *const Grid, i: usize) bool {
    return g.built[i] | g.bridge[i] | g.path[i] | g.road[i] | g.track[i] != 0;
}

/// Keep automated planting on gentle slopes. The player's brush can
/// plant any dry, open cell, just like ParkMap.can_place_tree.
pub fn plantable(m: *const park.map.Map, x: i64, z: i64) bool {
    return openForTree(m, x, z) and m.cellSlope(x, z) <= 2.5;
}

pub fn openForTree(m: *const park.map.Map, x: i64, z: i64) bool {
    return m.tree[m.index(x, z)] == 0 and openForLowPlant(m, x, z);
}

/// Low plants also grow under trees.
pub fn openForLowPlant(m: *const park.map.Map, x: i64, z: i64) bool {
    const i = m.index(x, z);
    return m.bridge[i] == 0 and
        m.flags[i] & (park.map.BUILT | park.map.PATH | park.map.TRACK | park.map.ROAD | park.map.WATER) == 0 and
        m.isWalkable(x, z);
}

pub fn apply(g: *Grid, changed: []Change, tool: Tool, x: usize, z: usize, width: usize, depth: usize, shape: u8, size: u8) !void {
    if (tool == .rock and (shape >= Rock.names.len or size >= Rock.sizes)) return error.InvalidRock;
    const n = g.h.n;
    if (x >= n or z >= n or width == 0 or depth == 0 or width > n - x or depth > n - z) return error.InvalidEditBounds;
    for (z..z + depth) |row| {
        for (x..x + width) |col| {
            const i = row * n + col;
            if (tool == .clear) {
                g.tree[i] = 0;
                changed[i] = .cleared;
                continue;
            }
            const change = &changed[i];
            if (tool == .low_plant) {
                if (covered(g, i) or g.water[i] != 0 or change.rock() or change.undergrowth()) return error.SceneryBlocked;
                change.low = .plant;
                continue;
            }
            if (covered(g, i) or g.tree[i] != 0 or change.rock()) return error.SceneryBlocked;
            if (tool == .rock) {
                change.* = .{ .op = .rock, .shape = shape, .size = size, .low = .clear };
                continue;
            }
            if (g.water[i] != 0) return error.SceneryBlocked;
            if (tool == .giant_tree) {
                for (row -| 2..@min(row + 3, n)) |nz| {
                    for (col -| 2..@min(col + 3, n)) |nx| {
                        if ((nx != col or nz != row) and g.tree[nz * n + nx] == park.map.TREE_GIANT)
                            return error.GiantTooClose;
                    }
                }
            }
            g.tree[i] = if (tool == .giant_tree) park.map.TREE_GIANT else park.map.TREE;
            change.op = .plant;
        }
    }
}

/// A bridge may add bank cells beyond the selected rectangle. Account for
/// those cells, and for trees flooded before a road or bridge was laid.
pub fn clearObstructions(g: *Grid, changed: []Change, original: *const park.map.Map) void {
    for (g.water, 0..) |wet, i| {
        // A flooded plant drowns. A rock follows the bed as it rises and
        // falls. Covering either with a bridge, lot or pavement clears it.
        const submerged = wet != 0 and !changed[i].rock();
        if (!submerged and !covered(g, i)) continue;
        const flags = original.flags[i];
        const old = flags & (park.map.BUILT | park.map.PATH | park.map.ROAD | park.map.TRACK) != 0 or original.bridge[i] != 0 or
            (submerged and flags & park.map.WATER != 0);
        if (!old or changed[i].op != .keep or changed[i].existing_rock or changed[i].undergrowth()) {
            g.tree[i] = 0;
            changed[i] = .cleared;
        }
    }
}

pub fn rebuild(allocator: Allocator, grid: *const Grid, changes: []const Change, seed: u64, rows: []const Row, original: *const park.map.Map, updated: *const park.map.Map, wild: []const Row, lots: ?[]const Row) ![]Row {
    const n = grid.h.n;
    const cell = grid.h.cell;
    var result: std.ArrayList(Row) = .empty;
    errdefer result.deinit(allocator);
    try result.ensureTotalCapacity(allocator, rows.len);
    for (rows) |row| {
        var r = row;
        switch (r.kind) {
            .broadleaf, .cycad, .conifer, .giant, .rock, .low_plant => {
                const x: usize = @intFromFloat(r.x / cell);
                const z: usize = @intFromFloat(r.z / cell);
                if (x < n and z < n) {
                    const change = changes[z * n + x];
                    if (if (r.kind == .low_plant) change.low != .keep else change.op != .keep) continue;
                }
                const delta = updated.heightAt(r.x, r.z) - original.heightAt(r.x, r.z);
                if (delta != 0) r.y = @floatCast(@as(f64, r.y) + delta);
            },
            else => if (lots != null) continue,
        }
        try result.append(allocator, r);
    }
    for (changes, 0..) |change, i| {
        if (change.low == .plant) {
            if (result.items.len >= scenery.max_rows - low_room) return error.InvalidSceneryLength;
            try result.append(allocator, forest.lowPlantRow(seed, n, cell, grid.heights, i));
        }
        const row = switch (change.op) {
            .keep, .clear, .wild => continue,
            .plant => forest.treeRow(seed, n, cell, grid.heights, i, grid.tree[i]),
            .rock => forest.rockRow(seed, n, cell, grid.heights, i, change.shape, change.size),
        };
        if (result.items.len >= scenery.max_rows) return error.InvalidSceneryLength;
        try result.append(allocator, row);
    }
    for (wild) |row| {
        const x: usize = @intFromFloat(row.x / cell);
        const z: usize = @intFromFloat(row.z / cell);
        // A rising lake may have taken the place since.
        if (changes[z * n + x].op != .wild) continue;
        if (result.items.len >= scenery.max_rows) return error.InvalidSceneryLength;
        try result.append(allocator, row);
    }
    if (lots) |buildings| {
        if (result.items.len + buildings.len > scenery.max_rows) return error.InvalidSceneryLength;
        try result.appendSlice(allocator, buildings);
    }
    return result.toOwnedSlice(allocator);
}

test "rocks and trees need separate cells and an explicit clear permits replanting" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    var changes: [16 * 16]Change = @splat(.{});
    try apply(&g, &changes, .giant_tree, 3, 3, 1, 1, 0, 0);
    try t.expectError(error.GiantTooClose, apply(&g, &changes, .giant_tree, 5, 3, 1, 1, 0, 0));
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .rock, 3, 3, 1, 1, 4, 7));
    try t.expectEqual(park.map.TREE_GIANT, g.tree[3 * 16 + 3]);
    try apply(&g, &changes, .clear, 3, 3, 1, 1, 0, 0);
    try apply(&g, &changes, .rock, 3, 3, 1, 1, 4, 7);
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .tree, 3, 3, 1, 1, 0, 0));
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .rock, 3, 3, 1, 1, 1, 0));
    try t.expectEqual(0, g.tree[3 * 16 + 3]);
    try t.expectError(error.InvalidRock, apply(&g, &changes, .rock, 3, 3, 1, 1, Rock.names.len, 0));
    g.water[0] = 1;
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .tree, 0, 0, 1, 1, 0, 0));
    try apply(&g, &changes, .rock, 0, 0, 1, 1, 3, 7);
    try t.expectEqual(.rock, changes[0].op);
    g.heights[2] = 5;
    try apply(&g, &changes, .tree, 2, 0, 1, 1, 0, 0);
    try t.expectEqual(park.map.TREE, g.tree[2]);
    try apply(&g, &changes, .clear, 0, 0, 16, 16, 0, 0);
    try t.expectEqual(.clear, changes[3 * 16 + 3].op);
}

test "low plants share a cell with a tree, never with a rock, water or another low plant" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    var changes: [16 * 16]Change = @splat(.{});
    const at = 3 * 16 + 3;
    try apply(&g, &changes, .tree, 3, 3, 1, 1, 0, 0);
    try apply(&g, &changes, .low_plant, 3, 3, 2, 1, 0, 0);
    try t.expect(changes[at].op == .plant and changes[at].low == .plant and g.tree[at + 1] == 0);
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .low_plant, 3, 3, 1, 1, 0, 0));
    // A tree may be planted among them. A rock takes their place.
    try apply(&g, &changes, .tree, 4, 3, 1, 1, 0, 0);
    try t.expect(changes[at + 1].low == .plant);
    try apply(&g, &changes, .low_plant, 6, 3, 1, 1, 0, 0);
    try apply(&g, &changes, .rock, 6, 3, 1, 1, Rock.logs[2], 3);
    try t.expect(!changes[at + 3].undergrowth());
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .low_plant, 6, 3, 1, 1, 0, 0));
    g.water[0] = 1;
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .low_plant, 0, 0, 1, 1, 0, 0));
    // One that already stood there comes back as it was.
    changes[9].existing_low = true;
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .low_plant, 9, 0, 1, 1, 0, 0));
    try apply(&g, &changes, .clear, 9, 0, 1, 1, 0, 0);
    try t.expect(!changes[9].undergrowth());
}

test "each brush steps through its own shapes and mixes only those" {
    const t = std.testing;
    for ([_][]const u8{ &Rock.menu, &Rock.logs }) |shapes| {
        var shape: u8 = Rock.mixed;
        for (shapes) |next| {
            shape = Rock.cycle(shapes, shape, 1);
            try t.expectEqual(next, shape);
        }
        try t.expectEqual(Rock.mixed, Rock.cycle(shapes, shape, 1));
        try t.expectEqual(shapes[shapes.len - 1], Rock.cycle(shapes, Rock.mixed, -1));
        var seen: usize = 0;
        for (shapes) |wanted| {
            for (0..200) |i| if (Rock.shapeAt(shapes, Rock.mixed, @intCast(i), 7) == wanted) {
                seen += 1;
                break;
            };
        }
        try t.expectEqual(shapes.len, seen);
    }
}
