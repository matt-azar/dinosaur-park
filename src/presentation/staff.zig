//! The roster follows a registry lifetime, including when another employee
//! leaves or a new shift starts. Payroll decisions go through the same
//! dispatcher as scripted orders.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const Orbit = @import("rendering/camera.zig").Orbit;
const Feedback = @import("edit.zig").Feedback;
const residents = @import("residents.zig");
const payroll = @import("../game/economy/economy_payroll.zig");
const records = @import("../game/staff/operation_records.zig");
const economy = @import("../game/economy/economy.zig");
const entities = @import("../game/simulation/entities.zig");
const HZ = @import("../integration/clock.zig").HZ;

pub const Role = payroll.Role;
const hud = @import("../ui/hud/hud.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const operations = @import("../game/staff/operations.zig");
pub const Page = enum { staff, shifts, vehicles, dispatch, repairs, transport };
pub const Action = union(enum) {
    page: Page,
    role: Role,
    change: struct { role: Role, hire: bool },
    inspect: entities.Handle,
    next,
    request: operations.Dispatch,
    contractor: u32,
};
pub const draw = @import("../ui/management/roster.zig").draw;

const roles = std.enums.values(Role);
pub const pages = roles.len + 1; // clinics have their own fixed-salary medics

/// Test the flying aircraft at its rendered height before handling a
/// terrain click. The rotor disk is mostly air, so aim at the cabin or tail.
pub fn pickFlight(w: *const Simulation, ray: @import("../ui/hud/minimap.zig").Ray, ground: ?geo.Vec) ?entities.Handle {
    const pop = if (w.population) |*p| p else return null;
    var best = if (ground) |hit| geo.dot(geo.sub(hit, ray.eye), ray.dir) else std.math.inf(f32);
    var chosen: ?entities.Handle = null;
    for (w.ops.actors.items) |*a| {
        if (a.duty.post.role != .helicopter or a.flight.stage == .docked) continue;
        const h = a.duty.person;
        const e = pop.registry.read(h) orelse continue;
        if (!e.visible) continue;
        const base = residents.dutyPosition(e, w.time.alpha());
        const yaw: f32 = @floatCast(@import("../game/player/owner_ride.zig").yaw(w, h, e));
        const depth = airframe(ray, base, yaw) orelse continue;
        if (depth >= best) continue;
        best = depth;
        chosen = h;
    }
    return chosen;
}

/// Distance along the ray to a helicopter's cabin or tail.
pub fn airframe(ray: @import("../ui/hud/minimap.zig").Ray, base: geo.Vec, yaw: f32) ?f32 {
    var best: ?f32 = null;
    for ([_]f32{ 0.5, -1.5, -3.5 }, [_]f32{ 1.8, 1.2, 0.9 }) |along, radius| {
        const center = geo.local(base, yaw, .{ 0, 1.2, along });
        const offset = geo.sub(center, ray.eye);
        const depth = geo.dot(offset, ray.dir);
        if (depth <= 0 or depth >= best orelse std.math.inf(f32)) continue;
        const gap = geo.sub(offset, geo.mul(ray.dir, depth));
        const reach = @max(radius, depth * 0.011);
        if (geo.dot(gap, gap) > reach * reach) continue;
        best = depth;
    }
    return best;
}

pub const Worker = struct {
    role: entities.Role,
    number: u32,
    lot: u32,
    phase: records.Phase,
    task: records.Task,
    shift: ?u8,
    seconds: u64,
    handover: bool,
    blocked: bool,
    seats: u16,
    trips: u32,
    finished: u32,
    vehicle: bool,
    parked: bool = false,
    position: ?geo.Vec,
};

pub const Report = struct {
    on_map: bool = false,
    page: Page = .staff,
    selected: ?entities.Handle = null,
    commuter: ?entities.Handle = null,

    role: ?Role,
    wage: u32,
    capacity: u32,
    filled: u32,
    bill: payroll.Bill,
    worker: ?Worker = null,
    lines: usize,
    orders: usize,
    aboard: u32,
    boardings: u64,
    tours: u64,
    feedback: Feedback,

    pub fn fixed(self: *const Report) bool {
        return if (self.role) |job| job.permanent() else true;
    }
};

fn desired(job: ?Role, bill: *const payroll.Bill, hire: bool) !u32 {
    const role = job orelse return error.FixedStaff;
    if (role.permanent()) return error.FixedStaff;
    const count = bill.filled.get(role);
    const capacity = bill.capacity.get(role);
    if (capacity == 0) return error.NoCompletedPosts;
    if (hire and count >= capacity) return error.NoVacancy;
    if (!hire and count == 0) return error.NoStaffToDismiss;
    return if (hire) count + 1 else count - 1;
}

const Focus = struct {
    duty: ?*const records.Duty = null,
    number: u32 = 0,
    count: u32 = 0,
    aboard: u32 = 0,
};

pub const Panel = struct {
    on_map: bool = false,
    return_to: Orbit,
    page: Page = .staff,
    // Only an explicit inspection should pull the view away from the park.
    following: bool = false,
    role: ?Role = .ranger,
    selected: ?entities.Handle = null,
    commuter: ?entities.Handle = null,
    vehicle_camera: ?bool = null,
    feedback: Feedback = .ready,

    pub fn init(orbit: *Orbit, actors: []const records.Actor) Panel {
        const previous = orbit.*;
        orbit.follow = null;
        var panel = Panel{ .return_to = previous };
        // Start on a working department when possible, even in parks
        // with only a few buildings or just a headquarters.
        for (actors) |*actor| {
            panel.role = actor.duty.post.job;
            if (panel.role != null and !panel.role.?.permanent()) break;
        }
        return panel;
    }

    fn choose(self: *Panel, h: entities.Handle, w: *const Simulation) !void {
        const actor = w.ops.find(h) orelse for (w.ops.actors.items) |*a| {
            if (a.duty.change) |other| if (other.person.eql(h)) break a;
        } else return error.EmployeeUnavailable;
        self.commuter = if (actor.duty.person.eql(h)) null else h;
        self.selected = actor.duty.person;
        self.role = actor.duty.post.job;
        self.page = if (h.kind == .vehicle) .vehicles else .shifts;
        self.following = true;
        self.feedback = .ready;
    }
    pub fn inspect(orbit: *Orbit, w: *const Simulation, h: entities.Handle) !Panel {
        const before = orbit.*;
        errdefer orbit.* = before;
        var panel = init(orbit, w.ops.actors.items);
        try panel.choose(h, w);
        panel.on_map = true;
        panel.following = false;
        return panel;
    }
    pub fn click(self: *Panel, ui: *hud.Ui, w: *Simulation, action: Action) !void {
        self.feedback = .ready;
        self.on_map = false;
        self.commuter = null;
        switch (action) {
            .page => |p| {
                self.page = p;
                self.following = false;
                self.vehicle_camera = null;
                if (p == .vehicles) for (w.ops.actors.items) |*a| {
                    if (a.duty.person.kind != .vehicle) continue;
                    self.role = a.duty.post.job;
                    self.selected = a.duty.person;
                    break;
                };
            },
            .role => |r| {
                self.page = .shifts;
                self.role = r;
                self.selected = null;
                self.following = true;
            },
            .change => |change| {
                if (self.role != change.role) self.selected = null;
                self.role = change.role;
                try self.adjust(w, change.hire);
                return;
            },
            .inspect => |h| try self.choose(h, w),
            .next => self.nextWorker(w.ops.actors.items),
            .request => |order| {
                try w.submit(.{ .dispatch = order });
                self.feedback = .applied;
                ui.message("Work order added to Dispatch.");
                return;
            },
            .contractor => |id| {
                try w.submit(.{ .contract = id });
                self.feedback = .applied;
                ui.message("Contractor finished the repairs.");
                return;
            },
        }
        ui.scroll = 0;
    }
    pub fn cycle(self: *Panel, backwards: bool) void {
        self.page = .shifts;
        self.following = true;
        self.commuter = null;
        const current: usize = if (self.role) |role| @backingInt(role) else roles.len;
        const index = (current + if (backwards) pages - 1 else 1) % pages;
        self.role = if (index < roles.len) roles[index] else null;
        self.selected = null;
        self.feedback = .ready;
    }

    // Find the current lifetime or its successor in roster order. Wrap to
    // the first matching post after a dismissal or at the end of the list.
    fn focus(self: *Panel, actors: []const records.Actor, advance: bool) Focus {
        var result = Focus{};
        var next = false;
        for (actors) |*actor| {
            const d = &actor.duty;
            result.aboard += d.seats;
            if (d.post.job != self.role or (self.page == .vehicles and d.person.kind != .vehicle)) continue;
            result.count += 1;
            const match = self.selected != null and d.person.eql(self.selected.?);
            if (result.duty == null or next or (match and !advance)) {
                result.duty = d;
                result.number = result.count;
            }
            next = match and advance;
        }
        self.selected = if (result.duty) |d| d.person else null;
        return result;
    }

    pub fn nextWorker(self: *Panel, actors: []const records.Actor) void {
        if (self.page != .vehicles) self.page = .shifts;
        self.following = true;
        self.commuter = null;
        if (self.page == .vehicles) {
            var first: ?*const records.Duty = null;
            var seen = false;
            for (actors) |*actor| {
                const d = &actor.duty;
                if (d.person.kind != .vehicle) continue;
                if (first == null) first = d;
                if (seen) {
                    first = d;
                    break;
                }
                seen = if (self.selected) |h| h.eql(d.person) else true;
            }
            if (first) |d| {
                self.role = d.post.job;
                self.selected = d.person;
            } else self.selected = null;
            return;
        }
        // Handles a second key press before the next frame has been drawn.
        if (self.selected == null) _ = self.focus(actors, false);
        _ = self.focus(actors, true);
    }

    pub fn report(self: *Panel, world: anytype) Report {
        const bill = economy.projected(world);
        const roster = self.focus(world.ops.actors.items, false);
        var result = Report{
            .on_map = self.on_map,
            .page = self.page,
            .selected = self.selected,
            .role = self.role,
            .wage = if (self.role) |job| job.wage(world.catalog.?.data()) else 0,
            .capacity = if (self.role) |job| bill.capacity.get(job) else roster.count,
            .filled = if (self.role) |job| bill.filled.get(job) else roster.count,
            .bill = bill,
            .lines = world.network.lines.len,
            .orders = world.ops.orders.items.len,
            .aboard = roster.aboard,
            .boardings = world.ops.stats.boardings,
            .tours = world.ops.stats.tours,
            .feedback = self.feedback,
        };
        const d = roster.duty orelse return result;
        if (self.commuter) |h| {
            if (d.change == null or !d.change.?.person.eql(h)) self.commuter = null;
        }
        result.commuter = self.commuter;
        const reg = &world.population.?.registry;
        const person = reg.get(self.commuter orelse d.person) orelse return result;
        const e = if (person.vehicle) |carrier| reg.get(carrier) orelse person else person;
        result.worker = .{
            .role = d.post.role,
            .number = roster.number,
            .lot = d.post.lot,
            .phase = d.phase,
            .task = d.job.task,
            .shift = if (d.post.rotates()) d.shift else null,
            .seconds = std.math.divCeil(u64, d.next_shift -| world.time.tick, HZ) catch unreachable,
            .handover = d.change != null,
            .blocked = d.blocked_since != 0,
            .seats = d.seats,
            .trips = d.trips,
            .finished = d.finished,
            .vehicle = self.commuter == null and d.person.kind == .vehicle,
            .parked = !e.visible,
            .position = if (e.visible or d.base >= 0) residents.dutyPosition(e, world.time.alpha()) else null,
        };
        return result;
    }

    pub fn track(self: *Panel, orbit: *Orbit, worker: Worker) void {
        if (!self.following) return;
        const base = worker.position orelse return;
        if (self.vehicle_camera != worker.vehicle) {
            orbit.distance = @min(orbit.distance, if (worker.vehicle) @as(f32, 40) else 32);
            orbit.pitch = @max(orbit.pitch, 0.82);
            orbit.frame_subject = true;
            self.vehicle_camera = worker.vehicle;
        }
        orbit.target = geo.add(base, .{ 0, if (worker.vehicle) 1.3 else 0.95, 0 });
    }

    pub fn adjust(self: *Panel, world: anytype, hire: bool) !void {
        // A scheduled staffing change for this tick takes precedence.
        try world.flush();
        const count = try desired(self.role, &economy.projected(world), hire);
        try world.submit(.{ .staff = .{ .role = self.role.?, .count = count } });
        self.feedback = .applied;
    }
};

fn example(job: ?Role, index: u32, generation: u32) records.Actor {
    return .{ .duty = .{
        .post = .{ .lot = index + 1, .slot = 0, .job = job, .role = if (job == null) .medic else .ranger },
        .person = .{ .kind = .vehicle, .index = index, .generation = generation },
        .next_shift = 100,
    } };
}

test "staff panel cycles roles and keeps a live selection through changing shift rosters" {
    const t = std.testing;
    var orbit = Orbit{ .target = .{ 1, 2, 3 }, .distance = 40, .extent = 256, .follow = 5 };
    const original = orbit;
    var actors = [_]records.Actor{ example(.ranger, 0, 1), example(null, 1, 1), example(.ranger, 2, 1) };
    actors[2].duty.seats = 3;
    var panel = Panel.init(&orbit, &actors);
    try t.expectEqual(null, orbit.follow);
    try t.expectEqual(original, panel.return_to);
    panel.nextWorker(&actors);
    const second = panel.focus(&actors, false);
    try t.expectEqual(3, second.aboard);
    try t.expectEqual(2, second.number);
    try t.expectEqual(2, second.count);
    try t.expectEqual(1, panel.focus(actors[1..], false).number);
    actors[2] = example(.ranger, 2, 2);
    try t.expectEqual(1, panel.focus(&actors, false).number);
    panel.cycle(true);
    try t.expectEqual(null, panel.role);
    try t.expectEqual(1, panel.focus(&actors, false).count);
    panel.nextWorker(&.{});
    try t.expectEqual(null, panel.selected);
    for (0..pages) |_| panel.cycle(false);
    try t.expectEqual(null, panel.role);
}

test "staff panel adjusts only completed, non-permanent posts within capacity" {
    const t = std.testing;
    var bill = payroll.Bill{};
    try t.expectError(error.NoCompletedPosts, desired(.bus_depot, &bill, true));
    try t.expectError(error.FixedStaff, desired(.hq, &bill, false));
    try t.expectError(error.FixedStaff, desired(null, &bill, true));
    bill.capacity.set(.bus_depot, 2);
    try t.expectError(error.NoStaffToDismiss, desired(.bus_depot, &bill, false));
    bill.filled.set(.bus_depot, 1);
    try t.expectEqual(2, try desired(.bus_depot, &bill, true));
    try t.expectEqual(0, try desired(.bus_depot, &bill, false));
    bill.filled.set(.bus_depot, 2);
    try t.expectError(error.NoVacancy, desired(.bus_depot, &bill, true));
}

test "staff panel applies a scheduled change first and follows surviving workers" {
    const t = std.testing;
    const sim = @import("../game/simulation/simulation.zig");
    const park = @import("park");
    var book = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer book.deinit();
    const bytes = (try @import("../world/island.zig").create(t.allocator, &book, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    park.world.shutdown();
    defer park.world.shutdown();
    const input = try @import("../saves/format.zig").Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var world = try sim.Simulation.init(input, t.allocator);
    defer world.deinit();
    const hut = world.catalog.?.data().buildingById("cleaning_hut").?;
    try world.submit(.{ .edit = &.{.{ .tool = .path, .x = 64 + hut.size[0] / 2, .z = 7 + hut.size[1] }} });
    try world.submit(.{ .build = .{ .type = hut.id, .x = 64, .z = 7 } });
    const ready = world.buildings.rows.items[0].ready;
    while (world.time.tick < ready) try world.step();
    var orbit = Orbit.home(&world, 256);
    var panel = Panel.init(&orbit, world.ops.actors.items);
    const initial = panel.report(&world);
    try t.expectEqual(.cleaning, initial.role.?);
    try t.expectEqual(2, initial.filled);
    try t.expectEqual(2, initial.bill.commuters);
    try world.commands.schedule(t.allocator, ready, &.{.{ .tick = ready, .action = .{ .staff = .{ .role = .cleaning, .count = 1 } } }});
    try panel.adjust(&world, true);
    try t.expectEqual(2, panel.report(&world).filled);
    panel.nextWorker(world.ops.actors.items);
    try t.expectEqual(2, panel.report(&world).worker.?.number);
    try panel.adjust(&world, false);
    const smaller = panel.report(&world);
    try t.expectEqual(1, smaller.filled);
    try t.expectEqual(1, smaller.bill.commuters);
    try t.expectEqual(1, smaller.worker.?.number);
    try t.expectEqual(ready, world.time.tick);
    try t.expectEqual(.applied, smaller.feedback);
}

test "pick a helicopter above the terrain and open its flight card" {
    const t = std.testing;
    const park = @import("park");
    const minimap = @import("../ui/hud/minimap.zig");
    var book = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer book.deinit();
    const bytes = (try @import("../world/island.zig").create(t.allocator, &book, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    const input = try @import("../saves/format.zig").Capture.parse(bytes);
    var world = try Simulation.init(input, t.allocator);
    defer world.deinit();
    try @import("../game/simulation/command.zig").load(&world, @import("content").file("examples/operations.json"));
    while (world.time.tick < 1100) try world.step();
    const id = world.buildings.next_id;
    try world.submit(.{ .grant = 100000 });
    try world.submit(.{ .build = .{ .type = "helipad", .x = 45, .z = 6 } });
    while (world.time.tick < 1550 and world.ops.at(id, 0) == null) try world.step();
    const a = world.ops.at(id, 0) orelse return error.NoHelicopter;
    const h = a.duty.person;
    const e = world.population.?.registry.get(h).?;
    a.flight.stage = .cruising;
    e.y += 30;
    var orbit = Orbit{ .target = residents.dutyPosition(e, 1), .distance = 70, .extent = 256, .yaw = 2.8 };
    const line = minimap.pointerRay(orbit, 1280, 720, 640, 360).?;
    const ground = minimap.pick(&park.world.get().map, orbit, 1280, 720, 640, 360);
    try t.expect(h.eql(pickFlight(&world, line, ground).?));
    try t.expect(h.eql(pickFlight(&world, line, null).?));
    try t.expect(pickFlight(&world, line, geo.add(line.eye, geo.mul(line.dir, 10))) == null);
    try t.expect(pickFlight(&world, minimap.pointerRay(orbit, 1280, 720, 840, 360).?, null) == null);
    var card = try Panel.inspect(&orbit, &world, h);
    try t.expect(card.on_map and card.report(&world).selected.?.eql(h));
    try t.expect(@import("../game/vehicles/vehicle_manual.zig").canTake(&world, h));
}
