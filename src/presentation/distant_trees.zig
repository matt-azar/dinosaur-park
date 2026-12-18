//! Recover the distant grid from tools/environment/foliage.py. The GLB
//! exporter retains the vertices of each bent atlas sheet but only the
//! near indices. Keep every sheet, its midpoints and all painted cutouts.
const std = @import("std");
const data = @import("../core/assets/model_data.zig");

// Preserve the smooth value change from the cool, shaded centre of
// the canopy to warm sunlit tips. Paint the original grid once before
// sharing it with the close and distant bakes, including their shadows.
pub fn prepare(arena: std.mem.Allocator, model: *data.Model) !?data.Model {
    if (model.surfaces.len != 1 or model.surfaces[0].alpha_mode != .MASK or model.vertices.len > 12 * 49) return null;
    const grid = try arena.dupe(data.Vertex, model.vertices);
    const height = @max(0.01, model.max[1] - model.min[1]);
    const radius = @max(0.01, 0.25 * (model.max[0] - model.min[0] + model.max[2] - model.min[2]));
    for (grid) |*v| {
        const x, const y, const z = v.position;
        const upper = std.math.clamp((y - model.min[1]) / height, 0, 1);
        const outer = @min(1, @sqrt(x * x + z * z) / radius);
        const light = upper * 0.75 + outer * 0.25;
        v.color[0] *= 0.73 + 0.47 * light;
        v.color[1] *= 0.81 + 0.33 * light;
        v.color[2] *= 0.95 + 0.05 * light;
    }
    var painted = model.*;
    painted.vertices = grid;
    const far = try reduce(arena, painted) orelse return null;
    model.* = painted;
    return far;
}

// The low grid only retains the corners of each quadrant. Fit the
// diagonal to the missing samples so a bent bough keeps its depth
// and the two detail levels agree at oblique angles.
fn alternate(grid: []const data.Vertex, stride: u32, step: u32) bool {
    const a = grid[0].position;
    const b = grid[step].position;
    const c = grid[step * (stride + 1)].position;
    const d = grid[step * stride].position;
    const size: f32 = @floatFromInt(step);
    var ac: f32 = 0;
    var bd: f32 = 0;
    for (1..step) |j| {
        const y = @as(f32, @floatFromInt(j)) / size;
        for (1..step) |i| {
            const x = @as(f32, @floatFromInt(i)) / size;
            const sample = grid[j * stride + i].position;
            for (0..3) |k| {
                const bend = a[k] + c[k] - b[k] - d[k];
                const offset = sample[k] - a[k] - x * (b[k] - a[k]) - y * (d[k] - a[k]);
                const first = offset - @min(x, y) * bend;
                const second = offset - @max(0, x + y - 1) * bend;
                ac += first * first;
                bd += second * second;
            }
        }
    }
    return bd < ac;
}

pub fn reduce(arena: std.mem.Allocator, model: data.Model) !?data.Model {
    if (model.surfaces.len != 1 or model.surfaces[0].alpha_mode != .MASK or
        model.indices.len % 6 != 0 or model.vertices.len > 12 * 49) return null;
    const vertices = try arena.alloc(data.Vertex, 12 * 9);
    const indices = try arena.alloc(u32, 12 * 24);
    var used: u32 = 0;
    var count: u32 = 0;
    var start: u32 = 0;
    var first: usize = 0;
    while (start < model.vertices.len) {
        // A 4x3 atlas. Horizontal slices of the cypress and sequoia
        // use four cells per edge, the other sheets use six.
        var stride: u32 = 1;
        const sheet = model.vertices[start..];
        while (stride < sheet.len and sheet[stride].uv[1] == sheet[0].uv[1]) stride += 1;
        if ((stride != 5 and stride != 7) or stride * stride > sheet.len or used + 9 > vertices.len) return null;
        const step = stride / 2;
        const end = start + stride * stride;
        var occupied: [4]bool = @splat(false);
        // Each pair of triangles covers one nonempty atlas cell. Bail
        // out on an unfamiliar topology and keep the original tree.
        while (first < model.indices.len and model.indices[first] < end) : (first += 6) {
            const a = model.indices[first];
            if (a < start) return null;
            const x = (a - start) % stride;
            const y = (a - start) / stride;
            if (x >= stride - 1 or y >= stride - 1) return null;
            const c = a + stride + 1;
            if (!std.mem.eql(u32, model.indices[first..][0..6], &.{ a, c, a + 1, a, a + stride, c })) return null;
            occupied[y / step * 2 + x / step] = true;
        }
        for (0..9) |i| vertices[used + i] = sheet[(i / 3 * stride + i % 3) * step];
        for (occupied, 0..) |filled, i| {
            if (!filled) continue;
            const a = used + @as(u32, @intCast(i / 2 * 3 + i % 2));
            const corner = (i / 2 * stride + i % 2) * step;
            indices[count..][0..6].* = if (alternate(sheet[corner..], stride, step))
                .{ a, a + 3, a + 1, a + 1, a + 3, a + 4 }
            else
                .{ a, a + 4, a + 1, a, a + 3, a + 4 };
            count += 6;
        }
        used += 9;
        start = end;
    }
    if (first != model.indices.len or count == 0 or count >= model.indices.len) return null;
    const surface = try arena.alloc(data.Surface, 1);
    surface[0] = model.surfaces[0];
    surface[0].count = count;
    return .{
        .vertices = vertices[0..used],
        .indices = indices[0..count],
        .surfaces = surface,
        .min = model.min,
        .max = model.max,
    };
}

// At a few dozen pixels per tree collapse adjacent depth slices in
// pairs. Each axis retains a front and a back, including the top view.
// Preserve the cutouts of both layers rather than dropping thin boughs.
const Image = @import("../core/assets/png.zig").Image;
pub const Cluster = struct {
    mesh: data.Model,
    image: Image,
    // At a distance the same cropped paint needs just the outer corners.
    quads: []const u32,
};

fn mixVertex(a: data.Vertex, b: data.Vertex, amount: f32) data.Vertex {
    var result = a;
    inline for (.{ "position", "normal", "color", "uv" }) |attr| {
        for (&@field(result, attr), @field(b, attr)) |*value, other| {
            value.* = std.math.lerp(value.*, other, amount);
        }
    }
    return result;
}

// The reduced grid has two intervals on each axis. Crop its borders
// in texture space, carrying depth and painted lighting along with UV.
fn gridVertex(sheet: []const data.Vertex, u: f32, v: f32) data.Vertex {
    const x: usize = @intFromBool(u > 0.5);
    const y: usize = @intFromBool(v > 0.5);
    const i = x + 3 * y;
    const dx = 2 * u - @as(f32, @floatFromInt(x));
    const dy = 2 * v - @as(f32, @floatFromInt(y));
    const lo = mixVertex(sheet[i], sheet[i + 1], dx);
    const hi = mixVertex(sheet[i + 3], sheet[i + 4], dx);
    return mixVertex(lo, hi, dy);
}

pub fn cluster(arena: std.mem.Allocator, reduced: data.Model, atlas: Image) !?Cluster {
    // Only the authored 4 by 3 layout has matching projections in each
    // row. A custom asset can always keep the normal reduced mesh.
    const side = atlas.width / 4;
    if (side < 16 or side * 4 != atlas.width or side * 3 != atlas.height) return null;
    if (reduced.surfaces.len != 1 or reduced.vertices.len % 9 != 0 or reduced.vertices.len > 12 * 9) return null;
    const surface = reduced.surfaces[0];
    if (surface.alpha_mode != .MASK or surface.first != 0 or surface.count != reduced.indices.len or
        surface.normal != null or surface.orm != null or surface.property("park_finish") == 1) return null;
    if (atlas.width > 8192 or atlas.pixels.len != atlas.width * atlas.height * 4) return null;
    var sheets: [12]?[]const data.Vertex = @splat(null);
    var start: usize = 0;
    while (start < reduced.vertices.len) : (start += 9) {
        const grid = reduced.vertices[start..][0..9];
        const uv = grid[4].uv;
        if (!(uv[0] >= 0 and uv[0] < 1 and uv[1] >= 0 and uv[1] < 1)) return null;
        const col: usize = @intFromFloat(uv[0] * 4);
        const row: usize = @intFromFloat(uv[1] * 3);
        const slot = &sheets[row * 4 + col];
        if (slot.* != null) return null;
        // The generator insets the UV edges by 2.5 texels. Reject
        // mirrored, rotated and unrelated custom grids.
        for (grid, 0..) |vertex, i| {
            const u = vertex.uv[0] * 4 - @as(f32, @floatFromInt(col));
            const v = vertex.uv[1] * 3 - @as(f32, @floatFromInt(row));
            const x = @as(f32, @floatFromInt(i % 3)) * 0.5;
            const y = @as(f32, @floatFromInt(i / 3)) * 0.5;
            if (!(u >= 0 and u <= 1 and v >= 0 and v <= 1 and @abs(u - x) < 0.17 and @abs(v - (1 - y)) < 0.17)) return null;
        }
        slot.* = grid;
    }
    const width = atlas.width / 2;
    const pixels = try arena.alloc(u8, width * atlas.height * 4);
    @memset(pixels, 0);
    const vertices = try arena.alloc(data.Vertex, 6 * 9);
    const indices = try arena.alloc(u32, 6 * 24);
    const quads = try arena.alloc(u32, 6 * 6);
    var used: u32 = 0;
    var count: u32 = 0;
    const tile: f32 = @floatFromInt(side);
    for (0..6) |pair| {
        const row = pair / 2;
        const col = pair % 2;
        // Use the inner grid to anchor the stem. From above keep the
        // highest occupied sheet, so the tip stays above the uprights.
        const inner = if (row == 2) 1 else 1 - col;
        const index = if (sheets[2 * pair + inner] != null) 2 * pair + inner else 2 * pair + 1 - inner;
        const sheet = sheets[index] orelse continue;
        const paired = sheets[index ^ 1] != null;
        var left: usize = side;
        var right: usize = 0;
        var top: usize = side;
        var bottom: usize = 0;
        for (0..side) |y| {
            const line = row * side + y;
            const src = (line * atlas.width + col * 2 * side) * 4;
            const dst = (line * width + col * side) * 4;
            for (0..side) |x| {
                const a = atlas.pixels[src + x * 4 ..][0..4];
                const b = atlas.pixels[src + (side + x) * 4 ..][0..4];
                // A missing sheet has no paint. Keep the surviving
                // sheet's full gutter, including zero-alpha colors.
                const outside = if (col == 0) a else b;
                const inside = if (col == 0) b else a;
                const pixel = if (!paired)
                    (if (index % 2 == 0) a else b)
                else if (inside[3] > outside[3] or std.mem.allEqual(u8, outside, 0))
                    inside
                else
                    outside;
                pixels[dst + x * 4 ..][0..4].* = pixel.*;
                if (pixel[3] == 0) continue;
                left = @min(left, x);
                right = @max(right, x + 1);
                top = @min(top, y);
                bottom = @max(bottom, y + 1);
            }
        }
        if (left == side) continue;
        const u_min = @as(f32, @floatFromInt(left -| 4)) / tile;
        const u_max = @as(f32, @floatFromInt(@min(side, right + 4))) / tile;
        const v_min = 1 - @as(f32, @floatFromInt(@min(side, bottom + 4))) / tile;
        const v_max = 1 - @as(f32, @floatFromInt(top -| 4)) / tile;
        const us = [_]f32{ u_min, (u_min + u_max) * 0.5, u_max };
        const vs = [_]f32{ v_min, (v_min + v_max) * 0.5, v_max };
        for (vs, 0..) |v, j| for (us, 0..) |u, i| {
            var vertex = gridVertex(sheet, u, v);
            vertex.uv[0] = 2 * vertex.uv[0] - 0.5 * @as(f32, @floatFromInt(index % 4 - col));
            vertices[used + j * 3 + i] = vertex;
        };
        quads[count / 4 ..][0..6].* = .{ used, used + 6, used + 2, used + 2, used + 6, used + 8 };
        for ([_]u32{ 0, 1, 3, 4 }) |offset| {
            const a = used + offset;
            indices[count..][0..6].* = .{ a, a + 3, a + 1, a + 1, a + 3, a + 4 };
            count += 6;
        }
        used += 9;
    }
    if (count == 0 or count >= reduced.indices.len) return null;
    const surfaces = try arena.dupe(data.Surface, reduced.surfaces);
    surfaces[0].count = count;
    return .{
        .quads = quads[0 .. count / 4],
        .image = .{ .width = width, .height = atlas.height, .pixels = pixels },
        .mesh = .{ .vertices = vertices[0..used], .indices = indices[0..count], .surfaces = surfaces, .min = reduced.min, .max = reduced.max },
    };
}

test "painted cells in one quadrant share a single distant quad" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var sheet: [25]data.Vertex = undefined;
    for (&sheet, 0..) |*v, i| v.* = .{
        .position = @splat(0),
        .normal = .{ 0, 1, 0 },
        .uv = .{ @floatFromInt(i % 5), @floatFromInt(i / 5) },
    };
    const tree = data.Model{
        .min = @splat(0),
        .max = @splat(1),
        .vertices = &sheet,
        .indices = &.{ 0, 6, 1, 0, 5, 6, 6, 12, 7, 6, 11, 12 },
        .surfaces = &.{.{ .first = 0, .count = 12, .alpha_mode = .MASK }},
    };
    const far = (try reduce(arena.allocator(), tree)).?;
    try std.testing.expectEqualSlices(u32, &.{ 0, 4, 1, 0, 3, 4 }, far.indices);
    try std.testing.expectEqual(sheet[12].uv, far.vertices[4].uv);
}

test "canopy diagonal follows the bent sheet and shares the mid level paint" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var sheet: [25]data.Vertex = undefined;
    for (&sheet, 0..) |*v, i| v.* = .{
        .position = .{ @floatFromInt(i % 5), @floatFromInt(i / 5), if (i == 12) 1 else 0 },
        .normal = .{ 0, 0, 1 },
        .uv = .{ @floatFromInt(i % 5), @floatFromInt(i / 5) },
    };
    var tree = data.Model{
        .min = @splat(0),
        .max = .{ 4, 4, 1 },
        .vertices = &sheet,
        .indices = &.{ 0, 6, 1, 0, 5, 6, 6, 12, 7, 6, 11, 12 },
        .surfaces = &.{.{ .first = 0, .count = 12, .alpha_mode = .MASK }},
    };
    const far = (try prepare(arena.allocator(), &tree)).?;
    try std.testing.expectEqualSlices(u32, &.{ 0, 3, 1, 1, 3, 4 }, far.indices);
    try std.testing.expectEqual(tree.vertices[12], far.vertices[4]);
    try std.testing.expect(tree.vertices[0].color[1] < tree.vertices[24].color[1]);
    try std.testing.expectEqual(@as(f32, 1), tree.vertices[12].color[3]);
    try std.testing.expectEqual(@as(data.Vec4, @splat(1)), sheet[12].color);
}

test "merging adjacent layers retains thin cutouts and crops both index levels" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var sheets: [18]data.Vertex = undefined;
    for (&sheets, 0..) |*vertex, i| {
        const col: f32 = @floatFromInt(i / 9);
        const x = 0.5 * @as(f32, @floatFromInt(i % 3));
        const y = 0.5 * @as(f32, @floatFromInt(i / 3 % 3));
        vertex.* = .{ .position = .{ x, y, col }, .normal = .{ 0, 0, 1 }, .uv = .{ (col + x) / 4, (1 - y) / 3 } };
    }
    const indices: [48]u32 = @splat(0);
    const model = data.Model{
        .min = @splat(0),
        .max = @splat(1),
        .vertices = &sheets,
        .indices = &indices,
        .surfaces = &.{.{ .first = 0, .count = indices.len, .alpha_mode = .MASK }},
    };
    var pixels: [128 * 96 * 4]u8 = @splat(0);
    const a = (12 * 128 + 10) * 4;
    const b = (18 * 128 + 21) * 4;
    pixels[a..][0..4].* = .{ 12, 80, 14, 255 };
    pixels[a + 32 * 4 ..][0..4].* = .{ 60, 14, 12, 96 };
    pixels[b + 32 * 4 ..][0..4].* = .{ 22, 83, 13, 164 };
    const rim = (18 * 128 + 22 + 32) * 4;
    pixels[rim..][0..4].* = .{ 22, 83, 13, 0 };
    const image = Image{ .width = 128, .height = 96, .pixels = &pixels };
    const result = (try cluster(arena.allocator(), model, image)).?;
    try std.testing.expectEqual(@as(u32, 64), result.image.width);
    try std.testing.expectEqual(pixels[a..][0..4].*, result.image.pixels[(12 * 64 + 10) * 4 ..][0..4].*);
    try std.testing.expectEqual(pixels[b + 32 * 4 ..][0..4].*, result.image.pixels[(18 * 64 + 21) * 4 ..][0..4].*);
    try std.testing.expectEqual(@as(u8, 0), result.image.pixels[(13 * 64 + 11) * 4 + 3]);
    try std.testing.expectEqual(@as(usize, 9), result.mesh.vertices.len);
    try std.testing.expectEqual(@as(usize, 24), result.mesh.indices.len);
    try std.testing.expectEqualSlices(u32, &.{ 0, 6, 2, 2, 6, 8 }, result.quads);
    for (result.mesh.indices) |i| try std.testing.expect(i < result.mesh.vertices.len);
    const first = result.mesh.vertices[0];
    try std.testing.expectEqual(@as(f32, 6.0 / 32.0), first.position[0]);
    try std.testing.expectEqual(@as(f32, 6.0 / 64.0), first.uv[0]);
    try std.testing.expectEqual(@as(f32, 1), first.position[2]);
    // Filtered mip levels use the RGB of transparent neighbors even
    // when one of the two source tiles has no corresponding sheet.
    const gutter = (18 * 64 + 22) * 4;
    try std.testing.expectEqual(pixels[rim..][0..4].*, result.image.pixels[gutter..][0..4].*);
    var singleton = model;
    singleton.vertices = sheets[9..];
    const unpaired = (try cluster(arena.allocator(), singleton, image)).?;
    try std.testing.expectEqual(pixels[rim..][0..4].*, unpaired.image.pixels[gutter..][0..4].*);
    try std.testing.expectEqual(pixels[a + 32 * 4 ..][0..4].*, unpaired.image.pixels[(12 * 64 + 10) * 4 ..][0..4].*);
    sheets[0].uv[0] = 0.4;
    try std.testing.expect(try cluster(arena.allocator(), model, image) == null);
}
