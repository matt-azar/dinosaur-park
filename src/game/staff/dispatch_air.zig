//! A helipad provides a fixed-salary emergency crew. Its craft stays in
//! the vehicle registry from the pad through pickup, handoff and return.
//! Only in-flight decisions are saved. Velocities and yaw already belong
//! to the entity and the driver's motor.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const entities = @import("../simulation/entities.zig");
const walk = @import("staff_walk.zig");
const ranger = @import("dispatch_ranger.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const travel = @import("../vehicles/vehicle_travel.zig");
const medical = @import("dispatch_medical.zig");
const people = @import("../visitors/visitor_people.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Actor = records.Actor;
const Order = records.Order;
const Point = park.map.Point;
const Entity = entities.Entity;
const HZ = @import("../../integration/clock.zig").HZ;

const top = 32.0;
const accel = 7.0;
const climb = 7.0;
const cruise = 30.0;
const spool = 3;
const load = 8;
const unload = 5;

pub const Flight = struct {
    stage: enum { docked, rising, cruising, descending, waiting } = .docked,
    landing: enum { pad, guest, clinic, coast, animal, home } = .pad,
    goal: i32 = -1,
    clinic: u32 = 0,

    pub fn valid(self: Flight, s: *const Simulation, d: *const records.Duty) bool {
        if (self.stage == .docked) return std.meta.eql(self, Flight{}) and (d.post.role != .helicopter or d.phase == .idle);
        if (d.post.role != .helicopter or self.goal < 0 or self.goal >= park.world.get().map.flags.len or
            self.clinic >= s.buildings.next_id or (self.clinic != 0) != (self.landing == .clinic)) return false;
        const at_scene = d.phase == .working and self.stage == .waiting;
        const en_route = d.phase == .outbound and self.stage != .waiting;
        return switch (self.landing) {
            .pad => d.phase == .returning and d.job.order == 0 and d.seats == 0 and self.stage != .waiting,
            .guest => (en_route or at_scene) and d.job.task == .medical,
            .clinic, .coast => d.phase == .returning and d.job.task == .medical and d.seats != 0,
            .animal => (en_route or at_scene) and d.job.task == .rescue,
            .home => d.phase == .delivering and d.job.task == .rescue,
        };
    }
};

pub fn pad(s: *const Simulation, lot: u32) Point {
    const entry = s.buildings.get(lot).?;
    const size = entry.size(s.catalog.?.data());
    const m = &park.world.get().map;
    const x = @as(f64, @floatFromInt(2 * entry.site.x + size[0])) * m.cellSize() * 0.5;
    const z = @as(f64, @floatFromInt(2 * entry.site.z + size[1])) * m.cellSize() * 0.5;
    return .{ .x = x, .z = z, .y = m.groundY(x, z) + 0.3 };
}

pub fn base(s: *const Simulation, lot: u32) i32 {
    const p = pad(s, lot);
    const m = &park.world.get().map;
    const cell = m.cellOf(p.x, p.z);
    return @intCast(m.index(cell.x, cell.z));
}

fn distance(x: f64, z: f64) f64 {
    return @sqrt(x * x + z * z);
}

// Helicopter._landing_spot. Leave room between the rotors and the patient
// or clinic. Prefer dry open ground, then the requested cell as a fallback.
fn landing(near: i32) i32 {
    const m = &park.world.get().map;
    const x = @mod(near, m.n);
    const z = @divTrunc(near, m.n);
    var best = near;
    var score: i64 = std.math.maxInt(i64);
    var dz: i64 = -7;
    while (dz <= 7) : (dz += 1) {
        var dx: i64 = -7;
        while (dx <= 7) : (dx += 1) {
            const d = dx * dx + dz * dz;
            if (d < 9 or d >= score) continue;
            const cx = x + dx;
            const cz = z + dz;
            if (!m.isWalkable(cx, cz) or m.isWater(cx, cz) or m.isBridge(cx, cz) or m.treeAt(cx, cz) != 0) continue;
            const i = m.index(cx, cz);
            if (m.flags[i] & park.map.PATH != 0) continue;
            best = @intCast(i);
            score = d;
        }
    }
    return best;
}

pub fn nearestClinic(s: *const Simulation, e: *const Entity) ?u32 {
    var best: ?u32 = null;
    var minimum = std.math.inf(f64);
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |row| {
        if (row.definition(data).kind != .clinic or row.ready > s.time.tick or row.broken) continue;
        const d = medical.clinicDistanceSquared(s, row, .{ .x = e.x, .y = e.y, .z = e.z });
        if (d >= minimum) continue;
        minimum = d;
        best = row.id;
    }
    return best;
}

// Hold the handoff over the minimum sea edge when there is no clinic.
// Keeping passenger coordinates in bounds also keeps guest route checks
// well-defined if the player saves halfway through the handoff.
fn coast(e: *const Entity) i32 {
    const m = &park.world.get().map;
    var c = m.cellOf(e.x, e.z);
    c.x = std.math.clamp(c.x, 0, m.n - 1);
    c.z = std.math.clamp(c.z, 0, m.n - 1);
    const lo = @min(c.x, c.z);
    const hi = m.n - 1 - @max(c.x, c.z);
    const edge = @min(lo, hi);
    if (edge == c.x) return @intCast(m.index(0, c.z));
    if (edge == c.z) return @intCast(m.index(c.x, 0));
    if (edge == m.n - 1 - c.x) return @intCast(m.index(m.n - 1, c.z));
    return @intCast(m.index(c.x, m.n - 1));
}

/// A medical call takes precedence over an unladen wildlife flight.
pub fn nearest(s: *Simulation, o: *const Order, at: Point, road_distance: ?f64) ?*Actor {
    const emergency = o.work.task == .medical;
    if (!emergency and o.work.task != .rescue) return null;
    if (road_distance != null and (!emergency or !medical.critical(s, o))) return null;
    var best: ?*Actor = null;
    var best_distance = std.math.inf(f64);
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (@import("../vehicles/vehicle_manual.zig").aboard(s, d.person)) continue;
        if (d.post.role != .helicopter or d.base < 0 or d.seats != 0 or d.phase == .delivering) continue;
        if (d.job.order != 0 and (!emergency or d.job.task != .rescue)) continue;
        const craft = s.population.?.registry.get(d.person).?;
        const gap = if (emergency) @sqrt(medical.separationSquared(craft, at)) else distance(at.x - craft.x, at.z - craft.z);
        if (road_distance) |road| {
            if (gap / (top * 0.8) + spool + 12 >= road / 7.5 + 5) continue;
        }
        const rank = gap + if (d.job.order == 0) @as(f64, 0) else 200;
        if (rank >= best_distance) continue;
        best = a;
        best_distance = rank;
    }
    return best;
}

pub fn begin(s: *Simulation, a: *Actor, o: *Order, cell: i32) void {
    const d = &a.duty;
    if (s.ops.request(d.job.order)) |old| {
        old.worker = null;
        old.helped = false;
    }
    d.until = s.time.tick + if (d.phase == .idle) @as(u64, spool * HZ) else 0;
    a.flight = if (o.work.task == .medical)
        .{ .stage = .rising, .landing = .guest, .goal = landing(cell) }
    else
        .{ .stage = .rising, .landing = .animal, .goal = cell };
}

pub fn returnHome(s: *Simulation, a: *Actor) void {
    const d = &a.duty;
    d.phase = .returning;
    d.job = .{};
    d.until = 0;
    a.flight = .{ .stage = .rising, .goal = d.base };
    const e = s.population.?.registry.get(d.person).?;
    e.target = null;
}

fn target(s: *Simulation, a: *Actor) Point {
    const f = &a.flight;
    const m = &park.world.get().map;
    if (f.landing == .pad) return pad(s, a.duty.post.lot);
    var p = walk.center(m, f.goal);
    if (f.landing == .animal) {
        if (s.population.?.registry.get(a.duty.job.subject.?)) |animal| {
            p.x = animal.x;
            p.z = animal.z;
            p.y = m.groundY(p.x, p.z);
        }
    }
    p.y = @max(p.y, m.waterY(p.x, p.z)) + switch (f.landing) {
        .animal, .home => @as(f64, 9),
        .coast => cruise,
        else => 0,
    };
    return p;
}

fn approach(value: f64, goal: f64, step: f64) f64 {
    return value + std.math.clamp(goal - value, -step, step);
}

fn fly(s: *Simulation, a: *Actor, e: *Entity) bool {
    const f = &a.flight;
    const d = &a.duty;
    if (s.time.tick < d.until) return false;
    const dt = @import("staff_effort.zig").tick(s, d.person);
    const dest = target(s, a);
    const dx = dest.x - e.x;
    const dz = dest.z - e.z;
    const gap = distance(dx, dz);
    const m = &park.world.get().map;
    const ground = @max(m.waterY(e.x, e.z), m.groundY(e.x, e.z));
    if (f.stage == .rising) {
        walk.halt(e);
        e.y = approach(e.y, ground + cruise, climb * dt);
        if (e.y >= ground + 10) f.stage = .cruising;
        return false;
    }
    if (f.stage == .descending and gap > 1) f.stage = .cruising;
    if (f.stage == .cruising) {
        const v = distance(e.vx, e.vz);
        const next = approach(v, @min(top, @sqrt(2 * accel * gap)), accel * dt);
        const move = @min(gap, 0.5 * (v + next) * dt);
        if (gap > 1e-6) {
            const heading = std.math.atan2(dx, dz);
            d.motor.yaw = park.map.wrapPi(d.motor.yaw + std.math.clamp(park.map.wrapPi(heading - d.motor.yaw), -1.5 * dt, 1.5 * dt));
            e.vx = dx / gap * next;
            e.vz = dz / gap * next;
            e.x += dx / gap * move;
            e.z += dz / gap * move;
            d.distance += move;
        }
        const desired = ground + @min(cruise, 10 + 0.5 * gap);
        e.y = approach(e.y, desired, climb * dt);
        if (move < gap - 1e-6) return false;
        walk.halt(e);
        f.stage = .descending;
    }
    e.x = dest.x;
    e.z = dest.z;
    e.y = approach(e.y, dest.y, climb * dt);
    if (@abs(e.y - dest.y) > 1e-6) return false;
    f.stage = .waiting;
    return true;
}

pub fn divert(s: *Simulation, a: *Actor, e: *const Entity) void {
    a.duty.version = s.input.graph_version;
    a.duty.until = 0;
    a.flight = if (nearestClinic(s, e)) |clinic|
        .{ .stage = .rising, .landing = .clinic, .goal = landing(base(s, clinic)), .clinic = clinic }
    else
        .{ .stage = .rising, .landing = .coast, .goal = coast(e) };
}

pub fn carryPatient(s: *Simulation, a: *Actor, o: *const Order, e: *const Entity) !void {
    const d = &a.duty;
    const p = s.visits.party(o.party) orelse return error.InvalidDispatch;
    d.phase = .returning;
    d.seats = p.size;
    people.mode(s, p, park.guests.S_RIDE, 0, true);
    travel.carry(s, p, d.person);
    divert(s, a, e);
    s.events.emit(.{ .kind = .boarded, .tick = s.time.tick, .subject = d.person, .value = d.seats, .detail = "helicopter" });
}

pub const Result = enum { moving, success, interrupted, landed };
pub fn tick(s: *Simulation, a: *Actor) !Result {
    const d = &a.duty;
    if (d.phase == .idle) return .moving;
    const e = s.population.?.registry.get(d.person) orelse return error.MissingEmployee;
    if (d.job.order == 0) return if (fly(s, a, e)) .landed else .moving;
    const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
    if (d.phase == .outbound) {
        if (fly(s, a, e)) {
            d.phase = .working;
            o.helped = true;
            d.until = s.time.tick + load * HZ;
            if (o.work.task == .rescue) {
                // Helicopter._work_tranq aims for two seconds before
                // firing. An already sleeping animal skips the shot.
                const h = d.job.subject.?;
                if (s.population.?.herd.kernel.dinoRow(h.index).state == park.animals.DS.DS_SLEEP) {
                    if (!try ranger.settle(s, a)) return .interrupted;
                    d.until = s.time.tick + 4 * HZ;
                } else d.until = s.time.tick + 2 * HZ;
            }
        }
        return .moving;
    }
    if (d.phase == .working) {
        // Follow a sleeper moved clear of the breach. A hovering craft
        // still occupies its ground cell for construction.
        if (a.flight.landing == .animal) {
            const above = target(s, a);
            e.x = approach(e.x, above.x, 4.0 / @as(f64, HZ));
            e.z = approach(e.z, above.z, 4.0 / @as(f64, HZ));
            e.y = approach(e.y, above.y, climb / @as(f64, HZ));
        }
        if (s.time.tick < d.until) return .moving;
        if (o.work.task == .medical) {
            try carryPatient(s, a, o, e);
        } else {
            const h = d.job.subject.?;
            const awake = s.population.?.herd.kernel.dinoRow(h.index).state != park.animals.DS.DS_SLEEP;
            if (!try ranger.settle(s, a)) return .interrupted;
            if (s.population.?.herd.plans[h.index].home < 0) return .success;
            // Lower and attach the sling before lifting the newly darted animal.
            if (awake) {
                d.until = s.time.tick + 4 * HZ;
                return .moving;
            }
            const dest = wildlife.homeCell(s, h) orelse return .moving;
            if (!wildlife.load(s, h)) return .interrupted;
            d.phase = .delivering;
            d.job.cell = dest;
            a.flight = .{ .stage = .rising, .landing = .home, .goal = dest };
            ranger.carry(s, a);
        }
        return .moving;
    }
    // A clinic may close, move or disappear during a flight. An unrelated
    // edit must not cancel a handoff already in progress at a valid clinic.
    if (a.flight.landing == .clinic) {
        const clinic = s.buildings.get(a.flight.clinic);
        if (clinic == null or clinic.?.ready > s.time.tick or clinic.?.broken or
            (d.version != s.input.graph_version and a.flight.goal != landing(base(s, a.flight.clinic))))
        {
            divert(s, a, e);
        }
        d.version = s.input.graph_version;
    }
    if (a.flight.stage == .waiting) return if (s.time.tick >= d.until) .success else .moving;
    const arrived = fly(s, a, e);
    if (d.phase == .delivering) {
        ranger.carry(s, a);
    } else {
        const p = s.visits.party(o.party) orelse return error.InvalidDispatch;
        travel.carry(s, p, d.person);
    }
    if (arrived) d.until = s.time.tick + unload * HZ;
    return .moving;
}
