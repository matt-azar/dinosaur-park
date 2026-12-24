//! Health and reactions shared by natural attacks, defense and rivalry.
const std = @import("std");
const park = @import("park");
const hunting = @import("hunting.zig");
const wounds = @import("wounds.zig");
const memory = @import("memory.zig");
const heft = @import("heft.zig");
const lessons = @import("lessons.zig");
const Batch = @import("dinos.zig").DinoBatch;
const an = park.animals;
const sp = park.spatial;
const DS = an.DS;

pub fn bodyMass(b: *const Batch, i: usize) f64 {
    return massOf(b.kernel.dinoRow(i), &b.plans[i]);
}

pub fn massOf(d: *const an.Dino, p: *const @import("dinos.zig").Plan) f64 {
    const size = 0.4 + 0.6 * d.growth;
    return p.mass_kg * size * size * size;
}

/// What an average grown goat and feral hog weigh alive, in kilograms. Grown
/// hogs at the Savannah River Site, weighed from 1968 to 2020, averaged 91 kg
/// for boars and 80 kg for sows (osti.gov/servlets/purl/1776687).
pub const goat_kg = 60.0;
pub const hog_kg = 85.5;
/// How much heavier than that a boar is, and how much lighter a sow.
const hog_sexes = 0.064;
/// The share of a goat or hog a carnivore eats, small bones included.
/// `Kind.meat_kg` is this much of the live weight.
pub const edible = 0.75;

/// What a goat or hog weighs alive, by the cube of its drawn size, as in
/// `massOf`. Everything that asks about their weight asks here.
pub fn stockMass(b: *const Batch, a: *const an.Stock) f64 {
    const size = b.kernel.sizeOf(a);
    const grown = b.stock.kinds[@intFromFloat(a.kind)].meat_kg / edible;
    const sex: f64 = if (a.kind != sp.PIG) 1 else if (a.has(an.SF.SF_MALE)) 1 + hog_sexes else 1 - hog_sexes;
    return grown * sex * size * size * size;
}

/// The meat on it when it dies.
pub fn stockMeat(b: *const Batch, a: *const an.Stock) f64 {
    return edible * stockMass(b, a);
}

/// How much of a grown one's health a body this grown has. By its length
/// alone a hatchling had 40%, with 6% of the weight, so a baby Triceratops
/// was too tough for a Deinonychus. By the cross-section of its body it has 16%.
pub fn vigor(growth: f64) f64 {
    const size = 0.4 + 0.6 * growth;
    return size * size;
}

pub fn health(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    const build = p.growth.build;
    if (p.wild.species >= b.ecology.species.len) return 100;
    const hp: f64 = b.ecology.species[p.wild.species].health;
    return @max(1, hp * vigor(b.kernel.dinoRow(i).growth) * build * build);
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
    const before = d.health;
    d.health = @max(0, before - damage / health(b, i));
    const lost = before - d.health;
    if (by) |row| if (b.plans[row].wild.species != b.plans[i].wild.species) lessons.hurt(b, i, b.plans[row].wild.species, if (d.health > 0) lost else 1);
    wounds.cut(&b.plans[i].wound, if (by) |row| lost * wounds.depth(b, row) else lost);
    if (d.health > 0) {
        // A wound wakes a sleeping played animal.
        if (damage > 0 and b.plans[i].wild.manual.action == .rest) b.plans[i].wild.manual = .{};
        if (damage > 0) if (by) |row| {
            @import("animal_tracks.zig").wound(b, i);
            wounds.lame(b, i, before - d.health, row);
            remember(b, i, row, false);
        };
        return false;
    }
    const p = &b.plans[i];
    @import("riding.zig").fall(b, i);
    p.wild.manual = .{};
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
        lessons.won(b, b.kernel.dinoRow(predator), p.wild.species);
        @import("../survival/reserve_records.zig").prey(b, w.species, p.wild.species);
        w.killed_tick = park.world.get().tick;
        w.kill_x = d.x;
        w.kill_z = d.z;
        w.kills +|= 1;
        b.ecology.kills += 1;
        remember(b, i, predator, true);
    } else @import("../survival/reserve_records.zig").death(b, .killed);
    b.kernel.scareNear(d.x, d.y, d.z, 30, 6);
    return true;
}

/// The place where a hunter struck. Rivals of one kind and a herbivore that
/// hits back teach nobody to stay away from a place.
fn remember(b: *Batch, i: usize, by: usize, dead: bool) void {
    if (!b.kernel.dinoRow(by).has(sp.CARNIVORE) or b.plans[by].wild.species == b.plans[i].wild.species) return;
    memory.attackedDino(b, i, dead);
    const d = b.kernel.dinoRow(i);
    if (dead) memory.note(b, memory.dinosaur(b, by), .prey, d.x, d.z, memory.caught);
}

/// It jerks away from the teeth and loses a step, more for a deeper wound
/// (`share` of its health). `x, z`: where the biter stands.
pub fn recoil(b: *Batch, i: usize, share: f64, x: f64, z: f64) void {
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD | sp.CARRIED)) return;
    const a = &b.plans[i].impact;
    const dx = d.x - x;
    const dz = d.z - z;
    a.flinch = 1;
    a.power = @max(a.power, std.math.clamp(0.3 + 2 * share, 0.3, 1));
    a.side = std.math.clamp((dx * @cos(d.heading) - dz * @sin(d.heading)) / @max(0.001, an.hyp(dx, dz)), -1, 1);
    d.stagger = @max(d.stagger, std.math.clamp(2.5 * share, 0, 0.9));
}

/// A blow with hooves, horns or a tail, `amount` in the catalog's
/// health between animals of a size (`heft.zig`).
pub fn strike(b: *Batch, i: usize, amount: f64, by: usize) bool {
    return hurt(b, i, amount * heft.of(b, by, i), by);
}

/// One bite, worth `dt` seconds of the predator's attack.
pub fn bite(b: *Batch, predator: usize, prey: usize, dt: f64) bool {
    const a = b.kernel.dinoRow(predator);
    const plan = &b.plans[predator];
    const strength = plan.attack * (0.4 + 0.6 * a.growth) * dt * heft.hide(b, predator, prey);
    if (hurt(b, prey, strength, predator)) return true;
    recoil(b, prey, strength / health(b, prey), a.x, a.z);
    // The bitten animal strikes back with its own weapon. Strike.retaliation
    // keeps the old damage a second of contact. A played animal strikes
    // only when the player does.
    if (b.plans[prey].wild.species < b.ecology.species.len) @import("strike.zig").provoke(b, prey, a.x, a.z);
    return false;
}

test {
    _ = @import("young_prey_test.zig");
}
