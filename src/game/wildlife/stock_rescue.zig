//! Catch a goat or a pig roaming outside an exhibit. Stock numbers
//! survive row reuse. Recheck the destination and animal upon pickup.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const an = park.animals;
const SF = an.SF;
const sp = park.spatial;

pub const Job = struct { number: u32, pickup: i32, destination: i32 };

fn point(cell: i32) park.map.Point {
    const m = &park.world.get().map;
    return m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
}

pub fn wild(a: *const an.Stock) ?i32 {
    if (a.has(SF.SF_DEAD | SF.SF_GONE | SF.SF_CONTROLLED)) return null;
    const m = &park.world.get().map;
    const c = m.cellOf(a.x, a.z);
    const r = m.regionOf(c.x, c.z);
    if (r < 0 or m.isExhibit(r)) return null;
    return @intCast(m.index(c.x, c.z));
}

/// One a flyer has, or that falls from it, is out of a ranger's reach.
pub fn snatched(s: *const Simulation, i: usize) bool {
    return @import("flyer_load.zig").taken(&s.population.?.herd, true, i);
}

fn huntRegion(s: *const Simulation, i: usize) ?i32 {
    const b = &s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    if (d.has(sp.DEAD | sp.CARRIED) or !d.has(sp.CARNIVORE)) return null;
    const m = &park.world.get().map;
    const plan = &b.plans[i];
    if (plan.wild.loose) return null;
    const c = m.cellOf(d.x, d.z);
    const r = if ((plan.wild.airborne or plan.wild.foray >= 0 or m.isWater(c.x, c.z)) and plan.home >= 0) m.region[@intCast(plan.home)] else m.regionOf(c.x, c.z);
    return if (m.isExhibit(r)) r else null;
}

const Supply = struct {
    have: usize,
    high: usize,

    fn low(v: Supply) bool {
        return v.have <= v.high / 3;
    }

    fn share(v: Supply) f64 {
        return @as(f64, @floatFromInt(v.have)) / @as(f64, @floatFromInt(v.high));
    }
};

fn supply(s: *const Simulation, r: i32) ?Supply {
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const k = b.kernel;
    var kg: f64 = 0;
    for (k.d_live, 0..) |live, i| {
        if (live == 0 or huntRegion(s, i) != r) continue;
        const plan = &b.plans[i];
        const def = &s.catalog.?.data().species[plan.wild.species];
        const share = 0.25 + 0.75 * k.dinoRow(i).growth;
        kg += plan.food_kg * share * @as(f64, if (def.aquatic) 0.5 else 1);
    }
    if (kg == 0) return null;
    const mean = 0.5 * (b.stock.kinds[sp.GOAT].meat_kg + b.stock.kinds[sp.PIG].meat_kg);
    const pasture = m.regionInfo(r).?.cells.len * 3 / 64;
    const ceiling = @max(3, @min(pasture, @max(6, @as(usize, @intFromFloat(@ceil(2 * kg / mean))))));
    var n: usize = 0;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(SF.SF_DEAD | SF.SF_GONE)) continue;
        const c = m.cellOf(a.x, a.z);
        if (m.regionOf(c.x, c.z) == r) n += 1;
    }
    return .{ .have = n, .high = ceiling };
}

fn landing(s: *const Simulation, r: i32, origin: park.map.Point) ?i32 {
    const m = &park.world.get().map;
    for (s.population.?.herd.stock.feeders) |f| {
        if (f.cell >= 0 and m.region[@intCast(f.cell)] == r and m.isWalkable(@rem(f.cell, m.n), @divTrunc(f.cell, m.n))) return f.cell;
    }
    const cells = m.regionInfo(r).?.cells;
    const stride = @max(1, cells.len / 60);
    var i: usize = 0;
    var best: f64 = std.math.inf(f64);
    var dest: ?i32 = null;
    while (i < cells.len) : (i += stride) {
        const cell = cells[i];
        if (!m.isWalkable(@rem(cell, m.n), @divTrunc(cell, m.n))) continue;
        const p = point(cell);
        const dist = an.hyp(origin.x - p.x, origin.z - p.z);
        if (dist >= best) continue;
        best = dist;
        dest = cell;
    }
    return dest;
}

// A ranger on patrol checks low exhibits only. A player may request a
// particular animal even when every pen has met its restart threshold.
fn target(s: *const Simulation, from: i32, manual: bool) ?i32 {
    const m = &park.world.get().map;
    const b = &s.population.?.herd;
    const origin = point(from);
    m.settle();
    var chosen: ?i32 = null;
    var best = std.math.inf(f64);
    var seen: [64]i32 = undefined;
    var len: usize = 0;
    regions: for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const r = huntRegion(s, i) orelse continue;
        if (std.mem.indexOfScalar(i32, seen[0..len], r) != null) continue;
        if (len < seen.len) {
            seen[len] = r;
            len += 1;
        }
        const count = supply(s, r) orelse continue;
        if (!manual) {
            if (!count.low()) continue;
            // One automatic collection per exhibit at a time.
            for (s.ops.orders.items) |order| {
                const dest = order.work.cell;
                if (order.work.task == .collect and dest >= 0 and m.region[@intCast(dest)] == r) continue :regions;
            }
        }
        const dest = landing(s, r, origin) orelse continue;
        if (!manual and !@import("../staff/dispatch_ranger.zig").reachable(from, dest)) continue;
        const pt = point(dest);
        const score = if (manual) count.share() else an.hyp(origin.x - pt.x, origin.z - pt.z);
        if (score < best) {
            best = score;
            chosen = dest;
        }
    }
    return chosen;
}

pub fn request(s: *const Simulation, number: u32) !Job {
    if (s.isReserve() or s.catalog == null or s.population == null or number == 0) return error.InvalidDispatch;
    if (s.ops.collecting(number) or s.ops.treating(number)) return error.AlreadyDispatched;
    const i = @import("../dinosaurs/animal_control.zig").stockRow(s, number) orelse return error.AnimalUnavailable;
    if (snatched(s, i)) return error.AnimalUnavailable;
    const animal = s.population.?.herd.kernel.stockRow(i);
    const pickup = wild(animal) orelse return error.NotWildStock;
    for (s.ops.actors.items) |a| {
        if (a.duty.post.role == .ranger) break;
    } else return error.NoRangers;
    const dest = target(s, pickup, true) orelse return error.NoCarnivoreExhibit;
    return .{ .number = number, .pickup = pickup, .destination = dest };
}

pub fn reachable(s: *const Simulation, job: Job) bool {
    const ranger = @import("../staff/dispatch_ranger.zig");
    for (s.ops.actors.items) |a| {
        const d = &a.duty;
        if (d.post.role == .ranger and d.base >= 0 and ranger.reachable(d.base, job.pickup) and ranger.reachable(d.base, job.destination)) return true;
    }
    return false;
}

pub fn catchJob(s: *const Simulation, from_cell: i32) ?Job {
    if (s.isReserve() or s.population == null or s.catalog == null) return null;
    const m = &park.world.get().map;
    if (from_cell < 0 or from_cell >= m.n * m.n) return null;
    const k = s.population.?.herd.kernel;
    if (k.stock.used == 0) return null;
    const dest = target(s, from_cell, false) orelse return null;
    const pt = point(dest);
    var best = std.math.inf(f64);
    var found: ?Job = null;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        const pickup = wild(a) orelse continue;
        if (snatched(s, i)) continue;
        if (!@import("../staff/dispatch_ranger.zig").reachable(from_cell, pickup)) continue;
        const number: u32 = @intFromFloat(a.number);
        if (s.ops.collecting(number) or s.ops.treating(number)) continue;
        const dist = (pt.x - a.x) * (pt.x - a.x) + (pt.z - a.z) * (pt.z - a.z) + @as(f64, if (a.growth < 1) 1e6 else 0);
        if (dist < best) {
            best = dist;
            found = .{ .number = number, .pickup = pickup, .destination = dest };
        }
    }
    return found;
}

pub fn validDrop(s: *const Simulation, destination: i32) bool {
    if (s.isReserve() or s.population == null or s.catalog == null) return false;
    const m = &park.world.get().map;
    if (destination < 0 or destination >= m.n * m.n) return false;
    const x = @rem(destination, m.n);
    const z = @divTrunc(destination, m.n);
    const r = m.regionOf(x, z);
    if (!m.isExhibit(r) or !m.isWalkable(x, z)) return false;
    for (s.population.?.herd.kernel.d_live, 0..) |live, i| if (live != 0 and huntRegion(s, i) == r) return true;
    return false;
}

fn row(s: *const Simulation, number: u32, destination: i32) ?usize {
    // A feeder can resume while the ranger is on the way. Keep the
    // acknowledged request valid while this remains a predator exhibit.
    if (!validDrop(s, destination)) return null;
    const i = @import("../dinosaurs/animal_control.zig").stockRow(s, number) orelse return null;
    if (snatched(s, i)) return null;
    _ = wild(s.population.?.herd.kernel.stockRow(i)) orelse return null;
    return i;
}

pub fn catchCell(s: *const Simulation, number: u32, destination: i32) ?i32 {
    const i = row(s, number, destination) orelse return null;
    return wild(s.population.?.herd.kernel.stockRow(i));
}

pub fn deliver(s: *Simulation, number: u32, destination: i32) bool {
    const i = row(s, number, destination) orelse return false;
    const m = &park.world.get().map;
    const k = s.population.?.herd.kernel;
    const a = k.stockRow(i);
    const at = point(destination);
    k.giveUp(i, a);
    a.put(SF.SF_CENTER | SF.SF_RUSHING | SF.SF_BOLTER | SF.SF_THREAT | SF.SF_HEAD_DOWN, false);
    a.put(SF.SF_ANCHOR, true);
    a.state = an.ST.ST_GRAZE;
    a.region = @floatFromInt(m.region[@intCast(destination)]);
    a.x = at.x;
    a.y = at.y;
    a.z = at.z;
    a.px = at.x;
    a.py = at.y;
    a.pz = at.z;
    a.speed = 0;
    a.anchor_x = at.x;
    a.anchor_z = at.z;
    a.band = 0;
    a.think = 0;
    a.mother = -1;
    for (k.s_live, 0..) |live, j| {
        if (live != 0 and k.stockRow(j).mother == @as(f64, @floatFromInt(i))) k.stockRow(j).mother = -1;
    }
    k.buildIndex();
    return true;
}
