//! How a stalking species closes on its prey: from downwind, behind hills
//! and trees, frozen while the prey looks its way. The rush, the chase and
//! the kill stay in hunting.zig. Species opt in with `Profile.stalks`.
const std = @import("std");
const park = @import("park");
const Routine = @import("behavior.zig").Routine;
const hunting = @import("hunting.zig");
const SpeciesId = @import("ecology.zig").SpeciesId;
const Batch = @import("dinos.zig").DinoBatch;
const herd = @import("herd.zig");
const water = @import("../wildlife/wild_water.zig");
const an = park.animals;
const sp = park.spatial;
const senses = park.senses;

/// Seconds a hunter creeps before it rushes from wherever it is.
pub fn patience(kind: SpeciesId) f64 {
    return if (kind.profile().stalks) 100 else 45;
}

/// A stalker spotted farther off than this lets the prey go.
pub const lost_m = 30.0;
/// Seconds before it looks for prey again.
pub const regroup_s = 15.0;

/// This stalk is over too far from the prey for a rush to be worth it.
pub fn hopeless(self: *const Routine, prey: hunting.Target, dt: f64) bool {
    const kind = self.plan.wild.kind;
    if (!self.d.has(sp.STALKING) or !kind.profile().stalks) return false;
    return (prey.fleeing or self.plan.timer + dt >= patience(kind)) and prey.distance(self.d) > lost_m;
}

/// Inside this distance it goes straight in.
const straight_m = 19.0;
/// Watched from nearer than this it charges instead of freezing.
const charge_m = 20.0;
/// How much of an ordinary creeping hunter a low, slow stalker shows.
const low_seen = 0.8;
/// A stalker that freezes shows at this share of its creeping distance.
const still_seen = 0.6;

/// The share of the sight radius at which a hunter's bearing shows: all of
/// it running, less creeping, and less again low, still or among trees.
pub fn shows(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!d.has(sp.STALKING)) return 1;
    var seen: f64 = b.kernel.tune.Dinosaur_STALK_SEEN;
    if (b.plans[i].wild.kind.profile().stalks) seen *= low_seen;
    if (d.speed < 0.05) seen *= still_seen;
    const m = an.Ground.now().m;
    const c = m.cellOf(d.x, d.z);
    if (m.treeFraction(c.x, c.z, 1) > 0.3) seen *= 0.75;
    return seen;
}
/// It freezes when watched from nearer than this.
const freeze_m = 45.0;

const Prey = struct { heading: f64, eye: f64, watching: bool };

/// A lifted head turned its way, with nothing between.
fn seenBy(self: *const Routine, x: f64, z: f64, eye: Prey) bool {
    const d = self.d;
    return eye.watching and senses.facing(eye.heading, d.x - x, d.z - z) == 1 and
        self.g.m.sight(senses.point(x, eye.eye, z), senses.point(d.x, d.y + d.girth, d.z)) > 0.3;
}

/// The prey or one of its herd is looking this way.
fn watched(self: *const Routine, prey: hunting.Target, eye: Prey) bool {
    if (prey.distance(self.d) < freeze_m and seenBy(self, prey.x, prey.z, eye)) return true;
    if (prey.kind != .quarry) return false;
    const b = self.turn.batch;
    const species = b.plans[prey.row].wild.species;
    var near = b.kernel.index.near(self.d.x, self.d.z, freeze_m);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == prey.row or entry.flags & (sp.DEAD | sp.CARRIED | sp.CARNIVORE) != 0) continue;
        if (b.plans[entry.row()].wild.species != species) continue;
        const q = b.kernel.dinoRow(entry.row());
        if (q.state != an.DS.DS_WATCH or an.hyp(q.x - self.d.x, q.z - self.d.z) >= freeze_m) continue;
        if (seenBy(self, q.x, q.z, .{ .heading = herd.eyes(b, entry.row()), .eye = q.y + water.head(&b.plans[entry.row()], q), .watching = true })) return true;
    }
    return false;
}

fn look(self: *const Routine, prey: hunting.Target) Prey {
    const b = self.turn.batch;
    if (prey.kind == .quarry) {
        const q = b.kernel.dinoRow(prey.row);
        return .{ .heading = herd.eyes(b, prey.row), .eye = q.y + water.head(&b.plans[prey.row], q), .watching = q.state == an.DS.DS_WATCH };
    }
    const a = b.kernel.stockRow(prey.row);
    return .{ .heading = a.heading, .eye = a.y + 0.8, .watching = a.state == an.ST.ST_WATCH };
}

/// One step of the approach. False leaves the ordinary route to the prey.
pub fn approach(self: *Routine, prey: hunting.Target, thinking: bool) !bool {
    const d = self.d;
    const p = self.plan;
    if (!p.wild.kind.profile().stalks) return false;
    const gap = prey.distance(d);
    const eye = look(self, prey);
    if (watched(self, prey, eye)) {
        // Found out this near, it goes at once.
        if (gap < charge_m) {
            prey.spring(self.turn.batch, d, p);
            return false;
        }
        p.route.clear();
        p.goal = -1;
        return true;
    }
    if (gap < straight_m) return false;
    if (!p.route.empty()) {
        if (!thinking) return true;
        // Keep to a chosen post while it still leads closer.
        if (p.goal >= 0) {
            const at = self.center(p.goal);
            const left = an.hyp(at.x - prey.x, at.z - prey.z);
            if (p.goal != prey.cell and left > 8 and left < gap) return true;
        }
    }
    if (self.turn.searches == 0) return true;
    const goal = post(self, prey, eye, gap) orelse return false;
    const elapsed = p.timer;
    if (!try self.routeTo(goal, .hunt)) return false;
    p.timer = elapsed;
    return true;
}

/// Another member of the herd can stand closer than the one it picked, and
/// would see it first. It goes for that one instead, at once if it already
/// is within reach of a rush.
pub fn nearer(self: *Routine, prey: hunting.Target) hunting.Target {
    const d = self.d;
    const p = self.plan;
    if (!d.has(sp.STALKING) or !p.wild.kind.profile().stalks) return prey;
    const other = hunting.nearest(self.turn.batch, d, p, self.region) orelse return prey;
    if (!other.living() or other.fleeing or (other.kind == prey.kind and other.row == prey.row) or
        other.distance(d) > prey.distance(d) - 4) return prey;
    other.choose(d, p);
    if (!d.has(sp.STALKING)) other.spring(self.turn.batch, d, p);
    return other;
}

/// The best place to creep to next, closer to the prey than now: near on
/// foot, out of its scent and sight, and among trees.
fn post(self: *Routine, prey: hunting.Target, eye: Prey, gap: f64) ?i32 {
    const d = self.d;
    const m = self.g.m;
    const wind = self.turn.batch.kernel.env.wind;
    const bearing = std.math.atan2(d.x - prey.x, d.z - prey.z);
    const nose = 40.0;
    var best: ?i32 = null;
    var low = std.math.inf(f64);
    for ([_]f64{ 0.75, 0.5 }) |share| {
        const ring = @max(14, gap * share);
        for ([_]f64{ 0, 0.35, -0.35, 0.7, -0.7, 1.1, -1.1 }) |turn| {
            const x = prey.x + ring * @sin(bearing + turn);
            const z = prey.z + ring * @cos(bearing + turn);
            const at = m.cellOf(x, z);
            if (m.regionOf(at.x, at.z) != self.region) continue;
            const cell: i32 = @intCast(m.index(at.x, at.z));
            if (self.refuses(cell)) continue;
            const c = self.center(cell);
            const dx = prey.x - c.x;
            const dz = prey.z - c.z;
            const left = @max(1, an.hyp(dx, dz));
            const y = m.groundY(c.x, c.z) + d.girth;
            var cost = (an.hyp(c.x - d.x, c.z - d.z) + left) / gap;
            cost += 1.5 * @min(1, senses.scentRange(wind, dx, dz, left, nose) / left);
            cost += m.sight(senses.point(prey.x, eye.eye, prey.z), senses.point(c.x, y, c.z)) * senses.facing(eye.heading, -dx, -dz);
            cost -= 0.4 * @min(1, m.treeFraction(at.x, at.z, 1) * 3);
            if (cost < low) {
                low = cost;
                best = cell;
            }
        }
    }
    return best;
}
