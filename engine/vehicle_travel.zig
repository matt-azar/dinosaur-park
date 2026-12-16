//! Common carrier rules for driven work vehicles and public rides.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const Party = @import("visitor_records.zig").Party;
const sim = @import("simulation.zig");
const walk = @import("staff_walk.zig");
const motor = @import("vehicle_motion.zig");
const clock = @import("clock.zig");
const g = park.guests;
const Simulation = sim.Simulation;
const Actor = records.Actor;

pub fn drive(s: *Simulation, a: *Actor) motor.Outcome {
    const reg = &s.population.?.registry;
    const d = &a.duty;
    const e = reg.get(d.person).?;
    const x = e.x;
    const z = e.z;
    if (s.gates.waiting(s, e, a.path.cells.items, d.motor.index)) {
        // The gate motor owns this wait. It is not a traffic obstruction.
        d.blocked_since = 0;
        d.motor.speed = 0;
        walk.halt(e);
        return .waiting;
    }
    const status = d.motor.advance(&park.world.get().map, reg, d.person, a.path.cells.items, d.post.role, clock.TICK);
    const dx = e.x - x;
    const dz = e.z - z;
    const distance = @sqrt(dx * dx + dz * dz);
    d.distance += distance;
    if (distance > 0.00001 or status == .arrived) {
        d.blocked_since = 0;
        return status;
    }
    if (d.blocked_since == 0) d.blocked_since = s.time.tick;
    if (status == .blocked or s.time.tick - d.blocked_since >= 12 * clock.HZ) {
        s.ops.stats.blocked += 1;
        s.events.emit(.{ .kind = .trip_blocked, .tick = s.time.tick, .subject = d.person, .value = d.post.lot, .detail = @tagName(d.post.role) });
        return .blocked;
    }
    return status;
}

pub fn place(s: *Simulation, p: *Party, point: park.map.Point, vehicle: ?records.Handle) void {
    for (p.people()) |m| {
        const e = s.population.?.registry.get(m.handle).?;
        e.vehicle = vehicle;
        const r = m.row(&s.visitors);
        r[g.SX] = point.x;
        r[g.SY] = point.y;
        r[g.SZ] = point.z;
        r[g.PX] = point.x;
        r[g.PY] = point.y;
        r[g.PZ] = point.z;
    }
}

pub fn carry(s: *Simulation, p: *Party, h: records.Handle) void {
    const vehicle = s.population.?.registry.get(h).?;
    place(s, p, .{ .x = vehicle.x, .y = vehicle.y, .z = vehicle.z }, h);
}

pub fn aboard(s: *Simulation, p: *const Party, h: records.Handle) bool {
    const carrier = s.population.?.registry.get(p.leader()).?.vehicle orelse return false;
    return carrier.eql(h);
}

pub fn canBoard(s: *Simulation, lot: u32, n: u8) bool {
    const controller = s.ops.at(lot, 0) orelse return false;
    const d = &controller.duty;
    if (@import("staff_shifts.zig").reliefDue(s, controller)) return false;
    return d.post.role == .tour and d.base >= 0 and (d.phase == .idle or d.phase == .boarding) and d.seats + n <= 6;
}

pub fn board(s: *Simulation, p: *Party) void {
    const a = s.ops.at(p.goal.lot, 0).?;
    const d = &a.duty;
    std.debug.assert(canBoard(s, p.goal.lot, p.size));
    if (d.phase == .idle) {
        d.phase = .boarding;
        d.until = s.time.tick + 4 * clock.HZ;
    }
    d.seats += p.size;
    // The driver ends the ride. Boarded guests do not time out in transit.
    p.due = std.math.maxInt(i64);
    carry(s, p, d.person);
    s.events.emit(.{ .kind = .boarded, .tick = s.time.tick, .subject = d.person, .value = p.size, .detail = "tour" });
}

fn sameTrip(a: *Actor, route: []const i32) bool {
    const cells = a.path.cells.items;
    return route.len > 0 and cells.len == route.len and cells[cells.len - 1] == route[0] and std.mem.eql(i32, cells[0 .. cells.len - 1], route[1..]);
}

fn settle(s: *Simulation, p: *Party, complete: bool) !void {
    for (s.ops.tickets.items, 0..) |receipt, i| {
        if (receipt.party != p.id) continue;
        if (!complete) {
            // Keep station sales gross, as on a previous day's statement.
            // Compensation and the family's balance show the return.
            const total = receipt.fare * p.size;
            const line = @import("economy.zig").Line{ .category = .compensation, .amount = total };
            try s.economy.?.check(line);
            s.economy.?.record(line, &s.events, s.time.tick, 0);
            s.ops.stats.compensation += total;
            p.purse += total;
            for (p.people()) |*member| member.spent -= receipt.fare;
            s.events.emit(.{ .kind = .tour_refunded, .tick = s.time.tick, .subject = p.leader(), .value = total });
        }
        _ = s.ops.tickets.orderedRemove(i);
        return;
    }
}

fn endTour(s: *Simulation, a: *Actor, complete: bool) !void {
    const d = &a.duty;
    const m = &park.world.get().map;
    for (s.visits.parties.items) |*p| {
        if (p.phase != .riding or !aboard(s, p, d.person)) continue;
        try settle(s, p, complete);
        const lot = s.buildings.get(d.post.lot).?;
        const door = @import("construction.zig").door(lot, s.catalog.?.data(), s.time.tick);
        const where = if (door >= 0) door else m.gate[0];
        place(s, p, walk.center(m, if (where >= 0) where else p.entrance), null);
        if (complete) {
            p.due = s.time.tick;
        } else {
            @import("visitor_service.zig").idle(s, p, 1);
        }
    }
    if (complete) {
        s.ops.stats.tours += 1;
        s.ops.stats.safari_guests += d.seats;
        d.trips +|= 1;
    } else {
        s.ops.stats.reroutes += 1;
    }
    s.events.emit(.{ .kind = .tour_ended, .tick = s.time.tick, .subject = d.person, .value = d.seats, .detail = if (complete) "station" else "interrupted" });
    a.stop();
    d.phase = .idle;
    d.seats = 0;
    @import("staff_roster.zig").parkAt(s, d, s.population.?.registry.get(d.person).?);
}

pub fn tour(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    d.version = s.input.graph_version;
    if (d.phase == .idle) return;
    const station = s.ops.station(d.post.lot) orelse return endTour(s, a, false);
    const route = station.route;
    if (d.phase == .boarding) {
        if (d.until > s.time.tick and d.seats < 6) return;
        const cells = &a.path.cells;
        try cells.ensureTotalCapacity(s.allocator, route.len);
        a.stop();
        cells.appendSliceAssumeCapacity(route[1..]);
        cells.appendAssumeCapacity(route[0]);
        d.phase = .touring;
        s.events.emit(.{ .kind = .tour_started, .tick = s.time.tick, .subject = d.person, .value = d.seats });
    }
    if (!sameTrip(a, route)) return endTour(s, a, false);
    switch (drive(s, a)) {
        .moving, .waiting => {
            for (s.visits.parties.items) |*p| {
                if (p.phase == .riding and aboard(s, p, d.person)) carry(s, p, d.person);
            }
        },
        .arrived => try endTour(s, a, true),
        .blocked => try endTour(s, a, false),
    }
}
