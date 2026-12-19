//! Health and reactions shared by natural attacks, defense and rivalry.
const park = @import("park");
const hunting = @import("hunting.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

pub fn bodyMass(b: *const Batch, i: usize) f64 {
    const size = 0.4 + 0.6 * b.kernel.dinoRow(i).growth;
    return b.plans[i].mass_kg * size * size * size;
}

pub fn health(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    const build = p.growth.build;
    if (p.wild.species >= b.ecology.species.len) return 100;
    const hp: f64 = b.ecology.species[p.wild.species].health;
    return @max(1, hp * (0.4 + 0.6 * b.kernel.dinoRow(i).growth) * build * build);
}

/// Player equipment reports a fraction of an animal's health.
pub fn wound(b: *Batch, i: usize, fraction: f64) bool {
    if (hurt(b, i, fraction * health(b, i), null)) return true;
    @import("animal_tracks.zig").wound(b, i);
    return false;
}

pub fn hurt(b: *Batch, i: usize, damage: f64, by: ?usize) bool {
    if (b.kernel.dinoRow(i).has(sp.CARRIED)) return false;
    return injure(b, i, damage, by);
}

/// Vehicle impacts can also reach a carried animal. The carrier handles
/// detachment before a fatal hit so its order stays consistent.
pub fn mounted(b: *Batch, i: usize, damage: f64) bool {
    return injure(b, i, damage, null);
}

fn injure(b: *Batch, i: usize, damage: f64, by: ?usize) bool {
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD)) return false;
    d.health = @max(0, d.health - damage / health(b, i));
    if (d.health > 0) {
        if (damage > 0 and by != null) @import("animal_tracks.zig").wound(b, i);
        return false;
    }
    const p = &b.plans[i];
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.DEAD);
    d.dflags = 0;
    d.state = 10;
    d.lease = 0;
    p.route.clear();
    hunting.fallen(d, p);
    d.speed = 0;
    b.ecology.deaths += 1;
    b.ecology.last_dead = i + 1;
    if (by) |predator| {
        const w = &b.plans[predator].wild;
        @import("../survival/reserve_records.zig").prey(b, w.species, p.wild.species);
        w.killed_tick = park.world.get().tick;
        w.kill_x = d.x;
        w.kill_z = d.z;
        w.kills +|= 1;
        b.ecology.kills += 1;
    } else @import("../survival/reserve_records.zig").death(b, .killed);
    b.kernel.scareNear(d.x, d.y, d.z, 30, 6);
    return true;
}

pub fn bite(b: *Batch, predator: usize, prey: usize, dt: f64) bool {
    const a = b.kernel.dinoRow(predator);
    const d = b.kernel.dinoRow(prey);
    const plan = &b.plans[predator];
    const strength = plan.attack * (0.4 + 0.6 * a.growth) * dt;
    if (hurt(b, prey, strength, predator)) return true;
    if (d.state == DS.DS_SLEEP) return false;
    const w = &b.plans[prey].wild;
    if (w.species >= b.ecology.species.len) return false;
    const defense = @as(f64, b.ecology.species[w.species].defense) * (0.3 + 0.7 * d.growth);
    if (defense > 0) _ = hurt(b, predator, defense * strength / @max(1, plan.attack), prey);
    return false;
}
