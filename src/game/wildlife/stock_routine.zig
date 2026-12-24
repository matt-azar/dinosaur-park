//! Decisions layered on StockSense. The shared kernel passes alarms
//! through a herd, moves its rows and keeps the pasture.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const RF = an.RF;
const ACT = an.ACT;
const Herd = @import("../dinosaurs/hunting.zig").Herd;
const damage = @import("../dinosaurs/dino_damage.zig");
const herd = @import("../dinosaurs/herd.zig");
const daily = @import("stock_day.zig");
const lessons = @import("../dinosaurs/lessons.zig");
const needs = @import("../dinosaurs/needs.zig");
const trek = @import("../dinosaurs/trek.zig");

// Stock.gore counts as a defender's blow: a pig's tusks or a goat's front
// hooves (Strike.stockStrength). The same retreat threshold applies
// whether the player or the herd controls the animal.
pub fn gore(self: *Herd, pig: *const an.Stock, foe: usize, dt: f64) !void {
    const b = self.batch;
    const d = b.kernel.dinoRow(foe);
    const strength = @import("../dinosaurs/strike.zig").stockStrength(pig);
    // Before the blow, while a hunter it kills still has its packmates.
    const share = strength * dt / damage.health(b, foe);
    if (!d.has(sp.DEAD | sp.CARRIED)) lessons.hurt(b, foe, if (pig.kind == sp.GOAT) lessons.goat else lessons.pig, if (share < d.health) share else 1);
    if (damage.hurt(b, foe, strength * dt, null) or d.state != an.DS.DS_HUNT) return;
    var turn = @import("../dinosaurs/behavior.zig").Turn{ .batch = b, .searches = self.searches };
    const region = an.Ground.now().regionOf(d.x, d.z);
    try @import("../dinosaurs/herd.zig").repel(&turn, foe, region, pig.x, pig.z, strength * 0.6, false);
    self.searches = turn.searches;
}

pub fn defend(self: *Herd, i: usize, a: *an.Stock, rec: []const f64, dt: f64) !bool {
    if (a.kind != sp.PIG or a.growth < 1) return false;
    const b = self.batch;
    const k = b.kernel;
    const data = &b.stock.social[i];
    const flags: u32 = @intFromFloat(rec[@backingInt(an.Rec.R_FLAGS)]);
    if (data.opponent < 0 and flags & RF.RF_HUNTER != 0 and a.health >= 0.45 and data.tussle_cool == 0) {
        const id: usize = @intFromFloat(rec[@backingInt(an.Rec.R_HUNTER)]);
        const hunter = k.dinoAt(@intCast(id)) orelse return false;
        if (hunter.target < 0 or !hunter.has(sp.AFTER_STOCK) or damage.bodyMass(b, id) > 250) return false;
        const prey = k.stockAt(@intFromFloat(hunter.target)) orelse return false;
        if (prey != a and (prey.band != a.band or prey.region != a.region)) return false;
        if (prey != a and !a.has(SF.SF_MALE) and prey.mother != @as(f64, @floatFromInt(i))) return false;
        data.opponent = @intCast(id);
        data.rest = 9;
        a.scare_t = 0;
    }
    if (data.opponent < 0) return false;
    data.rest = tm.down(data.rest, dt);
    if (k.dinoAt(data.opponent)) |foe| {
        const dist = an.hyp(a.x - foe.x, a.z - foe.z);
        const chasing = foe.state == an.DS.DS_HUNT and !foe.has(sp.CARRIED | sp.DEAD);
        if (data.rest > 0 and dist * dist + (a.y - foe.y) * (a.y - foe.y) < 30 * 30 and a.health >= 0.3 and chasing) {
            a.state = ST.ST_DEFEND;
            if (dist < foe.girth + 1.5 and an.Ground.now().clear(a.x, a.z, foe.x, foe.z)) {
                // The tusks strike on their own cadence (Strike.stockTick).
                k.giveUp(i, a);
                const strike = @import("../dinosaurs/strike.zig");
                _ = strike.start(&data.manual, foe.x - a.x, foe.z - a.z, a.heading, strike.stockPeriod(a));
            } else _ = try self.go(i, a, foe.x, foe.z, true, ST.ST_DEFEND);
            return true;
        }
        if (chasing) {
            a.threat_x = foe.x;
            a.threat_z = foe.z;
            a.put(SF.SF_THREAT, true);
            a.scare_t = 2;
            a.hops = 0;
        }
    }
    a.state = ST.ST_GRAZE;
    data.opponent = -1;
    data.tussle_cool = 15;
    data.rest = 0;
    k.giveUp(i, a);
    return false;
}

/// Young ones graze this near their mother, with room for a step or two.
pub const by_mother = 3.5;

pub fn follow(self: *Herd, i: usize, a: *an.Stock) !bool {
    if (a.mother < 0) return false;
    const mother = self.batch.kernel.stockAt(@intFromFloat(a.mother));
    if (mother == null or mother.?.has(SF.SF_DEAD) or a.growth >= 1) {
        a.mother = -1;
        return false;
    }
    const adult = mother.?;
    const gap = an.hyp(a.x - adult.x, a.z - adult.z);
    if (adult.region != a.region or gap <= by_mother) return false;
    const angle = a.number * 2.4;
    return try self.go(i, a, adult.x + @sin(angle) * 1.1, adult.z + @cos(angle) * 1.1, gap > 5, ST.ST_FOLLOW) or
        try self.go(i, a, adult.x, adult.z, gap > 5, ST.ST_FOLLOW);
}

const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Target = @import("../dinosaurs/hunting.zig").Target;

/// Carcass.nearest. Pigs eat goat and dinosaur carrion, never other pigs.
/// They leave a dinosaur carcass alone while living dinosaurs are nearby.
pub fn carrion(b: *Batch, a: *const an.Stock, player: bool) ?Target {
    const k = b.kernel;
    const g = an.Ground.now();
    const region = g.regionOf(a.x, a.z);
    // A meal it has begun goes on until it is full.
    var best: f64 = if (player) 2 else if (a.state == ST.ST_SCAVENGE and a.hunger > 0.02)
        k.tune.Stock_SENSE
    else
        @min(k.tune.Stock_SENSE, needs.detour(needs.felt(a.hunger)));
    if (best == 0) return null;
    var near = k.index.near(a.x, a.z, best + 8);
    var found: ?Target = null;
    while (near.next()) |entry| {
        if (entry.flags & sp.DEAD == 0 or entry.kind() == sp.PIG) continue;
        const stock = entry.kind() == sp.GOAT;
        const target = @import("../dinosaurs/hunting.zig").lookup(b, entry.row(), stock, region) orelse continue;
        if (target.living()) continue;
        const gap = an.hyp(target.x - a.x, target.z - a.z);
        const edge = if (player and !stock) @max(0, gap - k.dinoRow(target.row).girth) else gap;
        if (edge >= best) continue;
        if (!stock and k.countNear(target.x, target.z, 10, 1 << sp.DINO, 0, sp.DEAD | sp.CARRIED) != 0) continue;
        if (player and !g.clear(a.x, a.z, target.x, target.z)) continue;
        best = edge;
        found = target;
    }
    return found;
}

/// A pig's full stomach, in kilograms of meat or eggs.
const pig_stomach = 8;
/// How near a pig stands to a nest to eat from it.
const egg_reach = 2;
/// How far off a pig smells a nest.
const egg_smell = 12;
/// Rooting feeds a pig well below this, so only a hungry one raids, and one
/// egg leaves it content.
const egg_hunger = 0.5;

/// The nest a pig can eat from where it stands (Matt, 2026-12-21).
pub fn eggs(b: *const Batch, a: *const an.Stock) ?usize {
    return if (a.kind == sp.PIG) herd.nestNear(b, a.x, a.z, egg_reach, null) else null;
}

pub fn swallowEgg(b: *Batch, a: *an.Stock, nest: usize) void {
    a.hunger = @max(0, a.hunger - herd.egg_kg / @as(f64, pig_stomach));
    herd.loseEgg(b, nest);
}

/// A reserve's hungry pigs eat the eggs of an unwatched nest within smell.
/// The rules for which nests are safe are the raiding dinosaurs' own.
fn raid(self: *Herd, i: usize, a: *an.Stock, dt: f64) !bool {
    const b = self.batch;
    const k = b.kernel;
    if (!k.env.reserve or a.growth < herd.raid_growth or a.hunger <= egg_hunger) return false;
    const g = an.Ground.now();
    const data = &b.stock.social[i];
    var best: ?usize = null;
    var reach: f64 = egg_smell;
    var effort: f64 = egg_smell;
    for (b.ecology.nests.items, 0..) |*n, at| {
        const q = g.m.cellCenter(@rem(@as(i64, n.cell), g.m.n), @divTrunc(@as(i64, n.cell), g.m.n));
        const gap = an.hyp(q.x - a.x, q.z - a.z);
        const far = gap * @import("../dinosaurs/nest_site.zig").climb(n.cell);
        if (far >= effort or @as(f64, @floatFromInt(g.m.region[n.cell])) != a.region or
            @import("../dinosaurs/brood.zig").guarded(b, n, null)) continue;
        effort = far;
        reach = gap;
        best = at;
    }
    const nest = best orelse {
        // Its parent is back, or the food is gone: stop walking to it.
        if (a.state == ST.ST_SCAVENGE) {
            k.giveUp(i, a);
            a.state = ST.ST_GRAZE;
            data.rest = 0;
        }
        return false;
    };
    const at = g.m.cellCenter(@rem(@as(i64, b.ecology.nests.items[nest].cell), g.m.n), @divTrunc(@as(i64, b.ecology.nests.items[nest].cell), g.m.n));
    const eating = a.state == ST.ST_SCAVENGE and a.has(SF.SF_HEAD_DOWN) and !a.has(SF.SF_GOAL);
    if (reach > egg_reach or !g.clear(a.x, a.z, at.x, at.z)) {
        a.put(SF.SF_HEAD_DOWN, false);
        return self.go(i, a, at.x, at.z, false, ST.ST_SCAVENGE);
    }
    k.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, true);
    a.state = ST.ST_SCAVENGE;
    // `rest` is the current activity's clock.
    data.rest = if (eating) tm.down(data.rest, dt) else herd.egg_time;
    if (data.rest > 0) return true;
    swallowEgg(b, a, nest);
    data.rest = herd.egg_time;
    return true;
}

pub fn takeMeat(b: *Batch, a: *an.Stock, target: Target, dt: f64) void {
    const meat = if (target.kind == .dinosaur) &b.plans[target.row].meat_kg else &b.stock.extra[target.row].meat_kg;
    const kg = @min(meat.*, @min(a.hunger, dt / b.kernel.tune.Game_DAY_LENGTH / b.kernel.tune.Stock_MEAL_DAYS) * pig_stomach);
    meat.* -= kg;
    a.hunger = @max(0, a.hunger - kg / pig_stomach);
}

fn scavenge(self: *Herd, i: usize, a: *an.Stock, dt: f64) !bool {
    const target = carrion(self.batch, a, false) orelse return false;
    if (an.hyp(target.x - a.x, target.z - a.z) > 2 or !an.Ground.now().clear(a.x, a.z, target.x, target.z))
        return self.go(i, a, target.x, target.z, false, ST.ST_SCAVENGE);
    self.batch.kernel.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, true);
    a.state = ST.ST_SCAVENGE;
    // A nest beside the carcass starts its own meal afterwards.
    self.batch.stock.social[i].rest = herd.egg_time;
    takeMeat(self.batch, a, target, dt);
    return true;
}

/// Whether it is hungry enough that food comes ahead of keeping to the herd's
/// ground by day, or ahead of sleep at night. A sleeper gets up later than
/// one on its feet stops, or it would rise and lie down for each mouthful.
pub fn forages(a: *const an.Stock) bool {
    return a.hunger > @as(f64, if (a.state == ST.ST_REST) 0.4 else 0.2);
}

/// Whether there is enough to eat where it stands to stop on a journey.
fn grazes(b: *const Batch, a: *const an.Stock) bool {
    const g = an.Ground.now();
    return daily.foodAt(b, a, g.cellOf(a.x), g.cellOf(a.z)) >= 0.25;
}

/// Whether its grazing ground hardly has more to eat than where it stands.
fn grazedOut(b: *const Batch, a: *const an.Stock) bool {
    const g = an.Ground.now();
    const there = daily.foodAt(b, a, g.cellOf(a.anchor_x), g.cellOf(a.anchor_z));
    return there < daily.foodAt(b, a, g.cellOf(a.x), g.cellOf(a.z)) + 0.15;
}

pub fn rejoin(self: *Herd, i: usize, a: *an.Stock, flags: u32, dt: f64) !bool {
    const k = self.batch.kernel;
    if (a.kind == sp.PIG and a.mother < 0 and (needs.felt(a.hunger) > 0 or a.state == ST.ST_SCAVENGE) and
        (try scavenge(self, i, a, dt) or try raid(self, i, a, dt))) return true;
    const journey = trek.travels(self.batch, a);
    const starving = a.hunger > 0.75;
    if (a.has(SF.SF_GOAL) or (starving and !journey) or a.thirst > 0.55) return false;
    if (!starving and a.herd <= 1 and a.band != 0 and a.state != ST.ST_REJOIN) {
        const act = k.rejoin(i, a, 80);
        if (act & ACT.ACT_PLAN != 0) try self.plan(i, a);
        if (act & ACT.ACT_MASK == ACT.ACT_MOVED) return true;
    }
    var spread = @import("stock_bands.zig").spread(a);
    if (self.batch.ecology.storm) spread *= 0.6;
    if (flags & RF.RF_KIN_FULL != 0) spread *= 2.2;
    const gap = an.hyp(a.x - a.center_x, a.z - a.center_z);
    if (!starving and a.herd > 1 and gap > spread * 1.3 and flags & RF.RF_KIN_FULL == 0 and
        try self.go(i, a, a.center_x, a.center_z, gap > spread * 2.2, ST.ST_REJOIN)) return true;
    // A hungry one that found better grass past the edge of the ground stays
    // on it. Called back each time, it would starve beside a good meadow.
    // On a journey the hungry stop to eat only where there is something left,
    // and then eat well. At night the herd sleeps where it is.
    const enough: f64 = if (a.state == ST.ST_GRAZE) 0.35 else 0.6;
    const stays = if (journey) k.env.dark or (a.hunger > enough and grazes(self.batch, a)) else forages(a) and grazedOut(self.batch, a);
    if (a.has(SF.SF_ANCHOR) and an.hyp(a.x - a.anchor_x, a.z - a.anchor_z) > spread * 1.6 and !stays) {
        // Each member has its own place on the grazing ground. If the pen
        // changed underfoot, give up the old ground and graze where we are.
        const angle = a.number * 2.4;
        const x = a.anchor_x + @sin(angle) * spread * 0.7;
        const z = a.anchor_z + @cos(angle) * spread * 0.7;
        if (try self.go(i, a, x, z, false, ST.ST_MOVE) or
            try self.go(i, a, a.anchor_x, a.anchor_z, false, ST.ST_MOVE)) return true;
        if (!k.ok(a, a.anchor_x, a.anchor_z)) {
            a.anchor_x = a.x;
            a.anchor_z = a.z;
        }
    }
    return false;
}
