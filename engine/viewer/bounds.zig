//! Column-major model transforms and conservative culling in SDL clip space.
const std = @import("std");
const data = @import("model_data.zig");
const geo = @import("mesh.zig");
const Camera = @import("types.zig").Camera;
const Vec = data.Vec;
const Mat = data.Mat4;

pub fn world(pos: Vec, yaw: f32, s: Vec) Mat {
    const c = @cos(yaw);
    const t = @sin(yaw);
    return .{
        c * s[0], 0,      -t * s[0], 0,
        0,        s[1],   0,         0,
        t * s[2], 0,      c * s[2],  0,
        pos[0],   pos[1], pos[2],    1,
    };
}

pub fn point(m: Mat, p: Vec) Vec {
    var out: Vec = undefined;
    for (0..3) |i| out[i] = m[i] * p[0] + m[i + 4] * p[1] + m[i + 8] * p[2] + m[i + 12];
    return out;
}

pub const Sphere = struct {
    center: Vec,
    radius: f32,

    pub fn transformed(model: *const data.Model, m: Mat) Sphere {
        const mid = geo.mul(geo.add(model.min, model.max), 0.5);
        const half = geo.mul(geo.sub(model.max, model.min), 0.5);
        var extent: Vec = undefined;
        for (0..3) |i| {
            extent[i] = @abs(m[i]) * half[0] + @abs(m[i + 4]) * half[1] + @abs(m[i + 8]) * half[2];
        }
        return .{ .center = point(m, mid), .radius = @sqrt(geo.dot(extent, extent)) };
    }
};

pub const View = struct {
    planes: [6]data.Vec4,
    eye: Vec,
    fog_end: f32,

    pub fn from(cam: Camera) View {
        var v: View = .{ .eye = cam.eye, .fog_end = cam.fog_end, .planes = undefined };
        // +/- x <= w, +/- y <= w, 0 <= z <= w
        for (&v.planes, 0..) |*plane, i| {
            for (plane, 0..) |*x, j| {
                const z = cam.mvp[j * 4 + i / 2];
                const w = cam.mvp[j * 4 + 3];
                x.* = if (i == 4) z else if (i % 2 == 0) w + z else w - z;
            }
            const n = plane[0..3].*;
            const len = @sqrt(geo.dot(n, n));
            if (len > 0) for (plane) |*c| {
                c.* /= len;
            };
        }
        return v;
    }

    pub fn distance2(self: *const View, p: Vec) f32 {
        const delta = geo.sub(p, self.eye);
        return geo.dot(delta, delta);
    }

    pub fn sees(self: *const View, s: Sphere) bool {
        const r = self.fog_end + s.radius;
        if (self.distance2(s.center) > r * r) return false;
        for (self.planes) |p| {
            if (geo.dot(p[0..3].*, s.center) + p[3] < -s.radius) return false;
        }
        return true;
    }
};

test "positive yaw turns +Z toward +X and preserves the local pivot" {
    const pos: Vec = .{ 10, 3, -3 };
    const m = world(pos, std.math.pi / 2.0, .{ 2, 3, 4 });
    try std.testing.expectEqual(pos, point(m, @splat(0)));
    const head = point(m, .{ 0, 1, 1 });
    for (head, Vec{ 14, 6, -3 }) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-5);
}

test "the frustum preserves spheres crossing its edges and excludes objects behind the eye and fog" {
    const orbit = @import("camera.zig").Orbit{ .target = @splat(0), .extent = 600, .distance = 20, .yaw = 0, .pitch = 0 };
    const v = View.from(orbit.camera(1));
    try std.testing.expect(v.sees(.{ .center = @splat(0), .radius = 0 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 0, 0, 21 }, .radius = 0.5 }));
    try std.testing.expect(v.sees(.{ .center = .{ 0, 0, 21 }, .radius = 2 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 10, 0, 0 }, .radius = 0.1 }));
    try std.testing.expect(v.sees(.{ .center = .{ 10, 0, 0 }, .radius = 2 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 0, 0, -350 }, .radius = 1 }));
}
