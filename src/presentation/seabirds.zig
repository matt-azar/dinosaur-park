//! Scenic gulls fly independently of the animal registry. A closed-form
//! orbit makes the birds reproducible from a camera time without updating
//! invisible agents. All visible birds share the ordinary world mesh.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const bounds = @import("rendering/bounds.zig");
const Camera = @import("rendering/types.zig").Camera;
const Vec = geo.Vec;
const Mat4 = @import("../core/assets/model_data.zig").Mat4;
const cream = 0xf8efd9;
const slate = 0x435269;

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

fn reflect(x: f64, extent: f64) f32 {
    return @floatCast(0.9 * extent - @abs(@mod(x - 0.1 * extent, 1.6 * extent) - 0.8 * extent));
}

const Flock = struct {
    center: Vec,
    count: usize,
    turn: f32,
    direction: f32,
    radius: f32,

    fn at(seed: u64, id: usize, size: f32, time: f64) Flock {
        var rand = park.rng.at(seed, id, 0, 0x67756c6c);
        const drift = rand.range(0, 2 * std.math.pi);
        const sign: f32 = if (rand.below(2) == 0) -1 else 1;
        const speed = rand.range(0.12, 0.22) * sign;
        return .{
            .center = .{
                reflect(rand.range(0.2, 0.8) * size + 1.5 * time * @cos(drift), size),
                @floatCast(rand.range(28, 45)),
                reflect(rand.range(0.2, 0.8) * size + 1.5 * time * @sin(drift), size),
            },
            .count = 4 + @as(usize, @intCast(rand.below(4))),
            .turn = @floatCast(@mod(rand.range(0, 2 * std.math.pi) + time * speed, 2 * std.math.pi)),
            .direction = sign,
            .radius = @floatCast(rand.range(25, 60)),
        };
    }
    fn member(self: Flock, i: usize) Bird {
        const a = self.turn - f(i) * 0.06 * self.direction;
        const r = self.radius + f(i % 3) * 2.5;
        const x = @cos(a);
        const z = @sin(a);
        const bank = 0.09 * self.direction;
        return .{
            .pos = geo.add(self.center, .{ x * r, @sin(2 * a + f(i)) * 1.5 + f(i % 2), z * r }),
            .side = geo.mul(.{ x * self.direction, -bank, z * self.direction }, 0.75),
            .forward = geo.mul(.{ -z * self.direction, 0, x * self.direction }, 0.75),
        };
    }
};

// The models' wing parts lie flat along their x axis: the arm reaches the
// wrist (0.445, 0.048) from the shoulder, and the hand droops 0.04 at 0.28
// and 0.07 at its 0.46 tip.
const arm_lift = 0.107;
const hand_droop = 0.149;

const Wing = struct {
    arm: f32,
    hand: f32,
    wrist: f32,
    height: f32,

    fn at(t: f32, id: usize) Wing {
        const phase = f(id) * 1.7;
        const beat = 13 * t + phase;
        const k = std.math.clamp((@sin(1.65 * t + phase) + 0.55) / 0.8, 0, 1);
        const flap = k * k * (3 - 2 * k);
        const arm = flap * (0.48 * @sin(beat) + 0.05);
        // Rotate independently about the shoulder and wrist. The wrist
        // lags the beat and draws the dark tips in on the return stroke.
        return .{
            .arm = arm,
            .hand = -0.09 + flap * (0.52 * @sin(beat - 0.85) - 0.15),
            .wrist = 0.045 + 0.445 * @cos(arm) - 0.048 * @sin(arm),
            .height = 0.034 + 0.445 * @sin(arm) + 0.048 * @cos(arm),
        };
    }
};

const Bird = struct {
    pos: Vec,
    side: Vec,
    forward: Vec,

    fn at(self: Bird, x: f32, y: f32, z: f32) Vec {
        return geo.add(self.pos, self.dir(x, y, z));
    }

    /// A direction in the bird's frame (the same units as `at`).
    fn dir(self: Bird, x: f32, y: f32, z: f32) Vec {
        return geo.add(geo.mul(self.forward, z), geo.add(geo.mul(self.side, x), .{ 0, y * 0.75, 0 }));
    }

    /// A model part placed at `origin` in the bird's frame, its x axis
    /// turned `angle` up from the bird's side about the forward axis. The
    /// left part (s -1) is the right one mirrored.
    fn part(self: Bird, origin: Vec, s: f32, angle: f32) Mat4 {
        const axes = [_]Vec{
            self.dir(s * @cos(angle), @sin(angle), 0),
            self.dir(-s * @sin(angle), @cos(angle), 0),
            self.dir(0, 0, 1),
            self.at(origin[0], origin[1], origin[2]),
        };
        var m: Mat4 = undefined;
        for (axes, 0..) |v, i| m[i * 4 ..][0..4].* = .{ v[0], v[1], v[2], if (i == 3) 1 else 0 };
        return m;
    }

    /// The models in camp/: body, and per side the arm (shoulder to wrist)
    /// and hand (wrist to tip), each turned like the code wing's two joints.
    fn modeled(self: Bird, lib: anytype, wing: Wing) !bool {
        if (@TypeOf(lib) == @TypeOf(null)) return false;
        const l = lib orelse return false;
        if (!try l.furnishing("camp/gull_body", self.part(.{ 0, 0, 0 }, 1, 0))) return false;
        inline for (.{ @as(f32, -1), @as(f32, 1) }) |s| {
            _ = try l.furnishing("camp/gull_arm", self.part(.{ s * 0.045, 0.034, 0 }, s, wing.arm + arm_lift));
            _ = try l.furnishing("camp/gull_hand", self.part(.{ s * wing.wrist, wing.height, 0 }, s, wing.hand - hand_droop));
        }
        return true;
    }

    fn draw(self: Bird, mesh: *geo.Mesh, lib: anytype, t: f32, id: usize, near: bool) !void {
        const wing = Wing.at(t, id);
        if (try self.modeled(lib, wing)) return;
        const rump = self.at(0, 0, -0.27);
        const neck = self.at(0, 0.03, 0.19);
        try mesh.tube(rump, neck, 0.036, 0.08, 5, cream);
        try mesh.tri(rump, self.at(0.15, 0, -0.43), self.at(-0.15, 0, -0.43), cream);
        if (near) {
            try mesh.ellipsoid(self.at(0, 0.065, 0.30), .{ 0.095, 0.1, 0.134 }, 0, 6, 4, cream);
            try mesh.tube(self.at(0, 0.05, 0.36), self.at(0, 0.04, 0.47), 0.021, 0.005, 4, 0xe7a23a);
        }
        const wrist = wing.wrist;
        const height = wing.height;
        const hand = wing.hand;
        inline for (.{ @as(f32, -1), @as(f32, 1) }) |s| {
            const fore = self.at(s * wrist, height, 0.17);
            const back = self.at(s * wrist, height, -0.115);
            const mid = self.at(s * (wrist + 0.28 * @cos(hand)), height + 0.28 * @sin(hand) - 0.04, 0.026);
            const trailing = self.at(s * (wrist + 0.28 * @cos(hand)), height + 0.28 * @sin(hand) - 0.04, -0.173);
            const tip = self.at(s * (wrist + 0.46 * @cos(hand)), height + 0.46 * @sin(hand) - 0.07, -0.205);
            try mesh.quad(self.at(0, 0.034, 0.135), fore, back, self.at(0, 0.034, -0.14), cream);
            try mesh.quad(fore, mid, trailing, back, 0xb7bfc1);
            try mesh.tri(mid, tip, trailing, slate);
            if (near) try mesh.tri(mid, self.at(s * (wrist + 0.41 * @cos(hand)), height + 0.41 * @sin(hand) - 0.055, -0.246), trailing, 0x596171);
        }
    }
};

pub fn draw(mesh: *geo.Mesh, lib: anytype, camera: Camera, seed: u64, size: f32, time: f64) !void {
    if (!mesh.effects or size <= 0) return;
    const view = bounds.View.from(camera);
    const t: f32 = @floatCast(@mod(time, 40 * std.math.pi));
    for (0..4) |id| {
        const flock = Flock.at(seed, id, size, time);
        if (!view.sees(.{ .center = flock.center, .radius = flock.radius + 9 })) continue;
        for (0..flock.count) |i| {
            const bird = flock.member(i);
            if (!view.sees(.{ .center = bird.pos, .radius = 1 })) continue;
            const d = view.distance2(bird.pos);
            if (d < 1) continue;
            try bird.draw(mesh, lib, t, id * 7 + i, d < 65 * 65);
        }
    }
}

test "four flocks drift, circle, glide and disappear with Effects off" {
    const t = std.testing;
    var previous: [4]Vec = undefined;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const orbit = @import("rendering/camera.zig").Orbit{ .target = .{ 128, 30, 128 }, .extent = 256, .pitch = 1.48, .distance = 210 };
    const camera = orbit.camera(1.6);
    var visible: usize = 0;
    for (0..61) |second| {
        const time: f64 = @floatFromInt(second);
        for (0..4) |i| {
            const flock = Flock.at(3, i, 256, time);
            try t.expect(flock.count >= 4 and flock.count <= 7);
            try t.expect(flock.center[1] >= 28 and flock.center[1] <= 45);
            const p = flock.member(0).pos;
            if (second > 0) {
                const diff = geo.sub(p, previous[i]);
                try t.expect(geo.dot(diff, diff) < 16 * 16);
            }
            previous[i] = p;
        }
        mesh.clear();
        mesh.effects = true;
        try draw(&mesh, null, camera, 3, 256, time);
        if (mesh.vertices.items.len > 0) visible += 1;
        mesh.clear();
        mesh.effects = false;
        try draw(&mesh, null, camera, 3, 256, time);
        try t.expectEqual(0, mesh.vertices.items.len);
    }
    try t.expect(visible > 50);
}
