//! Recover the distant grid from tools/environment/foliage.py. The GLB
//! exporter retains the vertices of each bent atlas sheet but only the
//! near indices. Keep every sheet, its midpoints and all painted cutouts.
const std = @import("std");
const data = @import("../core/assets/model_data.zig");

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
            indices[count..][0..6].* = .{ a, a + 4, a + 1, a, a + 3, a + 4 };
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
