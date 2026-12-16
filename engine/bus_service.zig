//! A bus journey belongs to one family or to one shift commuter. The
//! destination is left intact for the last walk, even across a transfer.
const park = @import("park");
const std = @import("std");
const Simulation = @import("simulation.zig").Simulation;
const map = @import("bus_map.zig");
const records = @import("operation_records.zig");
const Actor = records.Actor;
const Trip = records.Trip;
const walk = @import("staff_walk.zig");
const travel = @import("vehicle_travel.zig");
const people = @import("visitor_people.zig");
const visits = @import("visitor_records.zig");
const g = park.guests;
const HZ = @import("clock.zig").HZ;
const patience = 120 * HZ;
const room = 22; // seats and standing places

fn make(s: *const Simulation, route: map.Trip) Trip {
    return .{ .line = route.line, .board = route.board, .alight = route.alight, .final = route.final, .from = s.time.tick, .version = s.input.graph_version };
}

pub fn takeStaff(s: *Simulation, a: *Actor, to: i32) !bool {
    if (s.network.lines.len == 0 or s.ops.rides.items.len >= records.max_riders) return false;
    const c = a.duty.change orelse return false;
    const e = s.population.?.registry.get(c.person) orelse return false;
    const start = walk.cell(&park.world.get().map, e);
    const graph = &s.visits.graph;
    graph.search(start, .staff);
    const route = s.network.plan(graph, to, 1.6) orelse return false;
    const stop = s.network.stop(route.board) orelse return false;
    var trip = make(s, route);
    trip.commuter = c.person;
    if (!try a.commute.plan(s.allocator, graph, start, stop.walk)) return false;
    try s.ops.rides.append(s.allocator, trip);
    return true;
}

pub fn takeGuest(s: *Simulation, p: *visits.Party, goal: visits.Plan, leaving: bool) !bool {
    if (s.network.lines.len == 0 or s.ops.rides.items.len >= records.max_riders) return false;
    const graph = &s.visits.graph;
    if (graph.distance(goal.cell)) |n| {
        if (n < 60) return false;
    }
    const speed = p.members[0].row(&s.visitors)[g.SPEED];
    const route = s.network.plan(graph, goal.cell, speed) orelse return false;
    const stop = s.network.stop(route.board) orelse return false;
    var trip = make(s, route);
    trip.party = p.id;
    trip.leaving = leaving;
    try s.ops.rides.ensureUnusedCapacity(s.allocator, 1);
    people.mode(s, p, g.S_WALK, 0, false);
    if (!graph.walk(&s.visitors, p.leader().index, stop.walk)) return false;
    p.phase = .transit;
    p.goal = goal;
    p.revision = s.input.graph_version;
    s.ops.rides.appendAssumeCapacity(trip);
    return true;
}

pub fn runner(s: *const Simulation, h: records.Handle) ?*Actor {
    for (s.ops.actors.items) |*a| {
        const c = a.duty.change orelse continue;
        if (c.person.eql(h)) return a;
    }
    return null;
}

fn groupSize(s: *const Simulation, ride: Trip) u16 {
    return if (ride.commuter != null) 1 else if (s.visits.party(ride.party)) |p| p.size else 0;
}

fn resumeWalk(s: *Simulation, ride: Trip) !void {
    const graph = &s.visits.graph;
    const m = &park.world.get().map;
    if (ride.commuter) |h| {
        const a = runner(s, h) orelse return;
        const e = s.population.?.registry.get(h).?;
        const start = walk.cell(m, e);
        const c = &a.duty.change.?;
        a.commute.finish();
        c.version = if (try a.commute.plan(s.allocator, graph, start, c.target)) s.input.graph_version else 0;
    } else {
        const p = s.visits.party(ride.party) orelse return;
        graph.search(people.cell(s, p), .guest);
        const target = p.goal;
        const still_valid = target.lot == 0 or (s.buildings.get(target.lot) != null and ride.version == s.input.graph_version);
        if (still_valid and graph.distance(target.cell) != null) {
            if (@import("visitors.zig").walkDirect(s, p, target, ride.leaving)) return;
        }
        @import("visitor_service.zig").idle(s, p, 1);
        if (ride.leaving) p.through = @max(p.joined + 1, s.time.tick);
    }
}

fn waitAtStop(s: *Simulation, ride: *Trip) void {
    ride.phase = .waiting;
    ride.from = s.time.tick;
    if (ride.commuter) |h| {
        const e = s.population.?.registry.get(h).?;
        walk.halt(e);
    } else {
        const p = s.visits.party(ride.party).?;
        p.queued = s.time.tick;
        p.due = s.time.tick + patience;
        people.mode(s, p, g.S_WAIT_BUS, 120, false);
    }
}

fn approach(s: *Simulation, ride: *Trip, board: map.Stop) !bool {
    const m = &park.world.get().map;
    const graph = &s.visits.graph;
    if (ride.commuter) |h| {
        const a = runner(s, h) orelse return false;
        const e = s.population.?.registry.get(h) orelse return false;
        if (ride.version != s.input.graph_version and !try a.commute.plan(s.allocator, graph, walk.cell(m, e), board.walk)) return false;
        if (a.commute.advance(m, e, 1.6)) waitAtStop(s, ride);
    } else {
        const p = s.visits.party(ride.party) orelse return false;
        if (ride.version != s.input.graph_version) {
            graph.search(people.cell(s, p), .guest);
            if (!graph.walk(&s.visitors, p.leader().index, board.walk)) return false;
        }
        if (s.visitors.kernel.routes[p.leader().index].left() == 0) {
            if (people.cell(s, p) != board.walk) return false;
            waitAtStop(s, ride);
        }
    }
    ride.version = s.input.graph_version;
    return true;
}

/// Called before the drivers. Arrival order is measured at the boarding
/// stop, not when the passenger first chose to take a bus.
pub fn tick(s: *Simulation) !void {
    var i: usize = 0;
    while (i < s.ops.rides.items.len) {
        const ride = &s.ops.rides.items[i];
        if (ride.phase == .aboard) {
            i += 1;
            continue;
        }
        const now = s.time.tick;
        const start = s.network.stop(ride.board);
        var ok = start != null and s.network.stop(ride.alight) != null;
        if (ride.party != 0) {
            const p = s.visits.party(ride.party) orelse return error.InvalidBoarding;
            if (!ride.leaving and (now >= p.through or (!s.buildings.open and p.lodging == 0))) ok = false;
        }
        if (ok) switch (ride.phase) {
            .walking => ok = try approach(s, ride, start.?),
            .waiting => ok = now - ride.from < patience,
            else => unreachable,
        };
        if (!ok) {
            const lost = s.ops.rides.orderedRemove(i);
            s.ops.stats.missed += 1;
            try resumeWalk(s, lost);
        } else i += 1;
    }
}

fn follow(s: *Simulation, ride: Trip, h: records.Handle) void {
    if (ride.commuter) |commuter| {
        const reg = &s.population.?.registry;
        const bus = reg.get(h).?;
        const e = reg.get(commuter).?;
        e.visible = false;
        e.vehicle = h;
        e.x = bus.x;
        e.y = bus.y;
        e.z = bus.z;
        e.vx = bus.vx;
        e.vz = bus.vz;
    } else travel.carry(s, s.visits.party(ride.party).?, h);
}

pub fn followBus(s: *Simulation, h: records.Handle) void {
    for (s.ops.rides.items) |ride| {
        if (ride.carrier) |carrier| if (carrier.eql(h)) follow(s, ride, h);
    }
}

pub fn embark(s: *Simulation, d: *records.Duty, line: u32) void {
    if (d.phase != .calling or d.stop == 0) return;
    while (d.seats < room) {
        var earliest: ?*Trip = null;
        for (s.ops.rides.items) |*ride| {
            if (ride.phase != .waiting or ride.board != d.stop or ride.line != line) continue;
            if (earliest == null or ride.from < earliest.?.from) earliest = ride;
        }
        const ride = earliest orelse return;
        const n = groupSize(s, ride.*);
        if (n == 0 or n + d.seats > room) break;
        ride.phase = .aboard;
        ride.carrier = d.person;
        d.seats += n;
        if (ride.commuter == null) {
            const p = s.visits.party(ride.party).?;
            @import("visitor_service.zig").waited(s, p);
            people.mode(s, p, g.S_RIDE, 0, true);
        } else s.ops.stats.bus_staff += 1;
        s.ops.stats.boardings += n;
        follow(s, ride.*, d.person);
        s.events.emit(.{ .kind = .boarded, .tick = s.time.tick, .subject = d.person, .value = n, .detail = if (ride.commuter == null) "passengers" else "commuter" });
    }
}

pub fn unload(s: *Simulation, d: *records.Duty, stop: ?map.Stop, interrupted: bool) !void {
    const m = &park.world.get().map;
    var i: usize = 0;
    while (i < s.ops.rides.items.len) {
        const ride = &s.ops.rides.items[i];
        if (ride.carrier == null or !ride.carrier.?.eql(d.person) or (!interrupted and ride.alight != d.stop)) {
            i += 1;
            continue;
        }
        const n = groupSize(s, ride.*);
        const fall = if (m.gate[0] >= 0) m.gate[0] else walk.access(m, d.base, 8);
        const at = if (stop) |reached| reached.walk else fall;
        if (ride.commuter) |h| {
            const e = s.population.?.registry.get(h).?;
            if (at >= 0) walk.place(e, walk.center(m, at));
            e.visible = at >= 0;
            e.vehicle = null;
        } else {
            const p = s.visits.party(ride.party).?;
            travel.place(s, p, walk.center(m, if (at >= 0) at else p.entrance), null);
            people.mode(s, p, g.S_PAUSE, 0, false);
        }
        d.seats -= n;
        s.events.emit(.{ .kind = .alighted, .tick = s.time.tick, .subject = d.person, .value = n, .detail = if (interrupted) "interrupted" else "bus" });
        if (!interrupted and d.stop != ride.final and ride.transfers < s.network.lines.len) {
            if (s.network.transfer(d.stop, ride.final)) |next| {
                ride.board = next.board;
                ride.alight = next.alight;
                ride.line = next.line;
                ride.carrier = null;
                ride.transfers += 1;
                s.ops.stats.transfers += n;
                waitAtStop(s, ride);
                i += 1;
                continue;
            }
        }
        const finished = s.ops.rides.orderedRemove(i);
        try resumeWalk(s, finished);
    }
}
