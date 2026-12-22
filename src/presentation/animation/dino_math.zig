//! The viewer's adapter to park.pose_apply. Clips and skin matrices stay
//! in glTF space. Only the placement of the whole dinosaur is in world space.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const geo = @import("../rendering/mesh.zig");
const shared = @import("park").pose_apply;
const Vec = data.Vec;
const Quat = shared.Quat;

pub const identity: Quat = .{ 0, 0, 0, 1 };

pub fn mul(a: Quat, b: Quat) Quat {
    return .{
        a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
        a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
        a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
        a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
    };
}

fn unit(q: Quat) Quat {
    const k = 1 / @sqrt(geo.dot(q[0..3].*, q[0..3].*) + q[3] * q[3]);
    return .{ q[0] * k, q[1] * k, q[2] * k, q[3] * k };
}

pub fn rotate(q: Quat, v: Vec) Vec {
    const axis = q[0..3].*;
    const t = geo.mul(geo.cross(axis, v), 2);
    return geo.add(v, geo.add(geo.mul(t, q[3]), geo.cross(axis, t)));
}

pub fn pitch(angle: f64) Quat {
    const x: f32 = @floatCast(angle * 0.5);
    return .{ @sin(x), 0, 0, @cos(x) };
}

/// Godot's default Euler order is YXZ.
pub fn euler(angles: [3]f64, bend: f64) Quat {
    const y: f32 = @floatCast((angles[1] + bend) * 0.5);
    const z: f32 = @floatCast(angles[2] * 0.5);
    return mul(mul(.{ 0, @sin(y), 0, @cos(y) }, pitch(angles[0])), .{ 0, 0, @sin(z), @cos(z) });
}

pub fn slerp(a: Quat, b: Quat, weight: f64) Quat {
    if (weight == 0) return a;
    if (weight == 1) return b;
    const t: f32 = @floatCast(weight);
    const dot = geo.dot(a[0..3].*, b[0..3].*) + a[3] * b[3];
    var u = 1 - t;
    var v = t;
    if (@abs(dot) < 1 - 1e-5) {
        const angle = std.math.acos(@abs(dot));
        const k = 1 / @sin(angle);
        u = @sin(u * angle) * k;
        v = @sin(v * angle) * k;
    }
    if (dot < 0) v = -v;
    var q: Quat = undefined;
    inline for (&q, a, b) |*dst, x, y| dst.* = x * u + y * v;
    return q;
}

/// All tracks baked by rig.py have the same time keys per clip. Locate the
/// two bounding keys once, including for a backward step through phase zero.
pub const Frame = struct {
    clip: *const data.Clip,
    index: usize,
    weight: f32,

    pub fn at(clip: *const data.Clip, phase: f64) Frame {
        const times = clip.channels[0].times;
        const seconds = phase * clip.duration;
        var lo: usize = 0;
        var hi = times.len - 1;
        while (lo + 1 < hi) {
            const mid = (lo + hi) / 2;
            if (seconds < times[mid]) hi = mid else lo = mid;
        }
        // Animation's key lookup treats times within 10 microseconds as
        // equal. At a bend in the track this selects the outgoing slope
        // even if the clock landed just short of the key.
        if (hi + 1 < times.len and times[hi] - seconds < 1e-5 and times[hi + 1] - times[hi] >= 1e-5) {
            lo = hi;
            hi += 1;
        }
        return .{ .clip = clip, .index = lo, .weight = @floatCast((seconds - times[lo]) / (times[hi] - times[lo])) };
    }
};

pub fn sample(comptime T: type, frame: Frame, index: f64, _: f64) T {
    const keys = frame.clip.channels[@intFromFloat(index)].values;
    const a = keys[frame.index];
    const b = keys[frame.index + 1];
    if (T == Quat) return slerp(a, b, frame.weight);
    const v = geo.add(a[0..3].*, geo.mul(geo.sub(b[0..3].*, a[0..3].*), frame.weight));
    return .{ .x = v[0], .y = v[1], .z = v[2] };
}

pub fn write(joints: []Joint, comptime property: shared.Property, index: i64, value: anytype) void {
    const joint = &joints[@intCast(index)];
    switch (property) {
        .rotation => joint.rotation = value,
        .position => joint.position = .{ value.x, value.y, value.z },
        .scale => joint.scale = value.x,
    }
}

/// The only scale on the dinosaur skeleton is uniform breathing at the
/// chest, compensated at each child. Compose parent first in the same array.
pub const Joint = struct {
    position: Vec,
    rotation: Quat = identity,
    scale: f32 = 1,

    pub fn point(self: Joint, v: Vec) Vec {
        return geo.add(self.position, rotate(self.rotation, geo.mul(v, self.scale)));
    }

    pub fn child(parent: Joint, local: Joint) Joint {
        return .{
            .position = parent.point(local.position),
            .rotation = unit(mul(parent.rotation, local.rotation)),
            .scale = parent.scale * local.scale,
        };
    }

    pub fn turn(self: *Joint, pivot: Vec, q: Quat) void {
        self.position = geo.add(pivot, rotate(q, geo.sub(self.position, pivot)));
        self.rotation = mul(q, self.rotation);
    }

    pub fn skin(joint: Joint, inverse_bind: data.Mat4) data.Mat4 {
        var result: data.Mat4 = undefined;
        inline for (0..4) |c| {
            const i = 4 * c;
            const column = rotate(joint.rotation, geo.mul(inverse_bind[i..][0..3].*, joint.scale));
            result[i..][0..3].* = if (c == 3) geo.add(column, joint.position) else column;
            result[i + 3] = if (c == 3) 1 else 0;
        }
        return result;
    }
};

pub fn length(v: Vec) f32 {
    return @sqrt(geo.dot(v, v));
}

pub fn fromTo(a: Vec, b: Vec) Quat {
    const f = geo.unit(a);
    const t = geo.unit(b);
    const w = 1 + geo.dot(f, t);
    if (w < 1e-6) {
        const axis = geo.unit(geo.cross(f, if (@abs(f[0]) < 0.8) .{ 1, 0, 0 } else .{ 0, 1, 0 }));
        return .{ axis[0], axis[1], axis[2], 0 };
    }
    const axis = geo.cross(f, t);
    return unit(.{ axis[0], axis[1], axis[2], w });
}

/// BoneIK.two_bone, in global joint space. Preserve the animated bend
/// direction and roll. The ankle's own orientation is set by the ground.
pub fn reach(thigh: *Joint, shin: *Joint, foot: *Joint, target: Vec) void {
    solve(thigh, shin, foot, target, null, 1);
}

/// The exported gait keys can cross straight, even mid-stance. Choose a
/// consistent plane in body space, independent of that frame's key. With
/// +Z forward, a hind knee leads the ankle and an elbow trails the wrist.
pub fn reachLimb(thigh: *Joint, shin: *Joint, foot: *Joint, target: Vec, body: Quat, front: bool, extension: f32) void {
    solve(thigh, shin, foot, target, rotate(body, .{ if (front) -1 else 1, 0, 0 }), extension);
}

fn solve(thigh: *Joint, shin: *Joint, foot: *Joint, target: Vec, side: ?Vec, extension: f32) void {
    const upper = geo.sub(shin.position, thigh.position);
    const lower = geo.sub(foot.position, shin.position);
    const to = geo.sub(target, thigh.position);
    const distance = length(to);
    const a = length(upper) * extension;
    const b = length(lower) * extension;
    if (@min(distance, a, b) < 1e-6) return;
    const stretch = std.math.clamp(distance / ((a + b) * 0.998), 1, 1.12);
    const la = a * stretch;
    const lb = b * stretch;
    // Knees and elbows cannot fold through the shorter segment. When
    // climbing a bank, the requested wrist may be closer to its shoulder
    // than the difference in bone lengths. Keep a small bend at both ends
    // of the reach range and solve the ankle against that same endpoint.
    const far = (la + lb) * 0.999;
    const near = if (side != null) @max(0.05, @abs(la - lb) + 0.005 * @min(la, lb)) else 0.05;
    const d = std.math.clamp(distance, @min(near, far), far);
    const dir = geo.unit(to);
    const bend = if (side) |axis| geo.cross(dir, axis) else blk: {
        const line = geo.unit(geo.add(upper, lower));
        var pole = geo.sub(upper, geo.mul(line, geo.dot(upper, line)));
        if (geo.dot(pole, pole) < 1e-6) pole = .{ 0, 0, 1 };
        break :blk geo.sub(pole, geo.mul(dir, geo.dot(pole, dir)));
    };
    if (geo.dot(bend, bend) < 1e-8) return;
    const x = (la * la - lb * lb + d * d) / (2 * d);
    const knee = geo.add(geo.mul(dir, x), geo.mul(geo.unit(bend), @sqrt(@max(0, la * la - x * x))));
    const swing = fromTo(upper, knee);
    thigh.rotation = mul(swing, thigh.rotation);
    shin.position = geo.add(thigh.position, knee);
    const endpoint = if (side != null and d != distance) geo.add(thigh.position, geo.mul(dir, d)) else target;
    const down = geo.sub(endpoint, shin.position);
    shin.rotation = mul(fromTo(rotate(swing, lower), down), mul(swing, shin.rotation));
    foot.position = if (side != null) endpoint else geo.add(shin.position, geo.mul(geo.unit(down), lb));
}
