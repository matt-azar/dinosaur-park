//! A hunter's bite (Matt, 2026-12-22: "I want the bites to drive the
//! damage"). Prey loses health only when jaws close on it. The hunter runs
//! until its snout is at the nearest part of the body, snaps
//! (`strike.start`, the same move a played animal makes), and the wound
//! lands at `strike.impact` of the snap if the body is still there. After a
//! snap it draws breath before the next. `dino_rig` aims the jaws at the
//! same point of the body (`spot`).
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const eco = @import("ecology.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const ai = @import("behavior.zig");
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const strike = @import("strike.zig");
const rivalry = @import("rivalry.zig");
const chase = @import("chase.zig");
const clock = @import("../../integration/clock.zig");
const people = @import("hunting_owner.zig");

/// Between two bites, as a share of the snap itself.
const breath = 0.5;
/// From this near it runs at the animal itself and leaves its route.
const rush_m = 14.0;
/// It turns its head this far to bite: the cosine to its heading.
const turn = 0.35;
/// This near, it backs off if it can't turn to its prey.
const cramped_m = 3.0;

/// Seconds of its attack (the catalog's damage a second) in one bite. The
/// time between bites counts, so steady contact costs what it always has.
pub fn seconds(kind: eco.SpeciesId) f64 {
    return eco.Bite.period(kind) * (1 + breath);
}

/// What one bite of this hunter takes, in the catalog's health.
pub fn force(d: *const an.Dino, p: *const Plan) f64 {
    return p.attack * (0.4 + 0.6 * d.growth) * seconds(p.wild.kind);
}

/// The nearest part of a body to a hunter's jaws, and how far that is from
/// the base of its neck.
pub const Spot = struct { x: f64, z: f64, distance: f64 };

/// Where the neck leaves the body: the head turns about this point.
fn neck(d: *const an.Dino) [2]f64 {
    return .{ d.x + @sin(d.heading) * d.neck_at, d.z + @cos(d.heading) * d.neck_at };
}

/// Where its head hovers over what is right in front of it: half a neck
/// out. From here the nearest part of prey pressed against its chest is in
/// front of the neck and not behind it.
fn jaws(d: *const an.Dino, p: *const Plan) [2]f64 {
    const out = d.neck_at + 0.5 * reach(d, p);
    return .{ d.x + @sin(d.heading) * out, d.z + @cos(d.heading) * out };
}

fn measured(d: *const an.Dino, at: [2]f64) Spot {
    const from = neck(d);
    return .{ .x = at[0], .z = at[1], .distance = an.hyp(from[0] - at[0], from[1] - at[1]) };
}

/// The point nearest `from` in a body `half` wide from `back`
/// to `front` of its middle, along its heading.
fn nearest(from: [2]f64, x: f64, z: f64, heading: f64, back: f64, front: f64, half: f64) [2]f64 {
    const fx = @sin(heading);
    const fz = @cos(heading);
    const along = std.math.clamp((from[0] - x) * fx + (from[1] - z) * fz, -back, front);
    const cx = x + fx * along;
    const cz = z + fz * along;
    const gap = an.hyp(from[0] - cx, from[1] - cz);
    const edge = @min(half, gap);
    const k = if (gap > 1e-6) edge / gap else 0;
    return .{ cx + (from[0] - cx) * k, cz + (from[1] - cz) * k };
}

/// Where this hunter's jaws meet the animal: its flank, neck or rump, or
/// the thick half of its tail when they reach no farther.
pub fn spot(b: *const Batch, d: *const an.Dino, p: *const Plan, row: usize, stock: bool) Spot {
    const from = jaws(d, p);
    if (stock) {
        const a = b.kernel.stockRow(row);
        const size = std.math.lerp(b.kernel.tune.Stock_YOUNG_SIZE, 1.0, a.growth);
        return measured(d, nearest(from, a.x, a.z, a.heading, 0.5 * size, 0.5 * size, 0.25 * size));
    }
    const f = b.kernel.dinoRow(row);
    // Without a mapped body, a circle.
    if (f.trunk_front <= 0) return measured(d, nearest(from, f.x, f.z, f.heading, 0, 0, @max(0.5, f.girth)));
    const trunk = measured(d, nearest(from, f.x, f.z, f.heading, f.trunk_back, f.trunk_front, f.trunk_half));
    const tail = 0.5 * f.tail_back;
    if (tail <= f.trunk_back or trunk.distance <= reach(d, p) + lunge(d, p)) return trunk;
    return measured(d, nearest(from, f.x, f.z, f.heading, tail, f.trunk_front, f.trunk_half));
}

/// From the base of a hunter's neck to its snout.
fn reach(d: *const an.Dino, p: *const Plan) f64 {
    return if (d.head_front > d.neck_at) d.head_front - d.neck_at else 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
}

/// How far the body lunges after the head in a snap.
fn lunge(d: *const an.Dino, p: *const Plan) f64 {
    return 0.2 + 0.25 * reach(d, p);
}

/// In front of it, or so near its throat that it only has to bite down.
fn ahead(d: *const an.Dino, p: *const Plan, at: Spot) bool {
    if (at.distance < 0.3 * reach(d, p)) return true;
    const from = neck(d);
    const dx = at.x - from[0];
    const dz = at.z - from[1];
    return dx * @sin(d.heading) + dz * @cos(d.heading) >= turn * an.hyp(dx, dz);
}

/// The body of a person or a swimming animal (`hunting_owner.Traveler`),
/// round and half a meter wide.
pub fn person(d: *const an.Dino, p: *const Plan, x: f64, z: f64) Spot {
    return measured(d, nearest(jaws(d, p), x, z, 0, 0, 0, 0.25));
}

/// A fence keeps the body from turning any farther to `at`. It bites past
/// its shoulder then, or prey would be safe beside it.
fn cornered(d: *const an.Dino, at: Spot) bool {
    const diff = aside(d, at);
    // One tick's turn: a neck that must bend can stop that and not a wider one.
    const most = an.Animals.turnCap(d, true, 0) / clock.HZ;
    const step = std.math.clamp(diff, -most, most);
    if (@abs(step) < 1e-3) return false;
    var body = d.*;
    ai.orient(an.Ground.now(), &body, d.heading + step);
    return @abs(park.map.wrapPi(body.heading - d.heading)) < 0.1 * @abs(step);
}

/// Whether the jaws can get to `at` at all, its longest lunge away.
pub fn holds(d: *const an.Dino, p: *const Plan, at: Spot) bool {
    return can(d, p, at, 1.25 * lunge(d, p));
}

fn can(d: *const an.Dino, p: *const Plan, at: Spot, far: f64) bool {
    if (at.distance <= reach(d, p) + far and ahead(d, p, at)) return true;
    // Bent round, its neck reaches as far from the body to the side as in front.
    return round(d, p, at, far) and cornered(d, at);
}

/// Near enough to reach once it has turned to it.
fn round(d: *const an.Dino, p: *const Plan, at: Spot, far: f64) bool {
    return an.hyp(at.x - d.x, at.z - d.z) <= d.neck_at + reach(d, p) + far;
}

/// How far to the side of its heading that is.
fn aside(d: *const an.Dino, at: Spot) f64 {
    return park.map.wrapPi(std.math.atan2(at.x - d.x, at.z - d.z) - d.heading);
}

/// A step straight back, for room to turn. False if there is none.
fn backOff(g: an.Ground, d: *an.Dino, dt: f64) bool {
    var shapes: [3]park.map.Shape = undefined;
    const body = an.Animals.bodyOf(d, &shapes);
    var fences: park.map.Fences = .{};
    const step = 0.6 * d.walk * dt;
    const x = d.x - step * @sin(d.heading);
    const z = d.z - step * @cos(d.heading);
    if (!g.clear(d.x, d.z, x, z)) return false;
    an.Animals.fencesNear(g, d, body, step, &fences);
    return an.Animals.bodyTo(g, d, body, &fences, x, z, d.heading) > 0.1;
}

/// Near enough that it only has to turn.
pub fn within(d: *const an.Dino, p: *const Plan, at: Spot) bool {
    return at.distance <= reach(d, p);
}

/// Whether a snap that starts now would close on the animal.
pub fn inReach(b: *const Batch, d: *const an.Dino, p: *const Plan, row: usize, stock: bool) bool {
    return touches(d, p, spot(b, d, p, row, stock));
}

pub fn touches(d: *const an.Dino, p: *const Plan, at: Spot) bool {
    return an.Ground.now().clear(d.x, d.z, at.x, at.z) and can(d, p, at, lunge(d, p));
}

/// The hunter snaps at `x, z` if it has got its breath back. True if it did.
pub fn snap(b: *Batch, row: usize, x: f64, z: f64) bool {
    const d = b.kernel.dinoRow(row);
    const manual = &b.plans[row].wild.manual;
    return manual.action == .none and manual.remaining <= 0 and
        strike.start(manual, x - d.x, z - d.z, d.heading, strike.period(b, row));
}

/// The pause after a bite, kept in the idle move's `remaining`.
pub fn rest(b: *const Batch, row: usize) eco.Manual {
    return .{ .remaining = breath * strike.period(b, row) };
}

/// The jaws close. True if this was a hunter's or a rival's bite, whether
/// or not it landed. Any other blow is `strike.defend`'s.
pub fn land(t: *ai.Turn, row: usize) !bool {
    const b = t.batch;
    const d = b.kernel.dinoRow(row);
    const p = &b.plans[row];
    if (!d.has(sp.CARNIVORE)) return false;
    if (people.after(&b.ecology.traveler, d)) {
        // The owner, or a played animal in the water (`hunting_owner.contact`).
        b.ecology.traveler.bites.set(row);
        return true;
    }
    switch (ai.state(d)) {
        .hunt => {
            const prey = hunting.current(b, d, hunting.any) orelse return true;
            if (!prey.living()) return true;
            const stock = prey.kind == .alive;
            // It holds on to what it has its teeth in a little farther out
            // than it starts a snap.
            const at = spot(b, d, p, prey.row, stock);
            if (!holds(d, p, at) or !an.Ground.now().clear(d.x, d.z, at.x, at.z)) return true;
            const hold = seconds(p.wild.kind);
            const killed = if (stock) prey.bite(b, d, p, hold) else damage.bite(b, row, prey.row, hold);
            if (killed and stock) {
                t.stats.kills += 1;
                p.wild.kills +|= 1;
            }
            return true;
        },
        .fight => {
            const i: usize = if (d.skip >= 0) @intFromFloat(d.skip) else return true;
            const f = b.kernel.dinoAt(@intCast(i)) orelse return true;
            if (f.has(sp.DEAD | sp.CARRIED) or an.hyp(f.x - d.x, f.z - d.z) > d.girth + f.girth + 3) return true;
            const blow = rivalry.strength(b, row) * seconds(p.wild.kind);
            if (damage.hurt(b, i, blow, row)) {
                var self = ai.Routine.init(t, row, b.kernel.dino_region.items[row], park.world.get().tick);
                try rivalry.resolve(&self, i);
            } else damage.recoil(b, i, blow / damage.health(b, i), d.x, d.z);
            return true;
        },
        else => return false,
    }
}

/// Living prey it runs at and leaves its route for: the nearest part of the
/// body, how that runs now, and where to run to meet it. `x, z` is its middle.
const Quarry = struct { at: Spot, x: f64, z: f64, away: chase.Motion, to: [2]f64 };

/// Prey that is near with a clear way there, or that runs over open ground
/// it can cut across (`chase.aim`). Before that it follows its route.
pub fn quarry(b: *Batch, row: usize) ?Quarry {
    const d = b.kernel.dinoRow(row);
    const p = &b.plans[row];
    if (d.has(sp.STALKING)) return null;
    const who = &b.ecology.traveler;
    // The player on foot is run down like any other prey, but not from the
    // far side of a fence they stand against.
    if (who.chasers.isSet(row)) return if (!an.Ground.now().clear(d.x, d.z, who.x, who.z)) null else meet(b, row, person(d, p, who.x, who.z), who.x, who.z, who.motion);
    const prey = hunting.current(b, d, hunting.any) orelse return null;
    if (!prey.living()) return null;
    return meet(b, row, spot(b, d, p, prey.row, prey.kind == .alive), prey.x, prey.z, chase.motion(b, prey));
}

fn meet(b: *const Batch, row: usize, at: Spot, x: f64, z: f64, away: chase.Motion) ?Quarry {
    const d = b.kernel.dinoRow(row);
    const p = &b.plans[row];
    const g = an.Ground.now();
    const gap = at.distance - reach(d, p);
    const region = b.kernel.dino_region.items[row];
    if (chase.aim(d, region, at.x, at.z, gap, away)) |to| return .{ .at = at, .x = x, .z = z, .away = away, .to = to };
    if (gap > rush_m or g.regionOf(at.x, at.z) != region) return null;
    // Stopped beside it, it needs no room to run in, only to turn.
    if (!chase.open(d, at.x, at.z) and !(d.speed < 0.5 and round(d, p, at, 0) and g.clear(d.x, d.z, at.x, at.z))) return null;
    return .{ .at = at, .x = x, .z = z, .away = away, .to = .{ at.x, at.z } };
}

/// Close to its prey a hunter runs straight at the nearest part of the
/// body, ahead of one that runs, and pulls up with its jaws there, at the
/// prey's own pace. True when
/// it has moved this way and needs no route.
pub fn close(b: *Batch, row: usize, run: u32, dt: f64) bool {
    const k = b.kernel;
    const d = k.dinoRow(row);
    const p = &b.plans[row];
    const target = quarry(b, row) orelse return false;
    const at = target.at;
    const gap = at.distance - reach(d, p);
    const g = an.Ground.now();
    p.route.clear();
    const away = target.away;
    const yaw = std.math.atan2(at.x - d.x, at.z - d.z);
    const closing = d.speed - away.x * @sin(yaw) - away.z * @cos(yaw);
    if (gap < cramped_m and !can(d, p, at, lunge(d, p)) and !ahead(d, p, at) and cornered(d, at) and backOff(g, d, dt)) {
        b.stand(row);
        return true;
    }
    // Near enough, or on top of it: stand and turn to it. So it does if it
    // came to a stop beside it, where the walker would push at a fence,
    // unless it is on its way round to where it can reach.
    const stopped = gap < cramped_m and d.speed < 0.5 and !ahead(d, p, at) and
        (round(d, p, at, 0) or !k.footwork.items[row].active());
    if (gap <= 0 or stopped or an.hyp(at.x - d.x, at.z - d.z) < 1.3) {
        const most = an.Animals.turnCap(d, true, d.speed) * dt;
        ai.orient(g, d, d.heading + std.math.clamp(park.map.wrapPi(yaw - d.heading), -most, most));
        b.stand(row);
        return true;
    }
    const brake = 6.0; // m/s2, about what the walker manages
    const go = if (gap <= rush_m and closing > 0 and closing * closing > 2 * brake * gap) 0 else run;
    // The walker measures headway by the distance to its waypoint, which here
    // runs ahead of it. Nearer the prey is headway enough, unless others
    // hold it up: then the walker has to count, to squeeze past them.
    const leads = target.to[0] != at.x or target.to[1] != at.z;
    if (leads and d.shy_x == 0 and d.shy_z == 0 and chase.closing(d, target.x, target.z, away) > chase.even) d.best = 0;
    p.route.pts.push(.{ .x = @floatCast(target.to[0]), .z = @floatCast(target.to[1]) });
    b.go(row, go);
    return true;
}

test {
    _ = @import("bite_test.zig");
}
