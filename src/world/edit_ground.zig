//! Sculpt a rectangle of terrain cells. Changing a corner can also change
//! the water classification of any cell touching it, including diagonals.
const std = @import("std");
const Grid = @import("world_grid.zig").Grid;

pub const Tool = enum { raise, lower, level, smooth };

/// Raise and lower by a positive number of meters. Level sets an absolute
/// height. Smooth blends one simultaneous pass at a strength in (0, 1].
/// A failed edit changes neither the heights nor the water grid.
pub fn apply(grid: *Grid, tool: Tool, x: usize, z: usize, width: usize, depth: usize, amount: f64) !void {
    return grade(grid, tool, x, z, width, depth, amount, null);
}

pub fn grade(grid: *Grid, tool: Tool, x: usize, z: usize, width: usize, depth: usize, amount: f64, guards: ?[]const Guard) !void {
    const n: usize = grid.h.n;
    if (x >= n or z >= n or width == 0 or depth == 0 or width > n - x or depth > n - z)
        return error.InvalidEditBounds;
    if (!std.math.isFinite(amount)) return error.InvalidTerrainAmount;
    switch (tool) {
        .raise, .lower => if (amount <= 0) return error.InvalidTerrainAmount,
        .level => {},
        .smooth => if (amount <= 0 or amount > 1) return error.InvalidTerrainAmount,
    }

    const sea = grid.h.level;
    const stride = n + 1;
    const alloc = grid.arena.child_allocator;
    const brush = try alloc.alloc(f32, (width + 1) * (depth + 1));
    defer alloc.free(brush);
    for (z..z + depth + 1) |vz| {
        for (x..x + width + 1) |vx| {
            const i = vz * stride + vx;
            const old: f64 = grid.heights[i];
            const next = switch (tool) {
                .raise => old + amount,
                .lower => old - amount,
                .level => amount,
                .smooth => blk: {
                    // Clamp the stencil at map edges. Give the center half
                    // the total weight to damp alternating high and low rows.
                    const left = grid.heights[if (vx == 0) i else i - 1];
                    const right = grid.heights[if (vx == n) i else i + 1];
                    const top = grid.heights[if (vz == 0) i else i - stride];
                    const bottom = grid.heights[if (vz == n) i else i + stride];
                    const sum = @as(f64, left) + right + top + bottom;
                    break :blk old + amount * (sum - 4 * old) / 8;
                },
            };
            if (!(next >= sea - 6 and next <= sea + 72)) return error.TerrainOutOfRange;
            const value: f32 = @floatCast(next);
            if (!std.math.isFinite(value)) return error.TerrainOutOfRange;
            const target = &brush[(vz - z) * (width + 1) + vx - x];
            if (guards) |mask| {
                target.* = constrain(grid, mask, vx, vz, value);
                continue;
            }
            target.* = value;
            if (value == grid.heights[i]) continue;
            if ((vx == 0 or vz == 0 or vx == n or vz == n) and old < sea and value >= sea)
                return error.IslandBorder;
            if (locked(grid, vx, vz)) return error.TerrainLocked;
        }
    }
    try install(grid, brush, x, z, width, depth);
}

/// Every adjacent cell owns this corner, as in ParkMap.is_vertex_locked.
pub fn locked(grid: *const Grid, vx: usize, vz: usize) bool {
    const n: usize = grid.h.n;
    for (vz -| 1..@min(vz + 1, n)) |cz| {
        for (vx -| 1..@min(vx + 1, n)) |cx| {
            const cell = cz * n + cx;
            if (grid.built[cell] != 0 or grid.bridge[cell] != 0) return true;
        }
    }
    return false;
}

pub const Guard = enum { open, dry, fixed };

fn infrastructure(g: *const Grid, i: usize) bool {
    const n = g.h.n;
    const west = i + i / n;
    return g.path[i] != 0 or g.road[i] != 0 or g.track[i] != 0 or g.mid[i] != 0 or
        g.bollard[i] != 0 or g.h.entrance == i or g.h.entrance2 == i or
        g.hp_h[i] > 0 or g.hp_h[i + n] > 0 or g.hp_v[west] > 0 or g.hp_v[west + 1] > 0;
}

/// Player strokes skip protected corners individually. Check all four owners
/// against the original terrain so scan order cannot change the result.
/// A dry cell can contain a submerged triangle even when its average is dry.
pub fn constrain(g: *const Grid, guards: []const Guard, vx: usize, vz: usize, value: f32) f32 {
    const n: usize = g.h.n;
    const stride = n + 1;
    const old = g.heights[vz * stride + vx];
    if (value == old or locked(g, vx, vz)) return old;
    const sea = g.h.level;
    if ((vx == 0 or vz == 0 or vx == n or vz == n) and old < sea and value >= sea) return old;
    for (vz -| 1..@min(vz + 1, n)) |cz| {
        for (vx -| 1..@min(vx + 1, n)) |cx| {
            const i = cz * n + cx;
            const guard = guards[i];
            if (guard == .fixed) return old;
            if (g.water[i] != 0) {
                if (guard == .dry) return old;
                if (value > old and (cx == 0 or cz == 0 or cx + 1 == n or cz + 1 == n)) return old;
            }
            if (value >= old or (guard == .open and !infrastructure(g, i))) continue;
            const a = cz * stride + cx;
            if (value < sea or @min(g.heights[a], g.heights[a + 1], g.heights[a + stride], g.heights[a + stride + 1]) < sea) return old;
        }
    }
    return value;
}

/// Both tools update the same water mask and protect the same infrastructure.
pub fn install(grid: *Grid, brush: []f32, x: usize, z: usize, width: usize, depth: usize) !void {
    const n: usize = grid.h.n;
    const sea = grid.h.level;
    // Temporarily install the new corners to use Grid.height's exact water
    // test. Keep the old corners in brush until every flooded cell is safe.
    swapBrush(grid, brush, x, z, width, depth);
    errdefer swapBrush(grid, brush, x, z, width, depth);
    const columns = @min(x + width + 1, n);
    const rows = @min(z + depth + 1, n);
    for (z -| 1..rows) |cz| {
        for (x -| 1..columns) |cx| {
            const i = cz * n + cx;
            const wet = grid.height(i) < sea;
            if (wet == (grid.water[i] != 0)) continue;
            if (!wet) {
                if (cx == 0 or cz == 0 or cx + 1 == n or cz + 1 == n) return error.IslandBorder;
                continue;
            }
            if (infrastructure(grid, i)) return error.WouldFloodInfrastructure;
        }
    }
    for (z -| 1..rows) |cz| {
        for (x -| 1..columns) |cx| {
            const i = cz * n + cx;
            grid.water[i] = @intFromBool(grid.height(i) < sea);
        }
    }
}

fn swapBrush(grid: *Grid, brush: []f32, x: usize, z: usize, width: usize, depth: usize) void {
    const stride = grid.h.n + 1;
    for (0..depth + 1) |row| {
        const start = (z + row) * stride + x;
        const offset = row * (width + 1);
        for (grid.heights[start..][0 .. width + 1], brush[offset..][0 .. width + 1]) |*height, *stored|
            std.mem.swap(f32, height, stored);
    }
}

const t = std.testing;
const size = 8;
fn flat(height: f32, sea: f64) !Grid {
    var grid = try Grid.init(t.allocator, size, 2, sea);
    @memset(grid.heights, height);
    grid.updateWater();
    return grid;
}

test "raise and lower touch exactly the selected rectangle's inclusive corner bounds" {
    var g = try flat(1, 0);
    defer g.deinit();
    try apply(&g, .raise, 2, 3, 3, 2, 2.25);
    for (g.heights, 0..) |h, i| {
        const x = i % (size + 1);
        const z = i / (size + 1);
        try t.expectEqual(if (x >= 2 and x <= 5 and z >= 3 and z <= 5) @as(f32, 3.25) else 1, h);
    }
    try apply(&g, .lower, 2, 3, 3, 2, 2.25);
    for (g.heights) |h| try t.expectEqual(1, h);
    try apply(&g, .level, 1, 1, 1, 1, 0);
    try t.expectEqual(0, g.height(size + 1));
    try t.expectEqual(0, g.water[size + 1]);
}

test "the water mask follows adjacent and diagonal cells even with a raised sea level" {
    var g = try flat(11, 10);
    defer g.deinit();
    try apply(&g, .level, 3, 2, 1, 1, 4);
    for (g.water, 0..) |wet, i| {
        const x = i % size;
        const z = i / size;
        try t.expectEqual(x >= 2 and x <= 4 and z >= 1 and z <= 3, wet != 0);
    }
    try apply(&g, .raise, 3, 2, 1, 1, 6);
    for (g.water) |wet| try t.expectEqual(0, wet);
    try apply(&g, .level, 3, 2, 1, 1, 82);
    try t.expectEqual(82, g.height(2 * size + 3));
}

test "smoothing samples a single snapshot with symmetric weights including at edges" {
    var g = try flat(0, -1);
    defer g.deinit();
    const stride = size + 1;
    const center = 4 * stride + 4;
    g.heights[center] = 8;
    g.heights[0] = 8;
    g.heights[g.heights.len - 1] = 8;
    try apply(&g, .smooth, 0, 0, size, size, 1);
    try t.expectEqual(4, g.heights[center]);
    for ([_]usize{ center - 1, center + 1, center - stride, center + stride }) |i|
        try t.expectEqual(1, g.heights[i]);
    try t.expectEqual(0, g.heights[center + stride + 1]);
    try t.expectEqual(6, g.heights[0]);
    try t.expectEqual(6, g.heights[g.heights.len - 1]);
    try apply(&g, .smooth, 4, 4, 1, 1, 0.5);
    try t.expectEqual(3.25, g.heights[center]);
    try t.expectEqual(1, g.heights[center - 1]);
}

test "locked buildings and bridges protect shared corners but unchanged corners are allowed" {
    var g = try flat(1, 0);
    defer g.deinit();
    g.built[4 * size + 4] = 2;
    try t.expectError(error.TerrainLocked, apply(&g, .raise, 3, 3, 1, 1, 1));
    try apply(&g, .level, 3, 3, 1, 1, 1);
    g.bridge[size + 2] = 5;
    try t.expectError(error.TerrainLocked, apply(&g, .lower, 2, 2, 1, 1, 0.1));
    for (g.heights) |h| try t.expectEqual(1, h);
    try apply(&g, .raise, 6, 6, 1, 1, 1);
}

test "newly flooded pavement or a standing fence rolls back the entire brush" {
    var g = try flat(1, 0);
    defer g.deinit();
    const i = 4 * size + 4;
    for ([_][]u8{ g.path, g.road, g.track, g.mid, g.bollard }) |plane| {
        plane[i] = 1;
        try t.expectError(error.WouldFloodInfrastructure, apply(&g, .lower, 3, 3, 1, 1, 6));
        plane[i] = 0;
    }
    g.h.entrance = i;
    try t.expectError(error.WouldFloodInfrastructure, apply(&g, .lower, 3, 3, 1, 1, 6));
    g.h.entrance = -1;
    const edge = 4 * (size + 1) + 4;
    for ([_]*f32{ &g.hp_h[i], &g.hp_h[i + size], &g.hp_v[edge], &g.hp_v[edge + 1] }) |hp| {
        hp.* = 50;
        try t.expectError(error.WouldFloodInfrastructure, apply(&g, .level, 3, 3, 1, 1, -6));
        hp.* = 0;
    }
    for (g.heights) |h| try t.expectEqual(1, h);
    for (g.water) |wet| try t.expectEqual(0, wet);
    try apply(&g, .lower, 3, 3, 1, 1, 6);
    try t.expectEqual(1, g.water[i]);
}

test "keep submerged island edges wet even if the brush is one cell inland" {
    var g = try flat(-1, 0);
    defer g.deinit();
    for ([_][2]usize{ .{ 0, 0 }, .{ size - 1, size - 1 }, .{ size - 1, 1 }, .{ 3, 0 } }) |xy|
        try t.expectError(error.IslandBorder, apply(&g, .raise, xy[0], xy[1], 1, 1, 1));
    for ([_][2]usize{ .{ 3, 1 }, .{ 1, 4 }, .{ size - 2, 3 }, .{ 2, size - 2 } }) |xy|
        try t.expectError(error.IslandBorder, apply(&g, .raise, xy[0], xy[1], 1, 1, 2));
    for (g.heights) |h| try t.expectEqual(-1, h);
    for (g.water) |wet| try t.expectEqual(1, wet);
    try apply(&g, .lower, 0, 0, size, size, 1);
    try apply(&g, .raise, 0, 0, size, size, 0.5);
    for (g.heights) |h| try t.expectEqual(-1.5, h);
}

test "reject invalid rectangles and out-of-range heights before changing terrain" {
    var g = try flat(1, 0);
    defer g.deinit();
    const max = std.math.maxInt(usize);
    for ([_][4]usize{
        .{ size, 0, 1, 1 },            .{ 0, size, 1, 1 }, .{ 0, 1, 0, 1 },   .{ 1, 1, 1, 0 },
        .{ size - 1, size - 1, 2, 1 }, .{ 1, 1, max, 1 },  .{ 1, 1, 1, max }, .{ max, max, max, max },
    }) |r| try t.expectError(error.InvalidEditBounds, apply(&g, .level, r[0], r[1], r[2], r[3], 1));
    for ([_]Tool{ .smooth, .level, .raise, .lower }) |tool| {
        for ([_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64) }) |v|
            try t.expectError(error.InvalidTerrainAmount, apply(&g, tool, 2, 2, 1, 1, v));
        if (tool != .level) {
            try t.expectError(error.InvalidTerrainAmount, apply(&g, tool, 2, 2, 1, 1, 0));
            try t.expectError(error.InvalidTerrainAmount, apply(&g, tool, 2, 2, 1, 1, -1));
        }
    }
    try t.expectError(error.InvalidTerrainAmount, apply(&g, .smooth, 2, 2, 1, 1, 1.1));
    try t.expectError(error.TerrainOutOfRange, apply(&g, .raise, 2, 2, 1, 1, 72));
    try t.expectError(error.TerrainOutOfRange, apply(&g, .lower, 2, 2, 1, 1, 8));
    try t.expectError(error.TerrainOutOfRange, apply(&g, .level, 2, 2, 1, 1, -6.1));
    for (g.heights) |h| try t.expectEqual(1, h);
}

fn sculpt(allocator: std.mem.Allocator) !void {
    var grid = try Grid.init(allocator, size, 2, 0);
    defer grid.deinit();
    @memset(grid.heights, 3);
    try apply(&grid, .lower, 2, 2, 3, 4, 7);
    try apply(&grid, .smooth, 1, 1, 5, 5, 0.75);
    try apply(&grid, .raise, 1, 1, 5, 2, 2.5);
    var water: [size * size]u8 = undefined;
    @memcpy(&water, grid.water);
    grid.updateWater();
    try t.expectEqualSlices(u8, &water, grid.water);
}

test "successive brushes match a full water mask rebuild and release scratch allocations" {
    try t.checkAllAllocationFailures(t.allocator, sculpt, .{});
}

test "one player stroke grades open ground around foundations, a bridge, a parked vehicle and a dry path" {
    var g = try flat(1, 0);
    defer g.deinit();
    var guards: [size * size]Guard = @splat(.open);
    g.built[2 * size + 2] = 1;
    g.bridge[2 * size + 5] = 1;
    guards[5 * size + 2] = .fixed;
    g.path[5 * size + 5] = 1;
    try grade(&g, .level, 1, 1, 6, 6, -1, &guards);
    for ([_]usize{ 2, 5 }) |z| for ([_]usize{ 2, 5 }) |x| {
        try t.expectEqual(1, g.height(z * size + x));
        try t.expectEqual(0, g.water[z * size + x]);
    };
    try t.expectEqual(-1, g.heights[4 * (size + 1) + 4]);
    try t.expectEqual(1, g.water[4 * size + 4]);
    const after = try g.arena.allocator().dupe(u8, g.water);
    g.updateWater();
    try t.expectEqualSlices(u8, after, g.water);
}
