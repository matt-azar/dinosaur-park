//! A human walk for the crowd's rigged meshes (item-195, tools/people/crowd.py).
//!
//! Each rigged crowd mesh is bound in the pose the crowd stands in, so with
//! no movement its skin is the identity and the person looks exactly as the
//! shader crowd draws them. Walking turns the joints of that pose by
//! normative gait curves (hip, knee and ankle flexion over a stride, arms
//! swinging against the legs, the pelvis bobbing and turning), driven by the
//! crowd's own phase and stride (`people.Motion`), so the steps keep the
//! crowd's cadence and a person who changes model mid-step keeps their feet.
//! Units are meters and radians, +Y up and +Z ahead.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const Vec = data.Vec;
const Mat4 = data.Mat4;

/// Joint angles in degrees over one stride from heel strike, ten keys
/// (normative adult walking at about 1.3 m/s, simplified).
const hip_curve = [10]f64{ 30, 27, 18, 8, -2, -9, -5, 10, 25, 32 };
const knee_curve = [10]f64{ 5, 17, 12, 5, 4, 12, 38, 60, 45, 15 };
const ankle_curve = [10]f64{ 0, -5, 2, 7, 10, 2, -15, -8, 2, 2 };
/// The hip curve's middle: the crowd's thigh swings about the vertical.
const hip_mid = 11;
/// The crowd's thigh swing at a normal walk (`posePerson` `sn`).
const walk_stride = 0.42;

/// A periodic Catmull-Rom curve through ten evenly spaced keys.
fn curve(keys: [10]f64, phase: f64) f64 {
    const x = @mod(phase, 1) * 10;
    const i: usize = @intFromFloat(@floor(x));
    const t = x - @floor(x);
    const p0 = keys[(i + 9) % 10];
    const p1 = keys[i % 10];
    const p2 = keys[(i + 1) % 10];
    const p3 = keys[(i + 2) % 10];
    return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t);
}

/// A rotation and translation: `p' = r * p + t`, `r` by rows.
const Affine = struct {
    r: [3]Vec = .{ .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 0, 0, 1 } },
    t: Vec = .{ 0, 0, 0 },

    fn apply(a: Affine, p: Vec) Vec {
        var out: Vec = undefined;
        for (0..3) |i| out[i] = a.r[i][0] * p[0] + a.r[i][1] * p[1] + a.r[i][2] * p[2] + a.t[i];
        return out;
    }

    fn then(a: Affine, b: Affine) Affine {
        // a after b: a.r * b.r, a.r * b.t + a.t.
        var out: Affine = .{};
        for (0..3) |i| {
            for (0..3) |j| out.r[i][j] = a.r[i][0] * b.r[0][j] + a.r[i][1] * b.r[1][j] + a.r[i][2] * b.r[2][j];
        }
        out.t = a.apply(b.t);
        return out;
    }

    /// A turn about the axis through `at`.
    fn about(at: Vec, axis: u2, angle: f64) Affine {
        const c: f32 = @floatCast(@cos(angle));
        const s: f32 = @floatCast(@sin(angle));
        var turn: Affine = .{};
        switch (axis) {
            0 => turn.r = .{ .{ 1, 0, 0 }, .{ 0, c, -s }, .{ 0, s, c } },
            1 => turn.r = .{ .{ c, 0, s }, .{ 0, 1, 0 }, .{ -s, 0, c } },
            else => turn.r = .{ .{ c, -s, 0 }, .{ s, c, 0 }, .{ 0, 0, 1 } },
        }
        const moved = turn.apply(at);
        turn.t = .{ at[0] - moved[0], at[1] - moved[1], at[2] - moved[2] };
        return turn;
    }

    fn mat4(a: Affine) Mat4 {
        return .{
            a.r[0][0], a.r[1][0], a.r[2][0], 0,
            a.r[0][1], a.r[1][1], a.r[2][1], 0,
            a.r[0][2], a.r[1][2], a.r[2][2], 0,
            a.t[0],    a.t[1],    a.t[2],    1,
        };
    }
};

/// One side's joints. The crowd's left is at negative X, the skeleton's `_r`.
const Side = struct { thigh: u16, calf: u16, foot: u16, upperarm: u16, lowerarm: u16 };

pub const Body = struct {
    count: usize,
    parent: [data.max_bones]?u16 = @splat(null),
    /// Where each joint is in the bind pose (the crowd's standing pose).
    at: [data.max_bones]Vec = undefined,
    pelvis: u16,
    spine: u16,
    neck: u16,
    left: Side,
    right: Side,

    pub fn init(bones: []const data.Bone) !Body {
        if (bones.len > data.max_bones) return error.InvalidCrowdSkeleton;
        const find = struct {
            fn f(list: []const data.Bone, name: []const u8) !u16 {
                for (list, 0..) |b, i| if (std.mem.eql(u8, b.name, name)) return @intCast(i);
                return error.InvalidCrowdSkeleton;
            }
        }.f;
        var body = Body{
            .count = bones.len,
            .pelvis = try find(bones, "pelvis"),
            .spine = try find(bones, "spine_02"),
            .neck = try find(bones, "neck_01"),
            .left = .{
                .thigh = try find(bones, "thigh_r"),
                .calf = try find(bones, "calf_r"),
                .foot = try find(bones, "foot_r"),
                .upperarm = try find(bones, "upperarm_r"),
                .lowerarm = try find(bones, "lowerarm_r"),
            },
            .right = .{
                .thigh = try find(bones, "thigh_l"),
                .calf = try find(bones, "calf_l"),
                .foot = try find(bones, "foot_l"),
                .upperarm = try find(bones, "upperarm_l"),
                .lowerarm = try find(bones, "lowerarm_l"),
            },
        };
        for (bones, 0..) |b, i| {
            // Parents come first, so one pass composes the chain.
            if (b.parent) |p| if (p >= i) return error.InvalidCrowdSkeleton;
            body.parent[i] = b.parent;
            // The bind pose is the inverse of the inverse bind matrix:
            // its position is -Rᵀ t (column-major storage).
            const m = b.inverse_bind;
            for (0..3) |c| {
                var sum: f32 = 0;
                for (0..3) |row| sum += m[4 * c + row] * m[12 + row];
                body.at[i][c] = -sum;
            }
        }
        return body;
    }

    /// The skin palette for a person at the crowd's leg `phase` (radians,
    /// `people.Motion.phase`) and thigh swing `stride`.
    pub fn pose(self: *const Body, phase: f64, stride: f64, out: []Mat4) void {
        std.debug.assert(out.len >= self.count);
        var turn: [data.max_bones]Affine = @splat(.{});
        const sn = std.math.clamp(stride / walk_stride, 0, 1.4);
        const deg = std.math.pi / 180.0;
        // The crowd's left thigh is furthest forward at phase π/2, ours at
        // about 0.9 of the stride: line the two up.
        const left_at = phase / std.math.tau + 0.65;
        const legs = [2]struct { side: Side, at: f64 }{
            .{ .side = self.left, .at = left_at },
            .{ .side = self.right, .at = left_at + 0.5 },
        };
        var hips: [2]f64 = undefined;
        for (legs, 0..) |leg, k| {
            const hip = sn * (curve(hip_curve, leg.at) - hip_mid);
            hips[k] = hip;
            const bend = @min(sn, 1.2);
            const s = leg.side;
            // Forward is a negative turn about X for the thigh, the arm
            // and the toes; the knee folds the other way.
            turn[s.thigh] = Affine.about(self.at[s.thigh], 0, -hip * deg);
            turn[s.calf] = Affine.about(self.at[s.calf], 0, bend * curve(knee_curve, leg.at) * deg);
            turn[s.foot] = Affine.about(self.at[s.foot], 0, -bend * curve(ankle_curve, leg.at) * deg);
            // The arm swings against its own side's leg, the elbow bends a
            // little more as it comes forward.
            const arm = -0.6 * hip;
            turn[s.upperarm] = Affine.about(self.at[s.upperarm], 0, -arm * deg);
            turn[s.lowerarm] = Affine.about(self.at[s.lowerarm], 0, -(bend * 10 + 0.5 * @max(arm, 0)) * deg);
        }
        // The pelvis is lowest at each heel strike and turns with the leading
        // leg. The chest turns back against it and the head keeps ahead.
        const yaw = 0.12 * (hips[0] - hips[1]) * deg;
        var pelvis = Affine.about(self.at[self.pelvis], 1, yaw);
        pelvis.t[1] += @floatCast(-0.014 * sn * @cos(4 * std.math.pi * left_at));
        turn[self.pelvis] = pelvis;
        turn[self.spine] = Affine.about(self.at[self.spine], 1, -1.4 * yaw);
        turn[self.neck] = Affine.about(self.at[self.neck], 1, 0.4 * yaw);

        var chain: [data.max_bones]Affine = undefined;
        for (0..self.count) |i| {
            chain[i] = if (self.parent[i]) |p| chain[p].then(turn[i]) else turn[i];
            out[i] = chain[i].mat4();
        }
    }
};

test "a crowd body needs its named joints" {
    var bones: [3]data.Bone = .{
        .{ .name = "pelvis" },
        .{ .name = "thigh_l", .parent = 0, .inverse_bind = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -0.1, -0.9, 0, 1 } },
        .{ .name = "thigh_r", .parent = 0 },
    };
    try std.testing.expectError(error.InvalidCrowdSkeleton, Body.init(&bones));
    _ = &bones;
}

test "gait curves are periodic and the stance knee stays nearly straight" {
    try std.testing.expectApproxEqAbs(curve(hip_curve, 0), curve(hip_curve, 1), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 30), curve(hip_curve, 0), 1e-9);
    try std.testing.expect(curve(knee_curve, 0.3) < 10);
    try std.testing.expect(curve(knee_curve, 0.7) > 55);
}

test "inverse bind positions and a zero stride give identity skins" {
    var bones: [16]data.Bone = undefined;
    const names = [_][]const u8{ "root", "pelvis", "spine_02", "neck_01", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r", "upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r", "hand_l", "hand_r" };
    const parents = [_]?u16{ null, 0, 1, 2, 1, 4, 5, 1, 7, 8, 2, 10, 2, 12, 11, 13 };
    for (&bones, names, parents, 0..) |*b, name, parent, i| {
        const y: f32 = 0.1 * @as(f32, @floatFromInt(i));
        b.* = .{ .name = name, .parent = parent, .inverse_bind = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -y, 0, 1 } };
    }
    const body = try Body.init(&bones);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), body.at[5][1], 1e-6);
    var out: [16]Mat4 = undefined;
    body.pose(1.0, 0, &out);
    for (out[0..16]) |m| {
        for (m, data.identity) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-5);
    }
    // Walking moves the knee joint's children but never the root.
    body.pose(1.0, 0.42, &out);
    for (out[0], data.identity) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-6);
}
