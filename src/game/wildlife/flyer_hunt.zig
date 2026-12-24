//! A Quetzalcoatlus that hunts from the air (Matt, 2026-12-24: "Make the
//! mechanics of swooping and picking up prey and then returning to its nest
//! realistic"). It dives on small living prey, takes it in its beak and
//! carries it off, in a reserve, inside its exhibit and on its forays out
//! of it.
//!
//! What it does with the catch goes by its weight. A kid, a piglet or a
//! hatchling it takes straight to its refuge, holds down and bites. Heavier
//! prey could hurt it there, so it climbs and lets go over open ground,
//! then lands beside the body. A carcass light enough to lift it takes to
//! the refuge before it eats. The refuge is its exhibit on a foray, its own
//! nest, its young, or the best crag around.
//!
//! It flies by its velocity here (`Stray.free`), kept in `Flight` as the
//! played flyer's is, and shares the turn of the dive and the grab with it
//! (`rotateToward`, `closest`, `grab_reach`).
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const DS = an.DS;
const ai = @import("../dinosaurs/behavior.zig");
const Routine = ai.Routine;
const hunting = @import("../dinosaurs/hunting.zig");
const Target = hunting.Target;
const flight = @import("wild_flight.zig");
const load = @import("flyer_load.zig");
const lurker = @import("lurker.zig");
const strike = @import("../dinosaurs/strike.zig");
const chase = @import("../dinosaurs/chase.zig");
const site = @import("../dinosaurs/nest_site.zig");
const safe = @import("../dinosaurs/safe_prey.zig");
const tired = @import("../dinosaurs/rest.zig");
const eco = @import("../dinosaurs/ecology.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const V = @Vector(3, f64);

/// Its beak closes on what passes within this many meters of it.
pub const grab_reach = 2.2;
/// How fast it bends its dive toward the prey, radians a second.
pub const dive_turn = 2.2;

/// Meters above the ground it flies at to its prey, and how steep the dive
/// is, height over distance.
const approach_m = 20.0;
const slope = 0.45;
/// Meters a second: cruising, diving, and climbing unburdened.
const cruise = 14.0;
const dive = 19.0;
const climb = 5.0;
/// Awake prey sees it coming from this near, meters.
const alarm_m = 18.0;
/// Up to this share of its own weight the catch can't hurt it much on the
/// ground: it lands with it alive.
const light = 0.12;
/// It lets heavier prey go from this high, meters: three times what kills.
const drop_m = 40.0;
/// Seconds it looks for a place to drop it before it lands with it instead,
/// and at the most for a dive and for a flight to land.
const drop_s = 60.0;
const stoop_s = 30.0;
const glide_s = 90.0;
/// A refuge has to be this far off to be worth carrying a meal to.
const worth_m = 36.0;

// --- Flight ----------------------------------------------------------------

pub fn rotateToward(v: V, aim: V, most: f64) V {
    const speed = @sqrt(@reduce(.Add, v * v));
    const aim_len = @sqrt(@reduce(.Add, aim * aim));
    if (speed < 1e-6 or aim_len < 1e-6) return v;
    const a = v / @as(V, @splat(speed));
    const b = aim / @as(V, @splat(aim_len));
    const cos = std.math.clamp(@reduce(.Add, a * b), -1, 1);
    const angle = std.math.acos(cos);
    if (angle <= most) return b * @as(V, @splat(speed));
    // Turn by `most` in the plane of the two directions.
    var side = b - a * @as(V, @splat(cos));
    const side_len = @sqrt(@reduce(.Add, side * side));
    if (side_len < 1e-9) return v;
    side /= @as(V, @splat(side_len));
    const out = a * @as(V, @splat(@cos(most))) + side * @as(V, @splat(@sin(most)));
    return out * @as(V, @splat(speed));
}

/// How near a point the way from `from` to `to` passes.
pub fn closest(from: [3]f64, to: [3]f64, point: [3]f64) f64 {
    const ab = V{ to[0] - from[0], to[1] - from[1], to[2] - from[2] };
    const ap = V{ point[0] - from[0], point[1] - from[1], point[2] - from[2] };
    const len = @reduce(.Add, ab * ab);
    const t = if (len > 1e-9) std.math.clamp(@reduce(.Add, ap * ab) / len, 0, 1) else 0;
    const off = ap - ab * @as(V, @splat(t));
    return @sqrt(@reduce(.Add, off * off));
}

/// Where its beak is.
pub fn bill(b: *const Batch, i: usize) [3]f64 {
    const d = b.kernel.dinoRow(i);
    const at = load.beak(d, &b.plans[i]);
    return .{ d.x + @sin(d.heading) * at.ahead, d.y - at.low, d.z + @cos(d.heading) * at.ahead };
}
/// The middle of an animal, where the beak closes.
pub fn middle(b: *const Batch, stock: bool, row: usize) [3]f64 {
    const at = load.at(b, stock, row);
    return .{ at.x, at.y + 0.7 * load.back(b, stock, row), at.z };
}

/// Off the ground with a leap, the way it faces.
fn leap(self: *Routine, why: eco.Stray, goal: i32) void {
    const p = self.plan;
    const d = self.d;
    const w = &p.wild;
    w.airborne = true;
    w.air = .{
        .stray = why,
        .goal = goal,
        .span = 3,
        .x = 6 * @sin(d.heading),
        .z = 6 * @cos(d.heading),
        .top = 4,
        .away = w.air.away,
        .check = w.air.check,
        .rest = w.air.rest,
    };
    d.lease = 0;
    d.speed = 6;
    tired.launch(p);
    p.route.clear();
    self.turn.batch.kernel.footwork.items[self.id] = .{};
}

/// One step with this course (level, any length), climb rate and speed. It
/// turns, speeds up and climbs no faster than such an animal could.
fn steer(self: *Routine, course: [2]f64, rise: f64, speed: f64, turn: f64, dt: f64) void {
    const d = self.d;
    const a = &self.plan.wild.air;
    const m = self.g.m;
    const now = std.math.hypot(a.x, a.z);
    const quick = now + std.math.clamp(speed - now, -7 * dt, 5 * dt);
    const heading = if (now > 0.1) std.math.atan2(a.x, a.z) else d.heading;
    const off = if (std.math.hypot(course[0], course[1]) > 0.01) park.map.wrapPi(std.math.atan2(course[0], course[1]) - heading) else 0;
    const by = std.math.clamp(off, -turn * dt, turn * dt);
    const face = park.map.wrapPi(heading + by);
    a.x = quick * @sin(face);
    a.z = quick * @cos(face);
    a.top += std.math.clamp(rise - a.top, -14 * dt, @as(f64, if (a.top < 0) 14 else 8) * dt);
    // It banks for the turn, as far as the turn's pull asks for.
    const bank = std.math.clamp(std.math.atan(by / @max(dt, 1e-3) * quick / 9.8), -1, 1);
    a.y += std.math.clamp(bank - a.y, -2.5 * dt, 2.5 * dt);
    advance(self, m, dt);
}

fn advance(self: *Routine, m: *const park.map.Map, dt: f64) void {
    const d = self.d;
    const a = &self.plan.wild.air;
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    d.x = std.math.clamp(d.x + a.x * dt, 0, edge);
    d.z = std.math.clamp(d.z + a.z * dt, 0, edge);
    d.y += a.top * dt;
    const floor = load.surface(m, d.x, d.z);
    if (d.y < floor) {
        d.y = floor;
        a.top = @max(0, a.top);
    }
    if (std.math.hypot(a.x, a.z) > 0.5) d.heading = std.math.atan2(a.x, a.z);
    d.speed = std.math.hypot(a.x, a.z);
    d.lease = 0;
    a.elapsed += dt;
    // The legs come down and the wings beat hard as the ground comes near
    // (`wild_wings.flight`), not in a dive that ends in a grab.
    a.span = a.elapsed + if (a.stray == .glide) @max(0.01, (d.y - floor) / 3) else 6;
}

/// The highest ground on its way over the next seconds.
fn ahead(self: *const Routine, seconds: f64) f64 {
    const d = self.d;
    const a = &self.plan.wild.air;
    const m = self.g.m;
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    var top = load.surface(m, d.x, d.z);
    for (1..5) |n| {
        const t = seconds * @as(f64, @floatFromInt(n)) / 4;
        top = @max(top, load.surface(m, std.math.clamp(d.x + a.x * t, 0, edge), std.math.clamp(d.z + a.z * t, 0, edge)));
    }
    return top;
}

/// How fast it climbs and cruises with what it carries.
fn lift(self: *const Routine) f64 {
    return climb * (1 - load.burden(self.turn.batch, self.id));
}
fn pace(self: *const Routine) f64 {
    return cruise * (1 - 0.4 * load.burden(self.turn.batch, self.id));
}
/// The climb rate that takes it to this height, at most `up`.
fn toward(self: *const Routine, height: f64, up: f64) f64 {
    return std.math.clamp((height - self.d.y) * 0.8, -6, up);
}

/// One step of flight on the hunt.
pub fn fly(self: *Routine, dt: f64) !void {
    self.plan.timer = tm.add(self.plan.timer, dt);
    switch (self.plan.wild.air.stray) {
        .stoop => try stoop(self, dt),
        .lift => haul(self, dt),
        else => try glide(self, dt),
    }
}

// --- The dive --------------------------------------------------------------

fn stockOf(t: Target) bool {
    return t.kind == .alive or t.kind == .livestock;
}
/// Remembers the prey without a stalk: it is in the air.
fn mark(d: *an.Dino, stock: bool, row: usize) void {
    hunting.forget(d);
    if (stock) {
        d.target = @floatFromInt(row);
        d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.AFTER_STOCK);
    } else d.skip = @floatFromInt(row);
}
const Prey = struct { stock: bool, row: usize };
/// What it dives on or let fall, wherever that is now.
fn quarry(self: *const Routine) ?Prey {
    const d = self.d;
    const k = self.turn.batch.kernel;
    if (d.target >= 0) {
        const row: usize = @intFromFloat(d.target);
        const a = k.stockAt(@intCast(row)) orelse return null;
        return if (a.has(SF.SF_GONE)) null else .{ .stock = true, .row = row };
    }
    if (d.skip < 0) return null;
    const row: usize = @intFromFloat(d.skip);
    const o = k.dinoAt(@intCast(row)) orelse return null;
    return if (o.has(sp.CARRIED | sp.GONE)) null else .{ .stock = false, .row = row };
}

fn covered(self: *const Routine, x: f64, z: f64) bool {
    const m = self.g.m;
    const c = m.cellOf(x, z);
    return !m.inBounds(c.x, c.z) or m.treeAt(c.x, c.z) != 0 or m.isBuilt(c.x, c.z);
}

/// Whether it can take this prey from the air: small, alive, in the open.
pub fn suits(self: *const Routine, prey: Target) bool {
    return prey.living() and !covered(self, prey.x, prey.z) and load.of(self.turn.batch, self.id) == null and
        load.liftable(self.turn.batch, self.id, stockOf(prey), prey.row);
}

/// Takes off after it.
pub fn begin(self: *Routine, prey: Target) void {
    ai.pause(self.plan, self.d, .patrol, 0);
    leap(self, .stoop, prey.cell);
    mark(self.d, stockOf(prey), prey.row);
    self.turn.stats.hunts += 1;
}

fn stoop(self: *Routine, dt: f64) !void {
    const b = self.turn.batch;
    const p = self.plan;
    const a = &p.wild.air;
    const q = quarry(self) orelse return miss(self);
    if (!load.living(b, q.stock, q.row) or !load.liftable(b, self.id, q.stock, q.row) or p.timer > stoop_s) return miss(self);
    const at = middle(b, q.stock, q.row);
    if (covered(self, at[0], at[2])) return miss(self);
    const m = self.g.m;
    a.goal = @intCast(m.index(self.g.cellOf(at[0]), self.g.cellOf(at[2])));
    const tip = bill(b, self.id);
    const aim = V{ at[0] - tip[0], at[1] - tip[1], at[2] - tip[2] };
    const far = std.math.hypot(aim[0], aim[2]);
    if (far < alarm_m) try startle(self, q);
    const before = tip;
    const diving = a.top < 0 and -aim[1] >= 0.25 * far or -aim[1] >= slope * far;
    if (diving) {
        const v = V{ a.x, a.top, a.z };
        const speed = @sqrt(@reduce(.Add, v * v));
        const next = rotateToward(v, aim, dive_turn * dt);
        const faster = (speed + std.math.clamp(dive - speed, -7 * dt, 8 * dt)) / @max(speed, 1e-3);
        a.x, a.top, a.z = .{ next[0] * faster, next[1] * faster, next[2] * faster };
        a.y *= tm.keep(2, dt);
        advance(self, m, dt);
    } else steer(self, .{ aim[0], aim[2] }, toward(self, ahead(self, 2) + approach_m, climb), cruise, 1.2, dt);
    if (closest(before, bill(b, self.id), at) <= grab_reach) {
        if (try load.take(b, self.id, q.stock, q.row)) return caught(self, q);
        return miss(self);
    }
    // It has gone by.
    if (diving and far < 12 and aim[0] * a.x + aim[2] * a.z < 0) miss(self);
}

/// Awake prey sees it at the last moment and runs.
fn startle(self: *Routine, q: Prey) !void {
    const b = self.turn.batch;
    const d = self.d;
    if (q.stock) {
        if (@import("../dinosaurs/animal_control.zig").stockAsleep(b, q.row)) return;
        an.Animals.alarm(b.kernel.stockRow(q.row), d.x, d.z, 4, 1);
        return;
    }
    const o = b.kernel.dinoRow(q.row);
    switch (ai.state(o)) {
        .sleep, .doze, .flee => return,
        else => {},
    }
    ai.pause(&b.plans[q.row], o, .idle, 0);
    var turn = ai.Turn{ .batch = b, .searches = 1 };
    var routine = Routine.init(&turn, q.row, self.g.regionOf(o.x, o.z), park.world.get().tick);
    _ = try @import("../dinosaurs/herd.zig").fleeFrom(&routine, d.x, d.z);
}

/// It pulls out, lands near and gets its breath back before the next try.
fn miss(self: *Routine) void {
    const d = self.d;
    if (quarry(self)) |q| if (load.living(self.turn.batch, q.stock, q.row)) {
        d.hunt_rest = chase.recovery(self.plan);
    };
    hunting.forget(d);
    toLand(self, spotNear(self, d.x + 2.5 * self.plan.wild.air.x, d.z + 2.5 * self.plan.wild.air.z));
}

fn caught(self: *Routine, q: Prey) void {
    const b = self.turn.batch;
    const p = self.plan;
    p.timer = 0;
    if (load.share(b, self.id, q.stock, q.row) > light) {
        p.wild.air.stray = .lift;
        // It climbs toward home while it is at it.
        p.wild.air.goal = refuge(self, self.d.x, self.d.z) orelse p.wild.air.goal;
        return;
    }
    toLand(self, refuge(self, self.d.x, self.d.z));
}

// --- The drop --------------------------------------------------------------

/// The region prey or a landing has to be in: its exhibit, in one or on the
/// way back to one, else the land it hunts on.
fn home(self: *const Routine) i32 {
    const m = self.g.m;
    const w = &self.plan.wild;
    const penned = !self.turn.batch.kernel.env.reserve and !w.loose and self.plan.home >= 0;
    const cell = if (w.foray >= 0) w.foray else if (penned) self.plan.home else if (self.region >= 0) return self.region else if (w.air.goal >= 0) w.air.goal else return -1;
    return m.regionAt(@rem(cell, m.n), @divTrunc(cell, m.n));
}

fn haul(self: *Routine, dt: f64) void {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    const a = &p.wild.air;
    const held = load.carried(b, self.id) orelse return toLand(self, spotNear(self, d.x, d.z));
    const m = self.g.m;
    const to = self.center(a.goal);
    const dx = to.x - d.x;
    const dz = to.z - d.z;
    // Toward home, then round above it.
    const course = if (std.math.hypot(dx, dz) > 45) [2]f64{ dx, dz } else [2]f64{ dz, -dx };
    steer(self, course, toward(self, ahead(self, 3) + drop_m + 5, lift(self)), pace(self), 0.7, dt);
    if (p.timer > drop_s or !load.living(b, held.stock, held.row)) {
        return toLand(self, refuge(self, d.x, d.z) orelse spotNear(self, d.x, d.z));
    }
    if (d.y - load.surface(m, d.x, d.z) < drop_m) return;
    // Where it would come down, over firm open ground it can land beside.
    const fall = @sqrt(2 * drop_m / 9.8);
    const x = d.x + a.x * fall * 0.75;
    const z = d.z + a.z * fall * 0.75;
    const c = m.cellOf(x, z);
    if (!flight.open(m, c.x, c.z) or m.regionOf(c.x, c.z) != home(self) or d.y - load.surface(m, x, z) < 0.75 * drop_m) return;
    const spot = near(self, x, z, 3) orelse return;
    // Not where it would be driven off its meal.
    if (!safe.accepts(d, safe.around(b, self.id, x, z, null))) return;
    const row = held.row;
    const stock = held.stock;
    if (!load.drop(b, self.id)) return;
    mark(d, stock, row);
    toLand(self, spot);
}

// --- Landing ---------------------------------------------------------------

/// Goes to land at a cell, or where it is if there is none.
fn toLand(self: *Routine, cell: ?i32) void {
    const a = &self.plan.wild.air;
    a.stray = .glide;
    if (cell) |goal| a.goal = goal;
    self.plan.timer = 0;
}

/// Open ground within so many cells of a point, on the land it belongs to,
/// nearest first.
fn near(self: *const Routine, x: f64, z: f64, cells: i64) ?i32 {
    const m = self.g.m;
    const c = m.cellOf(x, z);
    const region = home(self);
    var r: i64 = 0;
    while (r <= cells) : (r += 1) {
        var cz = c.z - r;
        while (cz <= c.z + r) : (cz += 1) {
            var cx = c.x - r;
            while (cx <= c.x + r) : (cx += if (@abs(cz - c.z) == r) 1 else @max(1, 2 * r)) {
                if (flight.open(m, cx, cz) and !m.isBuilt(cx, cz) and (region < 0 or m.regionOf(cx, cz) == region)) return @intCast(m.index(cx, cz));
            }
        }
    }
    return null;
}
fn spotNear(self: *const Routine, x: f64, z: f64) ?i32 {
    return near(self, x, z, 24);
}

fn glide(self: *Routine, dt: f64) !void {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    const a = &p.wild.air;
    const m = self.g.m;
    if (p.timer > glide_s) {
        // Something keeps it from its landing, so it comes down where it is.
        hunting.forget(d);
        return flight.comeDown(d, p, false);
    }
    // What it let fall has come down: it lands beside that.
    if (load.of(b, self.id) == null) if (quarry(self)) |q| if (!load.aloft(b, q.stock, q.row)) {
        const at = load.at(b, q.stock, q.row);
        const to = self.center(a.goal);
        if (an.hyp(to.x - at.x, to.z - at.z) > 9) {
            if (near(self, at.x, at.z, 4)) |spot| a.goal = spot else hunting.forget(d);
        }
    };
    // The ground may have been built on meanwhile.
    if (!flight.open(m, @rem(a.goal, m.n), @divTrunc(a.goal, m.n))) {
        const to = self.center(a.goal);
        if (near(self, to.x, to.z, 12) orelse spotNear(self, d.x, d.z)) |spot| a.goal = spot;
    }
    const to = self.center(a.goal);
    const y = m.roadY(to.x, to.z);
    const dx = to.x - d.x;
    const dz = to.z - d.z;
    const far = std.math.hypot(dx, dz);
    const high = d.y - y;
    if (far > 30 and high < 0.5 * far) {
        // On its way, over whatever lies between.
        const over = ahead(self, 3) + 12;
        const down = y + 0.35 * far;
        return steer(self, .{ dx, dz }, toward(self, @max(over, @min(down, d.y)), lift(self)), pace(self), 1.2, dt);
    }
    if (high > 0.6 * far + 3 and high > 8) {
        // Too high to land from here: round and down.
        return steer(self, if (far > 25) .{ dx + dz, dz - dx } else .{ dz, -dx }, -4.5, 9, 1.1, dt);
    }
    // It brakes with its wings and settles on the spot.
    const speed = std.math.clamp(0.5 * far, 0.6, pace(self));
    const down = -std.math.clamp(high / @max(0.8, far / @max(speed, 1)), 0.6, 5);
    steer(self, .{ dx, dz }, if (d.y - ahead(self, 1) < 1.5 and far > 6) 1 else down, speed, 3, dt);
    if (far > 1.6 or d.y > load.surface(m, d.x, d.z) + 0.6) return;
    try touchDown(self);
}

fn touchDown(self: *Routine) !void {
    const b = self.turn.batch;
    const q = quarry(self);
    const held = load.of(b, self.id);
    if (held == null and q == null) return flight.settle(self, false);
    try resumeWith(self, false, held, q);
}

/// Lands with what it carries, or beside what it let fall, and goes on with
/// that. Any flight can end so: it may have taken off from something.
pub fn landWith(self: *Routine, diverted: bool) !void {
    try resumeWith(self, diverted, load.of(self.turn.batch, self.id).?, null);
}

fn resumeWith(self: *Routine, diverted: bool, held: ?*const load.Load, q: ?Prey) !void {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    const row = if (held) |l| l.row else q.?.row;
    const stock = if (held) |l| l.stock else q.?.stock;
    flight.settle(self, diverted);
    self.region = self.g.regionOf(d.x, d.z);
    if (load.living(b, stock, row)) {
        // It holds it down and bites (`flyer_load`). One that lived through
        // a fall it goes after on foot.
        ai.pause(p, d, .hunt, 0);
    } else ai.pause(p, d, .to_food, 0);
    mark(d, stock, row);
    p.goal = @intCast(self.g.m.index(self.g.cellOf(d.x), self.g.cellOf(d.z)));
}

// --- The refuge ------------------------------------------------------------

/// Where it takes a catch: its exhibit from a foray, its own nest, its young
/// or the best crag around, from (x, z). Null if nowhere is worth the flight.
pub fn refuge(self: *Routine, x: f64, z: f64) ?i32 {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    const m = self.g.m;
    if (p.wild.foray >= 0) return p.wild.foray;
    const region = home(self);
    for (b.ecology.nests.items) |*n| {
        if (n.species != p.wild.species or !@import("../dinosaurs/brood.zig").parent(d, n) or m.region[n.cell] != region) continue;
        const at = self.center(@intCast(n.cell));
        // Beside the eggs, not on them.
        const away = an.hyp(x - at.x, z - at.z);
        if (away < worth_m) return null;
        const step = 7 / away;
        return near(self, at.x + (x - at.x) * step, at.z + (z - at.z) * step, 6) orelse continue;
    }
    if (young(self)) |i| {
        const o = b.kernel.dinoRow(i);
        return if (an.hyp(o.x - x, o.z - z) < worth_m) null else near(self, o.x, o.z, 6);
    }
    const cell = site.crest(b, self.id, x, z, region, null) orelse return null;
    const at = self.center(@intCast(cell));
    return if (an.hyp(at.x - x, at.z - z) < worth_m) null else near(self, at.x, at.z, 4);
}

/// Its nearest child that can't hunt for itself yet.
fn young(self: *const Routine) ?usize {
    const b = self.turn.batch;
    if (self.d.has(sp.MALE)) return null;
    var best: ?usize = null;
    var gap: f64 = site.scout_m;
    var around = b.kernel.index.near(self.d.x, self.d.z, site.scout_m);
    while (around.next()) |e| {
        if (e.kind() != sp.DINO) continue;
        const o = b.kernel.dinoRow(e.row());
        const w = &b.plans[e.row()].wild;
        if (o.has(sp.DEAD | sp.CARRIED | sp.GONE) or o.growth >= 0.5 or w.species != self.plan.wild.species or
            @as(f64, @floatFromInt(w.mother)) != self.d.number or self.g.regionOf(o.x, o.z) != home(self)) continue;
        const away = an.hyp(o.x - self.d.x, o.z - self.d.z);
        if (away >= gap) continue;
        gap = away;
        best = e.row();
    }
    return best;
}

/// Takes a carcass it has just reached away to its refuge if it can lift
/// it, or waits a step to. False if it eats where it is.
pub fn carryOff(self: *Routine, meat: Target) !bool {
    const b = self.turn.batch;
    const d = self.d;
    const p = self.plan;
    if (meat.living() or load.of(b, self.id) != null or !flight.flies(self) or !tired.canLaunch(d, p) or
        p.wild.air.rest > 0 and p.wild.foray < 0 or b.ecology.storm and p.wild.foray < 0) return false;
    const stock = stockOf(meat);
    if (!load.liftable(b, self.id, stock, meat.row)) return false;
    // It looks for a place in a later step, before it starts to eat.
    if (self.turn.searches == 0) return true;
    const goal = refuge(self, d.x, d.z) orelse return false;
    if (!try load.take(b, self.id, stock, meat.row)) return false;
    ai.pause(p, d, .patrol, 0);
    leap(self, .glide, goal);
    return true;
}

test {
    _ = @import("flyer_hunt_test.zig");
}
