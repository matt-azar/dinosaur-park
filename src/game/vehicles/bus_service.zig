//! A bus journey belongs to one family or to one shift commuter. The
//! destination is left intact for the last walk, even across a transfer.
const park = @import("park");
const std = @import("std");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const map = @import("bus_map.zig");
const records = @import("../staff/operation_records.zig");
const Actor = records.Actor;
const Trip = records.Trip;
const walk = @import("../staff/staff_walk.zig");
const paths = @import("../staff/staff_paths.zig");
const travel = @import("vehicle_travel.zig");
const people = @import("../visitors/visitor_people.zig");
const visits = @import("../visitors/visitor_records.zig");
const g = park.guests;
const HZ = @import("../../integration/clock.zig").HZ;
const patience = 120 * HZ;
const doors = @import("bus_doors.zig");
const manual = @import("vehicle_manual.zig");
const room = doors.capacity;
const ride_patience = 300 * HZ;

fn make(s: *const Simulation, route: map.Trip) Trip {
    return .{ .line = route.line, .board = route.board, .alight = route.alight, .final = route.final, .from = s.time.tick, .version = s.input.graph_version };
}

pub fn takeStaff(s: *Simulation, a: *Actor, to: i32) !bool {
    if (s.network.lines.len == 0 or s.ops.rides.items.len >= records.max_riders) return false;
    const c = a.duty.change orelse return false;
    const e = s.population.?.registry.get(c.person) orelse return false;
    const start = walk.cell(&park.world.get().map, e);
    const graph = &s.visits.graph;
    graph.search(paths.anchor(s, start), .staff);
    const route = s.network.planFor(graph, paths.anchor(s, to), paths.speed, s, 1, 1.05) orelse return false;
    const stop = s.network.stop(route.board) orelse return false;
    var trip = make(s, route);
    trip.commuter = c.person;
    var approach_path = walk.Path{};
    defer approach_path.deinit(s.allocator);
    if (try paths.plan(s, &approach_path, start, stop.walk, .commute) == .blocked) return false;
    try s.ops.rides.append(s.allocator, trip);
    std.mem.swap(walk.Path, &a.commute, &approach_path);
    return true;
}

pub fn takeGuest(s: *Simulation, p: *visits.Party, goal: visits.Plan, leaving: bool) !bool {
    if (s.network.lines.len == 0 or s.ops.rides.items.len >= records.max_riders) return false;
    const graph = &s.visits.graph;
    if (graph.distance(goal.cell)) |n| {
        if (n <= 60) return false;
    }
    const speed = p.members[0].row(&s.visitors)[g.SPEED];
    var energy: f64 = 1;
    for (p.people()) |m| energy = @min(energy, m.row(&s.visitors)[g.ENERGY]);
    const route = s.network.planFor(graph, goal.cell, speed, s, p.size, 1.05 + 0.3 * (1 - energy)) orelse return false;
    if (!leaving and graph.distance(goal.cell) != null and route.seconds + 45 > @as(f64, @floatFromInt(p.through -| s.time.tick)) / HZ) return false;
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

pub fn groupSize(s: *const Simulation, ride: Trip) u16 {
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
        c.version = if (try paths.plan(s, &a.commute, start, c.target, .commute) != .blocked) s.input.graph_version else 0;
    } else {
        const p = s.visits.party(ride.party) orelse return;
        graph.search(people.cell(s, p), .guest);
        // Visitor loads are refreshed later this tick. Resolve the door
        // from the current site, including after unrelated map edits.
        var target = p.goal;
        if (target.lot != 0) {
            target.cell = -1;
            if (s.buildings.get(target.lot)) |e| {
                if (e.ready <= s.time.tick and !e.broken and !s.ops.repairing(e.id))
                    target.cell = @import("../buildings/building_site.zig").access(m, e.definition(s.catalog.?.data()), e.site);
            }
        } else if (ride.leaving and std.mem.findScalar(i32, &m.gate, target.cell) == null) target.cell = -1;
        if (graph.distance(target.cell) != null) {
            if (@import("../visitors/visitors.zig").walkDirect(s, p, target, ride.leaving)) return;
        }
        @import("../visitors/visitor_service.zig").idle(s, p, 1);
        if (ride.leaving) p.through = @max(p.joined + 1, s.time.tick);
    }
}

fn recordWait(s: *Simulation, ride: *const Trip) void {
    if (ride.commuter != null) return;
    const line = s.network.line(ride.line) orelse return;
    if (line.index(ride.board) == null) return;
    const seconds = @as(f64, @floatFromInt(s.time.tick -| ride.from)) / HZ;
    s.visits.transit.learnWait(s.allocator, line.*, ride.board, seconds);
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
        if (ride.version != s.input.graph_version and try paths.plan(s, &a.commute, walk.cell(m, e), board.walk, .commute) == .blocked) return false;
        if (a.commute.advance(m, e, paths.speed)) waitAtStop(s, ride);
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

// Staffing can change line IDs, transfer points and which buses serve a
// stop without a graph revision. Keep the same place in the queue as long
// as the boarding platform and the onward connection are still available.
fn connected(s: *Simulation, ride: *Trip) !bool {
    const route = s.network.transfer(ride.board, ride.final) orelse return false;
    const board = s.network.stop(ride.board).?;
    ride.line = route.line;
    ride.alight = route.alight;
    if (ride.party != 0) {
        const p = s.visits.party(ride.party) orelse return error.InvalidBoarding;
        if (!ride.leaving and (s.time.tick >= p.through or (!s.buildings.open and p.lodging == 0))) return false;
    }
    if (ride.phase == .waiting) {
        if (s.time.tick - ride.from >= patience) return false;
        if (ride.version == s.input.graph_version) return true;
        const here = if (ride.commuter) |h|
            walk.cell(&park.world.get().map, s.population.?.registry.get(h).?)
        else
            people.cell(s, s.visits.party(ride.party).?);
        if (here == board.walk) {
            ride.version = s.input.graph_version;
            return true;
        }
        ride.phase = .walking;
        if (ride.party != 0) people.mode(s, s.visits.party(ride.party).?, g.S_WALK, 0, false);
    }
    return approach(s, ride, board);
}

/// Called before the drivers. Arrival order is measured at the boarding
/// stop, not when the passenger first chose to take a bus.
pub fn tick(s: *Simulation) !void {
    var i: usize = 0;
    while (i < s.ops.rides.items.len) {
        const ride = &s.ops.rides.items[i];
        if (ride.carrier) |h| {
            // A live driver reconciles occupied seats at the next safe
            // stop. A retired vehicle cannot make another call.
            if (s.population.?.registry.contains(h)) {
                if (ride.phase == .boarding) {
                    const a = s.ops.find(h) orelse return error.InvalidBoarding;
                    if (ride.commuter != null) {
                        if (doors.approach(s, &a.duty, ride)) seat(s, ride, a);
                    } else if (a.cabin.finished(s, ride)) settle(s, a, ride);
                }
                i += 1;
                continue;
            }
            alight(s, ride.*, fallback(-1), true);
        } else if (try connected(s, ride)) {
            i += 1;
            continue;
        }
        const lost = s.ops.rides.orderedRemove(i);
        s.ops.stats.missed += 1;
        if (lost.phase == .waiting and lost.commuter == null) {
            recordWait(s, &lost);
            if (s.visits.party(lost.party)) |party| {
                const mood = @import("../visitors/visitor_mood.zig");
                for (party.people()) |person| s.visits.feedback.note(person.handle.index).complaints |= mood.flag(.bus_slow);
            }
        }
        try resumeWalk(s, lost);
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
        if (ride.carrier == null or !ride.carrier.?.eql(h)) continue;
        if (ride.commuter == null or ride.phase == .aboard) follow(s, ride, h);
    }
}

fn settle(s: *Simulation, a: *Actor, ride: *Trip) void {
    a.cabin.settle(s.visits.party(ride.party).?);
    ride.phase = .aboard;
    ride.from = s.time.tick;
}

fn seat(s: *Simulation, ride: *Trip, a: *Actor) void {
    const h = a.duty.person;
    const n = groupSize(s, ride.*);
    ride.phase = .aboard;
    ride.from = s.time.tick;
    if (ride.commuter == null) {
        const p = s.visits.party(ride.party).?;
        for (p.members[0..p.size]) |passenger| s.scenario.rider(passenger.handle);
        @import("../visitors/visitor_service.zig").waited(s, p);
        people.mode(s, p, g.S_RIDE, 0, true);
    } else {
        s.ops.stats.bus_staff += 1;
        a.cabin.employee(s, &a.duty, ride.commuter.?);
    }
    s.ops.stats.boardings += n;
    follow(s, ride.*, h);
    s.events.emit(.{ .kind = .boarded, .tick = s.time.tick, .subject = h, .value = n, .detail = if (ride.commuter == null) "passengers" else "commuter" });
}

pub fn embark(s: *Simulation, d: *records.Duty, line: u32) void {
    if (d.phase != .calling or d.stop == 0 or d.seats == room) return;
    const owner = manual.active(s, d.person);
    var reserved: [room]*Trip = undefined;
    var count: usize = 0;
    while (d.seats < room) {
        // Board guests first. Keep each family together, but don't make a
        // smaller family miss the bus because the preceding one can't fit.
        var earliest: ?*Trip = null;
        for (s.ops.rides.items) |*ride| {
            if (ride.phase != .waiting or ride.board != d.stop or ride.line != line) continue;
            const n = groupSize(s, ride.*);
            if (n == 0 or n + d.seats > room) continue;
            if (earliest) |prior| {
                if (ride.commuter != null and prior.commuter == null) continue;
                if ((ride.commuter == null) == (prior.commuter == null) and ride.from >= prior.from) continue;
            }
            earliest = ride;
        }
        const ride = earliest orelse break;
        recordWait(s, ride);
        const size = groupSize(s, ride.*);
        d.seats += size;
        ride.carrier = d.person;
        ride.phase = .boarding;
        ride.from = s.time.tick;
        if (ride.commuter != null and !owner) continue;
        // Seat larger parties first within the set that actually fits.
        var i = count;
        while (i > 0 and groupSize(s, reserved[i - 1].*) < size) : (i -= 1) reserved[i] = reserved[i - 1];
        reserved[i] = ride;
        count += 1;
    }
    if (count == 0) return;
    const a = s.ops.find(d.person).?;
    for (reserved[0..count]) |ride| {
        if (ride.commuter != null) {
            seat(s, ride, a);
            continue;
        }
        a.cabin.board(s, d, s.visits.party(ride.party).?);
        seat(s, ride, a);
        ride.phase = .boarding;
    }
    a.cabin.schedule(s.time.tick, &a.exiting);
}

fn fallback(base: i32) i32 {
    const m = &park.world.get().map;
    for (m.gate) |door| if (door >= 0) return door;
    return walk.access(m, base, 8);
}

fn alight(s: *Simulation, ride: Trip, at: i32, interrupted: bool) void {
    const m = &park.world.get().map;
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
    s.events.emit(.{ .kind = .alighted, .tick = s.time.tick, .subject = ride.carrier.?, .value = groupSize(s, ride), .detail = if (interrupted) "interrupted" else "bus" });
}

pub fn unload(s: *Simulation, d: *records.Duty, stop: ?map.Stop, interrupted: bool) !void {
    return exchange(s, d, stop, if (interrupted) .diverted else .scheduled);
}

/// A manual request has no route ID. Preserve the real last and next
/// stops for handback, and keep the chosen footpath until the doors shut.
pub fn letOff(s: *Simulation, d: *records.Duty, cell: i32) !void {
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    d.phase = .calling;
    d.until = s.time.tick;
    d.job.cell = cell;
    try roadside(s, d, false);
}

pub fn roadside(s: *Simulation, d: *records.Duty, immediate: bool) !void {
    const m = &park.world.get().map;
    // A park edit can move a stop, cut the line or remove the actual
    // footpath. Only the last affects this walk. Prefer another local
    // path, then use the same safe return as a canceled service.
    if (!m.isVisitorCell(@mod(d.job.cell, m.n), @divTrunc(d.job.cell, m.n))) {
        const replacement = doors.nearby(s.population.?.registry.read(d.person).?);
        if (replacement < 0) {
            try exchange(s, d, null, .diverted);
            d.job.cell = -1;
            d.until = 0;
            return;
        }
        d.job.cell = replacement;
    }
    const curb = map.Stop{ .id = 0, .walk = d.job.cell, .road = -1 };
    try exchange(s, d, curb, if (immediate) .diverted else .roadside);
    if (immediate) {
        d.job.cell = -1;
        d.until = 0;
    }
}

/// A driver taking over or a forced diversion can start immediately.
/// Resolve anyone still at the door before the bus changes heading.
pub fn close(s: *Simulation, d: *records.Duty) !void {
    if (d.phase != .calling or (d.job.cell < 0 and !doors.holding(s, d))) return;
    try @import("../staff/staff_roster.zig").ensureRoutes(s);
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    if (d.job.cell >= 0) return roadside(s, d, true);
    const a = s.ops.find(d.person).?;
    for (s.ops.rides.items) |*ride| {
        if (ride.phase != .boarding or !ride.carrier.?.eql(d.person)) continue;
        if (ride.commuter != null) seat(s, ride, a) else settle(s, a, ride);
    }
    const stop = s.network.stop(d.stop);
    try exchange(s, d, stop, if (stop == null) .diverted else .closing);
}

pub fn stranded(s: *const Simulation, ride: Trip) bool {
    return ride.commuter != null and ride.phase == .aboard and s.time.tick - ride.from >= ride_patience;
}

// Scheduled calls allow transfers. A roadside call sends every rider
// onward on foot. Closing early or diverting clears the steps at once.
const Call = enum { scheduled, roadside, closing, diverted };
fn exchange(s: *Simulation, d: *records.Duty, stop: ?map.Stop, call: Call) !void {
    const interrupted = call == .roadside or call == .diverted;
    const a = s.ops.find(d.person).?;
    if (!a.occupied()) return;
    const line = s.network.line(d.post.lot);
    const cabin = &a.cabin;
    const owner = manual.active(s, d.person);
    var i: usize = 0;
    var guests_leaving: usize = 0;
    var staff_leaving: usize = 0;
    var started = false;
    defer if (started) a.exiting.schedule(s.time.tick, null);
    while (i < s.ops.rides.items.len) {
        const ride = &s.ops.rides.items[i];
        if (ride.carrier == null or !ride.carrier.?.eql(d.person)) {
            i += 1;
            continue;
        }
        // Re-evaluate from the actual stop. A vanished boarding stop is
        // immaterial now. A moved transfer may keep us on this very bus.
        if (ride.phase == .boarding and !interrupted) {
            i += 1;
            continue;
        }
        var next = if (interrupted or stranded(s, ride.*)) null else s.network.transfer(d.stop, ride.final);
        if (next) |route| {
            if (line != null and line.?.id == route.line) {
                if (ride.phase != .alighting) {
                    ride.alight = route.alight;
                    ride.line = route.line;
                    i += 1;
                    continue;
                }
                next = null; // Already leaving due to the ride time limit.
            }
        }
        const n = groupSize(s, ride.*);
        if (call == .roadside or (call == .scheduled and stop != null and (!owner or ride.commuter == null))) {
            if (ride.phase != .alighting) {
                if (ride.commuter == null) {
                    if (!cabin.leave(s, d, &a.exiting, s.visits.party(ride.party).?, guests_leaving)) {
                        i += 1;
                        continue;
                    }
                    d.seats -= n;
                    started = true;
                }
                ride.phase = .alighting;
                ride.from = s.time.tick;
                if (ride.commuter != null) ride.from += doors.exitDelay(staff_leaving);
            }
            if (ride.commuter) |h| {
                staff_leaving += 1;
                const done = doors.leave(s, d, ride, stop.?.walk);
                if (s.population.?.registry.read(h).?.vehicle == null) cabin.release(h);
                if (!done) {
                    i += 1;
                    continue;
                }
            } else {
                guests_leaving += n;
                if (ride.from == s.time.tick or !a.exiting.finished(s, ride)) {
                    i += 1;
                    continue;
                }
            }
        }
        const on_steps = ride.phase == .alighting and ride.commuter == null;
        if (ride.commuter) |h| {
            cabin.release(h);
        } else {
            const assigned = if (on_steps) &a.exiting else cabin;
            for (s.visits.party(ride.party).?.people()) |member| assigned.release(member.handle);
        }
        const lost = interrupted or (d.stop != ride.final and next == null);
        alight(s, ride.*, if (stop) |reached| reached.walk else fallback(d.base), lost);
        if (!on_steps) d.seats -= n;
        if (next) |route| {
            ride.board = route.board;
            ride.alight = route.alight;
            ride.line = route.line;
            ride.carrier = null;
            ride.transfers +|= 1;
            s.ops.stats.transfers += n;
            waitAtStop(s, ride);
            i += 1;
            continue;
        }
        if (lost) s.ops.stats.missed += 1;
        const finished = s.ops.rides.orderedRemove(i);
        try resumeWalk(s, finished);
    }
}

const t = std.testing;
const roster = @import("../staff/staff_roster.zig");
const driver = @import("bus_driver.zig");
pub const Fixture = struct {
    s: Simulation,
    bytes: []u8,

    // Two depots at opposite ends of one road. Initially only the
    // first has a driver. Stops 2 through 6 share a parallel pavement.
    fn init() !Fixture {
        errdefer park.world.shutdown();
        var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
        errdefer s.deinit();
        const m = &park.world.get().map;
        for (1..127) |x| {
            _ = m.setCell(@intCast(12 * 128 + x), park.map.PATH, 0, 0, 0, false);
            for (14..18) |z| _ = m.setCell(@intCast(z * 128 + x), park.map.ROAD, 0, 0, 0, false);
        }
        m.gate = .{ 12 * 128 + 13, -1 };
        const data = s.catalog.?.data();
        const idx = @import("../buildings/building_records.zig").typeIndex;
        for ([_]u16{ 4, 12, 30, 48, 86, 102, 112 }, 0..) |x, i| {
            const depot = i == 0 or i == 6;
            const kind = try idx(data, if (depot) "bus_depot" else "bus_stop");
            _ = try s.buildings.add(s.allocator, data, kind, .{ .x = x, .z = 14 - data.buildings[kind].size[1] }, 0);
        }
        _ = try s.buildings.add(s.allocator, data, try idx(data, "cleaning_hut"), .{ .x = 72, .z = 10 }, 0);
        s.time.tick = 1000;
        s.buildings.open = true;
        s.ops.vacancies.set(.bus_depot, 3);
        try roster.synchronize(&s);
        try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
        try t.expectEqual(5, s.network.stops.len);
        return .{ .bytes = island.bytes, .s = s };
    }

    pub fn interchange() !Fixture {
        var park_pair = try Fixture.init();
        errdefer park_pair.deinit();
        const s = &park_pair.s;
        const m = &park.world.get().map;
        // Four isolated stretches. Neither endpoint can be reached by
        // walking from the other, or even from the transfer platform.
        for ([_]usize{ 21, 70, 94 }) |x| _ = m.setCell(@intCast(12 * 128 + x), 0, 0, 0, 0, false);
        s.input.graph_version += 1;
        s.visitors.version = @floatFromInt(s.input.graph_version);
        try roster.employ(s, .{ .role = .bus_depot, .count = 2 });
        try roster.synchronize(s);
        try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
        try t.expectEqual(2, s.network.lines.len);
        try t.expectEqual(1, s.network.lines[0].id);
        try t.expectEqual(7, s.network.lines[1].id);
        return park_pair;
    }

    pub fn deinit(f: *Fixture) void {
        f.s.deinit();
        park.world.shutdown();
        t.allocator.free(f.bytes);
    }

    fn commuter(f: *Fixture, board: u32, final: u32, slot: u8) !records.Handle {
        const s = &f.s;
        const reg = &s.population.?.registry;
        const h = try reg.create(.staff, .{ .role = .commuter, .number = slot });
        walk.place(reg.get(h).?, walk.center(&park.world.get().map, s.network.stop(board).?.walk));
        s.ops.at(8, slot).?.duty.change = .{ .person = h, .target = s.network.stop(final).?.walk, .coming = true, .started = s.time.tick };
        var trip = make(s, s.network.transfer(board, final).?);
        trip.commuter = h;
        waitAtStop(s, &trip);
        try s.ops.rides.append(s.allocator, trip);
        return h;
    }

    fn call(f: *Fixture, depot: u32, at: u32) *Actor {
        const s = &f.s;
        const a = s.ops.at(depot, 0).?;
        const e = s.population.?.registry.get(a.duty.person).?;
        walk.place(e, walk.center(&park.world.get().map, s.network.stop(at).?.road));
        e.visible = true;
        a.duty.phase = .calling;
        a.duty.stop = at;
        a.duty.until = s.time.tick + doors.dwell;
        return a;
    }

    fn throughDoor(f: *Fixture, a: *Actor) !void {
        const s = &f.s;
        const since = s.time.tick;
        while (doors.holding(s, &a.duty) and s.time.tick < since + doors.limit) {
            s.time.tick += 1;
            try tick(s);
            try driver.tick(s, a, false);
        }
        try t.expect(!doors.holding(s, &a.duty));
        try t.expect(s.time.tick - since < doors.limit);
    }
};

test "lost stop during a leg interrupts only its riders and skips the missing call" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const lost = try f.commuter(2, 3, 0);
    const kept = try f.commuter(2, 6, 1);
    const bus = f.call(1, 2);
    try driver.tick(s, bus, false);
    try t.expectEqual(2, bus.duty.seats);
    try t.expectEqual(.calling, bus.duty.phase);
    try t.expectEqual(.boarding, s.ops.rides.items[0].phase);
    try f.throughDoor(bus);
    while (s.time.tick < bus.duty.until) {
        s.time.tick += 1;
        try driver.tick(s, bus, false);
    }
    try t.expectEqual(3, bus.duty.next_stop);

    _ = s.buildings.rows.orderedRemove(s.buildings.index(3).?);
    s.input.graph_version += 1;
    try roster.synchronize(s);
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    const a = s.ops.at(1, 0).?;
    try tick(s);
    try driver.tick(s, a, false);
    try t.expectEqual(4, a.duty.next_stop);
    for (0..600) |_| {
        if (a.duty.phase != .driving) break;
        s.time.tick += 1;
        try driver.tick(s, a, false);
    }
    try t.expectEqual(4, a.duty.stop);
    try t.expectEqual(.alighting, s.ops.rides.items[0].phase);
    try f.throughDoor(a);
    try t.expectEqual(1, a.duty.seats);
    try t.expectEqual(1, s.ops.rides.items.len);
    try t.expectEqual(1, s.ops.stats.missed);
    const reg = &s.population.?.registry;
    try t.expect(reg.get(lost).?.visible and reg.get(lost).?.vehicle == null);
    try t.expect(!s.ops.at(8, 0).?.commute.done());
    try t.expect(!reg.get(kept).?.visible and reg.get(kept).?.vehicle.?.eql(a.duty.person));
}

test "changing depot staffing updates queues and live transfers without a map edit" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    _ = try f.commuter(2, 6, 0);
    const waiting = try f.commuter(5, 6, 1);
    const first = f.call(1, 2);
    embark(s, &first.duty, 1);
    try f.throughDoor(first);
    const version = s.input.graph_version;
    const joined = s.ops.rides.items[1].from;
    s.time.tick += 10;
    try roster.employ(s, .{ .role = .bus_depot, .count = 2 });
    try roster.synchronize(s);
    try tick(s);
    try t.expectEqual(version, s.input.graph_version);
    try t.expectEqual(7, s.ops.rides.items[1].line);
    try t.expectEqual(joined, s.ops.rides.items[1].from);
    const hub = s.network.transfer(2, 6).?.alight;
    try t.expect(hub != 6);
    const a = f.call(1, hub);
    try unload(s, &a.duty, s.network.stop(hub), false);
    try f.throughDoor(a);
    try t.expectEqual(0, a.duty.seats);
    try t.expectEqual(7, s.ops.rides.items[0].line);
    try t.expectEqual(hub, s.ops.rides.items[0].board);
    try t.expectEqual(1, s.ops.stats.transfers);

    try roster.employ(s, .{ .role = .bus_depot, .count = 0 });
    try roster.synchronize(s);
    try tick(s);
    try t.expectEqual(0, s.ops.rides.items.len);
    try t.expectEqual(2, s.ops.stats.missed);
    try t.expect(s.population.?.registry.get(waiting).?.visible);
    for (0..2) |slot| try t.expect(!s.ops.at(8, @intCast(slot)).?.commute.done());
}

test "losing the carrier in a roster rebuild restores every guest and keeps the final walk" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const m = &park.world.get().map;
    m.gate[1] = m.gate[0] - 1;
    s.time.tick = 80 * HZ;
    s.visits.stats.credit = 2;
    while (@import("../visitors/visitor_arrivals.zig").sizeFor(s.visits.stats.sequence + 1) != 2) s.visits.stats.sequence += 1;
    try people.arrivals(s);
    const p = &s.visits.parties.items[0];
    const data = s.catalog.?.data();
    const kind = try @import("../buildings/building_records.zig").typeIndex(data, "restaurant");
    const lot = try s.buildings.add(s.allocator, data, kind, .{ .x = 98, .z = 12 - data.buildings[kind].size[1] }, 0);
    const restaurant = s.buildings.get(lot).?;
    const door = @import("../buildings/building_site.zig").access(m, restaurant.definition(data), restaurant.site);
    try t.expect(door >= 0);
    p.phase = .transit;
    p.goal = .{ .cell = door, .lot = lot, .service = .meal };
    var trip = make(s, s.network.transfer(2, 6).?);
    trip.party = p.id;
    waitAtStop(s, &trip);
    try s.ops.rides.append(s.allocator, trip);
    const a = f.call(1, 2);
    const h = a.duty.person;
    // A commuter arrived earlier, but these two paying visitors get
    // the final pair of seats first. Restore the other seats for the
    // carrier loss check below.
    _ = try f.commuter(2, 6, 0);
    s.ops.rides.items[1].from -= 1;
    a.duty.seats = 20;
    embark(s, &a.duty, 1);
    try t.expectEqual(.waiting, s.ops.rides.items[1].phase);
    try t.expectEqual(22, a.duty.seats);
    a.duty.seats -= 20;
    try t.expectEqual(p.size, a.duty.seats);
    try t.expect(travel.aboard(s, p, h));

    // Removing the vacant depot reduces capacity below the number of
    // vacant posts, indirectly retiring the other depot's occupied bus.
    _ = s.buildings.rows.orderedRemove(s.buildings.index(7).?);
    s.input.graph_version += 1;
    s.visitors.version = @floatFromInt(s.input.graph_version);
    try roster.synchronize(s);
    try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    try t.expect(!s.population.?.registry.contains(h));
    try tick(s);
    try t.expectEqual(0, s.ops.rides.items.len);
    try t.expectEqual(.walking, p.phase);
    try t.expectEqual(lot, p.goal.lot);
    try t.expectEqual(door, p.goal.cell);
    for (p.people()) |person| {
        const e = s.population.?.registry.get(person.handle).?;
        try t.expect(e.visible and e.vehicle == null);
    }
}

test "a stranded commuter gets off at the next open doors even with the line intact" {
    var f = try Fixture.init();
    defer f.deinit();
    const s = &f.s;
    const h = try f.commuter(2, 6, 0);
    const a = f.call(1, 2);
    embark(s, &a.duty, 1);
    try f.throughDoor(a);
    s.time.tick += ride_patience;
    _ = f.call(1, 3);
    try unload(s, &a.duty, s.network.stop(3), false);
    try t.expectEqual(.alighting, s.ops.rides.items[0].phase);
    try f.throughDoor(a);
    try t.expect(s.population.?.registry.get(h).?.visible);
    try t.expectEqual(0, a.duty.seats);
    try t.expectEqual(0, s.ops.rides.items.len);
    try t.expectEqual(1, s.ops.stats.missed);
}

test "open-operate four guests change at one shared stop and reach a disconnected path in both directions" {
    for ([_][2]u32{ .{ 2, 6 }, .{ 6, 2 } }) |pair| {
        var f = try Fixture.interchange();
        defer f.deinit();
        const s = &f.s;
        const m = &park.world.get().map;
        const from = s.network.stop(pair[0]).?.walk;
        const target = s.network.stop(pair[1]).?.walk + 4;
        const via = s.network.transfer(pair[0], pair[1]).?.alight;
        try t.expectEqual(4, via);
        const hub = s.network.stop(via).?.walk;
        try @import("../../tests/open_operate_test.zig").admitFamily(s);
        const p = &s.visits.parties.items[0];
        const leader = p.leader();
        try t.expectEqual(4, p.size);
        travel.place(s, p, walk.center(m, from), null);
        try s.population.?.sync(&s.visitors);
        s.visits.graph.search(from, .guest);
        try t.expect(s.visits.graph.distance(target) == null and s.visits.graph.distance(hub) == null);
        try t.expect(try takeGuest(s, p, .{ .cell = target }, false));
        try tick(s);
        for ([_][2]u32{ .{ pair[0], via }, .{ via, pair[1] } }, 0..) |leg, i| {
            const trip = s.ops.inTransit(p.id).?.*;
            try t.expectEqual(.waiting, trip.phase);
            try t.expectEqual(leg[0], trip.board);
            try t.expectEqual(leg[1], trip.alight);
            try t.expectEqual(pair[1], trip.final);
            try t.expectEqual(i, trip.transfers);
            const coach = f.call(trip.line, trip.board);
            embark(s, &coach.duty, trip.line);
            try t.expectEqual(p.size, coach.duty.seats);
            try f.throughDoor(coach);
            try t.expectEqual(.aboard, s.ops.inTransit(p.id).?.phase);
            for (p.people()) |person| try t.expect(s.population.?.registry.read(person.handle).?.vehicle.?.eql(coach.duty.person));
            _ = f.call(trip.line, trip.alight);
            try unload(s, &coach.duty, s.network.stop(trip.alight), false);
            try f.throughDoor(coach);
            try t.expectEqual(0, coach.duty.seats);
            try t.expectEqual(s.network.stop(trip.alight).?.walk, people.cell(s, p));
            try t.expect(p.leader().eql(leader) and p.size == 4);
            for (p.people()) |person| {
                const e = s.population.?.registry.read(person.handle).?;
                try t.expect(e.vehicle == null and e.visible);
            }
        }
        try t.expect(s.ops.inTransit(p.id) == null);
        try t.expectEqual(4, s.ops.stats.transfers);
        try t.expectEqual(0, s.ops.stats.missed);
        try t.expectEqual(.walking, p.phase);
        try t.expectEqual(target, p.goal.cell);
        for (0..400) |_| {
            for (p.people()) |person| _ = s.visitors.kernel.stepOne(person.handle.index, @import("../../integration/clock.zig").TICK, @floatFromInt(s.input.graph_version));
            if (people.cell(s, p) == target) break;
        }
        try t.expectEqual(target, people.cell(s, p));
    }
}
