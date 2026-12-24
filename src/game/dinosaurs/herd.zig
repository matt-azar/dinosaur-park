//! Contact decisions are local to the animal's spatial neighborhood. The
//! census supplies the herd center and identities even on widely spaced trips.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const ai = @import("behavior.zig");
const lurker = @import("../wildlife/lurker.zig");
const Routine = ai.Routine;
const companions = @import("companions.zig");
const rivalry = @import("rivalry.zig");
const territory = @import("territory.zig");
const brood = @import("brood.zig");
const damage = @import("dino_damage.zig");
const flight = @import("../wildlife/wild_flight.zig");
const outsized = @import("outsized.zig");
const risk = @import("risk.zig");
const memory = @import("memory.zig");
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;
const Batch = @import("dinos.zig").DinoBatch;
const Plan = @import("dinos.zig").Plan;
const Nest = @import("ecology.zig").Nest;
const state = ai.state;
const pause = ai.pause;

fn distance(a: *const an.Dino, b: *const an.Dino) f64 {
    return an.hyp(a.x - b.x, a.z - b.z);
}

fn target(self: *Routine) ?usize {
    const d = self.d;
    if (d.skip < 0) return null;
    const i: usize = @intFromFloat(d.skip);
    const f = self.turn.batch.kernel.dinoAt(@intCast(i)) orelse return null;
    if (f.has(sp.DEAD | sp.CARRIED) or self.g.regionOf(f.x, f.z) != self.region) return null;
    return i;
}

pub fn to(self: *Routine, x: f64, z: f64, action: ai.State) !bool {
    const g = self.g;
    const cx = g.cellOf(x);
    const cz = g.cellOf(z);
    if (g.regionAt(cx, cz) != self.region) return false;
    return self.routeTo(@intCast(g.m.index(cx, cz)), action);
}

fn flee(self: *Routine, foe: *const an.Dino) !bool {
    return fleeFrom(self, foe.x, foe.z);
}

/// Which way it bolts from (x, z), by `Profile.flight`.
pub fn flightHeading(self: *const Routine, x: f64, z: f64) f64 {
    const d = self.d;
    const w = &self.plan.wild;
    const away = std.math.atan2(d.x - x, d.z - z);
    switch (w.kind.profile().flight) {
        .away => return away,
        // Up to 40 degrees to a side of its own.
        .scatter => return away + (@mod(d.number * 0.618034, 1) - 0.5) * 1.4,
        // The way the middle of the herd would run, unless that leads one
        // off to the side across the hunter's path.
        .together => {
            if (w.group_size < 2 or an.hyp(w.center_x - d.x, w.center_z - d.z) > 45 or
                an.hyp(w.center_x - x, w.center_z - z) < 8) return away;
            const off = park.map.wrapPi(std.math.atan2(w.center_x - x, w.center_z - z) - away);
            return away + std.math.clamp(off, -0.9, 0.9);
        },
    }
}

/// The farthest place on open ground it can run straight to, more or less
/// along `heading`. Straight away from the danger there may be water, a fence
/// or trees, and the way round them can lead back into its jaws.
fn openGround(self: *Routine, heading: f64) ?i32 {
    const d = self.d;
    const g = self.g;
    const cell = g.cell();
    const limits: [3]f64 = if (self.turn.batch.kernel.env.reserve) .{ 18 * cell, 12 * cell, 7.5 * cell } else .{ 24, 16, 10 };
    // Of two ways as good, each animal has its own.
    const side: f64 = if (@mod(d.number, 2) == 0) 0.4 else -0.4;
    var best: f64 = 0;
    var goal: ?i32 = null;
    for ([_]f64{ 0, 1, -1, 2, -2, 3, -3 }) |turn| {
        const a = heading + turn * side;
        for (limits) |reach| {
            const cx = g.cellOf(d.x + reach * @sin(a));
            const cz = g.cellOf(d.z + reach * @cos(a));
            const score = reach * @cos(turn * side);
            if (score <= best) continue;
            if (g.regionAt(cx, cz) != self.region) continue;
            const site: i32 = @intCast(g.m.index(cx, cz));
            const at = self.center(site);
            if (self.refuses(site) or !g.clear(d.x, d.z, at.x, at.z)) continue;
            best = score;
            goal = site;
            break;
        }
    }
    return goal;
}

/// Which way animal `i` would bolt from a hunter at (x, z), as far as a
/// packmate watching it can tell.
pub fn bolts(turn: *ai.Turn, i: usize, region: i32, x: f64, z: f64) f64 {
    var self = Routine.init(turn, i, region, park.world.get().tick);
    const heading = flightHeading(&self, x, z);
    const at = self.center(openGround(&self, heading) orelse return heading);
    return std.math.atan2(at.x - self.d.x, at.z - self.d.z);
}

/// Its way to `site`, over open ground, as one straight run. From cell to
/// cell it would slow down at each bend, while the hunter runs straight at it.
fn straighten(self: *Routine, site: i32) void {
    const d = self.d;
    const route = &self.plan.route;
    const end = self.center(site);
    const count: usize = @intFromFloat(@max(1, @floor(an.hyp(end.x - d.x, end.z - d.z) / 4)));
    if (count > route.left()) return;
    route.clear();
    for (1..count + 1) |i| {
        const part = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(count));
        route.pts.push(.{
            .x = @floatCast(std.math.lerp(d.x, end.x, part)),
            .z = @floatCast(std.math.lerp(d.z, end.z, part)),
        });
    }
}

/// How near a hunter still counts as on its heels.
const chase_m = 40;

/// The nearest hunter still running after this animal.
fn pursuer(self: *const Routine) ?*const an.Dino {
    const d = self.d;
    const b = self.turn.batch;
    var best: ?*const an.Dino = null;
    var gap: f64 = chase_m;
    var near = b.kernel.index.near(d.x, d.z, gap);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.CARNIVORE | sp.DEAD | sp.CARRIED) != sp.CARNIVORE) continue;
        const f = b.kernel.dinoRow(entry.row());
        if (state(f) != .hunt or f.has(sp.STALKING | sp.AFTER_STOCK) or f.skip != @as(f64, @floatFromInt(self.id)) or distance(d, f) >= gap) continue;
        gap = distance(d, f);
        best = f;
    }
    return best;
}

/// Whether the way it has set out on leads back past the danger at (x, z).
fn runsInto(self: *const Routine, x: f64, z: f64) bool {
    const route = &self.plan.route;
    const near = 0.7 * an.hyp(self.d.x - x, self.d.z - z);
    for (0..route.left()) |i| {
        const at = route.get(i);
        if (an.hyp(at.x - x, at.z - z) < near) return true;
    }
    return false;
}

pub fn fleeFrom(self: *Routine, x0: f64, z0: f64) !bool {
    return fleeAlong(self, x0, z0, flightHeading(self, x0, z0));
}

/// Runs from the danger at (x0, z0), more or less along `heading`.
fn fleeAlong(self: *Routine, x0: f64, z0: f64, heading: f64) !bool {
    const d = self.d;
    const w = &self.plan.wild;
    if (self.region < 0) return false;
    // One that can take off needs no way out over the ground.
    if (!flight.ready(self.turn.batch, self.id)) {
        if (openGround(self, heading)) |site| if (try self.routeTo(site, .flee)) {
            self.plan.timer = 6;
            straighten(self, site);
            return true;
        };
    }
    const reserve = self.turn.batch.kernel.env.reserve;
    if (reserve) {
        // Already on a good way out, it keeps to that.
        if (state(d) == .flee and !self.plan.route.empty() and !runsInto(self, x0, z0)) return true;
        const here = self.g.m.cellOf(d.x, d.z);
        // As in Dinosaur._flee_from, try the open line directly away
        // before looking for a sideways exit around the far bank.
        const dx = @sin(heading);
        const dz = @cos(heading);
        for ([_]f64{ 18, 12, 7.5 }) |radius| {
            const cx = @as(i32, @intCast(here.x)) + @as(i32, @intFromFloat(@round(radius * dx)));
            const cz = @as(i32, @intCast(here.z)) + @as(i32, @intFromFloat(@round(radius * dz)));
            if (self.g.regionAt(cx, cz) != self.region) continue;
            if (!try self.routeTo(@intCast(self.g.m.index(cx, cz)), .flee)) continue;
            if (self.plan.wild.airborne or !runsInto(self, x0, z0)) return true;
            // Cornered, it stands and faces the danger, unless there is
            // another way out.
            watchAt(self, x0, z0);
        }
    }
    const limit: f64 = if (d.growth < 0.5) 14 else 24;
    var goal: ?i32 = null;
    var top = an.hyp(d.x - x0, d.z - z0);
    for (0..14) |i| {
        const a = heading + self.rng.range(-1.25, 1.25);
        const reach = if (i < 7) limit else limit * 0.5;
        const x = d.x + reach * @sin(a);
        const z = d.z + reach * @cos(a);
        const cx = self.g.cellOf(x);
        const cz = self.g.cellOf(z);
        if (self.g.regionAt(cx, cz) != self.region) continue;
        const site: i32 = @intCast(self.g.m.index(cx, cz));
        if (self.refuses(site)) continue;
        var score = an.hyp(x - x0, z - z0);
        if (w.group_size > 1) score -= @min(4, an.hyp(x - w.center_x, z - w.center_z) * 0.06);
        if (score > top) {
            top = score;
            goal = site;
        }
    }
    if (goal) |site| {
        if (!try self.routeTo(site, .flee)) return false;
        if (reserve and !w.airborne and runsInto(self, x0, z0)) {
            watchAt(self, x0, z0);
            return false;
        }
        self.plan.timer = 6;
        return true;
    }
    return false;
}

/// Only a second-hand alarm is screened by a guard. A direct hit or
/// nearby noise still startles the animal that experienced it.
pub fn warned(self: *Routine, x: f64, z: f64) !bool {
    const d = self.d;
    if (d.armed != 0 and d.growth > 0.7) return false;
    if ((d.armed != 0 or (d.has(sp.CARNIVORE) and d.growth < 0.6 and self.plan.wild.mother != 0)) and try shelter(self, x, z)) return true;
    return fleeFrom(self, x, z);
}

fn shelter(self: *Routine, x: f64, z: f64) !bool {
    const d = self.d;
    const b = self.turn.batch;
    var guard: ?*const an.Dino = null;
    var near: f64 = 30;
    var adults = b.kernel.index.near(d.x, d.z, near);
    while (adults.next()) |entry| {
        if (entry.kind() != sp.DINO) continue;
        const i = entry.row();
        if (i == self.id or b.plans[i].wild.species != self.plan.wild.species) continue;
        const candidate = b.kernel.dinoRow(i);
        if (d.has(sp.CARNIVORE)) {
            if (candidate.number != @as(f64, @floatFromInt(self.plan.wild.mother))) continue;
        } else if (candidate.armed == 0) continue;
        if (candidate.growth <= 0.7 or candidate.has(sp.DEAD | sp.CARRIED | sp.GONE) or
            state(candidate) == .sleep or b.plans[i].wild.airborne) continue;
        const gap = distance(d, candidate);
        if (gap >= near or self.g.regionOf(candidate.x, candidate.z) != self.region) continue;
        guard = candidate;
        near = gap;
    }
    const adult = guard orelse return false;
    if (near < 5 + adult.girth) {
        watchAt(self, x, z);
        return true;
    }
    const heading = std.math.atan2(adult.x - x, adult.z - z);
    for ([_]f64{ 3, 1.5, 0 }) |space| {
        const gap = adult.girth + space;
        if (try to(self, adult.x + gap * @sin(heading), adult.z + gap * @cos(heading), .flee)) {
            self.plan.timer = 6;
            return true;
        }
    }
    return false;
}

/// A burning fire protects an exposed owner until a hunter is starving.
/// Members of a night pack can approach the perimeter.
pub fn fireGuards(b: *const @import("dinos.zig").DinoBatch, i: usize, lit: bool) bool {
    return lit and b.kernel.dinoRow(i).hunger < 0.9 and !(b.kernel.env.dark and b.plans[i].wild.kind == .deinonychus);
}

/// How well an animal looks about, less with its head down. One on the
/// watch already looks farther (`alert`).
fn attention(r: *const Routine) f64 {
    return switch (state(r.d)) {
        .eat, .drink, .fish, .doze, .wallow, .bask, .spar => 0.7,
        else => 1,
    };
}

/// How clearly this animal notices a hunter (`senses.exposure`). `sight` is
/// its sight radius now, `nose` the one its scent keeps at night. `open` is
/// what one that neither hides nor hunts shows of itself, and `lurking` what
/// a played ambusher does (`lurker.seen`).
pub fn notice(r: *Routine, fi: usize, open: ?f64, lurking: ?f64, sight: f64, nose: f64) f64 {
    const m = r.g.m;
    const hunter = r.turn.batch.kernel.dinoRow(fi);
    var seen: f64 = 1;
    if (lurking) |share| {
        seen = share * attention(r);
    } else if (open) |share| {
        seen = share;
    } else if (hunter.has(sp.STALKING)) {
        // One on the watch already looks farther (`alert`).
        seen = @import("stalking.zig").shows(r.turn.batch, fi) * attention(r);
    }
    const d = r.d;
    const keen = r.plan.wild.kind.profile().keen;
    return park.senses.exposure(m, r.turn.batch.kernel.env.wind, .{
        .x = d.x,
        .eye = d.y + @import("../wildlife/wild_water.zig").head(r.plan, d),
        .z = d.z,
        .heading = eyes(r.turn.batch, r.id),
        .nose = keen.nose,
        .ears = keen.ears,
    }, lurker.shown(hunter, @min(1, seen)), sight, if (lurking) |share| nose * share else nose);
}

/// A grown tail fighter turns its tail toward a threat this near.
const tail_m = 18.0;
/// It stands this far round from the threat, with its head turned back to
/// keep an eye on it.
const tail_turn = 2.5;

/// It holds its tail toward the carnivore it watches, not toward a guest or
/// a herd mate it looks at.
fn presents(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (state(d) != .watch or d.armed == 0 or d.growth <= 0.7 or p.routine.focus < 0 or
        !@import("ecology.zig").Weapon.of(p.wild.kind).behind()) return false;
    const m = an.Ground.now().m;
    const at = m.cellCenter(@rem(p.routine.focus, m.n), @divTrunc(p.routine.focus, m.n));
    if (an.hyp(at.x - d.x, at.z - d.z) >= tail_m) return false;
    // It may have moved on since the last look.
    var near = b.kernel.index.near(at.x, at.z, 8);
    while (near.next()) |e| {
        if (e.kind() == sp.DINO and e.flags & (sp.CARNIVORE | sp.DEAD | sp.CARRIED | sp.ASLEEP) == sp.CARNIVORE) return true;
    }
    return false;
}

/// The way an animal's eyes point. It is the way it faces, unless its tail
/// is toward the threat it looks back at.
pub fn eyes(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!presents(b, i)) return d.heading;
    const m = an.Ground.now().m;
    const focus = b.plans[i].routine.focus;
    const at = m.cellCenter(@rem(focus, m.n), @divTrunc(focus, m.n));
    return std.math.atan2(at.x - d.x, at.z - d.z);
}

pub fn critical(b: *const @import("dinos.zig").DinoBatch, d: *const an.Dino) bool {
    const limit = b.kernel.tune.Dinosaur_DESPERATE;
    // Godot 0.3.1 desperate() requires growth above 0.3 for hunger and thirst.
    if (!b.kernel.env.reserve) return false;
    return d.growth > 0.3 and (d.hunger > limit or (!d.has(sp.CARNIVORE) and d.thirst > limit));
}

/// Matt, 2026-12-20: "When an undersized carnivore is nearby, they should
/// fight back." A herbivore grown past 0.6 with a body of a tonne or more
/// takes on a carnivore under a tonne and at most a quarter of its own
/// body mass instead of fleeing: a raptor, a grounded Quetzalcoatlus, a
/// young Allosaurus. A grown Allosaurus, Spinosaurus or tyrannosaur is
/// never undersized.
pub const bold_mass = 1000;
/// Seconds after a defense before an animal takes the initiative again.
pub const cool = 20;

pub fn bold(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return !d.has(sp.CARNIVORE) and d.growth > 0.6 and damage.bodyMass(b, i) >= bold_mass;
}

pub fn undersized(b: *const Batch, i: usize, foe: usize) bool {
    const mass = damage.bodyMass(b, foe);
    return bold(b, i) and mass < bold_mass and mass <= 0.25 * damage.bodyMass(b, i);
}

/// How near an undersized carnivore must come before it is charged, body
/// to body from the middle. One that hunts it or its herd: 8 m, up to 12 m
/// for ten tonnes or more. One that only passes: 5 m, up to 7 m (Matt,
/// 2026-12-22: "The deinonychus should have to get closer than 8-12 meters").
pub fn confrontRange(b: *const Batch, i: usize, foe: usize) f64 {
    const heavy = std.math.clamp(damage.bodyMass(b, i) / 10000, 0, 1);
    return if (hunts(b, i, foe)) 8 + 4 * heavy else 5 + 2 * heavy;
}

/// Whether carnivore `foe` is after animal `i` or one of its kind beside
/// it. A played one that comes running counts.
fn hunts(b: *const Batch, i: usize, foe: usize) bool {
    const f = b.kernel.dinoRow(foe);
    if (an.charging(f)) return true;
    if (state(f) != .hunt or f.skip < 0 or f.has(sp.AFTER_STOCK)) return false;
    const prey: usize = @intFromFloat(f.skip);
    if (prey == i) return true;
    return b.plans[prey].wild.species == b.plans[i].wild.species and distance(b.kernel.dinoRow(i), b.kernel.dinoRow(prey)) < 24;
}

/// The share of the time an animal is in a temper to charge a small
/// carnivore that only passes, and how long each spell lasts (Matt,
/// 2026-12-22: "Make big herbivores charge less often"). The spell follows
/// from its number and the clock, so nothing is stored.
pub const temper = 0.67;
pub const temper_s = 60;

/// Whether it would charge this undersized carnivore now.
pub fn provoked(b: *const Batch, i: usize, foe: usize) bool {
    if (hunts(b, i, foe)) return true;
    const world = park.world.get();
    const spell = world.tick / (temper_s * @import("../../integration/clock.zig").HZ);
    var rng = park.rng.at(world.seed, @intFromFloat(b.kernel.dinoRow(i).number), spell, 0x74656d706572);
    return rng.float() < temper;
}

/// Whether a defender keeps after a carnivore that is not hunting: an
/// undersized one still near, or an intruder still near its nest.
fn pressed(self: *Routine, i: usize, gap: f64) bool {
    const b = self.turn.batch;
    const f = b.kernel.dinoRow(i);
    if (state(f) == .flee or b.plans[i].wild.airborne or self.d.health < 0.4) return false;
    // A played animal that struck it (`strike.struck`) is fought while it stays near.
    if (@as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED != 0 and gap < 16) return true;
    if (undersized(b, self.id, i) and gap < confrontRange(b, self.id, i) + 4) return true;
    if (rivalry.givesWay(f) and territory.trespasses(b, self.id, i)) return true;
    return !brood.daunting(b, i, self.id) and brood.intruded(self, f.x, f.z, 6);
}

/// A threat this animal would charge rather than flee: undersized, or a
/// carnivore at its nest it is not daunted by.
fn chargeable(self: *Routine, i: usize) bool {
    const b = self.turn.batch;
    const f = b.kernel.dinoRow(i);
    return undersized(b, self.id, i) or (!brood.daunting(b, i, self.id) and brood.intruded(self, f.x, f.z, 0));
}

/// Seconds between a guard's or a calm giant's calls about a hunter.
const heed_s = 20;

/// For an animal whose errand runs outside `live`: walking to a swim or
/// fishing from the bank. True when it saw to a threat. The errand stands if
/// the way it is on already leads clear (`wary.giveWay`).
pub fn startled(self: *Routine) !bool {
    if (self.region < 0 or self.turn.searches == 0 or !try alert(self)) return false;
    const water = &self.plan.wild.water;
    if (state(self.d) != .to_swim) {
        water.bank = -1;
        water.target = -1;
    }
    return true;
}

/// The share of its reach at which a desperate animal still minds a hunter
/// that is not after it, about 4 m.
const least_nerve = 0.11;
/// It always runs from a hunter coming at it at a run this near, and in its
/// last moments only from this near.
const bolt_m = an.bolt_m;
const last_m = 5.0;

fn dying(d: *const an.Dino) bool {
    return @max(d.thirst, d.hunger) >= 1 and d.health < 0.5;
}

fn alert(self: *Routine) !bool {
    const d = self.d;
    const b = self.turn.batch;
    const w = &self.plan.wild;
    if (state(d) == .fight or state(d) == .defend or state(d) == .flee) return false;
    const guard = d.armed != 0 and d.growth > 0.7;
    const watch = guard or state(d) == .watch or w.temperament(d.number) == .watchful;
    const reserve = b.kernel.env.reserve;
    const reach: f64 = if (reserve) (if (watch) @as(f64, 46) else 36) else if (watch) 25 else 16;
    // Nothing hunts a healthy grown Brachiosaurus, so it carries on.
    const serene = w.kind.profile().safe and d.growth >= 0.8 and d.health > 0.4;
    const dark: f64 = if (reserve and b.kernel.env.dark) b.kernel.tune.Dinosaur_NIGHT_SIGHT else 1;
    // Danger is weighed against its needs (`risk.zig`). Desperate, it only
    // minds a hunter that is almost on it.
    const care = risk.care(b, self.id);
    const nerve = std.math.lerp(least_nerve, 1, care);
    const keen = w.kind.profile().keen;
    const radius = reach * dark * nerve * keen.sight;
    const nose = reach * nerve;
    // A parent can see a raider farther than an ordinary prowler. Keep
    // the wide query for grown animals when an actual clutch is present.
    const brood_range: f64 = if (d.growth >= 1 and b.ecology.nests.items.len != 0) 53 else 24;
    // Notice carries past the sight radius: from `uneasy` an animal looks up.
    // Its best sense sets how far it can tell.
    const far = @max(bolt_m, @max(radius, nose * keen.nose * park.senses.scent_share, reach * nerve * keen.ears) / park.senses.uneasy);
    var near = b.kernel.index.near(d.x, d.z, @max(far, brood_range));
    var nearest: ?usize = null;
    var best = far;
    // The clearest hint of a hunter that is not yet alarming.
    var hint: ?usize = null;
    var hint_level: f64 = park.senses.uneasy;
    var defend = false;
    // A carnivore it charges, one at its nest it can only threaten, and
    // the nearest undersized threat it watches instead of fleeing.
    var rush: ?usize = null;
    var rush_gap = std.math.inf(f64);
    var stand: ?usize = null;
    var stand_gap = std.math.inf(f64);
    const ready = d.fight_cool <= 0 and d.health >= 0.4;
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == self.id or entry.flags & (sp.CARNIVORE | sp.DEAD | sp.CARRIED) != sp.CARNIVORE) continue;
        const fi = entry.row();
        const f = b.kernel.dinoRow(fi);
        const other = &b.plans[fi];
        const raiding = other.wild.food == .eggs and (state(f) == .to_food or state(f) == .eat);
        // Godot 0.3.1 still flees a nearby patrol when thirsty. Nerve only
        // shortens the sight radius. A chase or nest raid stays a threat.
        const prowl = reserve and state(f) == .patrol and f.growth > 0.5;
        // A played Deinosuchus is a threat whenever it can be seen, from
        // the water too (Matt, 2026-12-21).
        const seen = lurker.seen(b, fi);
        const afloat = seen != null and lurker.inWater(f);
        const threat = raiding or prowl or state(f) == .hunt or seen != null or an.charging(f) or an.creeping(f);
        if (f.has(sp.DEAD | sp.CARRIED | sp.GONE) or other.wild.airborne or (!afloat and self.g.regionOf(f.x, f.z) != self.region)) continue;
        const gap = distance(d, f);
        if (!afloat and ready and w.species != other.wild.species and state(f) != .sleep and gap < rush_gap) {
            const small = undersized(b, self.id, fi);
            if (brood.intruded(self, f.x, f.z, 0)) {
                if (!brood.daunting(b, fi, self.id)) {
                    rush = fi;
                    rush_gap = gap;
                } else if (gap < stand_gap) {
                    stand = fi;
                    stand_gap = gap;
                }
            } else if (small and gap < confrontRange(b, self.id, fi) and provoked(b, self.id, fi)) {
                rush = fi;
                rush_gap = gap;
            }
        }
        if (!threat) continue;
        const victim: ?usize = if (state(f) == .hunt and f.skip >= 0 and !f.has(sp.AFTER_STOCK)) @intFromFloat(f.skip) else null;
        if (raiding or (victim != null and !guard)) {
            if (w.species != other.wild.species and gap <= brood_range and brood.protects(self, fi, victim)) {
                nearest = fi;
                defend = true;
                break;
            }
        }
        if (raiding) continue;
        // A carnivore fears one that hunts it or its kind, or that is played,
        // if it is big enough. The rest it only gives way to (`wary.zig`).
        if (d.has(sp.CARNIVORE) and !(victim == self.id and d.growth < 0.6)) {
            const after = if (victim) |i| i == self.id or (b.plans[i].wild.species == w.species and distance(d, b.kernel.dinoRow(i)) < 24) else false;
            if (!(after or seen != null or an.charging(f)) or !outsized.menaces(b, fi, self.id)) continue;
        }
        if (!guard and ready and undersized(b, self.id, fi)) {
            // It never flees a carnivore a quarter its size while it is fit
            // to fight: it stands and watches. Hurt or resting from a
            // defense, it flees as from any other hunter.
            if (gap < radius and gap < stand_gap) {
                stand = fi;
                stand_gap = gap;
            }
            continue;
        }
        if (gap >= best) continue;
        // One that comes running at it, it notices as well as if it needed
        // nothing, or it would not live to drink. Dying of thirst, it stays
        // for the last chance.
        const charge = (an.rushesAt(f, d.x, d.z) or (victim == self.id and !f.has(sp.STALKING))) and gap < @as(f64, if (dying(d)) last_m else bolt_m);
        // In need, to smell one or hear its steps is no reason to run.
        const minded = charge or gap < std.math.lerp(reach * least_nerve, far, care);
        const open: ?f64 = if (prowl) 0.6 else null;
        const level = if (charge) notice(self, fi, open, seen, reach * dark * keen.sight, reach) else if (minded) notice(self, fi, open, seen, radius, nose) else 0;
        const kin = if (victim) |i| i == self.id or (b.plans[i].wild.species == w.species and
            (distance(d, b.kernel.dinoRow(i)) < 24 or b.plans[i].wild.mother == @as(u32, @intFromFloat(d.number)))) else false;
        // A guard sees its own kind being hunted before it makes out the hunter.
        if (level < @as(f64, if (guard and kin) park.senses.uneasy else 1)) {
            if (level >= hint_level) {
                hint = fi;
                hint_level = level;
            }
            continue;
        }
        nearest = fi;
        best = gap;
        defend = false;
        if (guard and d.health >= 0.35) defend = kin;
    }
    // Badly in need, a mother leaves her nest and any other its watch.
    // Dead of thirst she guards nothing.
    if (care < 0.5) stand = null;
    // A charge never replaces flight from a bigger hunter: it is taken
    // only when nothing else threatens, or when the nearest threat is
    // itself one it would take on.
    if (!defend) if (rush) |i| if (nearest == null or chargeable(self, nearest.?)) {
        nearest = i;
        defend = true;
    };
    const foe = nearest orelse {
        if ((stand == null or undersized(b, self.id, stand.?)) and !serene and try @import("wary.zig").giveWay(self, radius, nose)) return true;
        const i = stand orelse if (care < 0.75 or serene or (d.has(sp.CARNIVORE) and !@import("signals.zig").canStartle(d))) return false else hint orelse return false;
        const f = b.kernel.dinoRow(i);
        watchAt(self, f.x, f.z);
        return true;
    };
    const f = b.kernel.dinoRow(foe);
    if (defend) {
        pause(self.plan, d, .defend, 14);
        d.skip = @floatFromInt(foe);
        return true;
    }
    if (guard) {
        const signals = @import("signals.zig");
        const now = park.world.get().tick;
        if (w.called == 0 or now -| w.called > heed_s * @import("../../integration/clock.zig").HZ) {
            w.called = now;
            if (serene) try signals.heed(self.turn, self.id, f.x, f.z) else try signals.rally(self.turn, self.id, f.x, f.z);
        }
        if (serene) return false;
        // It only gives way to one that passes. A hunter it faces.
        if (state(f) == .patrol and try @import("wary.zig").giveWay(self, radius, nose)) return true;
        watchAt(self, f.x, f.z);
        return true;
    }
    const hunted = state(f) == .hunt and !f.has(sp.AFTER_STOCK);
    const x = d.x;
    const z = d.z;
    if (!try warned(self, f.x, f.z)) return false;
    if (state(d) == .flee and hunted) memory.note(b, memory.dinosaur(b, self.id), .attack, x, z, memory.chased);
    if (state(d) == .flee and !d.has(sp.CARNIVORE)) {
        const loud = w.kind.profile().calls;
        try @import("signals.zig").warnHerd(self.turn, self.id, f.x, f.z, if (watch or loud) 28 else 12);
        if (watch or loud) w.called = park.world.get().tick;
    }
    return true;
}

fn contest(self: *Routine, dt: f64, thinking: bool) !void {
    const d = self.d;
    const p = self.plan;
    const b = self.turn.batch;
    const guard = state(d) == .defend;
    const i = target(self) orelse {
        // A guard that lost its target rests from taking the initiative.
        if (guard) d.fight_cool = @max(d.fight_cool, cool);
        return pause(p, d, .watch, 3);
    };
    const f = b.kernel.dinoRow(i);
    p.timer = tm.sub(p.timer, dt);
    const eggs = b.plans[i].wild.food == .eggs;
    const chase = f.state == DS.DS_HUNT and f.skip >= 0 and !f.has(sp.AFTER_STOCK);
    if (guard) {
        // A guard keeps on while the hunter hunts, a raider raids, or a
        // carnivore it took on stays near (`pressed`). Then it rests from
        // taking the initiative for `cool` seconds.
        if ((!eggs and !chase and !pressed(self, i, distance(d, f))) or p.timer <= 0 or d.health < 0.3) {
            d.fight_cool = @max(d.fight_cool, cool);
            return pause(p, d, .watch, 3);
        }
    } else {
        if (f.state != d.state or f.skip != @as(f64, @floatFromInt(self.id))) return pause(p, d, .watch, 3);
        if (p.timer <= 0 or (state(d) == .fight and (@min(d.health, f.health) < 0.3 or @abs(d.health - f.health) > 0.22)))
            return rivalry.resolve(self, i);
    }
    const gap = distance(d, f);
    if (guard) {
        const missed = try dodge(self, i, gap);
        try yield(self, i, gap);
        if (missed) return;
    }
    if (state(d) == .spar) {
        if (!self.g.clear(d.x, d.z, f.x, f.z)) return pause(p, d, .idle, 0);
        return rivalry.press(self, f, gap, dt);
    }
    if (gap > d.girth + f.girth + 2 or !self.g.clear(d.x, d.z, f.x, f.z)) {
        var x = f.x;
        var z = f.z;
        if (guard and !eggs and chase and gap > 14) {
            // A threatened adult stands its ground. A guard protecting
            // another animal runs to intercept between it and the hunter.
            if (f.skip < 0 or f.skip == @as(f64, @floatFromInt(self.id))) {
                p.route.clear();
                self.facePoint(f.x, f.z);
                return;
            }
            const quarry = b.kernel.dinoRow(@intFromFloat(f.skip));
            x = std.math.lerp(quarry.x, f.x, 0.35);
            z = std.math.lerp(quarry.z, f.z, 0.35);
        }
        if (thinking or p.route.empty()) {
            const saved = p.timer;
            if (try to(self, x, z, state(d))) {
                p.timer = saved;
                d.skip = @floatFromInt(i);
            }
        }
        return;
    }
    p.route.clear();
    const strike = @import("strike.zig");
    // One that swings its tail keeps it toward the other and strikes once
    // that is beside or behind it. The rest strike what is ahead, over the
    // same arc as a played animal's blow.
    const angle = park.map.wrapPi(std.math.atan2(f.x - d.x, f.z - d.z) - d.heading);
    const tail = strike.weapon(b, self.id).behind();
    if (tail) tailTo(self, angle) else self.facePoint(f.x, f.z);
    const ready = if (tail) @cos(angle) < 0.5 else @cos(angle) >= strike.arc;
    if (!ready) if (self.look) |heading| if (!ai.jammed(self.g, d, heading)) return;
    if (guard) {
        // The guard strikes with its own weapon on the move's cadence.
        // Strike.defend lands the blow and drives the hunter off.
        if (!strike.afloat(d)) _ = strike.start(&p.wild.manual, f.x - d.x, f.z - d.z, d.heading, strike.period(b, self.id));
        return;
    }
    _ = @import("bite.zig").snap(b, self.id, f.x, f.z);
}

/// How far beyond the reach of a blow a small carnivore leaps aside from a
/// charge it sees, and the angle to each side it sees without turning its
/// head. It hears one from behind only as it arrives.
const dodge_m = 1.5;
const dodge_view = 2.1;

/// A small carnivore leaps out of the way of a big herbivore's charge and
/// runs (Matt, 2026-12-22: "Deinonychus should dodge charging threats").
/// It waits until the charge is nearly on it, then goes off to a side. One
/// asleep, down or with nowhere to run takes the blow. A starving hunter is
/// soon back. True when it got clear before the blow began. One the charge
/// took from behind, lying down or at its bite can still be hit as it runs.
fn dodge(self: *Routine, i: usize, gap: f64) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const f = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (!f.has(sp.CARNIVORE) or !undersized(b, self.id, i) or state(f) == .flee or !nimble(b, i)) return false;
    const sees = watches(b, i, d.x, d.z);
    if (gap > d.girth + f.girth + 2 + @as(f64, if (sees) dodge_m else 0)) return false;
    const raiding = p.wild.food == .eggs;
    const caught = state(f) == .hunt or raiding or @import("rest.zig").lying(f);
    if (!try leapAside(self.turn, d, i, 0.8)) return false;
    // In need it does not run far: the charge soon ends (`pressed`).
    if (risk.care(b, i) < 0.5 and !p.wild.airborne) shorten(&p.route, f, off_m);
    if (raiding) f.raid_rest = @max(f.raid_rest, 60);
    f.hunt_rest = @max(f.hunt_rest, @as(f64, if (critical(b, f)) 8 else 25));
    return sees and !caught;
}

/// Prey this much of its hunter's mass or less is quick enough to jink.
const small_share = 0.25;
/// How far to the side it leaps, radians off the straight way out.
const jink = 1.2;

/// A goat or pig jinks as `sidestep` does, unless it is out of breath, too
/// tired to run, lies asleep or stands to fight.
pub fn sidestepStock(b: *Batch, hunter: usize, i: usize) void {
    const d = b.kernel.dinoRow(hunter);
    const a = b.kernel.stockRow(i);
    const manual = &b.stock.social[i].manual;
    if (damage.stockMass(b, a) > small_share * damage.bodyMass(b, hunter) or a.has(an.SF.SF_CONTROLLED | an.SF.SF_DEAD | an.SF.SF_BLOWN | an.SF.SF_WINDED) or manual.action == .held) return;
    const way = std.math.atan2(a.x - d.x, a.z - d.z);
    const doing: u32 = @intFromFloat(a.state);
    const sees = @abs(park.map.wrapPi(way + std.math.pi - a.heading)) < dodge_view;
    if (doing == an.ST.ST_REST or doing == an.ST.ST_DEFEND or doing != an.ST.ST_FLEE and !sees) return;
    const aside = way + std.math.copysign(@as(f64, jink), park.map.wrapPi(a.heading - way));
    b.kernel.giveUp(i, a);
    a.state = an.ST.ST_FLEE;
    // So near that it only runs, and doesn't steer for its herd or a refuge.
    a.threat_x = a.x - @sin(aside);
    a.threat_z = a.z - @cos(aside);
    a.put(an.SF.SF_THREAT, true);
    a.put(an.SF.SF_HEAD_DOWN, false);
    a.scare_t = 2;
    a.hops = 0;
    // The leap comes before its next thought.
    a.think = @max(a.think, 0.5);
}

/// Small prey awake to its hunter jinks to a side just as the jaws come, and
/// the heavy hunter carries on past it. One too tired to run is caught.
pub fn sidestep(turn: *ai.Turn, hunter: usize, i: usize) !void {
    const b = turn.batch;
    const d = b.kernel.dinoRow(hunter);
    const f = b.kernel.dinoRow(i);
    if (damage.bodyMass(b, i) > small_share * damage.bodyMass(b, hunter) or !nimble(b, i) or state(f) == .doze or
        @import("rest.zig").isWinded(f) or (state(f) != .flee and !watches(b, i, d.x, d.z))) return;
    _ = try leapAside(turn, d, i, jink);
}

/// Whether it is on its feet, awake and free to leap.
fn nimble(b: *const Batch, i: usize) bool {
    const f = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    return state(f) != .sleep and !p.wild.airborne and p.wild.manual.action != .held and p.impact.fall == .none and
        @as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED == 0;
}

fn watches(b: *const Batch, i: usize, x: f64, z: f64) bool {
    const f = b.kernel.dinoRow(i);
    return @abs(park.map.wrapPi(std.math.atan2(x - f.x, z - f.z) - eyes(b, i))) < dodge_view;
}

/// How far one in need runs after it dodged a charge, in meters.
const off_m = 15.0;

/// Ends the way of `d` after `most` meters.
fn shorten(route: *an.Route, d: *const an.Dino, most: f64) void {
    var rest = most;
    var x = d.x;
    var z = d.z;
    for (route.pts.slice()[route.at..], 1..) |*p, count| {
        const step = an.hyp(p.x - x, p.z - z);
        if (step >= rest) {
            p.x = @floatCast(std.math.lerp(x, p.x, rest / step));
            p.z = @floatCast(std.math.lerp(z, p.z, rest / step));
            route.pts.len = route.at + count;
            return;
        }
        rest -= step;
        x = p.x;
        z = p.z;
    }
}

/// Runs from `d`, `slant` radians to the side it already leans to.
fn leapAside(turn: *ai.Turn, d: *const an.Dino, i: usize, slant: f64) !bool {
    if (@import("riding.zig").off(turn.batch, i)) return true;
    const f = turn.batch.kernel.dinoRow(i);
    const away = std.math.atan2(f.x - d.x, f.z - d.z);
    const side = away + std.math.copysign(slant, park.map.wrapPi(f.heading - away));
    var runner = Routine.init(turn, i, turn.batch.kernel.dino_region.items[i], park.world.get().tick);
    if (!try fleeAlong(&runner, d.x, d.z, side)) return false;
    // It may be walking on from an earlier thought. The leap comes first.
    f.lease = 0;
    return true;
}

/// A hunter on a rival's ground runs once the owner comes this near, beyond
/// the reach of a bite.
const yield_m = 6.0;

/// It gives way to the owner of the ground without a fight, and its band
/// moves if that was where it lived. Cornered, it can be bitten.
fn yield(self: *Routine, i: usize, gap: f64) !void {
    const b = self.turn.batch;
    const d = self.d;
    const f = b.kernel.dinoRow(i);
    if (gap > d.girth + f.girth + 2 + yield_m or !territory.trespasses(b, self.id, i)) return;
    const p = &b.plans[i];
    if (!rivalry.givesWay(f) or p.wild.manual.action == .held or p.impact.fall != .none) return;
    if (@import("riding.zig").off(b, i)) return;
    var runner = Routine.init(self.turn, i, b.kernel.dino_region.items[i], park.world.get().tick);
    if (!try fleeFrom(&runner, d.x, d.z)) return;
    f.lease = 0;
    territory.lose(b, self.id, i);
}

// Dinosaur._driven_off applies to defending livestock too. A hunter can
// be too small to survive a blow or too injured to keep up the chase.
pub fn repel(turn: *ai.Turn, i: usize, region: i32, x: f64, z: f64, power: f64, eggs: bool) !void {
    const b = turn.batch;
    const f = b.kernel.dinoRow(i);
    f.struck_t = 0;
    if (eggs) f.raid_rest = 480;
    const threshold = 0.6 - 0.3 * std.math.clamp((f.hunger - 0.5) / 0.45, 0, 1);
    const outmatched = !eggs and damage.health(b, i) < 16 * power;
    if (!eggs and !outmatched and f.health >= threshold) return;
    f.hunt_rest = @max(f.hunt_rest, @as(f64, if (outmatched) 90 else 25));
    if (@as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED != 0) return;
    if (@import("riding.zig").off(b, i)) return;
    pause(&b.plans[i], f, .watch, 3);
    var defeated = Routine.init(turn, i, region, park.world.get().tick);
    _ = try fleeFrom(&defeated, x, z);
}

// A guard can alternate between threats on opposite sides of the herd.
// Keep the last point of interest for the watch instead of swinging the
// entire animal through half a turn in a single simulation tick.
fn watchAt(self: *Routine, x: f64, z: f64) void {
    watchFor(self, x, z, 2);
}

pub fn watchFor(self: *Routine, x: f64, z: f64, seconds: f64) void {
    pause(self.plan, self.d, .watch, seconds);
    const c = self.g.m.cellOf(x, z);
    if (self.g.m.inBounds(c.x, c.z)) self.plan.routine.focus = @intCast(self.g.m.index(c.x, c.z));
}

/// Round to the nearer side, until the tail is where the nose would be.
fn tailTo(self: *Routine, angle: f64) void {
    self.faceTo(self.d.heading + angle - std.math.copysign(@as(f64, tail_turn), angle));
}

fn turnTowards(self: *Routine) void {
    const d = self.d;
    const focus = self.plan.routine.focus;
    if (state(d) != .watch or focus < 0) return;
    const point = self.center(focus);
    if (an.hyp(point.x - d.x, point.z - d.z) < 0.1) return;
    if (presents(self.turn.batch, self.id)) {
        tailTo(self, park.map.wrapPi(std.math.atan2(point.x - d.x, point.z - d.z) - d.heading));
    } else self.facePoint(point.x, point.z);
}

pub fn live(self: *Routine, dt: f64, thinking: bool) !bool {
    if (self.turn.batch.ecology.species.len == 0) return false;
    const d = self.d;
    const p = self.plan;
    turnTowards(self);
    if (try @import("riding.zig").struggle(self, thinking)) return true;
    if (thinking and self.turn.searches > 0 and try alert(self)) return true;
    if (try @import("carcass_rank.zig").live(self, dt, thinking)) return true;
    switch (state(d)) {
        .fight, .spar, .defend => {
            try contest(self, dt, thinking);
            return true;
        },
        .flee => {
            // Near the end of its way with the hunter still behind it, it
            // runs on instead of stopping.
            if (thinking and p.route.left() <= 3) if (pursuer(self)) |f| {
                if (try flee(self, f) or state(d) != .flee) return true;
            };
            if (self.turn.batch.kernel.env.reserve) {
                if (p.route.empty()) pause(p, d, .idle, 0);
            } else {
                p.timer = tm.sub(p.timer, dt);
                if (p.timer <= 0 or p.route.empty()) pause(p, d, .watch, 2);
            }
            return true;
        },
        .play => {
            try @import("play.zig").step(self, dt, thinking);
            return true;
        },
        .greet, .follow => {
            if (thinking and state(d) == .follow and try @import("needs.zig").passing(self)) return true;
            try companions.step(self, dt);
            return true;
        },
        else => {},
    }
    return false;
}

pub fn leisure(self: *Routine) !bool {
    const b = self.turn.batch;
    if (b.ecology.species.len == 0) return false;
    const d = self.d;
    const w = &self.plan.wild;
    const profile = w.kind.profile();
    if (@import("play.zig").start(self)) return true;
    if (d.growth < 0.6 and w.mother != 0 and try companions.choose(self)) return true;
    if (w.group_size < 2) return false;
    const center = an.hyp(w.center_x - d.x, w.center_z - d.z);
    if (b.kernel.env.reserve and center > @as(f64, @floatFromInt(profile.spread)) * self.g.cell() * 1.5 and w.leader != @as(u32, @intFromFloat(d.number)) and !brood.needed(self)) {
        // Back among them, not to the one spot in the middle.
        const loose = 0.4 * @as(f64, @floatFromInt(profile.spread)) * self.g.cell();
        const x = self.g.cellOf(w.center_x + self.rng.range(-loose, loose));
        const z = self.g.cellOf(w.center_z + self.rng.range(-loose, loose));
        if (self.g.regionAt(x, z) == self.region and try self.routeTo(@import("elbow_room.zig").near(self, @intCast(self.g.m.index(x, z)), .stand), .follow)) {
            self.plan.timer = 15;
            return true;
        }
    }
    const species = b.ecology.species[w.species];
    const chance: f64 = if (species.social[0] > 1) 0.58 else if (d.has(sp.CARNIVORE)) 0.09 else 0.28;
    const bonus: f64 = if (w.temperament(d.number) == .sociable) 0.24 else 0;
    if (d.growth >= 0.6 and self.rng.float() >= chance + bonus) return false;
    return companions.choose(self);
}

/// What one egg feeds, in kilograms.
pub const egg_kg = 4;
/// Seconds to eat one egg.
pub const egg_time = 3;
/// A carnivore needing this much food at a meal does not bother with eggs.
const egg_appetite = 60;
/// Raiders are at least this grown.
pub const raid_growth = 0.5;

fn stomach(p: *const Plan, d: *const an.Dino) f64 {
    return p.food_kg * (0.25 + 0.75 * d.growth) * d.meal;
}

/// Whether a species raids nests at any age. The player's animal may eat
/// eggs whenever its species does, whatever its own age.
pub fn eatsEggs(b: *const Batch, i: usize) bool {
    const species = b.plans[i].wild.species;
    if (!b.kernel.dinoRow(i).has(sp.CARNIVORE) or species >= b.ecology.species.len) return false;
    const def = &b.ecology.species[species];
    return def.food * (0.25 + 0.75 * raid_growth) * def.meal < egg_appetite;
}

/// The distance from `x, z` to a nest within `reach`, or null.
fn nestGap(x: f64, z: f64, reach: f64, cell: i64) ?f64 {
    const g = an.Ground.now();
    const at = g.m.cellCenter(@rem(cell, g.m.n), @divTrunc(cell, g.m.n));
    const gap = an.hyp(at.x - x, at.z - z);
    return if (gap <= reach and g.clear(at.x, at.z, x, z)) gap else null;
}

/// The nearest nest within `reach`, leaving out one species' own.
pub fn nestNear(b: *const Batch, x: f64, z: f64, reach: f64, own: ?u8) ?usize {
    var best: ?usize = null;
    var nearest = std.math.inf(f64);
    for (b.ecology.nests.items, 0..) |n, i| {
        if (own != null and n.species == own.?) continue;
        const gap = nestGap(x, z, reach, n.cell) orelse continue;
        if (gap >= nearest) continue;
        nearest = gap;
        best = i;
    }
    return best;
}

/// The nearest nest of another species a played egg eater can reach.
pub fn eggsInReach(b: *const Batch, i: usize) ?Nest {
    if (!eatsEggs(b, i)) return null;
    const d = b.kernel.dinoRow(i);
    return b.ecology.nests.items[nestNear(b, d.x, d.z, d.head_front + 2, b.plans[i].wild.species) orelse return null];
}

/// The nest it is raiding, while the clutch is still there and in reach.
pub fn raided(b: *const Batch, i: usize) ?usize {
    const w = &b.plans[i].wild;
    if (w.food != .eggs) return null;
    const at = b.ecology.index(w.raid) orelse return null;
    const cell = b.ecology.nests.items[at].cell;
    const d = b.kernel.dinoRow(i);
    return if (cell == w.food_cell and nestGap(d.x, d.z, d.head_front + 2, cell) != null) at else null;
}

/// A dinosaur eats one egg of the nest at `at`.
pub fn swallowEgg(b: *Batch, i: usize, at: usize) void {
    const d = b.kernel.dinoRow(i);
    d.hunger = @max(0, d.hunger - egg_kg / stomach(&b.plans[i], d));
    loseEgg(b, at);
}

/// Takes one egg out of a nest. An emptied nest is removed.
pub fn loseEgg(b: *Batch, at: usize) void {
    const e = &b.ecology;
    e.nests.items[at].count -= 1;
    if (e.nests.items[at].count == 0) _ = e.nests.orderedRemove(at);
}

pub fn raid(self: *Routine) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    if (!b.kernel.env.reserve or d.raid_rest > 0 or d.hunger <= 0.25 or d.growth < raid_growth or
        stomach(p, d) >= egg_appetite) return false;
    var reach: f64 = if (d.hunger > 0.5) 70 else 30;
    var best: ?usize = null;
    const g = self.g;
    for (b.ecology.nests.items, 0..) |n, i| {
        if (n.species == p.wild.species or g.m.region[n.cell] != self.region) continue;
        const at = self.center(@intCast(n.cell));
        const gap = an.hyp(at.x - d.x, at.z - d.z) * if (@import("safe_prey.zig").soars(b, d, p)) 1 else @import("nest_site.zig").climb(n.cell);
        if (gap >= reach or brood.guarded(b, &n, self.id)) continue;
        reach = gap;
        best = i;
    }
    const n = b.ecology.nests.items[best orelse return false];
    if (!try self.routeTo(@intCast(n.cell), .to_food)) return false;
    p.wild.food = .eggs;
    p.wild.food_cell = @intCast(n.cell);
    p.wild.raid = n.id;
    return true;
}
pub fn eatEgg(self: *Routine, dt: f64) void {
    const p = self.plan;
    const d = self.d;
    const b = self.turn.batch;
    const n = b.ecology.index(p.wild.raid) orelse return pause(p, d, .idle, 0);
    if (b.ecology.nests.items[n].cell != p.wild.food_cell) return pause(p, d, .idle, 0);
    if (!p.route.empty()) return;
    const at = raided(b, self.id) orelse return pause(p, d, .idle, 0);
    const faced = self.facesCell(p.wild.food_cell);
    if (state(d) != .eat) {
        if (!faced) return;
        d.state = DS.DS_EAT;
        p.timer = egg_time;
    }
    p.timer = tm.sub(p.timer, dt);
    if (p.timer > 0) return;
    const last = b.ecology.nests.items[at].count == 1;
    swallowEgg(b, self.id, at);
    self.turn.stats.meals += 1;
    self.turn.stats.meat_meals += 1;
    if (last or d.hunger <= 0.05) return pause(p, d, .idle, 0);
    p.timer = egg_time;
}

/// Animals.gunfire and Dinosaur.heard_shot. Work directly from the
/// current positions. Between ticks the spatial index may precede a release.
/// A report can be heard beyond the usual sight range. Only an exposed
/// owner on the same ground is available to an investigating hunter.
pub fn gunfire(s: *@import("../simulation/simulation.zig").Simulation, at: [3]f64, stock: f64, dinosaurs: f64) void {
    const b = &s.population.?.herd;
    const k = b.kernel;
    k.scareNear(at[0], at[1], at[2], stock, 6);
    if (dinosaurs <= 0) return;
    const land = an.Ground.now();
    const p = &s.owner;
    const cell = @import("hunting_owner.zig").reachedFrom(p);
    const possible = p.exposed() and p.spared_until <= s.time.tick and land.m.inBounds(cell.x, cell.z) and
        (s.isReserve() or !@import("../staff/operations.zig").guardNear(s, p.x, p.z, 12));
    const region = if (possible) land.m.regionOf(cell.x, cell.z) else -1;
    const lit = possible and s.isReserve() and @import("../survival/camp.zig").nearFire(s, 9) != null;
    var turn = ai.Turn{ .batch = b };
    var sources: [@import("dinos.zig").route_budget]usize = undefined;
    var count: usize = 0;
    for (0..2) |pass| {
        if (pass == 1 and (count == 0 or turn.searches == 0)) break;
        for (k.d_live, 0..) |alive, i| {
            if (alive == 0) continue;
            const d = k.dinoRow(i);
            if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or b.plans[i].wild.airborne or
                @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0) continue;
            const dist = an.hyp(d.x - at[0], d.z - at[2]);
            if (dist >= dinosaurs + 12 or (dist < dinosaurs) != (pass == 0)) continue;
            if (!@import("signals.zig").canStartle(d)) continue;
            const r = land.regionOf(d.x, d.z);
            if (r < 0) continue;
            var routine = ai.Routine.init(&turn, i, r, s.time.tick);
            if (d.has(sp.CARNIVORE)) {
                if (pass == 1 or dist >= 70 or d.hunger <= 0.3 or d.growth < 0.4 or r != region or fireGuards(b, i, lit)) continue;
                const goal: i32 = @intCast(land.m.index(cell.x, cell.z));
                if (routine.routeTo(goal, .hunt) catch false) {
                    @import("hunting.zig").forget(d);
                    d.lease = 0;
                    routine.plan.wild.pursuit = goal;
                    routine.plan.wild.called = s.time.tick;
                    routine.plan.think = 0.4;
                }
                continue;
            }
            if (pass == 1) {
                // Alarm travels one more hop within the same herd.
                for (sources[0..count]) |index| {
                    const other = k.dinoRow(index);
                    if (b.plans[index].wild.species == routine.plan.wild.species and
                        an.hyp(other.x - d.x, other.z - d.z) < 12 and land.regionOf(other.x, other.z) == r) break;
                } else continue;
                if (warned(&routine, at[0], at[2]) catch false) d.lease = 0;
                continue;
            }
            // Respect the regular path budget. An animal without a
            // usable route stops and looks before its next decision.
            if (fleeFrom(&routine, at[0], at[2]) catch false) {
                d.lease = 0;
                if (pass == 0 and count < sources.len) {
                    sources[count] = i;
                    count += 1;
                }
            } else pause(routine.plan, d, .watch, 0.8);
        }
    }
}

test "a pair answers across a checkpoint and remembers permanent hatch numbers" {
    const t = std.testing;
    const exhibit = @import("behavior_test.zig");
    defer park.world.shutdown();
    _ = try exhibit.exhibit();
    const world = park.world.get();
    world.tick = 90;
    var bytes = std.Io.Writer.Allocating.init(t.allocator);
    defer bytes.deinit();
    const bio = @import("ecology.zig").Bio{ .kind = .edmontosaurus };
    const first = bio.temperament(13);
    {
        var b = try Batch.empty(&.{});
        defer b.deinit();
        var a = exhibit.at(4, 5);
        a.girth = 1;
        var other = exhibit.at(6, 5);
        other.girth = 1;
        other.number = 106;
        const i = try b.add(a, .{ .wild = bio });
        const j = try b.add(other, .{ .wild = bio });
        b.begin(world.tick, @import("../../integration/clock.zig").TICK);
        var turn = ai.Turn{ .batch = &b };
        var actor = Routine.init(&turn, i, b.kernel.dino_region.items[i], world.tick);
        try t.expect(try companions.choose(&actor));
        try t.expectEqual(106, actor.plan.familiar);
        try t.expectEqual(13, b.plans[j].familiar);
        try t.expectEqual(116, b.plans[j].reply_at);
        try t.expectEqual(ai.State.greet, state(b.kernel.dinoRow(j)));
        try b.writeState(&bytes.writer);
    }
    var after = try Batch.restore(bytes.written());
    defer after.deinit();
    try t.expectEqual(first, after.plans[0].wild.temperament(13));
    try t.expectEqual(106, after.plans[0].familiar);
    try t.expectEqual(13, after.plans[1].familiar);
    try t.expectEqual(116, after.plans[1].reply_at);
}
