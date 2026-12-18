//! Decisions layered on StockSense. The shared kernel passes alarms
//! through a herd, moves its rows and regrows the grass in every season.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const RF = an.RF;
const ACT = an.ACT;
const Herd = @import("../dinosaurs/hunting.zig").Herd;
const damage = @import("../dinosaurs/dino_damage.zig");

// Stock.gore counts as a defender's blow. The same tusks and retreat
// threshold apply whether the player or the herd controls this pig.
pub fn gore(self: *Herd, pig: *const an.Stock, foe: usize, dt: f64) !void {
    const b = self.batch;
    const d = b.kernel.dinoRow(foe);
    const strength = 6.0;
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
    if (data.defender < 0 and flags & RF.RF_HUNTER != 0 and a.health >= 0.45 and data.tussle_cool == 0) {
        const id: usize = @intFromFloat(rec[@backingInt(an.Rec.R_HUNTER)]);
        const hunter = k.dinoAt(@intCast(id)) orelse return false;
        if (hunter.target < 0 or !hunter.has(sp.AFTER_STOCK) or damage.bodyMass(b, id) > 250) return false;
        const prey = k.stockAt(@intFromFloat(hunter.target)) orelse return false;
        if (prey != a and (prey.band != a.band or prey.region != a.region)) return false;
        if (prey != a and !a.has(SF.SF_MALE) and prey.mother != @as(f64, @floatFromInt(i))) return false;
        data.defender = @intCast(id);
        data.rest = 9;
        a.scare_t = 0;
    }
    if (data.defender < 0) return false;
    data.rest = @max(0, data.rest - dt);
    if (k.dinoAt(data.defender)) |foe| {
        const dist = an.hyp(a.x - foe.x, a.z - foe.z);
        const chasing = foe.state == an.DS.DS_HUNT and !foe.has(sp.CARRIED | sp.DEAD);
        if (data.rest > 0 and dist * dist + (a.y - foe.y) * (a.y - foe.y) < 30 * 30 and a.health >= 0.3 and chasing) {
            a.state = ST.ST_DEFEND;
            if (dist < foe.girth + 1.5 and an.Ground.now().clear(a.x, a.z, foe.x, foe.z)) {
                k.giveUp(i, a);
                try gore(self, a, @intCast(data.defender), dt);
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
    data.defender = -1;
    data.tussle_cool = 15;
    data.rest = 0;
    k.giveUp(i, a);
    return false;
}

pub fn follow(self: *Herd, i: usize, a: *an.Stock) !bool {
    if (a.mother < 0) return false;
    const mother = self.batch.kernel.stockAt(@intFromFloat(a.mother));
    if (mother == null or mother.?.has(SF.SF_DEAD) or a.growth >= 1) {
        a.mother = -1;
        return false;
    }
    const adult = mother.?;
    const gap = an.hyp(a.x - adult.x, a.z - adult.z);
    if (adult.region != a.region or gap <= 2.2) return false;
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
    var best: f64 = if (player) 2 else k.tune.Stock_SENSE;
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

pub fn takeMeat(b: *Batch, a: *an.Stock, target: Target, dt: f64) void {
    const meat = if (target.kind == .dinosaur) &b.plans[target.row].meat_kg else &b.stock.extra[target.row].meat_kg;
    const kg = @min(meat.*, @min(a.hunger, dt / b.kernel.tune.Game_DAY_LENGTH / b.kernel.tune.Stock_MEAL_DAYS) * 8);
    meat.* -= kg;
    a.hunger = @max(0, a.hunger - kg / 8);
}

fn scavenge(self: *Herd, i: usize, a: *an.Stock, dt: f64) !bool {
    const target = carrion(self.batch, a, false) orelse return false;
    if (an.hyp(target.x - a.x, target.z - a.z) > 2 or !an.Ground.now().clear(a.x, a.z, target.x, target.z))
        return self.go(i, a, target.x, target.z, false, ST.ST_SCAVENGE);
    self.batch.kernel.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, true);
    a.state = ST.ST_SCAVENGE;
    takeMeat(self.batch, a, target, dt);
    return true;
}

pub fn rejoin(self: *Herd, i: usize, a: *an.Stock, flags: u32, dt: f64) !bool {
    const k = self.batch.kernel;
    if (a.kind == sp.PIG and a.mother < 0 and (a.hunger > 0.3 or a.state == ST.ST_SCAVENGE) and try scavenge(self, i, a, dt)) return true;
    if (a.has(SF.SF_GOAL) or a.hunger > 0.75 or a.thirst > 0.55) return false;
    if (a.herd <= 1 and a.band != 0 and a.state != ST.ST_REJOIN) {
        const act = k.rejoin(i, a, 80);
        if (act & ACT.ACT_PLAN != 0) try self.plan(i, a);
        if (act & ACT.ACT_MASK == ACT.ACT_MOVED) return true;
    }
    var spread = @import("stock_bands.zig").spread(a);
    if (self.batch.ecology.storm) spread *= 0.6;
    if (flags & RF.RF_KIN_FULL != 0) spread *= 2.2;
    const gap = an.hyp(a.x - a.center_x, a.z - a.center_z);
    if (a.herd > 1 and gap > spread * 1.3 and flags & RF.RF_KIN_FULL == 0 and
        try self.go(i, a, a.center_x, a.center_z, gap > spread * 2.2, ST.ST_REJOIN)) return true;
    if (a.has(SF.SF_ANCHOR) and an.hyp(a.x - a.anchor_x, a.z - a.anchor_z) > spread * 1.6) {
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

fn rest(a: *an.Stock, st: u32) bool {
    a.state = @floatFromInt(st);
    a.put(SF.SF_HEAD_DOWN, false);
    return true;
}

pub fn leisure(self: *Herd, i: usize, a: *an.Stock, flags: u32, rng: *park.rng.Rng, dt: f64, tick: u64) !bool {
    const b = self.batch;
    const k = b.kernel;
    const data = &b.stock.social[i];
    const g = an.Ground.now();
    if (k.env.dark and a.hunger < 0.7 and a.thirst < 0.55) return rest(a, ST.ST_REST);
    if (b.ecology.storm and a.hunger < 0.5 and a.thirst < 0.55) return rest(a, ST.ST_SHELTER);
    if (a.hunger > 0.6 or a.thirst > 0.55) {
        data.rest = 0;
        return false;
    }
    if (data.rest > 0) {
        data.rest = @max(0, data.rest - dt);
        if (a.state == ST.ST_WALLOW) a.mud = 1;
        if (data.rest > 0) return true;
    }
    if (a.hunger >= 0.4) return false;
    const day: u64 = @intFromFloat(k.tune.Game_DAY_LENGTH * @import("../../integration/clock.zig").HZ);
    const local = tick % (day + if (k.env.reserve) @as(u64, 240 * @import("../../integration/clock.zig").HZ) else 0);
    const noon = local * 100 >= 35 * day and local * 100 < 70 * day;
    if (noon and a.kind == sp.PIG and flags & RF.RF_BY_WATER != 0 and data.wallow_cool == 0) {
        data.rest = rng.range(12, 25);
        data.wallow_cool = rng.range(200, 400);
        a.mud = 1;
        return rest(a, ST.ST_WALLOW);
    }
    if (noon and a.kind == sp.GOAT and g.m.treeFraction(g.cellOf(a.x), g.cellOf(a.z), 2) > 0.14 and rng.float() < 0.025) {
        data.rest = rng.range(8, 16);
        return rest(a, ST.ST_SHADE);
    }
    if (a.herd >= 4 and flags & RF.RF_WATCHED == 0 and rng.float() < 0.02) {
        data.rest = rng.range(4, 8);
        return rest(a, ST.ST_WATCH);
    }
    if (a.kind == sp.GOAT and a.has(SF.SF_MALE) and flags & RF.RF_ADULT != 0 and data.tussle_cool == 0 and rng.float() < 0.03) {
        var near = k.index.near(a.x, a.z, 12);
        while (near.next()) |entry| {
            if (entry.kind() != sp.GOAT or entry.row() == i) continue;
            const j = entry.row();
            const rival = k.stockRow(j);
            const other = &b.stock.social[j];
            if (rival.has(SF.SF_DEAD | SF.SF_CONTROLLED) or !rival.has(SF.SF_MALE) or rival.growth < 1 or rival.band != a.band or rival.region != a.region or other.tussle_cool > 0) continue;
            const gap = an.hyp(a.x - rival.x, a.z - rival.z);
            if (gap > 12 or !g.clear(a.x, a.z, rival.x, rival.z)) continue;
            if (gap > 2) return self.go(i, a, rival.x, rival.z, true, ST.ST_BUTT);
            data.tussle_cool = rng.range(50, 100);
            other.tussle_cool = data.tussle_cool;
            data.rest = 3;
            other.rest = 3;
            if (rng.float() < 0.5) data.wins +|= 1 else other.wins +|= 1;
            k.giveUp(j, rival);
            _ = rest(rival, ST.ST_BUTT);
            return rest(a, ST.ST_BUTT);
        }
    }
    return false;
}
