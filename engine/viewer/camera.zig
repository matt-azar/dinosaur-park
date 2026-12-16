//! Orbit the occupied part of the park. Clip depth is 0 to 1 and Y points up.
const std = @import("std");
const geo = @import("mesh.zig");
const Vec = geo.Vec;
const Camera = @import("types.zig").Camera;
const pi: f32 = std.math.pi;

pub const Orbit = struct {
    target: Vec,
    distance: f32,
    extent: f32,
    yaw: f32 = 0.52,
    pitch: f32 = 0.72,
    follow: ?usize = null,

    pub fn home(sim: anytype, extent: f32) Orbit {
        var lo: Vec = .{ extent, extent, extent };
        var hi: Vec = .{ 0, 0, 0 };
        var any = false;
        if (sim.population) |*p| {
            const reg = &p.registry;
            for (0..reg.slots(.dinosaur)) |i| {
                const e = reg.get(reg.handle(.dinosaur, i) orelse continue).?;
                if (!e.visible) continue;
                const pos: Vec = .{ @floatCast(e.x), @floatCast(e.y), @floatCast(e.z) };
                for (0..3) |c| {
                    lo[c] = @min(lo[c], pos[c]);
                    hi[c] = @max(hi[c], pos[c]);
                }
                any = true;
            }
        }
        if (!any) return .{ .target = .{ extent * 0.5, 0, extent * 0.5 }, .extent = extent, .distance = extent * 1.2 };
        const span = @max(hi[0] - lo[0], hi[2] - lo[2]);
        return .{ .target = geo.mul(geo.add(lo, hi), 0.5), .distance = std.math.clamp(1.1 * span + 38, 38, 180), .extent = extent };
    }

    pub fn overview(self: *Orbit) void {
        self.* = .{ .target = .{ self.extent * 0.5, 0, self.extent * 0.5 }, .extent = self.extent, .distance = self.extent * 1.24, .yaw = 0, .pitch = 1.39 };
    }

    pub fn nextAnimal(self: *Orbit, sim: anytype) void {
        const p = if (sim.population) |*p| p else return;
        const reg = &p.registry;
        const slots = reg.slots(.dinosaur);
        const first = if (self.follow) |i| i + 1 else 0;
        for (0..slots) |offset| {
            const i = (first + offset) % slots;
            const e = reg.get(reg.handle(.dinosaur, i) orelse continue).?;
            if (!e.visible or e.vehicle != null) continue;
            self.follow = i;
            self.pitch = 0.45;
            const body = p.herd.kernel.dinoRow(i);
            self.distance = std.math.clamp(@as(f32, @floatCast(body.trunk_front + body.trunk_back)) * 3 + 9, 12, 34);
            self.track(sim);
            return;
        }
        self.follow = null;
    }

    pub fn track(self: *Orbit, sim: anytype) void {
        const i = self.follow orelse return;
        const p = if (sim.population) |*p| p else return;
        const e = p.registry.get(p.registry.handle(.dinosaur, i) orelse {
            self.follow = null;
            return;
        }).?;
        self.target = .{ @floatCast(e.x), @as(f32, @floatCast(e.y)) + 1.25, @floatCast(e.z) };
    }

    pub fn pan(self: *Orbit, dx: f32, dz: f32) void {
        if (dx == 0 and dz == 0) return;
        self.follow = null;
        self.target = geo.local(self.target, self.yaw, .{ dx * self.distance, 0, dz * self.distance });
        for ([_]usize{ 0, 2 }) |k| self.target[k] = std.math.clamp(self.target[k], 0, self.extent);
    }
    pub fn turn(self: *Orbit, x: f32, y: f32) void {
        self.yaw = @mod(self.yaw + x, 2 * pi);
        self.pitch = std.math.clamp(self.pitch + y, 0.14, 1.52);
    }
    pub fn zoom(self: *Orbit, delta: f32) void {
        self.distance = std.math.clamp(self.distance * @exp(-delta), 3.5, @max(20, self.extent * 2.0));
    }

    pub fn camera(self: Orbit, aspect: f32) Camera {
        const tilt = @cos(self.pitch);
        const ray: Vec = .{ -tilt * @sin(self.yaw), -@sin(self.pitch), -tilt * @cos(self.yaw) };
        const right: Vec = .{ @cos(self.yaw), 0, -@sin(self.yaw) };
        const up = geo.cross(right, ray);
        const eye = geo.sub(self.target, geo.mul(ray, self.distance));
        const near = @max(0.08, self.distance * 0.002);
        const far = @max(self.extent * 3.0, self.distance + 2 * self.extent + 50);
        const f = 1 / @tan(24 * pi / 180);
        const depth = far / (far - near);
        const x = geo.mul(right, f / aspect);
        const y = geo.mul(up, f);
        const z = geo.mul(ray, depth);
        var mat: [16]f32 = undefined;
        for (0..3) |i| mat[i * 4 ..][0..4].* = .{ x[i], y[i], z[i], ray[i] };
        mat[12..16].* = .{ -geo.dot(eye, x), -geo.dot(eye, y), -geo.dot(eye, z) - near * depth, -geo.dot(eye, ray) };
        return .{
            .mvp = mat,
            .eye = eye,
            .sky = .{ 0.762, 0.84, 0.821 },
            .fog_start = self.distance * 0.83 + 9,
            .fog_end = self.distance * 1.72 + @max(120, self.extent * 0.4),
        };
    }
};

fn projected(cam: Camera, p: Vec) Vec {
    var xyzw: [4]f32 = undefined;
    for (&xyzw, 0..) |*v, i| v.* = cam.mvp[i] * p[0] + cam.mvp[i + 4] * p[1] + cam.mvp[i + 8] * p[2] + cam.mvp[i + 12];
    return .{ xyzw[0] / xyzw[3], xyzw[1] / xyzw[3], xyzw[2] / xyzw[3] };
}

test "target stays centered at every azimuth and clip depth increases with distance" {
    const t = std.testing;
    var orbit: Orbit = .{ .target = .{ 125, 2, 349 }, .extent = 512, .distance = 18 };
    for (0..24) |_| {
        orbit.turn(pi / 12, 0);
        const cam = orbit.camera(1.77);
        const center = projected(cam, orbit.target);
        try t.expect(@abs(center[0]) < 1e-4 and @abs(center[1]) < 1e-4);
        const near = projected(cam, geo.mul(geo.add(cam.eye, orbit.target), 0.5));
        try t.expect(near[2] > 0 and near[2] < center[2] and center[2] < 1);
        const high = projected(cam, geo.add(orbit.target, .{ 0, 1, 0 }));
        try t.expect(high[1] > 0);
    }
    orbit.overview();
    orbit.pan(1, -1);
    try t.expectEqual(orbit.extent, orbit.target[0]);
    try t.expectEqual(0, orbit.target[2]);
    orbit.zoom(20);
    try t.expectEqual(3.5, orbit.distance);
}
