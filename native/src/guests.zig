//! How guests are drawn: plain Zig, no Godot types. One row of 64-bit numbers
//! a guest (the fields below, the same in `Visitor`'s GDScript reference,
//! `GuestDraw` in scripts/entities/guest_draw.gd), `present` for a guest's
//! step and `render` for the buffers the MultiMeshes take.
//!
//! The arithmetic follows the GDScript step for step, all in 64-bit numbers
//! as the script's rows are. `exp`, `sin` and `atan2` are Zig's own, not the
//! engine's C library's, so results agree to about 1e-12, not to the bit.
const std = @import("std");
const HeightField = @import("height_field.zig").HeightField;

/// Numbers a guest.
pub const ROW = 28;
// What is drawn.
pub const DX = 0; // draw_pos
pub const DY = 1;
pub const DZ = 2;
pub const DYAW = 3; // draw_yaw
pub const WYAW = 4; // walk_yaw
pub const PACE = 5; // _pace
pub const STRIDE = 6; // stride
pub const PHASE = 7; // _phase
pub const WPHASE = 8; // walk_phase
pub const HEADK = 9; // head_k
pub const HEADYAW = 10; // head_yaw
pub const PUSHX = 11; // _push
pub const PUSHZ = 12;
pub const PLX = 13; // _placed
pub const PLZ = 14;
// Where the simulation has them, for one not drawn yet, and how they lie.
pub const SX = 15;
pub const SY = 16;
pub const SZ = 17;
pub const SYAW = 18;
pub const ROTX = 19;
// Who they are.
pub const FRAME = 20; // profile.frame
pub const SCALE = 21; // scale_factor
pub const ZA = 22; // look.x | look.y << 4 | gait << 7
pub const WA = 23; // look.z | look.w << 3
pub const POSE = 24;
pub const VARIANT = 25;
pub const FLAGS = 26;
pub const STRIDEK = 27; // _stride_k

pub const USED = 1;
pub const DRAWN = 2;
pub const HIDDEN = 4;
pub const BUS_WALK = 8;
pub const IN_PARK = 16; // in the scene: only these are drawn

// What `present` answers (bits).
pub const STAND = 1; // standing or lying: the script's `_stand` follows
pub const GROUND = 2; // on a bridge cell: the script sets draw_pos.y from ground_y
pub const NEW = 4; // drawn here for the first time (or after a jump)
pub const WALKED = 8; // striding out: the standing pose is to be chosen again

pub const MOVING = 16; // (`follow`) walking to keep up, not standing in place
pub const LAG = 7.0; // Visitor.LAG
const TAU = 6.283185307179586;
const PI = 3.141592653589793;

/// Gait's constants (scripts/entities/gait.gd), handed over by the script.
pub const Gait = struct {
    leg: f64 = 0.9,
    walk_swing: f64 = 0.42,
    run_swing: f64 = 0.62,
    walk_pace: f64 = 1.6,
    run_pace: f64 = 4.0,

    /// Gait.swing.
    pub fn swing(g: *const Gait, pace: f64) f64 {
        if (pace <= g.walk_pace) return @max(0.14, g.walk_swing * @sqrt(pace / g.walk_pace));
        const t = @max(0.0, @min(1.0, (pace - g.walk_pace) / (g.run_pace - g.walk_pace)));
        return g.walk_swing + (g.run_swing - g.walk_swing) * t;
    }
    /// Gait.cadence.
    pub fn cadence(g: *const Gait, stride_now: f64, body_scale: f64) f64 {
        return PI / (2.0 * g.leg * @sin(stride_now) * body_scale);
    }
};

inline fn lerp(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}
fn moveToward(from: f64, to: f64, delta: f64) f64 {
    if (@abs(to - from) <= delta) return to;
    return from + (if (to > from) @as(f64, 1.0) else -1.0) * delta;
}
/// Godot's lerp_angle.
fn lerpAngle(from: f64, to: f64, weight: f64) f64 {
    const difference = @rem(to - from, TAU);
    return from + (@rem(2.0 * difference, TAU) - difference) * weight;
}

/// The map as the drawing needs it.
pub const Ground = struct {
    field: HeightField = .{},
    bridge: []const u8 = &.{}, // n * n cells, 0 = no bridge
};

/// What `Visitor._present` does for a guest on the ground (not on a deck, a
/// seat or at play): the drawn place follows the simulated one a moment
/// behind, and the legs go by the ground really covered.
pub fn present(st: []f64, gait: *const Gait, ground: *const Ground, dt: f64, px: f64, py: f64, pz: f64, yaw: f64, rot_x: f64, place_x: f64, place_z: f64, firm: bool, push_to_x: f64, push_to_z: f64) i64 {
    var flags: i64 = @intFromFloat(st[FLAGS]);
    st[SX] = px;
    st[SY] = py;
    st[SZ] = pz;
    st[SYAW] = yaw;
    st[ROTX] = rot_x;
    const jx = px + st[PLX] - st[DX];
    const jz = pz + st[PLZ] - st[DZ];
    if (flags & DRAWN == 0 or jx * jx + jz * jz > 9.0) {
        // New here, or just off a bus or out of a building.
        flags |= DRAWN;
        st[FLAGS] = @floatFromInt(flags);
        st[PLX] = if (firm) place_x else 0.0;
        st[PLZ] = if (firm) place_z else 0.0;
        st[DX] = px + st[PLX];
        st[DY] = py;
        st[DZ] = pz + st[PLZ];
        st[DYAW] = yaw;
        st[WYAW] = yaw;
        st[PUSHX] = 0.0;
        st[PUSHZ] = 0.0;
        st[PACE] = 0.0;
        st[STRIDE] = 0.0;
        return NEW;
    }
    var code: i64 = 0;
    // The push from other guests eases in and out; none in an exact place.
    const w = 1.0 - @exp(-dt * 3.0);
    st[PUSHX] = lerp(st[PUSHX], if (firm) 0.0 else push_to_x, w);
    st[PUSHZ] = lerp(st[PUSHZ], if (firm) 0.0 else push_to_z, w);
    // The place within the cell moves toward the one wanted.
    {
        const delta = dt * @as(f64, if (firm) 1.6 else 0.7);
        const vx = place_x - st[PLX];
        const vz = place_z - st[PLZ];
        const len = @sqrt(vx * vx + vz * vz);
        if (len <= delta or len < 0.00001) {
            st[PLX] = place_x;
            st[PLZ] = place_z;
        } else {
            st[PLX] += vx / len * delta;
            st[PLZ] += vz / len * delta;
        }
    }
    const k = 1.0 - @exp(-dt * LAG);
    const dx = (px + st[PUSHX] + st[PLX] - st[DX]) * k;
    const dz = (pz + st[PUSHZ] + st[PLZ] - st[DZ]) * k;
    st[DX] += dx;
    st[DZ] += dz;
    if (st[PLX] * st[PLX] + st[PLZ] * st[PLZ] < 0.04) {
        st[DY] = py;
    } else {
        // ParkMap.ground_y: the ground, or for a bridge cell the script's answer.
        const cell = ground.field.cell;
        const n = ground.field.n;
        const cx: i64 = @intFromFloat(@floor(st[DX] / cell));
        const cz: i64 = @intFromFloat(@floor(st[DZ] / cell));
        if (cx >= 0 and cz >= 0 and cx < n and cz < n and ground.bridge.len == @as(usize, @intCast(n * n)) and ground.bridge[@intCast(cz * n + cx)] != 0) {
            code |= GROUND;
        } else {
            st[DY] = ground.field.heightAt(st[DX], st[DZ]);
        }
    }
    const dist = @sqrt(dx * dx + dz * dz);
    st[PACE] = lerp(st[PACE], dist / dt, 1.0 - @exp(-dt * 8.0));
    // Leg lengths: a child takes more, shorter steps over the same ground.
    const pace = st[PACE] / st[SCALE];
    if (pace < 0.1 or rot_x != 0.0) {
        st[STRIDE] = moveToward(st[STRIDE], 0.0, dt * 2.5);
        code |= STAND;
    } else {
        const want = gait.swing(pace) * st[STRIDEK];
        st[STRIDE] = moveToward(st[STRIDE], want, dt * 2.5);
        if (dist > 0.0005) st[DYAW] = lerpAngle(st[DYAW], std.math.atan2(dx, dz), 1.0 - @exp(-dt * 9.0));
        st[WYAW] = st[DYAW];
        st[HEADK] = 0.0;
        st[HEADYAW] = 0.0;
        if (st[STRIDE] > 0.2) code |= WALKED;
    }
    st[PHASE] += dist * gait.cadence(@max(st[STRIDE], 0.12), st[SCALE]);
    st[WPHASE] = st[PHASE];
    return code;
}

/// What `Visitor._follow` does on the ground for one who walks with a party:
/// their place beside the leader (`slot`, in the leader's frame, turned by the
/// way the leader is drawn facing, `face`), walked to faster the further
/// behind. `st[SX..SZ]` and `st[SYAW]` are where the follower is and faces,
/// in and out. Answers MOVING and, on a bridge cell, GROUND.
pub fn follow(st: []f64, ground: *const Ground, dt: f64, lead_x: f64, lead_z: f64, slot_x: f64, slot_z: f64, face: f64, top: f64, lead_yaw: f64) i64 {
    const c = @cos(face);
    const s = @sin(face);
    const tx = lead_x + slot_x * c + slot_z * s;
    const tz = lead_z - slot_x * s + slot_z * c;
    const dx = tx - st[SX];
    const dz = tz - st[SZ];
    const dist = @sqrt(dx * dx + dz * dz);
    var code: i64 = 0;
    if (dist > 10.0) {
        // Just off a bus or out of a building: rejoin at once.
        st[SX] = tx;
        st[SZ] = tz;
    } else if (dist > 0.06) {
        // The further behind, the faster: they settle into the leader's pace a
        // short step back instead of stopping and starting.
        const speed = @min(top, dist * 3.2);
        const step = @min(dist, speed * dt);
        st[SX] += dx / dist * step;
        st[SZ] += dz / dist * step;
        if (dist > 0.2) st[SYAW] = std.math.atan2(dx, dz);
        if (speed > 0.2) code |= MOVING;
    }
    if (code & MOVING == 0) st[SYAW] = lerpAngle(st[SYAW], lead_yaw, @min(1.0, dt * 4.0));
    const cell = ground.field.cell;
    const n = ground.field.n;
    const cx: i64 = @intFromFloat(@floor(st[SX] / cell));
    const cz: i64 = @intFromFloat(@floor(st[SZ] / cell));
    if (cx >= 0 and cz >= 0 and cx < n and cz < n and ground.bridge.len == @as(usize, @intCast(n * n)) and ground.bridge[@intCast(cz * n + cx)] != 0) {
        code |= GROUND;
    } else {
        st[SY] = ground.field.heightAt(st[SX], st[SZ]);
    }
    return code;
}

/// Floats an instance in a MultiMesh buffer (VisitorRenderer.STRIDE) and a blob.
pub const INSTANCE = 20;
pub const BLOB = 12;

pub const View = struct {
    cam: [3]f64,
    reach2: f64,
    planes: []const f32, // normal x, y, z and d, four a plane
    margin: f64,
};

/// Whether guest `row` is sent to the shader, and where it is drawn.
pub fn shown(row: []const f64, view: *const View, at: *[3]f32) bool {
    const flags: i64 = @intFromFloat(row[FLAGS]);
    if (flags & IN_PARK == 0) return false;
    if (flags & HIDDEN != 0 and flags & BUS_WALK == 0) return false;
    const o: usize = if (flags & DRAWN != 0) DX else SX;
    const x = row[o];
    const y = row[o + 1];
    const z = row[o + 2];
    const ex = x - view.cam[0];
    const ey = y - view.cam[1];
    const ez = z - view.cam[2];
    if (ex * ex + ey * ey + ez * ez > view.reach2) return false;
    var i: usize = 0;
    while (i + 3 < view.planes.len) : (i += 4) {
        if (@as(f64, view.planes[i]) * x + @as(f64, view.planes[i + 1]) * y + @as(f64, view.planes[i + 2]) * z - @as(f64, view.planes[i + 3]) > view.margin) return false;
    }
    at.* = .{ @floatCast(x), @floatCast(y), @floatCast(z) };
    return true;
}

/// One guest's instance: the 3 x 4 transform row by row, white, and the
/// custom data (Person.custom).
pub fn instance(row: []const f64, at: [3]f32, out: []f32) void {
    const flags: i64 = @intFromFloat(row[FLAGS]);
    const yaw = if (flags & DRAWN != 0) row[DYAW] else row[SYAW];
    const rx = row[ROTX];
    const c = @cos(yaw);
    const s = @sin(yaw);
    const ca = @cos(rx);
    const sa = @sin(rx);
    const sf = row[SCALE];
    const wide = row[FRAME] * sf;
    out[0] = @floatCast(c * wide);
    out[1] = @floatCast(s * sa * sf);
    out[2] = @floatCast(s * ca * wide);
    out[3] = at[0];
    out[4] = 0.0;
    out[5] = @floatCast(ca * sf);
    out[6] = @floatCast(-sa * wide);
    out[7] = at[1];
    out[8] = @floatCast(-s * wide);
    out[9] = @floatCast(c * sa * sf);
    out[10] = @floatCast(c * ca * wide);
    out[11] = at[2];
    out[12] = 1.0;
    out[13] = 1.0;
    out[14] = 1.0;
    out[15] = 1.0;
    const pose: i64 = @intFromFloat(row[POSE]);
    const wa: i64 = @as(i64, @intFromFloat(row[WA])) | (pose << 6);
    if (row[STRIDE] <= 0.0 and row[HEADK] > 0.0) {
        out[16] = @floatCast(row[HEADYAW]);
        out[17] = @floatCast(-1.0 - row[HEADK]);
    } else {
        // fposmod(phase, TAU)
        var ph = @rem(row[WPHASE], TAU);
        if (ph < 0.0) ph += TAU;
        out[16] = @floatCast(ph);
        out[17] = @floatCast(row[STRIDE]);
    }
    out[18] = @floatCast(row[ZA]);
    out[19] = @floatFromInt(wa);
}

/// The soft shadow under a guest: a flat disk at the feet.
pub fn blob(row: []const f64, at: [3]f32, out: []f32) void {
    const flags: i64 = @intFromFloat(row[FLAGS]);
    const s: f32 = @floatCast(0.45 * row[SCALE]);
    @memset(out[0..BLOB], 0.0);
    out[0] = s;
    out[3] = at[0];
    out[5] = 1.0;
    out[7] = @floatCast(row[if (flags & DRAWN != 0) DY else SY] + 0.05);
    out[10] = s;
    out[11] = at[2];
}
