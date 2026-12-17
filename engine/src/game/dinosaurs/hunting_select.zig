//! Predation.might and pick. Hunt with a nearby partner in a park or
//! the whole local pack in a reserve. Stock and carrion have no armor.
const std = @import("std");
const park = @import("park");
const dinos = @import("dinos.zig");
const Batch = dinos.DinoBatch;
const hunting = @import("hunting.zig");
const Target = hunting.Target;
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

pub fn count(b: *Batch) void {
    const k = b.kernel;
    b.ecology.totals = @splat(0);
    b.ecology.stock_total = 0;
    for (k.d_live, 0..) |live, i| {
        if (live != 0 and !k.dinoRow(i).has(sp.DEAD | sp.CARRIED)) b.ecology.totals[b.plans[i].wild.species] += 1;
    }
    for (k.s_live, 0..) |live, i| {
        if (live != 0 and !k.stockRow(i).has(an.SF.SF_DEAD | an.SF.SF_GONE)) b.ecology.stock_total += 1;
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

fn gather(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32) Pack {
    const reserve = b.kernel.env.reserve;
    const scarce = d.hunger > 0.85;
    const factor: f64 = if (reserve) (if (scarce) 2.2 else 1.6) else (if (scarce) 4 else 2.4);
    var pack = Pack{ .limit = hp(b, d, p) * factor, .bite = p.attack * (0.4 + 0.6 * d.growth) };
    if (!reserve and b.ecology.species[p.wild.species].social[0] <= 1) return pack;
    const reach: f64 = if (reserve) 60 else 24;
    const g = an.Ground.now();
    var near = b.kernel.index.near(d.x, d.z, reach);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED | sp.ASLEEP) != 0) continue;
        const other = b.kernel.dinoRow(entry.row());
        if (other == d or other.growth < 0.5) continue;
        const ally = &b.plans[entry.row()];
        if (ally.wild.species != p.wild.species or ally.wild.airborne or an.hyp(d.x - other.x, d.z - other.z) > reach) continue;
        if (reserve and (p.wild.band == 0 or ally.wild.band != p.wild.band)) continue;
        if (!reserve and (other.hunger <= 0.5 or other.thirst > 0.75)) continue;
        if (g.regionOf(other.x, other.z) != r) continue;
        pack.limit += 1.1 * hp(b, other, ally);
        pack.bite += ally.attack * (0.4 + 0.6 * other.growth);
        if (other.state == DS.DS_HUNT and pack.assisting == null) pack.assisting = hunting.current(b, other, r);
        if (!reserve) break;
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
    if (!b.kernel.env.reserve) return !victim.has(sp.CARNIVORE);
    if (victim.state == DS.DS_SLEEP) return true;
    const hunter_hp = hp(b, d, p);
    if (victim.has(sp.CARNIVORE) and (strength > hunter_hp * 0.4 or d.hunger < 0.85)) return false;
    if (w.kind.profile().safe and victim.growth >= 0.8 and victim.health > 0.4) return false;
    if (b.ecology.totals[w.species] < 10 and d.hunger < 0.85) return false;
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

// A large hunter at a kill gets first choice. A pack shares its kill.
fn claimed(b: *Batch, p: *const dinos.Plan, t: Target) bool {
    var near = b.kernel.index.near(t.x, t.z, 6);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.flags & (sp.DEAD | sp.CARRIED) != 0) continue;
        const d = b.kernel.dinoRow(entry.row());
        if (d.state != DS.DS_EAT or !d.has(sp.CARNIVORE)) continue;
        const owner = &b.plans[entry.row()];
        if (owner.wild.species == p.wild.species or owner.mass_kg < p.mass_kg * 1.25) continue;
        if (an.hyp(t.x - d.x, t.z - d.z) <= 6) return true;
    }
    return false;
}

pub fn pick(b: *Batch, d: *const an.Dino, p: *const dinos.Plan, r: i32) ?Target {
    if (r < 0) return null;
    const k = b.kernel;
    const reserve = k.env.reserve;
    const desperate = d.hunger >= 0.85;
    const reach: f64 = if (!reserve) 240 else if (desperate) 175 else 70;
    const small = p.food_kg * (0.25 + 0.75 * d.growth) * d.meal < 60;
    const player = @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0;
    const active = !player and p.attack > 0 and d.hunt_rest <= 0 and (!reserve or d.growth > 0.3 and d.hunger > 0.25);
    const pack = if (active) gather(b, d, p, r) else Pack{ .limit = 0, .bite = 0 };
    const allow_dinos = reserve or desperate or !fed(b, r);
    var near = k.index.near(d.x, d.z, reach);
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
        if (dist > reach or std.mem.findScalar(i32, &p.refused, t.cell) != null) continue;
        var score = dist;
        var rank: u8 = 2;
        if (!t.living()) {
            if (!desperate and claimed(b, p, t)) continue;
            rank = if (t.kind == .dinosaur) 0 else 1;
        } else {
            if (reserve and d.hunger <= 0.5 and dist > 30) continue;
            if (t.kind == .quarry) {
                if (!allow_dinos or !takes(b, d, p, t.row, pack)) continue;
                if (reserve) {
                    const victim = k.dinoRow(t.row);
                    const vw = &b.plans[t.row].wild;
                    if (d.hunger <= 0.5 and victim.growth >= 0.7 and victim.health >= 0.6 and victim.state != DS.DS_SLEEP) continue;
                    if (victim.growth < 0.7) score *= 0.6 else score *= 1 + @as(f64, b.ecology.species[vw.species].defense) / 25;
                    if (victim.health < 0.6) score *= 0.7;
                    if (vw.kind.profile().quarry) score *= @as(f64, if (small) 0.45 else 0.8);
                    score *= std.math.clamp(16 / @as(f64, @floatFromInt(@max(1, b.ecology.totals[vw.species]))), 1, 3);
                } else rank = 3;
            } else if (reserve) {
                // Protect small breeding herds. The pig mission's lone
                // player is deliberately among 32 hungry carnivores.
                if (!desperate and b.ecology.stock_total < 10 and !k.stockRow(t.row).has(an.SF.SF_CONTROLLED)) continue;
                score *= @as(f64, if (small) 0.6 else 1.6);
            }
            if (pack.assisting) |ally| {
                if (ally.kind == t.kind and ally.row == t.row) score = -1;
            }
        }
        if (rank > priority or (rank == priority and score >= best_score)) continue;
        priority = rank;
        best_score = score;
        best = t;
    }
    return best;
}
