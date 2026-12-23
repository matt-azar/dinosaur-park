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
    if (to.speed < moving or gap <= jaws_m or gap > far_m) return null;
    const pace = @max(d.speed, d.run);
    var time: f64 = 0;
    for (0..4) |_| time = @min(ahead_s, an.hyp(x + to.x * time - d.x, z + to.z * time - d.z) / pace);
    time *= share * @min(1, (gap - jaws_m) / (fade_m - jaws_m));
    const g = an.Ground.now();
    // Prey that is running at a fence or a shore has to turn before it.
    for ([_]f64{ 1, 0.5 }) |part| {
        const ax = x + to.x * time * part;
        const az = z + to.z * time * part;
        if (g.regionOf(ax, az) == region and g.clear(x, z, ax, az) and open(d, ax, az)) return .{ ax, az };
    }
    return null;
}

/// Whether it can run straight there: the walker agrees that no fence is in
/// the way.
pub fn open(d: *const an.Dino, x: f64, z: f64) bool {
    const g = an.Ground.now();
    return g.clear(d.x, d.z, x, z) and !an.Animals.fencedWay(g, d.x, d.z, x, z);
}

/// How fast the gap shrinks, in m/s. Less than 0 as it grows.
pub fn closing(d: *const an.Dino, prey: Target, to: Motion) f64 {
    const dx = prey.x - d.x;
    const dz = prey.z - d.z;
    const gap = @max(1e-6, an.hyp(dx, dz));
    return ((d.speed * @sin(d.heading) - to.x) * dx + (d.speed * @cos(d.heading) - to.z) * dz) / gap;
}

/// How fast a chase uses up a hunter's patience, 1 for a fair one.
pub fn toll(b: *const Batch, d: *const an.Dino, p: *const Plan, prey: Target) f64 {
    const to = motion(b, prey);
    // The way round a wood or a pond says nothing about who is faster.
    if (to.speed < moving or !an.Ground.now().clear(d.x, d.z, prey.x, prey.z)) return 1;
    const gain = closing(d, prey, to);
    if (gain < -even) return losing;
    if (gain <= even) return holding;
    const left = prey.distance(d) / gain;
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
