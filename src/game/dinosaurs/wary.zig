//! Herbivores keep their distance from a carnivore that is not after them, and
//! so does a carnivore from one big enough to eat it (`outsized.zig`) and a
//! small one from a plant eater big enough to charge it (`herd.undersized`).
//! They let it pass far off, walk away as it comes near, and run once it is
//! on top of them (Matt, 2026-12-22: "Herbivores should be more avoidant of
//! predators"). Hunts and other open threats stay in `herd.alert`, which
//! asks here when nothing alarms the animal. `hunting.Herd` does the same
//! for goats and pigs.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const stalking = @import("stalking.zig");
const tired = @import("rest.zig");
const damage = @import("dino_damage.zig");
const outsized = @import("outsized.zig");
const lurker = @import("../wildlife/lurker.zig");
const flight = @import("../wildlife/wild_flight.zig");
const niche = @import("../wildlife/niche.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Routine = ai.Routine;
const an = park.animals;
const sp = park.spatial;

/// How near a calm carnivore may come in a reserve before a herbivore walks
/// off, and before it runs. A grown animal with horns or a tail to fight
/// with lets it come nearer and never runs from a calm one.
pub const space_m = 30.0;
const armed_space_m = 20.0;
const bolt_m = 8.0;
/// How much farther off than it would be charged from a small carnivore
/// passes a big herbivore, in meters.
const berth_m = 4.0;
/// An exhibit has less room to give.
pub const pen_share = 0.5;
/// A carnivore asleep or at a meal is let nearer, and so is any by a
/// herbivore at its own food or water.
const settled_share = 0.7;
/// Nothing misses one this near that does not hide.
const plain_m = 14.0;
/// What a shore hunter shows of itself as it stands waiting at the water.
const waiting_seen = 0.3;
/// How much of the sight radius a carnivore in the open shows at.
const plain_seen = 0.8;

/// The share of the sight radius at which a carnivore that is not hunting
/// is noticed, 0 for one that nothing needs to fear. A played one can hide
/// a little by standing still and by keeping among trees.
pub fn shows(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!d.has(sp.CARNIVORE) or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.growth <= 0.5 or b.plans[i].wild.airborne) return 0;
    // One the player stalks with shows as the AI's stalkers do.
    if (an.creeping(d)) return stalking.shows(b, i);
    var seen: f64 = plain_seen;
    if (lurker.ambusher(b, i)) seen *= lurker.exposure(b, i);
    if (waits(b, i)) seen = waiting_seen;
    if (lurker.isPlayed(d)) {
        // At a run nothing hides it but the water.
        if (an.charging(d) and !lurker.ambusher(b, i)) return 1;
        if (@abs(d.speed) < 0.05) seen *= 0.6;
        const m = an.Ground.now().m;
        const c = m.cellOf(d.x, d.z);
        if (m.treeFraction(c.x, c.z, 1) > 0.3) seen *= 0.75;
    }
    return seen;
}

/// A shore hunter on the lookout at a drinking place (`stalking.keepWatch`),
/// also in the pause before its next watch.
fn waits(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    if (lurker.isPlayed(d) or @abs(d.speed) >= 0.05 or stalking.of(b.plans[i].wild.kind).shore == 0) return false;
    if (ai.state(d) == .watch) return true;
    if (ai.state(d) != .idle) return false;
    const g = an.Ground.now();
    const at = g.m.cellOf(d.x, d.z);
    return g.byWater(@intCast(at.x), @intCast(at.z), true);
}

/// Too small a carnivore to give way to, or nothing that would dare.
pub fn harmless(b: *const Batch, i: usize, fi: usize) bool {
    if (b.kernel.dinoRow(i).has(sp.CARNIVORE)) return !outsized.menaces(b, fi, i);
    return herd.undersized(b, i, fi) or damage.bodyMass(b, fi) < 0.1 * damage.bodyMass(b, i);
}

/// How far this animal wants to be from that carnivore. `busy` when it is
/// at its food or water, or on the way there. `care` is how much danger
/// counts for it now (`risk.care`).
fn room(b: *const Batch, i: usize, fi: usize, busy: bool, care: f64) f64 {
    const d = b.kernel.dinoRow(i);
    // The young of an armed kind stay with their guards.
    var reach: f64 = if (d.armed != 0) armed_space_m else space_m;
    // A hunter that easily outruns this one, or can take off, lets it come
    // nearer.
    if (d.has(sp.CARNIVORE)) reach /= if (flight.ready(b, i)) 2 else std.math.clamp(d.run / @max(0.1, b.kernel.dinoRow(fi).run), 1, 2);
    if (!b.kernel.env.reserve) reach *= pen_share;
    reach *= care;
    const settled = switch (ai.state(b.kernel.dinoRow(fi))) {
        .sleep, .doze, .bask, .eat => true,
        else => busy,
    };
    return if (settled) reach * settled_share else reach;
}

/// How far a small carnivore keeps from a big herbivore that it is not
/// after, 0 for one it needs no room from.
fn berth(b: *const Batch, i: usize, fi: usize, care: f64) f64 {
    if (ai.state(b.kernel.dinoRow(fi)) == .sleep or !herd.undersized(b, fi, i)) return 0;
    return (herd.confrontRange(b, fi, i) + berth_m) * care;
}

/// `walking` is the room it wants once it is under way.
const Foe = struct { x: f64, z: f64, gap: f64, room: f64, walking: f64 };

/// Gives way to a calm carnivore it notices too near, or a small carnivore to
/// a giant. True when it has
/// chosen what to do about it or is on its way out already.
pub fn giveWay(self: *Routine, sight: f64, nose: f64) !bool {
    const d = self.d;
    const b = self.turn.batch;
    const hunter = d.has(sp.CARNIVORE);
    // Fishing from the bank (`wild_water.live`), not swimming.
    const angling = self.plan.wild.food == .fish and (ai.state(d) == .to_food or ai.state(d) == .fish);
    if (hunter and !angling) {
        // Who eats first at a carcass is settled there (`carcass_rank`).
        switch (ai.state(d)) {
            .to_food, .eat, .yield => return false,
            else => {},
        }
    }
    if (self.plan.routine.errand == .ranger or tired.dropped(d, self.plan) or !(angling or ai.state(d) == .to_swim or @import("signals.zig").canStartle(d))) return false;
    // The worse it needs water or food, the nearer it lets one come, until
    // it eats or drinks beside anything.
    const care = @import("risk.zig").care(b, self.id);
    if (care <= 0) return false;
    const busy = switch (ai.state(d)) {
        .eat, .drink, .to_food, .to_water, .fish => true,
        else => false,
    };
    // Every carnivore near, and every giant near a small one, so that it does not walk from one to the next.
    var foes: [32]Foe = undefined;
    var count: usize = 0;
    // A herd of giants leaves places for the hunters among them.
    var giants: usize = 0;
    // The nearest carnivore so close that it runs, whatever else is near.
    var hot: ?usize = null;
    var worst: ?usize = null;
    var near = b.kernel.index.near(d.x, d.z, space_m);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
        const fi = entry.row();
        const f = b.kernel.dinoRow(fi);
        if (entry.flags & sp.CARNIVORE == 0) {
            if (!hunter or giants == foes.len / 2 or count == foes.len or f.has(sp.GONE)) continue;
            const wide = berth(b, self.id, fi, care);
            const gap = an.hyp(d.x - f.x, d.z - f.z);
            // Beyond this it is in the way of nothing it might do about one.
            if (wide == 0 or gap > wide + 10 or self.g.regionOf(f.x, f.z) != self.region) continue;
            foes[count] = .{ .x = f.x, .z = f.z, .gap = gap, .room = wide, .walking = wide };
            if (gap < wide and (worst == null or gap / wide < foes[worst.?].gap / foes[worst.?].room)) worst = count;
            count += 1;
            giants += 1;
            continue;
        }
        const seen = shows(b, fi);
        // A hunter creeping up is the business of `herd.alert`, which leaves
        // a carnivore to keep clear of one after other prey.
        const creeps = f.has(sp.STALKING);
        if (seen == 0 or (creeps and !hunter) or harmless(b, self.id, fi) or self.g.regionOf(f.x, f.z) != self.region) continue;
        const gap = an.hyp(d.x - f.x, d.z - f.z);
        const foe = Foe{ .x = f.x, .z = f.z, .gap = gap, .room = room(b, self.id, fi, busy, care), .walking = room(b, self.id, fi, false, care) };
        if ((gap >= plain_m or creeps or lurker.isPlayed(f) or waits(b, fi)) and herd.notice(self, fi, if (creeps) null else seen, null, sight, nose) < 1) continue;
        if (count < foes.len) {
            foes[count] = foe;
            if (gap < foe.room and (worst == null or gap / foe.room < foes[worst.?].gap / foes[worst.?].room)) worst = count;
            if (gap < foe.room and gap < bolt_m * care and (hot == null or gap < foes[hot.?].gap)) hot = count;
            count += 1;
        }
    }
    const foe = foes[hot orelse worst orelse return false];
    // It does not leave its clutch to one that is only near.
    if (@import("brood.zig").sits(self)) return false;
    const armed = d.armed != 0 and d.growth > 0.7;
    if (b.kernel.env.reserve and hot != null and !armed) {
        if (try herd.warned(self, foe.x, foe.z)) return true;
    }
    if (leaving(self, foe, foes[0..count])) return true;
    if (retreat(self, foe, foes[0..count])) |goal| {
        if (tired.lying(d)) {
            tired.rise(d, self.plan);
            return true;
        }
        const old = self.plan.goal;
        const under_way = !self.plan.route.empty();
        if (try self.routeTo(goal, .wander)) {
            // Where it was bound for is no place to go back to just now.
            // One in need may have no other.
            if (care > 0.5 and under_way and old >= 0 and !self.refuses(old)) {
                self.plan.goal = old;
                ai.refuse(self.plan, d);
                self.plan.goal = goal;
            }
            return true;
        }
    }
    // Nowhere better to go. It keeps an eye on it now and then.
    if (ai.state(d) != .idle or self.rng.float() < 0.5) return false;
    herd.watchFor(self, foe.x, foe.z, 2);
    return true;
}

/// Whether the way it is on takes it clear of the carnivore, and does not
/// lead past that one or another nearer than now.
fn leaving(self: *const Routine, foe: Foe, foes: []const Foe) bool {
    const route = &self.plan.route;
    if (route.empty()) return false;
    const end = route.get(route.left() - 1);
    const left = an.hyp(end.x - foe.x, end.z - foe.z);
    if (left < foe.room and (ai.state(self.d) != .wander or left < foe.gap)) return false;
    for (0..route.left()) |k| {
        const at = route.get(k);
        for (foes) |f| if (an.hyp(at.x - f.x, at.z - f.z) < @min(f.gap - 1.5, f.room)) return false;
    }
    return true;
}

/// A place farther from this carnivore that does not crowd it with another it
/// has noticed, near its herd and on ground it likes.
fn retreat(self: *Routine, from: Foe, foes: []const Foe) ?i32 {
    if (self.turn.searches == 0 or self.region < 0) return null;
    const d = self.d;
    const w = &self.plan.wild;
    const reserve = self.turn.batch.kernel.env.reserve;
    const heading = std.math.atan2(d.x - from.x, d.z - from.z);
    const enough = from.room + 8;
    const step = std.math.clamp(enough - from.gap, @as(f64, if (reserve) 10 else 5), 26);
    var goal: ?i32 = null;
    var best = -std.math.inf(f64);
    for (0..14) |i| {
        const a = heading + self.rng.range(-1.3, 1.3);
        const reach = if (i < 9) step else step * 0.6;
        const cx = self.g.cellOf(d.x + reach * @sin(a));
        const cz = self.g.cellOf(d.z + reach * @cos(a));
        if (self.g.regionAt(cx, cz) != self.region) continue;
        const site: i32 = @intCast(self.g.m.index(cx, cz));
        if (self.refuses(site) or self.stance(site) == .none) continue;
        const at = self.center(site);
        if (an.hyp(at.x - from.x, at.z - from.z) < from.gap + @as(f64, if (reserve) 4 else 2.5)) continue;
        var clear = std.math.inf(f64);
        const crowded = for (foes) |foe| {
            const gap = an.hyp(at.x - foe.x, at.z - foe.z);
            if (gap < @min(foe.gap, foe.walking)) break true;
            clear = @min(clear, gap - foe.room);
        } else false;
        if (crowded) continue;
        var score = @min(clear, 8) + 2 * niche.suit(self.g.m, .{ .dinosaur = w.kind }, cx, cz);
        if (w.group_size > 1) score -= @min(12, @max(0, an.hyp(at.x - w.center_x, at.z - w.center_z) - 10) * 0.3);
        if (score <= best) continue;
        best = score;
        goal = site;
    }
    return goal;
}
