//! Depot service, from pulling out through each dwell and the return for
//! relief. The route builder verifies road connectivity and uses both lanes.
const std = @import("std");
const park = @import("park");
const motion = @import("vehicle_motion.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const records = @import("../staff/operation_records.zig");
const map = @import("bus_map.zig");
const service = @import("bus_service.zig");
const doors = @import("bus_doors.zig");
const travel = @import("vehicle_travel.zig");
const passenger = @import("vehicle_passenger.zig");
const walk = @import("../staff/staff_walk.zig");
const HZ = @import("../../integration/clock.zig").HZ;
const Actor = records.Actor;

// Drive.park_on_line: a depot may front a curb rather than a full
// lane. Place a bus leaving storage on the first clear straight near it.
// Never reposition an in-service bus, a boarded bus or a returning driver.
fn pullOut(s: *Simulation, a: *Actor, route: []const i32) ?i32 {
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    if (route.len < 2 or e.visible or d.phase != .idle or d.seats != 0) return null;
    const m = &park.world.get().map;
    const shape = motion.fullBody(.bus);
    const mode = park.map.BODY_WALLS | park.map.BODY_ALL;
    if (m.bodyFence(e.x, e.z, d.motor.yaw, &.{shape}, mode) <= 0.01) return null;
    const length = motion.bodyLength(.bus);
    for (route[0 .. route.len - 1], route[1..]) |start, next| {
        const x = @mod(start, m.n);
        const z = @divTrunc(start, m.n);
        const dx = @mod(next, m.n) - x;
        const dz = @divTrunc(next, m.n) - z;
        const p = m.cellCenter(x, z);
        const gap_x = p.x - e.x;
        const gap_z = p.z - e.z;
        if (gap_x * gap_x + gap_z * gap_z > 6.25 * length * length) break;
        const yaw = std.math.atan2(@as(f64, @floatFromInt(dx)), @as(f64, @floatFromInt(dz)));
        for ([_]i32{ 0, 1, -1 }) |side| {
            const cx = x - dz * side;
            const cz = z + dx * side;
            if (!m.inBounds(cx, cz) or !m.inBounds(cx + dx, cz + dz) or
                !m.isRoad(cx, cz) or !m.isRoad(cx + dx, cz + dz)) continue;
            const at = m.cellCenter(cx, cz);
            if (m.bodyFence(at.x, at.z, yaw, &.{shape}, mode) > 0) continue;
            if (m.bodySweep(e.x, e.z, yaw, at.x, at.z, yaw, &.{shape}, park.map.BODY_ALL) < 1) continue;
            if (m.bodySweep(at.x, at.z, yaw, at.x + length * @sin(yaw), at.z + length * @cos(yaw), yaw, &.{shape}, mode) < 1) continue;
            return @intCast(m.index(cx, cz));
        }
    }
    return null;
}

// Keep a full bus width off the platform on multi-lane roads. The
// public stop still names the curb. Only the driver's centerline moves.
fn laneAt(road: i32) i32 {
    const m = &park.world.get().map;
    const x = @mod(road, m.n);
    const z = @divTrunc(road, m.n);
    const shape = motion.fullBody(.bus);
    for ([_]i32{ 1, -1, 0, 0 }, [_]i32{ 0, 0, 1, -1 }) |dx, dz| {
        if (!m.isBuilt(x - dx, z - dz) or !m.isRoad(x + dx, z + dz) or !m.isRoad(x + 2 * dx, z + 2 * dz) or m.fenced(x, z, x + dx, z + dz)) continue;
        const at = m.cellCenter(x + dx, z + dz);
        const yaw: f64 = if (dx != 0) 0 else std.math.pi / 2.0;
        if (m.bodyFits(at.x, at.z, yaw, &.{shape}, park.map.BODY_ALL | park.map.BODY_WALLS)) return @intCast(m.index(x + dx, z + dz));
    }
    return road;
}

fn leg(s: *Simulation, a: *Actor, id: u32) !bool {
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    const curb = if (id == 0) d.base else (s.network.stop(id) orelse return false).road;
    var to = if (id == 0) curb else laneAt(curb);
    const start = walk.cell(&park.world.get().map, e);
    var path = try s.network.route(s.allocator, start, to);
    defer s.allocator.free(path);
    if (path.len == 0 and to != curb) {
        to = curb;
        path = try s.network.route(s.allocator, start, to);
    }
    const lane = pullOut(s, a, path);
    if (lane) |cell| {
        var candidate = e.*;
        walk.place(&candidate, walk.center(&park.world.get().map, cell));
        if (!motion.clearanceAt(&s.population.?.registry, d.person, &candidate)) return true;
        const aligned = try s.network.route(s.allocator, cell, to);
        s.allocator.free(path);
        path = aligned;
    }
    if (path.len == 0) return false;
    try service.close(s, d);
    a.stop();
    try a.path.set(s.allocator, path[1..]);
    if (d.phase == .calling) {
        if (s.network.line(d.post.lot)) |line| s.visits.transit.depart(s.allocator, d.post.lot, d.post.slot, line.*, d.stop, id, s.time.tick);
    }
    if (lane) |cell| walk.place(e, walk.center(&park.world.get().map, cell));
    d.next_stop = id;
    d.phase = if (id == 0) .returning else .driving;
    d.version = s.input.graph_version;
    e.visible = true;
    return true;
}

fn garage(s: *Simulation, a: *Actor) void {
    const d = &a.duty;
    s.visits.transit.forget(d.post.lot, d.post.slot);
    a.stop();
    passenger.alight(s, d.person, -1);
    d.phase = .idle;
    d.version = s.input.graph_version;
    d.next_stop = 0;
    d.stop = 0;
    d.until = s.time.tick + HZ;
    @import("../staff/staff_roster.zig").parkAt(s, d, s.population.?.registry.get(d.person).?);
}

fn cancel(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const last = s.network.stop(d.stop);
    try service.unload(s, d, last, true);
    passenger.alight(s, d.person, if (last) |stop| stop.walk else -1);
    s.ops.stats.reroutes += 1;
    garage(s, a);
    d.until += 5 * HZ;
}

fn intact(s: *Simulation, a: *const Actor) bool {
    const m = &park.world.get().map;
    const d = &a.duty;
    const goal = if (d.next_stop == 0) d.base else (s.network.stop(d.next_stop) orelse return false).road;
    const path = a.path.cells.items;
    if (path.len == 0) return false;
    const last_cell = path[path.len - 1];
    if (last_cell != goal and (d.next_stop == 0 or last_cell != laneAt(goal))) return false;
    var last: i32 = -1;
    for (path[d.motor.index -| 1..]) |cell| {
        const cx = @mod(cell, m.n);
        const cz = @divTrunc(cell, m.n);
        if (!m.isRoad(cx, cz)) return false;
        if (last >= 0 and m.vehicleFenced(@mod(last, m.n), @divTrunc(last, m.n), cx, cz, false)) return false;
        last = cell;
    }
    return true;
}

pub fn tick(s: *Simulation, a: *Actor, relief: bool) !void {
    const d = &a.duty;
    // Also recover if the driver lost control outside a normal handback.
    if (d.job.cell >= 0) return rejoin(s, a);
    const e = s.population.?.registry.get(d.person).?;
    const line = s.network.line(d.post.lot) orelse {
        if (d.phase != .idle or d.seats != 0) try cancel(s, a);
        return;
    };
    if (d.phase == .idle) {
        if (relief or d.until > s.time.tick or d.base < 0 or line.stops.len < 2) return;
        // Choose opposite starts. Stagger the two drivers pulling out of
        // the same garage so one does not begin inside the other's body.
        if (d.post.slot > 0) {
            if (s.ops.at(d.post.lot, 0)) |other| {
                const bus = s.population.?.registry.get(other.duty.person).?;
                if (bus.visible and @abs(e.x - bus.x) + @abs(e.z - bus.z) < 10) return;
            }
        }
        const index = (@as(usize, d.post.slot) * line.stops.len / 2) % line.stops.len;
        // A relief driver can be pulling back into the depot along the
        // same narrow approach. Let that bus clear the curb first.
        const first = line.stops[index];
        for (s.ops.actors.items) |*other| {
            const peer = &other.duty;
            if (peer.post.role != .bus or peer.person.eql(d.person)) continue;
            if (peer.phase == .driving and peer.next_stop == first) return;
            if ((peer.phase == .calling or peer.phase == .returning) and peer.stop == first) return;
        }
        if (!try leg(s, a, first)) try cancel(s, a);
        return;
    }
    // A change of drivers can repartition the lines without a map edit.
    // Skip a lost call when we can still reach another stop on this line.
    const call = if (d.phase == .calling) d.stop else d.next_stop;
    if (call != 0 and line.index(call) == null) {
        const next = line.next(d.stop) orelse line.stops[0];
        if (!try leg(s, a, next)) return cancel(s, a);
        s.ops.stats.reroutes += 1;
        return;
    }
    if (d.version != s.input.graph_version) {
        if (d.phase == .calling) {
            const curb = walk.center(&park.world.get().map, s.network.stop(d.stop).?.road);
            const dx = curb.x - e.x;
            const dz = curb.z - e.z;
            // The motor can stop with just the front bumper at a curb.
            const reach = @import("vehicle_motion.zig").body(.bus).front + 0.1;
            if (dx * dx + dz * dz > reach * reach) {
                if (!try leg(s, a, d.stop)) return cancel(s, a);
                return;
            }
        } else if (!intact(s, a) and !try leg(s, a, d.next_stop)) return cancel(s, a);
        d.version = s.input.graph_version;
    }
    if (d.phase == .calling) {
        // Reconcile changes that arrived while parked, before new riders
        // take the seats or the driver heads out for another lap.
        if (a.occupied()) try service.unload(s, d, s.network.stop(d.stop), false);
        if (!relief) service.embark(s, d, line.id);
        if (doors.holding(s, d)) {
            d.until = @max(d.until, s.time.tick + doors.swing);
            return;
        }
        if (d.until > s.time.tick) return;
        const next = if (relief and d.seats == 0) 0 else line.next(d.stop) orelse return cancel(s, a);
        // On a two-stop shuttle the inbound and outbound lanes share a
        // short curb approach. Let the other pull-out finish its first
        // call before sending this vehicle down the same approach.
        if (!relief and line.stops.len == 2 and line.buses == 2 and s.time.tick < d.until + 30 * HZ) {
            for (s.ops.actors.items) |*other| {
                const peer = &other.duty;
                if (peer.post.role != .bus or peer.person.eql(d.person)) continue;
                const service_line = s.network.line(peer.post.lot) orelse continue;
                if (service_line.id != line.id) continue;
                if (peer.phase == .driving and peer.next_stop == next and peer.stop == 0) return;
                if (peer.phase == .calling and peer.stop == next and peer.until > s.time.tick) return;
            }
        }
        if (next == 0) passenger.alight(s, d.person, s.network.stop(d.stop).?.walk);
        if (!try leg(s, a, next)) try cancel(s, a);
        return;
    }
    switch (travel.drive(s, a)) {
        .moving, .waiting => service.followBus(s, d.person),
        .blocked => return cancel(s, a),
        .arrived => {
            if (d.next_stop == 0) return garage(s, a);
            const reached = s.network.stop(d.next_stop) orelse return cancel(s, a);
            d.stop = d.next_stop;
            d.next_stop = 0;
            d.trips +|= 1;
            s.ops.stats.stops += 1;
            // Do not snap to world north at a stop. The seats, doors and
            // the people walking to them use the same arrival heading.
            const motor = d.motor;
            a.stop();
            d.motor.yaw = motor.yaw;
            d.motor.oriented = motor.oriented;
            d.phase = .calling;
            d.until = s.time.tick + doors.dwell;
            walk.halt(e);
            s.events.emit(.{ .kind = .bus_arrival, .tick = s.time.tick, .subject = d.person, .value = d.stop });
            try service.unload(s, d, reached, false);
            if (!relief) s.visits.transit.room(s.allocator, line.id, d.stop, doors.capacity -| d.seats);
            service.followBus(s, d.person);
            if (!relief) service.embark(s, d, line.id);
        },
    }
}

/// OwnerJobs: the doors open at a served stop after half a second still.
/// A family stays together, even when an earlier group fills the bus.
pub const Exchange = struct {
    stop: map.Stop,
    on: u32 = 0,
    off: u32 = 0,
};
pub fn exchange(s: *const Simulation, a: *const Actor) ?Exchange {
    const d = &a.duty;
    const line = s.network.line(d.post.lot) orelse return null;
    const e = s.population.?.registry.read(d.person) orelse return null;
    var nearest: ?map.Stop = null;
    var best: f64 = 14 * 14;
    for (line.stops) |id| {
        const stop = s.network.stop(id) orelse continue;
        const p = walk.center(&park.world.get().map, stop.road);
        const gap = (p.x - e.x) * (p.x - e.x) + (p.z - e.z) * (p.z - e.z);
        if (gap >= best) continue;
        best = gap;
        nearest = stop;
    }
    var request = Exchange{ .stop = nearest orelse return null };
    var staying: u32 = 0;
    for (s.ops.rides.items) |ride| {
        if (ride.carrier == null or !ride.carrier.?.eql(d.person)) continue;
        const leg_to = s.network.transfer(request.stop.id, ride.final);
        const n = service.groupSize(s, ride);
        if (ride.phase == .alighting or leg_to == null or leg_to.?.line != line.id or service.stranded(s, ride))
            request.off += n
        else
            staying += n;
    }
    // A party that cannot fit must not hold the doors open or hide the
    // manual set-down action. Commuters fill seats left after families.
    var staff: u32 = 0;
    for (s.ops.rides.items) |ride| {
        if (ride.phase != .waiting or ride.line != line.id or ride.board != request.stop.id) continue;
        const n = service.groupSize(s, ride);
        if (ride.commuter != null) {
            staff += 1;
        } else if (staying + request.on + n <= doors.capacity) request.on += n;
    }
    request.on += @min(staff, doors.capacity -| (staying + request.on));
    return request;
}
fn doorClock(s: *const Simulation, d: *records.Duty, holding: bool) void {
    if (d.until == 0 or d.phase != .calling or s.time.tick < d.until) return;
    // The manual clock counts from the opening instant. Keep the
    // full closing interval available while the steps are in use.
    if (holding) {
        d.until = @max(d.until, s.time.tick -| (doors.manual_dwell - doors.swing));
    } else if (s.time.tick - d.until >= doors.manual_dwell) {
        d.until = 0;
        d.job.cell = -1;
    }
}

pub fn manual(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.job.cell >= 0) {
        if (!@import("vehicle_manual.zig").stopped(s)) return service.close(s, d);
        if (a.occupied()) try service.roadside(s, d, false);
        doorClock(s, d, doors.holding(s, d));
        return;
    }
    const holding = doors.holding(s, d);
    const still = @abs(s.owner.velocity) <= (if (holding) @as(f64, 0.5) else 0.3);
    const here = if (still) exchange(s, a) else null;
    if (holding and (here == null or here.?.stop.id != d.stop)) {
        // Set down the departing party at the platform. People already
        // booked on this bus stay with it, even on a fast departure.
        try service.close(s, d);
        d.until = 0;
    }
    if (here == null) {
        d.until = 0;
        return;
    }
    const call = here.?;
    doorClock(s, d, holding);
    if (call.on + call.off == 0) return;
    if (d.until == 0) {
        d.until = s.time.tick + (HZ + 1) / 2;
        return;
    }
    if (s.time.tick < d.until) return;
    if (d.phase != .calling or d.stop != call.stop.id or s.time.tick == d.until) {
        d.phase = .calling;
        d.stop = call.stop.id;
        d.next_stop = 0;
        d.trips +|= 1;
        s.ops.stats.stops += 1;
        s.events.emit(.{ .kind = .bus_arrival, .tick = s.time.tick, .subject = d.person, .value = d.stop });
    }
    try service.unload(s, d, call.stop, false);
    service.embark(s, d, s.network.line(d.post.lot).?.id);
}

pub fn rejoin(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    try service.close(s, d);
    const line = s.network.line(d.post.lot) orelse return cancel(s, a);
    if (line.stops.len == 0) return cancel(s, a);
    const to = if (d.next_stop != 0 and line.index(d.next_stop) != null) d.next_stop else line.next(d.stop) orelse line.stops[0];
    if (try leg(s, a, to)) return;
    const goal = (s.network.stop(to) orelse return cancel(s, a)).road;
    const start = walk.cell(&park.world.get().map, s.population.?.registry.read(d.person).?);
    const curb = s.network.reconnect(start, goal) orelse return cancel(s, a);
    if (!try @import("vehicle_route.zig").reconnect(s, a, curb)) return cancel(s, a);
    const rest = try s.network.route(s.allocator, curb, goal);
    defer s.allocator.free(rest);
    if (rest.len == 0) return cancel(s, a);
    try a.path.cells.appendSlice(s.allocator, rest[1..]);
    d.motor = .{};
    d.next_stop = to;
    d.phase = .driving;
    d.version = s.input.graph_version;
}
