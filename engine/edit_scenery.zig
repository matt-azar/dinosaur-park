//! A sparse set of plant and rock changes, indexed by source cell. Untouched
//! scenery keeps the exact transforms of the original capture, including jitter.
const std = @import("std");
const park = @import("park");
const forest = @import("generation/forest.zig");
const scenery = @import("viewer/scenery.zig");
const Grid = @import("world_grid.zig").Grid;
const Row = scenery.Row;
const Allocator = std.mem.Allocator;

pub const Tool = enum { tree, giant_tree, rock, clear };
pub const Change = struct {
    op: enum { keep, clear, plant, rock } = .keep,
    shape: u8 = 0,
    size: u8 = 0,
};

/// Terrain shared by the tree tool and the exhibit adviser's planting
/// plan. Scenery rocks and the gap around giant crowns are checked separately.
pub fn plantable(m: *const park.map.Map, x: i64, z: i64) bool {
    const i = m.index(x, z);
    return m.tree[i] == 0 and m.bridge[i] == 0 and
        m.flags[i] & (park.map.BUILT | park.map.PATH | park.map.TRACK | park.map.ROAD | park.map.WATER) == 0 and
        m.isWalkable(x, z) and m.cellSlope(x, z) <= 2.5;
}

pub fn apply(g: *Grid, changed: []Change, tool: Tool, x: usize, z: usize, width: usize, depth: usize, shape: u8, size: u8) !void {
    if (tool == .rock and (shape >= 5 or size >= 8)) return error.InvalidRock;
    const n = g.h.n;
    if (x >= n or z >= n or width == 0 or depth == 0 or width > n - x or depth > n - z) return error.InvalidEditBounds;
    for (z..z + depth) |row| {
        for (x..x + width) |col| {
            const i = row * n + col;
            if (tool == .clear) {
                g.tree[i] = 0;
                changed[i] = .{ .op = .clear };
                continue;
            }
            if (g.built[i] | g.bridge[i] | g.path[i] | g.road[i] | g.track[i] | g.water[i] != 0)
                return error.SceneryBlocked;
            if (tool == .rock) {
                g.tree[i] = 0;
                changed[i] = .{ .op = .rock, .shape = shape, .size = size };
                continue;
            }
            const p = row * (n + 1) + col;
            const h = g.heights;
            const hi = @max(h[p], h[p + 1], h[p + n + 1], h[p + n + 2]);
            const lo = @min(h[p], h[p + 1], h[p + n + 1], h[p + n + 2]);
            if (hi - lo > 2.5) return error.TreeSlope;
            if (tool == .giant_tree) {
                for (row -| 2..@min(row + 3, n)) |nz| {
                    for (col -| 2..@min(col + 3, n)) |nx| {
                        if ((nx != col or nz != row) and g.tree[nz * n + nx] == park.map.TREE_GIANT)
                            return error.GiantTooClose;
                    }
                }
            }
            g.tree[i] = if (tool == .giant_tree) park.map.TREE_GIANT else park.map.TREE;
            changed[i] = .{ .op = .plant };
        }
    }
}

/// A bridge may add bank cells beyond the selected rectangle. Account for
/// those cells, and for trees flooded before a road or bridge was laid.
pub fn clearObstructions(g: *Grid, changed: []Change, original: *const park.map.Map) void {
    for (g.water, 0..) |wet, i| {
        const blocked = wet | g.built[i] | g.bridge[i] | g.path[i] | g.road[i] | g.track[i] != 0;
        const flags = original.flags[i];
        const old = flags & (park.map.WATER | park.map.BUILT | park.map.PATH | park.map.ROAD | park.map.TRACK) != 0 or original.bridge[i] != 0;
        if (blocked and (!old or changed[i].op != .keep)) {
            g.tree[i] = 0;
            changed[i] = .{ .op = .clear };
        }
    }
}

pub fn rebuild(allocator: Allocator, grid: *const Grid, changes: []const Change, seed: u64, rows: []const Row, original: *const park.map.Map, updated: *const park.map.Map, lots: ?[]const Row) ![]Row {
    const n = grid.h.n;
    const cell = grid.h.cell;
    var result: std.ArrayList(Row) = .empty;
    errdefer result.deinit(allocator);
    try result.ensureTotalCapacity(allocator, rows.len);
    for (rows) |row| {
        var r = row;
        switch (r.kind) {
            .broadleaf, .cycad, .conifer, .giant, .rock => {
                const x: usize = @intFromFloat(r.x / cell);
                const z: usize = @intFromFloat(r.z / cell);
                if (x < n and z < n and changes[z * n + x].op != .keep) continue;
                const delta = updated.heightAt(r.x, r.z) - original.heightAt(r.x, r.z);
                if (delta != 0) r.y = @floatCast(@as(f64, r.y) + delta);
            },
            else => if (lots != null) continue,
        }
        try result.append(allocator, r);
    }
    for (changes, 0..) |change, i| {
        const row = switch (change.op) {
            .keep, .clear => continue,
            .plant => forest.treeRow(seed, n, cell, grid.heights, i, grid.tree[i]),
            .rock => forest.rockRow(seed, n, cell, grid.heights, i, change.shape, change.size),
        };
        if (result.items.len >= scenery.max_rows) return error.InvalidSceneryLength;
        try result.append(allocator, row);
    }
    if (lots) |buildings| {
        if (result.items.len + buildings.len > scenery.max_rows) return error.InvalidSceneryLength;
        try result.appendSlice(allocator, buildings);
    }
    return result.toOwnedSlice(allocator);
}

test "a replacement updates the tree grid and checks shape, space, terrain and neighbors" {
    const t = std.testing;
    var g = try Grid.init(t.allocator, 16, 2, 0);
    defer g.deinit();
    var changes: [16 * 16]Change = @splat(.{});
    try apply(&g, &changes, .giant_tree, 3, 3, 1, 1, 0, 0);
    try t.expectError(error.GiantTooClose, apply(&g, &changes, .giant_tree, 5, 3, 1, 1, 0, 0));
    try apply(&g, &changes, .rock, 3, 3, 1, 1, 4, 7);
    try t.expectEqual(0, g.tree[3 * 16 + 3]);
    try t.expectError(error.InvalidRock, apply(&g, &changes, .rock, 3, 3, 1, 1, 5, 0));
    g.water[0] = 1;
    try t.expectError(error.SceneryBlocked, apply(&g, &changes, .tree, 0, 0, 1, 1, 0, 0));
    g.heights[2] = 5;
    try t.expectError(error.TreeSlope, apply(&g, &changes, .tree, 2, 0, 1, 1, 0, 0));
    try apply(&g, &changes, .clear, 0, 0, 16, 16, 0, 0);
    try t.expectEqual(.clear, changes[3 * 16 + 3].op);
}
