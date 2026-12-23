//! A grounded collapse for the original skins. Build the folded posture
//! once from each animal's own bone lengths and silhouette. The only
//! per-animal clock is the existing fall progress.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const geo = @import("../rendering/mesh.zig");
const bounds = @import("../rendering/bounds.zig");
const math = @import("dino_math.zig");
const dino = @import("dino_rig.zig");
const Vec = data.Vec;
const Joint = math.Joint;
const Quat = @import("park").pose_apply.Quat;

fn inverse(q: Quat) Quat {
    return .{ -q[0], -q[1], -q[2], q[3] };
}

fn ease(start: f64, end: f64, x: f64) f64 {
    const k = std.math.clamp((x - start) / (end - start), 0, 1);
    return k * k * (3 - 2 * k);
}

fn offset(in: dino.Input, local: Vec) f32 {
    const map = in.map orelse return 0;
    const at = geo.local(in.position, @floatCast(in.heading), geo.mul(local, @floatCast(in.size)));
    return @floatCast((map.roadY(at[0], at[2]) - in.position[1]) / in.size);
}

// A long jaw can hit the ground at the nose before the lowest point
// of the chin touches. Keep the outline at a handful of pitches during
// the existing vertex pass, then choose the first contact on the arc.
const Support = struct {
    pivot: Vec,
    outline: [9]Vec = @splat(@splat(0)),
    low: [9]f32 = @splat(std.math.inf(f32)),

    fn include(self: *Support, at: Vec) void {
        const d = geo.sub(at, self.pivot);
        const radius = @sqrt(d[0] * d[0] + d[2] * d[2]);
        for (&self.low, &self.outline, 0..) |*low, *point, i| {
            const slope = (@as(f32, @floatFromInt(i)) - 4) * 0.22;
            const y = d[1] + radius * slope;
            if (y < low.*) {
                low.* = y;
                point.* = at;
            }
        }
    }

    fn contact(self: *const Support, height: f32) Vec {
        var best: f32 = -std.math.inf(f32);
        var result = self.pivot;
        for (self.outline) |at| {
            const d = geo.sub(at, self.pivot);
            const length = math.length(d);
            if (length < 0.001) continue;
            const finish = std.math.clamp(-(self.pivot[1] + height) / length, -0.96, 0.96);
            const angle = std.math.asin(finish) - std.math.asin(std.math.clamp(d[1] / length, -1, 1));
            if (angle > best) {
                result = at;
                best = angle;
            }
        }
        result[1] += height;
        return result;
    }
};

pub const Rest = struct {
    local: []const Joint,
    cheek: Vec,
    tail: Vec,
    /// Half the width of the trunk, which it lies on.
    flank: f32,

    pub fn init(a: std.mem.Allocator, rig: *const dino.Rig, vertices: []const data.Vertex) !Rest {
        const b = rig.tracks.bones;
        const pose = try a.dupe(Joint, rig.local);
        const h: f32 = @floatCast(rig.hip);
        // Keep the back on the -X side used by the scavengers. The breast
        // comes to rest slightly toward the ground, never facing straight up.
        pose[0].rotation = math.euler(.{ 0, 0, 1.34 }, 0);
        pose[0].position = .{ -0.80 * h, 0, 0 };
        pose[@intCast(b[1])].rotation = math.pitch(0.22);
        pose[@intCast(b[2])].rotation = math.pitch(0.19);
        pose[@intCast(b[3])].rotation = math.euler(.{ -0.16, 0, -0.24 }, 0);
        pose[@intCast(b[4])].rotation = math.pitch(@floatCast(0.14 - rig.profile.ajar));
        for (b[5..], [_]f64{ 0.12, 0.04, -0.14, -0.19 }) |id, curl|
            pose[@intCast(id)].rotation = math.pitch(curl);
        for (rig.tracks.arms) |arm| {
            const id: usize = @intFromFloat(arm[0]);
            pose[id].rotation = math.pitch(if (rig.bones[id].parent == 0) 0.55 else -0.94);
        }
        for (rig.bones, pose) |bone, *j| if (bone.parent) |parent| {
            j.* = pose[parent].child(j.*);
        };

        // Find the underside of the ribs, head and last tail section
        // in the rolled pose, including the jaw, frill and tail club.
        var skin: [data.max_bones]data.Mat4 = undefined;
        for (rig.bones, pose, 0..) |bone, joint, i| skin[i] = joint.skin(bone.inverse_bind);
        var rib: f32 = 0;
        var head: Support = .{ .pivot = pose[@intCast(b[1])].position };
        var end: Support = .{ .pivot = pose[@intCast(b[5])].position };
        for (vertices) |vertex| {
            const v = rig.freed(vertex);
            var at: Vec = @splat(0);
            var major: usize = 0;
            for (v.joints, v.weights, 0..) |id, w, k| {
                if (w == 0) continue;
                if (w > v.weights[major]) major = k;
                at = geo.add(at, geo.mul(bounds.point(skin[id], v.position), w));
            }
            const id = v.joints[major];
            if (id == 0) rib = @min(rib, at[1]);
            if (id == b[3] or id == b[4]) head.include(at);
            if (id == b[8]) end.include(at);
        }
        const height = @max(0.26 * h, -rib - h * 0.018, @abs(rig.local[rig.legs[0].thigh].position[0]) + 0.085 * h);
        for (pose) |*j| j.position[1] += height;
        const cheek = head.contact(height);
        const tail = end.contact(height);

        // The lower pair slides out under the weight. The upper pair
        // draws in, with the free wrists forward and hocks trailing.
        for (rig.legs, 0..) |leg, k| {
            const thigh = &pose[leg.thigh];
            const shin = &pose[leg.shin];
            const foot = &pose[leg.foot];
            const top = k % 2 == 1;
            const front = k >= 2;
            const span = math.length(rig.local[leg.shin].position) + math.length(rig.local[leg.foot].position);
            const fore: f32 = if (front) 1 else -1;
            const down = @min(thigh.position[1] - @as(f32, if (top) 0.21 else 0.09) * h, 0.58 * span);
            const along: f32 = if (top) 0.36 else 0.16;
            const goal = geo.add(thigh.position, .{ span * @as(f32, if (top) 0.40 else 0.65), -down, fore * along * span });
            math.reachLimb(thigh, shin, foot, goal, pose[0].rotation, front, 1);
            foot.rotation = math.mul(pose[0].rotation, math.pitch(if (front) -0.48 else 0.65));
            if (leg.hock) |*hock| hock.follow(shin.*, &pose[hock.bone]);
        }
        // Convert to local space from the tips inward, so the animated
        // transition rotates each segment around its own socket.
        var i = pose.len;
        while (i > 1) {
            i -= 1;
            const parent = pose[rig.bones[i].parent.?];
            pose[i] = .{ .position = rig.local[i].position, .rotation = math.mul(inverse(parent.rotation), pose[i].rotation) };
        }
        return .{ .local = pose, .cheek = cheek, .tail = tail, .flank = -rib };
    }

    pub fn collapse(self: Rest, rig: *const dino.Rig, in: dino.Input, joints: []Joint, t: f64) void {
        const h: f32 = @floatCast(rig.hip);
        const b = rig.tracks.bones;
        const fold = ease(0, 0.66, t);
        const roll = ease(0.13, 0.86, t);
        const drop: f32 = @floatCast(ease(0, 0.80, t));
        const root = self.local[0];
        var center = root.position;
        center[1] = 0;
        const ground = offset(in, center);
        const span = h * 0.65;
        var grade: Vec = .{ 0, 1, 0 };
        for ([_]usize{ 0, 2 }) |axis| {
            var step: Vec = @splat(0);
            step[axis] = span;
            grade[axis] = std.math.clamp((offset(in, geo.sub(center, step)) - offset(in, geo.add(center, step))) / (2 * span), -0.8, 0.8);
        }
        const tilt = math.fromTo(.{ 0, 1, 0 }, grade);
        const anchor: Joint = .{ .rotation = tilt, .position = .{ center[0], ground, 0 } };
        const target = anchor.point(.{ 0, root.position[1], 0 });
        const body = &joints[0];
        body.position = if (drop == 1) target else geo.add(body.position, geo.mul(geo.sub(target, body.position), drop));
        body.rotation = math.slerp(body.rotation, math.mul(tilt, root.rotation), roll);
        body.scale = if (drop == 1) 1 else body.scale + (1 - body.scale) * drop;
        for (joints[1..], self.local[1..], 1..) |*j, rest, id| {
            const amount = if (id == b[1] or id == b[2] or id == b[3] or id == b[4]) ease(0.23, 0.94, t) else fold;
            if (amount == 1) {
                j.* = rest;
            } else {
                j.rotation = math.slerp(j.rotation, rest.rotation, amount);
                j.position = geo.add(j.position, geo.mul(geo.sub(rest.position, j.position), @floatCast(amount)));
                j.scale = if (rig.bones[id].parent == 0) 1 / body.scale else 1;
            }
        }
        for (rig.bones, joints) |bone, *j| if (bone.parent) |parent| {
            j.* = joints[parent].child(j.*);
        };
        // Follow the actual ground beyond the torso. Let the head and
        // tail settle a fraction later than the ribs.
        for ([_][]const i64{ b[1..5], b[5..] }, [_]Vec{ self.cheek, self.tail }) |chain, probe| {
            const pivot = joints[@intCast(chain[0])].position;
            const at = anchor.point(geo.sub(probe, center));
            const delta = geo.sub(at, pivot);
            const n = math.length(delta);
            if (n < 0.01) continue;
            const y = std.math.clamp(offset(in, at) - pivot[1], -0.96 * n, 0.96 * n);
            const horizontal = geo.unit(.{ delta[0], 0, delta[2] });
            var want = geo.mul(horizontal, @sqrt(n * n - y * y));
            want[1] = y;
            const q = math.slerp(math.identity, math.fromTo(delta, want), ease(0.48, 1, t));
            for (chain) |id| joints[@intCast(id)].turn(pivot, q);
        }
    }
};
