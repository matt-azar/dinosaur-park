//! The land part of Dinosaur._hunter_eat, and the goats and pigs of a park.
//! Both species use the native herd senses, pasture, steering and stride.
//! Wild herds, exhibit livestock and scavengers share the same carrion.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const dinos = @import("dinos.zig");
const Batch = dinos.DinoBatch;
const an = park.animals;
const Ground = an.Ground;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const RF = an.RF;
const ACT = an.ACT;
const water = @import("../wildlife/wild_water.zig");
const lurker = @import("../wildlife/lurker.zig");
const flyer_load = @import("../wildlife/flyer_load.zig");
const stalking = @import("stalking.zig");
const chase = @import("chase.zig");
const memory = @import("memory.zig");
const drinking = @import("drinking.zig");
const needs = @import("needs.zig");
const gone = 0.05; // Carcass.GONE, kg
// Keep searches local on large maps. This covers a park exhibit and
// matches the distance livestock will travel for water.
const search_reach = 240;

pub fn forget(d: *an.Dino) void {
    d.target = -1;
    d.skip = -1;
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) & ~(sp.STALKING | sp.AFTER_STOCK));
}

pub fn fallen(d: *an.Dino, p: *dinos.Plan) void {
    const size = 0.4 + 0.6 * d.growth;
    p.meat_kg = 0.5 * p.mass_kg * size * size * size;
    p.dead_s = 0;
    @import("../wildlife/wild_flight.zig").comeDown(d, p, true);
    p.impact.charge = 0;
    p.wild.manual = .{};
    p.wild.foray = -1;
    if (!p.wild.airborne) p.wild.air = .{};
    p.wild.water.bank = -1;
    p.wild.water.target = -1;
    forget(d);
}

pub fn spoil(p: *dinos.Plan, dt: f64, day: f64) void {
    if (p.meat_kg <= 0) return;
    p.dead_s = tm.add(p.dead_s, dt);
    if (p.meat_kg <= gone or p.dead_s > 0.75 * day) p.meat_kg = 0;
}

/// In order of preference. A hunter remembers only a row number. Recheck
/// the row and its ground on every step, including while it eats.
pub const Kind = enum(u8) { dinosaur, livestock, alive, quarry };
pub const Target = struct {
    kind: Kind,
    row: usize,
    x: f64,
    z: f64,
    cell: i32,
    fleeing: bool,
    bulk: f64 = 0,
    health: f64 = 1,
    /// A wound still fresh enough to leave a trail of blood.
    bleeds: bool = false,

    pub fn living(self: Target) bool {
        return self.kind == .alive or self.kind == .quarry;
    }

    /// Its place in the catalog, or a goat's or pig's (`lessons.zig`).
    pub fn species(self: Target, b: *const Batch) u16 {
        if (self.kind == .dinosaur or self.kind == .quarry) return b.plans[self.row].wild.species;
        const records = @import("../survival/reserve_records.zig");
        return if (b.kernel.stockRow(self.row).kind == sp.GOAT) records.goat else records.pig;
    }

    pub fn distance(self: Target, d: *const an.Dino) f64 {
        return an.hyp(d.x - self.x, d.z - self.z);
    }

    fn reach(d: *const an.Dino, p: *const dinos.Plan) f64 {
        return 3.4 * p.growth.scale * p.growth.build * (0.4 + 0.6 * d.growth);
    }

    /// Carcass.EDGE measures a player's reach from the side of the
    /// carcass. A large animal can eat a body without standing on it.
    pub fn mealGap(self: Target, b: *const Batch, d: *const an.Dino) ?f64 {
        if (self.living()) return null;
        const width = if (self.kind == .dinosaur) b.kernel.dinoRow(self.row).girth else 0;
        const gap = @max(0, self.distance(d) - width);
        // In the water a swimmer eats at the end of its snout.
        const wet = lurker.inWater(d) or lurker.wetAt(self.x, self.z);
        if (gap >= if (wet) @max(3 + d.girth, d.head_front + 2) else 3 + d.girth) return null;
        if (if (wet) !water.clearStrike(d, self.x, self.z) else !Ground.now().clear(d.x, d.z, self.x, self.z)) return null;
        return gap;
    }

    /// Whether it can eat this carcass. Living prey is `bite.inReach`.
    pub fn canTouch(self: Target, d: *const an.Dino, p: *const dinos.Plan) bool {
        const limit = if (self.kind == .dinosaur) 6 else reach(d, p) + 2;
        return self.distance(d) < limit and Ground.now().clear(d.x, d.z, self.x, self.z);
    }

    pub fn choose(self: Target, d: *an.Dino, p: *const dinos.Plan) void {
        forget(d);
        const id: f64 = @floatFromInt(self.row);
        if (self.kind == .dinosaur or self.kind == .quarry) {
            d.skip = id;
            if (self.living() and !self.fleeing and self.distance(d) > rushFrom(d, p))
                d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.STALKING);
            return;
        }
        d.target = id;
        var flags = @as(u32, @intFromFloat(d.flags)) | sp.AFTER_STOCK;
        if (self.living() and !self.fleeing and self.distance(d) > rushFrom(d, p)) flags |= sp.STALKING;
        d.flags = @floatFromInt(flags);
    }

    /// From inside this distance a hunter of its kind runs in.
    fn rushFrom(d: *const an.Dino, p: *const dinos.Plan) f64 {
        return stalking.of(p.wild.kind).rush_m + reach(d, p);
    }

    fn run(d: *an.Dino) void {
        d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) & ~sp.STALKING);
    }

    pub fn rush(self: Target, d: *an.Dino, p: *const dinos.Plan) void {
        if (!d.has(sp.STALKING)) return;
        if (stalking.spent(self, d, p) or self.fleeing and stalking.trails(self, d, p)) return;
        if (self.fleeing or self.distance(d) < rushFrom(d, p)) run(d);
    }

    /// Only a change of phase needs a neighborhood query. A hunter
    /// joining an active rush skips the stalk. When one accelerates,
    /// its companions closing in on this prey start running too.
    pub fn rally(self: Target, b: *Batch, d: *an.Dino) void {
        if (!self.living()) return;
        const creeping = d.has(sp.STALKING);
        var near = b.kernel.index.near(d.x, d.z, 60);
        while (near.next()) |e| {
            if (e.kind() != sp.DINO or e.flags & (sp.CARRIED | sp.DEAD | sp.GONE) != 0) continue;
            const other = b.kernel.dinoRow(e.row());
            // One of a pack that lies in wait lets the others drive the prey to it.
            if (other == d or other.state != an.DS.DS_HUNT or other.has(sp.STALKING) == creeping or
                d.target != other.target or d.skip != other.skip or an.hyp(other.x - d.x, other.z - d.z) > 60) continue;
            if (creeping) {
                if (!stalking.waits(b, d, self)) run(d);
                return;
            }
            if (stalking.waits(b, other, self)) continue;
            run(other);
            b.plans[e.row()].timer = 0;
        }
    }

    /// Ends the stalk and starts the rush.
    pub fn spring(self: Target, b: *Batch, d: *an.Dino, p: *dinos.Plan) void {
        run(d);
        p.timer = 0;
        self.rally(b, d);
    }

    /// The stalk lasts up to `stalking.patience`. Its time does not consume
    /// the separate clock of the chase (`chase.toll`), and making contact
    /// restarts that. The stalking flag and the active clock survive saves.
    pub fn pursue(self: Target, b: *Batch, d: *an.Dino, p: *dinos.Plan, dt: f64) void {
        const creeping = d.has(sp.STALKING);
        p.timer = tm.add(p.timer, if (creeping) dt else dt * chase.toll(b, d, p, self));
        if (!creeping or stalking.of(p.wild.kind).pack and stalking.waits(b, d, self)) return;
        if (p.timer >= stalking.of(p.wild.kind).patience_s) run(d) else self.rush(d, p);
        if (!d.has(sp.STALKING)) self.spring(b, d, p);
    }

    /// Dinosaur.bite and Stock.take_damage. A second hunter this tick
    /// sees the same carcass, so the meat is assigned only once.
    pub fn bite(self: Target, batch: *Batch, d: *an.Dino, p: *const dinos.Plan, dt: f64) bool {
        if (harm(batch, self.row, p.attack * (0.4 + 0.6 * d.growth) * dt, p.wild.species)) {
            memory.note(batch, memory.hunter(batch, p), .prey, self.x, self.z, memory.caught);
            @import("lessons.zig").won(batch, d, self.species(batch));
            return true;
        }
        // A grown goat rears and kicks the hunter.
        @import("strike.zig").provokeStock(batch, self.row, d.x, d.z);
        return false;
    }

    /// Carcass.take: debit only the kilograms actually swallowed. The
    /// other eater at the same kill can take at most the remainder.
    pub fn eat(self: Target, batch: *Batch, d: *an.Dino, p: *dinos.Plan, dt: f64) bool {
        const carcass = self.kind == .dinosaur;
        const meat = if (carcass) &batch.plans[self.row].meat_kg else &batch.stock.extra[self.row].meat_kg;
        const stomach = p.food_kg * (0.25 + 0.75 * d.growth) * @max(0.01, d.meal);
        const seconds: f64 = if (carcass) needs.carcass_s else needs.meat_s;
        const kg = @min(meat.*, stomach * @min(dt / seconds, d.hunger));
        meat.* -= kg;
        if (batch.ecology.species.len > 0) {
            const def = &batch.ecology.species[p.wild.species];
            if (def.aquatic or def.fisher) p.wild.water.balance = @max(-p.food_kg * (0.25 + 0.75 * d.growth), p.wild.water.balance - kg);
        }
        d.hunger = @max(0, d.hunger - kg / stomach);
        return meat.* <= gone or d.hunger <= 0.02;
    }
};

/// For `lookup`: prey or carrion on any ground, in the water too. The
/// caller checks that it can be reached.
pub const any: i32 = -2;

pub fn lookup(batch: *Batch, row: usize, stock: bool, region: i32) ?Target {
    const k = batch.kernel;
    const g = Ground.now();
    var kind: Kind = .dinosaur;
    var x: f64 = undefined;
    var z: f64 = undefined;
    var fleeing = false;
    var bulk: f64 = 0;
    var health: f64 = 1;
    var bleeds = false;
    if (stock) {
        const a = k.stockAt(@intCast(row)) orelse return null;
        if (a.has(SF.SF_GONE) or flyer_load.aloft(batch, true, row)) return null;
        kind = if (a.has(SF.SF_DEAD)) .livestock else .alive;
        if (kind == .livestock and batch.stock.extra[row].meat_kg <= gone) return null;
        x = a.x;
        z = a.z;
        fleeing = a.state == ST.ST_FLEE;
        health = a.health;
        bleeds = batch.stock.bodies[row].wound.bleed_s > 0;
    } else {
        const other = k.dinoAt(@intCast(row)) orelse return null;
        if (other.has(sp.CARRIED) or batch.plans[row].wild.airborne or flyer_load.aloft(batch, false, row)) return null;
        if (other.has(sp.DEAD)) {
            if (batch.plans[row].meat_kg <= gone) return null;
        } else {
            if (batch.ecology.species.len == 0) return null;
            kind = .quarry;
            fleeing = other.state == an.DS.DS_FLEE or other.state == an.DS.DS_DEFEND;
            health = other.health;
            bleeds = batch.plans[row].wound.bleed_s > 0;
            bulk = batch.ecology.species[batch.plans[row].wild.species].bulk * (0.4 + 0.6 * other.growth);
        }
        x = other.x;
        z = other.z;
    }
    const at = g.m.cellOf(x, z);
    if (region == any) {
        if (!g.m.inBounds(at.x, at.z)) return null;
    } else if (region < 0 or g.m.regionOf(at.x, at.z) != region) return null;
    return .{ .row = row, .kind = kind, .x = x, .z = z, .cell = @intCast(g.m.index(at.x, at.z)), .fleeing = fleeing, .bulk = bulk, .health = health, .bleeds = bleeds };
}

pub fn current(batch: *Batch, d: *const an.Dino, region: i32) ?Target {
    if (d.target >= 0) return lookup(batch, @intFromFloat(d.target), true, region);
    if (d.skip >= 0) return lookup(batch, @intFromFloat(d.skip), false, region);
    return null;
}

pub fn nearest(batch: *Batch, d: *const an.Dino, p: *const dinos.Plan, region: i32) ?Target {
    if (batch.ecology.species.len != 0) return @import("hunting_select.zig").pick(batch, d, p, region);
    var best: ?Target = null;
    var distance = std.math.inf(f64);
    var near = batch.kernel.index.near(d.x, d.z, search_reach);
    while (near.next()) |entry| {
        const stock = entry.kind() != sp.DINO;
        if (!stock and !batch.kernel.dinoRow(entry.row()).has(sp.DEAD)) continue;
        const t = lookup(batch, entry.row(), stock, region) orelse continue;
        if (t.living() and (p.attack <= 0 or d.hunt_rest > 0)) continue;
        if (std.mem.findScalar(i32, &p.refused, t.cell) != null) continue;
        const dist = t.distance(d);
        if (dist > search_reach) continue;
        if (best) |old| {
            if (@backingInt(t.kind) > @backingInt(old.kind) or (t.kind == old.kind and dist >= distance)) continue;
        }
        best = t;
        distance = dist;
    }
    return best;
}

/// Stock.take_damage. A hunter's bite names its species for the journal.
/// Any other blow (a herbivore's kick) is a plain death, never a meal.
pub fn harm(batch: *Batch, row: usize, amount: f64, hunter: ?u8) bool {
    const a = batch.kernel.stockRow(row);
    const species = batch.stock.kinds[@intFromFloat(a.kind)];
    @import("../wildlife/stock_body.zig").hurt(batch, row, amount / (species.hp * (0.4 + 0.6 * a.growth)));
    if (hunter != null) memory.attackedStock(batch, a, a.health <= 0);
    if (a.health > 0) {
        // A wound wakes a sleeping played animal.
        const manual = &batch.stock.social[row].manual;
        if (amount > 0 and manual.action == .rest) manual.* = .{};
        return false;
    }
    const records = @import("../survival/reserve_records.zig");
    if (hunter) |by| records.prey(batch, by, if (a.kind == sp.GOAT) records.goat else records.pig) else records.death(batch, .killed);
    perish(batch, row, a, false);
    batch.kernel.scareNear(a.x, a.y, a.z, 30, 6);
    return true;
}

pub fn perish(batch: *Batch, id: usize, a: *an.Stock, starved: bool) void {
    const full = @import("dino_damage.zig").stockMeat(batch, a);
    const extra = &batch.stock.extra[id];
    extra.meat_kg = if (starved) full * 0.6 else full;
    extra.dead_s = 0;
    a.health = 0;
    a.speed = 0;
    batch.stock.social[id].manual = .{};
    a.put(SF.SF_DEAD, true);
    a.put(SF.SF_HEAD_DOWN, false);
    batch.kernel.giveUp(id, a);
}

/// A released goat or pig stands still this long while the feeder's lift
/// cage carries it up and opens (presentation/feeder_lift.zig).
pub const lift_hold_s = 4.6;

/// Livestock._step works its feeder timers about once a second. Clear
/// expired rows before building the index so no animal can chase the next
/// occupant of a reused row. Each feeder sees earlier releases this tick.
pub fn supply(batch: *Batch, tick: u64, dt: f64) !u64 {
    const stock = &batch.stock;
    const k = batch.kernel;
    const g = Ground.now();
    stock.acc = tm.add(stock.acc, dt);
    const updating = stock.acc >= 1;
    const elapsed = stock.acc;
    if (updating) stock.acc = 0;
    const count = updating and stock.feeders.len > 0;
    const alloc = park.storage.host.allocator;
    var regions: std.AutoHashMapUnmanaged(i32, u32) = .empty;
    defer regions.deinit(alloc);
    var living: u32 = 0;
    for (0..stock.slots) |id| {
        if (k.s_live[id] == 0) continue;
        const a = k.stockRow(id);
        if (a.has(SF.SF_DEAD)) {
            if (@import("animal_carrion.zig").livestock(batch, id, dt, updating)) try stock.remove(id);
        } else if (count) {
            living += 1;
            const region = g.regionOf(a.x, a.z);
            try regions.put(alloc, region, (regions.get(region) orelse 0) + 1);
        }
    }
    if (!count) return 0;
    const limit = if (k.env.reserve) living + @as(u32, @intCast(@import("../wildlife/stock_birth.zig").census(batch).room())) else 1000;
    var released: u64 = 0;
    for (stock.feeders, 0..) |*f, i| {
        if (!f.on or f.cell < 0) {
            f.paused = false;
            continue;
        }
        const cx = @rem(f.cell, g.n());
        const cz = @divTrunc(f.cell, g.n());
        const r = g.regionAt(cx, cz);
        if (r < 0) continue;
        const n = regions.get(r) orelse 0;
        if (f.high > 0 and n >= f.high) f.paused = true else if (n <= f.low or f.high == 0) f.paused = false;
        if (f.paused) {
            f.left_s = @min(f.left_s, 8);
            continue;
        }
        if (living >= limit) continue;
        f.left_s -= elapsed;
        if (f.left_s > 0) continue;
        var rng = park.rng.at(park.world.get().seed, i, tick, 0x66656564);
        const kind: usize = if (rng.below(2) == 0) sp.GOAT else sp.PIG;
        const species = stock.kinds[kind];
        var a = an.defaultStock();
        a.kind = @floatFromInt(kind);
        a.put(SF.SF_MALE, rng.float() < 0.5);
        // Inside the lift cage, which is nearly a cell wide.
        const spread = @min(0.25, g.cell() * 0.15);
        a.x = g.center(cx) + rng.range(-spread, spread);
        a.z = g.center(cz) + rng.range(-spread, spread);
        a.y = g.roadY(a.x, a.z);
        a.heading = rng.range(0, 2 * std.math.pi);
        // Drawn standing where it is let out, not sliding in from the origin.
        a.px = a.x;
        a.py = a.y;
        a.pz = a.z;
        a.pheading = a.heading;
        a.life = rng.range(species.life_min, species.life_max);
        a.side = if (rng.float() < 0.5) 1 else -1;
        a.think = lift_hold_s + rng.range(0, 0.5);
        a.region = @floatFromInt(r);
        stock.counter = try std.math.add(u32, stock.counter, 1);
        a.number = @floatFromInt(stock.counter);
        const id = try stock.add(a, .{});
        stock.social[id].source_lot = f.lot;
        try regions.put(alloc, r, n + 1);
        f.left_s = k.tune.Game_DAY_LENGTH * 0.25;
        f.released += 1;
        living += 1;
        released += 1;
    }
    return released;
}

const routines = @import("../wildlife/stock_routine.zig");
const daily = @import("../wildlife/stock_day.zig");
pub const Herd = struct {
    batch: *Batch,
    searches: usize = dinos.route_budget,

    // headFor and the stride each request a plan when a straight line
    // closes. Take the same cell route as the dinosaurs, then let stock
    // steering cut the safe corners.
    pub fn plan(self: *Herd, id: usize, a: *an.Stock) !void {
        const k = self.batch.kernel;
        const g = Ground.now();
        if (self.searches == 0 or !k.ok(a, a.x, a.z) or !k.ok(a, a.goal_x, a.goal_z)) return k.giveUp(id, a);
        self.searches -= 1;
        const from = g.m.index(g.cellOf(a.x), g.cellOf(a.z));
        const to = g.m.index(g.cellOf(a.goal_x), g.cellOf(a.goal_z));
        const path = try self.batch.search.find(g.m, .dinosaur, @intCast(from), @intCast(to), 1);
        if (@as(f64, @floatFromInt(path.len)) > k.tune.Stock_ROUTE_MOST) return k.giveUp(id, a);
        // Reuse the widened indices. The stock walker copies its waypoints
        // immediately and never retains a view of this scratch list.
        try self.batch.stock_path.resize(park.storage.host.allocator, path.len);
        const ids = self.batch.stock_path.items;
        for (ids, path) |*dst, src| dst.* = src;
        _ = k.setRoute(id, a, ids);
    }

    fn keepOff(self: *Herd, id: usize, a: *an.Stock) !bool {
        const act = self.batch.kernel.keepClear(id, a);
        if (act & ACT.ACT_PLAN != 0) try self.plan(id, a);
        return act != ACT.ACT_NONE;
    }

    pub fn go(self: *Herd, id: usize, a: *an.Stock, x: f64, z: f64, trot: bool, next: u32) !bool {
        const result = self.batch.kernel.headFor(id, a, x, z, trot);
        if (result == 0) return false;
        if (result == 2) try self.plan(id, a);
        if (!a.has(SF.SF_GOAL)) return false;
        a.state = @floatFromInt(next);
        return true;
    }

    fn choose(self: *Herd, rec: []const f64, tick: u64) !void {
        const id: usize = @intFromFloat(rec[@backingInt(an.Rec.R_ROW)]);
        const flags: u32 = @intFromFloat(rec[@backingInt(an.Rec.R_FLAGS)]);
        const dt = rec[@backingInt(an.Rec.R_T)];
        const k = self.batch.kernel;
        const a = k.stockRow(id);
        // One in a Deinosuchus's jaws can still die of thirst there.
        const held = self.batch.stock.social[id].manual.action == .held;
        if (held and flags & (RF.RF_OLD | RF.RF_DIED) == 0) return;
        if (flags & RF.RF_OFF_MAP != 0 and !held) {
            // The land herd cannot navigate water. A played pig can swim.
            if (a.has(SF.SF_CONTROLLED) and @import("animal_control.zig").swimming(a)) return;
            // Retire it on the next index rebuild. No meat off the map.
            @import("../survival/reserve_records.zig").death(self.batch, .other);
            perish(self.batch, id, a, false);
            self.batch.stock.extra[id].meat_kg = 0;
            return;
        }
        if (flags & (RF.RF_OLD | RF.RF_DIED) != 0) {
            const starved = flags & RF.RF_DIED != 0 and flags & RF.RF_DIED_THIRST == 0 and a.hunger >= 1;
            @import("../survival/reserve_records.zig").death(self.batch, if (flags & RF.RF_OLD != 0) .old_age else if (flags & RF.RF_DIED_THIRST != 0) .thirst else if (starved) .starved else .other);
            return perish(self.batch, id, a, starved);
        }
        if (a.has(SF.SF_CONTROLLED)) return;
        const sim = self.batch.ecology.species.len != 0;
        if (sim) {
            const data = &self.batch.stock.social[id];
            data.tussle_cool = tm.down(data.tussle_cool, dt);
            data.pastime_cool = tm.down(data.pastime_cool, dt);
            if (try routines.defend(self, id, a, rec, dt)) return;
        }
        if (flags & RF.RF_HUNTER != 0) {
            a.threat_x = rec[@backingInt(an.Rec.R_HUNTER_X)];
            a.threat_z = rec[@backingInt(an.Rec.R_HUNTER_Z)];
            a.put(SF.SF_THREAT, true);
            a.scare_t = 2;
            a.hops = 0;
        }
        if (a.scare_t > 0) {
            a.state = ST.ST_FLEE;
            a.put(SF.SF_HEAD_DOWN, false);
            return k.giveUp(id, a);
        }
        if (a.state == ST.ST_FLEE) a.state = ST.ST_GRAZE;
        if (sim and flags & RF.RF_UNEASY != 0) {
            const x = rec[@backingInt(an.Rec.R_HUNTER_X)];
            const z = rec[@backingInt(an.Rec.R_HUNTER_Z)];
            // With nowhere to go from a calm one, it gets on with its day.
            if (if (flags & RF.RF_CALM != 0) try daily.giveWay(self, id, a, x, z) else daily.uneasy(self.batch, id, a, x, z)) return;
        }
        if (sim and a.state == ST.ST_BUTT) return;
        if (sim and @import("../wildlife/stock_rest.zig").first(self, id, a)) {
            // Even so it gets up for what is about to tread on it.
            if (flags & RF.RF_DINO_NEAR != 0 and try self.keepOff(id, a)) return;
            _ = try @import("../wildlife/stock_traffic.zig").avoid(self, id, a, flags, dt, tick);
            return;
        }
        if (sim and try routines.follow(self, id, a)) return;
        const dry = if (sim) needs.stockThirst(self.batch, a) else @max(0, a.thirst - 0.55);
        if ((dry > 0 or a.state == ST.ST_DRINK) and flags & RF.RF_BY_WATER != 0 and
            (a.state == ST.ST_DRINK or !sim or try @import("waterside.zig").arriveStock(self, id)))
        {
            k.giveUp(id, a);
            a.put(SF.SF_HEAD_DOWN, true);
            if (sim) self.batch.stock.social[id].rest = 0;
            drinking.stock(self.batch, id, dt);
            a.state = if (a.thirst <= 0.02) ST.ST_GRAZE else ST.ST_DRINK;
            if (sim and a.thirst <= 0.02 and drinking.foul(a.x, a.z) < drinking.bad) memory.drankAt(self.batch, memory.livestock(a), a.x, a.z);
            return;
        }
        const g = Ground.now();
        // It minds a dinosaur close by before a drink that can wait.
        const crowded = flags & RF.RF_DINO_NEAR != 0;
        const can_wait = sim and a.thirst <= 0.55;
        if (crowded and can_wait and try self.keepOff(id, a)) return;
        if (sim) {
            var look = park.rng.at(park.world.get().seed, @intFromFloat(a.number), tick, 0x7468697273);
            if ((a.state == ST.ST_WATER or daily.waits(self.batch, id, a) or needs.looks(dry, &look)) and try daily.water(self, id, a, flags, dt, dry)) return;
        } else if (a.thirst > 0.55) {
            if (a.state == ST.ST_WATER and a.has(SF.SF_GOAL)) return;
            const bank = k.bank(.{
                .x = a.x,
                .z = a.z,
                .region = @intFromFloat(a.region),
                .reach = k.tune.Stock_WATER_REACH,
                .spread = @intFromFloat(a.number),
            });
            if (bank >= 0) {
                const x = g.center(@intCast(@rem(bank, g.n())));
                const z = g.center(@intCast(@divTrunc(bank, g.n())));
                if (try self.go(id, a, x, z, a.thirst > 0.8, ST.ST_WATER)) return;
            }
        }
        if (crowded and !can_wait and try self.keepOff(id, a)) return;
        if (sim and try @import("../wildlife/stock_traffic.zig").avoid(self, id, a, flags, dt, tick)) return;
        if (sim and try daily.lead(self, id, a, flags, dt, tick)) return;
        if (sim and try routines.rejoin(self, id, a, flags, dt)) return;
        if (a.has(SF.SF_GOAL)) return;
        if (flags & RF.RF_CROWDED != 0) {
            const act = k.makeRoom(id, a);
            if (act & ACT.ACT_PLAN != 0) try self.plan(id, a);
            if (act & ACT.ACT_MASK == ACT.ACT_MOVED) return;
        }
        var rng = park.rng.at(park.world.get().seed, @intFromFloat(a.number), tick, 0x68657264);
        if (sim) return daily.graze(self, id, a, flags, &rng, dt, tick);
        a.state = ST.ST_GRAZE;
        a.put(SF.SF_HEAD_DOWN, true);
        const bare = k.eat(a, dt / k.tune.Game_DAY_LENGTH) >= 2;
        const hungry = bare and a.hunger > 0.4;
        if (!hungry and rng.float() > 0.1) return;
        const reach: f64 = if (hungry) 16 else 4;
        for (0..5) |_| {
            const x = a.x + rng.range(-reach, reach);
            const z = a.z + rng.range(-reach, reach);
            if (!k.ok(a, x, z) or k.grass().at(g, g.cellOf(x), g.cellOf(z)) <= 0) continue;
            if (try self.go(id, a, x, z, false, if (hungry) ST.ST_FORAGE else ST.ST_MOVE)) return;
        }
    }
};

pub fn move(batch: *Batch, tick: u64, dt: f64) !void {
    const k = batch.kernel;
    const day: u64 = @intFromFloat(k.tune.Game_DAY_LENGTH * @import("../../integration/clock.zig").HZ);
    const date = if (k.env.reserve) @import("../survival/reserve.zig").daytimeTick(tick, @max(1, day)) else tick;
    const weather = @import("../../world/weather.zig");
    k.pasture.clock += dt * weather.growthRate(date, @max(1, day));
    // Whole calendar days count. A reserve's are longer by the night.
    if (weather.rainy(date, @max(1, day))) k.pasture.rain += if (k.env.reserve)
        dt * k.tune.Game_DAY_LENGTH / @import("../survival/reserve.zig").cycle_s(k.tune.Game_DAY_LENGTH)
    else
        dt;
    for (k.d_live, 0..) |live, id| {
        if (live == 0) continue;
        // `wary` for a carnivore that is not hunting, as for the dinosaurs.
        k.dino_shows.items[id] = if (@import("behavior.zig").state(k.dinoRow(id)) == .hunt) stalking.shows(batch, id) else @import("wary.zig").shows(batch, id);
    }
    k.stockSense(dt);
    if (k.stock.used == 0) return;
    var herd: Herd = .{ .batch = batch };
    const records = k.recs.slice();
    const count = records.len / an.REC_W;
    const start = dinos.firstDue(tick, count);
    for (0..count) |index| {
        const i = if (start + index < count) start + index else start + index - count;
        try herd.choose(records[i * an.REC_W ..][0..an.REC_W], tick);
    }
    @import("../wildlife/stock_traffic.zig").watch(batch, dt);
    k.stockMove(dt);
    const plans = k.plans.slice();
    const offset = dinos.firstDue(tick, plans.len / 2);
    for (0..plans.len / 2) |index| {
        const i = if (offset + index < plans.len / 2) offset + index else offset + index - plans.len / 2;
        if (plans[2 * i + 1] != 1) continue;
        const id: usize = @intCast(plans[2 * i]);
        try herd.plan(id, k.stockRow(id));
    }
}

test {
    _ = @import("hunting_test.zig");
    _ = @import("stalking_test.zig");
    _ = @import("prey_test.zig");
    _ = @import("wary_test.zig");
}
