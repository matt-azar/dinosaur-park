//! The air ambulance and rescue flight share the original three-surface
//! rotorcraft model. Move its rigid blades about the original two hubs.
const std = @import("std");
const data = @import("model_data.zig");
const Mat = data.Mat4;
const turn = 2.0 * std.math.pi;

pub fn fit(a: std.mem.Allocator, model: *data.Model) !void {
    if (model.surfaces.len != 3) return;
    const vertices = try a.dupe(data.Vertex, model.vertices);
    for (model.surfaces, 0..) |surface, i| {
        for (model.indices[surface.first..][0..surface.count]) |index| {
            vertices[index].joints = .{ @intCast(i), 0, 0, 0 };
            vertices[index].weights = .{ 1, 0, 0, 0 };
        }
    }
    model.vertices = vertices;
}

pub fn joints(seconds: f64) [3]Mat {
    var result: [3]Mat = @splat(data.identity);
    const main: f32 = @floatCast(@mod(seconds * 38, turn));
    const s = @sin(main);
    const c = @cos(main);
    result[1][0] = c;
    result[1][2] = -s;
    result[1][8] = s;
    result[1][10] = c;
    result[1][12] = 0.64 * s;
    result[1][14] = -0.64 * (1 - c);
    const tail: f32 = @floatCast(@mod(seconds * 38 * 2.6, turn));
    const u = @sin(tail);
    const v = @cos(tail);
    result[2][5] = v;
    result[2][6] = u;
    result[2][9] = -u;
    result[2][10] = v;
    result[2][13] = 2.25 * (1 - v) - 5.35 * u;
    result[2][14] = -5.35 * (1 - v) - 2.25 * u;
    return result;
}

test "rotorcraft hubs remain fixed through both rotations" {
    const frames = joints(21.5);
    for ([_]data.Vec{ .{ 0, 3.08, -0.64 }, .{ 0.22, 2.25, -5.35 } }, 1..) |p, i| {
        const m = frames[i];
        for (0..3) |k| try std.testing.expectApproxEqAbs(p[k], m[k] * p[0] + m[k + 4] * p[1] + m[k + 8] * p[2] + m[k + 12], 0.00001);
    }
}
