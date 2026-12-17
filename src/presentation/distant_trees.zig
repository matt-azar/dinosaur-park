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
