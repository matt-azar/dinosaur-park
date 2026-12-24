//! A hunter that thinks ahead on the run (Matt, 2026-12-23: "Do all 6").
//! It cuts the corner to where moving prey will be when it gets there, and
//! it tires sooner of a chase it is losing than of one it is winning.
//! `hunting.pursue` keeps the clock and `bite.close` runs the line. It goes
//! by what it can see, how the prey runs now, and never by the prey's route.
const std = @import("std");
const park = @import("park");
const rules = @import("content").rules;
const an = park.animals;
const sp = park.spatial;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const Target = @import("hunting.zig").Target;
const rest = @import("rest.zig");
const breath = park.breath;
const water = @import("../wildlife/wild_water.zig");

/// Seconds of running its prey is worth, by the clock `toll` keeps: 32 s of
/// a fair chase, as in 0.3.1, 16 s of one it is not winning and 8 s of
/// falling behind.
pub const patience_s = rules.chase;
const holding = 2.0;
const losing = 4.0;
/// The clock nearly stands still while it is about to catch up.
const winning = 0.25;
const soon_s = 4.0;
/// Gaining or falling behind by less than this is neither, in m/s.
pub const even = 0.4;

/// Slower than this, prey is not going anywhere, in m/s.
const moving = 1.0;
/// From this near it runs straight at moving prey over open ground.
pub const far_m = 45.0;
/// It looks this many seconds ahead at most.
pub const ahead_s = 4.0;
/// The share of the prey's lead it takes. The aim trails a little, and this
/// near the jaws it is on the animal itself, so a last leap aside still works.
const share = 0.75;
const jaws_m = 3.0;
const fade_m = 10.0;
/// Prey this far to the side of its heading, in radians, that circles it is
/// cut off by this many seconds.
const wide = 0.5;
const inside_s = 0.4;
/// A run takes this much room beside the body past a fence, in meters.
const berth_m = 0.7;
/// Its last strides, which go straight at the prey.
const stride_m = 4.0;

pub const Motion = struct { x: f64 = 0, z: f64 = 0, speed: f64 = 0 };

/// How the prey runs now, in m/s.
pub fn motion(b: *const Batch, prey: Target) Motion {
    const speed, const heading = if (prey.kind == .alive) blk: {
        const a = b.kernel.stockRow(prey.row);
        break :blk .{ a.speed, a.heading };
    } else blk: {
        const f = b.kernel.dinoRow(prey.row);
        break :blk .{ f.speed, f.heading };
    };
    return .{ .x = speed * @sin(heading), .z = speed * @cos(heading), .speed = speed };
}

/// Where to run to meet prey whose near side is at (x, z), `gap` meters from
/// the jaws. Null for prey that stands, or has no open ground ahead of it
/// or between.
pub fn aim(d: *const an.Dino, region: i32, x: f64, z: f64, gap: f64, to: Motion) ?[2]f64 {
    const lead = ahead(d, @max(d.speed, d.run), x, z, gap, to) orelse return null;
    const g = an.Ground.now();
    // Prey that is running at a fence or a shore has to turn before it.
    for ([_]f64{ 1, 0.5 }) |part| {
        const ax = x + lead[0] * part;
        const az = z + lead[1] * part;
        if (g.regionOf(ax, az) == region and g.clear(x, z, ax, az) and open(d, ax, az)) return .{ ax, az };
    }
    return null;
}

/// The same for a swimmer at `pace` m/s, across open water.
pub fn aimAfloat(d: *const an.Dino, pace: f64, x: f64, z: f64, gap: f64, to: Motion) ?[2]f64 {
    const lead = ahead(d, pace, x, z, gap, to) orelse return null;
    const m = an.Ground.now().m;
    for ([_]f64{ 1, 0.5 }) |part| {
        const ax = x + lead[0] * part;
        const az = z + lead[1] * part;
        const at = m.cellOf(ax, az);
        if (m.inBounds(at.x, at.z) and m.isWater(at.x, at.z) and water.clearStrike(d, ax, az) and water.clearBetween(x, z, ax, az)) return .{ ax, az };
    }
    return null;
}

/// How far ahead of prey a hunter this fast aims.
fn ahead(d: *const an.Dino, pace: f64, x: f64, z: f64, gap: f64, to: Motion) ?[2]f64 {
    if (to.speed < moving or gap > far_m) return null;
    if (gap <= jaws_m) return if (circled(d, x, z, to)) .{ to.x * inside_s, to.z * inside_s } else null;
    var time: f64 = 0;
    for (0..4) |_| time = @min(ahead_s, an.hyp(x + to.x * time - d.x, z + to.z * time - d.z) / pace);
    time *= share * @min(1, (gap - jaws_m) / (fade_m - jaws_m));
    return .{ to.x * time, to.z * time };
}

/// Whether it can run straight there: the walker agrees that no fence is in
/// the way. From farther off than its last strides, a fence beside the line
/// counts too. At a run it would swing wide and hit the post of a gate, so
/// it takes its route through one.
pub fn open(d: *const an.Dino, x: f64, z: f64) bool {
    const g = an.Ground.now();
    if (!g.clear(d.x, d.z, x, z) or an.Animals.fencedWay(g, d.x, d.z, x, z)) return false;
    const way = an.hyp(x - d.x, z - d.z);
    if (way <= stride_m) return true;
    const side = (d.girth + berth_m) / way;
    for ([_]f64{ side, -side }) |k| if (walled(g.m, d.x + (z - d.z) * k, d.z - (x - d.x) * k, x - d.x, z - d.z, way)) return false;
    return true;
}

/// Whether a fence crosses the line of `way` meters from (x, z).
fn walled(m: *const park.map.Map, x: f64, z: f64, dx: f64, dz: f64, way: f64) bool {
    const steps: usize = @intFromFloat(@ceil(2 * way));
    var last = m.cellOf(x, z);
    for (1..steps + 1) |i| {
        const part = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
        const at = m.cellOf(x + dx * part, z + dz * part);
        if (at.x == last.x and at.z == last.z) continue;
        if (m.inBounds(last.x, last.z) and m.inBounds(at.x, at.z) and m.fenced(last.x, last.z, at.x, at.z)) return true;
        last = at;
    }
    return false;
}

/// Whether prey beside it runs on round it, out of the way it faces. Heading
/// for the animal itself it would only follow it round and round.
fn circled(d: *const an.Dino, x: f64, z: f64, to: Motion) bool {
    const off = park.map.wrapPi(std.math.atan2(x - d.x, z - d.z) - d.heading);
    if (@abs(off) < wide) return false;
    // Its motion to the hunter's left or right.
    const across = to.x * @cos(d.heading) - to.z * @sin(d.heading);
    return across * off > 0;
}

/// How fast the gap to prey at (x, z) shrinks, in m/s. Less than 0 as it grows.
pub fn closing(d: *const an.Dino, x: f64, z: f64, to: Motion) f64 {
    const dx = x - d.x;
    const dz = z - d.z;
    const gap = @max(1e-6, an.hyp(dx, dz));
    return ((d.speed * @sin(d.heading) - to.x) * dx + (d.speed * @cos(d.heading) - to.z) * dz) / gap;
}

/// How fast a chase uses up a hunter's patience, 1 for a fair one.
pub fn toll(b: *const Batch, d: *const an.Dino, p: *const Plan, prey: Target) f64 {
    return wear(d, p, prey.x, prey.z, motion(b, prey), an.Ground.now().clear(d.x, d.z, prey.x, prey.z));
}

/// The same for anything at (x, z), the player on foot too. `straight` when
/// the hunter can go straight at it.
pub fn wear(d: *const an.Dino, p: *const Plan, x: f64, z: f64, to: Motion, straight: bool) f64 {
    // The way round a wood or a pond says nothing about who is faster.
    if (to.speed < moving or !straight) return 1;
    // Nor does prey that dodges round its jaws.
    if (an.hyp(x - d.x, z - d.z) < d.head_front + jaws_m) return 1;
    const gain = closing(d, x, z, to);
    if (gain < -even) return losing;
    if (gain <= even) return holding;
    const left = an.hyp(x - d.x, z - d.z) / gain;
    if (left <= soon_s) return winning;
    // It knows its own breath: at a sprint it gains, at a run it would not.
    const sprint = (1 - p.spent) * breath.sprint_s;
    if (rest.sprinting(d) and left > sprint and d.speed / an.SPRINT - to.speed <= even) return holding;
    return 1;
}

/// Seconds before it hunts again. One that gave up early has its breath
/// left and is ready sooner.
pub fn recovery(p: *const Plan) f64 {
    return std.math.lerp(@import("stalking.zig").regroup_s, rules.hunt_rest, p.spent);
}

test {
    _ = @import("chase_test.zig");
}
