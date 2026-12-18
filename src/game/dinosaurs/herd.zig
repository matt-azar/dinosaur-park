//! Contact decisions are local to the animal's spatial neighborhood. The
//! census supplies the herd center and identities even on widely spaced trips.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const Routine = ai.Routine;
const damage = @import("dino_damage.zig");
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;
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

fn to(self: *Routine, x: f64, z: f64, action: ai.State) !bool {
    const g = self.g;
    const cx = g.cellOf(x);
    const cz = g.cellOf(z);
    if (g.regionAt(cx, cz) != self.region) return false;
    return self.routeTo(@intCast(g.m.index(cx, cz)), action);
}

fn flee(self: *Routine, foe: *const an.Dino) !bool {
    return fleeFrom(self, foe.x, foe.z);
}

pub fn fleeFrom(self: *Routine, x0: f64, z0: f64) !bool {
    const d = self.d;
    const w = &self.plan.wild;
    const heading = std.math.atan2(d.x - x0, d.z - z0);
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
    if (d.armed != 0 and try shelter(self, x, z)) return true;
    return fleeFrom(self, x, z);
}

fn shelter(self: *Routine, x: f64, z: f64) !bool {
    const d = self.d;
    const b = self.turn.batch;
    var guard: ?*const an.Dino = null;
    var near: f64 = 30;
    for (b.kernel.d_live, 0..) |present, i| {
        if (present == 0 or i == self.id or b.plans[i].wild.species != self.plan.wild.species) continue;
        const candidate = b.kernel.dinoRow(i);
        if (candidate.armed == 0 or candidate.growth <= 0.7 or candidate.has(sp.DEAD | sp.CARRIED | sp.GONE) or
            state(candidate) == .sleep or b.plans[i].wild.airborne) continue;
        const gap = distance(d, candidate);
        if (gap >= near or self.g.regionOf(candidate.x, candidate.z) != self.region) continue;
        guard = candidate;
        near = gap;
    }
    const adult = guard orelse return false;
    if (near < 5 + adult.girth) {
        pause(self.plan, d, .watch, 2);
        self.facePoint(x, z);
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

fn alert(self: *Routine) !bool {
    const d = self.d;
    const b = self.turn.batch;
    const w = &self.plan.wild;
    if (state(d) == .hunt or state(d) == .fight or state(d) == .defend or state(d) == .flee) return false;
    const reach: f64 = if (state(d) == .watch) 46 else 36;
    const dark: f64 = if (b.kernel.env.dark and !w.kind.profile().night) b.kernel.tune.Dinosaur_NIGHT_SIGHT else 1;
    const nerve: f64 = if (d.hunger > 0.85 or d.thirst > 0.85) 0.6 else 1;
    var near = b.kernel.index.near(d.x, d.z, reach);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == self.id or entry.flags & (sp.CARNIVORE | sp.DEAD | sp.CARRIED) != sp.CARNIVORE) continue;
        const fi = entry.row();
        const f = b.kernel.dinoRow(fi);
        if (f.has(sp.DEAD | sp.CARRIED) or b.plans[fi].wild.airborne or self.g.regionOf(f.x, f.z) != self.region) continue;
        const raiding = b.plans[fi].wild.food == .eggs;
        if ((f.state != DS.DS_HUNT and !raiding) or f.has(sp.AFTER_STOCK)) continue;
        const stalk: f64 = if (f.has(sp.STALKING)) b.kernel.tune.Dinosaur_STALK_SEEN else 1;
        const gap = distance(d, f);
        if (gap > reach * dark * stalk * nerve) continue;
        var guard = false;
        if (raiding) {
            const n = b.ecology.nests.items[b.ecology.index(b.plans[fi].wild.raid) orelse continue];
            if (d.number != @as(f64, @floatFromInt(n.mother)) and !(d.has(sp.CARNIVORE) and d.number == @as(f64, @floatFromInt(n.sire)))) continue;
            guard = d.growth >= 1 and damage.bodyMass(b, fi) < 2.5 * damage.bodyMass(b, self.id);
        } else if (f.skip >= 0) {
            const prey: usize = @intFromFloat(f.skip);
            const victim = b.kernel.dinoAt(@intCast(prey)) orelse continue;
            if (victim != d and b.plans[prey].wild.species != w.species) continue;
            guard = d.armed != 0 and d.growth > 0.7 and (victim == d or distance(d, victim) < 24 or b.plans[prey].wild.mother == @as(u32, @intFromFloat(d.number)));
        } else continue;
        if (guard and d.health >= 0.35) {
            pause(self.plan, d, .defend, 14);
            d.skip = @floatFromInt(fi);
            return true;
        }
        if (try flee(self, f)) return true;
    }
    return false;
}

fn challenge(self: *Routine) bool {
    const d = self.d;
    if (!d.has(sp.MALE) or d.growth < 1 or d.beaten > 0 or d.fight_cool > 0 or d.health < 0.6 or d.hunger > 0.7 or d.thirst > 0.7) return false;
    const b = self.turn.batch;
    const w = &self.plan.wild;
    const territorial = b.kernel.env.reserve and w.kind.profile().territory > 0;
    const reach: f64 = if (territorial) 45 else 9;
    if (self.rng.float() > @as(f64, if (territorial) 0.16 else 0.018)) return false;
    var near = b.kernel.index.near(d.x, d.z, reach);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.MALE | sp.ASLEEP) != sp.MALE or entry.row() == self.id) continue;
        const f = b.kernel.dinoRow(entry.row());
        const other = &b.plans[entry.row()];
        if (other.wild.species != w.species or other.wild.airborne or f.growth < 1 or f.beaten > 0 or f.fight_cool > 0 or f.health < 0.6) continue;
        if (territorial and (w.band == other.wild.band or w.band == 0 or other.wild.band == 0)) continue;
        if (!territorial and w.group_size < 2) continue;
        if (f.has(sp.DEAD | sp.CARRIED) or @as(u32, @intFromFloat(f.dflags)) & an.DF.DF_CONTROLLED != 0) continue;
        if (f.state != DS.DS_IDLE and f.state != DS.DS_WATCH and f.state != 1) continue;
        if (distance(d, f) > reach or self.g.regionOf(f.x, f.z) != self.region) continue;
        const next: ai.State = if (territorial) .fight else .spar;
        const duration: f64 = if (territorial) 30 else 9;
        pause(self.plan, d, next, duration);
        pause(other, f, next, duration);
        d.skip = @floatFromInt(entry.row());
        f.skip = @floatFromInt(self.id);
        w.challenged = park.world.get().tick;
        return true;
    }
    return false;
}

fn resolve(self: *Routine, i: usize) void {
    const b = self.turn.batch;
    const d = self.d;
    const f = b.kernel.dinoRow(i);
    const hard = state(d) == .fight;
    const lose = d.health * damage.bodyMass(b, self.id) < f.health * damage.bodyMass(b, i);
    const winner = if (lose) i else self.id;
    const loser = if (lose) self.id else i;
    b.plans[winner].wild.wins +|= 1;
    const defeated = b.kernel.dinoRow(loser);
    if (hard) {
        defeated.beaten = 2;
        b.plans[loser].wild.band = 0;
    }
    for ([_]usize{ winner, loser }) |id| {
        const rival = b.kernel.dinoRow(id);
        rival.fight_cool = b.kernel.tune.Game_DAY_LENGTH * @as(f64, if (hard) 1 else 0.25);
        if (!rival.has(sp.DEAD)) pause(&b.plans[id], rival, .watch, 3);
    }
}

fn contest(self: *Routine, dt: f64, thinking: bool) !void {
    const d = self.d;
    const p = self.plan;
    const b = self.turn.batch;
    const i = target(self) orelse return pause(p, d, .watch, 3);
    const f = b.kernel.dinoRow(i);
    p.timer -= dt;
    const guard = state(d) == .defend;
    const eggs = b.plans[i].wild.food == .eggs;
    if (guard) {
        if ((!eggs and f.state != DS.DS_HUNT) or p.timer <= 0 or d.health < 0.3) return pause(p, d, .watch, 3);
    } else {
        if (f.state != d.state or f.skip != @as(f64, @floatFromInt(self.id))) return pause(p, d, .watch, 3);
        if (@min(d.health, f.health) < 0.4 or p.timer <= 0) return resolve(self, i);
    }
    const gap = distance(d, f);
    if (gap > d.girth + f.girth + 2 or !self.g.clear(d.x, d.z, f.x, f.z)) {
        if (guard and gap > 14) {
            p.route.clear();
            self.facePoint(f.x, f.z);
            return;
        }
        if (thinking or p.route.empty()) {
            const saved = p.timer;
            if (try to(self, f.x, f.z, state(d))) {
                p.timer = saved;
                d.skip = @floatFromInt(i);
            }
        }
        return;
    }
    p.route.clear();
    self.facePoint(f.x, f.z);
    if (state(d) == .spar) return;
    const def = &b.ecology.species[p.wild.species];
    const strength = if (guard) 0.6 * @max(@as(f64, def.defense), 0.6 * p.attack) else 0.12 * p.attack;
    if (damage.hurt(b, i, strength * dt, self.id)) {
        p.wild.wins +|= 1;
        return pause(p, d, .watch, 3);
    }
    if (guard) {
        f.struck_t = 0;
        if (eggs) f.raid_rest = 480;
        const threshold = 0.6 - 0.3 * std.math.clamp((f.hunger - 0.5) / 0.45, 0, 1);
        if (eggs or f.health < threshold) {
            f.hunt_rest = 25;
            pause(&b.plans[i], f, .watch, 3);
        }
    }
}

pub fn live(self: *Routine, dt: f64, thinking: bool) !bool {
    if (self.turn.batch.ecology.species.len == 0) return false;
    const d = self.d;
    const p = self.plan;
    if (thinking and self.turn.searches > 0 and try alert(self)) return true;
    if (try @import("carcass_rank.zig").live(self, dt, thinking)) return true;
    switch (state(d)) {
        .fight, .spar, .defend => {
            try contest(self, dt, thinking);
            return true;
        },
        .flee => {
            p.timer -= dt;
            if (p.timer <= 0 or p.route.empty()) pause(p, d, .watch, 2);
            return true;
        },
        .play => {
            try @import("play.zig").step(self, dt, thinking);
            return true;
        },
        .greet, .follow => {
            const now = park.world.get().tick;
            if (state(d) == .greet and p.reply_at != 0 and now >= p.reply_at) {
                p.wild.called = now;
                p.reply_at = 0;
            }
            p.timer -= dt;
            if (p.timer <= 0 or d.hunger >= 0.75 or d.thirst >= 0.75 or (state(d) != .greet and p.route.empty())) pause(p, d, .idle, 0);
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
    if (@import("play.zig").start(self) or challenge(self)) return true;
    if (w.group_size < 2) return false;
    const center = an.hyp(w.center_x - d.x, w.center_z - d.z);
    if (d.growth < 0.75 and w.mother != 0) {
        var near = b.kernel.index.near(d.x, d.z, 64);
        while (near.next()) |entry| {
            if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
            const mother = b.kernel.dinoRow(entry.row());
            if (mother.number != @as(f64, @floatFromInt(w.mother))) continue;
            if (distance(d, mother) > 6 and try to(self, mother.x, mother.z, .follow)) {
                self.plan.timer = 10;
                return true;
            }
            break;
        }
    }
    if (b.kernel.env.reserve and center > @as(f64, @floatFromInt(profile.spread)) * self.g.cell() * 1.5 and w.leader != @as(u32, @intFromFloat(d.number))) {
        if (try to(self, w.center_x + self.rng.range(-3, 3), w.center_z + self.rng.range(-3, 3), .follow)) {
            self.plan.timer = 15;
            return true;
        }
    }
    const species = b.ecology.species[w.species];
    const chance: f64 = if (species.social[0] > 1) 0.58 else if (d.has(sp.CARNIVORE)) 0.09 else 0.28;
    const bonus: f64 = if (w.temperament(d.number) == .sociable) 0.24 else 0;
    if (d.growth >= 0.6 and self.rng.float() >= chance + bonus) return false;
    return companion(self);
}

const hz = @import("../../integration/clock.zig").HZ;

fn ready(p: *const @import("dinos.zig").Plan, d: *const an.Dino, now: u64) bool {
    if (p.reply_at != 0 or p.routine.available > now or p.routine.errand == .ranger or p.wild.airborne or d.hunger > 0.5 or d.thirst > 0.5) return false;
    if (@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0) return false;
    if (p.wild.called == 0) return true;
    // Derive the cooldown from this call, so rechecking it doesn't roll
    // a new wait and resuming a park doesn't reset the social clock.
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(d.number), p.wild.called, 0x6772656574);
    const delay = if (p.wild.temperament(d.number) == .sociable) 18 + rng.below(13) else 30 + rng.below(19);
    return now -| p.wild.called >= delay * hz;
}

// Follow the shipping DinoRoutine's companion scoring within a single region.
// Search the local index. Don't drag an animal out of a meal or a hunt.
fn companion(self: *Routine) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const w = &self.plan.wild;
    const now = park.world.get().tick;
    if (!ready(self.plan, d, now)) return false;
    var near = b.kernel.index.near(d.x, d.z, 40);
    var best: ?usize = null;
    var closest = std.math.inf(f64);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const i = entry.row();
        if (i == self.id or b.plans[i].wild.species != w.species) continue;
        if (b.kernel.env.reserve and w.band != b.plans[i].wild.band) continue;
        const other = b.kernel.dinoRow(i);
        if (other.number <= 0 or other.number > std.math.maxInt(u32)) continue;
        switch (state(other)) {
            .to_water, .drink => if (d.thirst <= 0.26 or b.plans[i].goal < 0) continue,
            .idle, .wander, .patrol, .watch, .investigate => if (!ready(&b.plans[i], other, now)) continue,
            else => continue,
        }
        var score = distance(d, other);
        if (score > 40 or self.g.regionOf(other.x, other.z) != self.region) continue;
        if (d.growth < 0.6 and other.growth >= 0.8) score -= 30;
        const number: u32 = @intFromFloat(other.number);
        if (number == self.plan.familiar) score -= 6;
        if (number == w.mother) score -= 40;
        if (best == null or score < closest or (score == closest and i < best.?)) {
            best = i;
            closest = score;
        }
    }
    const slot = best orelse return false;
    const other = b.kernel.dinoRow(slot);
    if (state(other) == .to_water or state(other) == .drink) return self.goDrink(b.plans[slot].goal);
    const gap = distance(d, other);
    const space = 2.0 + d.girth + other.girth;
    if (gap > space + 3) {
        const portion = space / gap;
        if (!try to(self, std.math.lerp(other.x, d.x, portion), std.math.lerp(other.z, d.z, portion), .follow)) return false;
        self.plan.timer = 10;
        return true;
    }
    if (gap < 0.8 * space or !self.g.clear(d.x, d.z, other.x, other.z)) return false;
    if (d.number <= 0 or d.number > std.math.maxInt(u32)) return false;
    var reply = Routine.init(self.turn, slot, self.region, now);
    for ([_]*Routine{ self, &reply }, [_]*const an.Dino{ other, d }) |actor, partner| {
        pause(actor.plan, actor.d, .greet, 4);
        actor.facePoint(partner.x, partner.z);
        actor.d.skip = @floatFromInt(if (actor == self) slot else self.id);
        actor.plan.familiar = @intFromFloat(partner.number);
        actor.plan.wild.ease = @min(1, actor.plan.wild.ease + 0.15);
    }
    w.called = now;
    reply.plan.reply_at = now + 26; // 1.7 s at 15 Hz
    return true;
}

pub fn raid(self: *Routine) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    if (!b.kernel.env.reserve or d.raid_rest > 0 or d.hunger < 0.25 or p.food_kg * d.meal > 60) return false;
    var reach: f64 = if (d.hunger > 0.5) 70 else 30;
    var best: ?usize = null;
    const g = self.g;
    for (b.ecology.nests.items, 0..) |n, i| {
        if (n.species == p.wild.species or g.m.region[n.cell] != self.region) continue;
        const at = self.center(@intCast(n.cell));
        const gap = an.hyp(at.x - d.x, at.z - d.z);
        if (gap >= reach) continue;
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
    const e = &self.turn.batch.ecology;
    const i = e.index(p.wild.raid) orelse return pause(p, d, .idle, 0);
    const n = &e.nests.items[i];
    if (n.cell != p.wild.food_cell) return pause(p, d, .idle, 0);
    if (!p.route.empty()) return;
    const at = self.center(p.wild.food_cell);
    if (an.hyp(at.x - d.x, at.z - d.z) > d.head_front + 2 or !self.g.clear(at.x, at.z, d.x, d.z)) return pause(p, d, .idle, 0);
    if (state(d) != .eat) {
        d.state = DS.DS_EAT;
        p.timer = 3;
    }
    p.timer -= dt;
    if (p.timer > 0) return;
    n.count -= 1;
    self.turn.stats.meals += 1;
    self.turn.stats.meat_meals += 1;
    d.hunger = @max(0, d.hunger - 4 / (p.food_kg * (0.25 + 0.75 * d.growth) * d.meal));
    if (n.count == 0) {
        _ = e.nests.orderedRemove(i);
        return pause(p, d, .idle, 0);
    }
    if (d.hunger < 0.1) return pause(p, d, .idle, 0);
    p.timer = 3;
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
    const cell = land.m.cellOf(p.x, p.z);
    const possible = p.exposed() and p.spared_until <= s.time.tick and land.m.inBounds(cell.x, cell.z) and
        (s.isReserve() or !@import("../staff/operations.zig").guardNear(s, p.x, p.z, 12));
    const region = if (possible) land.regionOf(p.x, p.z) else -1;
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
    const Batch = @import("dinos.zig").DinoBatch;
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
        try t.expect(try companion(&actor));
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
