//! A played animal substitutes input for AI. It lives in the same table,
//! takes the same physical steps, and remains vulnerable to hunger and age.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const Batch = @import("dinos.zig").DinoBatch;
const Handle = @import("entities.zig").Handle;
const Manual = @import("ecology.zig").Manual;
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const plants = @import("wild_plants.zig");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const ST = an.ST;
const controlled = an.DF.DF_CONTROLLED;
const drink_time = 1.2;
const mouthful = 2.0;
const impact = 0.34;

pub fn controllable(s: *const Sim, h: Handle) bool {
    if (!s.isReserve() or s.population == null or h.kind != .dinosaur) return false;
    const p = &s.population.?;
    if (!p.registry.contains(h)) return false;
    const d = p.herd.kernel.dinoRow(h.index);
    return !d.has(sp.CARRIED | sp.DEAD | sp.GONE) and d.state != DS.DS_SLEEP and !p.herd.plans[h.index].wild.airborne;
}

fn stockRow(s: *const Sim, number: u32) ?usize {
    if (s.population == null or number == 0) return null;
    const k = s.population.?.herd.kernel;
    for (k.s_live, 0..) |live, i| {
        if (live != 0 and k.stockRow(i).number == @as(f64, @floatFromInt(number))) return i;
    }
    return null;
}
pub fn stockAt(s: *const Sim, number: u32) ?*an.Stock {
    const i = stockRow(s, number) orelse return null;
    return s.population.?.herd.kernel.stockRow(i);
}
pub fn stockControllable(s: *const Sim, number: u32) bool {
    const a = stockAt(s, number) orelse return false;
    return s.isReserve() and !a.has(SF.SF_DEAD | SF.SF_GONE);
}

fn bits(d: *const an.Dino) u32 {
    return @intFromFloat(d.dflags);
}
fn take(s: *Sim, h: Handle) !*Batch {
    if (!controllable(s, h)) return error.AnimalUnavailable;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (bits(d) & controlled == 0) {
        d.dflags = @floatFromInt(bits(d) | controlled);
        d.state = DS.DS_IDLE;
        d.lease = 0;
        hunting.forget(d);
        const p = &b.plans[h.index];
        p.route.clear();
        p.wild.water.bank = -1;
        p.wild.water.target = -1;
        p.wild.manual = .{};
        p.wild.food = .none;
        p.wild.food_cell = -1;
        p.goal = -1;
        p.feeder = -1;
        p.timer = 0;
        b.kernel.footwork.items[h.index] = .{};
    }
    return b;
}

fn takeStock(s: *Sim, n: u32) !usize {
    if (!s.isReserve()) return error.ReserveRequired;
    const i = stockRow(s, n) orelse return error.AnimalUnavailable;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const a = k.stockRow(i);
    if (a.has(SF.SF_DEAD | SF.SF_GONE)) return error.AnimalUnavailable;
    if (!a.has(SF.SF_CONTROLLED)) {
        a.put(SF.SF_CONTROLLED, true);
        a.put(SF.SF_HEAD_DOWN | SF.SF_THREAT | SF.SF_BOLTER, false);
        k.giveUp(i, a);
        a.scare_t = 0;
        a.state = ST.ST_WATCH;
        b.stock.social[i].manual = .{};
    }
    return i;
}

pub fn releaseControl(s: *Sim, h: Handle) void {
    if (s.population == null or h.kind != .dinosaur or !s.population.?.registry.contains(h)) return;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    if (bits(d) & controlled == 0) return;
    const p = &b.plans[h.index];
    p.wild.manual = .{};
    p.wild.food = .none;
    p.wild.food_cell = -1;
    p.route.clear();
    p.think = 0;
    d.dflags = @floatFromInt(bits(d) & ~@as(u32, controlled));
    d.lease = 0;
    hunting.forget(d);
    if (!d.has(sp.DEAD) and d.state != DS.DS_SLEEP) d.state = DS.DS_IDLE;
}

pub fn releaseStock(s: *Sim, n: u32) void {
    const i = stockRow(s, n) orelse return;
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (!a.has(SF.SF_CONTROLLED)) return;
    a.put(SF.SF_CONTROLLED, false);
    b.kernel.giveUp(i, a);
    a.state = ST.ST_GRAZE;
    a.think = 0;
    b.stock.social[i].manual = .{};
}

fn check(dx: f64, dz: f64) !void {
    if (!(@abs(dx) <= 1e6 and @abs(dz) <= 1e6)) return error.InvalidDirection;
}

fn direction(action: *Manual, dx: f64, dz: f64, run: bool) void {
    const length = an.hyp(dx, dz);
    action.run = run;
    if (action.action == .strike) return;
    if (length < 1e-7) {
        action.dx = 0;
        action.dz = 0;
        return;
    }
    action.* = .{ .dx = dx / length, .dz = dz / length, .run = run };
}

fn aim(g: an.Ground, x: f64, z: f64, dx: f64, dz: f64) ?an.P2 {
    if (dx == 0 and dz == 0) return null;
    for ([_]f64{ 4, 2, 1 }) |distance| {
        const tx = x + dx * distance;
        const tz = z + dz * distance;
        if (g.walkable(g.cellOf(tx), g.cellOf(tz)) and g.clear(x, z, tx, tz)) return .{ .x = @floatCast(tx), .z = @floatCast(tz) };
    }
    return null;
}

pub fn steer(s: *Sim, h: Handle, dx: f64, dz: f64, run: bool) !void {
    try check(dx, dz);
    const b = try take(s, h);
    const p = &b.plans[h.index];
    const a = &p.wild.manual;
    direction(a, dx, dz, run);
    const d = b.kernel.dinoRow(h.index);
    p.route.clear();
    if (a.action != .none) return;
    d.state = DS.DS_IDLE;
    if (aim(an.Ground.now(), d.x, d.z, a.dx, a.dz)) |goal| {
        p.route.pts.push(goal);
        if (p.route.empty()) return error.OutOfMemory;
        d.state = 1;
    }
}

pub fn steerStock(s: *Sim, n: u32, dx: f64, dz: f64, run: bool) !void {
    try check(dx, dz);
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const k = b.kernel;
    const a = k.stockRow(i);
    const manual = &b.stock.social[i].manual;
    direction(manual, dx, dz, run);
    k.giveUp(i, a);
    if (manual.action != .none) return;
    a.state = ST.ST_WATCH;
    const g = an.Ground.now();
    a.region = @floatFromInt(g.regionOf(a.x, a.z));
    if (aim(g, a.x, a.z, manual.dx, manual.dz)) |goal| {
        if (k.headFor(i, a, goal.x, goal.z, run) != 0) a.state = ST.ST_MOVE;
    }
}

fn fresh(x: f64, z: f64) bool {
    const g = an.Ground.now();
    const cx = g.cellOf(x);
    const cz = g.cellOf(z);
    return (g.m.isWater(cx, cz) and !g.m.isSea(cx, cz)) or g.byWater(cx, cz, true);
}
fn beginDrink(a: *Manual, x: f64, z: f64) bool {
    if (!fresh(x, z) or a.action != .none or a.dx != 0 or a.dz != 0) return false;
    a.* = .{ .action = .drink, .remaining = drink_time };
    return true;
}
pub fn drink(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    if (!beginDrink(&b.plans[h.index].wild.manual, d.x, d.z)) return false;
    d.state = 5;
    return true;
}
pub fn drinkStock(s: *Sim, n: u32) !bool {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (!beginDrink(&b.stock.social[i].manual, a.x, a.z)) return false;
    a.state = ST.ST_DRINK;
    return true;
}

pub fn feed(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const k = b.kernel;
    const d = k.dinoRow(h.index);
    const p = &b.plans[h.index];
    const w = &p.wild;
    if (w.manual.action != .none or w.manual.dx != 0 or w.manual.dz != 0 or d.hunger < 0.001) return false;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    if (r < 0) return false;
    if (d.has(sp.CARNIVORE)) {
        k.buildIndex();
        const food = hunting.nearest(b, d, p, r) orelse return false;
        if (food.living() or !food.canTouch(d, p)) return false;
        food.choose(d, p);
    } else {
        const cx = g.cellOf(d.x);
        const cz = g.cellOf(d.z);
        if (w.kind.profile().browse > 0 and plants.browse(b, d, p, r, 1) != null) {
            w.food = .tree;
            w.food_cell = plants.browse(b, d, p, r, 1).?.plant;
        } else {
            if (k.grass().at(g, cx, cz) <= 0.001) return false;
            w.food = .grass;
            w.food_cell = @intCast(g.m.index(cx, cz));
        }
    }
    w.manual = .{ .action = .eat, .remaining = mouthful };
    d.state = DS.DS_EAT;
    return true;
}
pub fn feedStock(s: *Sim, n: u32) !bool {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    const action = &b.stock.social[i].manual;
    if (action.action != .none or action.dx != 0 or action.dz != 0 or a.hunger < 0.001) return false;
    const g = an.Ground.now();
    const cx = g.cellOf(a.x);
    const cz = g.cellOf(a.z);
    if (g.m.isWater(cx, cz) or b.kernel.grass().at(g, cx, cz) <= 0.001) return false;
    action.* = .{ .action = .eat, .remaining = mouthful };
    a.state = ST.ST_GRAZE;
    return true;
}

fn strikeStart(a: *Manual, dx: f64, dz: f64, heading: f64) bool {
    if (a.action == .strike) return false;
    const length = an.hyp(dx, dz);
    a.* = .{ .action = .strike, .remaining = 0.8, .dx = if (length > 1e-7) dx / length else @sin(heading), .dz = if (length > 1e-7) dz / length else @cos(heading) };
    return true;
}
pub fn strike(s: *Sim, h: Handle, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    if (!d.has(sp.CARNIVORE) or !strikeStart(&p.wild.manual, dx, dz, d.heading)) return false;
    p.route.clear();
    d.state = DS.DS_HUNT;
    return true;
}
pub fn strikeStock(s: *Sim, n: u32, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (a.kind != sp.PIG or !strikeStart(&b.stock.social[i].manual, dx, dz, a.heading)) return false;
    b.kernel.giveUp(i, a);
    a.state = ST.ST_DEFEND;
    return true;
}

fn contact(b: *Batch, row: usize, stock: bool, manual: Manual, x: f64, z: f64) void {
    const g = an.Ground.now();
    const k = b.kernel;
    const reach: f64 = if (stock) 1.5 else 3.4 * b.plans[row].growth.scale * b.plans[row].growth.build * (0.4 + 0.6 * k.dinoRow(row).growth);
    var near = k.index.near(x, z, reach + 7);
    var best = std.math.inf(f64);
    var victim: ?sp.Entry = null;
    while (near.next()) |entry| {
        if (entry.flags & (sp.DEAD | sp.CARRIED | sp.GONE) != 0) continue;
        const dinosaur = entry.kind() == sp.DINO;
        if (stock and !dinosaur or !stock and dinosaur and entry.row() == row) continue;
        const dx = entry.x - x;
        const dz = entry.z - z;
        const dist = an.hyp(dx, dz);
        const radius: f64 = if (dinosaur) k.dinoRow(entry.row()).girth else 1.2;
        if (dist >= best or dist > reach + radius or dx * manual.dx + dz * manual.dz < dist * 0.5 or !g.clear(x, z, entry.x, entry.z)) continue;
        best = dist;
        victim = entry;
    }
    const hit = victim orelse return;
    const i = hit.row();
    if (stock) {
        _ = damage.hurt(b, i, 6 * 0.8, null);
    } else if (hit.kind() == sp.DINO) {
        _ = damage.bite(b, row, i, 0.8 * 0.6);
    } else {
        const target = hunting.Target{ .row = i, .x = hit.x, .z = hit.z, .cell = 0, .kind = .alive, .fleeing = false };
        if (target.bite(b, k.dinoRow(row), &b.plans[row], 0.8 * 0.6)) {
            b.ecology.kills += 1;
            b.plans[row].wild.kills +|= 1;
        }
    }
}

fn atImpact(before: f64, after: f64) bool {
    const when = 0.8 * (1 - impact);
    return before > when and after <= when;
}

pub fn dinoTick(b: *Batch, i: usize, dt: f64) !void {
    const p = &b.plans[i];
    const a = &p.wild.manual;
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    const before = a.remaining;
    a.remaining = @max(0, before - dt);
    switch (a.action) {
        .none => {},
        .drink => if (a.remaining <= 1e-8 and fresh(d.x, d.z)) {
            d.thirst = 0;
        },
        .eat => {
            if (d.has(sp.CARNIVORE)) {
                if (hunting.current(b, d, g.regionOf(d.x, d.z))) |meal| {
                    if (meal.living() or !meal.canTouch(d, p) or meal.eat(b, d, p, dt)) a.remaining = 0;
                } else a.remaining = 0;
            } else if (!try plants.eat(b, d, p, dt)) a.remaining = 0;
        },
        .strike => if (atImpact(before, a.remaining)) contact(b, i, false, a.*, d.x, d.z),
    }
    if (a.action != .none and a.remaining <= 1e-8) {
        a.* = .{};
        p.wild.food = .none;
        p.wild.food_cell = -1;
        hunting.forget(d);
        d.state = DS.DS_IDLE;
    }
    if (d.has(sp.DEAD)) return;
    b.go(i, if (a.run) an.GO.GO_RUN else 0);
}

fn stockTick(b: *Batch, i: usize, dt: f64) void {
    const k = b.kernel;
    const a = k.stockRow(i);
    const manual = &b.stock.social[i].manual;
    const before = manual.remaining;
    manual.remaining = @max(0, before - dt);
    switch (manual.action) {
        .none => {},
        .drink => if (manual.remaining <= 1e-8 and fresh(a.x, a.z)) {
            a.thirst = 0;
        },
        .eat => {
            a.put(SF.SF_HEAD_DOWN, true);
            if (k.eat(a, dt / k.tune.Game_DAY_LENGTH) >= 2) manual.remaining = 0;
        },
        .strike => if (atImpact(before, manual.remaining)) contact(b, i, true, manual.*, a.x, a.z),
    }
    if (manual.action != .none and manual.remaining <= 1e-8) {
        manual.* = .{};
        a.put(SF.SF_HEAD_DOWN, false);
        a.state = ST.ST_WATCH;
    }
}

// The kernel leaves controlled hunger, thirst and ordinary recovery to
// Survival.tick_animal. Age and illness are still ordinary kernel work.
pub fn needs(b: *Batch, dt: f64) void {
    if (!b.kernel.env.reserve) return;
    const k = b.kernel;
    const t = &k.tune;
    const days = dt / t.Game_DAY_LENGTH;
    for (k.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = k.dinoRow(i);
        if (bits(d) & controlled == 0 or d.has(sp.DEAD)) continue;
        d.hunger = @min(1, d.hunger + days / @max(0.01, d.meal));
        d.thirst = @min(1, d.thirst + dt * d.thirst_rate);
        if (d.hunger >= 1) d.health -= dt / d.starve;
        if (d.thirst >= 1) d.health -= dt / 90;
        if (d.hunger < 0.7 and d.thirst < 0.7 and bits(d) & an.DF.DF_SICK == 0) d.health = @min(1, d.health + dt / 240);
    }
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (!a.has(SF.SF_CONTROLLED) or a.has(SF.SF_DEAD)) continue;
        a.hunger = @min(1, a.hunger + days / t.Stock_HUNGER_DAYS);
        a.thirst = @min(1, a.thirst + days / t.Stock_THIRST_DAYS);
        if (a.hunger >= 1) a.health -= days / t.Stock_STARVE_DAYS;
        if (a.thirst >= 1) a.health -= days / t.Stock_PARCH_DAYS;
        if (a.health <= 0) {
            @import("reserve_records.zig").death(b, if (a.thirst >= 1) .thirst else .starved);
            hunting.perish(b, i, a, true);
            continue;
        }
        if (a.hunger < 0.8 and a.thirst < 0.8) a.health = @min(1, a.health + days / t.Stock_HEAL_DAYS);
        stockTick(b, i, dt);
    }
}
