//! Common carrier rules for driven work vehicles and public rides.
const std = @import("std");
const park = @import("park");
const records = @import("../staff/operation_records.zig");
const Party = @import("../visitors/visitor_records.zig").Party;
const sim = @import("../simulation/simulation.zig");
const walk = @import("../staff/staff_walk.zig");
const motor = @import("vehicle_motion.zig");
const clock = @import("../../integration/clock.zig");
const g = park.guests;
const manual = @import("vehicle_manual.zig");
const Simulation = sim.Simulation;
const Actor = records.Actor;
const passenger = @import("vehicle_passenger.zig");
const yield = @import("vehicle_yield.zig");

/// Keep the lane visible to pedestrians while a crew brakes to a stop.
/// The driver supplies the travel direction even when reversing out of a bay.
pub fn requestRoom(s: *Simulation, e: *const @import("../simulation/entities.zig").Entity, yaw: f64, speed: f64) void {
    switch (e.role) {
        .maintenance, .ranger, .medic, .security => {},
        else => return,
    }
    const sign: f64 = if (speed < 0) -1 else 1;
    s.visitors.kernel.traffic.makeWay(e.x, e.z, sign * @sin(yaw), sign * @cos(yaw), motor.halfWidth(e.role), motor.bodyLength(e.role) * 0.5, speed);
}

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
    if (a.yield.stage != .none) return yield.step(s, a);
    const status = d.motor.advancePath(&park.world.get().map, reg, d.person, a.path.cells.items, d.post.role, @import("../staff/staff_effort.zig").tick(s, d.person), d.phase == .returning);
    if (status == .moving or status == .waiting) {
        const heading = d.motor.travelHeading(&park.world.get().map, e, a.path.cells.items);
        requestRoom(s, e, heading, d.motor.speed);
    }
    const dx = e.x - x;
    const dz = e.z - z;
    const distance = @sqrt(dx * dx + dz * dz);
    d.distance += distance;
    if (status != .blocked and (distance > 0.00001 or status == .arrived)) {
        d.blocked_since = 0;
        return status;
    }
    if (status == .blocked and d.blocked_since == 0 and a.path.cells.items.len != 0) {
        // A shoulder maneuver can leave the old bend too tight. Reacquire
        // the route from here once before giving the job back to dispatch.
        const routes = @import("vehicle_route.zig");
        const target = if (d.phase == .returning) d.base else d.job.cell;
        const pen = if (d.job.task == .care) @import("../staff/dispatch_ranger.zig").exhibit(target) else null;
        const planned = if (e.role == .bus and d.phase == .returning)
            routes.reconnect(s, a, a.path.cells.items[a.path.cells.items.len - 1])
        else
            routes.planFrom(s, a, e, target, pen);
        if (planned catch false) {
            d.motor = .{};
            d.blocked_since = s.time.tick;
            s.ops.stats.reroutes += 1;
            return .waiting;
        }
    }
    if (d.blocked_since == 0) d.blocked_since = s.time.tick;
    if (status != .blocked) {
        // Nose to nose on a one-lane way: one of the pair backs up.
        const held = s.time.tick - d.blocked_since;
        if (yield.awaited(s, d.person)) {
            d.blocked_since = s.time.tick;
        } else if (held >= 2 * clock.HZ and held < 12 * clock.HZ and held % clock.HZ == 0 and yield.resolve(s, a)) {
            if (a.yield.stage != .none) return yield.step(s, a);
            d.blocked_since = s.time.tick;
        }
    }
    if (status != .blocked and s.time.tick - d.blocked_since == (3 + d.person.index % 2) * clock.HZ and
        @import("vehicle_route.zig").detour(s, a)) return .waiting;
    if (status == .blocked or s.time.tick - d.blocked_since >= 12 * clock.HZ) {
        s.ops.stats.blocked += 1;
        s.events.emit(.{ .kind = .trip_blocked, .tick = s.time.tick, .subject = d.person, .value = d.post.lot, .detail = @tagName(d.post.role), .history_only = a.crew.stage == .driving or !needsRouteAlert(d, status) });
        return .blocked;
    }
    return status;
}

fn needsRouteAlert(d: *const records.Duty, status: motor.Outcome) bool {
    if (status != .blocked) return false; // Traffic timeouts retry automatically.
    // dispatch.interrupted can finish treatment on foot or reach a
    // breach by boat. Neither detour requires a player intervention.
    if (d.post.role == .maintenance and d.job.task == .mend and d.job.order != 0 and d.phase == .outbound) return false;
    if (d.post.role == .medic and d.job.task == .medical and d.job.order != 0 and d.phase != .delivering) return false;
    if (d.phase != .returning or d.job.order != 0 or d.seats != 0) return true;
    return switch (d.post.role) {
        .ranger, .maintenance, .security, .medic => false,
        else => true,
    };
}

test "route alerts distinguish failed work from on-foot treatment and empty returns" {
    var d = records.Duty{
        .post = .{ .lot = 1, .slot = 0, .role = .medic, .job = null },
        .person = .{ .kind = .vehicle, .index = 0, .generation = 1 },
        .phase = .outbound,
        .job = .{ .task = .medical, .order = 12 },
        .next_shift = 0,
    };
    const expect = std.testing.expect;
    try expect(!needsRouteAlert(&d, .blocked));
    d.post.role = .maintenance;
    d.job.task = .mend;
    try expect(!needsRouteAlert(&d, .blocked));
    d.job.task = .repair;
    try expect(needsRouteAlert(&d, .blocked));
    d.post.role = .ranger;
    d.job.task = .care;
    try expect(needsRouteAlert(&d, .blocked));
    try expect(!needsRouteAlert(&d, .waiting));
    d.phase = .returning;
    try expect(needsRouteAlert(&d, .blocked));
    d.job = .{};
    try expect(!needsRouteAlert(&d, .blocked));
    d.seats = 1;
    try expect(needsRouteAlert(&d, .blocked));
    d.seats = 0;
    d.post.role = .bus;
    try expect(needsRouteAlert(&d, .blocked));
}

pub fn place(s: *Simulation, p: *Party, point: park.map.Point, vehicle: ?records.Handle) void {
    for (p.people()) |m| {
        const e = s.population.?.registry.get(m.handle).?;
        // Owner actions can be saved between ticks. Keep the affected
        // registry rows coherent without resetting other guests' velocities.
        if (vehicle orelse e.vehicle) |carrier| {
            if (manual.active(s, carrier)) walk.place(e, point);
        }
        e.vehicle = vehicle;
        const r = m.row(&s.visitors);
        r[g.FLAGS] = @floatFromInt(g.int(r[g.FLAGS]) & ~g.ASIDE);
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
    if (manual.active(s, d.person)) {
        // Only the owner's explicit boarding action opens this queue.
        return d.post.role == .tour and d.phase == .boarding and d.seats + n <= 6;
    }
    if (@import("../staff/staff_shifts.zig").reliefDue(s, controller)) return false;
    return d.post.role == .tour and d.base >= 0 and (d.phase == .idle or d.phase == .boarding) and d.seats + n <= 6;
}

pub fn board(s: *Simulation, p: *Party) void {
    const a = s.ops.at(p.goal.lot, 0).?;
    const d = &a.duty;
    std.debug.assert(canBoard(s, p.goal.lot, p.size));
    if (d.phase == .idle) {
        d.phase = .boarding;
        d.until = s.time.tick + 10 * clock.HZ;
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
            const line = @import("../economy/economy.zig").Line{ .category = .compensation, .amount = total };
            try s.economy.?.check(line);
            s.economy.?.record(line, &s.events, s.time.tick, 0);
            s.ops.stats.compensation += total;
            p.purse += total;
            for (p.people()) |*member| {
                member.spent -= receipt.fare;
                s.visits.purchases.refundTour(member.handle.index, receipt.fare);
            }
            s.events.emit(.{ .kind = .tour_refunded, .tick = s.time.tick, .subject = p.leader(), .value = total });
        }
        _ = s.ops.tickets.orderedRemove(i);
        return;
    }
}

pub fn endTour(s: *Simulation, a: *Actor, complete: bool) !void {
    const d = &a.duty;
    const m = &park.world.get().map;
    for (s.visits.parties.items) |*p| {
        if (p.phase != .riding or !aboard(s, p, d.person)) continue;
        try settle(s, p, complete);
        const lot = s.buildings.get(d.post.lot).?;
        const door = @import("../buildings/construction.zig").door(lot, s.catalog.?.data(), s.time.tick);
        const where = if (door >= 0) door else m.gate[0];
        place(s, p, walk.center(m, if (where >= 0) where else p.entrance), null);
        if (complete) {
            p.due = s.time.tick;
        } else {
            @import("../visitors/visitor_service.zig").idle(s, p, 1);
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
    d.job = .{};
    d.seats = 0;
    passenger.finishTour(s, d.person);
    if (!manual.active(s, d.person)) @import("../staff/staff_roster.zig").parkAt(s, d, s.population.?.registry.get(d.person).?);
}

pub fn tour(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.phase == .returning) {
        if (d.version != s.input.graph_version) return rejoin(s, a);
        return switch (drive(s, a)) {
            .moving, .waiting => followTour(s, d.person),
            .blocked => parkAtStation(s, a),
            .arrived => joinLoop(s, a),
        };
    }
    d.version = s.input.graph_version;
    const with_owner = passenger.riding(s, d.person);
    if (d.phase == .idle and !with_owner) return;
    const station = s.ops.station(d.post.lot) orelse return endTour(s, a, false);
    const route = station.route;
    if (d.phase == .idle or d.phase == .boarding) {
        // Vehicle._tour waits up to ten seconds for paying parties, or
        // four with the owner aboard. The owner can ride alone.
        const owner_ready = with_owner and s.time.tick - s.owner.entered >= 4 * clock.HZ;
        if (!owner_ready and (d.phase == .idle or (d.until > s.time.tick and d.seats < 6))) return;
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
        .moving, .waiting => followTour(s, d.person),
        .arrived => try endTour(s, a, true),
        .blocked => try endTour(s, a, false),
    }
}

pub fn followTour(s: *Simulation, h: records.Handle) void {
    for (s.visits.parties.items) |*p| {
        if (p.phase == .riding and aboard(s, p, h)) carry(s, p, h);
    }
}

/// Keep admission order, prices, receipts and household seat limits common
/// with automatic service. Opening this gate lasts for one command.
pub fn takeQueue(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.seats != 0) return error.VehicleOccupied;
    const station = s.buildings.index(d.post.lot) orelse return error.NoSuchBuilding;
    d.phase = .boarding;
    defer d.phase = if (d.seats == 0) .idle else .touring;
    const prepare = @import("../visitors/visitor_decisions.zig").prepare;
    try prepare(s);
    while (s.visits.loads.items[station].first) |i| {
        const p = &s.visits.parties.items[i];
        if (p.goal.service != .tour or d.seats + p.size > 6) break;
        try @import("../visitors/visitor_service.zig").serve(s, p, i);
        if (p.phase == .queuing) break;
        if (d.seats == 6) break;
        try prepare(s);
    }
    if (d.seats == 0) return error.NoPassengers;
    s.events.emit(.{ .kind = .tour_started, .tick = s.time.tick, .subject = d.person, .value = d.seats });
}

fn parkAtStation(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.seats != 0) try endTour(s, a, false);
    a.stop();
    d.phase = .idle;
    d.job = .{};
    @import("../staff/staff_roster.zig").parkAt(s, d, s.population.?.registry.get(d.person).?);
}

fn joinLoop(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const station = s.ops.station(d.post.lot) orelse return parkAtStation(s, a);
    if (d.seats == 0) return parkAtStation(s, a);
    const route = station.route;
    const index = std.mem.findScalar(i32, route, d.job.cell) orelse return parkAtStation(s, a);
    const cells = &a.path.cells;
    try cells.ensureTotalCapacity(s.allocator, route.len);
    a.stop();
    cells.appendSliceAssumeCapacity(route[1..]);
    cells.appendAssumeCapacity(route[0]);
    d.phase = .touring;
    d.motor.index = @intCast(index);
    d.job = .{};
}

pub fn rejoin(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const e = s.population.?.registry.read(d.person).?;
    const station = s.ops.station(d.post.lot) orelse return parkAtStation(s, a);
    a.stop();
    d.version = s.input.graph_version;
    d.job = .{ .cell = station.access };
    var best = std.math.inf(f64);
    const m = &park.world.get().map;
    const candidates: []const i32 = if (d.seats == 0) &.{station.access} else station.route;
    for (candidates) |id| {
        const p = motor.trackPoint(m, id) orelse continue;
        const gap = (p.x - e.x) * (p.x - e.x) + (p.z - e.z) * (p.z - e.z);
        if (gap >= best) continue;
        best = gap;
        d.job.cell = id;
    }
    if (best <= m.cellSize() * m.cellSize() * 2.25) return joinLoop(s, a);
    if (!try @import("vehicle_route.zig").reconnect(s, a, d.job.cell)) return parkAtStation(s, a);
    d.phase = .returning;
}
