//! The shuttle pack has a frame and a glass pane for each leaf. Both
//! swing around the original RideModels hinge in bus-local coordinates.
const std = @import("std");
const data = @import("../core/assets/model_data.zig");
const x = -1.15;
const hinges = [_]f32{ 1.22, 2.04 };

pub fn joints(progress: f64) [3]data.Mat4 {
    var result: [3]data.Mat4 = @splat(data.identity);
    const t: f32 = @floatCast(std.math.clamp(progress, 0, 1));
    const angle = 1.45 * t * t * (3 - 2 * t);
    const c = @cos(angle);
    const s = @sin(angle);
    for (hinges, result[1..], [_]f32{ -s, s }) |z, *m, turn| {
        m[0] = c;
        m[2] = -turn;
        m[8] = turn;
        m[10] = c;
        m[12] = x * (1 - c) - z * turn;
        m[14] = z * (1 - c) + x * turn;
    }
    return result;
}

test "shuttle door leaves move out together keeping their hinge pins fixed" {
    const shut = joints(0);
    const open = joints(1);
    for (hinges, shut[1..], open[1..]) |z, before, m| {
        try std.testing.expectEqualSlices(f32, &data.identity, &before);
        try std.testing.expectApproxEqAbs(@as(f32, x), m[0] * x + m[8] * z + m[12], 0.00001);
        try std.testing.expectApproxEqAbs(z, m[2] * x + m[10] * z + m[14], 0.00001);
        try std.testing.expect(m[0] * x + m[8] * 1.63 + m[12] < x - 0.4);
    }
}
