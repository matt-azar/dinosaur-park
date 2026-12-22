//! Extra articulation for living animals. Work on a copy of the pose
//! before the fence and terrain passes. The gait clocks, action targets,
//! clip phase and contacts still belong to the shared pose and rig.
const std = @import("std");
const pose = @import("park").pose;
const dino = @import("dino_rig.zig");

const Style = struct {
    // Excursions at a walk in fractions of hip height and radians.
    rise: f64,
    transfer: f64,
    twist: f64,
    nod: f64,
    tail: f64,
};

const styles = std.StaticStringMap(Style).initComptime(.{
    .{ "ankylosaur", Style{ .rise = 0.011, .transfer = 0.043, .twist = 0.037, .nod = 0.015, .tail = 0.54 } },
    .{ "ceratopsian", Style{ .rise = 0.014, .transfer = 0.038, .twist = 0.036, .nod = 0.026, .tail = 0.72 } },
    .{ "crocodilian", Style{ .rise = 0.010, .transfer = 0.039, .twist = 0.032, .nod = 0.010, .tail = 1.30 } },
    .{ "hadrosaur", Style{ .rise = 0.016, .transfer = 0.037, .twist = 0.040, .nod = 0.027, .tail = 0.91 } },
    .{ "pterosaur", Style{ .rise = 0.020, .transfer = 0.030, .twist = 0.030, .nod = 0.037, .tail = 0.44 } },
    .{ "raptor", Style{ .rise = 0.025, .transfer = 0.031, .twist = 0.069, .nod = 0.029, .tail = 0.90 } },
    .{ "sauropod", Style{ .rise = 0.010, .transfer = 0.036, .twist = 0.021, .nod = 0.014, .tail = 0.73 } },
    .{ "spinosaur", Style{ .rise = 0.018, .transfer = 0.041, .twist = 0.050, .nod = 0.023, .tail = 1.13 } },
    .{ "stegosaur", Style{ .rise = 0.012, .transfer = 0.045, .twist = 0.034, .nod = 0.019, .tail = 0.75 } },
    .{ "theropod", Style{ .rise = 0.022, .transfer = 0.036, .twist = 0.060, .nod = 0.024, .tail = 1.00 } },
    .{ "thescelosaur", Style{ .rise = 0.026, .transfer = 0.033, .twist = 0.065, .nod = 0.035, .tail = 1.09 } },
    .{ "tyrannosaur", Style{ .rise = 0.019, .transfer = 0.045, .twist = 0.052, .nod = 0.021, .tail = 0.84 } },
});

/// Drive the tail and paddles from simulation time. A camera cut, a
/// skipped distant frame or a reloaded park never restarts the stroke.
/// Depth, sink and lateral motion are fractions of hip height.
pub const Swim = struct {
    weight: f64 = 0,
    phase: f64 = 0,
    drive: f64 = 0,
    sink: f64 = 0,
    sway: f64 = 0,
    yaw: f64 = 0,
    roll: f64 = 0,
    pitch: f64 = 0,
    tail: [4]f64 = @splat(0),

    fn ease(lo: f64, hi: f64, x: f64) f64 {
        const k = std.math.clamp((x - lo) / (hi - lo), 0, 1);
        return k * k * (3 - 2 * k);
    }

    pub fn init(depth: f64, speed: f64, seconds: f64, number: f64, biped: bool, aquatic: bool) Swim {
        // The two river hunters can settle low and push off the bottom.
        // A stranded land animal keeps walking until the water is deep.
        const weight = if (aquatic) ease(0.06, 0.52, depth) else ease(0.44, 0.78, depth);
        if (weight == 0) return .{};
        const drive = ease(0, 2.1, @abs(speed));
        const rate: f64 = if (biped) 3.35 else 2.95;
        const phase = seconds * rate + number * 2.4;
        const strength = if (aquatic) 0.23 + 0.77 * drive else 0.12 + 0.25 * drive;
        const yaw = (if (biped) @as(f64, 0.093) else 0.12) * strength * @sin(phase + 0.86);
        // Set the direction of each segment, then convert to joint angles.
        // This keeps the tip from winding up as the wave grows toward it.
        var tail: [4]f64 = undefined;
        var parent = yaw;
        for (&tail, 0..) |*joint, k| {
            const n: f64 = @floatFromInt(k);
            const angle = strength * (0.26 + 0.19 * n) * @sin(phase - n * 0.88);
            joint.* = angle - parent;
            parent = angle;
        }
        const waterline = if (biped) depth else 0.94 * depth;
        const lower = if (aquatic) std.math.clamp(1 - waterline, 0, 0.39) else 0.08;
        const trim: f64 = if (!aquatic) -0.032 else if (biped) 0.05 else -0.028;
        return .{
            .weight = weight,
            .phase = phase,
            .drive = drive,
            .sink = lower - 0.016 * @sin(2 * phase - 0.4) * strength - 0.012 * @sin(phase * 0.47),
            .sway = -0.075 * strength * @sin(phase + 0.32),
            .yaw = yaw,
            .roll = 0.058 * strength * @cos(phase + 0.5),
            .pitch = trim + 0.012 * strength * @cos(2 * phase),
            .tail = tail,
        };
    }

    // Leave the steering, bite and fishing targets active while bracing
    // the neck against the hips. Bring the sail low over the water and
    // level out the distal tail that normally hangs down toward the ground.
    pub fn apply(self: Swim, rig: *const dino.Rig, clock: *const pose.State, p: *pose.Pose, weights: [2]f32) void {
        const k = self.weight;
        const biped = rig.legs.len == 2;
        const aquatic = rig.profile.aquatic;
        p.striding *= 1 - k;
        p.body_y = std.math.lerp(p.body_y, -rig.hip * self.sink, k);
        p.sway = std.math.lerp(p.sway, rig.hip * self.sway, k);
        p.body[0] = std.math.lerp(p.body[0], self.pitch, k);
        p.body[1] = std.math.lerp(p.body[1], self.yaw, k);
        p.body[2] = std.math.lerp(p.body[2], self.roll + 0.45 * clock.bank, k);
        p.body_pitch = p.body[0];
        const reach = if (biped and aquatic) std.math.clamp(1 - clock.head_pitch * 2, 0, 1) else 0;
        p.neck1[0] = std.math.lerp(p.neck1[0], clock.head_pitch * 0.45 + reach * 0.23, k);
        p.neck2[0] = std.math.lerp(p.neck2[0], clock.head_pitch * 0.35 + reach * 0.08, k);
        p.head[0] = std.math.lerp(p.head[0], clock.head_pitch * 0.2 - reach * 0.18, k);
        p.neck1[1] = std.math.lerp(p.neck1[1], clock.neck_yaw * 0.4 - self.yaw * 0.72, k);
        p.neck2[1] = std.math.lerp(p.neck2[1], clock.neck_yaw * 0.35 - self.yaw * 0.28, k);
        p.head[2] = std.math.lerp(p.head[2], -p.body[2] * 0.87, k);
        p.neck_at = p.body[1] + p.neck1[1] + p.neck2[1] * weights[0] + p.head[1] * weights[1];
        p.tail_at = p.body[1];
        const lift: [4]f64 = if (!aquatic) @splat(0) else if (biped) .{ 0.042, 0.09, 0.07, 0.12 } else .{ 0.06, 0.06, 0.05, 0.03 };
        for (&p.tail, self.tail, lift, 0..) |*bone, yaw, pitch, i| {
            bone[0] = std.math.lerp(bone[0], pitch, k);
            bone[1] = std.math.lerp(bone[1], yaw, k);
            p.tail_at += bone[1] * (p.tail.len - @as(f64, @floatFromInt(i))) / p.tail.len;
        }
    }
};

pub fn articulate(rig: *const dino.Rig, clock: *const pose.State, p: *pose.Pose, factor: f64, weights: [2]f32) void {
    const style = styles.get(rig.profile.name) orelse return;
    const biped = rig.legs.len == 2;
    const phase = clock.phase;
    const swing = @sin(phase);
    const drive = @cos(phase);
    const speed = @min(2, @abs(factor));
    const pace = @min(1.5, speed);
    const step = p.awake * p.striding;
    const run = std.math.clamp(@abs(clock.pace) - 1, 0, 1);
    const idle = p.awake * (1 - p.striding);
    const rest = @sin(p.time * 0.63 + 0.65 * @sin(p.time * 0.31)) * idle;

    // Compress just after impact, then lift through the passing foot.
    // Replace only the kernel's sharp |sin| bounce. Keep its limp, sleep
    // and breathing layers. The loading delay reverses with travel.
    const delay = 0.70 * (1 - 2 * clock.backing);
    const load = @cos(2 * phase - delay);
    const lift = -(load + 0.30) * style.rise * (1 + 0.62 * run) * step;
    const bounce = (@abs(swing) - 0.6) * 0.07 * speed / 2.6;
    p.body_y += rig.hip * (lift - bounce);

    // The leading hip follows the reaching foot. The center of mass
    // passes over that side next, then the shoulder and head catch up.
    // On four legs the front foot of a side takes the load a quarter cycle
    // after the hind one, so the weight crosses later, between the two.
    const support = (if (biped) swing * 0.97 - drive * 0.24 else swing * 0.5 - drive * 0.87) * step;
    const lateral = style.transfer * support * (1 - 0.27 * run);
    const sway = swing * rig.profile.gait[2] * (pace + 0.35 * clock.backing);
    p.sway += rig.hip * (lateral - sway + 0.012 * rest);
    const twist = if (biped) -drive else -(swing + drive) * 0.71;
    const weight = (if (biped) @as(f64, 0.037) else 0.031) * support;
    const lead = -clock.neck_lag_y * p.awake;
    const yaw = style.twist * twist * step - p.body[1] + lead * 0.24;
    const roll = weight - swing * 0.04 * pace - lead * 0.22 * idle;
    const pitch = (if (biped) @as(f64, -0.010) else -0.011) * load * step + 0.23 * clock.neck_lag_x;
    p.body[0] += pitch;
    p.body_pitch = p.body[0];
    p.body[1] += yaw;
    p.body[2] += roll;
    p.arm_stride -= 0.053 * drive * step;

    // The neck looks into the bend first. Counter-rotate the skull to
    // keep the gaze steady through alternating shoulders and hip roll.
    const scan = 0.052 * rest * std.math.clamp(1 - 2 * @abs(clock.head_pitch), 0, 1);
    const nod = style.nod * (@sin(2 * phase - delay) * step + 0.5 * rest);
    p.neck1[0] += nod - 0.6 * pitch;
    p.neck2[0] -= 0.42 * nod + 0.4 * pitch;
    p.head[0] -= 0.50 * nod;
    p.neck1[1] += 0.75 * lead - 0.6 * yaw + scan;
    p.neck2[1] += 0.40 * lead - 0.4 * yaw - 0.35 * scan;
    p.head[1] -= 0.20 * lead;
    p.head[2] -= 0.65 * roll;
    p.neck_at = p.body[1] + p.neck1[1] + p.neck2[1] * weights[0] + p.head[1] * weights[1];

    // A turn propagates down the tail, with progressively more freedom
    // at the tip. The root absorbs the change in the pelvis's heading.
    p.tail_at = p.body[1];
    for (&p.tail, 0..) |*bone, i| {
        const k: f64 = @floatFromInt(i);
        const lag = 0.46 * k;
        const wave = 0.025 * @sin(phase - lag) * step;
        const trail = clock.tail_lag_y * (0.12 + 0.18 * k);
        const balance = if (i == 0) yaw * 0.75 else 0;
        bone[1] += style.tail * (wave + trail) - balance;
        bone[0] += style.tail * (0.009 * @sin(2 * phase - lag) * step + 0.005 * rest);
        p.tail_at += bone[1] * (p.tail.len - k) / p.tail.len;
    }
}
