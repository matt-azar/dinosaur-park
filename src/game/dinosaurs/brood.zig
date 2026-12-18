//! A nest belongs to permanent hatch numbers. Look for the parents near
//! the clutch, never by a row saved before a sale or a death.
const park = @import("park");
const ai = @import("behavior.zig");
const damage = @import("dino_damage.zig");
const Nest = @import("ecology.zig").Nest;
const Batch = @import("dinos.zig").DinoBatch;
const sp = park.spatial;
const an = park.animals;

pub fn power(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    if (p.wild.species >= b.ecology.species.len) return 0;
    return @max(@as(f64, b.ecology.species[p.wild.species].defense), 0.6 * p.attack);
}

fn parent(d: *const an.Dino, n: *const Nest) bool {
    if (d.has(sp.MALE)) return d.has(sp.CARNIVORE) and d.number == @as(f64, @floatFromInt(n.sire));
    return d.number == @as(f64, @floatFromInt(n.mother));
}

fn watch(d: *const an.Dino) f64 {
    return if (d.has(sp.CARNIVORE)) 45 else 16;
}

pub fn guarded(r: *ai.Routine, n: *const Nest) bool {
    const b = r.turn.batch;
    const at = r.center(@intCast(n.cell));
    var near = b.kernel.index.near(at.x, at.z, 45);
    while (near.next()) |entry| {
        if (entry.kind() != sp.DINO or entry.row() == r.id) continue;
        const i = entry.row();
        if (b.plans[i].wild.species != n.species or b.plans[i].wild.airborne) continue;
        const d = b.kernel.dinoRow(i);
        if (!parent(d, n) or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.growth < 1 or power(b, i) <= 0) continue;
        if (an.hyp(d.x - at.x, d.z - at.z) < watch(d) and r.g.regionOf(d.x, d.z) == r.region) return true;
    }
    return false;
}

// A well-fed hunter returns when its mate has stepped away. Carrion
// still comes first. Do not interrupt the return on the last few meters.
pub fn tend(r: *ai.Routine) !bool {
    const b = r.turn.batch;
    const d = r.d;
    if (!b.kernel.env.reserve or d.growth < 1 or d.hunger > 0.7 or d.thirst > 0.8) return false;
    for (b.ecology.nests.items) |*n| {
        if (n.species != r.plan.wild.species or !parent(d, n) or r.g.m.region[n.cell] != r.region) continue;
        if (ai.state(d) == .patrol and r.plan.goal == n.cell and !r.plan.route.empty()) return true;
        const at = r.center(@intCast(n.cell));
        if (an.hyp(d.x - at.x, d.z - at.z) < 16 or guarded(r, n)) return false;
        if (!try r.routeTo(@intCast(n.cell), .patrol)) return false;
        d.prowl_t = 20;
        return true;
    }
    return false;
}

pub fn protects(r: *ai.Routine, foe: usize, victim: ?usize) bool {
    const d = r.d;
    const b = r.turn.batch;
    if (d.growth < 1 or d.health < 0.4 or power(b, r.id) <= 0 or damage.bodyMass(b, foe) > 2.5 * damage.bodyMass(b, r.id)) return false;
    if (victim) |i| {
        const q = b.kernel.dinoRow(i);
        return !d.has(sp.MALE) and b.plans[i].wild.mother == @as(u32, @intFromFloat(d.number)) and
            q.growth < 0.6 and an.hyp(d.x - q.x, d.z - q.z) < 24;
    }
    const n = &b.ecology.nests.items[b.ecology.index(b.plans[foe].wild.raid) orelse return false];
    if (!parent(d, n) or r.g.m.region[n.cell] != r.region) return false;
    const at = r.center(@intCast(n.cell));
    return an.hyp(d.x - at.x, d.z - at.z) < watch(d) + 8;
}
