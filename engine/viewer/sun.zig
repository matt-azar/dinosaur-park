//! Orthographic view for model shadows. Snap the center to the texture grid
//! so small camera movements keep the sun fixed on the ground.
const std = @import("std");
const geo = @import("mesh.zig");
const data = @import("model_data.zig");
const Vec = data.Vec;
pub const resolution = 2048;
const sun = geo.unit(.{ -0.46, 0.82, 0.34 });

pub const Light = extern struct {
    projection: data.Mat4,
    eye: Vec,
    bias: f32,

    pub fn init(eye: Vec, focus: Vec, distance: f32) Light {
        const radius = @max(12, 1.15 * distance + 6);
        const span = 2 * radius + 96;
        const right = geo.unit(geo.cross(.{ 0, 1, 0 }, sun));
        const up = geo.cross(sun, right);
        const texel = 2 * radius / resolution;
        const x = @round(geo.dot(right, focus) / texel) * texel;
        const y = @round(geo.dot(up, focus) / texel) * texel;
        var m: data.Mat4 = undefined;
        for (0..3) |i| m[4 * i ..][0..4].* = .{ right[i] / radius, up[i] / radius, -sun[i] / span, 0 };
        m[12..16].* = .{ -x / radius, -y / radius, 0.5 + geo.dot(sun, focus) / span, 1 };
        return .{ .projection = m, .eye = eye, .bias = texel / span };
    }
};

test "a point blocking the sun lands on the same shadow texel at a smaller depth" {
    const p: Vec = .{ 250, 12, 988 };
    const light = Light.init(.{ 270, 9, 949 }, p, 33);
    const project = @import("bounds.zig").point;
    const ground = project(light.projection, p);
    const high = project(light.projection, geo.add(p, geo.mul(sun, 12)));
    try std.testing.expect(@abs(ground[0]) < @as(f32, 1.1) / resolution and @abs(ground[1]) < @as(f32, 1.1) / resolution);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), ground[2], 1e-5);
    try std.testing.expectApproxEqAbs(ground[0], high[0], 1e-5);
    try std.testing.expectApproxEqAbs(ground[1], high[1], 1e-5);
    try std.testing.expect(high[2] < ground[2] - light.bias);
}
