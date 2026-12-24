//! Drawing only. Advance a live DinoModel's clocks and work out one pose.
//! The script supplies the glance and hunt stage and limits neck_at/tail_at
//! against the fences. pose_rig.zig writes the result to the skeleton.
const std = @import("std");
const pi: f64 = std.math.pi;
const tau = 2.0 * pi;

// Keep the order of DinoModel's packed rows. Scalar inputs use f64.
// Round lag and hunt targets at the same steps as the reference poses.
pub const State = extern struct {
    time: f64 = 0,
    phase: f64 = 0,
    stride: f64 = 0,
    backing: f64 = 0,
    crouch: f64 = 0,
    lean: f64 = 0,
    flinch: f64 = 0,
    bank: f64 = 0,
    roar: f64 = 0,
    contact: f64 = 0,
    /// 1 when the call is to the whole herd: the head comes up and the
    /// mouth opens for all of it. A greeting is a small nod, at 0.
    bellow: f64 = 0,
    curl: f64 = 0,
    head_pitch: f64 = 0,
    jaw_open: f64 = 0,
    head_yaw: f64 = 0,
    neck_yaw: f64 = 0,
    tilt: f64 = 0,
    pace: f64 = 0,
    neck_lag_x: f64 = 0,
    neck_lag_y: f64 = 0,
    tail_lag_x: f64 = 0,
    tail_lag_y: f64 = 0,
    lie: f64 = 0, // how far through lying down it is, 0 standing
    creep: f64 = 0,
    wary: f64 = 0,
};

/// Seconds an animal this tall at the hip takes to lie down, or to stand.
/// One already on the move is hurried to its feet.
pub fn settle_s(hip_m: f64, down: bool, moving: bool) f64 {
    const h = @sqrt(@max(hip_m, 0));
    if (down) return clamp(1.7 * h, 1.1, 2.9);
    return clamp(h, 0.8, 1.8) * @as(f64, if (moving) 0.4 else 1);
}

pub const Input = extern struct {
    dt: f64,
    speed_factor: f64,
    grazing: f64,
    look_yaw: f64,
    sleeping: f64,
    attention: f64,
    look_pitch: f64,
    floor_valid: f64,
    turn_rate: f64,
    limp: f64,
    size: f64,
    walk_cadence: f64,
    flinch_k: f64,
    flinch_side: f64,
    glance_x: f64,
    glance_y: f64,
    hunt: f64,
    hunt_s: f64,
    biped: f64,
    hip: f64,
    gait_x: f64,
    /// How much longer the run clip's stride is than the walk's.
    run_stride: f64 = 2.4,
    gait_z: f64,
    graze_pitch: f64,
    style_x: f64,
    style_y: f64,
    style_z: f64,
    style_w: f64,
    grip: f64,
    neck_w_y: f64,
    neck_w_z: f64,
    drop: f64, // how far the body sinks to lie down, as `hip`
    lie_pitch: f64, // the sleeping head's pitch
    kneel: f64, // how far the chest dips on the way down and up, radians
    /// 0 to 1: how low this hunter carries itself on a stalk.
    creep: f64 = 0,
    /// Prey with its head up, sure that something is out there.
    wary: f64 = 0,
    /// Where a bite closes: 1 at the ground, 0 level with the head.
    bite_low: f64 = 1,
};

/// How far a full creep lowers the body, in hip heights. The feet stay on
/// the ground (`dino_rig` puts them back), so the legs fold instead.
pub const creep_drop = 0.17;

pub const Pose = struct {
    cycle: f64,
    running: f64,
    striding: f64,
    crouch: f64,
    body_pitch: f64,
    time: f64,
    breathe: f64,
    sway: f64,
    body_y: f64,
    jaw_open: f64,
    neck_at: f64,
    tail_at: f64,
    body: [3]f64,
    neck1: [3]f64,
    neck2: [3]f64,
    head: [3]f64,
    tail: [4][3]f64,
    arm_stride: f64,
    arm_idle: f64,
    awake: f64,

    pub fn arm(self: *const Pose, index: usize, side: f64) f64 {
        const k: f64 = @floatFromInt(index);
        return (self.arm_stride * side + @sin(self.arm_idle + k) * 0.03) * self.awake + 0.25 * self.crouch;
    }
};

// DinoModel.Attention and DinoModel.Hunt, in script order.
const Attention = enum(u8) { neutral, watch, investigate, browse, swim, sniff };
const Hunt = enum(u8) { none, stalk, rush, bite, kill, feed };

fn clamp(x: f64, lo: f64, hi: f64) f64 {
    return @max(lo, @min(hi, x));
}

fn smoothstep(lo: f64, hi: f64, x: f64) f64 {
    const t = clamp((x - lo) / (hi - lo), 0, 1);
    return t * t * (3 - 2 * t);
}

fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}

fn lag(from: f64, to: f64, weight: f64) f64 {
    const a: f32 = @floatCast(from);
    const b: f32 = @floatCast(to);
    const t: f32 = @floatCast(weight);
    return a + (b - a) * t;
}

const Aim = struct {
    pitch: f64 = 0,
    jaw: f64 = 0,
    yaw: f64,
    curl: f64 = 0,

    // The hunt pose crosses a Vector4 boundary before blending with calls.
    fn huntPose(pitch: f64, jaw: f64, yaw: f64, curl: f64) Aim {
        return .{
            .pitch = @as(f32, @floatCast(pitch)),
            .jaw = @as(f32, @floatCast(jaw)),
            .yaw = @as(f32, @floatCast(yaw)),
            .curl = @as(f32, @floatCast(curl)),
        };
    }
};

/// How firmly the jaws are on what they bite, over a snap of 0 to 1. They
/// arrive as it lands (`impact`), hold on for a tug and let go.
pub fn hold(t: f64) f64 {
    return smoothstep(0.1, impact, t) * (1 - smoothstep(0.62, 0.95, t));
}

/// A stab with a shut beak, over a strike of 0 to 1: the neck draws back into
/// a tight S with the bill on its mark, then shoots out straight and is
/// fastest as it lands (`impact`). Answers how far the blow is out, 0 to 1,
/// and below 0 while it draws back.
/// `stretch` is 0 for a mark at its feet and 1 for one at full reach.
pub fn stab(p: *Pose, t: f64, stretch: f64) f64 {
    const loose = 0.2;
    const cock = smoothstep(0, 0.17, t) * (1 - smoothstep(loose, impact, t));
    const out = clamp((t - loose) / (impact - loose), 0, 1);
    const drive = out * out * (1 - smoothstep(0.46, 0.9, t));
    p.body[0] -= 0.07 * cock;
    p.neck1[0] += (0.74 * stretch - 0.4) * drive - 0.66 * cock;
    p.neck2[0] += (0.42 * stretch - 0.2) * drive - 0.34 * cock;
    p.head[0] += 1.1 * cock + (0.5 - 0.8 * stretch) * drive;
    p.jaw_open = 0;
    return drive - cock;
}

/// The same at a carcass: a shake where it fell, then a grip low down
/// between two swallows. `t` counts snaps, as in `hunter`.
pub fn tear(kill: bool, feed: bool, t: f64) f64 {
    if (kill) return 1 - smoothstep(0.8, 1.2, t);
    if (!feed) return 0;
    const phase = @mod(t * 0.5, 1.0);
    return 1 - smoothstep(0.24, 0.42, phase) * (1 - smoothstep(0.75, 1, phase));
}

fn hunter(i: Input, stage: Hunt, yaw: f64) Aim {
    const dip = i.graze_pitch * 1.22;
    const t = i.hunt_s / i.style_x;
    const aim = clamp(i.look_pitch, -0.15, dip * 0.55);
    switch (stage) {
        .none => unreachable,
        .stalk => return Aim.huntPose(0.28 * dip, 0, yaw, i.style_w),
        .rush => return Aim.huntPose(aim - 0.12, i.style_y * 0.32, yaw, i.style_w * 0.45),
        .bite => {
            const phase = @mod(t, 1.0);
            const open = smoothstep(0, 0.17, phase) * (1 - smoothstep(0.23, 0.36, phase));
            const strike = smoothstep(0.13, 0.34, phase) * (1 - smoothstep(0.48, 0.85, phase));
            const pull = smoothstep(0.34, 0.56, phase) * (1 - smoothstep(0.58, 0.95, phase));
            return Aim.huntPose(aim - 0.24 * open + (dip * 0.86 * i.bite_low - aim) * strike, i.style_y * open + i.grip * strike, yaw + i.style_z * pull, i.style_w * (strike - open) * 0.45);
        },
        .kill => {
            const wrench = @sin(t * tau) * (1 - smoothstep(0.55, 1, t));
            return Aim.huntPose(dip * (0.84 - 0.5 * @sin(t * pi)), i.grip, i.style_z * 1.6 * wrench, 0);
        },
        .feed => {
            // Take hold low, pull up to one side, swallow and reach down again.
            const phase = @mod(t * 0.5, 1.0);
            const grip = smoothstep(0, 0.12, phase) * (1 - smoothstep(0.15, 0.25, phase));
            const lift = smoothstep(0.26, 0.51, phase) * (1 - smoothstep(0.68, 1, phase));
            const chew = @sin(pi * smoothstep(0.53, 0.72, phase));
            return Aim.huntPose(dip * (1 - lift * 0.72) - 0.12 * lift, i.style_y * (0.44 * grip + 0.22 * chew) + i.grip * lift, i.style_z * lift * @cos(@floor(t * 0.5) * pi), i.style_w * (1 - lift) * 0.85);
        },
    }
}

fn aimHead(s: *State, i: Input, attention: Attention, body_pitch: f64, roll: f64, roaring: f64, jolt: f64) void {
    const stage: Hunt = @fromBackingInt(@intCast(@as(u8, @intFromFloat(i.hunt))));
    const hunting = stage != .none;
    var want = Aim{ .yaw = clamp(i.look_yaw, -0.9, 0.9) };
    if (hunting) {
        want = hunter(i, stage, want.yaw);
    } else if (i.sleeping != 0) {
        // Keep the head up until the body is down, then lower it. It
        // shifts a little from side to side as it sleeps.
        const down = smoothstep(0.7, 1, s.lie);
        want.pitch = lerp(-0.1, i.lie_pitch, down);
        want.yaw = 0.2 * @sin(s.time * 0.09) * down;
    } else if (attention == .investigate) {
        want.pitch = i.graze_pitch * (0.7 + 0.14 * @sin(s.time * 2));
        want.yaw = 0.45 * @sin(s.time * 1.6);
    } else if (attention == .sniff) {
        // The nose goes to what it inspects, down to the ground for a nest
        // or a carcass, with short quick sniffs from side to side.
        const reach = if (i.look_pitch > 0.3) i.graze_pitch * 0.75 else i.look_pitch + 0.08;
        want.pitch = reach + 0.14 * @sin(s.time * 9);
        want.yaw += 0.12 * @sin(s.time * 2.4);
    } else if (attention == .watch) {
        want.pitch = -0.22;
        if (@abs(i.look_yaw) < 0.01) want.yaw = 0.72 * @sin(s.time * 0.8);
    } else if (attention == .browse) {
        want.pitch = -0.1 + @sin(s.time * 2.5) * 0.09;
        want.jaw = (0.5 + 0.5 * @sin(s.time * 6)) * 0.18;
    } else if (i.grazing != 0) {
        want.pitch = i.graze_pitch + @sin(s.time * 5) * 0.06;
        want.jaw = (0.5 + 0.5 * @sin(s.time * 9)) * 0.14;
        want.yaw = @sin(s.time * 0.6) * 0.15;
    } else {
        // Counter the body's pitch to keep the head steady while walking.
        want.pitch = @sin(s.phase * 2) * 0.02 * clamp(@abs(i.speed_factor), 0, 1.5) + @sin(s.time * 0.7) * 0.03 - body_pitch * 0.8 - 0.12 * s.backing;
        want.jaw = @max(0, @sin(s.time * 0.37) - 0.93) * 0.8;
        if (@abs(i.look_yaw) < 0.01) {
            if (@abs(i.speed_factor) <= 0.05) {
                want.yaw = i.glance_x;
                want.pitch += i.glance_y;
            } else {
                want.yaw = clamp(i.turn_rate * 0.45, -0.5, 0.5);
            }
        }
    }
    if (!hunting and i.sleeping == 0 and i.grazing == 0 and attention != .investigate and attention != .browse and attention != .sniff) {
        want.pitch += i.look_pitch;
    }
    var calling: f64 = 0;
    if (s.contact > 0) {
        s.contact = @max(0, s.contact - i.dt);
        if (i.sleeping == 0) {
            const call_open = @sin(pi * s.contact);
            want.pitch -= 0.16 * call_open;
            want.jaw += 0.32 * call_open;
            calling = s.bellow * smoothstep(0, 0.25, s.contact) * smoothstep(0, 0.2, 1 - s.contact);
            want.pitch = lerp(want.pitch, -0.42, calling);
            want.jaw = lerp(want.jaw, 0.46 + @sin(s.time * 26) * 0.02, calling);
            want.yaw *= 1 - 0.7 * calling;
        }
    }
    want.pitch = lerp(want.pitch, -0.45, roaring) - 0.5 * jolt;
    want.jaw = lerp(want.jaw + 0.4 * jolt, 0.62 + @sin(s.time * 30) * 0.03, roaring);
    want.yaw = want.yaw * (1 - roaring) + @sin(s.time * 7) * 0.06 * roaring;
    const pitch_rate: f64 = if (hunting) 14 else if (i.sleeping != 0) 1.6 else 3;
    const jaw_rate: f64 = if (hunting) 24 else 10;
    const yaw_rate: f64 = if (hunting) 14 else 4;
    s.curl = lerp(s.curl, want.curl, @min(1, i.dt * 12));
    s.head_pitch = lerp(s.head_pitch, want.pitch, @min(1, i.dt * (pitch_rate + (roaring + calling) * 6 + jolt * 20)));
    s.jaw_open = lerp(s.jaw_open, want.jaw, @min(1, i.dt * jaw_rate));
    s.head_yaw = lerp(s.head_yaw, want.yaw, @min(1, i.dt * yaw_rate));
    s.neck_yaw = lerp(s.neck_yaw, s.head_yaw, @min(1, i.dt * 1.6));
    s.tilt = lerp(s.tilt, -s.head_yaw * 0.25 - roll * 0.8, @min(1, i.dt * 3));
}

pub fn animate(s: *State, i: Input) Pose {
    const attention: Attention = @fromBackingInt(@intCast(@as(u8, @intFromFloat(i.attention))));
    const dt = i.dt;
    // Reverse only the distance clock. A planted foot then travels toward
    // the nose at the row's speed, and the lifted foot reaches behind.
    const speed = @abs(i.speed_factor);
    const moving = speed > 0.05;
    const sf = clamp(speed, 0, 2.2);
    const run = if (i.speed_factor < 0) 0 else smoothstep(1, 1.8, sf);
    const biped = i.biped != 0;
    s.time += dt;
    if (moving) {
        // Never cap stride distance. Without foot planting, use the clip's stride.
        const stride = if (i.floor_valid != 0) i.gait_x else 1;
        s.phase += tau * dt * i.walk_cadence * i.speed_factor / (stride * lerp(1, i.run_stride, run));
    }
    // Lie down and stand up over a time that grows with the animal. Four
    // legs kneel in front first and rise from behind first, as cattle do.
    // Two legs lean ahead over the feet while the hips travel.
    const settle = dt / settle_s(i.hip * i.size, i.sleeping != 0, moving);
    s.lie = clamp(if (i.sleeping != 0) s.lie + settle else s.lie - settle, 0, 1);
    s.crouch = smoothstep(if (biped) 0 else 0.12, 1, s.lie);
    const kneel = smoothstep(0, 0.42, s.lie) * (1 - smoothstep(0.42, 1, s.lie));
    const awake = 1 - s.crouch;
    // Down onto bent legs over about a second, and up again much faster
    // when the rush starts.
    s.creep = lerp(s.creep, i.creep, @min(1, dt * @as(f64, if (i.creep > s.creep) 2.2 else 6)));
    s.wary = lerp(s.wary, i.wary, @min(1, dt * 5));
    // A creeping hunter and a wary animal both hold themselves still.
    const still = 1 - @max(0.92 * s.creep, 0.75 * s.wary);
    const lean: f64 = if (biped) 0.07 else 0.03;
    // Settle onto the haunches and carry more weight over the supporting
    // leg. Ease through direction changes without resetting a planted step.
    s.backing = lerp(s.backing, if (moving and i.speed_factor < 0) 1 else 0, @min(1, dt * 5));
    s.lean = lerp(s.lean, clamp(i.speed_factor - 1, 0, 1) * lean - 0.035 * s.backing, @min(1, dt * 3));
    var pitch = s.lean + @cos(s.phase * 2) * 0.012 * sf;
    pitch += kneel * i.kneel;
    var jolt: f64 = 0;
    if (s.flinch > 0) {
        s.flinch = @max(0, s.flinch - dt * 2);
        const t = 1 - s.flinch;
        jolt = smoothstep(0, 0.08, t) * (1 - smoothstep(0.08, 1, t)) * i.flinch_k;
        pitch -= 0.16 * jolt;
    }
    // Big animals take longer to settle. The last step eases out at half speed.
    const step = dt * clamp(9 / @max(i.hip * i.size, 0.5), 1.6, 5);
    s.stride = if (moving) @min(1, s.stride + step) else @max(0, s.stride - step * 0.5);

    const swing = @sin(s.phase);
    const pace = clamp(speed, 0, 1.5);
    const bob_speed = clamp(speed, 0, 2);
    // Lame, it gives way over the bad leg: hips and shoulder sink, the body
    // rolls and the head nods. A slow walk shows it as well as a quick one.
    const hitch = if (moving) @max(0, swing) * i.limp * @min(1, 2 * pace) else 0;
    var bob = (@abs(swing) - 0.6) * 0.07 * bob_speed * (i.hip / 2.6) * (1 - 0.7 * s.creep);
    bob -= 0.35 * hitch * (i.hip / 2.6);
    const idle = (1 - clamp(speed * 3, 0, 1)) * awake * still;
    const shift = @sin(s.time * 0.37) * 0.6 + @sin(s.time * 0.23 + 1) * 0.4;
    const sway = swing * i.gait_z * i.hip * (pace + 0.35 * s.backing) + shift * 0.025 * idle * (i.hip / 2.6);
    const breath = @sin(s.time * lerp(1.5, 0.8, s.crouch) * @sqrt(2.6 / @max(i.hip, 1.5)));
    var roll = swing * 0.04 * pace + shift * 0.015 * idle;
    roll += 0.035 * @sin(tau * s.lie) * kneel;
    roll += 0.35 * hitch - 0.14 * jolt * i.flinch_side;
    s.bank = lerp(s.bank, clamp(-i.turn_rate * 0.1 * bob_speed, -0.16, 0.16), @min(1, dt * 4));
    roll += s.bank;
    const hip_turn: f64 = if (biped) 0.05 else 0.025;
    const hips_yaw = @cos(s.phase) * hip_turn * pace;
    var roaring: f64 = 0;
    if (s.roar > 0) {
        s.roar -= dt;
        const t = 1.8 - s.roar;
        roaring = smoothstep(0, 0.35, t) * (1 - smoothstep(1.3, 1.8, t));
    }
    aimHead(s, i, attention, pitch, roll, roaring, jolt);
    // Creeping, the neck reaches out low and the head stays level on the
    // prey. Wary, the neck comes up tall under a level head.
    const reach = 0.3 * s.creep - 0.2 * s.wary;

    // A turn reaches the shoulders before the tail. The extra pitch dies
    // away as soon as the pace settles, even at a sustained run.
    const follow = 1 - @exp(-5 * dt);
    const lead = 1 - @exp(-11 * dt);
    const signed_pace = if (i.speed_factor < 0) -sf else sf;
    s.pace = lerp(s.pace, signed_pace, follow);
    const impulse = i.sleeping == 0 and attention != .swim;
    s.neck_lag_x = lag(s.neck_lag_x, if (impulse) clamp(s.pace - signed_pace, -1, 1) * 0.055 else 0, lead);
    s.neck_lag_y = lag(s.neck_lag_y, if (impulse) clamp(-i.turn_rate * 0.08, -0.12, 0.12) else 0, lead);
    s.tail_lag_x = lag(s.tail_lag_x, s.neck_lag_x, follow);
    s.tail_lag_y = lag(s.tail_lag_y, s.neck_lag_y, follow);
    const y1 = s.neck_yaw * 0.4 - hips_yaw * 0.6 + s.neck_lag_y;
    const y2 = s.neck_yaw * 0.35 - hips_yaw * 0.4;
    const y3 = s.head_yaw - s.neck_yaw * 0.75 - s.neck_lag_y;

    // A wave from hips to tip, countering the sway and lifting with speed.
    // Asleep, the tail stirs now and then.
    const stir = s.crouch * smoothstep(0.8, 1, @sin(s.time * 0.19));
    const wag = (0.07 + 0.06 * bob_speed) * awake * still + 0.05 * stir;
    const tail_turn: f64 = if (biped) 0.05 else 0.035;
    var tail_at = hips_yaw;
    var tail: [4][3]f64 = undefined;
    for (&tail, 0..) |*bone, index| {
        const k: f64 = @floatFromInt(index);
        const delay = k * 0.7;
        var yaw = @sin(s.time * 1.3 - delay) * wag * (0.6 + 0.25 * k) * (1 - 0.6 * clamp(speed, 0, 1));
        yaw += -@cos(s.phase - delay * 0.6) * tail_turn * pace * (0.7 + 0.3 * k);
        const lift: f64 = if (index == 0) 0.6 else 0.15;
        var bend = -0.05 * roaring - s.lean * lift;
        bend += @sin(s.phase * 2 - delay) * 0.015 * sf + breath * 0.006 * idle;
        yaw += s.tail_lag_y * 0.65;
        bend += s.tail_lag_x * 0.4;
        bone.* = .{ bend, yaw, 0 };
        tail_at += yaw * (tail.len - k) / tail.len;
    }

    return .{
        .cycle = @mod(s.phase / tau, 1.0),
        .running = run,
        .striding = smoothstep(0, 1, s.stride),
        .crouch = s.crouch,
        .body_pitch = pitch,
        .time = s.time,
        .breathe = 1 + breath * lerp(0.009, 0.018, s.crouch),
        .sway = sway,
        .body_y = -i.drop * s.crouch - i.hip * creep_drop * s.creep + bob + breath * 0.01 * still,
        .jaw_open = s.jaw_open,
        .neck_at = hips_yaw + y1 + y2 * i.neck_w_y + y3 * i.neck_w_z,
        .tail_at = tail_at,
        .body = .{ pitch, hips_yaw, roll },
        .neck1 = .{ s.head_pitch * 0.45 + s.curl + s.neck_lag_x + reach + 0.15 * hitch, y1, 0 },
        .neck2 = .{ s.head_pitch * 0.35 + reach * 0.4, y2, 0 },
        .head = .{ s.head_pitch * (0.2 - 0.9 * s.creep) - s.curl - s.neck_lag_x - reach * 1.4, y3, s.tilt },
        .tail = tail,
        .arm_stride = -swing * 0.12 * pace,
        .arm_idle = s.time * 0.9,
        .awake = awake,
    };
}

/// Every animal's attack (Matt, 2026-12-20), drawn from the strike's own
/// phase so contact lands where the simulation applies it.
pub const Move = enum(u8) { kick, gore, tail };
/// animal_control.impact: the fraction of a strike where it connects.
pub const impact = 0.34;

/// What the pose cannot carry: the striking foot's ankle offset (ahead,
/// up) and the body's shift ahead, all in hip heights.
pub const Reach = struct {
    ahead: f64 = 0,
    up: f64 = 0,
    surge: f64 = 0,
};

/// Layer a strike over a finished pose. `t` runs 0 to 1 over the strike,
/// `weight` fades an interrupted one out, `side` is +1 when the target is
/// toward the model's +X. Every curve is zero at both ends of the strike.
pub fn layer(p: *Pose, move: Move, t: f64, weight: f64, side: f64, hip: f64, biped: bool) Reach {
    var r: Reach = .{};
    var pitch: f64 = 0;
    var yaw: f64 = 0;
    var roll: f64 = 0;
    var rise: f64 = 0;
    switch (move) {
        .kick => if (biped) {
            // Cock the hind leg, snap it ahead at hip height, lean back.
            const cock = smoothstep(0, 0.2, t) * (1 - smoothstep(0.2, 0.32, t));
            const snap = smoothstep(0.2, impact, t) * (1 - smoothstep(0.46, 0.9, t));
            pitch = -0.12 * snap + 0.04 * cock;
            roll = -side * 0.05 * (cock + snap);
            r.ahead = -0.18 * cock + 0.62 * snap;
            r.up = 0.22 * cock + 0.34 * snap;
            r.surge = -0.04 * snap;
            for (&p.tail, 0..) |*bone, k| bone[0] += (0.09 - 0.02 * @as(f64, @floatFromInt(k))) * snap * weight;
        } else {
            // Rear the forequarters with the foot lifted high, then drive
            // it ahead and down onto the target, the weight coming after.
            const up = smoothstep(0, 0.24, t) * (1 - smoothstep(0.26, impact + 0.04, t));
            const stamp = smoothstep(0.22, impact, t) * (1 - smoothstep(0.5, 0.92, t));
            pitch = -0.16 * up + 0.05 * stamp;
            rise = 0.06 * up;
            roll = -side * 0.04 * (up + stamp);
            r.ahead = 0.16 * up + 0.4 * stamp;
            r.up = 0.46 * up + 0.03 * stamp;
            r.surge = -0.07 * up + 0.05 * stamp;
            p.neck1[0] -= 0.14 * up * weight;
            p.head[0] += 0.08 * up * weight;
        },
        .gore => {
            // Horns lowered and aimed, a lunge, then the head tossed up
            // through contact.
            const aim = smoothstep(0, 0.22, t) * (1 - smoothstep(0.26, 0.4, t));
            const toss = smoothstep(0.24, impact + 0.02, t) * (1 - smoothstep(0.46, 0.9, t));
            const lunge = smoothstep(0.18, impact, t) * (1 - smoothstep(0.44, 0.95, t));
            pitch = 0.09 * aim - 0.07 * toss;
            rise = -0.05 * aim + 0.02 * toss;
            r.surge = -0.06 * aim + 0.16 * lunge;
            p.neck1[0] += (0.32 * aim - 0.3 * toss) * weight;
            p.neck2[0] += (0.18 * aim - 0.16 * toss) * weight;
            p.head[0] += (0.26 * aim - 0.36 * toss) * weight;
            p.head[2] += side * 0.16 * toss * weight;
            p.jaw_open *= 1 - weight * @max(aim, toss);
        },
        .tail => {
            // Cock the tail away, then whip it across toward the target,
            // the tip last, the hips twisting into the swing.
            const s = -side; // a tail turned by +yaw swings toward -X
            const cock = smoothstep(0, 0.2, t) * (1 - smoothstep(0.2, impact, t));
            const sweep = smoothstep(0.16, impact, t) * (1 - smoothstep(0.42, 0.95, t));
            yaw = s * (0.13 * sweep - 0.06 * cock);
            roll = side * 0.04 * sweep;
            p.neck1[1] += side * 0.12 * (cock + sweep) * weight;
            p.head[1] += side * 0.18 * (cock + sweep) * weight;
            var at = yaw * weight;
            for (&p.tail, 0..) |*bone, index| {
                const k: f64 = @floatFromInt(index);
                const whip = smoothstep(0.14 + 0.02 * k, impact - 0.06 + 0.02 * k, t) * (1 - smoothstep(0.42 + 0.02 * k, 0.95, t));
                const turn = s * (0.3 + 0.08 * k) * (whip - 0.6 * cock) * weight;
                bone[1] += turn;
                at += turn * (4 - k) / 4;
            }
            p.tail_at += at;
        },
    }
    p.body[0] += pitch * weight;
    p.body_pitch += pitch * weight;
    p.body[1] += yaw * weight;
    p.body[2] += roll * weight;
    p.body_y += rise * hip * weight;
    return .{ .ahead = r.ahead * weight, .up = r.up * weight, .surge = r.surge * weight };
}
