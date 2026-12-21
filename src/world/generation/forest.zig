//! Populate a new island's tree grid and SCN1 scenery together. Each cell has
//! independent random streams so replanting a single tree keeps its appearance.
const std = @import("std");
const park = @import("park");
const map = park.map;
const HeightField = @FieldType(map.Map, "field");
const scenery = @import("../../presentation/scenery.zig");
const Row = scenery.Row;
const Rng = park.rng.Rng;

const Stream = enum(u64) { woodland = 0x666f72657374, gaps, stand, cover, tree, stone, trim, shape, giant };

fn random(seed: u64, x: usize, z: usize, stream: Stream) Rng {
    return park.rng.at(seed, x, z, @backingInt(stream));
}

fn lattice(seed: u64, x: usize, z: usize, stream: Stream) f64 {
    var rng = random(seed, x, z, stream);
    return rng.float();
}

fn smooth(input: f64) f64 {
    const v = std.math.clamp(input, 0, 1);
    return v * v * (3 - 2 * v);
}

// Interpolate between seeded lattice points so adjacent cells share a
// woodland edge. The finer field breaks up the boundaries of large stands.
fn patch(seed: u64, x: usize, z: usize, comptime span: usize, stream: Stream) f64 {
    const ix = x / span;
    const iz = z / span;
    const u = smooth(@as(f64, @floatFromInt(x % span)) / span);
    const v = smooth(@as(f64, @floatFromInt(z % span)) / span);
    const top = std.math.lerp(lattice(seed, ix, iz, stream), lattice(seed, ix + 1, iz, stream), u);
    const bottom = std.math.lerp(lattice(seed, ix, iz + 1, stream), lattice(seed, ix + 1, iz + 1, stream), u);
    return std.math.lerp(top, bottom, v);
}

fn color(a: u32, b: u32, blend: f64, light: f64) u32 {
    var rgb: u32 = 0;
    inline for (.{ 16, 8, 0 }) |bits| {
        const low: f64 = @floatFromInt((a >> bits) & 255);
        const high: f64 = @floatFromInt((b >> bits) & 255);
        rgb |= @as(u32, @intFromFloat(@round(std.math.lerp(low, high, blend) * light))) << bits;
    }
    return rgb;
}

// Approximate unscaled dimensions in meters by family and silhouette,
// measured from the game's SCN1 demo capture. See ParkVisuals.TREE_KEYS.
const Family = struct { kind: scenery.Kind, tint: u32, variants: []const [3]f32 };
const families = [_]Family{
    .{ .kind = .conifer, .tint = 0x3e5d3a, .variants = &.{ .{ 4.8, 6.5, 4.3 }, .{ 1.8, 6.5, 1.8 }, .{ 4.4, 6.1, 4.45 } } },
    .{ .kind = .cycad, .tint = 0x6d8f45, .variants = &.{ .{ 3.4, 3, 3.4 }, .{ 3.74, 3.1, 2.64 } } },
    .{ .kind = .broadleaf, .tint = 0x3f7f6d, .variants = &scenery.broadleaf_sizes },
    .{ .kind = .giant, .tint = 0x1e4a48, .variants = &.{ .{ 9.2, 16, 8.9 }, .{ 8.4, 18.3, 7.9 }, .{ 4.55, 19, 4.6 } } },
};
comptime {
    std.debug.assert(families.len == @backingInt(scenery.Kind.rock));
    for (families, 0..) |family, i| {
        std.debug.assert(@backingInt(family.kind) == i);
        std.debug.assert(family.variants.len > 0 and family.variants.len - 1 <= std.math.maxInt(@FieldType(Row, "variant")));
        for (family.variants) |dimensions| {
            for (dimensions) |size| std.debug.assert(size > 0 and std.math.isFinite(size));
        }
    }
}
const stones = [_][3]f32{
    .{ 1, 0.6, 0.88 },  .{ 1.22, 0.2, 0.82 }, .{ 0.43, 1.27, 0.36 }, .{ 1.08, 0.52, 0.8 }, .{ 0.81, 0.87, 0.65 },
    // Poly Haven scans as cut by tools/polyhaven (docs/handoffs/polyhaven-rocks.md):
    // rock_07, dead_tree_trunk, boulder_01, rock_09, namaqualand_boulder_04
    // and _06, stone_01, three of rock_moss_set_01 and two of rock_moss_set_02.
    .{ 0.52, 0.44, 1 }, .{ 2.2, 0.21, 0.2 },  .{ 0.71, 0.56, 1 },    .{ 0.51, 0.23, 1 },   .{ 1, 0.75, 0.98 },
    .{ 0.55, 0.53, 1 }, .{ 1, 0.49, 0.61 },   .{ 0.67, 0.43, 1 },    .{ 1, 0.83, 0.92 },   .{ 0.6, 0.4, 1 },
    .{ 1, 0.46, 0.91 }, .{ 1, 0.67, 0.79 },
};
pub const rock_shapes = stones.len;
/// New islands scatter only the Poly Haven rocks the Rocks brush offers
/// (`edit_scenery.Rock.menu`), no fallen logs (Matt, 2026-12-21). 0.5.0
/// drew from shapes 0-6.
pub const generated_shapes = [_]u8{ 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };

/// The nominal width of a rock before its silhouette stretches the mesh.
pub fn rockWidth(row: Row) f64 {
    std.debug.assert(row.kind == .rock and row.variant < stones.len);
    return row.width / stones[row.variant][0];
}

fn place(field: HeightField, x: usize, z: usize, rng: *Rng, kind: scenery.Kind, variant: u8, rgb: u32, size: [3]f32, scale: f32) Row {
    const spread: f64 = if (kind == .rock) 0.15 else 0.25;
    const wx: f32 = @floatCast((@as(f64, @floatFromInt(x)) + 0.5 + rng.range(-spread, spread)) * field.cell);
    const wz: f32 = @floatCast((@as(f64, @floatFromInt(z)) + 0.5 + rng.range(-spread, spread)) * field.cell);
    return .{
        .kind = kind,
        .variant = variant,
        .rgb = rgb,
        .x = wx,
        .z = wz,
        .y = @floatCast(field.heightAt(wx, wz) - @as(f64, if (kind == .rock) 0 else 0.1)),
        .width = size[0] * scale,
        .height = size[1] * scale,
        .depth = size[2] * scale,
        .yaw = @floatCast(rng.float() * 2 * std.math.pi),
    };
}

/// As in ParkVisuals, the tree family mix varies by stand, with a separate
/// choice of silhouette and individual growth within that family.
pub fn treeRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize, code: u8) Row {
    std.debug.assert(code == map.TREE or code == map.TREE_GIANT);
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .tree);
    const r = rng.float();
    const giant = code == map.TREE_GIANT;
    const kind: scenery.Kind = if (giant)
        .giant
    else if (r > 0.82)
        .cycad
    else if (rng.float() < 0.15 + 0.6 * patch(seed, x, z, 9, .stand))
        .broadleaf
    else
        .conifer;
    const family = families[@backingInt(kind)];
    const variant: u8 = @intCast(rng.below(family.variants.len));
    const shade = rng.float();
    const tint = color(family.tint, 0x6d8f45, shade * 0.4, 0.88 + 0.12 * shade);
    const grow: f32 = @floatCast(if (giant) 0.92 + r * 0.2 else 0.8 + r * 0.6);
    // The willow's draw stays in the stream so every other tree keeps its
    // place, turn and tint; it grows as a fig or magnolia instead.
    return scenery.withoutWillow(place(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, kind, variant, tint, family.variants[variant], grow));
}

/// Rocks.shape_of and Rocks.size_of are zero-based. Width grows by 40%
/// between neighboring sizes, with separate proportions for each shape.
pub fn rockRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize, shape: u8, size: u8) Row {
    std.debug.assert(shape < stones.len and size < 8);
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .stone);
    const tint = color(0xa39a88, 0xd3c4a2, 0.42 * rng.float(), 1);
    var width: f32 = 0.6;
    for (0..size) |_| width *= 1.4;
    return place(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, .rock, shape, tint, stones[shape], width);
}

fn giantNear(trees: []const u8, n: usize, x: usize, z: usize) bool {
    // Only earlier cells can hold a giant in this row-major pass.
    for (z -| 2..z + 1) |j| {
        for (x -| 2..@min(n, x + 3)) |i| {
            if (trees[j * n + i] == map.TREE_GIANT) return true;
        }
    }
    return false;
}

// Temporary value in the output grid during selection. Rocks live only
// in SCN1 and leave their cells walkable after generation.
const rock = 3;
const Layout = @import("terrain.zig").Layout;

fn clearing(n: usize, x: usize, z: usize) f64 {
    const dx: f64 = @floatFromInt(@max(x, n / 2) - @min(x, n / 2));
    const dz: f64 = @floatFromInt(z -| 19);
    return smooth((dx * dx + dz * dz - 16) / 105);
}

fn cover(seed: u64, n: usize, level: f64, corners: []const f32, x: usize, z: usize, layout: Layout) u8 {
    const a = z * (n + 1) + x;
    const b = a + n + 1;
    const lo = @min(corners[a], corners[a + 1], corners[b], corners[b + 1]);
    const hi = @max(corners[a], corners[a + 1], corners[b], corners[b + 1]);
    const slope = hi - lo;
    if (lo <= level or slope > 2.5) return 0;
    const height = (@as(f64, corners[a]) + corners[a + 1] + corners[b] + corners[b + 1]) * 0.25 - level;
    // A leveled layout keeps a gently feathered clearing inland from the
    // southern landing for scripted buildings. On a new island the trees
    // grow to the shore there as everywhere else (Matt, 2026-12-13).
    const edge = if (layout.levels()) clearing(n, x, z) else 1;
    if (edge == 0) return 0;

    var rng = random(seed, x, z, .cover);
    if (height >= 0.4 and height < 30 + 12 * rng.float()) {
        const grove = 0.72 * patch(seed, x, z, 17, .woodland) + 0.28 * patch(seed, x, z, 6, .gaps);
        // Leave gaps between crowns inside a stand.
        if (rng.float() < edge * (0.015 + 0.383 * smooth((grove - 0.55) / 0.15))) return map.TREE;
    }
    const exposed = @max(smooth(slope / 1.7), smooth(height / 35), smooth(1 - height / 2));
    return if (rng.float() < edge * (0.002 + 0.024 * exposed)) rock else 0;
}

/// Fill every grid slot and return caller-owned SCN1 rows in cell order.
pub fn generate(allocator: std.mem.Allocator, seed: u64, n: usize, cell: f64, level: f64, corners: []const f32, water: []const u8, trees: []u8) ![]Row {
    return generateLayout(allocator, seed, n, cell, level, corners, water, trees, .generated);
}

pub fn generateLayout(allocator: std.mem.Allocator, seed: u64, n: usize, cell: f64, level: f64, corners: []const f32, water: []const u8, trees: []u8, layout: Layout) ![]Row {
    if (n < 64 or n > 1024 or !(cell >= 1 and cell <= 4) or !(@abs(level) <= 128) or
        corners.len != (n + 1) * (n + 1) or water.len != n * n or trees.len != n * n) return error.InvalidForestGrid;
    for (corners) |h| if (!(@abs(h) < 255)) return error.InvalidForestHeight;
    var count: usize = 0;
    for (trees, water, 0..) |*tree, wet, i| {
        tree.* = if (wet != 0) 0 else cover(seed, n, level, corners, i % n, i / n, layout);
        count += @intFromBool(tree.* != 0);
    }
    errdefer @memset(trees, 0);
    const rows = try allocator.alloc(Row, @min(count, scenery.max_rows));
    // If a very large custom island exceeds SCN1, choose evenly across the
    // full island so the final rows of the map are never cut off wholesale.
    var trim = random(seed, n, 0, .trim);
    var used: usize = 0;
    for (trees, 0..) |*tree, i| {
        if (tree.* == 0) continue;
        defer count -= 1;
        const remaining = rows.len - used;
        if (count > remaining and trim.below(count) >= remaining) {
            tree.* = 0;
            continue;
        }
        const x = i % n;
        const z = i / n;
        if (tree.* == rock) {
            tree.* = 0;
            var rng = random(seed, x, z, .shape);
            const shape = generated_shapes[@intCast(rng.below(generated_shapes.len))];
            const size: u8 = @intFromFloat(8 * rng.float() * rng.float());
            rows[used] = rockRow(seed, n, cell, corners, i, shape, size);
        } else {
            if (lattice(seed, x, z, .giant) < 0.012 and !giantNear(trees, n, x, z)) tree.* = map.TREE_GIANT;
            rows[used] = treeRow(seed, n, cell, corners, i, tree.*);
        }
        used += 1;
    }
    std.debug.assert(used == rows.len);
    return rows;
}

const t = std.testing;

test "giant tree planting gives new sites a seeded mix of araucaria, sequoia and redwood" {
    const edit = @import("../edit_scenery.zig");
    const places = @import("../../presentation/places.zig");
    const n = 64;
    const seed = 314159;
    var grid = try @import("../world_grid.zig").Grid.init(t.allocator, n, 2, 0);
    defer grid.deinit();
    @memset(grid.heights, 2);
    var changes: [n * n]edit.Change = @splat(.{});
    // Legal, distinct planting sites spaced three cells apart. Reusing
    // one site is deliberately repeatable and cannot measure the mix.
    for (0..21) |z| for (0..21) |x| {
        try edit.apply(&grid, &changes, .giant_tree, 3 * x + 1, 3 * z + 1, 1, 1, 0, 0);
    };
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const data = try grid.bake(t.allocator, m);
    defer t.allocator.free(data);
    const planted = try edit.rebuild(t.allocator, &grid, &changes, seed, &.{}, m, m, null);
    defer t.allocator.free(planted);
    try t.expectEqual(21 * 21, planted.len);
    const models = [_][]const u8{ "environment/giant_a", "environment/giant_c", "environment/giant_b" };
    var counts: [models.len]usize = @splat(0);
    var different: usize = 0;
    for (planted) |row| {
        try t.expectEqual(.giant, row.kind);
        try t.expect(row.variant < models.len);
        try t.expectEqualStrings(models[row.variant], places.key(&.{}, row).?);
        counts[row.variant] += 1;
        const cell = m.cellOf(row.x, row.z);
        const i = m.index(cell.x, cell.z);
        try t.expectEqual(row, treeRow(seed, n, 2, grid.heights, i, map.TREE_GIANT));
        if (row.variant != treeRow(seed + 1, n, 2, grid.heights, i, map.TREE_GIANT).variant) different += 1;
    }
    for (counts) |count| try t.expect(count > planted.len / 4 and count < planted.len * 5 / 12);
    try t.expect(different > planted.len / 2);
}

test "each generated placement is deterministic, grounded and backed by its own cell" {
    const n = 128;
    var corners: [(n + 1) * (n + 1)]f32 = undefined;
    for (&corners, 0..) |*h, i| h.* = if (i % 2 == 0) 1.2 else 2.3;
    const land: [n * n]u8 = @splat(0);
    var trees: [n * n]u8 = @splat(255);
    var again: [n * n]u8 = undefined;
    const seed = 12345;
    const rows = try generate(t.allocator, seed, n, 2, 0, &corners, &land, &trees);
    defer t.allocator.free(rows);
    const copy = try generate(t.allocator, seed, n, 2, 0, &corners, &land, &again);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, &trees, &again);
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(copy));
    const bytes = try scenery.Scenery.encode(t.allocator, rows);
    defer t.allocator.free(bytes);
    var decoded = try scenery.Scenery.init(t.allocator, bytes);
    defer decoded.deinit();
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(decoded.rows));
    const field: HeightField = .{ .cell = 2, .heights = &corners, .n = n };
    var prior: ?usize = null;
    var kinds: [5]usize = @splat(0);
    var adjoining: usize = 0;
    for (rows) |r| {
        const x: usize = @intFromFloat(r.x / 2);
        const z: usize = @intFromFloat(r.z / 2);
        const i = z * n + x;
        if (prior) |p| try t.expect(i > p);
        prior = i;
        kinds[@backingInt(r.kind)] += 1;
        const y = field.heightAt(r.x, r.z);
        if (r.kind == .rock) {
            try t.expectEqual(0, trees[i]);
            try t.expectApproxEqAbs(y, @as(f64, r.y), 1e-5);
            continue;
        }
        try t.expectApproxEqAbs(y - 0.1, @as(f64, r.y), 1e-5);
        try t.expectEqual(if (r.kind == .giant) map.TREE_GIANT else map.TREE, trees[i]);
        try t.expectEqual(r, treeRow(seed, n, 2, &corners, i, trees[i]));
        if (x > 0 and trees[i - 1] != 0) adjoining += 1;
        if (r.kind == .giant) {
            for (z -| 2..@min(n, z + 3)) |b| {
                for (x -| 2..@min(n, x + 3)) |a| {
                    if (a != x or b != z) try t.expect(trees[b * n + a] != map.TREE_GIANT);
                }
            }
        }
    }
    for (kinds) |count| try t.expect(count != 0);
    const planted = n * n - std.mem.countScalar(u8, &trees, 0);
    try t.expectEqual(rows.len, planted + kinds[4]);
    try t.expect(planted > n * n / 20 and planted < n * n / 4);
    // An adjacent cell is likelier to contain a tree than an arbitrary cell.
    try t.expect(adjoining * (n * n) > 2 * planted * planted);
    var failure = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = 0 });
    try t.expectError(error.OutOfMemory, generate(failure.allocator(), seed, n, 2, 0, &corners, &land, &again));
    try t.expectEqual(again.len, std.mem.countScalar(u8, &again, 0));
    const other = try generate(t.allocator, seed + 1, n, 2, 0, &corners, &land, &again);
    defer t.allocator.free(other);
    try t.expect(!std.mem.eql(u8, &trees, &again));
}

test "only a leveled layout keeps a clearing at the landing" {
    const n = 128;
    var corners: [(n + 1) * (n + 1)]f32 = undefined;
    for (&corners, 0..) |*h, i| h.* = if (i % 2 == 0) 1.2 else 2.3;
    const land: [n * n]u8 = @splat(0);
    var trees: [n * n]u8 = undefined;
    for ([_]Layout{ .leveled, .generated }) |layout| {
        const rows = try generateLayout(t.allocator, 12345, n, 2, 0, &corners, &land, &trees, layout);
        defer t.allocator.free(rows);
        var near: usize = 0;
        for (rows) |r| {
            const x: usize = @intFromFloat(r.x / 2);
            const z: usize = @intFromFloat(r.z / 2);
            if (z > 19 or x + 10 < n / 2 or x > n / 2 + 10) continue;
            near += 1;
            if (layout.levels()) try t.expect(x < n / 2 - 4 or x > n / 2 + 4);
        }
        if (layout == .generated) try t.expect(near > 10);
    }
}

test "exclude water and steep slopes and keep mountain tops bare of trees" {
    const n = 64;
    var heights: [(n + 1) * (n + 1)]f32 = @splat(4);
    var water: [n * n]u8 = @splat(1);
    var trees: [n * n]u8 = undefined;
    for (0..4) |mode| {
        switch (mode) {
            0 => {},
            1 => {
                @memset(&water, 0);
                @memset(&heights, 1);
            },
            2 => for (&heights, 0..) |*h, i| {
                h.* = if (i % 2 == 0) 4 else 10;
            },
            3 => @memset(&heights, 48),
            else => unreachable,
        }
        const rows = try generate(t.allocator, 17, n, 2, 2, &heights, &water, &trees);
        defer t.allocator.free(rows);
        if (mode != 3) try t.expectEqual(0, rows.len);
        try t.expectEqual(trees.len, std.mem.countScalar(u8, &trees, 0));
    }
    try t.expectError(error.InvalidForestGrid, generate(t.allocator, 1, n, 2, 0, &heights, &water, trees[0..99]));
    heights[0] = std.math.nan(f32);
    try t.expectError(error.InvalidForestHeight, generate(t.allocator, 1, n, 2, 0, &heights, &water, &trees));
}

test "a full SCN1 allocation covers even the final rows of a large island" {
    const n = 1024;
    const corners = try t.allocator.alloc(f32, (n + 1) * (n + 1));
    defer t.allocator.free(corners);
    // Rough ground adds rocks between the stands.
    for (corners, 0..) |*h, i| h.* = if (i % 2 == 0) 2 else 3.1;
    const water = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(water);
    @memset(water, 0);
    const trees = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(trees);
    // Keep the input over capacity and exercise the trim pass right
    // through to the final grid rows.
    const rows = try generateLayout(t.allocator, 12345, n, 2, 0, corners, water, trees, .generated);
    defer t.allocator.free(rows);
    try t.expectEqual(scenery.max_rows, rows.len);
    try t.expect(rows[rows.len - 1].z > 2 * (n - 4));
    var total: usize = 0;
    for (trees) |code| {
        try t.expect(code <= map.TREE_GIANT);
        total += @intFromBool(code != 0);
    }
    for (rows) |row| total += @intFromBool(row.kind == .rock);
    try t.expectEqual(rows.len, total);
}
