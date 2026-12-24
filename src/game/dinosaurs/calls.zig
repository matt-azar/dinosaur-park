//! What a call does to the animals that hear it (Matt, 2026-12-21: "Make
//! the F key activate an animal's call/roar, and give it realistic
//! effects"). The played animal calls through `start`. The reactions are
//! the AI's own moves: following, fleeing, defending, backing off a
//! carcass, looking up. Nothing here moves an animal by itself.
//!
//! The call is one small record (`Call`, saved with the owner). Each
//! listener reacts and answers at its own moment, drawn from its number
//! and the call's tick, so a herd neither turns as one nor needs a queue.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Target = @import("../player/played_animal.zig").Target;
const Batch = @import("dinos.zig").DinoBatch;
const SpeciesId = @import("ecology.zig").SpeciesId;
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const brood = @import("brood.zig");
const hunting = @import("hunting.zig");
const rivalry = @import("rivalry.zig");
const rank = @import("carcass_rank.zig");
const damage = @import("dino_damage.zig");
const control = @import("animal_control.zig");
const canStartle = @import("signals.zig").canStartle;
const clock = @import("../../integration/clock.zig");
const hz = clock.HZ;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;

/// The last answer comes before the caller has breath for another call.
pub const window: u64 = 7 * hz / 2;
/// Rivals within this many meters take a roar personally.
const quarrel = 45;
/// A hunter this near a roar gives up its place at a carcass.
const table = 30;
/// Herd members this near an alarm act on it. Those farther off look up.
const danger = 60;

/// `contact`: where is everyone. `alarm`: a hunter is near. `distress`: a
/// young animal wants its mother. `roar`: a grown carnivore's.
pub const Meaning = enum(u8) { contact, alarm, distress, roar };

pub const Call = struct {
    /// The tick it sounds on. 0 is no call.
    tick: u64 = 0,
    stock: bool = false,
    /// Hatch or livestock number. A row can change hands.
    number: u32 = 0,
    meaning: Meaning = .contact,
    reach: f64 = 0,
    x: f64 = 0,
    z: f64 = 0,
    /// The hunter an alarm is about, by its hatch number.
    foe: u32 = 0,

    pub fn valid(c: Call, now: u64) bool {
        if (c.tick == 0) return std.meta.eql(c, .{});
        return c.number != 0 and c.tick <= now + 1 and now <= c.tick + window and
            c.reach >= 0 and c.reach <= 400 and @abs(c.x) <= 8192 and @abs(c.z) <= 8192;
    }
};

/// How far a grown animal's call carries, in meters. Sauropods and the
/// great hunters carry across a valley, small animals across a clearing.
fn carries(kind: SpeciesId) f64 {
    return switch (kind) {
        .tyrannosaurus, .brachiosaurus => 220,
        .spinosaurus => 200,
        .allosaurus, .edmontosaurus => 180,
        .deinosuchus, .quetzalcoatlus => 120,
        .deinonychus, .triceratops => 100,
        .stegosaurus, .ankylosaurus => 90,
        .thescelosaurus => 80,
        else => 100,
    };
}
const stock_carries = 50;

/// Whether a listener hears a sound. The one place for a finer sense of
/// hearing (wind, cover, noise) when the animals get one.
fn hears(gap: f64, reach: f64) bool {
    return gap < reach;
}

const Caller = struct {
    row: usize,
    stock: bool,
    x: f64,
    z: f64,
    region: i32,
    growth: f64,
    carnivore: bool = false,
    male: bool = false,
    species: u8 = 0,
    band: u32 = 0,
    mother: u32 = 0,
    /// Livestock only: goat or pig.
    kind: f64 = -1,
};

/// A carnivore old enough that its call is a roar, as it is drawn and heard
/// (`dino_rig.zig`). A younger one only calls for company.
fn roars(from: *const Caller) bool {
    return from.carnivore and from.growth >= 0.4;
}

fn number(d: *const an.Dino) u32 {
    return @intFromFloat(d.number);
}
fn held(d: *const an.Dino) bool {
    return @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED != 0;
}

fn rowOf(b: *const Batch, hatch: u32) ?usize {
    if (hatch == 0) return null;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (number(d) == hatch and !d.has(sp.DEAD | sp.CARRIED | sp.GONE)) return i;
    }
    return null;
}

fn find(s: *Sim, c: *const Call) ?Caller {
    const b = &s.population.?.herd;
    const g = an.Ground.now();
    if (c.stock) {
        const i = control.stockRow(s, c.number) orelse return null;
        const a = b.kernel.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) return null;
        return .{ .row = i, .stock = true, .x = a.x, .z = a.z, .region = g.regionOf(a.x, a.z), .growth = a.growth, .kind = a.kind };
    }
    const i = rowOf(b, c.number) orelse return null;
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    return .{
        .row = i,
        .stock = false,
        .x = d.x,
        .z = d.z,
        .region = g.regionOf(d.x, d.z),
        .growth = d.growth,
        .carnivore = d.has(sp.CARNIVORE),
        .male = d.has(sp.MALE),
        .species = w.species,
        .band = w.band,
        .mother = w.mother,
    };
}

/// The played animal draws breath. It sounds on the next step.
pub fn start(s: *Sim, t: Target) !void {
    const c = &s.owner.call;
    if (c.tick != 0) return error.AnimalBusy;
    const b = &(s.population orelse return error.AnimalUnavailable).herd;
    switch (t) {
        .egg => return error.AnimalBusy,
        .stock => |n| {
            const row = control.stockRow(s, n) orelse return error.AnimalUnavailable;
            if (b.stock.social[row].manual.action == .strike or control.stockAsleep(b, row)) return error.AnimalBusy;
            c.* = .{ .tick = s.time.tick + 1, .stock = true, .number = n };
        },
        .dinosaur => |h| {
            if (!control.controllable(s, h)) return error.AnimalUnavailable;
            // Asleep, it does not call.
            if (b.plans[h.index].wild.manual.action == .strike or ai.state(b.kernel.dinoRow(h.index)) == .doze) return error.AnimalBusy;
            c.* = .{ .tick = s.time.tick + 1, .number = number(b.kernel.dinoRow(h.index)) };
        },
    }
}

/// Each fixed step while a call is in the air. Runs before the step's
/// `animal_call` events go out, so a call and its answers are heard on
/// their own tick.
pub fn advance(s: *Sim) !void {
    const c = &s.owner.call;
    const now = s.time.tick;
    if (c.tick == 0 or now < c.tick) return;
    if (now >= c.tick + window) {
        c.* = .{};
        return;
    }
    const from = find(s, c) orelse {
        c.* = .{};
        return;
    };
    const b = &s.population.?.herd;
    if (now == c.tick) {
        sound(b, c, from);
        if (from.stock) say(s, from.row) else b.plans[from.row].wild.called = now;
        return;
    }
    var turn = ai.Turn{ .batch = b };
    for (b.kernel.d_live, 0..) |live, i| {
        if (live != 0 and (from.stock or i != from.row)) try dinosaur(&turn, c, &from, i, now - c.tick);
    }
    var flock = hunting.Herd{ .batch = b, .searches = turn.searches };
    for (b.kernel.s_live, 0..) |live, i| {
        if (live != 0 and (!from.stock or i != from.row)) try livestock(s, &flock, c, &from, i, now - c.tick);
    }
}

/// What the call says depends on what is happening round the caller.
fn sound(b: *Batch, c: *Call, from: Caller) void {
    c.x = from.x;
    c.z = from.z;
    const full: f64 = if (from.stock) stock_carries else carries(b.plans[from.row].wild.kind);
    c.reach = full * (0.5 + 0.5 * from.growth);
    c.meaning = if (roars(&from)) .roar else .contact;
    if (from.growth < 0.5 and from.mother != 0 and rowOf(b, from.mother) != null) c.meaning = .distress;
    if (c.meaning == .roar) return;
    if (threat(b, &from)) |foe| {
        c.foe = number(b.kernel.dinoRow(foe));
        if (c.meaning != .distress) c.meaning = .alarm;
    }
}

/// The nearest carnivore the caller would warn of: one on the hunt, or
/// one prowling that is not beneath its notice.
fn threat(b: *Batch, from: *const Caller) ?usize {
    var best: f64 = quarrel;
    var foe: ?usize = null;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0 or (!from.stock and i == from.row)) continue;
        const f = b.kernel.dinoRow(i);
        const w = &b.plans[i].wild;
        if (!f.has(sp.CARNIVORE) or f.has(sp.DEAD | sp.CARRIED | sp.GONE) or w.airborne or f.growth < 0.4) continue;
        if (!from.stock and w.species == from.species) continue;
        if (ai.state(f) != .hunt and !(ai.state(f) == .patrol and (from.stock or !herd.undersized(b, from.row, i)))) continue;
        const gap = an.hyp(f.x - from.x, f.z - from.z);
        if (gap >= best or b.kernel.dino_region.items[i] != from.region) continue;
        best = gap;
        foe = i;
    }
    return foe;
}

const Moment = struct { react: u64, answer: u64, chance: f64 };
/// A listener's own moment to react (a fifth to seven tenths of a second)
/// and to answer (one to three seconds).
fn moment(c: *const Call, who: f64) Moment {
    var rng = park.rng.at(park.world.get().seed, @intFromFloat(who), c.tick, 0x63616c6c);
    return .{ .react = 3 + rng.below(8), .answer = hz + rng.below(2 * hz), .chance = rng.float() };
}

/// Animals of one kind that keep company: a band in a reserve, a shared
/// exhibit in a park.
fn kin(b: *const Batch, from: *const Caller, i: usize) bool {
    const w = &b.plans[i].wild;
    const d = b.kernel.dinoRow(i);
    if (number(d) == from.mother and from.mother != 0) return true;
    if (w.mother != 0 and w.mother == number(b.kernel.dinoRow(from.row))) return true;
    if (b.kernel.env.reserve) return w.band != 0 and w.band == from.band;
    if (b.kernel.dino_region.items[i] != from.region) return false;
    // Two grown male hunters of a solitary kind only put up with each other.
    return !(from.carnivore and b.ecology.species[w.species].social[0] <= 1 and from.male and d.has(sp.MALE) and @min(from.growth, d.growth) >= 1);
}

fn dinosaur(turn: *ai.Turn, c: *const Call, from: *const Caller, i: usize, age: u64) !void {
    const b = turn.batch;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (d.number <= 0) return;
    const at = moment(c, d.number);
    if (age != at.react and age != at.answer) return;
    if (d.has(sp.DEAD | sp.CARRIED | sp.GONE) or held(d) or p.wild.airborne or p.impact.fall != .none) return;
    switch (ai.state(d)) {
        .sleep, .rampage => return,
        else => {},
    }
    const gap = an.hyp(d.x - c.x, d.z - c.z);
    if (!hears(gap, c.reach)) return;
    const same = !from.stock and p.wild.species == from.species;
    if (age == at.answer) {
        // A hunter on the prowl keeps quiet, and so does an animal running
        // for its life.
        if (!same or !canStartle(d) or ai.state(d) == .doze) return;
        const own = kin(b, from, i);
        if (d.has(sp.CARNIVORE)) {
            if (own) p.wild.called = park.world.get().tick;
        } else if (own or at.chance < 0.6) p.wild.called = park.world.get().tick;
        return;
    }
    var r = ai.Routine.init(turn, i, b.kernel.dino_region.items[i], park.world.get().tick);
    if (r.region < 0) return;
    if (try outfaced(&r, from)) return;
    if (!canStartle(d)) return;
    const near = r.region == from.region;
    if (same) {
        if (!near) return look(&r, c.x, c.z);
        if (kin(b, from, i)) return company(&r, c, from, at.chance, gap);
        if (d.has(sp.CARNIVORE)) return rival(&r, c, from, gap);
        return look(&r, c.x, c.z);
    }
    if (d.has(sp.CARNIVORE)) {
        if (roars(from)) {
            // Behind a fence it is only noise.
            if (!near) return look(&r, c.x, c.z);
            return competitor(&r, c, from, at.chance, gap);
        }
        return drawn(&r, c, at.chance, gap);
    }
    if (roars(from)) return prey(&r, c, from, gap);
    // Other kinds know an alarm when they hear one.
    if (c.meaning == .alarm and gap < danger) look(&r, c.x, c.z);
}

fn idle(r: *const ai.Routine) bool {
    return switch (ai.state(r.d)) {
        .idle, .wander, .patrol, .watch, .investigate, .follow => true,
        else => false,
    };
}

/// Heads up, toward the sound. A meal or a drink goes on.
pub fn look(r: *ai.Routine, x: f64, z: f64) void {
    if (idle(r)) herd.watchFor(r, x, z, 3 + 2 * r.rng.float());
}

/// It walks over to the caller, or stays where it is and looks.
fn come(r: *ai.Routine, c: *const Call, gap: f64) !void {
    const d = r.d;
    if (gap > 14 and d.hunger < 0.75 and d.thirst < 0.75 and
        try herd.to(r, c.x + r.rng.range(-5, 5), c.z + r.rng.range(-5, 5), .follow))
    {
        r.plan.timer = std.math.clamp(gap / @max(0.5, d.walk), 8, 45);
        d.lease = 0;
        return;
    }
    look(r, c.x, c.z);
}

fn guard(r: *ai.Routine, foe: usize) void {
    ai.pause(r.plan, r.d, .defend, 14);
    r.d.skip = @floatFromInt(foe);
}

fn company(r: *ai.Routine, c: *const Call, from: *const Caller, chance: f64, gap: f64) !void {
    const d = r.d;
    const b = r.turn.batch;
    const mother = from.mother != 0 and number(d) == from.mother;
    const foe = rowOf(b, c.foe);
    if (foe) |i| {
        const f = b.kernel.dinoRow(i);
        const able = d.growth > 0.7 and d.health >= 0.4;
        // Guards stand down when a hunter only prowls (`herd.contest`), so
        // until it attacks the mother goes to her young instead.
        if (gap < danger and able and hunts(f, from) and (d.armed != 0 or (mother and !brood.daunting(b, i, r.id))))
            return guard(r, i);
        if (mother) return come(r, c, gap);
        if (gap < danger and try herd.warned(r, f.x, f.z)) {
            d.lease = 0;
            return;
        }
        return look(r, f.x, f.z);
    }
    // A stronger packmate's roar over the kill clears a place at it.
    if (c.meaning == .roar and gap < table and might(b, from.row) > 1.2 * might(b, r.id) and d.growth >= 0.5 and
        try rank.yieldTo(r, b.kernel.dinoRow(from.row))) return;
    const child = r.plan.wild.mother != 0 and r.plan.wild.mother == c.number;
    const willing: f64 = if (mother or child) 1 else if (r.plan.wild.temperament(d.number) == .sociable) 0.85 else 0.55;
    if ((idle(r) or mother or child) and chance < willing) return come(r, c, gap);
    look(r, c.x, c.z);
}

/// An animal's weight in a contest over food or ground: its bite, its
/// size and its health, as at a carcass (`carcass_rank`).
fn might(b: *const Batch, i: usize) f64 {
    return rank.strength(b.kernel.dinoRow(i), &b.plans[i]);
}

/// The strength of an animal and of the band standing with it.
fn side(b: *const Batch, i: usize, comptime measure: fn (*const Batch, usize) f64) f64 {
    const d = b.kernel.dinoRow(i);
    const w = &b.plans[i].wild;
    var total = measure(b, i);
    if (w.band == 0) return total;
    for (b.kernel.d_live, 0..) |live, j| {
        if (live == 0 or j == i or b.plans[j].wild.band != w.band or b.plans[j].wild.species != w.species) continue;
        const f = b.kernel.dinoRow(j);
        if (f.has(sp.DEAD | sp.CARRIED | sp.GONE | sp.ASLEEP) or b.plans[j].wild.airborne or an.hyp(f.x - d.x, f.z - d.z) >= 24) continue;
        total += measure(b, j);
    }
    return total;
}

/// Nerves on the day, drawn anew only each half minute, so roaring again
/// and again does not roll the dice again.
fn nerve(d: *const an.Dino) f64 {
    var rng = park.rng.at(park.world.get().seed, number(d), park.world.get().tick / (30 * hz), 0x626c7566);
    return rng.range(0.85, 1.15);
}

/// It stands its ground and answers. A strong rival a few steps away
/// takes the roar as a challenge and attacks.
fn defy(r: *ai.Routine, from: *const Caller, gap: f64, charge: bool) void {
    const d = r.d;
    r.plan.wild.called = park.world.get().tick;
    if (charge and !r.turn.batch.plans[from.row].wild.airborne and gap < 14 and d.growth >= 1 and d.health > 0.5 and d.fight_cool <= 0) return guard(r, from.row);
    look(r, from.x, from.z);
}

fn feeding(r: *const ai.Routine) bool {
    return ai.state(r.d) == .eat or ai.state(r.d) == .to_food;
}

/// At a carcass it gives up its place to a stronger hunter, or stays and
/// answers. A starving one never leaves its meal.
fn keepOrYield(r: *ai.Routine, from: *const Caller, gap: f64, outmatched: bool) !void {
    if (gap >= table) return;
    if (outmatched and try rank.yieldTo(r, r.turn.batch.kernel.dinoRow(from.row))) return;
    r.plan.wild.called = park.world.get().tick;
}

/// Another of the caller's kind, but not of its band.
fn rival(r: *ai.Routine, c: *const Call, from: *const Caller, gap: f64) !void {
    const b = r.turn.batch;
    if (!roars(from) or gap >= quarrel) return look(r, c.x, c.z);
    const odds = might(b, from.row) * nerve(r.d) / @max(1e-6, might(b, r.id));
    if (feeding(r)) return keepOrYield(r, from, gap, odds > 1.1);
    if (odds <= 1) return defy(r, from, gap, true);
    if (odds > 1.4) {
        if (try herd.fleeFrom(r, from.x, from.z)) r.d.lease = 0;
        return;
    }
    ai.pause(r.plan, r.d, .watch, 2);
    try rivalry.withdraw(r, from.x, from.z);
}

/// A hunter of another kind.
fn competitor(r: *ai.Routine, c: *const Call, from: *const Caller, chance: f64, gap: f64) !void {
    const b = r.turn.batch;
    const odds = side(b, from.row, might) * nerve(r.d) / @max(1e-6, side(b, r.id, might));
    if (feeding(r)) return keepOrYield(r, from, gap, odds > 1.2);
    if (gap < quarrel and odds > 1.8) {
        if (try herd.fleeFrom(r, from.x, from.z)) r.d.lease = 0;
        return;
    }
    if (odds < 0.5) return drawn(r, c, chance, gap);
    look(r, c.x, c.z);
}

/// A hungry hunter hears a meal. It goes to where it thinks the sound
/// came from, and its own eyes decide the rest.
fn drawn(r: *ai.Routine, c: *const Call, chance: f64, gap: f64) !void {
    const d = r.d;
    const g = r.g;
    if (!idle(r)) return;
    if (d.hunger <= 0.5 or d.growth < 0.5 or d.hunt_rest > 0 or r.plan.attack <= 0 or chance >= d.hunger) return look(r, c.x, c.z);
    const miss = 0.15 * gap;
    const x = g.cellOf(c.x + r.rng.range(-miss, miss));
    const z = g.cellOf(c.z + r.rng.range(-miss, miss));
    if (g.regionAt(x, z) != r.region) return look(r, c.x, c.z);
    if (try r.routeTo(@intCast(g.m.index(x, z)), .patrol)) d.lease = 0;
}

/// The price of a roar: whatever could have been hunted knows.
fn prey(r: *ai.Routine, c: *const Call, from: *const Caller, gap: f64) !void {
    const d = r.d;
    if (gap >= 0.7 * c.reach) return;
    const brave = (d.armed != 0 and d.growth > 0.7) or herd.undersized(r.turn.batch, r.id, from.row);
    if (brave or r.region != from.region or gap >= 0.3 * c.reach) {
        if (ai.state(d) == .eat and gap < 0.5 * c.reach) return herd.watchFor(r, c.x, c.z, 3);
        return look(r, c.x, c.z);
    }
    if (try herd.fleeFrom(r, c.x, c.z)) d.lease = 0 else herd.watchFor(r, c.x, c.z, 0.8);
}

fn hunts(f: *const an.Dino, from: *const Caller) bool {
    if (ai.state(f) != .hunt) return false;
    const row: f64 = @floatFromInt(from.row);
    return if (from.stock) f.target == row else f.skip == row and !f.has(sp.AFTER_STOCK);
}

fn bulk(b: *const Batch, i: usize) f64 {
    return damage.health(b, i) * b.kernel.dinoRow(i).health;
}

/// A big animal that turns and bellows can put a hunter off. Hunger
/// steadies the hunter, and an unarmed animal is the less convincing.
fn outfaced(r: *ai.Routine, from: *const Caller) !bool {
    const b = r.turn.batch;
    const d = r.d;
    if (from.stock or from.growth <= 0.6 or !hunts(d, from)) return false;
    const caller = b.kernel.dinoRow(from.row);
    const threatening: f64 = if (caller.armed != 0 or from.carnivore) 1 else 0.6;
    const odds = threatening * side(b, from.row, bulk) * nerve(d) * (1.3 - 0.6 * d.hunger) / side(b, r.id, bulk);
    if (odds <= 1) return true;
    d.hunt_rest = @max(d.hunt_rest, 25);
    d.lease = 0;
    ai.pause(r.plan, d, .watch, 3);
    try rivalry.withdraw(r, from.x, from.z);
    return true;
}

fn livestock(s: *Sim, flock: *hunting.Herd, c: *const Call, from: *const Caller, i: usize, age: u64) !void {
    const b = flock.batch;
    const a = b.kernel.stockRow(i);
    if (a.number <= 0) return;
    const at = moment(c, a.number);
    if (age != at.react and age != at.answer) return;
    if (a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED)) return;
    const gap = an.hyp(a.x - c.x, a.z - c.z);
    if (!hears(gap, c.reach)) return;
    const same = from.stock and a.kind == from.kind;
    if (age == at.answer) {
        if (same and a.scare_t <= 0 and at.chance < 0.7) say(s, i);
        return;
    }
    if (@as(i32, @intFromFloat(a.region)) != from.region) return;
    if (roars(from)) {
        if (gap < 0.3 * c.reach) fright(a, c.x, c.z, 3);
        return;
    }
    if (!same) return;
    if (rowOf(b, c.foe)) |foe| {
        const f = b.kernel.dinoRow(foe);
        return fright(a, f.x, f.z, 2);
    }
    if (gap <= 6 or at.chance >= 0.6 or a.scare_t > 0) return;
    if (a.state != ST.ST_GRAZE and a.state != ST.ST_WATCH and a.state != ST.ST_MOVE) return;
    _ = try flock.go(i, a, c.x + 2 * @sin(a.number * 2.4), c.z + 2 * @cos(a.number * 2.4), gap > 20, ST.ST_REJOIN);
}

fn fright(a: *an.Stock, x: f64, z: f64, seconds: f64) void {
    a.threat_x = x;
    a.threat_z = z;
    a.put(SF.SF_THREAT, true);
    a.scare_t = @max(a.scare_t, seconds);
    a.hops = 0;
}

/// Livestock have no handle. The event names the animal's number.
fn say(s: *Sim, i: usize) void {
    const a = s.population.?.herd.kernel.stockRow(i);
    s.events.emit(.{ .tick = s.time.tick, .kind = .animal_call, .value = @intFromFloat(a.number), .detail = if (a.kind == sp.PIG) "pig" else "goat" });
}

/// Seconds since a goat or pig called or answered, for its drawn pose.
pub fn stockVoice(s: *const Sim, a: *const an.Stock, alpha: f64) ?f64 {
    const c = &s.owner.call;
    if (c.tick == 0 or !c.stock or a.number <= 0) return null;
    var then = c.tick;
    if (a.number != @as(f64, @floatFromInt(c.number))) {
        const caller = control.stockAt(s, c.number) orelse return null;
        const at = moment(c, a.number);
        if (caller.kind != a.kind or at.chance >= 0.7 or a.scare_t > 0 or !hears(an.hyp(a.x - c.x, a.z - c.z), c.reach)) return null;
        then += at.answer;
    }
    if (s.time.tick < then) return null;
    const elapsed = (@as(f64, @floatFromInt(s.time.tick - then)) + alpha) * clock.TICK;
    return if (elapsed < 1) elapsed else null;
}

/// An animal of the player's kind heard calling just now, for the mark
/// that points to it.
pub const Voice = struct { x: f64, z: f64, age: f64 };
pub const voice_time = 2.2;

/// Animals of the caller's kind that called within `voice_time`.
pub fn voices(s: *const Sim, out: []Voice) []Voice {
    const t = @import("../player/played_animal.zig").target(s) orelse return out[0..0];
    const b = &(s.population orelse return out[0..0]).herd;
    const c = &s.owner.call;
    var n: usize = 0;
    switch (t) {
        .egg => {},
        .stock => for (b.kernel.s_live, 0..) |live, i| {
            if (live == 0 or n == out.len) continue;
            const a = b.kernel.stockRow(i);
            if (a.number == @as(f64, @floatFromInt(c.number))) continue;
            const age = stockVoice(s, a, 0) orelse continue;
            out[n] = .{ .x = a.x, .z = a.z, .age = age };
            n += 1;
        },
        .dinosaur => |h| for (b.kernel.d_live, 0..) |live, i| {
            if (live == 0 or n == out.len or i == h.index) continue;
            const d = b.kernel.dinoRow(i);
            const w = &b.plans[i].wild;
            if (w.species != b.plans[h.index].wild.species or w.called == 0 or w.called > s.time.tick or d.has(sp.DEAD | sp.CARRIED | sp.GONE)) continue;
            const age = @as(f64, @floatFromInt(s.time.tick - w.called)) * clock.TICK;
            const me = b.kernel.dinoRow(h.index);
            if (age >= voice_time or an.hyp(d.x - me.x, d.z - me.z) >= carries(w.kind)) continue;
            out[n] = .{ .x = d.x, .z = d.z, .age = age };
            n += 1;
        },
    }
    return out[0..n];
}

test {
    _ = @import("calls_test.zig");
}
