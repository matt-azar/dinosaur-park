//! The ankle of an animal that walks on its toes. The rest of the rig
//! places the foot and treats the lower leg as one piece. Here the lower
//! leg bends at the hock: the metatarsus tips ahead over the planted toes,
//! folds as the foot leaves the ground and swings out again to land.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const geo = @import("../rendering/mesh.zig");
const math = @import("dino_math.zig");
const Quat = @import("park").pose_apply.Quat;
const Vec = data.Vec;
const Joint = math.Joint;

/// Where the leg is in its step, for one drawn frame.
pub const Step = struct {
    /// 0 to 1 through the cycle, planted from 0 to `duty`.
    phase: f64,
    duty: f64,
    /// 0 standing, 1 striding.
    striding: f64,
    /// 0 walking, 1 running.
    running: f64,
    /// 1 when it walks backward: the cycle plays in reverse.
    backing: f64 = 0,

    /// Progress through the lifted part, 0 on the ground.
    fn swing(self: Step) f64 {
        return std.math.clamp((self.phase - self.duty) / (1 - self.duty), 0, 1);
    }

    /// The toes hang from the lifted foot, and level out to land (radians).
    pub fn droop(self: Step) f64 {
        const u = self.swing();
        const hang = @sin(std.math.pi * std.math.pow(f64, u, 0.62));
        const level = std.math.pow(f64, @sin(std.math.pi * u * u), 2);
        return self.striding * (1 - 0.6 * self.backing) * ((0.62 + 0.25 * self.running) * hang * hang - 0.16 * level);
    }

    /// How far the metatarsus folds back under the shin while lifted.
    fn fold(self: Step) f64 {
        const hang = @sin(std.math.pi * std.math.pow(f64, self.swing(), 0.7));
        return self.striding * (1 - 0.6 * self.backing) * (0.55 + 0.35 * self.running) * hang * hang;
    }
};

pub const Hock = struct {
    bone: u16,
    /// From the foot's joint up to the hock, and from the shin's joint down
    /// to it, as modeled.
    up: Vec,
    down: Vec,
    thigh: f32, // its length
    /// The hock's lean ahead of the foot when it stands, and that of the
    /// line from the foot to the hip. The pair shares both.
    lean: f64 = 0,
    leg: f64 = 0,
    /// The distance from hip to foot as it stands.
    reach: f32 = 0,

    pub fn find(bones: []const data.Bone, at: []const Joint, name: []const u8, thigh: u16, shin: u16, foot: u16) ?Hock {
        const bone: u16 = for (bones, 0..) |b, i| {
            if (std.mem.eql(u8, b.name, name)) break @intCast(i);
        } else return null;
        if (bones[bone].parent != shin) return null;
        const up = geo.sub(at[bone].position, at[foot].position);
        const hip = geo.sub(at[thigh].position, at[foot].position);
        return .{
            .bone = bone,
            .up = up,
            .down = geo.sub(at[bone].position, at[shin].position),
            .thigh = math.length(geo.sub(at[shin].position, at[thigh].position)),
            .lean = pitchOf(up),
            .leg = pitchOf(hip),
            .reach = math.length(hip),
        };
    }

    /// The source meshes stand in mid-stride. Both legs move alike.
    pub fn pair(a: *Hock, b: *Hock) void {
        const lean = (a.lean + b.lean) / 2;
        const leg = (a.leg + b.leg) / 2;
        const reach = (a.reach + b.reach) / 2;
        for ([_]*Hock{ a, b }) |h| {
            h.lean = lean;
            h.leg = leg;
            h.reach = reach;
        }
    }

    /// Let it follow the shin, as one piece.
    pub fn follow(self: *const Hock, shin: Joint, hock: *Joint) void {
        hock.* = .{
            .position = shin.point(self.down),
            .rotation = shin.rotation,
            .scale = shin.scale,
        };
    }

    /// The leg already reaches `foot` in one piece. Bend it at the hock by
    /// `weight`, keeping the foot where it is.
    pub fn bend(self: *const Hock, joints: []Joint, thigh: u16, shin: u16, foot: u16, step: Step, weight: f64, body: Quat) void {
        // The clips lengthen a leg a little to reach. Share that out.
        const thighs = math.length(geo.sub(joints[shin].position, joints[thigh].position));
        const longer = thighs / (self.thigh * joints[thigh].scale);
        self.follow(joints[shin], &joints[self.bone]);
        joints[self.bone].position = joints[shin].point(geo.mul(self.down, longer));
        if (weight <= 0) return;
        const ankle = joints[foot].position;
        const back = conjugate(body);
        const hip = math.rotate(back, geo.sub(joints[thigh].position, ankle));
        const rigid = math.rotate(back, geo.sub(joints[self.bone].position, ankle));
        // The hip passing over the planted toes draws the hock along. A
        // shorter leg, on a slope or in a crouch, closes every joint.
        const short = std.math.clamp(1 - math.length(hip) / self.reach, -0.15, 0.6);
        const lifted = step.fold();
        const wish = std.math.clamp(self.lean + 0.62 * (pitchOf(hip) - self.leg) - 1.5 * short * (1 - lifted) + lifted, -1.45, 1.1);
        // It never bends the wrong way: past this lean the shin and the
        // metatarsus would lie in one line.
        const lower = math.length(self.down) * longer + math.length(self.up);
        const away = std.math.clamp(math.length(hip), 0.01, thighs + lower);
        const cosine = (away * away + lower * lower - thighs * thighs) / (2 * away * lower);
        const straight = pitchOf(hip) + std.math.acos(std.math.clamp(cosine, -1, 1));
        const lean = soften(wish, straight - 0.07);
        // A lunge to the side leans the leg over, never lengthens it.
        const length = math.length(self.up);
        const aside = std.math.clamp(rigid[0], -0.6 * length, 0.6 * length);
        const along = @sqrt(length * length - aside * aside);
        const up = math.rotate(body, .{ aside, along * @as(f32, @floatCast(@cos(lean))), along * @as(f32, @floatCast(@sin(lean))) });
        const resting = [2]Joint{ joints[thigh], joints[shin] };
        math.reachLimb(&joints[thigh], &joints[shin], &joints[self.bone], geo.add(ankle, up), body, false, 1);
        if (weight < 1) {
            // Ease in from the leg in one piece, joint by joint. Both have
            // the same thigh, so the knee swings on an arc.
            const w: f32 = @floatCast(weight * weight * (3 - 2 * weight));
            const top = joints[thigh].position;
            const from = math.rotate(conjugate(resting[0].rotation), geo.sub(resting[1].position, top));
            const to = math.rotate(conjugate(joints[thigh].rotation), geo.sub(joints[shin].position, top));
            joints[thigh].rotation = math.slerp(resting[0].rotation, joints[thigh].rotation, w);
            joints[shin].position = geo.add(top, math.rotate(joints[thigh].rotation, geo.add(from, geo.mul(geo.sub(to, from), w))));
            joints[shin].rotation = math.slerp(resting[1].rotation, joints[shin].rotation, w);
            joints[self.bone].position = joints[shin].point(geo.mul(self.down, longer));
            // Halfway, the hock would come too near the foot. Move it out
            // to its own length and let the knee follow.
            const near = geo.sub(joints[self.bone].position, ankle);
            const full = std.math.lerp(math.length(rigid), length, w);
            math.reach(&joints[thigh], &joints[shin], &joints[self.bone], geo.add(ankle, geo.mul(geo.unit(near), full)));
        }
        const hock = &joints[self.bone];
        hock.rotation = math.mul(math.fromTo(math.rotate(hock.rotation, geo.mul(self.up, -1)), geo.sub(ankle, hock.position)), hock.rotation);
    }
};

fn conjugate(q: Quat) Quat {
    return .{ -q[0], -q[1], -q[2], q[3] };
}

/// How far the toes extend ahead of the foot's joint, `at`.
pub fn toesOf(foot: u16, at: Vec, vertices: []const data.Vertex) f32 {
    var most: f32 = 0;
    for (vertices) |v| for (v.joints, v.weights) |id, w| {
        if (id == foot and w > 0.5) most = @max(most, v.position[2] - at[2]);
    };
    return most;
}

/// The lesser of the two, rounded off where they meet.
fn soften(x: f64, most: f64) f64 {
    const width = 0.15;
    const k = std.math.clamp(0.5 + (x - most) / (2 * width), 0, 1);
    return std.math.lerp(x, most, k) - width * k * (1 - k);
}

fn pitchOf(v: Vec) f64 {
    return std.math.atan2(@as(f64, v[2]), @as(f64, v[1]));
}
