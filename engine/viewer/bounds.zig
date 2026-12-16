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

    pub fn transformed(model: data.Bounds, m: Mat) Sphere {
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

/// A close orbit can put the camera inside a tree. Fade only crowns and
/// trunks crossing the sightline to the subject. Retain the tree's shadow
/// so the light stays put as the camera turns.
pub const Foliage = struct {
    base: Vec,
    height: f32,
    radius: f32,

    pub fn from(row: @import("scenery.zig").Row) ?Foliage {
        return switch (row.kind) {
            .conifer, .broadleaf, .cycad, .giant => .{
                .base = .{ row.x, row.y, row.z },
                .height = row.height,
                .radius = @max(row.width, row.depth) * 0.5,
            },
            else => null,
        };
    }

    pub fn fade(self: Foliage, eye: Vec, target: Vec, distance: f32) f32 {
        if (distance >= 36) return 0;
        const margin = std.math.clamp(0.15 * distance, 0.55, 1.9);
        const crown = self.intersection(eye, target, 0.64, self.radius + margin, 0.42 * self.height + margin);
        const trunk = self.intersection(eye, target, 0.36, 0.12 * self.radius + margin, 0.44 * self.height + 0.1);
        return @max(crown, trunk) * (1 - smooth(24, 36, distance));
    }

    // Transform the ellipsoid into a unit sphere. Only test the segment
    // before the subject, leaving the trees behind it in view.
    fn intersection(self: Foliage, eye: Vec, target: Vec, h: f32, w: f32, y: f32) f32 {
        const center = geo.add(self.base, .{ 0, h * self.height, 0 });
        var origin = geo.sub(eye, center);
        var ray = geo.sub(target, eye);
        for (&origin, &ray, Vec{ w, y, w }) |*p, *d, k| {
            p.* /= k;
            d.* /= k;
        }
        const t = std.math.clamp(-geo.dot(ray, origin) / @max(1e-6, geo.dot(ray, ray)), 0, 0.84);
        const delta = geo.add(origin, geo.mul(ray, t));
        return 1 - smooth(0.8, 1.15, @sqrt(geo.dot(delta, delta)));
    }

    fn smooth(lo: f32, hi: f32, value: f32) f32 {
        const k = std.math.clamp((value - lo) / (hi - lo), 0, 1);
        return k * k * (3 - 2 * k);
    }
};

test "a foreground tree yields at close range and returns for overviews and clear shots" {
    const t = std.testing;
    const oak: Foliage = .{ .base = @splat(0), .height = 8, .radius = 3 };
    try t.expectEqual(@as(f32, 1), oak.fade(.{ 0, 6, -5 }, .{ 0, 3, 6 }, 11.4));
    try t.expectEqual(@as(f32, 1), oak.fade(.{ 0, 5, 0 }, .{ 0, 4, 5 }, 5.1));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 7, 6, -5 }, .{ 7, 3, 6 }, 11.4));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 6, -12 }, .{ 0, 3, -6 }, 6.7));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 24, -32 }, .{ 0, 3, 6 }, 43.4));
    try t.expectApproxEqAbs(@as(f32, 0.5), oak.fade(.{ 0, 6, -20 }, .{ 0, 4, 10 }, 30), 1e-5);
}
