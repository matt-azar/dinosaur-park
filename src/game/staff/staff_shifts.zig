//! Shift changes leave a worker's registry handle and assignment intact.
//! An incoming worker walks or takes a bus to the post. At handover the
//! old worker gets a separate generation-checked handle for the trip home.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const posts = @import("staff_posts.zig");
const roster = @import("staff_roster.zig");
const walk = @import("staff_walk.zig");
const bus = @import("../vehicles/bus_service.zig");
const outings = @import("staff_outings.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Entity = @import("../simulation/entities.zig").Entity;
const Actor = records.Actor;
const Duty = records.Duty;
const HZ = @import("../../integration/clock.zig").HZ;
const paths = @import("staff_paths.zig");
const speed = paths.speed;

fn inTransit(s: *const Simulation, person: records.Handle) bool {
    for (s.ops.rides.items) |trip| {
        if (trip.commuter) |h| if (h.eql(person)) return true;
    }
    return false;
}

/// Drivers finish the current trip before relief. A bus taking its own
/// relief to work must reach the drop-off before it can return to base.
pub fn reliefDue(s: *const Simulation, a: *const Actor) bool {
    const change = a.duty.change orelse return false;
    return change.coming and s.time.tick >= a.duty.next_shift and !inTransit(s, change.person);
}

fn home(s: *const Simulation, d: *const Duty) i32 {
    const at = paths.door(s, d.post.home);
    if (at >= 0 or d.post.home != 0) return at;
    const m = &park.world.get().map;
    const landing = @import("../../world/island.zig").landingCell(@intCast(m.n));
    return walk.access(m, @intCast(landing), 8);
}

fn workplace(s: *Simulation, d: *const Duty) i32 {
    if (d.person.kind == .vehicle) return paths.door(s, d.post.lot);
    const employee = s.population.?.registry.get(d.person).?;
    return if (employee.visible) walk.cell(&park.world.get().map, employee) else -1;
}

fn distanceSquared(x: f64, z: f64) f64 {
    return x * x + z * z;
}

fn departing(s: *Simulation, d: *const Duty, day: u64) bool {
    const now = s.time.tick;
    if (now >= d.next_shift) return true;
    // Stagger travel estimates over half a second. Nobody needs a door
    // search outside the 20% lead window.
    const offset = (@as(u64, d.post.lot) * 3 + d.post.slot) % 8;
    if (d.next_shift - now > day / 5 or now % 8 != offset) return false;
    const from = home(s, d);
    const to = workplace(s, d);
    if (from < 0 or to < 0) return false;
    const m = &park.world.get().map;
    const bed = walk.center(m, from);
    const post = walk.center(m, to);
    const meters = @sqrt(distanceSquared(post.x - bed.x, post.z - bed.z));
    const lead: u64 = @intFromFloat(@ceil(meters * 1.4 * HZ / speed));
    return now >= d.post.departure(d.next_shift, day, lead);
}

fn start(s: *Simulation, a: *Actor, h: records.Handle, coming: bool) void {
    const d = &a.duty;
    const now = s.time.tick;
    if (a.outing.active()) {
        s.population.?.registry.get(h).?.visible = true;
        a.outing = .{};
    }
    a.commute.finish();
    d.change = .{ .person = h, .coming = coming, .started = now, .target = if (coming) workplace(s, d) else home(s, d) };
    s.ops.stats.commuters +|= 1;
    s.events.emit(.{ .kind = .commute, .tick = now, .subject = h, .value = d.post.lot, .detail = if (coming) "work" else "home" });
}

fn sendRelief(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const door = home(s, d);
    var e = Entity{ .role = .commuter, .number = roster.number(d.post, d.shift ^ 1), .visible = door >= 0 };
    if (door >= 0) walk.place(&e, walk.center(&park.world.get().map, door));
    const h = try s.population.?.registry.create(.staff, e);
    start(s, a, h, true);
}

// Retarget a moving walker every two seconds. An edit invalidates the
// previous route immediately. Staff never jump a gap between paths.
fn travel(s: *Simulation, a: *Actor, runner: *Entity) !bool {
    const d = &a.duty;
    const c = &d.change.?;
    const m = &park.world.get().map;
    const now = s.time.tick;
    const changed = c.version != s.input.graph_version;
    const first = c.next_attempt == 0;
    if (changed or now >= c.next_attempt) {
        const target = if (c.coming) workplace(s, d) else if (a.outing.active()) a.outing.goal else home(s, d);
        const moved = c.target != target;
        c.target = target;
        c.version = s.input.graph_version;
        c.next_attempt = now + 2 * HZ;
        if (changed or moved) a.commute.finish();
        if (!runner.visible and c.coming) {
            const at = home(s, d);
            if (at >= 0) {
                walk.place(runner, walk.center(m, at));
                runner.visible = true;
            }
        }
        if (runner.visible and target >= 0 and a.commute.done()) {
            const from = walk.cell(m, runner);
            const mode = try paths.plan(s, &a.commute, from, target, .commute);
            // Ask once per departure. Prefer a real bus to a walk over
            // open land, and consider it for paved trips over 60 cells.
            // Alighting and timing out resume the walk with no new wait.
            if (first and (mode != .paved or a.commute.cells.items.len >= 60) and try bus.takeStaff(s, a, target)) return true;
        }
    }
    if (!a.commute.done()) {
        _ = a.commute.advance(m, runner, speed);
    } else walk.halt(runner);
    return false;
}

fn nearWorker(s: *Simulation, runner: *const Entity, employee: *const Entity) bool {
    if (!runner.visible or !employee.visible or distanceSquared(runner.x - employee.x, runner.z - employee.z) > 9) return false;
    const m = &park.world.get().map;
    const from = walk.cell(m, runner);
    const to = walk.cell(m, employee);
    if (from < 0 or to < 0) return false;
    if (from == to) return true;
    // A nearby worker across a fence or canal is still out of reach.
    const graph = &s.visits.graph;
    graph.search(from, .staff);
    return graph.distance(to) == 1;
}

fn atBase(s: *const Simulation, d: *const Duty, e: *const Entity) bool {
    if (d.phase != .idle or d.occupied()) return false;
    if (d.base < 0) return !e.visible;
    if (@import("../vehicles/vehicle_garage.zig").parkedAtPost(s, d.person, e)) return true;
    const at = walk.center(&park.world.get().map, d.base);
    return distanceSquared(at.x - e.x, at.z - e.z) <= 9;
}

fn arrived(a: *const Actor, e: *const Entity) bool {
    const c = a.duty.change.?;
    return e.visible and c.target >= 0 and a.commute.done() and walk.cell(&park.world.get().map, e) == c.target;
}

fn retire(s: *Simulation, a: *Actor) void {
    const h = a.duty.change.?.person;
    const removed = s.population.?.registry.remove(h);
    std.debug.assert(removed);
    a.duty.change = null;
    a.outing = .{};
    a.commute.finish();
}

fn handover(s: *Simulation, a: *Actor, late: bool, day: u64) !void {
    const d = &a.duty;
    const now = s.time.tick;
    const reg = &s.population.?.registry;
    // Copy coordinates before touching the staff pool. Creating the next
    // commuter can move both of the old rows.
    const from = if (!late and d.person.kind == .staff) d.person else d.change.?.person;
    const at = reg.get(from).?.*;
    const going = try reg.create(.staff, .{
        .role = .commuter,
        .number = roster.number(d.post, d.shift),
        .x = at.x,
        .y = at.y,
        .z = at.z,
        .visible = at.visible,
    });
    retire(s, a);
    d.shift ^= 1;
    reg.get(d.person).?.number = roster.number(d.post, d.shift);
    d.next_shift = d.post.nextChange(now, day);
    // A lengthy trip may have spanned a scheduled handover.
    if (d.post.shiftAt(d.next_shift, day) == d.shift) d.next_shift = d.post.nextChange(d.next_shift, day);
    s.ops.stats.changes +|= 1;
    if (late) s.ops.stats.late +|= 1;
    s.events.emit(.{ .kind = .handover, .tick = now, .subject = d.person, .value = d.post.lot, .detail = if (late) "late" else @tagName(d.post.role) });
    start(s, a, going, false);
    outings.afterWork(s, a);
}

pub fn tick(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (!d.post.rotates()) return;
    const now = s.time.tick;
    const day = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    if (d.change == null) {
        if (!departing(s, d, day)) return;
        try sendRelief(s, a);
    }
    var c = &d.change.?;
    if (inTransit(s, c.person)) return;
    const reg = &s.population.?.registry;
    const runner = reg.get(c.person) orelse return error.MissingEmployee;
    // If the outgoing worker is still on foot by the next change, turn
    // them around. An active bus trip is always completed first.
    if (!c.coming and departing(s, d, day)) {
        start(s, a, c.person, true);
        c = &d.change.?;
    }
    if (a.outing.active()) {
        if (!outings.current(s, a) or (a.outing.until != 0 and now >= a.outing.until)) {
            start(s, a, c.person, false);
            c = &d.change.?;
        } else if (a.outing.until != 0) return;
    }
    if (try travel(s, a, runner)) return;
    if (a.outing.active()) {
        if (arrived(a, runner)) {
            try outings.arrive(s, a, runner);
        } else if (a.commute.done()) {
            // No reachable route to a changed or isolated destination.
            start(s, a, c.person, false);
        }
        return;
    }
    if (!c.coming) {
        const stranded = a.commute.done() and now - c.started >= posts.patience_ticks;
        if (arrived(a, runner) or stranded or !runner.visible) retire(s, a);
        return;
    }
    if (now < d.next_shift) return;
    const employee = reg.get(d.person) orelse return error.MissingEmployee;
    if (d.person.kind == .vehicle and !atBase(s, d, employee)) return;
    const met = if (d.person.kind == .vehicle) arrived(a, runner) else nearWorker(s, runner, employee);
    if (met or now - d.next_shift >= posts.patience_ticks) try handover(s, a, !met, day);
}

const t = std.testing;
const Fixture = struct {
    bytes: []u8,
    s: Simulation,
    const due = 1600;
    const gap = 28 * 128 + 63;
    const Home = enum { mainland, lodge, hotel };
    fn init(house: Home, driver: bool) !Fixture {
        errdefer park.world.shutdown();
        var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(t.allocator);
        defer catalog.deinit();
        const island = try @import("../../world/island.zig").create(t.allocator, &catalog, 12345, 128);
        errdefer t.allocator.free(island.bytes);
        var s = try Simulation.init(try @import("../../saves/format.zig").Capture.parse(island.bytes), t.allocator);
        errdefer s.deinit();
        const m = &park.world.get().map;
        for (48..76) |x| _ = m.setCell(@intCast(28 * 128 + x), park.map.PATH, 0, 0, 0, false);
        m.gate[0] = 28 * 128 + 50;
        const data = s.catalog.?.data();
        const idx = @import("../buildings/building_records.zig").typeIndex;
        _ = try s.buildings.add(s.allocator, data, try idx(data, if (driver) "security_post" else "cleaning_hut"), .{ .x = 72, .z = 26 }, 0);
        if (house != .mainland) {
            const type_id = try idx(data, if (house == .lodge) "staff_lodge" else "resort");
            _ = try s.buildings.add(s.allocator, data, type_id, .{ .x = 50, .z = if (house == .lodge) 24 else 22 }, 0);
        }
        s.time.tick = 1000;
        s.ops.vacancies.set(.cleaning, 1);
        try roster.synchronize(&s);
        try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
        const actor = s.ops.at(1, if (driver) 2 else 0).?;
        actor.duty.next_shift = due;
        try t.expect(actor.duty.base >= 0);
        try t.expect(home(&s, &actor.duty) >= 0 and home(&s, &actor.duty) < gap);
        try t.expectEqual(if (house == .mainland) @as(u32, 0) else 2, actor.duty.post.home);
        return .{ .s = s, .bytes = island.bytes };
    }
    fn deinit(self: *Fixture) void {
        self.s.deinit();
        park.world.shutdown();
        t.allocator.free(self.bytes);
    }
    fn run(self: *Fixture, to: u64) !void {
        const s = &self.s;
        const active = &s.ops.actors.items[s.ops.actors.items.len - 1];
        while (s.time.tick < to) {
            s.time.tick += 1;
            park.world.get().tick = s.time.tick;
            try tick(s, active);
        }
    }
    fn cut(self: *Fixture, blocked: bool) !void {
        const s = &self.s;
        const m = &park.world.get().map;
        _ = m.setCell(gap, if (blocked) 0 else park.map.PATH, 0, 0, 0, false);
        for (0..128) |z| _ = m.setEdge(1, @intCast(z * 129 + 63), if (blocked) park.map.FENCE_BASIC else park.map.FENCE_NONE);
        s.input.graph_version += 1;
        try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    }
};

test "an incoming worker resumes mid-leg and the old worker returns on a separate handle" {
    var f = try Fixture.init(.lodge, false);
    defer f.deinit();
    const s = &f.s;
    const reg = &s.population.?.registry;
    const first = s.ops.at(1, 0).?;
    const paid = first.duty.person;
    const number = reg.get(paid).?.number;
    try f.run(1260);
    const incoming = first.duty.change.?.person;
    try t.expect(first.duty.change.?.coming and first.commute.cursor > 0 and !first.commute.done());
    try t.expectEqual(2, reg.count(.staff));
    var office = std.Io.Writer.Allocating.init(t.allocator);
    defer office.deinit();
    var people = std.Io.Writer.Allocating.init(t.allocator);
    defer people.deinit();
    try s.ops.writeState(&office.writer);
    try reg.writeState(&people.writer);

    try f.run(Fixture.due);
    try t.expect(!reg.contains(incoming));
    try t.expect(first.duty.person.eql(paid));
    try t.expect(reg.get(paid).?.number != number);
    try t.expectEqual(.commuter, reg.get(first.duty.change.?.person).?.role);
    try t.expectEqual(number, reg.get(first.duty.change.?.person).?.number);
    try t.expect(!first.duty.change.?.coming);
    // The worker can stop for a short outing before returning home.
    try f.run(2800);
    try t.expect(first.duty.change == null);
    try t.expectEqual(1, reg.count(.staff));
    try t.expectEqual(1, s.ops.stats.changes);
    try t.expectEqual(0, s.ops.stats.late);
    try t.expectEqual(2, s.ops.stats.commuters);
    var expected = std.Io.Writer.Allocating.init(t.allocator);
    defer expected.deinit();
    try s.ops.writeState(&expected.writer);
    try reg.writeState(&expected.writer);

    s.time.tick = 1260;
    reg.deinit();
    reg.* = try @import("../simulation/entities.zig").Registry.restore(people.written(), s.allocator);
    s.ops.deinit(s.allocator);
    s.ops = try records.Office.restore(s.allocator, office.written(), reg, &s.buildings, s.time.tick, s.input.graph_version);
    try roster.synchronize(s);
    // The worker can stop for a short outing before returning home.
    try f.run(2800);
    var replay = std.Io.Writer.Allocating.init(t.allocator);
    defer replay.deinit();
    try s.ops.writeState(&replay.writer);
    try reg.writeState(&replay.writer);
    try t.expectEqualSlices(u8, expected.written(), replay.written());
}

test "a dry gap permits a relief walk, a distant path detour is for commuters only" {
    var f = try Fixture.init(.mainland, false);
    defer f.deinit();
    const s = &f.s;
    const m = &park.world.get().map;
    try f.run(1220);
    // A handover on grass starts with a short walk to the nearest path
    // and follows the pavement for the long leg, including bollards.
    var path = walk.Path{};
    defer path.deinit(s.allocator);
    for (29..32) |z| _ = m.setCell(@intCast(z * 128 + 52), 0, 0, 0, 0, false);
    s.input.graph_version += 1;
    try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    try t.expectEqual(.paved, try paths.plan(s, &path, 31 * 128 + 52, 28 * 128 + 72, .commute));
    try t.expectEqual(28 * 128 + 52, path.cells.items[2]);
    for (path.cells.items[2..]) |id| try t.expect(m.isStaffCell(@mod(id, 128), @divTrunc(id, 128)));
    _ = m.setCell(Fixture.gap, 0, 0, 0, 0, false);
    s.input.graph_version += 1;
    try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
    try f.run(Fixture.due);
    try t.expectEqual(1, s.ops.stats.changes);
    try t.expectEqual(0, s.ops.stats.late);
    for ([_]usize{ 3, 7 }) |detour| {
        for (0..detour) |k| {
            for ([_]usize{ 60, 66 }) |x| _ = m.setCell(@intCast((28 + k) * 128 + x), park.map.PATH, 0, 0, 0, false);
        }
        for (60..67) |x| _ = m.setCell(@intCast((28 + detour) * 128 + x), park.map.PATH, 0, 0, 0, false);
        s.input.graph_version += 1;
        try s.visits.graph.ensure(s.allocator, m, s.input.graph_version);
        const from = Fixture.gap - 3;
        const to = Fixture.gap + 3;
        try t.expectEqual(.paved, try paths.plan(s, &path, from, to, .commute));
        for (path.cells.items) |id| try t.expect(m.isStaffCell(@mod(id, 128), @divTrunc(id, 128)));
        try t.expectEqual(if (detour == 3) paths.Mode.paved else .ground, try paths.plan(s, &path, from, to, .gardening));
        // Keep the ground dry and remove only the top of this detour.
        for (61..66) |x| _ = m.setCell(@intCast((28 + detour) * 128 + x), 0, 0, 0, 0, false);
    }
}

test "a mid-walk fence waits for repair or records a late handover at the deadline" {
    for ([_]bool{ true, false }) |repair| {
        var f = try Fixture.init(.mainland, false);
        defer f.deinit();
        const s = &f.s;
        const a = s.ops.at(1, 0).?;
        const reg = &s.population.?.registry;
        try f.run(1220);
        const h = a.duty.change.?.person;
        const before = reg.get(h).?.x;
        try t.expect(walk.cell(&park.world.get().map, reg.get(h).?) < Fixture.gap);
        try f.cut(true);
        try f.run(Fixture.due);
        try t.expectEqual(before, reg.get(h).?.x);
        try t.expect(a.commute.done());
        try t.expectEqual(0, s.ops.stats.changes);
        if (repair) {
            try f.cut(false);
        } else {
            try f.run(Fixture.due + posts.patience_ticks - 1);
            try t.expectEqual(0, s.ops.stats.changes);
        }
        try f.run(Fixture.due + posts.patience_ticks);
        try t.expectEqual(1, s.ops.stats.changes);
        try t.expectEqual(@as(u64, @intFromBool(!repair)), s.ops.stats.late);
        try t.expect(!reg.contains(h));
        try f.run(Fixture.due + posts.patience_ticks + 600);
        try t.expectEqual(1, reg.count(.staff));
        try t.expect(a.duty.change == null);
    }
}

test "a relief driver finishes a bus journey and waits for a free vehicle at its post" {
    var f = try Fixture.init(.hotel, true);
    defer f.deinit();
    const s = &f.s;
    const a = s.ops.at(1, 2).?;
    const d = &a.duty;
    const reg = &s.population.?.registry;
    const driver = d.person;
    try t.expectEqual(.vehicle, driver.kind);
    try f.run(1250);
    const relief = d.change.?.person;
    const pos = reg.get(relief).?.*;
    try s.ops.rides.append(s.allocator, .{ .commuter = relief, .line = 1, .board = 1, .alight = 2, .final = 2, .from = s.time.tick, .version = s.input.graph_version, .phase = .waiting });
    try f.run(1650);
    try t.expect(!reliefDue(s, a));
    try t.expectEqualDeep(pos, reg.get(relief).?.*);
    try t.expectEqual(0, s.ops.stats.changes);
    _ = s.ops.rides.orderedRemove(0);
    try t.expect(reliefDue(s, a));
    d.phase = .driving;
    d.seats = 1;
    try f.run(2050);
    try t.expectEqual(0, s.ops.stats.changes);
    d.phase = .idle;
    try f.run(2060);
    try t.expectEqual(0, s.ops.stats.changes);
    d.seats = 0;
    reg.get(driver).?.x += 20;
    try f.run(2070);
    try t.expectEqual(0, s.ops.stats.changes);
    walk.place(reg.get(driver).?, walk.center(&park.world.get().map, d.base));
    try f.run(2071);
    try t.expectEqual(1, s.ops.stats.changes);
    try t.expect(!reg.contains(relief));
    try t.expect(d.person.eql(driver));
    try t.expect(!reliefDue(s, a));
    try f.run(2580);
    try t.expectEqual(2, reg.count(.staff)); // two guards on foot
    try t.expectEqual(1, reg.count(.vehicle));
    try t.expectEqual(0, s.ops.stats.late);
}

test "a moving worker can hand over en route without losing the current assignment" {
    var f = try Fixture.init(.lodge, false);
    defer f.deinit();
    const s = &f.s;
    const a = s.ops.at(1, 0).?;
    const d = &a.duty;
    try f.run(1260);
    const person = d.person;
    const cell = 28 * 128 + 53;
    const e = s.population.?.registry.get(person).?;
    walk.place(e, walk.center(&park.world.get().map, cell));
    d.phase = .working;
    d.job = .{ .task = .sweep, .cell = cell };
    d.until = 2000;
    try f.run(1450);
    try t.expectEqual(cell, d.change.?.target);
    try f.run(Fixture.due);
    try t.expectEqual(1, s.ops.stats.changes);
    try t.expectEqual(0, s.ops.stats.late);
    try t.expect(d.person.eql(person));
    try t.expectEqual(.working, d.phase);
    try t.expectEqual(.sweep, d.job.task);
    try t.expectEqual(2000, d.until);
    try t.expectEqual(cell, d.job.cell);
}

test "closing a position retires the worker and the incoming rider together" {
    var f = try Fixture.init(.lodge, false);
    defer f.deinit();
    const s = &f.s;
    try f.run(1250);
    const d = &s.ops.at(1, 0).?.duty;
    const hired = d.person;
    const commute = d.change.?.person;
    try s.ops.rides.append(s.allocator, .{ .commuter = commute, .line = 1, .board = 1, .alight = 2, .final = 2, .from = s.time.tick, .version = s.input.graph_version, .phase = .waiting });
    try roster.employ(s, .{ .role = .cleaning, .count = 0 });
    try roster.synchronize(s);
    const reg = &s.population.?.registry;
    try t.expect(!reg.contains(hired) and !reg.contains(commute));
    try t.expectEqual(0, reg.count(.staff));
    try t.expectEqual(0, s.ops.rides.items.len);
    try t.expectEqual(0, s.ops.actors.items.len);
    try t.expectEqual(1, s.ops.stats.hired);
    try t.expectEqual(1, s.ops.stats.dismissed);
}

test "staff response: a shift handover and a lodge trip both reach a stand and return home before relief" {
    for ([_]bool{ true, false }) |from_bed| {
        var f = try Fixture.init(.lodge, false);
        defer f.deinit();
        const s = &f.s;
        const data = s.catalog.?.data();
        const idx = @import("../buildings/building_records.zig").typeIndex;
        const stand = try s.buildings.add(s.allocator, data, try idx(data, "food_stand"), .{ .x = 61, .z = 26 }, 0);
        try s.submit(.{ .price = .{ .key = "food_stand", .value = 47 } });
        const till = s.economy.?.cash;
        const paid = s.ops.services.outing_sales;
        const world = park.world.get();
        const a = s.ops.at(1, 0).?;
        const d = &a.duty;
        const origin = if (from_bed) home(s, d) else workplace(s, d);
        // Hold the draw constant at a stand visit to compare the final
        // tick of availability with the first tick of the relief cutoff.
        var now: u64 = 1200;
        while (now < 500000) : (now += HZ) {
            world.tick = now;
            var draw = world.random(d.key(), 0x7374726f6c6c);
            if (draw.float() >= 0.8) continue;
            if (from_bed) {
                var choose = world.random(0, 0x6c6f646765);
                if (choose.float() * data.settings.day_length >= 0.15) continue;
            } else {
                var choose = world.random(d.key(), 0x6c65617665);
                if (choose.float() >= 0.3) continue;
            }
            break;
        }
        try t.expect(now < 500000);
        s.time.tick = now;
        if (from_bed) {
            d.next_shift = now + 90 * HZ - 1;
            try outings.fromLodge(s);
            try t.expect(d.change == null);
            d.next_shift += 1;
            try outings.fromLodge(s);
        } else {
            d.next_shift = now;
            try sendRelief(s, a);
            const person = s.population.?.registry.get(d.change.?.person).?;
            walk.place(person, walk.center(&world.map, origin));
            try tick(s, a);
            try t.expectEqual(1, s.ops.stats.changes);
        }
        try t.expectEqual(stand, a.outing.venue);
        const employee = d.change.?.person;
        try t.expectEqual(origin, walk.cell(&world.map, s.population.?.registry.get(employee).?));
        while (a.outing.until == 0 and s.time.tick < now + 45 * HZ) try f.run(s.time.tick + 1);
        const arrived_at = s.time.tick;
        try t.expect(a.outing.until >= arrived_at + 14 * HZ and a.outing.until <= arrived_at + 24 * HZ);
        try t.expectEqual(walk.cell(&world.map, s.population.?.registry.get(employee).?), paths.door(s, stand));
        try t.expectEqual(till + 47, s.economy.?.cash);
        try f.run(a.outing.until);
        try t.expect(!a.outing.active());
        try t.expectEqual(home(s, d), d.change.?.target);
        while (d.change != null and s.time.tick < now + 80 * HZ) try f.run(s.time.tick + 1);
        try t.expect(d.change == null and s.time.tick < d.next_shift);
        try t.expect(s.population.?.registry.get(employee) == null);
        try t.expectEqual(paid + 47, s.ops.services.outing_sales);
    }
}
