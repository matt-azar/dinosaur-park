//! The same owner skeleton and clips serve the park and reserve outfits.
//! Animation lives in the viewer. Units are metres, with +Y up and +Z ahead.
const std = @import("std");
const park = @import("park");
const Owner = @import("../../game/player/owner.zig").State;
const data = @import("../../core/assets/model_data.zig");
const geo = @import("../rendering/mesh.zig");
const motion = @import("dino_math.zig");
const Joint = motion.Joint;
const Vec = data.Vec;
const zero: Vec = @splat(0);
const up: Vec = .{ 0, 1, 0 };
const lerp = std.math.lerp;
const joints = data.max_bones;

// Clips used by OwnerBody. Each stepping clip starts at a different point
// in the stride, so align heel strikes before blending them.
const Loop = enum { idle, walk, jog, sprint, crouch_idle, crouch_walk, prone, crawl, tread, swim, sit, rifle, chop };
const Names = enum { pelvis, spine_01, spine_02, spine_03, neck_01, Head, hand_l, hand_r, index_01_r, middle_01_r, pinky_01_r, foot_l, foot_r };

fn smooth(lo: f64, hi: f64, v: f64) f64 {
    const t = std.math.clamp((v - lo) / (hi - lo), 0, 1);
    return t * t * (3 - 2 * t);
}

fn approach(from: f64, to: f64, step: f64) f64 {
    return from + std.math.clamp(to - from, -step, step);
}

fn mix(a: Vec, b: Vec, k: f64) Vec {
    return geo.add(a, geo.mul(geo.sub(b, a), @floatCast(k)));
}

pub const State = struct {
    last: ?f64 = null,
    stride: f64 = 0,
    crouch: f64 = 0,
    prone: f64 = 0,
    swim: f64 = 0,
    moving: f64 = 0,
    air: f64 = 0,
    heading: f32 = 0,
    glance: f64 = 0,
    foot: [2]f32 = @splat(0),

    fn advance(self: *State, p: *const Owner, yaw: f32, now: f64, task: Action) f64 {
        const elapsed = now - (self.last orelse -2);
        const reset = self.last == null or elapsed < 0 or elapsed > 1;
        if (reset) self.* = .{ .heading = yaw };
        self.last = now;
        const dt = if (reset) 1 else elapsed;
        self.crouch = approach(self.crouch, if (p.stance == .crouch) 1 else 0, dt * 4);
        self.prone = approach(self.prone, if (p.stance == .prone) 1 else 0, dt * 2.2);
        self.swim = approach(self.swim, if (p.swimming) 1 else 0, dt * 2.5);
        self.moving = approach(self.moving, smooth(0.06, 0.45, p.speed), dt * 5);
        self.air = if (p.jump > 0.03) @min(1, self.air + dt * 9) else @max(0, self.air - dt * 6);

        // The simulation's yaw belongs to the camera. Leave the body facing
        // the direction of the last step as the player looks around.
        const input = p.input;
        if (task.aim > 0.05 or p.vehicle != null or p.mode == .map) {
            self.heading = yaw;
        } else if (p.speed > 0.01) {
            const turn = if (input.forward == 0 and input.side == 0) 0 else std.math.atan2(-input.side, input.forward);
            self.heading = yaw + @as(f32, @floatCast(turn));
        }
        const look = park.map.wrapPi(yaw - self.heading);
        const target = if (@abs(look) > 2.2 or task.aim > 0.2 or task.chop != null) 0 else std.math.clamp(look, -1.1, 1.1) * (1 - self.moving * 0.6) * (1 - self.prone * 0.5);
        self.glance = lerp(self.glance, target, 1 - @exp(-dt * 4));
        return if (reset) 0 else dt;
    }
};

pub const Action = struct {
    aim: f64 = 0,
    recoil: f64 = 0,
    chop: ?f64 = null,
};

pub const Attachment = struct { at: Vec, forward: Vec, top: Vec };
pub const Equipment = struct { back: Attachment, held: Attachment, axe: Attachment, fist: Vec, facing: Vec };

fn inversePoint(j: Joint, p: Vec) Vec {
    const q = j.rotation;
    const inv = Joint{ .position = zero, .rotation = .{ -q[0], -q[1], -q[2], q[3] } };
    return inv.point(geo.mul(geo.sub(p, j.position), 1 / j.scale));
}

pub const Rig = struct {
    bones: []const data.Bone,
    clips: std.EnumArray(Loop, *const data.Clip) = undefined,
    index: std.EnumArray(Names, u16) = undefined,
    upper: [joints]bool = @splat(false),
    sling_butt: Vec = undefined,
    sling_top: Vec = undefined,
    sling_out: Vec = undefined,
    prone_lift: f32 = 0,
    prone_bend: f64 = 0,
    /// A crowd body's hip height over the owner's (`fitted`): clip
    /// translations and stride lengths follow it.
    lift: f32 = 1,
    hand_scale: f32 = 0.9,

    pub fn init(model: *const data.Model) !Rig {
        var r = Rig{ .bones = model.bones };
        inline for (comptime std.enums.values(Names)) |name| {
            for (model.bones, 0..) |b, i| {
                if (std.mem.eql(u8, b.name, @tagName(name))) {
                    r.index.set(name, @intCast(i));
                    break;
                }
            } else return error.InvalidOwnerSkeleton;
        }
        inline for (comptime std.enums.values(Loop)) |name| {
            for (model.clips) |*clip| {
                if (!std.mem.eql(u8, clip.name, comptime @tagName(name) ++ "_loop")) continue;
                const times = clip.channels[0].times;
                if (times.len < 2 or times[0] != 0 or times[times.len - 1] != clip.duration) return error.InvalidOwnerClip;
                for (clip.channels) |track| {
                    if (track.path == .scale or !std.mem.eql(f32, times, track.times)) return error.InvalidOwnerClip;
                }
                r.clips.set(name, clip);
                break;
            } else return error.MissingOwnerClip;
        }
        for (r.bones, 0..) |b, i| {
            for (b.scale) |scale| if (@abs(scale - 1) > 0.00001) return error.InvalidOwnerSkeleton;
            r.upper[i] = i == r.index.get(.spine_01) or (b.parent != null and r.upper[b.parent.?]);
        }
        for ([_]Names{ .foot_l, .foot_r }) |name| {
            const shin = r.bones[r.index.get(name)].parent orelse return error.InvalidOwnerSkeleton;
            if (r.bones[shin].parent == null) return error.InvalidOwnerSkeleton;
        }

        // Sling attachment points are specified on the first idle frame.
        // Record each in the local space of the joint it follows.
        var storage: [joints]Joint = undefined;
        const pose = storage[0..r.bones.len];
        r.rest(pose);
        r.layer(pose, .idle, 0, 1, 1);
        r.compose(pose, 0, 0, 0);
        const chest = pose[r.index.get(.spine_03)];
        r.sling_butt = inversePoint(pose[r.index.get(.pelvis)], .{ -0.16, 0.86, -0.18 });
        r.sling_top = inversePoint(chest, .{ 0.12, 1.42, -0.20 });
        r.sling_out = inversePoint(chest, geo.add(chest.position, .{ 0, 0, -1 }));
        r.fitProne(model.vertices, pose);
        return r;
    }

    /// The owner's clips on another body with the same joints
    /// (tools/people/crowd.py): its own rest lengths and bind pose, hands
    /// at full size, translations scaled by its hip height.
    pub fn fitted(shared: *const Rig, model: *const data.Model) !Rig {
        if (model.bones.len != shared.bones.len) return error.InvalidOwnerSkeleton;
        for (model.bones, shared.bones) |b, o| {
            if (!std.mem.eql(u8, b.name, o.name) or !std.meta.eql(b.parent, o.parent)) return error.InvalidOwnerSkeleton;
        }
        var r = shared.*;
        r.bones = model.bones;
        r.hand_scale = 1;
        const pelvis = r.index.get(.pelvis);
        const own = @sqrt(geo.dot(model.bones[pelvis].translation, model.bones[pelvis].translation));
        const owner = @sqrt(geo.dot(shared.bones[pelvis].translation, shared.bones[pelvis].translation));
        if (!(own > 0.1 and owner > 0.1)) return error.InvalidOwnerSkeleton;
        r.lift = own / owner;
        return r;
    }

    // The two outfits have different boots. The shared crawl clip points
    // the toes down through the ground. Measure each outfit once, then
    // bend the lower legs just enough to bring the toes up to the floor.
    fn fitProne(self: *Rig, vertices: []const data.Vertex, pose: []Joint) void {
        self.rest(pose);
        self.layer(pose, .prone, 0, 1, 1);
        self.compose(pose, 0, 0, 0);
        var skin: [joints]data.Mat4 = undefined;
        var shoe: [joints]bool = @splat(false);
        for (pose, self.bones, 0..) |j, b, i| {
            skin[i] = j.skin(b.inverse_bind);
            shoe[i] = i == self.index.get(.foot_l) or i == self.index.get(.foot_r) or (b.parent != null and shoe[b.parent.?]);
        }
        var toe = zero;
        for (vertices) |v| {
            var pos = zero;
            var boot: f32 = 0;
            for (v.joints, v.weights) |i, w| {
                if (w == 0) continue;
                if (shoe[i]) boot += w;
                pos = geo.add(pos, geo.mul(@import("../rendering/bounds.zig").point(skin[i], v.position), w));
            }
            if (boot < 0.5) {
                self.prone_lift = @max(self.prone_lift, -pos[1]);
            } else if (pos[1] < toe[1]) toe = pos;
        }
        const knee = pose[self.bones[self.index.get(.foot_l)].parent.?].position;
        const behind = knee[2] - toe[2];
        if (behind > 0 and -toe[1] > self.prone_lift) {
            self.prone_bend = std.math.atan2(-toe[1] - self.prone_lift, behind);
        }
    }

    fn rest(self: *const Rig, pose: []Joint) void {
        for (self.bones, pose) |b, *joint| joint.* = .{ .position = b.translation, .rotation = b.rotation };
        pose[self.index.get(.hand_l)].scale = self.hand_scale;
        pose[self.index.get(.hand_r)].scale = self.hand_scale;
    }

    fn layer(self: *const Rig, pose: []Joint, key: Loop, cycle: f64, low: f64, high: f64) void {
        if (@max(low, high) <= 0.001) return;
        const clip = self.clips.get(key);
        const frame = motion.Frame.at(clip, @mod(cycle, 1));
        for (clip.channels) |channel| {
            const weight = if (self.upper[channel.bone]) high else low;
            if (weight <= 0.001) continue;
            const joint = &pose[channel.bone];
            const a = channel.values[frame.index];
            const b = channel.values[frame.index + 1];
            if (channel.path == .rotation) {
                joint.rotation = motion.slerp(joint.rotation, motion.slerp(a, b, frame.weight), weight);
            } else {
                joint.position = mix(joint.position, geo.mul(mix(a[0..3].*, b[0..3].*, frame.weight), self.lift), weight);
            }
        }
    }

    fn phase(self: *const Rig, name: Loop, seconds: f64) f64 {
        return seconds / self.clips.get(name).duration;
    }

    fn animate(self: *const Rig, pose: []Joint, s: *State, speed: f64, now: f64, dt: f64, task: Action) void {
        const jog = std.math.clamp((speed - 1.75) / (3.01 - 1.75), 0, 1);
        const sprint = std.math.clamp((speed - 3.01) / (4.42 - 3.01), 0, 1);
        var stride = lerp(0.92 * @as(f64, self.clips.get(.walk).duration), 3.01 * @as(f64, self.clips.get(.jog).duration), jog);
        stride = lerp(stride, 4.42 * @as(f64, self.clips.get(.sprint).duration), sprint);
        stride = lerp(stride, 0.70 * @as(f64, self.clips.get(.crouch_walk).duration), s.crouch);
        stride = lerp(stride, 0.40 * @as(f64, self.clips.get(.crawl).duration), s.prone);
        stride = lerp(stride, 0.62 * @as(f64, self.clips.get(.swim).duration), s.swim);
        s.stride = @mod(s.stride + dt * speed / stride, 1);
        if (s.moving < 1) {
            self.layer(pose, .idle, self.phase(.idle, now), 1, 1);
            self.layer(pose, .crouch_idle, self.phase(.crouch_idle, now), s.crouch, s.crouch);
            self.layer(pose, .prone, 0, s.prone, s.prone);
            self.layer(pose, .tread, self.phase(.tread, now), s.swim, s.swim);
        }
        if (s.moving > 0) {
            var walking: [joints]Joint = undefined;
            const step = if (s.moving == 1) pose else walking[0..pose.len];
            if (s.moving < 1) self.rest(step);
            if (sprint == 0) self.layer(step, .walk, s.stride, 1, 1);
            self.layer(step, .jog, s.stride + 0.95, jog, jog);
            self.layer(step, .sprint, s.stride + 0.85, sprint, sprint);
            self.layer(step, .crouch_walk, s.stride, s.crouch, s.crouch);
            self.layer(step, .crawl, s.stride + 0.25, s.prone, s.prone);
            self.layer(step, .swim, s.stride + 0.85, s.swim, s.swim);
            if (s.moving < 1) for (pose, step) |*dst, src| {
                dst.rotation = motion.slerp(dst.rotation, src.rotation, s.moving);
                dst.position = mix(dst.position, src.position, s.moving);
            };
        }
        self.layer(pose, .crouch_idle, self.phase(.crouch_idle, now), s.air * 0.45, 0);
        self.layer(pose, .rifle, self.phase(.rifle, now), 0, task.aim * (1 - s.prone) * (1 - s.swim));
        if (task.chop) |t| {
            const weight = smooth(0, 0.12, t) * (1 - smooth(0.5, 0.72, t));
            self.layer(pose, .chop, self.phase(.chop, 0.717 + t), weight * (1 - s.moving), weight);
        }
    }

    fn compose(self: *const Rig, pose: []Joint, glance: f64, pitch: f64, prone: f64) void {
        for (self.bones, pose, 0..) |b, *joint, i| {
            if (b.parent) |p| joint.* = pose[p].child(joint.*);
            if (prone != 0 and (i == self.bones[self.index.get(.foot_l)].parent.? or i == self.bones[self.index.get(.foot_r)].parent.?)) {
                joint.turn(joint.position, motion.pitch(prone * self.prone_bend));
            }
            if (pitch != 0 and (i == self.index.get(.spine_01) or i == self.index.get(.spine_02) or i == self.index.get(.spine_03))) {
                joint.turn(joint.position, motion.pitch(-pitch / 3));
            }
            if (glance != 0 and (i == self.index.get(.neck_01) or i == self.index.get(.Head))) {
                const amount: f64 = if (i == self.index.get(.neck_01)) 0.4 else 0.6;
                joint.turn(joint.position, motion.euler(.{ 0, glance * amount, 0 }, 0));
            }
        }
    }

    // Crop a bridge drop or a cliff at 45 degrees. Sampling either side of
    // the body smooths changes of slope as it crosses a terrain triangle.
    fn normalAt(map: *const park.map.Map, base: Vec, heading: f32, radius: f32) Vec {
        const x = base[0];
        const z = base[2];
        const dx: f32 = @floatCast(map.groundY(x + radius, z) - map.groundY(x - radius, z));
        const dz: f32 = @floatCast(map.groundY(x, z + radius) - map.groundY(x, z - radius));
        return geo.local(zero, -heading, .{ -dx, @max(2 * radius, @sqrt(dx * dx + dz * dz)), -dz });
    }

    fn ground(self: *const Rig, pose: []Joint, s: *State, map: *const park.map.Map, base: Vec, dt: f64) void {
        // A crawl rests on the entire body. Tilt the composed skeleton as a
        // unit, including both hands and any attached tool. Ankle correction
        // alone would still bury the legs downhill or the chest uphill.
        if (s.prone > 0) {
            const tilt = motion.fromTo(up, normalAt(map, base, s.heading, 0.78));
            const q = motion.slerp(motion.identity, tilt, s.prone * (1 - s.swim) * (1 - s.air));
            for (pose) |*joint| joint.turn(zero, q);
            if (s.prone == 1) {
                s.foot = @splat(0);
                return;
            }
        }
        const weight: f32 = @floatCast((1 - s.prone) * (1 - s.swim) * (1 - s.air));
        const ankles = [_]u16{ self.index.get(.foot_l), self.index.get(.foot_r) };
        const ease: f32 = @floatCast(1 - @exp(-18 * dt));
        for (ankles, &s.foot) |i, *offset| {
            const at = geo.local(base, s.heading, pose[i].position);
            const height: f32 = @floatCast(map.groundY(at[0], at[2]) - base[1]);
            offset.* = lerp(offset.*, std.math.clamp(height, -0.42, 0.42) * weight, ease);
        }
        if (@max(@abs(s.foot[0]), @abs(s.foot[1])) < 0.005) return;

        const hips = @min(0, s.foot[0], s.foot[1]);
        for (pose) |*j| j.position[1] += hips;
        const normal = normalAt(map, base, s.heading, 0.4);
        const tilt = motion.slerp(motion.identity, motion.fromTo(up, normal), 0.7 * weight);
        for (ankles, s.foot) |i, offset| {
            const shin = self.bones[i].parent.?;
            const thigh = self.bones[shin].parent.?;
            const old = pose[i].position;
            motion.reach(&pose[thigh], &pose[shin], &pose[i], geo.add(old, .{ 0, offset - hips, 0 }));
            pose[i].rotation = motion.mul(tilt, pose[i].rotation);
            // Keep the ball and toes attached to the repositioned ankle.
            var follows: [joints]bool = @splat(false);
            follows[i] = true;
            for (i + 1..pose.len) |j| {
                if (!follows[self.bones[j].parent.?]) continue;
                follows[j] = true;
                pose[j].turn(old, tilt);
                pose[j].position = geo.add(pose[j].position, geo.sub(pose[i].position, old));
            }
        }
    }

    fn equipment(self: *const Rig, pose: []const Joint, base: Vec, yaw: f32) Equipment {
        const chest = pose[self.index.get(.spine_03)];
        const butt = pose[self.index.get(.pelvis)].point(self.sling_butt);
        const hand = pose[self.index.get(.hand_r)];
        const left = pose[self.index.get(.hand_l)].position;
        const barrel = geo.unit(geo.sub(left, hand.position));
        const top = geo.unit(geo.sub(up, geo.mul(barrel, geo.dot(up, barrel))));
        const handle = geo.unit(geo.sub(pose[self.index.get(.index_01_r)].position, pose[self.index.get(.pinky_01_r)].position));
        const knuckles = geo.sub(hand.point(up), hand.position);
        const edge = geo.unit(geo.sub(knuckles, geo.mul(handle, geo.dot(handle, knuckles))));
        const fist = mix(hand.position, pose[self.index.get(.middle_01_r)].position, 0.5);
        return .{
            .back = .{
                .at = geo.local(base, yaw, butt),
                .forward = geo.local(zero, yaw, geo.unit(geo.sub(chest.point(self.sling_top), butt))),
                .top = geo.local(zero, yaw, geo.unit(geo.sub(chest.point(self.sling_out), chest.position))),
            },
            .held = .{
                .at = geo.local(base, yaw, geo.add(geo.sub(hand.position, geo.mul(barrel, 0.24)), geo.mul(top, 0.05))),
                .forward = geo.local(zero, yaw, barrel),
                .top = geo.local(zero, yaw, top),
            },
            .axe = .{
                .at = geo.local(base, yaw, geo.sub(fist, geo.mul(handle, 0.12))),
                .forward = geo.local(zero, yaw, edge),
                .top = geo.local(zero, yaw, handle),
            },
            .fist = geo.local(base, yaw, fist),
            .facing = geo.local(zero, yaw, .{ 0, 0, 1 }),
        };
    }

    pub fn sample(self: *const Rig, state: *State, p: *const Owner, base: Vec, yaw: f32, now: f64, task: Action, map: ?*const park.map.Map, out: []data.Mat4) Equipment {
        var storage: [joints]Joint = undefined;
        const pose = storage[0..self.bones.len];
        const dt = state.advance(p, yaw, now, task);
        self.rest(pose);
        if (p.vehicle != null or p.mode == .sitting) {
            self.layer(pose, .sit, self.phase(.sit, now), 1, 1);
            self.compose(pose, 0, 0, 0);
            // owner_ride.driver subtracts the 49 cm seat height from the
            // cushion. The animated pelvis sits 13 cm above the cushion.
            const shift = geo.sub(.{ 0, 0.49 + 0.13, 0 }, pose[self.index.get(.pelvis)].position);
            for (pose) |*j| j.position = geo.add(j.position, shift);
        } else {
            self.animate(pose, state, p.speed, now, dt, task);
            const pitch = std.math.clamp(p.pitch, -0.9, 0.9) * task.aim * (1 - 0.5 * state.prone) + task.recoil;
            self.compose(pose, state.glance, pitch, state.prone);
            // The simulation keeps the origin 1.12 m underwater. The swimming
            // clips play 28 cm below the surface with 24 cm body lift.
            for (pose) |*j| j.position[1] += @floatCast((1.12 - 0.28 + 0.24) * state.swim + self.prone_lift * state.prone);
            if (map) |terrain| self.ground(pose, state, terrain, base, dt) else state.foot = @splat(0);
        }
        for (pose, self.bones, out) |j, bone, *matrix| matrix.* = j.skin(bone.inverse_bind);
        return self.equipment(pose, base, state.heading);
    }
};
