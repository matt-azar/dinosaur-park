//! The Deinosuchus's lunge, grip and death roll, the struggle of what it
//! holds, and its snap at a fish (`game/wildlife/lurker.zig`). Laid over the
//! swimming or standing pose with the strike's own fade, phase and side
//! (`State.strike*`), so an interrupted move eases out like any other. A
//! Deinonychus on its prey's back is posed here too (`riding.zig`).
const std = @import("std");
const park = @import("park");
const pose = park.pose;
const dino = @import("dino_rig.zig");
const riding = @import("../../game/dinosaurs/riding.zig");
const lurker = @import("../../game/wildlife/lurker.zig");
const control = @import("../../game/dinosaurs/animal_control.zig");
const clock = @import("../../integration/clock.zig");
const Action = dino.Action;
const tau = 2 * std.math.pi;

pub fn covers(action: Action) bool {
    return switch (action) {
        .lunge, .grip, .held, .snap, .gulp, .ride => true,
        else => false,
    };
}

/// One roll takes this long, then it holds still as long as `rest`.
const spin = 1.5;
const rest = 1.4;

fn ease(from: f64, to: f64, x: f64) f64 {
    const k = std.math.clamp((x - from) / (to - from), 0, 1);
    return k * k * (3 - 2 * k);
}

/// The simulation row's move of this kind, null for any other.
pub fn of(p: *const @import("../../game/dinosaurs/dinos.zig").Plan, d: *const park.animals.Dino, afloat: bool) ?Action {
    if (d.state == park.animals.DS.DS_AMBUSH) return .lunge;
    return switch (p.wild.manual.action) {
        .lunge => .lunge,
        .grip => .grip,
        .held => .held,
        .fish => .snap,
        .ride => .ride,
        .eat => if (afloat and d.has(park.spatial.CARNIVORE)) .gulp else null,
        else => null,
    };
}

/// Hidden, its back and tail go under and only the raised eyes and
/// nostrils stay out.
fn hide(sunk: f64, p: *pose.Pose) void {
    const low = sunk * sunk * (3 - 2 * sunk);
    p.body_y -= 0.34 * low;
    p.body[0] -= 0.055 * low;
    p.neck1[0] -= 0.1 * low;
    p.head[0] += 0.06 * low;
    p.tail[0][0] += 0.05 * low;
}

/// Adds the move to the pose.
pub fn apply(state: *dino.State, in: dino.Input, action: Action, p: *pose.Pose, hip: f64, dt: f64) void {
    if (in.afloat and in.sunk > 0) hide(in.sunk * (1 - if (covers(state.strike)) state.strike_w else 0), p);
    if (covers(action)) {
        if (state.strike != action) {
            state.strike = action;
            state.strike_t = 0;
            state.strike_w = 0;
            state.strike_side = if (in.dino) |d| (if (@mod(d.number, 2) == 0) 1 else -1) else 1;
        }
        state.strike_t += dt;
        state.strike_w = @min(1, state.strike_w + dt * @as(f64, if (action == .lunge or action == .snap) 8 else 5));
    } else if (covers(state.strike)) {
        state.strike_t += dt;
        state.strike_w = @max(0, state.strike_w - dt * 4);
    } else return;
    const w = state.strike_w;
    if (w <= 0) return;
    const t = state.strike_t;
    const side = state.strike_side;
    switch (state.strike) {
        .lunge => {
            // Up out of the water behind an opening jaw.
            const rise = ease(0, 0.35, t);
            p.body[0] -= w * 0.16 * rise;
            p.neck1[0] -= w * 0.07 * rise;
            p.head[0] -= w * 0.12 * rise;
            p.jaw_open = std.math.lerp(p.jaw_open, 0.55 * ease(0.08, 0.4, t), w);
            for (&p.tail, 0..) |*bone, i| bone[1] += w * 0.2 * @sin(t * 11 - 0.9 * @as(f64, @floatFromInt(i)));
        },
        .grip => {
            // Clamped on, the jaws stay parted by what is between them.
            p.jaw_open = std.math.lerp(p.jaw_open, 0.17 + 0.03 * @sin(t * 7), w);
            const heave = @sin(t * 2.3);
            p.body[0] += w * 0.04 * heave;
            p.head[0] -= w * (0.05 + 0.04 * heave);
            const shake = 0.13 * @sin(t * 8.5) * (0.5 + 0.5 * @sin(t * 1.7));
            p.neck1[1] += w * shake;
            p.neck2[1] += w * shake * 0.6;
            p.head[2] += w * shake;
            for (&p.tail, 0..) |*bone, i| bone[1] += w * 0.13 * @sin(t * 5 - 0.8 * @as(f64, @floatFromInt(i)));
        },
        .held => {
            const kick = @sin(t * 9.1) * (0.6 + 0.4 * @sin(t * 2.1));
            // In the water it is pulled over on its side.
            const wet = in.afloat or if (in.map) |m| m.waterY(in.position[0], in.position[2]) - in.position[1] > 0.4 * in.size else false;
            const over: f64 = if (wet) 1.15 else 0.16;
            p.body[2] += w * side * (over * ease(0, 0.8, t) + 0.09 * kick);
            p.body[0] += w * @as(f32, if (wet) 0.05 else -0.09) * ease(0, 0.4, t);
            p.body[1] += w * 0.07 * kick;
            p.neck1[0] -= w * 0.22;
            p.neck1[1] += w * 0.26 * @sin(t * 6.3);
            p.head[0] -= w * 0.12;
            p.head[2] += w * 0.14 * kick;
            p.jaw_open = std.math.lerp(p.jaw_open, 0.16 + 0.12 * @sin(t * 5.1), w);
            for (&p.tail, 0..) |*bone, i| bone[1] += w * 0.16 * @sin(t * 8 - 0.9 * @as(f64, @floatFromInt(i)));
        },
        .snap => {
            // It waits, then whips its open jaws to the side.
            const left = if (in.plan) |plan| (if (plan.wild.manual.action == .fish) plan.wild.manual.remaining + (1 - std.math.clamp(in.alpha, 0, 1)) * clock.TICK else 0) else @mod(control.fishing - t, control.fishing);
            const whip = ease(0.55, 0.3, left) * ease(-0.2, 0.05, left);
            const open = ease(0.75, 0.4, left) * ease(0.02, 0.2, left);
            p.jaw_open = std.math.lerp(p.jaw_open, 0.42 * open, w);
            p.neck1[1] += w * side * 0.3 * whip;
            p.neck2[1] += w * side * 0.24 * whip;
            p.head[2] += w * side * 0.25 * whip;
            p.body[1] += w * side * 0.1 * whip;
        },
        .gulp => {
            // Tearing off a mouthful, then tossing it back.
            const phase = @mod(t / 1.3, 1);
            const toss = ease(0.35, 0.6, phase) * ease(1, 0.75, phase);
            p.head[0] += w * (0.16 * (1 - toss) - 0.22 * toss);
            p.neck1[0] += w * (0.08 - 0.2 * toss);
            p.neck1[1] += w * 0.16 * @sin(t * 9) * (1 - toss);
            p.jaw_open = std.math.lerp(p.jaw_open, 0.05 + 0.3 * toss * (0.5 + 0.5 * @sin(t * 14)), w);
        },
        .ride => {
            // Low over its bent legs, arms out to grip, tail up for balance.
            p.body_y -= w * low_ride * hip;
            p.body[0] += w * 0.12;
            p.body[2] += w * 0.06 * @sin(t * 7.3);
            p.body[1] += w * 0.05 * @sin(t * 4.1);
            for (&p.tail, 0..) |*bone, i| {
                const k: f64 = @floatFromInt(i);
                bone[0] -= w * 0.05;
                bone[1] += w * 0.13 * @sin(t * 5.2 - 0.8 * k);
            }
            // The head goes down into the hide with each bite.
            var down: f64 = 0;
            var open: f64 = 0.1;
            if (in.plan) |plan| if (plan.wild.manual.action == .ride and !plan.wild.manual.run) {
                const at = riding.snapAt(plan.wild.kind, plan.timer - (1 - std.math.clamp(in.alpha, 0, 1)) * clock.TICK);
                const hit = @import("../../game/dinosaurs/strike.zig").impact;
                down = ease(0, hit, at) * ease(1.1, hit + 0.15, at);
                open = 0.1 + 0.4 * ease(0, 0.6 * hit, at) * ease(hit, 0.8 * hit, at);
            };
            p.body[0] += w * 0.16 * down;
            p.neck1[0] += w * 0.5 * down;
            p.neck2[0] += w * 0.3 * down;
            p.head[0] += w * 0.35 * down;
            p.head[2] += w * 0.12 * down * @sin(t * 17);
            p.jaw_open = std.math.lerp(p.jaw_open, open, w);
        },
        else => {},
    }
}

/// How far a rider's body sinks between its legs, over its hip height.
const low_ride = 0.3;
/// Its feet stay up by the same. Null when it is not riding.
pub fn crouch(state: *const dino.State) ?f64 {
    if (state.strike != .ride or state.strike_w <= 0) return null;
    return low_ride * state.strike_w;
}

/// The death roll: how far a hunter with prey under water is turned about
/// its own length, radians. It needs water about as deep as it stands.
pub fn roll(state: *const dino.State, in: dino.Input, hip: f64) f64 {
    if (state.strike != .grip or state.strike_w <= 0 or !in.afloat) return 0;
    const m = in.map orelse return state.strike_side * tau * ease(0, spin, @mod(state.strike_t, spin + rest) - rest);
    const depth = m.waterY(in.position[0], in.position[2]) - in.floor(in.position[0], in.position[2]);
    if (depth < 0.95 * hip * in.size) return 0;
    if (in.dino) |d| if (d.speed > 1.2) return 0;
    return state.strike_side * tau * ease(0, spin, @mod(state.strike_t, spin + rest) - rest);
}
