//! A played animal substitutes input for AI. It lives in the same table,
//! takes the same physical steps, and remains vulnerable to hunger and age.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Batch = @import("dinos.zig").DinoBatch;
const Handle = @import("../simulation/entities.zig").Handle;
const Manual = @import("ecology.zig").Manual;
const Bite = @import("ecology.zig").Bite;
const orient = @import("behavior.zig").orient;
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const plants = @import("../wildlife/wild_plants.zig");
const forage = @import("../wildlife/forage.zig");
const stock_food = @import("../wildlife/stock_routine.zig");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const ST = an.ST;
const controlled = an.DF.DF_CONTROLLED;
pub const drink_time: f64 = 1.2;
pub const mouthful: f64 = 2.0;
pub const impact: f64 = 0.34;

pub fn controllable(s: *const Sim, h: Handle) bool {
    if (s.population == null or h.kind != .dinosaur) return false;
    const p = &s.population.?;
    if (!p.registry.contains(h)) return false;
    const d = p.herd.kernel.dinoRow(h.index);
    const w = &p.herd.plans[h.index].wild;
    return !d.has(sp.CARRIED | sp.DEAD | sp.GONE) and d.state != DS.DS_SLEEP and (!w.airborne or w.air.stray == .played);
}

pub fn stockRow(s: *const Sim, number: u32) ?usize {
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
    return !a.has(SF.SF_DEAD | SF.SF_GONE);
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
    if (swimming(a)) {
        // The herd resumes on land. Otherwise its next off-map report
        // would retire the animal before it could reach a bank.
        const m = &park.world.get().map;
        const here = m.cellOf(a.x, a.z);
        const bank = m.nearestWalkable(here.x, here.z, m.n);
        if (!m.inBounds(bank.x, bank.z)) return;
        const pt = m.cellCenter(bank.x, bank.z);
        a.x, a.y, a.z = .{ pt.x, pt.y, pt.z };
        a.px, a.py, a.pz = .{ pt.x, pt.y, pt.z };
        a.region = @floatFromInt(m.regionOf(bank.x, bank.z));
    }
    a.put(SF.SF_CONTROLLED | SF.SF_HEAD_DOWN, false);
    a.speed = 0;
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

/// The next point a played animal walks to, through the water it can wade
/// or swim like the AI's routes (`g.wet`, `wild_water.crossing`). Out of
/// its depth anyway (pushed in, a bank worn away) it may step out the way
/// the walker lets any animal leave ground it should not stand on.
fn aim(g: an.Ground, x: f64, z: f64, dx: f64, dz: f64) ?an.P2 {
    if (dx == 0 and dz == 0) return null;
    const ax = g.cellOf(x);
    const az = g.cellOf(z);
    const footing = g.m.wetCell(g.wet, ax, az);
    // Far enough ahead that braking for the point never caps the run.
    for ([_]f64{ 10, 5, 2, 1, 0.35 }) |distance| {
        const tx = x + dx * distance;
        const tz = z + dz * distance;
        const bx = g.cellOf(tx);
        const bz = g.cellOf(tz);
        const open = if (footing)
            g.m.wetCell(g.wet, bx, bz) and g.clear(x, z, tx, tz)
        else
            @abs(bx - ax) <= 1 and @abs(bz - az) <= 1 and g.mayStep(ax, az, bx, bz);
        if (open) return .{ .x = @floatCast(tx), .z = @floatCast(tz) };
    }
    return null;
}

pub fn steer(s: *Sim, h: Handle, dx: f64, dz: f64, run: bool) !void {
    try check(dx, dz);
    const b = try take(s, h);
    const p = &b.plans[h.index];
    const a = &p.wild.manual;
    direction(a, dx, dz, run);
    if (a.action == .none) {
        hunting.forget(b.kernel.dinoRow(h.index));
        p.wild.food = .none;
        p.wild.food_cell = -1;
    }
    p.route.clear();
}

/// PlayedDinosaur renews the single steering point every fixed step, even
/// when a scripted input is held longer than one point's travel time.
fn walk(d: *an.Dino, p: *@import("dinos.zig").Plan, a: *const Manual, wet: park.map.Wet) !void {
    p.route.clear();
    d.state = DS.DS_IDLE;
    if (aim(an.Ground.now().crossing(wet), d.x, d.z, a.dx, a.dz)) |goal| {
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
    if (manual.action == .none) a.put(SF.SF_HEAD_DOWN, false);
}

pub fn swimming(a: *const an.Stock) bool {
    const m = &park.world.get().map;
    const at = m.cellOf(a.x, a.z);
    return m.inBounds(at.x, at.z) and m.isWater(at.x, at.z) and !m.isBridge(at.x, at.z);
}

/// The land-only stock walker stands still for a played animal. Publish
/// the player's actual displacement and stride after that pass, including
/// the slower stroke and body height in water.
pub fn moveStock(s: *Sim, dt: f64) void {
    if (s.population == null) return;
    const b = &s.population.?.herd;
    const k = b.kernel;
    const m = &park.world.get().map;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (!a.has(SF.SF_CONTROLLED) or a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        const input = &b.stock.social[i].manual;
        if (input.action != .none) continue;
        const kind = k.kinds[@intFromFloat(a.kind)];
        const speed = if (input.run) kind.run else kind.walk;
        const pace = if (swimming(a)) @min(speed, 2.0) else speed;
        const canStep = @import("../player/owner.zig").canStep;
        const x = a.x;
        const z = a.z;
        const nx = x + input.dx * pace * dt;
        const nz = z + input.dz * pace * dt;
        if (nx != x and canStep(s, x, z, false, nx, z)) a.x = nx;
        if (nz != z and canStep(s, a.x, z, false, a.x, nz)) a.z = nz;
        const distance = an.hyp(a.x - x, a.z - z);
        a.speed = distance / dt;
        if (distance > 0) {
            a.heading = std.math.atan2(input.dx, input.dz);
            a.phase += distance / @as(f64, if (pace > 2) 0.9 else 0.55);
        }
        a.state = if (distance > 0) ST.ST_MOVE else ST.ST_WATCH;
        a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
        a.y = if (swimming(a)) @max(m.heightAt(a.x, a.z), m.water_level - 0.4) else m.roadY(a.x, a.z);
    }
}

fn fresh(x: f64, z: f64) bool {
    return forage.water(x, z) == .fresh;
}
fn beginDrink(a: *Manual, x: f64, z: f64) bool {
    if (!fresh(x, z) or a.action == .strike or a.action == .drink or a.dx != 0 or a.dz != 0) return false;
    a.* = .{ .action = .drink, .remaining = drink_time };
    return true;
}
pub fn drink(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const wild = &b.plans[h.index].wild;
    if (!beginDrink(&wild.manual, d.x, d.z)) return false;
    hunting.forget(d);
    wild.food = .none;
    wild.food_cell = -1;
    if (forage.waterHeading(d.x, d.z)) |yaw| orient(an.Ground.now(), d, yaw);
    d.state = 5;
    return true;
}
pub fn drinkStock(s: *Sim, n: u32) !bool {
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (!beginDrink(&b.stock.social[i].manual, a.x, a.z)) return false;
    a.put(SF.SF_HEAD_DOWN, false);
    if (forage.waterHeading(a.x, a.z)) |yaw| a.heading = yaw;
    a.state = ST.ST_DRINK;
    return true;
}

pub fn feed(s: *Sim, h: Handle) !bool {
    const b = try take(s, h);
    const k = b.kernel;
    const d = k.dinoRow(h.index);
    const p = &b.plans[h.index];
    const w = &p.wild;
    if (w.manual.action == .strike or w.manual.action == .eat or w.manual.dx != 0 or w.manual.dz != 0 or d.hunger < 0.001) return false;
    const g = an.Ground.now();
    const r = g.regionOf(d.x, d.z);
    if (r < 0) return false;
    if (d.has(sp.CARNIVORE)) {
        k.buildIndex();
        const food = hunting.nearest(b, d, p, r) orelse return false;
        if (food.mealGap(b, d) == null) return false;
        food.choose(d, p);
        if (food.distance(d) > 0.1) orient(g, d, std.math.atan2(food.x - d.x, food.z - d.z));
    } else {
        const cx = g.cellOf(d.x);
        const cz = g.cellOf(d.z);
        const crown = if (w.kind.profile().browse > 0) plants.browse(b, d, p, r, 1) else null;
        if (crown) |site| {
            w.food = .tree;
            w.food_cell = site.plant;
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
    if (action.action == .strike or action.action == .eat or action.dx != 0 or action.dz != 0 or a.hunger < 0.001) return false;
    const g = an.Ground.now();
    const cx = g.cellOf(a.x);
    const cz = g.cellOf(a.z);
    if (swimming(a)) return false;
    var state: u32 = ST.ST_GRAZE;
    if (a.kind == sp.PIG) {
        const yaw = if (@import("../player/played_animal.zig").isStock(s, n)) @import("../player/played_animal.zig").input(s).yaw else a.heading;
        if (forage.tree(a.x, a.z, yaw)) |cell| {
            if (plants.forageLeft(s, cell) >= 0.199) {
                a.hunger = @max(0, a.hunger - try forage.handful(s, cell));
                state = ST.ST_FORAGE;
            }
        }
        if (state == ST.ST_GRAZE) {
            b.kernel.buildIndex();
            if (stock_food.carrion(b, a, true) != null) state = ST.ST_SCAVENGE;
        }
    }
    if (state == ST.ST_GRAZE and b.kernel.grass().at(g, cx, cz) <= 0.001) return false;
    action.* = .{ .action = .eat, .remaining = mouthful };
    a.state = @floatFromInt(state);
    return true;
}

fn strikeStart(a: *Manual, dx: f64, dz: f64, heading: f64, period: f64) bool {
    if (a.action == .strike) return false;
    const length = an.hyp(dx, dz);
    a.* = .{ .action = .strike, .remaining = period, .dx = if (length > 1e-7) dx / length else @sin(heading), .dz = if (length > 1e-7) dz / length else @cos(heading) };
    return true;
}
pub fn strike(s: *Sim, h: Handle, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const b = try take(s, h);
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    if (!d.has(sp.CARNIVORE) or !strikeStart(&p.wild.manual, dx, dz, d.heading, Bite.period(p.wild.kind))) return false;
    p.route.clear();
    hunting.forget(d);
    p.wild.food = .none;
    p.wild.food_cell = -1;
    d.state = DS.DS_HUNT;
    return true;
}
pub fn strikeStock(s: *Sim, n: u32, dx: f64, dz: f64) !bool {
    try check(dx, dz);
    const i = try takeStock(s, n);
    const b = &s.population.?.herd;
    const a = b.kernel.stockRow(i);
    if (a.kind != sp.PIG or !strikeStart(&b.stock.social[i].manual, dx, dz, a.heading, Bite.pig)) return false;
    b.kernel.giveUp(i, a);
    a.put(SF.SF_HEAD_DOWN, false);
    a.state = ST.ST_DEFEND;
    return true;
}

fn inReach(g: an.Ground, x: f64, z: f64, reach: f64, dx: f64, dz: f64, target_x: f64, target_z: f64) bool {
    const tx = target_x - x;
    const tz = target_z - z;
    const gap = an.hyp(tx, tz);
    return gap < reach + 1.2 and tx * dx + tz * dz >= gap * 0.5 and g.clear(x, z, target_x, target_z);
}

/// The crosshair and the actual contact tick use the same test. A runner
/// can still move clear during the wind-up.
pub fn canCatch(s: *const Sim) bool {
    const st = &s.scenario;
    if (st.id != .rex) return false;
    const h = st.subject orelse return false;
    if (!controllable(s, h)) return false;
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    const p = &b.plans[h.index];
    const reach = 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
    return inReach(an.Ground.now(), d.x, d.z, reach, @sin(st.input.yaw), @cos(st.input.yaw), st.runner.x, st.runner.z);
}

fn contact(b: *Batch, row: usize, stock: bool, manual: Manual, x: f64, z: f64) !void {
    const g = an.Ground.now();
    const k = b.kernel;
    const reach: f64 = if (stock)
        1 + 0.5 * std.math.lerp(k.tune.Stock_YOUNG_SIZE, 1.0, k.stockRow(row).growth)
    else
        3.4 * b.plans[row].growth.scale * b.plans[row].growth.build * (0.4 + 0.6 * k.dinoRow(row).growth);
    const period = if (stock) Bite.pig else Bite.period(b.plans[row].wild.kind);
    // MissionOwner is independent of the wildlife registry. The player
    // may turn, miss, or lose reach while the jaws are still opening.
    const runner = &b.ecology.traveler;
    if (!stock and runner.runner_for == row) {
        const dx = runner.x - x;
        const dz = runner.z - z;
        const gap = an.hyp(dx, dz);
        if (inReach(g, x, z, reach, manual.dx, manual.dz, runner.x, runner.z)) {
            runner.caught = true;
            if (gap > 0.1) orient(g, k.dinoRow(row), std.math.atan2(dx, dz));
            return;
        }
    }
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
        const prey = if (dinosaur) k.dinoRow(entry.row()) else null;
        const priority = !stock and !dinosaur;
        const previous = if (victim) |v| v.kind() != sp.DINO else false;
        if (previous and !priority) continue;
        const radius: f64 = if (prey) |other| blk: {
            if (stock) break :blk other.girth;
            const plan = &b.plans[entry.row()];
            const bulk = b.ecology.species[plan.wild.species].bulk * (0.4 + 0.6 * other.growth);
            break :blk 1.2 + 1.5 * bulk;
        } else 1.2;
        if ((priority == previous and dist >= best) or dist >= reach + radius or dx * manual.dx + dz * manual.dz < dist * 0.5 or !g.clear(x, z, entry.x, entry.z)) continue;
        best = dist;
        victim = entry;
    }
    const hit = victim orelse return;
    const i = hit.row();
    if (!stock and best > 0.1) orient(g, k.dinoRow(row), std.math.atan2(hit.x - x, hit.z - z));
    if (stock) {
        var herd = hunting.Herd{ .batch = b, .searches = 1 };
        try stock_food.gore(&herd, k.stockRow(row), i, period);
    } else if (hit.kind() == sp.DINO) {
        _ = damage.bite(b, row, i, period * 0.6);
    } else {
        const target = hunting.Target{ .row = i, .x = hit.x, .z = hit.z, .cell = 0, .kind = .alive, .fleeing = false };
        if (target.bite(b, k.dinoRow(row), &b.plans[row], period * 0.6)) {
            b.ecology.kills += 1;
            b.plans[row].wild.kills +|= 1;
        }
    }
}

fn atImpact(before: f64, after: f64, period: f64) bool {
    const when = period * (1 - impact);
    return before > when and after <= when;
}

pub fn dinoTick(b: *Batch, i: usize, dt: f64) !void {
    const p = &b.plans[i];
    const a = &p.wild.manual;
    const d = b.kernel.dinoRow(i);
    const g = an.Ground.now();
    // A dart puts a played animal to sleep. Leave it asleep until the
    // player is handed back on the next step.
    if (d.state == DS.DS_SLEEP) return;
    // The player flies it (`player/played_flight.zig`). A dart or a
    // wound brings it down through the flight's own fall.
    if (p.wild.airborne) {
        d.lease = 0;
        return;
    }
    const before = a.remaining;
    a.remaining = @max(0, before - dt);
    switch (a.action) {
        .none => try walk(d, p, a, if (i < b.kernel.dino_wet.len) b.kernel.dino_wet.items[i] else .{}),
        .drink => if (a.remaining <= 1e-8 and fresh(d.x, d.z)) {
            d.thirst = 0;
        },
        .eat => {
            if (d.has(sp.CARNIVORE)) {
                if (hunting.current(b, d, g.regionOf(d.x, d.z))) |meal| {
                    if (meal.mealGap(b, d) == null or meal.eat(b, d, p, dt)) a.remaining = 0;
                } else a.remaining = 0;
            } else if (!try plants.eat(b, d, p, dt)) a.remaining = 0;
        },
        .strike => {
            const yaw = std.math.atan2(a.dx, a.dz);
            const diff = @mod(yaw - d.heading + std.math.pi, 2 * std.math.pi) - std.math.pi;
            orient(g, d, d.heading + std.math.clamp(diff, -1.6 * dt, 1.6 * dt));
            if (atImpact(before, a.remaining, Bite.period(p.wild.kind))) try contact(b, i, false, a.*, d.x, d.z);
        },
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

fn smooth(from: f64, to: f64, value: f64) f64 {
    const t = std.math.clamp((value - from) / (to - from), 0, 1);
    return t * t * (3 - 2 * t);
}

/// AnimalControl.steer_stock. The tusks travel up through contact, then
/// settle. Negative lift belongs to the drawn pose, outside the saved
/// zero-to-one amount the simulation uses for feeding.
pub fn goreHead(remaining: f64) f64 {
    const t = 1 - remaining / Bite.pig;
    return 0.78 * smooth(0, 0.22, t) - 1.36 * smooth(0.22, 0.44, t) + 0.58 * smooth(0.48, 0.92, t);
}

fn stockTick(b: *Batch, i: usize, dt: f64) !void {
    const k = b.kernel;
    const a = k.stockRow(i);
    const manual = &b.stock.social[i].manual;
    // Avoid a second step from the native land-only steering pass.
    a.speed = 0;
    const before = manual.remaining;
    manual.remaining = @max(0, before - dt);
    const head: f64 = switch (manual.action) {
        .none => 0,
        .drink => 0.88 + 0.05 * @sin(manual.remaining * 14),
        .eat => 0.82 + 0.13 * @sin(manual.remaining * 11),
        .strike => @max(0, goreHead(manual.remaining)),
    };
    a.head += std.math.clamp(head - a.head, -3 * dt, 3 * dt);
    switch (manual.action) {
        .none => {},
        .drink => if (manual.remaining <= 1e-8 and fresh(a.x, a.z)) {
            a.thirst = 0;
        },
        .eat => {
            a.put(SF.SF_HEAD_DOWN, true);
            if (a.state == ST.ST_SCAVENGE) {
                if (stock_food.carrion(b, a, true)) |meal| stock_food.takeMeat(b, a, meal, dt) else manual.remaining = 0;
            } else if (a.state == ST.ST_GRAZE and k.eat(a, dt / k.tune.Game_DAY_LENGTH) >= 2) manual.remaining = 0;
        },
        .strike => {
            a.heading = std.math.atan2(manual.dx, manual.dz);
            if (atImpact(before, manual.remaining, Bite.pig)) try contact(b, i, true, manual.*, a.x, a.z);
        },
    }
    if (manual.action != .none and manual.remaining <= 1e-8) {
        manual.* = .{};
        a.put(SF.SF_HEAD_DOWN, false);
        a.state = ST.ST_WATCH;
    }
}

// The kernel leaves controlled hunger, thirst and ordinary recovery to
// Survival.tick_animal. Age and illness are still ordinary kernel work.
pub fn needs(b: *Batch, dt: f64) !void {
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
            @import("../survival/reserve_records.zig").death(b, if (a.thirst >= 1) .thirst else .starved);
            hunting.perish(b, i, a, true);
            continue;
        }
        if (a.hunger < 0.8 and a.thirst < 0.8) a.health = @min(1, a.health + days / t.Stock_HEAL_DAYS);
        try stockTick(b, i, dt);
    }
}

test {
    _ = @import("control_test.zig");
}
