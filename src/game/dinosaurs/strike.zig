//! Every animal's attack (Matt, 2026-12-20: "Every animal should have an
//! attack, including herbivores"). One strike serves the played animal and
//! the AI's defense: `start` sets `Manual.action = .strike` for the move's
//! `period`, the owner's tick counts it down, and the blow lands once, at
//! `impact` of it, through `land`. Carnivores bite. The others kick, gore,
//! swing the tail, rear or thrust a tusk (`ecology.Weapon`, `StockWeapon`).
//! A herbivore's blow hurts but is never predation: no meal, no hunt.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const eco = @import("ecology.zig");
const Manual = eco.Manual;
const Weapon = eco.Weapon;
const Bite = eco.Bite;
const StockWeapon = eco.StockWeapon;
const Batch = @import("dinos.zig").DinoBatch;
const ai = @import("behavior.zig");
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const bite = @import("bite.zig");
const heft = @import("heft.zig");
const riding = @import("riding.zig");
const lurker = @import("../wildlife/lurker.zig");
const stock_food = @import("../wildlife/stock_routine.zig");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const controlled = an.DF.DF_CONTROLLED;

/// The blow lands 34 percent into each move's own cycle.
pub const impact: f64 = 0.34;

/// A herbivore with no catalog defense hits back this much of its
/// `Weapon.strength` when bitten, so an Edmontosaurus or a Thescelosaurus
/// hurts a raptor without beating it.
pub const unarmed = 0.25;

pub fn weapon(b: *const Batch, i: usize) Weapon {
    return weaponOf(b.kernel.dinoRow(i).has(sp.CARNIVORE), b.plans[i].wild.kind);
}

pub fn period(b: *const Batch, i: usize) f64 {
    return periodOf(b.kernel.dinoRow(i).has(sp.CARNIVORE), b.plans[i].wild.kind);
}

/// The move a dinosaur strikes with: a carnivore bites, any other animal
/// uses its kind's weapon, kicking where the catalog gives it jaws. The
/// rig draws the same move (`dino_rig`).
pub fn weaponOf(carnivore: bool, kind: eco.SpeciesId) Weapon {
    if (carnivore) return .bite;
    const w = Weapon.of(kind);
    return if (w == .bite) .kick else w;
}

pub fn periodOf(carnivore: bool, kind: eco.SpeciesId) f64 {
    return if (weaponOf(carnivore, kind) == .bite) Bite.period(kind) else Weapon.period(kind);
}

/// Swimming or afloat: the AI strikes only on the ground, where its
/// pose can show the move.
pub fn afloat(d: *const an.Dino) bool {
    switch (ai.state(d)) {
        .swim, .return_bank, .fish, .ambush => return true,
        else => {},
    }
    const m = &park.world.get().map;
    if (m.n <= 0) return false;
    const c = m.cellOf(d.x, d.z);
    if (!m.inBounds(c.x, c.z) or !m.isWater(c.x, c.z) or m.isBridge(c.x, c.z)) return false;
    return @abs(d.y - m.roadY(d.x, d.z)) > 0.05;
}

pub fn stockWeapon(a: *const an.Stock) Weapon {
    return if (a.kind == sp.GOAT) .rear else .tusk;
}

pub fn stockPeriod(a: *const an.Stock) f64 {
    return if (a.kind == sp.GOAT) StockWeapon.goat_period else Bite.pig;
}

/// Damage a second of the strike, the catalog's unit: a goat's hooves or
/// a pig's tusks.
pub fn stockStrength(a: *const an.Stock) f64 {
    return if (a.kind == sp.GOAT) StockWeapon.goat_damage else 6.0;
}

fn defense(b: *const Batch, i: usize) f64 {
    const w = &b.plans[i].wild;
    return if (w.species < b.ecology.species.len) b.ecology.species[w.species].defense else 0;
}

/// Damage a second of the strike for a grown dinosaur.
pub fn strength(b: *const Batch, i: usize) f64 {
    return Weapon.strength(b.plans[i].wild.kind, b.plans[i].attack, defense(b, i));
}

pub fn start(a: *Manual, dx: f64, dz: f64, heading: f64, length: f64) bool {
    if (a.action == .strike or a.action == .lunge or a.action == .grip or a.action == .held or a.action == .ride) return false;
    const l = an.hyp(dx, dz);
    a.* = .{ .action = .strike, .remaining = length, .dx = if (l > 1e-7) dx / l else @sin(heading), .dz = if (l > 1e-7) dz / l else @cos(heading) };
    return true;
}

pub fn atImpact(before: f64, after: f64, length: f64) bool {
    const when = length * (1 - impact);
    return before > when and after <= when;
}

/// The jaws' reach, scaled with the body. A sauropod's kick and a tail
/// swing reach a little farther.
pub fn reach(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    const base = 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * b.kernel.dinoRow(i).growth);
    return switch (weapon(b, i)) {
        .kick, .tail => base * 1.15,
        else => base,
    };
}

pub fn stockReach(b: *const Batch, a: *const an.Stock) f64 {
    return 1 + 0.5 * std.math.lerp(b.kernel.tune.Stock_YOUNG_SIZE, 1.0, a.growth);
}

pub fn bodyRadius(b: *const Batch, stock: bool, other: *const an.Dino, row: usize) f64 {
    if (stock) return other.girth;
    const bulk = b.ecology.species[b.plans[row].wild.species].bulk * (0.4 + 0.6 * other.growth);
    return 1.2 + 1.5 * bulk;
}

/// How far a played animal's blow carries, from its center to the
/// target's body (Matt, 2026-12-20: "The attacks should work whenever
/// you're within a reasonable vicinity of the target"). Three quarters
/// past the jaws' or hooves' own reach, plus a meter for the lunge.
pub fn vicinity(b: *const Batch, row: usize, stock: bool) f64 {
    const length = if (stock) stockReach(b, b.kernel.stockRow(row)) else reach(b, row);
    return length * 1.75 + 1;
}

/// A played blow lands on anything within 75 degrees of the aim. A tail
/// swing hits beside and behind the body instead.
pub const arc = 0.26;

/// The player's aim: of every other animal, dinosaur or livestock, within
/// `vicinity` of the body and inside the `arc` of the aim (`fx`, `fz`: the
/// body's heading for a tail swing), with
/// a clear line, the one nearest the aim, distance weighed against angle.
/// The HUD marks the same animal before the blow (`presentation/animal_ring`).
/// The index can be a tick old when livestock strike (`AnimalControl.needs`
/// runs before it is rebuilt), so each entry's row is checked as it is now.
pub fn aimed(b: *const Batch, row: usize, stock: bool, fx: f64, fz: f64, x: f64, z: f64) ?sp.Entry {
    return nearest(b, row, stock, fx, fz, x, z, !stock and weapon(b, row).behind(), false);
}

/// The animal a played animal looks at, as far off as its blow carries: the
/// one it would inspect (`player/played_sense.zig`). A tail swinger looks
/// ahead too. `dead`: a carcass instead of a living animal.
pub fn faced(b: *const Batch, row: usize, stock: bool, yaw: f64, dead: bool) ?sp.Entry {
    const k = b.kernel;
    const x = if (stock) k.stockRow(row).x else k.dinoRow(row).x;
    const z = if (stock) k.stockRow(row).z else k.dinoRow(row).z;
    return nearest(b, row, stock, @sin(yaw), @cos(yaw), x, z, false, dead);
}

fn nearest(b: *const Batch, row: usize, stock: bool, fx: f64, fz: f64, x: f64, z: f64, around: bool, dead: bool) ?sp.Entry {
    const g = an.Ground.now();
    const k = b.kernel;
    const length = vicinity(b, row, stock);
    var near = k.index.near(x, z, length + 8);
    var best = std.math.inf(f64);
    var victim: ?sp.Entry = null;
    while (near.next()) |entry| {
        const dinosaur = entry.kind() == sp.DINO;
        if (dinosaur == !stock and entry.row() == row) continue;
        if (dead) {
            if (!fallen(k, entry)) continue;
        } else if (entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or !fresh(k, entry)) continue;
        if (dinosaur and (b.plans[entry.row()].wild.airborne or !stock and riding.on(b, entry.row(), row))) continue;
        const dx = entry.x - x;
        const dz = entry.z - z;
        const dist = an.hyp(dx, dz);
        const radius = targetRadius(b, entry);
        if (dist >= length + radius) continue;
        const cos = if (dist > 1e-6) (dx * fx + dz * fz) / dist else 1;
        if (if (around) cos >= 0.5 else cos < arc) continue;
        // Straight ahead counts as half the distance, the arc's edge as all of it.
        const score = @max(0, dist - radius * 0.5) * (if (around) 1 else 1.5 - 0.5 * cos);
        if (score >= best or !g.clear(x, z, entry.x, entry.z)) continue;
        best = score;
        victim = entry;
    }
    return victim;
}

/// How wide an animal the index names is, for the aim and the HUD's mark.
pub fn targetRadius(b: *const Batch, entry: sp.Entry) f64 {
    return if (entry.kind() == sp.DINO) bodyRadius(b, false, b.kernel.dinoRow(entry.row()), entry.row()) else 1.2;
}

/// The direction a played blow is aimed: the player's aim, or the body's
/// heading for a tail swing.
pub fn aim(b: *const Batch, row: usize, stock: bool, dx: f64, dz: f64, heading: f64) [2]f64 {
    if (!stock and weapon(b, row).behind()) return .{ @sin(heading), @cos(heading) };
    const l = an.hyp(dx, dz);
    return if (l > 1e-7) .{ dx / l, dz / l } else .{ @sin(heading), @cos(heading) };
}

/// The animal a played animal's attack would hit now, for the HUD's mark.
/// A blow already under way keeps the aim it started with.
pub fn marked(b: *const Batch, row: usize, stock: bool, manual: Manual, yaw: f64) ?sp.Entry {
    const k = b.kernel;
    // From the water it is the animal a lunge would take.
    if (!stock and lurker.poised(b, row)) return if (manual.action == .none) lurker.aimed(b, row, @sin(yaw), @cos(yaw)) else null;
    const x = if (stock) k.stockRow(row).x else k.dinoRow(row).x;
    const z = if (stock) k.stockRow(row).z else k.dinoRow(row).z;
    const heading = if (stock) k.stockRow(row).heading else k.dinoRow(row).heading;
    const f = if (manual.action == .strike) aim(b, row, stock, manual.dx, manual.dz, heading) else aim(b, row, stock, @sin(yaw), @cos(yaw), heading);
    return aimed(b, row, stock, f[0], f[1], x, z);
}

/// An entry whose row is still the live animal the index saw.
pub fn fresh(k: *an.Animals, entry: sp.Entry) bool {
    const i = entry.row();
    if (entry.kind() == sp.DINO) return i < k.d_live.len and k.d_live[i] != 0 and !k.dinoRow(i).has(sp.DEAD | sp.CARRIED | sp.GONE);
    return i < k.s_live.len and k.s_live[i] != 0 and !k.stockRow(i).has(SF.SF_DEAD | SF.SF_GONE);
}

/// An entry whose row is a carcass on the ground.
fn fallen(k: *an.Animals, entry: sp.Entry) bool {
    const i = entry.row();
    if (entry.kind() == sp.DINO) return i < k.d_live.len and k.d_live[i] != 0 and k.dinoRow(i).has(sp.DEAD) and !k.dinoRow(i).has(sp.CARRIED | sp.GONE);
    return i < k.s_live.len and k.s_live[i] != 0 and k.stockRow(i).has(SF.SF_DEAD) and !k.stockRow(i).has(SF.SF_GONE);
}

/// An AI blow is defense. It lands on the carnivore the animal faces
/// (`skip` for a dinosaur, `opponent` for livestock standing up to a
/// hunter), or the nearest other carnivore or played animal within reach,
/// in any direction. A played animal of any kind is a foe: it attacked.
fn foe(b: *Batch, row: usize, stock: bool, x: f64, z: f64) ?sp.Entry {
    const g = an.Ground.now();
    const k = b.kernel;
    const length = if (stock) stockReach(b, k.stockRow(row)) else reach(b, row);
    const girth = if (stock) 0 else k.dinoRow(row).girth;
    // Outside a fight `skip` is a companion, and a goat's `opponent` is
    // another goat in a bout.
    const named: f64 = if (!stock) switch (ai.state(k.dinoRow(row))) {
        .defend, .fight, .watch => k.dinoRow(row).skip,
        else => -1,
    } else if (k.stockRow(row).state == an.ST.ST_DEFEND) @floatFromInt(b.stock.social[row].opponent) else -1;
    var near = k.index.near(x, z, length + 9);
    var best = std.math.inf(f64);
    var found: ?sp.Entry = null;
    while (near.next()) |entry| {
        if (entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const i = entry.row();
        const dinosaur = entry.kind() == sp.DINO;
        if (dinosaur == !stock and i == row or !fresh(k, entry)) continue;
        // No hoof or horn reaches its own back.
        if (dinosaur and !stock and riding.on(b, i, row)) continue;
        if (!dinosaur) {
            if (!k.stockRow(i).has(SF.SF_CONTROLLED)) continue;
        } else if (entry.flags & sp.CARNIVORE == 0 and @as(u32, @intFromFloat(k.dinoRow(i).dflags)) & controlled == 0 or b.plans[i].wild.airborne) continue;
        // Its mate, pack and young are no foes, unless one attacked.
        if (dinosaur and !stock and b.plans[i].wild.species == b.plans[row].wild.species and
            @as(u32, @intFromFloat(k.dinoRow(i).dflags)) & controlled == 0 and named != @as(f64, @floatFromInt(i))) continue;
        const dist = an.hyp(entry.x - x, entry.z - z);
        // Herd.contest's contact rule or the strike's own reach.
        const touching = if (dinosaur)
            dist < length + bodyRadius(b, stock, k.dinoRow(i), i) or (!stock and dist <= girth + k.dinoRow(i).girth + 2)
        else
            dist < length + 1.2 + girth;
        if (!touching or !g.clear(x, z, entry.x, entry.z)) continue;
        const rank = if (dinosaur and named == @as(f64, @floatFromInt(i))) -1 else dist;
        if (rank >= best) continue;
        best = rank;
        found = entry;
    }
    return found;
}

/// The played animal's blow, as AnimalControl resolved its bite.
pub fn played(b: *Batch, row: usize, stock: bool, manual: Manual, x: f64, z: f64, heading: f64) !void {
    const k = b.kernel;
    // It bucks instead with one on its back.
    if (!stock and riding.shake(b, row)) return;
    const f = aim(b, row, stock, manual.dx, manual.dz, heading);
    const hit = aimed(b, row, stock, f[0], f[1], x, z) orelse return;
    const i = hit.row();
    const length = if (stock) stockPeriod(k.stockRow(row)) else period(b, row);
    if (stock) {
        const a = k.stockRow(row);
        // Another goat or pig takes the hooves or tusks too.
        if (hit.kind() != sp.DINO) {
            if (!hunting.harm(b, i, stockStrength(a) * length, null)) try struck(b, hit, row, true, x, z);
            return;
        }
        var herd = hunting.Herd{ .batch = b, .searches = 1 };
        try stock_food.gore(&herd, a, i, length);
        if (!k.dinoRow(i).has(sp.DEAD)) try struck(b, hit, row, true, x, z);
        return;
    }
    const d = k.dinoRow(row);
    const carnivore = d.has(sp.CARNIVORE);
    const hold = length * 0.6 * lurker.footing(b, row);
    const blow = strength(b, row) * (0.4 + 0.6 * d.growth) * hold;
    if (hit.kind() == sp.DINO) {
        const killed = if (carnivore) damage.bite(b, row, i, hold) else damage.strike(b, i, blow, row);
        if (!killed and !carnivore) _ = heft.throw(b, i, row);
        if (!killed) try struck(b, hit, row, false, x, z);
        return;
    }
    const target = hunting.Target{ .row = i, .x = hit.x, .z = hit.z, .cell = 0, .kind = .alive, .fleeing = false };
    const killed = if (carnivore) target.bite(b, d, &b.plans[row], hold) else hunting.harm(b, i, blow, null);
    if (killed and carnivore) {
        b.ecology.kills += 1;
        b.plans[row].wild.kills +|= 1;
    }
    if (!killed) try struck(b, hit, row, false, x, z);
}

/// A dinosaur fights a played attacker up to twice its own body mass.
pub const stand_up = 0.5;

/// How an animal the player struck answers (Matt, 2026-12-20: a bitten
/// raptor "didn't try to run away or retaliate. It just froze"). One rule
/// for every mode. A dinosaur fit to fight (health 0.4 or more, on its
/// feet, not swimming) and at least half its attacker's body mass, or
/// struck by a goat or pig, turns on it: the guard's `.defend` against a
/// played dinosaur (`herd.contest` keeps it up while the attacker stays
/// near, up to 14 s), a blow of its own weapon against livestock. Any
/// other dinosaur flees. A grown goat rears back. Other livestock bolt.
fn struck(b: *Batch, hit: sp.Entry, attacker: usize, stock: bool, x: f64, z: f64) !void {
    return answer(b, hit.row(), hit.kind() != sp.DINO, attacker, stock, x, z);
}

/// The same answer for the animal in row `i`, `prey_stock` for livestock.
/// Prey an AI Deinosuchus had in its jaws only runs.
pub fn answer(b: *Batch, i: usize, prey_stock: bool, attacker: usize, stock: bool, x: f64, z: f64) !void {
    const k = b.kernel;
    if (prey_stock) {
        const a = k.stockRow(i);
        if (a.has(SF.SF_CONTROLLED | SF.SF_DEAD | SF.SF_GONE)) return;
        if (a.kind == sp.GOAT and a.growth >= 1 and a.health >= 0.4) return provokeStock(b, i, x, z);
        // The struck animal and those beside it run from the attacker.
        k.scareNear(x, a.y, z, an.hyp(a.x - x, a.z - z) + 3, 8);
        return;
    }
    const d = k.dinoRow(i);
    const p = &b.plans[i];
    if (@as(u32, @intFromFloat(d.dflags)) & controlled != 0 or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or p.wild.airborne) return;
    if (@import("riding.zig").off(b, i)) return;
    const mass = damage.bodyMass(b, i);
    const human = stock or @as(u32, @intFromFloat(k.dinoRow(attacker).dflags)) & controlled != 0;
    const fights = human and d.health >= 0.4 and !afloat(d) and (stock or mass >= stand_up * damage.bodyMass(b, attacker));
    if (fights and stock) {
        _ = start(&p.wild.manual, x - d.x, z - d.z, d.heading, period(b, i));
        return;
    }
    if (fights) {
        ai.pause(p, d, .defend, 14);
        d.skip = @floatFromInt(attacker);
        d.fight_cool = 0;
        return;
    }
    // Woken or busy, it runs.
    ai.pause(p, d, .idle, 0);
    var turn = ai.Turn{ .batch = b, .searches = 1 };
    var routine = ai.Routine.init(&turn, i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
    _ = try @import("herd.zig").fleeFrom(&routine, x, z);
}

/// A defending dinosaur's blow. A guard keeps Herd.contest's damage a
/// second (0.6 of its brood power) and drives the hunter off. Any other
/// bitten animal keeps DinoDamage.bite's retaliation a second.
fn defend(turn: *ai.Turn, row: usize) !void {
    const b = turn.batch;
    const k = b.kernel;
    const d = k.dinoRow(row);
    const p = &b.plans[row];
    const hit = foe(b, row, false, d.x, d.z) orelse return;
    const i = hit.row();
    const length = period(b, row);
    const guard = ai.state(d) == .defend;
    const power = @import("brood.zig").power(b, row);
    if (hit.kind() != sp.DINO) {
        // A played goat or pig that attacked it.
        _ = hunting.harm(b, i, @max(power * 0.6, retaliation(b, row, 1)) * length, null);
        return;
    }
    const f = k.dinoRow(i);
    const blow = if (guard) 0.6 * power * length else retaliation(b, row, f.growth) * length;
    // A carnivore with no defense that has left its hunt does nothing here.
    if (blow <= 0) return;
    if (damage.strike(b, i, blow, row)) {
        if (guard) {
            p.wild.wins +|= 1;
            d.fight_cool = @max(d.fight_cool, @import("herd.zig").cool);
            ai.pause(p, d, .watch, 3);
        }
        return;
    }
    const thrown = heft.throw(b, i, row);
    if (guard) return @import("herd.zig").repel(turn, i, k.dino_region.items[row], d.x, d.z, power, b.plans[i].wild.food == .eggs);
    // One that was thrown gives up before it is beaten to death.
    if (thrown and ai.state(f) == .hunt) try @import("herd.zig").repel(turn, i, k.dino_region.items[row], d.x, d.z, 0, false);
}

/// Damage a second a bitten animal returns (DinoDamage.bite).
pub fn retaliation(b: *const Batch, row: usize, hunter_growth: f64) f64 {
    const d = b.kernel.dinoRow(row);
    const armor = defense(b, row);
    const base = if (armor > 0) armor else if (d.has(sp.CARNIVORE)) 0 else unarmed * strength(b, row);
    return base * (0.3 + 0.7 * d.growth) * (0.4 + 0.6 * hunter_growth);
}

/// A dinosaur that is not played strikes back at `x, z`: its defense
/// as a blow of its own weapon.
pub fn provoke(b: *Batch, row: usize, x: f64, z: f64) void {
    if (retaliation(b, row, 1) > 0) swing(b, row, x, z);
}

/// The AI starts a blow of its own weapon toward `x, z`.
pub fn swing(b: *Batch, row: usize, x: f64, z: f64) void {
    const d = b.kernel.dinoRow(row);
    if (@as(u32, @intFromFloat(d.dflags)) & controlled != 0 or d.has(sp.DEAD | sp.CARRIED | sp.GONE) or
        d.state == DS.DS_SLEEP or b.plans[row].wild.airborne or afloat(d)) return;
    _ = start(&b.plans[row].wild.manual, x - d.x, z - d.z, d.heading, period(b, row));
}

/// A goat that is not played rears at a hunter that bites it.
pub fn provokeStock(b: *Batch, row: usize, x: f64, z: f64) void {
    const a = b.kernel.stockRow(row);
    if (a.kind != sp.GOAT or a.growth < 1 or a.has(SF.SF_CONTROLLED | SF.SF_DEAD | SF.SF_GONE)) return;
    _ = start(&b.stock.social[row].manual, x - a.x, z - a.z, a.heading, stockPeriod(a));
}

/// The AI's strike on its own step. The animal keeps its routine. A guard
/// already stands and faces the hunter.
pub fn dinoTick(turn: *ai.Turn, row: usize, dt: f64) !void {
    const b = turn.batch;
    const a = &b.plans[row].wild.manual;
    const d = b.kernel.dinoRow(row);
    if (a.action == .none and a.remaining > 0) a.remaining = tm.down(a.remaining, dt);
    if (a.action != .strike) return;
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or d.state == DS.DS_SLEEP or b.plans[row].wild.airborne) {
        a.* = .{};
        return;
    }
    const before = a.remaining;
    a.remaining = tm.down(before, dt);
    if (atImpact(before, a.remaining, period(b, row)) and !try bite.land(turn, row)) try defend(turn, row);
    if (a.action == .strike and a.remaining <= 1e-8) a.* = if (weapon(b, row) == .bite) bite.rest(b, row) else .{};
}

pub fn stockTick(b: *Batch, row: usize, dt: f64) !void {
    const a = b.kernel.stockRow(row);
    const manual = &b.stock.social[row].manual;
    if (manual.action == .held) return lurker.heldTick(b, row, true, dt);
    if (manual.action != .strike) return;
    if (a.has(SF.SF_DEAD | SF.SF_GONE)) {
        manual.* = .{};
        return;
    }
    const before = manual.remaining;
    manual.remaining = tm.down(before, dt);
    if (atImpact(before, manual.remaining, stockPeriod(a))) {
        if (foe(b, row, true, a.x, a.z)) |hit| {
            if (hit.kind() != sp.DINO) {
                _ = hunting.harm(b, hit.row(), stockStrength(a) * stockPeriod(a), null);
            } else {
                var herd = hunting.Herd{ .batch = b, .searches = 1 };
                try stock_food.gore(&herd, a, hit.row(), stockPeriod(a));
            }
        }
    }
    if (manual.remaining <= 1e-8) manual.* = .{};
}

test {
    _ = @import("strike_test.zig");
}
