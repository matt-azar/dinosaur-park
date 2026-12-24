//! Quetzalcoatlus flight. Hunting away from an exhibit is a round trip.
//! Its home cell and any kill travel with the flyer across a checkpoint.
const std = @import("std");
const park = @import("park");
const tm = park.timers;
const an = park.animals;
const SF = an.SF;
const behavior = @import("../dinosaurs/behavior.zig");
const Routine = behavior.Routine;
const state = behavior.state;
const pause = behavior.pause;
const hunting = @import("../dinosaurs/hunting.zig");
const fish = @import("fishery.zig");
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const Target = hunting.Target;
const tired = @import("../dinosaurs/rest.zig");
const safe = @import("../dinosaurs/safe_prey.zig");
const memory = @import("../dinosaurs/memory.zig");
const Stray = @import("../dinosaurs/ecology.zig").Stray;

fn flies(self: *Routine) bool {
    const defs = self.turn.batch.ecology.species;
    return defs.len != 0 and self.d.growth >= 0.5 and defs[self.plan.wild.species].flies;
}

/// Whether it could take off from danger now.
pub fn ready(b: *const Batch, i: usize) bool {
    const d = b.kernel.dinoRow(i);
    const p = &b.plans[i];
    return b.ecology.species.len != 0 and d.growth >= 0.5 and b.ecology.species[p.wild.species].flies and tired.canLaunch(d, p) and
        p.wild.foray < 0 and !p.wild.airborne and p.wild.air.rest <= 0 and p.wild.manual.action != .held;
}

fn canLeave(self: *Routine) bool {
    const p = self.plan;
    const m = self.g.m;
    return !self.turn.batch.kernel.env.reserve and !p.wild.loose and p.wild.foray < 0 and p.home >= 0 and m.isExhibit(m.regionOf(@rem(p.home, m.n), @divTrunc(p.home, m.n)));
}
fn open(m: *park.map.Map, x: i64, z: i64) bool {
    return m.inBounds(x, z) and m.isWalkable(x, z) and !m.isBridge(x, z) and !m.isWater(x, z) and !m.isRoad(x, z) and !m.isPath(x, z) and m.treeAt(x, z) == 0;
}

fn stray(self: *Routine, why: Stray) ?i32 {
    const m = self.g.m;
    const d = self.d;
    const here = m.cellOf(d.x, d.z);
    var best: ?i32 = null;
    var score: f64 = -1;
    for (0..80) |_| {
        const angle = self.rng.float() * std.math.tau;
        const range = (40 + 120 * @sqrt(self.rng.float())) / self.g.cell();
        const x = here.x + @as(i64, @intFromFloat(@round(@cos(angle) * range)));
        const z = here.z + @as(i64, @intFromFloat(@round(@sin(angle) * range)));
        if (!open(m, x, z)) continue;
        const region = m.regionOf(x, z);
        if (!(m.regionInfo(region) orelse continue).public) continue;
        var points = self.rng.float() * 0.1;
        if (why == .fish) {
            var have: f64 = 0;
            var cap: f64 = 0;
            var pz = @divTrunc(@max(0, z - 4), 8) * 8;
            while (pz <= @min(m.n - 1, z + 4)) : (pz += 8) {
                var px = @divTrunc(@max(0, x - 4), 8) * 8;
                while (px <= @min(m.n - 1, x + 4)) : (px += 8) {
                    const patch: i32 = @intCast(m.index(px, pz));
                    const kg = fish.capacity(patch);
                    cap += kg;
                    have += kg * fish.density(self.turn.batch, patch);
                }
            }
            if (have >= 1) points += have / cap * @min(1, cap / fish.worthwhile);
        }
        if (points > score) {
            best = @intCast(m.index(x, z));
            score = points;
        }
    }
    return best;
}

fn begin(self: *Routine, goal: i32, why: Stray) void {
    const p = self.plan;
    const d = self.d;
    const w = &p.wild;
    const a = &w.air;
    const to = self.center(goal);
    const dist = an.hyp(to.x - d.x, to.z - d.z);
    const scale = p.growth.build * (0.4 + 0.6 * d.growth);
    const m = self.g.m;
    w.airborne = true;
    a.stray = why;
    a.goal = goal;
    a.x = d.x;
    a.y = d.y;
    a.z = d.z;
    a.span = dist / 13 + 6;
    a.elapsed = 0;
    a.top = @max(@max(d.y, m.roadY(to.x, to.z)) + 22 * @max(0.6, scale), m.water_level + 22);
    d.lease = 0;
    d.speed = 0;
    tired.launch(p);
    p.route.clear();
    self.turn.batch.kernel.footwork.items[self.id] = .{};
}

/// The shortest way worth a takeoff when it flees.
const flush_m = 12.0;

pub fn route(self: *Routine, goal: i32) void {
    if (!flies(self) or !tired.canLaunch(self.d, self.plan) or self.plan.wild.foray >= 0 or self.plan.wild.airborne) return;
    switch (state(self.d)) {
        .hunt, .fight, .defend => return,
        else => {},
    }
    const b = self.turn.batch;
    const to = self.center(goal);
    const far = an.hyp(to.x - self.d.x, to.z - self.d.z);
    // It takes wing from danger rather than run.
    if (state(self.d) == .flee) {
        if (far < flush_m or !ready(b, self.id)) return;
        // In the air `.flee` means shot out of it (`wild_impact.advance`).
        pause(self.plan, self.d, .wander, 0);
        begin(self, goal, .none);
        return;
    }
    if (far < farOff(b)) return;
    if (b.ecology.storm and canLeave(self) and self.rng.float() < @as(f64, if (b.ecology.severe) 0.5 else 0.3)) {
        if (stray(self, .storm)) |destination| return begin(self, destination, .storm);
    }
    begin(self, goal, .none);
}

fn smooth(t: f64) f64 {
    const a = std.math.clamp(t, 0, 1);
    return a * a * (3 - 2 * a);
}
pub fn aloft(b: *const Batch, i: usize) bool {
    const slot = b.stock.social[i].carrier;
    if (slot < 0 or slot >= b.slots or b.kernel.d_live[@intCast(slot)] == 0) return false;
    const w = &b.plans[@intCast(slot)].wild;
    return w.airborne and w.air.carry != 0 and b.kernel.stockRow(i).number == @as(f64, @floatFromInt(w.air.carry));
}
/// Where a flyer holds what it carries: ahead of its body and below it,
/// in its feet. The played flyer's swoop holds its catch the same way.
pub fn hold(d: *const an.Dino, p: *const @import("../dinosaurs/dinos.zig").Plan) struct { ahead: f64, hang: f64 } {
    const scale = p.growth.build * (0.4 + 0.6 * d.growth);
    return .{ .ahead = 0.8 * scale, .hang = 1.3 * scale };
}
fn carry(self: *Routine, land: bool) void {
    const d = self.d;
    const p = self.plan;
    const a = &p.wild.air;
    const b = self.turn.batch;
    if (a.carry == 0) return;
    // A fall interrupts the feeding target. Keep carrying the same kill
    // until touchdown even after the hunter forgets its destination.
    const slot: usize = if (d.target >= 0 and p.impact.fall == .none) @intFromFloat(d.target) else for (b.kernel.s_live, 0..) |live, i| {
        if (live != 0 and b.stock.social[i].carrier == self.id and aloft(b, i)) break i;
    } else return;
    const meat = b.kernel.stockAt(@intCast(slot)) orelse return;
    if (!aloft(b, slot)) return;
    const at = hold(d, p);
    const m = self.g.m;
    const ahead = at.ahead;
    const x = d.x + @sin(d.heading) * ahead;
    const z = d.z + @cos(d.heading) * ahead;
    const end = m.cellOf(x, z);
    const ok = m.inBounds(end.x, end.z) and (!land or (m.isWalkable(end.x, end.z) and m.regionAt(end.x, end.z) == self.g.regionOf(d.x, d.z)));
    meat.x = if (ok) x else d.x;
    meat.z = if (ok) z else d.z;
    const floor = m.roadY(meat.x, meat.z);
    meat.y = if (land) floor else @max(floor + 0.15, d.y - at.hang);
    meat.heading = d.heading;
    meat.region = @floatFromInt(self.g.regionOf(meat.x, meat.z));
    if (land) b.stock.social[slot].carrier = -1;
}
fn fly(self: *Routine, dt: f64) void {
    const d = self.d;
    const p = self.plan;
    const w = &p.wild;
    const a = &w.air;
    const g = self.g;
    const m = g.m;
    const to = self.center(a.goal);
    const y = m.roadY(to.x, to.z);
    a.elapsed = @min(a.span, a.elapsed + dt);
    const along = smooth(a.elapsed / a.span);
    const up = smooth(a.elapsed / 4.8) * smooth((a.span - a.elapsed) / 4.8);
    const x = a.x + (to.x - a.x) * along;
    const z = a.z + (to.z - a.z) * along;
    const low = a.y + (y - a.y) * along;
    d.speed = @min(128, an.hyp(x - d.x, z - d.z) / @max(dt, 0.001));
    // It comes round to its course as it climbs, while it is still slow.
    if (an.hyp(to.x - a.x, to.z - a.z) > 0.1) _ = an.Animals.turnOnSpot(d, g, &.{}, &.{}, std.math.atan2(to.x - a.x, to.z - a.z), dt);
    d.x = x;
    d.y = low + (a.top - low) * up;
    d.z = z;
    if (a.elapsed < a.span) return carry(self, false);
    // A map edit while airborne can remove the intended landing place.
    const cx = @rem(a.goal, m.n);
    const cz = @divTrunc(a.goal, m.n);
    var diverted = false;
    if (!m.isWalkable(cx, cz) or m.isWater(cx, cz) or m.treeAt(cx, cz) != 0) {
        const near = m.nearestWalkable(cx, cz, 12);
        if (m.inBounds(near.x, near.z) and m.isWalkable(near.x, near.z)) {
            const pt = m.cellCenter(near.x, near.z);
            d.x = pt.x;
            d.z = pt.z;
        } else {
            d.x = a.x;
            d.z = a.z;
        }
        diverted = true;
    }
    d.y = surface(m, d.x, d.z);
    d.speed = 0;
    carry(self, true);
    a.carry = 0;
    w.airborne = false;
    if (w.foray >= 0 and (a.goal == w.foray or g.regionOf(d.x, d.z) == m.regionAt(@rem(w.foray, m.n), @divTrunc(w.foray, m.n)))) {
        w.foray = -1;
        a.away = 0;
    }
    if (a.stray != .none or diverted) pause(p, d, .idle, 0);
    a.stray = .none;
    p.think = 0;
}

fn surface(m: *const park.map.Map, x: f64, z: f64) f64 {
    const floor = m.roadY(x, z);
    const cell = m.cellOf(x, z);
    return if (m.isWater(cell.x, cell.z)) @max(floor, m.waterY(x, z)) else floor;
}

// A flyer forced down over open water rests on the surface. Don't grant
// a walking lease on wake-up: a walking step conforms to the lake bed.
pub fn afloat(self: *Routine) bool {
    if (self.region >= 0 or !flies(self)) return false;
    const m = self.g.m;
    const c = m.cellOf(self.d.x, self.d.z);
    return m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z);
}

fn leaveWater(self: *Routine) void {
    const p = self.plan;
    const d = self.d;
    const m = self.g.m;
    d.y = surface(m, d.x, d.z);
    d.speed = 0;
    if (p.wild.air.check > 0) return;
    p.wild.air.check = 4;
    // Prefer the bank of the animal's own exhibit. A wild flyer uses the
    // main island. Revisit the banks if the player floods the entire map.
    const home = p.home;
    const pen = if (home >= 0 and !p.wild.loose and !self.turn.batch.kernel.env.reserve)
        m.regionAt(@rem(home, m.n), @divTrunc(home, m.n))
    else
        -1;
    const region = m.regionInfo(if (pen >= 0) pen else m.regionLargest()) orelse return;
    var best: f64 = std.math.inf(f64);
    var bank: ?i32 = null;
    var shapes: [3]park.map.Shape = undefined;
    const body = behavior.straightBody(d, &shapes);
    // A bank may be entirely lined with trees or backed by a fence.
    // Only then search the interior of the same region.
    for ([_][]const i32{ region.shore, region.cells }) |sites| {
        for (sites) |tile| {
            const x = @rem(tile, m.n);
            const z = @divTrunc(tile, m.n);
            if (!open(m, x, z)) continue;
            const point = m.cellCenter(x, z);
            const dx = point.x - d.x;
            const dz = point.z - d.z;
            const dist = dx * dx + dz * dz;
            if (dist >= best) continue;
            if (!m.bodyFits(point.x, point.z, std.math.atan2(dx, dz), body, park.map.BODY_ALL)) continue;
            best = dist;
            bank = tile;
        }
        if (bank != null) break;
    }
    const goal = bank orelse return;
    pause(p, d, .idle, 0);
    begin(self, goal, .none);
}

pub fn step(self: *Routine, dt: f64) bool {
    const w = &self.plan.wild;
    if (!w.airborne and !flies(self)) return false;
    const a = &w.air;
    a.check = tm.down(a.check, dt);
    a.rest = tm.down(a.rest, dt);
    if (w.foray >= 0) a.away = @min(120, a.away + dt);
    if (w.airborne) {
        fly(self, dt);
        return true;
    }
    if (afloat(self)) {
        leaveWater(self);
        return true;
    }
    if (charged(self)) return true;
    if (w.water.poor > 0 and self.d.hunger > 0.6 and canLeave(self) and self.rng.float() < dt / 120) {
        if (stray(self, .fish)) |destination| {
            pause(self.plan, self.d, .patrol, 0);
            begin(self, destination, .fish);
            return true;
        }
    }
    return false;
}

// Prefer landing a little short of the target on the approach side.
// Try other approaches if a tree or a path interrupts the first one.
fn huntingGround(self: *Routine, prey: Target) ?i32 {
    const m = self.g.m;
    const d = self.d;
    const c = m.cellOf(prey.x, prey.z);
    const r = m.regionOf(c.x, c.z);
    if (r < 0 or m.isExhibit(r)) return null;
    const angle = std.math.atan2(d.z - prey.z, d.x - prey.x);
    for ([_]f64{ 0, 0.5, -0.5, 1, -1, 1.6, -1.6, 2.3, -2.3, std.math.pi }) |turn| {
        for ([_]f64{ 1, 0.6, 1.4 }) |k| {
            const dist = 12 * k / self.g.cell();
            const x = c.x + @as(i64, @intFromFloat(@round(@cos(angle + turn) * dist)));
            const z = c.z + @as(i64, @intFromFloat(@round(@sin(angle + turn) * dist)));
            if (open(m, x, z) and m.regionOf(x, z) == r) return @intCast(m.index(x, z));
        }
    }
    return null;
}

fn quarry(self: *Routine, outbound: bool) ?Target {
    const b = self.turn.batch;
    const d = self.d;
    const g = self.g;
    const needs = @import("../dinosaurs/needs.zig");
    const reach: f64 = if (outbound) @min(200, needs.chase(b, needs.hunger(b, d, self.plan))) else 40;
    var distance = reach;
    var best: ?Target = null;
    var scraps = false;
    var near = b.kernel.index.near(d.x, d.z, reach);
    while (near.next()) |entry| {
        if (entry.kind() == park.spatial.DINO) continue;
        const row = entry.row();
        const animal = b.kernel.stockRow(row);
        if (outbound and animal.has(SF.SF_DEAD)) continue;
        const r = g.regionOf(animal.x, animal.z);
        if (r < 0 or (if (outbound) g.m.isExhibit(r) else r != self.region)) continue;
        const t = hunting.lookup(b, row, true, r) orelse continue;
        const gap = t.distance(d);
        if (gap > reach or (scraps and t.living())) continue;
        const dist = gap * safe.weight(safe.cost(b, d, self.plan, t) orelse continue);
        if (best != null and dist >= distance and (scraps or t.living())) continue;
        if (!t.living()) scraps = true;
        distance = dist;
        best = t;
    }
    return best;
}

/// How near an animal that charges it may come before it leaves, meters.
const leave_m = 10.0;

/// Takes wing when a plant eater charges it, from a drink or a meal too,
/// and remembers the place, so that it goes to another one next. It used to
/// drink on while a Thescelosaurus kicked it away from its nest.
fn charged(self: *Routine) bool {
    const b = self.turn.batch;
    const d = self.d;
    switch (state(d)) {
        .fight, .defend, .flee, .sleep => return false,
        else => {},
    }
    if (!safe.choosy(b, d, self.plan) or !ready(b, self.id) or self.region < 0 or self.turn.searches == 0) return false;
    var near = b.kernel.index.near(d.x, d.z, leave_m);
    while (near.next()) |e| {
        if (e.kind() != park.spatial.DINO or e.row() == self.id) continue;
        const foe = b.kernel.dinoRow(e.row());
        if (state(foe) != .defend or foe.has(park.spatial.CARNIVORE | park.spatial.DEAD) or
            foe.skip != @as(f64, @floatFromInt(self.id)) or an.hyp(foe.x - d.x, foe.z - d.z) > leave_m) continue;
        const x = d.x;
        const z = d.z;
        if (!(@import("../dinosaurs/herd.zig").fleeFrom(self, foe.x, foe.z) catch false)) return false;
        memory.note(b, memory.dinosaur(b, self.id), .attack, x, z, memory.bitten);
        return true;
    }
    return false;
}

/// Flies to living prey too far off to walk to and lands a little short of
/// it. It chooses again from there, because the prey has moved.
pub fn swoop(self: *Routine, prey: Target) bool {
    if (!prey.living() or !safe.soars(self.turn.batch, self.d, self.plan) or prey.distance(self.d) < farOff(self.turn.batch)) return false;
    const spot = huntingGround(self, prey) orelse return false;
    pause(self.plan, self.d, .patrol, 0);
    begin(self, spot, .none);
    return true;
}

/// The shortest way worth a takeoff on an errand, in meters.
fn farOff(b: *const Batch) f64 {
    return if (b.kernel.env.reserve) 36 else 50;
}

pub fn venture(self: *Routine) bool {
    if (!flies(self) or !tired.canLaunch(self.d, self.plan) or !canLeave(self)) return false;
    const w = &self.plan.wild;
    const m = self.g.m;
    const here = m.cellOf(self.d.x, self.d.z);
    if (w.air.check > 0 or w.air.rest > 0 or self.turn.batch.ecology.storm or self.region != m.regionAt(@rem(self.plan.home, m.n), @divTrunc(self.plan.home, m.n))) return false;
    w.air.check = 8;
    const target = quarry(self, true) orelse return false;
    const spot = huntingGround(self, target) orelse return false;
    w.foray = @intCast(m.index(here.x, here.z));
    w.air.away = 0;
    pause(self.plan, self.d, .patrol, 0);
    begin(self, spot, .none);
    return true;
}

pub fn retrieve(self: *Routine, meat: ?Target) void {
    const p = self.plan;
    const w = &p.wild;
    const b = self.turn.batch;
    const d = self.d;
    if (meat) |t| {
        pause(p, d, .to_food, 0);
        t.choose(d, p);
        w.air.carry = @intFromFloat(b.kernel.stockRow(t.row).number);
        b.stock.social[t.row].carrier = @intCast(self.id);
    } else {
        w.air.rest = 90;
        pause(p, d, .wander, 0);
    }
    begin(self, w.foray, .none);
    carry(self, false);
}

pub fn outside(self: *Routine) !bool {
    const w = &self.plan.wild;
    if (w.foray < 0) return false;
    const m = self.g.m;
    const home = m.regionOf(@rem(w.foray, m.n), @divTrunc(w.foray, m.n));
    if (self.turn.batch.kernel.env.reserve or !m.isExhibit(home) or self.region == home) {
        w.foray = -1;
        w.air.away = 0;
        return false;
    }
    if (self.d.target >= 0 and (state(self.d) == .to_food or (state(self.d) == .hunt and w.air.away < 120))) return true;
    if (w.air.away < 120) {
        if (quarry(self, false)) |prey| {
            if (try self.routeTo(prey.cell, if (prey.living()) .hunt else .to_food)) {
                prey.choose(self.d, self.plan);
                if (prey.living()) self.turn.stats.hunts += 1;
                return true;
            }
        }
    }
    retrieve(self, null);
    return true;
}

/// Interrupt a flight without snapping to its intended landing cell. A dive
/// can become a limp drop when the dose takes effect partway down.
pub fn comeDown(d: *an.Dino, p: *@import("../dinosaurs/dinos.zig").Plan, limp: bool) void {
    const w = &p.wild;
    const a = &p.impact;
    if (!w.airborne or a.fall == .drop or (a.fall == .dive and !limp)) return;
    if (a.fall == .none and w.air.stray == .played) {
        // The player's free flight: keep its velocity as it is.
        const f = &w.air;
        a.velocity = .{ f.x, std.math.clamp(f.top, -40, 40), f.z };
        f.stray = .none;
    } else if (a.fall == .none) {
        const f = &w.air;
        f.stray = .none;
        // Differentiate the take-off and approach curves from fly(). Keep
        // its horizontal momentum and cap any upward drift on a limp fall.
        const m = &park.world.get().map;
        const to = m.cellCenter(@rem(f.goal, m.n), @divTrunc(f.goal, m.n));
        const y = m.roadY(to.x, to.z);
        const t = f.elapsed / f.span;
        const start = f.elapsed / 4.8;
        const end = (f.span - f.elapsed) / 4.8;
        const low = f.y + (y - f.y) * smooth(t);
        const rise = (slope(start) * smooth(end) - slope(end) * smooth(start)) / 4.8;
        const vy = (y - f.y) * slope(t) / f.span * (1 - smooth(start) * smooth(end)) + (f.top - low) * rise;
        const speed = if (d.speed > 0) d.speed else 13;
        const course = std.math.atan2(to.x - f.x, to.z - f.z);
        a.velocity = .{ speed * @sin(course), std.math.clamp(vy, -40, 40), speed * @cos(course) };
    }
    if (limp) a.velocity[1] = @min(a.velocity[1], 1.5);
    a.fall = if (limp) .drop else .dive;
    a.elapsed = 0;
    d.lease = 0;
}

fn slope(t: f64) f64 {
    return if (t > 0 and t < 1) 6 * t * (1 - t) else 0;
}

pub fn falling(b: *Batch, i: usize, dt: f64) void {
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const a = &p.impact;
    const limp = a.fall == .drop;
    const v = &a.velocity;
    if (limp) {
        v[1] = @max(-40, v[1] - 9.8 * dt);
    } else {
        const shift = 9.8 * 1.5 * dt;
        v[1] += std.math.clamp(-11 - v[1], -shift, shift);
    }
    const drag = if (limp) tm.keep(0.35, dt) else tm.keep(0.9, dt);
    v[0] *= drag;
    v[2] *= drag;
    a.elapsed = tm.add(a.elapsed, dt);
    const g = an.Ground.now();
    const m = g.m;
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize() - 0.001;
    d.x = std.math.clamp(d.x + v[0] * dt, 0, edge);
    d.z = std.math.clamp(d.z + v[2] * dt, 0, edge);
    d.y += v[1] * dt;
    const cell = m.cellOf(d.x, d.z);
    const contact = surface(m, d.x, d.z);
    const landed = d.y <= contact + 0.05;
    if (landed) {
        if (!m.isWater(cell.x, cell.z)) {
            const near = m.nearestWalkable(cell.x, cell.z, 4);
            if (m.inBounds(near.x, near.z)) {
                const pt = m.cellCenter(near.x, near.z);
                if (an.hyp(d.x - pt.x, d.z - pt.z) > 1.5) {
                    d.x = pt.x;
                    d.z = pt.z;
                }
            }
        }
        d.y = surface(m, d.x, d.z);
        d.speed = 0;
    }
    var turn = behavior.Turn{ .batch = b };
    var routine = Routine.init(&turn, i, g.regionOf(d.x, d.z), park.world.get().tick);
    carry(&routine, landed);
    if (!landed) return;
    const danger = a.danger;
    const dropped = a.fall == .drop;
    a.fall = .none;
    a.elapsed = 0;
    a.velocity = @splat(0);
    a.danger = @splat(0);
    p.wild.airborne = false;
    // Just brought down, it runs from danger instead of taking off again.
    p.wild.air = .{ .rest = 20 };
    const home = p.wild.foray;
    if (home >= 0 and routine.region == m.regionAt(@rem(home, m.n), @divTrunc(home, m.n))) p.wild.foray = -1;
    p.think = 0;
    if (!dropped and state(d) == .flee and (danger[0] != 0 or danger[1] != 0)) {
        if (!(@import("../dinosaurs/herd.zig").fleeFrom(&routine, danger[0], danger[1]) catch false)) pause(p, d, .idle, 0);
    }
}
