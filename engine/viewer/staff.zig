//! The roster follows a registry lifetime, including when another employee
//! leaves or a new shift starts. Payroll decisions go through the same
//! dispatcher as scripted orders.
const std = @import("std");
const geo = @import("mesh.zig");
const Orbit = @import("camera.zig").Orbit;
const Feedback = @import("edit.zig").Feedback;
const residents = @import("residents.zig");
const payroll = @import("../economy_payroll.zig");
const records = @import("../operation_records.zig");
const economy = @import("../economy.zig");
const entities = @import("../entities.zig");
const HZ = @import("../clock.zig").HZ;

const Role = payroll.Role;
const roles = std.enums.values(Role);
pub const pages = roles.len + 1; // clinics have their own fixed-salary medics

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
    return_to: Orbit,
    role: ?Role = .ranger,
    selected: ?entities.Handle = null,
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

    pub fn cycle(self: *Panel, backwards: bool) void {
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
            if (d.post.job != self.role) continue;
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
        // Handles a second key press before the next frame has been drawn.
        if (self.selected == null) _ = self.focus(actors, false);
        _ = self.focus(actors, true);
    }

    pub fn report(self: *Panel, world: anytype) Report {
        const bill = economy.projected(world);
        const roster = self.focus(world.ops.actors.items, false);
        var result = Report{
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
        const e = world.population.?.registry.get(d.person) orelse return result;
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
            .vehicle = d.person.kind == .vehicle,
            .parked = !e.visible,
            .position = if (e.visible or d.base >= 0) residents.dutyPosition(e, world.time.alpha()) else null,
        };
        return result;
    }

    pub fn track(self: *Panel, orbit: *Orbit, worker: Worker) void {
        const base = worker.position orelse return;
        if (self.vehicle_camera != worker.vehicle) {
            orbit.distance = if (worker.vehicle) 22 else 11;
            orbit.pitch = 0.65;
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
    const sim = @import("../simulation.zig");
    const park = @import("park");
    var book = try @import("../catalog.zig").Catalog.defaults(t.allocator);
    defer book.deinit();
    const bytes = (try @import("../island.zig").create(t.allocator, &book, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    park.world.shutdown();
    defer park.world.shutdown();
    const input = try @import("../format.zig").Capture.parse(bytes);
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
