//! Predation.might and pick. Hunt with a nearby partner in a park or
//! the whole local pack in a reserve. Stock and carrion have no armor.
const std = @import("std");
const park = @import("park");
const dinos = @import("dinos.zig");
const Batch = dinos.DinoBatch;
const hunting = @import("hunting.zig");
const stalking = @import("stalking.zig");
const outsized = @import("outsized.zig");
const Target = hunting.Target;
const an = park.animals;
const sp = park.spatial;
const needs = @import("needs.zig");
const DS = an.DS;

pub fn count(b: *Batch) void {
    const k = b.kernel;
    b.ecology.totals = @splat(0);
    b.ecology.stock_counts = @splat(0);
    for (k.d_live, 0..) |live, i| {
        if (live != 0 and !k.dinoRow(i).has(sp.DEAD | sp.CARRIED)) b.ecology.totals[b.plans[i].wild.species] += 1;
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (!a.has(an.SF.SF_DEAD | an.SF.SF_GONE)) b.ecology.stock_counts[@intFromBool(a.kind == sp.PIG)] += 1;
    }
}

fn hp(b: *const Batch, d: *const an.Dino, p: *const dinos.Plan) f64 {
    const rated = @as(f64, b.ecology.species[p.wild.species].health) * (0.4 + 0.6 * d.growth);
    return if (b.kernel.env.reserve) rated * p.growth.build * p.growth.build else rated;
}

const Pack = struct {
    limit: f64,
    bite: f64,
    assisting: ?Target = null,
};

/// How many times its own strength a lone hunter takes on.
fn daring(reserve: bool, scarce: bool) f64 {
    return if (reserve) (if (scarce) 2.2 else 1.6) else (if (scarce) 4 else 2.4);
}

/// Whether hunter `i`, alone and not starving, would try prey this strong.
pub fn manages(b: *const Batch, i: usize, prey: usize) bool {
    return hp(b, b.kernel.dinoRow(prey), &b.plans[prey]) <= hp(b, b.kernel.dinoRow(i), &b.plans[i]) * daring(b.kernel.env.reserve, false);
}

fn gather(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32) Pack {
    const reserve = b.kernel.env.reserve;
    var pack = Pack{ .limit = hp(b, d, p) * daring(reserve, d.hunger > 0.85), .bite = p.attack * (0.4 + 0.6 * d.growth) };
    if (!reserve and b.ecology.species[p.wild.species].social[0] <= 1) return pack;
    const reach: f64 = if (reserve) 60 else 24;
    const g = an.Ground.now();
    var nearest: ?usize = null;
    var nearest_sq = std.math.inf(f64);
    var near = b.kernel.index.near(d.x, d.z, reach);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.ASLEEP) != 0) continue;
        const other = b.kernel.dinoRow(entry.row());
        if (other == d or (reserve and other.growth < 0.5)) continue;
        const ally = &b.plans[entry.row()];
        if (ally.wild.species != p.wild.species or ally.wild.airborne) continue;
        const dx = d.x - other.x;
        const dy = d.y - other.y;
        const dz = d.z - other.z;
        const gap_sq = dx * dx + dy * dy + dz * dz;
        if (gap_sq > reach * reach or g.regionOf(other.x, other.z) != r) continue;
        if (!reserve) {
            // A park hunter has one partner. A chase already under way
            // takes priority, then the closest available animal.
            if (other.hunger <= 0.5 or other.thirst > 0.75) continue;
            switch (@import("behavior.zig").state(other)) {
                .sleep, .rampage, .flee, .drink, .to_water, .eat, .to_food => continue,
                .hunt => {
                    nearest = entry.row();
                    pack.assisting = hunting.current(b, other, r);
                    break;
                },
                else => {},
            }
            if (gap_sq < nearest_sq) {
                nearest = entry.row();
                nearest_sq = gap_sq;
            }
            continue;
        }
        if (p.wild.band == 0 or ally.wild.band != p.wild.band) continue;
        pack.limit += 1.1 * hp(b, other, ally);
        pack.bite += ally.attack * (0.4 + 0.6 * other.growth);
        if (other.state == DS.DS_HUNT and pack.assisting == null) pack.assisting = hunting.current(b, other, r);
    }
    if (nearest) |row| {
        const other = b.kernel.dinoRow(row);
        const ally = &b.plans[row];
        pack.limit += 1.1 * hp(b, other, ally);
        pack.bite += ally.attack * (0.4 + 0.6 * other.growth);
    }
    return pack;
}

fn guards(b: *Batch, prey: usize) f64 {
    const d = b.kernel.dinoRow(prey);
    const w = &b.plans[prey].wild;
    var defense: f64 = if (d.growth > 0.7) b.ecology.species[w.species].defense else 0;
    if (d.has(sp.CARNIVORE) or w.band == 0) return defense;
    var near = b.kernel.index.near(d.x, d.z, 24);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & sp.GUARD == 0 or entry.row() == prey) continue;
        const other = b.kernel.dinoRow(entry.row());
        const ally = &b.plans[entry.row()].wild;
        if (other.has(sp.DEAD | sp.CARRIED) or ally.band != w.band or ally.species != w.species) continue;
        if (an.hyp(other.x - d.x, other.z - d.z) < 24) defense += b.ecology.species[ally.species].defense;
    }
    return defense;
}

fn takes(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, prey: usize, pack: Pack) bool {
    const victim = b.kernel.dinoRow(prey);
    const plan = &b.plans[prey];
    const w = &plan.wild;
    const strength = hp(b, victim, plan);
    if (victim == d or w.species == p.wild.species or strength > pack.limit or victim.has(sp.DEAD | sp.CARRIED) or w.airborne) return false;
    const hunter = victim.has(sp.CARNIVORE);
    if (hunter and !outsized.tempts(b, d, p, prey)) return false;
    if (!b.kernel.env.reserve) return true;
    if (victim.state == DS.DS_SLEEP) return true;
    const hunter_hp = hp(b, d, p);
    if (w.kind.profile().safe and victim.growth >= 0.8 and victim.health > 0.4) return false;
    if (!hunter and b.ecology.totals[w.species] < 10 and d.hunger < 0.85) return false;
    const risk = guards(b, prey);
    if (risk >= 18 and d.health < 0.55 and d.hunger < 0.85) return false;
    return risk * strength * victim.health / @max(1, pack.bite) <= d.health * hunter_hp * @as(f64, if (d.hunger >= 0.85) 0.6 else 0.4);
}

fn fed(b: *const Batch, r: i32) bool {
    const g = an.Ground.now();
    for (b.stock.feeders) |f| {
        if (f.on and f.cell >= 0 and g.regionAt(@rem(f.cell, g.n()), @divTrunc(f.cell, g.n())) == r) return true;
    }
    return false;
}

fn stockAvailable(b: *const Batch, a: *const an.Stock, desperate: bool) bool {
    if (desperate or a.has(an.SF.SF_CONTROLLED)) return true;
    // The original ten-animal respite pools both kinds. Also protect the
    // last few of either kind when the other herd is still plentiful.
    const counts = b.ecology.stock_counts;
    return counts[0] + counts[1] >= 10 and counts[@intFromBool(a.kind == sp.PIG)] >= 5;
}

fn quarryHunter(b: *const Batch, p: *const dinos.Plan, small: bool) bool {
    const def = &b.ecology.species[p.wild.species];
    return small and !def.aquatic and !def.fisher;
}

/// As far as a hungry hunter follows its nose to prey it can't see, meters.
/// It used to be the whole island, so nothing lived out of its reach.
const scent_m = 150;

// Scent gives a destination, never a lock on distant prey. At the next
// decision nearby meat, water or danger can interrupt the approach. Sample
// evenly from the stable slots, rotating the sample as the hunter moves.
pub fn scent(b: *Batch, id: usize, region: i32) ?i32 {
    const d = b.kernel.dinoRow(id);
    const p = &b.plans[id];
    if (!b.kernel.env.reserve or b.ecology.species.len == 0 or d.growth <= 0.3 or d.hunger <= 0.25 or p.attack <= 0) return null;
    const small = p.food_kg * (0.25 + 0.75 * d.growth) * d.meal < 60;
    const quarry = quarryHunter(b, p, small) and d.hunt_rest <= 0;
    if (!quarry and d.hunger <= 0.65) return null;
    const pack = gather(b, d, p, region);
    var best: ?i32 = null;
    var nearest: f64 = scent_m;
    var preferred = false;
    for ([_]bool{ false, true }) |stock| {
        if (stock and (preferred or d.hunger <= 0.65)) break;
        const slots = if (stock) b.stock.slots else b.slots;
        const samples = @min(slots, if (stock) @as(usize, 24) else 64);
        const offset = dinos.firstDue(park.world.get().tick +% id, slots);
        for (0..samples) |i| {
            const row = (offset + i * slots / samples) % slots;
            const target = hunting.lookup(b, row, stock, region) orelse continue;
            if (!target.living() or std.mem.findScalar(i32, &p.refused, target.cell) != null) continue;
            const distance = target.distance(d) * if (d.hunger < 0.85) an.trouble(d, target.x, target.z) else 1;
            const natural = !stock and quarry and b.plans[row].wild.kind.profile().quarry and distance < 300;
            if (!natural and (d.hunger <= 0.65 or preferred)) continue;
            if (preferred == natural and distance >= nearest) continue;
            if (stock) {
                if (!stockAvailable(b, b.kernel.stockRow(row), d.hunger >= 0.85)) continue;
            } else if (b.kernel.dinoRow(row).has(sp.CARNIVORE) or !takes(b, d, p, row, pack)) continue;
            if (stalking.of(p.wild.kind).shore > 0 and d.hunger < 0.75 and !stalking.byShore(target)) continue;
            // A failed close approach shouldn't become a perpetual patrol.
            if (distance < 3) continue;
            nearest = distance;
            preferred = natural;
            best = target.cell;
        }
    }
    return best;
}

pub fn prowl(actor: *@import("behavior.zig").Routine) !bool {
    const d = actor.d;
    const goal = scent(actor.turn.batch, actor.id, actor.region) orelse return false;
    if (@import("behavior.zig").state(d) == .patrol and d.prowl_t > 0 and !actor.plan.route.empty()) return true;
    if (!try actor.routeTo(goal, .patrol)) return false;
    d.prowl_t = 10;
    return true;
}

const least_chase = 5.0;

pub const ambush_reach = 18.0;

/// A lurker strikes the nearest living animal on its own bank. A carcass
/// or a highly ranked herd farther afield must not hide a passing drinker.
pub fn ambush(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, home: i32) ?Target {
    if (home < 0 or p.attack <= 0) return null;
    const k = b.kernel;
    const livestock_only = !k.env.reserve and fed(b, home);
    var pack: ?Pack = null;
    var best: ?Target = null;
    var closest: f64 = ambush_reach * ambush_reach;
    var near = k.index.near(d.x, d.z, ambush_reach);
    while (near.next()) |entry| {
        if (entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const stock = entry.kind() != sp.DINO;
        if (!stock and (livestock_only or k.dinoRow(entry.row()) == d)) continue;
        const target = hunting.lookup(b, entry.row(), stock, home) orelse continue;
        if (!target.living() or @import("../wildlife/lurker.zig").taken(b, entry.row(), stock)) continue;
        const dy = (if (stock) k.stockRow(entry.row()).y else k.dinoRow(entry.row()).y) - d.y;
        const dx = target.x - d.x;
        const dz = target.z - d.z;
        const gap = dx * dx + dy * dy + dz * dz;
        if (gap >= closest) continue;
        if (!stock) {
            if (pack == null) pack = gather(b, d, p, home);
            if (!takes(b, d, p, entry.row(), pack.?)) continue;
        }
        best = target;
        closest = gap;
    }
    return best;
}

/// The best meal for how hungry it is (`needs.zig`): carrion within its
/// detour, living prey within the chase it is worth.
pub fn pick(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32) ?Target {
    const need = needs.hunger(b, d, p);
    const able = p.attack > 0 and d.hunt_rest <= 0 and (!b.kernel.env.reserve or d.growth > 0.3);
    return within(b, d, p, r, needs.detour(need), if (able) needs.chase(b, need) else 0);
}

/// The nearest carcass it may eat within `reach` meters.
pub fn carrion(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32, reach: f64) ?Target {
    return within(b, d, p, r, reach, 0);
}

/// `meat` is how far it goes for a carcass, `live` for living prey. Prey
/// closer than `least_chase` alone is not worth calling a hunt.
fn within(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32, meat: f64, live: f64) ?Target {
    if (r < 0 and r != hunting.any) return null;
    const k = b.kernel;
    const reserve = k.env.reserve;
    const desperate = d.hunger >= 0.85;
    // How far it senses a meal. `meat` and `live` say how much of that it is
    // hungry enough to walk.
    const reach: f64 = if (!reserve) 240 else if (d.growth > 0.3 and d.hunger > k.tune.Dinosaur_DESPERATE) 140 else 70;
    const small = p.food_kg * (0.25 + 0.75 * d.growth) * d.meal < 60;
    const player = @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0;
    const way = stalking.of(p.wild.kind);
    const active = !player and live > least_chase;
    const pack = if (active) gather(b, d, p, r) else Pack{ .limit = 0, .bite = 0 };
    const allow_dinos = reserve or desperate or !fed(b, r);
    const farthest = if (reserve and !player) @max(reach, way.nose_m) else reach;
    var near = k.index.near(d.x, d.z, if (player) reach else @min(farthest, @max(meat, live)));
    var best: ?Target = null;
    var best_score = std.math.inf(f64);
    var priority: u8 = 4;
    while (near.next()) |entry| {
        if (entry.flags & (sp.CARRIED | sp.GONE) != 0) continue;
        if (entry.kind() == sp.DINO and k.dinoRow(entry.row()) == d) continue;
        const t = hunting.lookup(b, entry.row(), entry.kind() != sp.DINO, r) orelse continue;
        if (t.living() and (!active or priority < 2)) continue;
        const dist = t.distance(d);
        if (player) {
            // The Eat key uses the nearest reachable meal. AI preferences
            // and refusals do not override a player at a carcass.
            const gap = t.mealGap(b, d) orelse continue;
            if (gap < best_score) {
                best = t;
                best_score = gap;
            }
            continue;
        }
        // A good nose finds what lies upwind from farther off.
        const sensed = if (dist > reach and dist <= farthest and stalking.smells(b, d, p, t.x, t.z, dist)) farthest else reach;
        const limit = @min(sensed, if (t.living()) live else meat);
        if (dist > limit or std.mem.findScalar(i32, &p.refused, t.cell) != null) continue;
        var score = dist;
        var rank: u8 = 2;
        if (!t.living()) {
            if (@import("carcass_rank.zig").shuns(b, d, p, t)) continue;
            rank = if (t.kind == .dinosaur) 0 else 1;
        } else {
            if (reserve and !desperate and !stalking.fromHere(d, way, t, dist)) continue;
            const easy = reserve and d.hunger <= 0.5;
            if (reserve) {
                const y = if (t.kind == .quarry) k.dinoRow(t.row).y else k.stockRow(t.row).y;
                score = an.hyp(dist, y - d.y);
                if (score >= limit) continue;
            }
            if (t.kind == .quarry) {
                if (!allow_dinos or !takes(b, d, p, t.row, pack)) continue;
                if (reserve) {
                    const victim = k.dinoRow(t.row);
                    const vw = &b.plans[t.row].wild;
                    const natural = vw.kind.profile().quarry;
                    if (victim.has(sp.CARNIVORE)) score *= outsized.trouble(d, victim);
                    if (natural) score *= @as(f64, if (quarryHunter(b, p, small)) 0.45 else 0.8);
                    if (easy) {
                        if (score >= 30 or (!natural and victim.growth >= 0.7 and victim.health >= 0.6 and victim.state != DS.DS_SLEEP)) continue;
                    } else {
                        if (victim.growth < 0.7) score *= 0.6;
                        if (victim.growth > 0.7) score *= 1 + @as(f64, b.ecology.species[vw.species].defense) / 25;
                        if (victim.health < 0.6) score *= if (way.nose_m > 0) 0.4 else 0.7;
                        if (!victim.has(sp.CARNIVORE)) score *= std.math.clamp(16 / @as(f64, @floatFromInt(@max(1, b.ecology.totals[vw.species]))), 1, 3);
                    }
                } else rank = 3;
            } else if (reserve) {
                if (!stockAvailable(b, k.stockRow(t.row), desperate)) continue;
                if (easy) {
                    if (score >= 30) continue;
                    rank = 3;
                } else score *= @as(f64, if (small) 0.6 else 1.6);
            }
            if (!desperate) score *= an.trouble(d, t.x, t.z);
            if (pack.assisting) |ally| {
                if (ally.kind == t.kind and ally.row == t.row) score = -1;
            }
            // The sense radius is the initial score to beat as well as a
            // physical limit. Otherwise an isolated scarce animal anywhere
            // in the circle always wins despite its rarity penalty.
            if (reserve and !easy and score >= limit) continue;
        }
        if (rank > priority or (rank == priority and score >= best_score)) continue;
        priority = rank;
        best_score = score;
        best = t;
    }
    return best;
}

test "reserve hunters have several helpers, a park hunter chooses one ready partner or joins an active chase" {
    const Scene = @import("life_test.zig").Scene;
    const t = std.testing;
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const h = try p.founder("deinonychus", 22, 35, true);
    const far = try p.founder("deinonychus", 28, 35, true);
    const near = try p.founder("deinonychus", 24, 35, true);
    const prey = try p.founder("thescelosaurus", 46, 35, true);
    try p.census();
    const a = k.dinoRow(h.index);
    const f = k.dinoRow(far.index);
    const n = k.dinoRow(near.index);
    const r = an.Ground.now().regionOf(a.x, a.z);
    const p0 = &b.plans[h.index];
    for ([_]usize{ h.index, far.index, near.index }) |i| {
        b.plans[i].wild.band = 1;
        k.dinoRow(i).hunger = 0.6;
    }
    const all = gather(b, a, p0, r);
    try t.expectApproxEqAbs(hp(b, a, p0) * 1.6 + 1.1 * (hp(b, f, &b.plans[far.index]) + hp(b, n, &b.plans[near.index])), all.limit, 1e-6);
    k.env.reserve = false;
    n.growth = 0.6;
    const base = hp(b, a, p0) * 2.4;
    const closest = base + 1.1 * hp(b, n, &b.plans[near.index]);
    const farther = base + 1.1 * hp(b, f, &b.plans[far.index]);
    try t.expectApproxEqAbs(closest, gather(b, a, p0, r).limit, 1e-6);
    for ([_]@import("behavior.zig").State{ .sleep, .flee, .rampage, .drink, .to_water, .eat, .to_food }) |state| {
        n.state = @floatFromInt(@backingInt(state));
        try t.expectApproxEqAbs(farther, gather(b, a, p0, r).limit, 1e-6);
    }
    n.state = DS.DS_IDLE;
    f.state = DS.DS_HUNT;
    f.skip = @floatFromInt(prey.index);
    const active = gather(b, a, p0, r);
    try t.expectApproxEqAbs(farther, active.limit, 1e-6);
    try t.expectEqual(prey.index, active.assisting.?.row);
    f.thirst = 0.8;
    try t.expectApproxEqAbs(closest, gather(b, a, p0, r).limit, 1e-6);
    n.hunger = 0.5;
    try t.expectApproxEqAbs(base, gather(b, a, p0, r).limit, 1e-6);
}
