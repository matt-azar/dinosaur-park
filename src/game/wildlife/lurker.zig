//! The water's edge ambush: sinking out of sight, the lunge onto the bank,
//! the grip and the drag back under. One mechanic for the AI's Deinosuchus
//! and a played one (Matt, 2026-12-21: "a deinosuchus should have to hide in
//! water and ambush drinking dinosaurs or scavenge to survive"). The AI
//! decides in `wild_water.zig`, the player through `animal_control.zig`.
//! Any species with `ambush` in the catalog has it.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const ai = @import("../dinosaurs/behavior.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const damage = @import("../dinosaurs/dino_damage.zig");
const wounds = @import("../dinosaurs/wounds.zig");
const strike = @import("../dinosaurs/strike.zig");
const water = @import("wild_water.zig");
const breath = @import("../dinosaurs/rest.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Plan = @import("../dinosaurs/dinos.zig").Plan;
const Routine = ai.Routine;
const tick_s = @import("../../integration/clock.zig").TICK;
const controlled = an.DF.DF_CONTROLLED;

/// How far below its usual float a hidden one settles, meters at full size:
/// the back goes under and the eyes and nostrils stay out.
pub const dip = 0.42;
/// In shallows it lies down on the bottom: how far its feet's height goes
/// below the bed then, meters at full size, with the legs folded away.
pub const belly = 0.55;
/// Meters a second it sinks or rises.
const settle = 0.6;
/// A played ambusher in a reserve can run this long on land, seconds.
pub const sprint_s = 12.0;
/// A played lunge that caught nothing leaves it recovering this long.
pub const winded = 5.0;
/// Fish take the edge off a played animal's hunger and no more.
pub const fish_fills = 0.6;

fn bits(d: *const an.Dino) u32 {
    return @intFromFloat(d.dflags);
}
pub fn isPlayed(d: *const an.Dino) bool {
    return bits(d) & controlled != 0;
}

/// A species that hunts from the water, grown enough to.
pub fn ambusher(b: *const Batch, i: usize) bool {
    const w = &b.plans[i].wild;
    return w.species < b.ecology.species.len and b.ecology.species[w.species].ambush and b.kernel.dinoRow(i).growth > 0.3;
}

pub fn wetAt(x: f64, z: f64) bool {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    return m.inBounds(c.x, c.z) and m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z);
}
pub fn inWater(d: *const an.Dino) bool {
    return wetAt(d.x, d.z);
}

/// Whether it is off its feet in the water, or lying on the bottom.
pub fn swims(d: *const an.Dino) bool {
    return inWater(d) and @abs(d.y - park.world.get().map.roadY(d.x, d.z)) > 0.05;
}

/// How deep its body rides without sinking, meters.
fn ride(b: *const Batch, i: usize) f64 {
    const p = &b.plans[i];
    return b.ecology.species[p.wild.species].float * water.size(p, b.kernel.dinoRow(i));
}

/// Whether it means to lie low: the player's key, or an AI one waiting.
fn low(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (isPlayed(d)) return b.ecology.crouched and p.wild.manual.action != .lunge and p.wild.manual.action != .grip;
    return ai.state(d) == .swim and p.route.empty() and p.wild.water.rest <= 0 and p.wild.manual.action != .grip;
}

/// The depth its body rides at on this step: its species' own, eased down
/// while it hides. The height in the row is the only memory it needs.
pub fn depth(b: *const Batch, i: usize) f64 {
    const base = ride(b, i);
    if (!ambusher(b, i)) return base;
    const d = b.kernel.dinoRow(i);
    const full = dip * water.size(&b.plans[i], d);
    const now = std.math.clamp(park.world.get().map.waterY(d.x, d.z) - d.y, base, base + full);
    if (!inWater(d)) return base;
    const want = if (low(b, i)) base + full else base;
    return now + std.math.clamp(want - now, -settle * 2 * tick_s, settle * tick_s);
}

/// The share of its float a long-legged swimmer saves by folding its legs.
/// Its belly then rides just above the bed of a pond too shallow to float in.
const folds = 0.5;

/// How far below the bed's level its row stands on this step: more as one
/// that lies low settles onto its belly, none once it is up again. Other
/// swimmers fold their legs as the water deepens, so a tall one lies as low
/// in a pond as in a lake (Matt, 2026-12-22).
pub fn sag(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!inWater(d)) return 0;
    if (!ambusher(b, i)) {
        const species = b.plans[i].wild.species;
        if (species >= b.ecology.species.len or !b.ecology.species[species].aquatic or b.plans[i].wild.water.wading) return 0;
        const m = &park.world.get().map;
        const full = ride(b, i);
        const k = std.math.clamp(((m.waterY(d.x, d.z) - m.roadY(d.x, d.z)) / full - 0.08) / 0.25, 0, 1);
        return folds * full * k * k * (3 - 2 * k);
    }
    const now = park.world.get().map.roadY(d.x, d.z) - d.y;
    return std.math.clamp(now + @as(f64, if (low(b, i)) settle else -settle * 2) * tick_s, 0, belly * water.size(&b.plans[i], d));
}

/// Its row's height in the water it stands in now.
pub fn rest(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    return @max(m.roadY(d.x, d.z) - sag(b, i), m.waterY(d.x, d.z) - depth(b, i));
}

/// 0 floating high, 1 with only the eyes and nostrils out. Water too
/// shallow to sink in hides nothing.
pub fn sunk(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!ambusher(b, i) or !inWater(d)) return 0;
    const full = dip * water.size(&b.plans[i], d);
    return std.math.clamp((park.world.get().map.waterY(d.x, d.z) - d.y - ride(b, i)) / full, 0, 1);
}

/// Whether the water here is too shallow to go right under in, even lying
/// on the bottom.
pub fn shallow(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    return ride(b, i) + (dip - belly) * water.size(&b.plans[i], d) > m.waterY(d.x, d.z) - m.roadY(d.x, d.z) + 0.02;
}

/// Swimming at this pace or slower raises no wake, meters a second.
pub const quiet = 2.0;

/// The share of a watcher's ordinary sight at which it is seen, 0 to 1:
/// all of it on land, about half afloat, next to nothing sunk and slow.
pub fn exposure(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!inWater(d)) return 1;
    if (b.plans[i].wild.manual.action == .lunge) return 0;
    if (b.plans[i].wild.manual.action == .grip) return 1;
    const wake = std.math.clamp((@abs(d.speed) - quiet) / 2.5, 0, 1);
    const under = sunk(b, i);
    return std.math.lerp(0.55 + 0.35 * wake, 0.12 + 0.6 * wake, under);
}
pub fn hidden(b: *const Batch, i: usize) bool {
    return exposure(b, i) < 0.2;
}

/// How visible a played ambusher is to prey in a reserve, null for any
/// other animal. The AI's own hunters keep to their states (`herd.alert`).
pub fn seen(b: *const Batch, i: usize) ?f64 {
    const d = b.kernel.dinoRow(i);
    if (!b.kernel.env.reserve or !isPlayed(d) or !ambusher(b, i)) return null;
    return exposure(b, i);
}

/// A played ambusher in a reserve is out of its element on land: it keeps
/// this share of its run.
pub fn ashore(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    return if (b.kernel.env.reserve and isPlayed(d) and ambusher(b, i)) 0.62 else 1;
}

/// On land its bite has no water to pull into and no speed behind it: a
/// played ambusher in a reserve does this share of the damage there. A
/// Triceratops that stands its ground on the plain wins.
pub fn footing(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    return if (ashore(b, i) < 1 and !inWater(d)) 0.25 else 1;
}

/// How much faster than the AI's a played ambusher's food runs out in a
/// reserve. A big kill lasts it about a day and a half. Hauling itself
/// about on land burns three times as much, so it cannot live by chasing.
pub fn appetite(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    if (!b.kernel.env.reserve or !isPlayed(d) or !ambusher(b, i)) return 1;
    return if (inWater(d)) 2 else 2 + 4 * std.math.clamp((@abs(d.speed) - d.walk) / d.walk, 0, 1);
}

/// What the senses get to notice of a hunter (`senses.exposure`). In the
/// water nothing treads, and what shows of it is at the surface.
pub fn shown(d: *const an.Dino, share: f64) park.senses.Hunter {
    var h = an.hunterOf(d, share);
    if (!inWater(d)) return h;
    h.sound = 0;
    h.y = @max(h.y, park.world.get().map.waterY(d.x, d.z) + 0.2);
    return h;
}

/// Goats and pigs that see a played ambusher run, as they do from a hunter.
fn startle(b: *Batch, i: usize) void {
    const k = b.kernel;
    const d = k.dinoRow(i);
    const share = seen(b, i) orelse return;
    if (share <= 0) return;
    const dark: f64 = if (k.env.dark) k.tune.Dinosaur_NIGHT_SIGHT else 1;
    const g = an.Ground.now();
    const wet = inWater(d);
    const region = g.regionOf(d.x, d.z);
    var near = k.index.near(d.x, d.z, 48);
    while (near.next()) |e| {
        if (e.kind() == sp.DINO) continue;
        const a = k.stockAt(@intCast(e.row())) orelse continue;
        if (a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED) or b.stock.social[e.row()].manual.action == .held) continue;
        if (!wet and g.regionOf(a.x, a.z) != region) continue;
        const look: f64 = if (a.state == an.ST.ST_WATCH) 1.6 else if (a.has(SF.SF_HEAD_DOWN)) 0.85 else 1.3;
        const sight = k.kinds[@intFromFloat(a.kind)].alarm * look * dark;
        const eye: park.senses.Observer = .{ .x = a.x, .eye = a.y + 0.8, .z = a.z, .heading = a.heading };
        if (park.senses.exposure(g.m, k.env.wind, eye, shown(d, share), sight, sight * share) >= 1) an.Animals.alarm(a, d.x, d.z, 2, 0);
    }
}

// --- The lunge -------------------------------------------------------------

/// How far a lunge from the water carries.
pub const reach = 18.0;

/// A played one afloat and rested can lunge. On the bank it only bites.
pub fn poised(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    return ambusher(b, i) and inWater(d) and d.has(sp.CARNIVORE) and b.plans[i].wild.water.rest <= 0;
}

/// The animal a played lunge would take: near the aim, within the lunge's
/// reach, on the bank or in the shallows, with nothing built between.
pub fn aimed(b: *const Batch, i: usize, fx: f64, fz: f64) ?sp.Entry {
    const k = b.kernel;
    const d = k.dinoRow(i);
    var near = k.index.near(d.x, d.z, reach);
    var best = std.math.inf(f64);
    var found: ?sp.Entry = null;
    while (near.next()) |e| {
        const dino = e.kind() == sp.DINO;
        if (e.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0 or dino and e.row() == i or !strike.fresh(k, e) or taken(b, e.row(), !dino)) continue;
        if (if (dino) b.plans[e.row()].wild.airborne else @import("wild_flight.zig").aloft(b, e.row())) continue;
        const gap = an.hyp(e.x - d.x, e.z - d.z);
        const cos = if (gap > 1e-6) ((e.x - d.x) * fx + (e.z - d.z) * fz) / gap else 1;
        if (gap >= reach or cos < 0.6) continue;
        const score = gap * (2 - cos);
        if (score >= best or !water.clearStrike(d, e.x, e.z)) continue;
        best = score;
        found = e;
    }
    return found;
}

/// Begins a played lunge at `aimed`, or straight ahead at nothing.
pub fn spring(b: *Batch, i: usize, fx: f64, fz: f64) bool {
    if (!poised(b, i)) return false;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (p.wild.manual.action != .none) return false;
    const g = an.Ground.now();
    p.route.clear();
    p.wild.food = .none;
    p.wild.food_cell = -1;
    p.timer = 0;
    hunting.forget(d);
    d.state = DS.DS_AMBUSH;
    // As it stands now, the same before and after a save.
    b.kernel.buildIndex();
    p.wild.water.wading = false;
    const l = @max(1e-7, an.hyp(fx, fz));
    p.wild.manual = .{ .action = .lunge, .remaining = 3.5, .dx = fx / l, .dz = fz / l };
    if (aimed(b, i, fx, fz)) |e| {
        const stock = e.kind() != sp.DINO;
        if (stock) {
            d.target = @floatFromInt(e.row());
            d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.AFTER_STOCK);
        } else d.skip = @floatFromInt(e.row());
        p.wild.water.bank = @intCast(g.m.index(g.cellOf(e.x), g.cellOf(e.z)));
    } else p.wild.water.bank = @intCast(g.m.index(g.cellOf(d.x), g.cellOf(d.z)));
    return true;
}

/// The next step of a played lunge.
pub fn lunge(b: *Batch, i: usize, dt: f64) !void {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    var turn = ai.Turn{ .batch = b };
    var self = Routine.init(&turn, i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
    if (d.target >= 0 or d.skip >= 0) {
        try water.lunge(&self, dt);
    } else {
        // At nothing: a short surge through the water.
        p.timer = tm.add(p.timer, dt);
        const a = &p.wild.manual;
        if (p.timer > 0.7 or water.stride(&self, d.x + 6 * a.dx, d.z + 6 * a.dz, 1.6 * d.run * p.timer / 0.7, dt) == .blocked) water.miss(&self);
    }
    // The lunge is over: it holds something, or it recovers.
    if (d.state != DS.DS_AMBUSH and p.wild.manual.action == .lunge) finish(b, i);
}

pub fn finish(b: *Batch, i: usize) void {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    p.wild.manual = .{};
    p.wild.water.bank = -1;
    p.wild.water.target = -1;
    p.wild.water.cooldown = 0;
    p.wild.water.rest = winded;
    p.timer = 0;
    hunting.forget(d);
    d.state = DS.DS_IDLE;
}

// --- The grip --------------------------------------------------------------

/// What its jaws hold.
pub const Prey = struct {
    row: usize,
    stock: bool,
    x: f64,
    z: f64,
    mass: f64,

    pub fn wet(self: Prey) bool {
        return wetAt(self.x, self.z);
    }
};

pub fn stockMass(b: *const Batch, a: *const an.Stock) f64 {
    return b.stock.kinds[@intFromFloat(a.kind)].meat_kg * 2 * (0.2 + 0.8 * a.growth);
}

/// The living animal its row names, in the water or out of it.
fn quarry(b: *const Batch, d: *const an.Dino) ?Prey {
    const k = b.kernel;
    if (d.target >= 0) {
        const i: usize = @intFromFloat(d.target);
        const a = k.stockAt(@intCast(i)) orelse return null;
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) return null;
        return .{ .row = i, .stock = true, .x = a.x, .z = a.z, .mass = stockMass(b, a) };
    }
    if (d.skip < 0) return null;
    const i: usize = @intFromFloat(d.skip);
    const o = k.dinoAt(@intCast(i)) orelse return null;
    if (o.has(sp.DEAD | sp.CARRIED | sp.GONE) or b.plans[i].wild.airborne) return null;
    return .{ .row = i, .stock = false, .x = o.x, .z = o.z, .mass = damage.bodyMass(b, i) };
}

fn manualOf(b: *Batch, q: Prey) *@import("../dinosaurs/ecology.zig").Manual {
    return if (q.stock) &b.stock.social[q.row].manual else &b.plans[q.row].wild.manual;
}
fn healthOf(b: *Batch, q: Prey) *f64 {
    return if (q.stock) &b.kernel.stockRow(q.row).health else &b.kernel.dinoRow(q.row).health;
}

/// The heaviest prey it can hold, over its own mass: a grown Edmontosaurus,
/// not a Triceratops.
pub const heaviest = 1.1;
/// Prey mass over its own.
fn load(b: *const Batch, i: usize, q: Prey) f64 {
    return q.mass / @max(1, damage.bodyMass(b, i));
}

/// Seconds it holds prey of this load on dry ground. In the water, where
/// the prey has no footing, it holds on until the end.
pub fn holds(ratio: f64) f64 {
    if (ratio <= 0.12) return 8;
    return std.math.clamp(1.5 + 6.5 * (1 - ratio) / 0.88, 1.5, 8);
}

/// Whether it already hangs in another one's jaws.
pub fn taken(b: *const Batch, row: usize, stock: bool) bool {
    return (if (stock) b.stock.social[row].manual.action else b.plans[row].wild.manual.action) == .held;
}

/// Whether the prey a lunge reached can be gripped. A played animal is only
/// bitten for now: being dragged under needs clues of its own first.
pub fn fits(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const q = quarry(b, d) orelse return false;
    if (q.stock) {
        if (b.kernel.stockRow(q.row).has(SF.SF_CONTROLLED)) return false;
    } else if (isPlayed(b.kernel.dinoRow(q.row))) return false;
    return ambusher(b, i) and load(b, i, q) < heaviest;
}
/// Distance from its hips at which the jaws close on its quarry.
pub fn grasp(b: *const Batch, i: usize) f64 {
    const d = b.kernel.dinoRow(i);
    const q = quarry(b, d) orelse return d.head_front;
    return d.head_front + (if (q.stock) 0.2 else b.kernel.dinoRow(q.row).girth * 0.35);
}

/// The jaws close. The first strike wounds and leaves the kill to the water.
pub fn seize(b: *Batch, i: usize, blow: f64) bool {
    const d = b.kernel.dinoRow(i);
    const q = quarry(b, d) orelse return false;
    const p = &b.plans[i];
    const health = healthOf(b, q);
    const most = if (q.stock) b.stock.kinds[@intFromFloat(b.kernel.stockRow(q.row).kind)].hp * (0.4 + 0.6 * b.kernel.stockRow(q.row).growth) else damage.health(b, q.row);
    const before = health.*;
    const share = before - @max(@min(before, 0.25), before - blow / most);
    if (q.stock) @import("stock_body.zig").hurt(b, q.row, share) else {
        health.* = before - share;
        wounds.cut(&b.plans[q.row].wound, share);
        wounds.lame(b, q.row, share, i);
        @import("../dinosaurs/animal_tracks.zig").wound(b, q.row);
    }
    p.wild.manual = .{ .action = .grip, .remaining = holds(load(b, i, q)) };
    p.route.clear();
    p.timer = 0;
    d.state = if (inWater(d)) DS.DS_SWIM else DS.DS_HUNT;
    d.speed = 0;
    if (q.stock) {
        const a = b.kernel.stockRow(q.row);
        b.kernel.giveUp(q.row, a);
        a.put(SF.SF_HEAD_DOWN, false);
        a.state = an.ST.ST_WATCH;
        b.kernel.scareNear(a.x, a.y, a.z, 30, 6);
        // Held fast, it can't turn to look.
        a.put(SF.SF_THREAT, false);
    } else {
        const o = b.kernel.dinoRow(q.row);
        // One that is sedated sleeps through it.
        if (o.state != DS.DS_SLEEP) ai.pause(&b.plans[q.row], o, .idle, 0);
    }
    manualOf(b, q).* = .{ .action = .held, .remaining = 0.5 };
    return true;
}

/// One step of holding on. `dx`, `dz`: the way it pulls, zero to hold still.
/// False once the grip is over.
pub fn hold(turn: *ai.Turn, i: usize, dx: f64, dz: f64, dt: f64) !bool {
    const b = turn.batch;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const q = quarry(b, d) orelse {
        p.wild.manual = .{};
        return false;
    };
    // The hunter sedated, the prey carried off or let go: nothing to hold.
    if (manualOf(b, q).action != .held or d.state == DS.DS_SLEEP) {
        p.wild.manual = .{};
        return false;
    }
    const ratio = load(b, i, q);
    pull(b, i, dx, dz, 2.6 * (1 - 0.55 * ratio), dt);
    const now = follow(b, i, q, dt) orelse {
        try letGo(turn, i);
        return false;
    };
    d.state = if (inWater(d)) DS.DS_SWIM else DS.DS_HUNT;
    d.lease = 0;
    manualOf(b, now).* = .{ .action = .held, .remaining = 0.5, .dx = @sin(d.heading), .dz = @cos(d.heading) };
    // It fights for its life while it has its feet on the ground.
    if (!now.wet()) {
        p.wild.manual.remaining = tm.down(p.wild.manual.remaining, if (ratio <= 0.12) 0 else dt);
        const blow = if (now.stock) 0 else 0.35 * strike.retaliation(b, now.row, d.growth) * dt;
        if (blow > 0 and damage.strike(b, i, blow, now.row)) {
            manualOf(b, now).* = .{};
            return false;
        }
        if (p.wild.manual.remaining <= 1e-8) {
            try letGo(turn, i);
            return false;
        }
    }
    // Under, it drowns: three seconds for a goat, nine for its own weight.
    // Dragging it along takes longer than holding still to roll with it.
    const rolls = @as(f64, if (@abs(d.speed) < 1) 1 else 0.6);
    const share = if (now.wet()) rolls * dt / (3 + 6 * ratio) else 0.04 * dt;
    if (!drown(b, i, now, share)) return true;
    p.wild.manual = .{};
    return false;
}

/// The AI's grip. It backs toward the deep cell it waited in. Prey it kills
/// there it eats in the water, prey it kills on land where it lies. Prey
/// that tears loose on land it chases.
pub fn holdOn(turn: *ai.Turn, i: usize, dt: f64) !void {
    const b = turn.batch;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    const w = &p.wild.water;
    var dx = -@sin(d.heading);
    var dz = -@cos(d.heading);
    if (w.target >= 0) {
        const g = an.Ground.now();
        dx = g.center(@rem(w.target, g.n())) - d.x;
        dz = g.center(@divTrunc(w.target, g.n())) - d.z;
        if (an.hyp(dx, dz) < 1) dx, dz = .{ 0, 0 };
    }
    d.lease = 0;
    if (try hold(turn, i, dx, dz, dt)) return;
    if (d.has(sp.DEAD) or d.state == DS.DS_SLEEP) return;
    p.timer = 0;
    const killed = if (hunting.current(b, d, hunting.any)) |meal| !meal.living() else false;
    if (inWater(d)) {
        d.state = if (killed) @backingInt(ai.State.fish) else DS.DS_SWIM;
        if (!killed) {
            w.rest = 25;
            hunting.forget(d);
        }
        return;
    }
    d.state = if (killed) @backingInt(ai.State.to_food) else DS.DS_HUNT;
    w.cooldown = 16;
    w.bank = -1;
    w.target = -1;
}

/// The player's grip: it pulls the way the player steers.
pub fn playedHold(b: *Batch, i: usize, dt: f64) !void {
    var turn = ai.Turn{ .batch = b };
    const a = b.plans[i].wild.manual;
    if (!try hold(&turn, i, a.dx, a.dz, dt)) {
        if (!b.kernel.dinoRow(i).has(sp.DEAD)) finish(b, i);
    }
}

fn drown(b: *Batch, i: usize, q: Prey, share: f64) bool {
    if (!q.stock) return damage.hurt(b, q.row, share * damage.health(b, q.row), i);
    const a = b.kernel.stockRow(q.row);
    const hp = b.stock.kinds[@intFromFloat(a.kind)].hp * (0.4 + 0.6 * a.growth);
    if (!hunting.harm(b, q.row, share * hp, b.plans[i].wild.species)) return false;
    b.ecology.kills += 1;
    b.plans[i].wild.kills +|= 1;
    const memory = @import("../dinosaurs/memory.zig");
    memory.note(b, memory.dinosaur(b, i), .prey, a.x, a.z, memory.caught);
    return true;
}

/// It backs away with its catch, its snout toward the prey. Each stride
/// stays on ground and water it may cross, its body clear of fences.
fn pull(b: *Batch, i: usize, dx: f64, dz: f64, pace: f64, dt: f64) void {
    const d = b.kernel.dinoRow(i);
    const wet: park.map.Wet = if (i < b.kernel.dino_wet.len) b.kernel.dino_wet.items[i] else .{};
    const g = an.Ground.now().crossing(wet);
    const l = an.hyp(dx, dz);
    const want: f64 = if (l > 1e-7) pace else 0;
    d.speed += std.math.clamp(want - d.speed, -6 * dt, 4 * dt);
    if (l > 1e-7) {
        const ux = dx / l;
        const uz = dz / l;
        // Pulled more back than forward it keeps facing its catch.
        const along = ux * @sin(d.heading) + uz * @cos(d.heading);
        const face = std.math.atan2(if (along < 0.4) -ux else ux, if (along < 0.4) -uz else uz);
        ai.orient(g, d, d.heading + std.math.clamp(park.map.wrapPi(face - d.heading), -0.8 * dt, 0.8 * dt));
        const nx = d.x + ux * d.speed * dt;
        const nz = d.z + uz * d.speed * dt;
        if (g.mayStep(g.cellOf(d.x), g.cellOf(d.z), g.cellOf(nx), g.cellOf(nz))) {
            var shapes: [3]park.map.Shape = undefined;
            const body = an.Animals.bodyOf(d, &shapes);
            var fences: park.map.Fences = .{};
            an.Animals.fencesNear(g, d, body, d.speed * dt, &fences);
            _ = an.Animals.bodyTo(g, d, body, &fences, nx, nz, d.heading);
        } else d.speed = 0;
    }
    d.y = g.standY(d.x, d.z);
}

/// The heading of prey in the jaws. Its body swings to trail across them.
fn trail(jaws: f64, heading: f64, dt: f64) f64 {
    const across = park.map.wrapPi(jaws + 1.3 - heading);
    const other = park.map.wrapPi(jaws - 1.3 - heading);
    const swing = if (@abs(across) < @abs(other)) across else other;
    return park.map.wrapPi(heading + std.math.clamp(swing, -1.4 * dt, 1.4 * dt));
}

/// The prey goes where the jaws go. Null when something solid is between.
fn follow(b: *Batch, i: usize, q: Prey, dt: f64) ?Prey {
    const d = b.kernel.dinoRow(i);
    const m = &park.world.get().map;
    const gap = grasp(b, i);
    const x = d.x + gap * @sin(d.heading);
    const z = d.z + gap * @cos(d.heading);
    const far = an.hyp(x - q.x, z - q.z);
    if (far > 9) return null;
    const step = if (far > 1e-6) @min(1, (6 + d.speed) * dt / far) else 0;
    var out = q;
    out.x += (x - q.x) * step;
    out.z += (z - q.z) * step;
    const c = m.cellOf(out.x, out.z);
    if (!m.inBounds(c.x, c.z)) return null;
    // Held against a rock or a building it is dragged round, not through.
    if (!m.isWater(c.x, c.z) and !m.isWalkable(c.x, c.z)) {
        out.x = q.x;
        out.z = q.z;
    } else if (!water.clearStrike(d, out.x, out.z)) return null;
    const y = m.roadY(out.x, out.z);
    if (q.stock) {
        const a = b.kernel.stockRow(q.row);
        a.x, a.z = .{ out.x, out.z };
        a.y = if (out.wet()) @max(y, m.waterY(out.x, out.z) - 0.45) else y;
        a.speed = 0;
        a.heading = trail(d.heading, a.heading, dt);
    } else {
        const o = b.kernel.dinoRow(q.row);
        o.x, o.z = .{ out.x, out.z };
        // Weakening, it goes over on its side as a dead one floats.
        const spent = std.math.clamp(1 - o.health / 0.25, 0, 1);
        o.y = if (out.wet()) @max(y, m.waterY(out.x, out.z) - std.math.lerp(0.75 * water.head(&b.plans[q.row], o), 0.75 * o.girth, spent)) else y;
        o.speed = 0;
        o.lease = 0;
        o.route_n = 0;
        o.wn = 0;
        o.heading = trail(d.heading, o.heading, dt);
    }
    return out;
}

/// It lets go, or the prey tears loose. On land the prey runs, or turns on
/// it if it is fit to. In the water a dinosaur makes for its own bank, and
/// a goat or pig is past saving.
pub fn letGo(turn: *ai.Turn, i: usize) !void {
    const b = turn.batch;
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    if (p.wild.manual.action != .grip) return;
    p.wild.manual = .{};
    const q = quarry(b, d) orelse return;
    try freed(b, i, q);
}

fn freed(b: *Batch, i: usize, q: Prey) !void {
    const d = b.kernel.dinoRow(i);
    manualOf(b, q).* = .{};
    if (!q.stock and b.kernel.dinoRow(q.row).state == DS.DS_SLEEP) return;
    if (!q.wet()) return strike.answer(b, q.row, q.stock, i, false, d.x, d.z);
    if (q.stock) {
        _ = drown(b, i, q, 2);
    } else ai.pause(&b.plans[q.row], b.kernel.dinoRow(q.row), .idle, 0);
}

/// Held prey takes no step of its own. The hold is renewed every step, so
/// prey whose hunter is shot, put to sleep or sold comes loose by itself.
pub fn heldTick(b: *Batch, row: usize, stock: bool, dt: f64) void {
    const a = if (stock) &b.stock.social[row].manual else &b.plans[row].wild.manual;
    a.remaining = tm.down(a.remaining, dt);
    if (!stock) b.kernel.dinoRow(row).lease = 0;
    if (a.remaining > 1e-8) return;
    a.* = .{};
    if (!stock) return;
    const o = b.kernel.stockRow(row);
    if (wetAt(o.x, o.z)) _ = hunting.harm(b, row, 1e6, null) else an.Animals.alarm(o, o.x - @sin(o.heading), o.z - @cos(o.heading), 4, 0);
}

// --- What the player's animal does each step --------------------------------

/// Water keeps it from thirst, its breath comes back, and prey looks up.
pub fn playedTick(b: *Batch, i: usize, dt: f64) void {
    if (!ambusher(b, i)) return;
    const w = &b.plans[i].wild.water;
    const d = b.kernel.dinoRow(i);
    w.rest = tm.down(w.rest, dt);
    // Hauling itself over land at a run takes its breath (`rest.zig`), which
    // comes back in the water or standing still.
    if (ashore(b, i) < 1 and !inWater(d))
        breath.exert(&b.plans[i], dt / sprint_s * std.math.clamp((@abs(d.speed) - d.walk) / d.walk, 0, 1));
    if (inWater(d)) d.y = rest(b, i);
    if (inWater(d) and @import("forage.zig").water(d.x, d.z) == .fresh) @import("../dinosaurs/drinking.zig").dinosaur(b, i, dt);
    if (park.world.get().tick % 5 == 0) startle(b, i);
}

test {
    _ = @import("lurker_test.zig");
}
