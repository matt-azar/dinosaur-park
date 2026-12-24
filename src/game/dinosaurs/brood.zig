//! A nest belongs to permanent hatch numbers. Look for the parents near
//! the clutch, never by a row saved before a sale or a death.
const park = @import("park");
const ai = @import("behavior.zig");
const damage = @import("dino_damage.zig");
const Nest = @import("ecology.zig").Nest;
const Weapon = @import("ecology.zig").Weapon;
const Batch = @import("dinos.zig").DinoBatch;
const sp = park.spatial;
const an = park.animals;

/// In a reserve the youngest hunters share their mother's catch until
/// half grown. Do not debit her stomach or charge a park feeder. She has
/// already eaten. A family link is a hatch number and outlives a row.
pub fn shareMeal(r: *const ai.Routine) void {
    const b = r.turn.batch;
    const d = r.d;
    const mother = r.plan.wild.mother;
    if (mother == 0 or d.growth >= 0.5 or d.hunger <= 0.45 or !d.has(sp.CARNIVORE) or !b.kernel.env.reserve) return;
    var near = b.kernel.index.near(d.x, d.z, 50);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == r.id) continue;
        const adult = b.kernel.dinoRow(entry.row());
        if (adult.number != @as(f64, @floatFromInt(mother))) continue;
        if (adult.has(sp.DEAD | sp.GONE) or b.plans[entry.row()].wild.species != r.plan.wild.species) return;
        const dx = d.x - adult.x;
        const dy = d.y - adult.y;
        const dz = d.z - adult.z;
        if (dx * dx + dy * dy + dz * dz < 50 * 50) d.hunger = @min(d.hunger, @max(0.45, adult.hunger));
        return;
    }
}

/// Damage a second a defender deals. A herbivore with neither attack nor
/// defense in the catalog uses its weapon's own strength
/// (`ecology.Weapon.strength`), so every mother can defend (Matt,
/// 2026-12-20: "Mothers should defend their eggs to an extent").
pub fn power(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    if (p.wild.species >= b.ecology.species.len) return 0;
    const defense: f64 = b.ecology.species[p.wild.species].defense;
    const armed = @max(defense, 0.6 * p.attack);
    return if (armed > 0) armed else Weapon.strength(p.wild.kind, p.attack, defense);
}

/// A parent takes on a carnivore near its nest or young of up to two and
/// a half times its own body mass. A bigger one is only threatened.
pub fn daunting(b: *const Batch, foe: usize, i: usize) bool {
    return damage.bodyMass(b, foe) > 2.5 * damage.bodyMass(b, i);
}

/// Meters from the clutch within which any carnivore is an intruder.
pub const nest_reach = 12;

/// Whether the point lies within `nest_reach + margin` of a nest that
/// this grown parent is tending (within its watch of the clutch).
pub fn intruded(r: *ai.Routine, x: f64, z: f64, margin: f64) bool {
    const d = r.d;
    const b = r.turn.batch;
    if (d.growth < 1 or power(b, r.id) <= 0) return false;
    for (b.ecology.nests.items) |*n| {
        if (n.species != r.plan.wild.species or !parent(d, n) or r.g.m.region[n.cell] != r.region) continue;
        const at = r.center(@intCast(n.cell));
        if (an.hyp(d.x - at.x, d.z - at.z) >= watch(d) + 8) continue;
        if (an.hyp(x - at.x, z - at.z) < nest_reach + margin) return true;
    }
    return false;
}

/// Whether this grown parent is so near a clutch of its own that it stays
/// when a carnivore only passes.
pub fn sits(r: *const ai.Routine) bool {
    const d = r.d;
    if (d.growth < 1) return false;
    const m = r.g.m;
    for (r.turn.batch.ecology.nests.items) |*n| {
        if (n.species != r.plan.wild.species or !parent(d, n) or m.region[n.cell] != r.region) continue;
        const at = m.cellCenter(@rem(n.cell, m.n), @divTrunc(n.cell, m.n));
        if (an.hyp(d.x - at.x, d.z - at.z) < 24) return true;
    }
    return false;
}

pub fn parent(d: *const an.Dino, n: *const Nest) bool {
    if (d.has(sp.MALE)) return d.has(sp.CARNIVORE) and d.number == @as(f64, @floatFromInt(n.sire));
    return d.number == @as(f64, @floatFromInt(n.mother));
}

/// Whether dinosaur `i` stands up for the clutch: a parent, or one of the
/// herd or pack it belongs to.
fn keeps(b: *const Batch, i: usize, n: *const Nest) bool {
    const w = &b.plans[i].wild;
    return w.species == n.species and (parent(b.kernel.dinoRow(i), n) or (b.kernel.env.reserve and w.band == n.band and w.band != 0));
}

fn watch(d: *const an.Dino) f64 {
    return if (d.has(sp.CARNIVORE)) 45 else 16;
}

/// Whether a grown parent or member of its band, other than dinosaur row
/// `except`, watches the nest. A herd rests and feeds round its clutches.
pub fn guarded(b: *const Batch, n: *const Nest, except: ?usize) bool {
    const g = an.Ground.now();
    const region = g.m.region[n.cell];
    const at = g.m.cellCenter(@rem(@as(i64, n.cell), g.m.n), @divTrunc(@as(i64, n.cell), g.m.n));
    var near = b.kernel.index.near(at.x, at.z, 45);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == except) continue;
        const i = entry.row();
        if (!keeps(b, i, n) or b.plans[i].wild.airborne) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.growth < 1 or power(b, i) <= 0) continue;
        if (an.hyp(d.x - at.x, d.z - at.z) < watch(d) and g.regionOf(d.x, d.z) == region) return true;
    }
    return false;
}

/// A grown one of the band beside the nest strikes at a played goat or pig in it. The
/// herd's own watch (`herd.alert`) answers a raiding dinosaur.
pub fn strikeThief(b: *Batch, n: *const Nest, x: f64, z: f64) void {
    const strike = @import("strike.zig");
    var near = b.kernel.index.near(x, z, 24);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO) continue;
        const i = entry.row();
        const d = b.kernel.dinoRow(i);
        if (!keeps(b, i, n) or d.growth < 1 or ai.state(d) == .doze or power(b, i) <= 0) continue;
        if (an.hyp(d.x - x, d.z - z) < strike.reach(b, i) + d.girth + 1.2) strike.swing(b, i, x, z);
    }
}

// A well-fed parent returns when no other of its band watches the clutch.
// A hunter's carrion still comes first. Do not interrupt the return on the
// last few meters.
pub fn tend(r: *ai.Routine) !bool {
    const b = r.turn.batch;
    const d = r.d;
    if (!b.kernel.env.reserve or d.growth < 1 or d.hunger > 0.7 or d.thirst > 0.8) return false;
    for (b.ecology.nests.items) |*n| {
        if (n.species != r.plan.wild.species or !parent(d, n) or r.g.m.region[n.cell] != r.region) continue;
        if (ai.state(d) == .patrol and r.plan.goal == n.cell and !r.plan.route.empty()) return true;
        const at = r.center(@intCast(n.cell));
        if (an.hyp(d.x - at.x, d.z - at.z) < 16 or guarded(b, n, r.id)) return false;
        if (!try r.routeTo(@intCast(n.cell), .patrol)) return false;
        d.prowl_t = 20;
        return true;
    }
    return false;
}

/// The clutch a grown herbivore mother of a reserve feeds beside, if any.
pub fn clutch(b: *const Batch, d: *const an.Dino, species: u8) ?i32 {
    if (!b.kernel.env.reserve or d.has(sp.CARNIVORE | sp.MALE) or d.growth < 1) return null;
    for (b.ecology.nests.items) |*n| if (n.species == species and parent(d, n)) return @intCast(n.cell);
    return null;
}

/// Whether this parent is the only one at a clutch and content to stay.
pub fn needed(r: *const ai.Routine) bool {
    const d = r.d;
    if (d.growth < 1 or d.hunger > 0.7) return false;
    for (r.turn.batch.ecology.nests.items) |*n| {
        if (n.species == r.plan.wild.species and parent(d, n) and r.g.m.region[n.cell] == r.region and
            !guarded(r.turn.batch, n, r.id)) return true;
    }
    return false;
}

pub fn protects(r: *ai.Routine, foe: usize, victim: ?usize) bool {
    const d = r.d;
    const b = r.turn.batch;
    if (d.growth < 1 or d.health < 0.4 or power(b, r.id) <= 0 or daunting(b, foe, r.id)) return false;
    if (victim) |i| {
        const q = b.kernel.dinoRow(i);
        return !d.has(sp.MALE) and b.plans[i].wild.mother == @as(u32, @intFromFloat(d.number)) and
            q.growth < 0.6 and an.hyp(d.x - q.x, d.z - q.z) < 24;
    }
    const n = &b.ecology.nests.items[b.ecology.index(b.plans[foe].wild.raid) orelse return false];
    if (!keeps(b, r.id, n) or r.g.m.region[n.cell] != r.region) return false;
    const at = r.center(@intCast(n.cell));
    return an.hyp(d.x - at.x, d.z - at.z) < watch(d) + 8;
}
