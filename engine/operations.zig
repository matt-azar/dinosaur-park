//! Standalone host for the staff, dispatch and vehicle controllers.
//! Only generated parks have facilities to employ or dispatch a crew.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const roster = @import("staff_roster.zig");
const walk = @import("staff_walk.zig");
const payroll = @import("economy_payroll.zig");
const Simulation = @import("simulation.zig").Simulation;
const Handle = records.Handle;
const HZ = @import("clock.zig").HZ;

pub const Staffing = roster.Staffing;
pub const employ = roster.employ;
pub const synchronize = roster.synchronize;
pub const Dispatch = struct {
    task: records.Task,
    lot: u32 = 0,
    subject: ?Handle = null,
};

pub fn validate(s: *Simulation) !void {
    try roster.validate(s);
    if (s.ops.stats.work_cost != s.economy.?.lifetime.get(.staff_work) or
        s.ops.stats.compensation != s.economy.?.lifetime.get(.compensation)) return error.InvalidWorkTotals;
}

pub fn checkRemoval(s: *const Simulation, h: Handle) !void {
    if (s.catalog == null or !s.population.?.registry.contains(h)) return;
    if (h.kind == .vehicle or h.kind == .staff) return error.UseStaffingControl;
    for (s.ops.orders.items) |o| {
        if (o.work.subject) |subject| if (subject.eql(h)) return error.AssignedResident;
    }
    if (h.kind == .guest) {
        for (s.visits.parties.items) |*p| {
            if (p.idAt(h) == null) continue;
            if (p.phase == .transit or p.phase == .assisted or p.phase == .riding) return error.PassengerInTransit;
            break;
        }
    }
}

pub fn request(s: *Simulation, req: Dispatch) !u32 {
    const office = &s.ops;
    if (s.catalog == null) return error.GeneratedParkRequired;
    const now = s.time.tick;
    if (office.orders.items.len >= records.max_orders or office.stats.next_order == std.math.maxInt(u32)) return error.DispatchLimit;
    var tile: i32 = -1;
    var party: u32 = 0;
    var limit: u64 = @import("economy.zig").dayTicks(s.catalog.?.data());
    switch (req.task) {
        .repair, .inspect, .security => {
            if (req.subject != null) return error.InvalidDispatch;
            const e = s.buildings.get(req.lot) orelse return error.NoSuchBuilding;
            if (e.ready > now) return error.BuildingNotReady;
            const b = e.definition(s.catalog.?.data());
            if (req.task == .security) {
                if (!(b.kind == .resort or b.serves == .meal)) return error.InvalidDispatch;
                limit = 45 * HZ;
            }
            if (req.task == .repair) {
                if (s.visits.activeAt(e.id) or s.ops.held(e.id)) return error.BuildingInUse;
                if (b.kind == .tour or b.kind == .clinic or (b.serves == null and b.kind != .viewing)) return error.InvalidDispatch;
            }
            tile = @import("building_site.zig").access(&park.world.get().map, b, e.site);
            if (tile < 0) return error.InaccessibleBuilding;
        },
        .medical, .care => {
            if (req.lot != 0) return error.InvalidDispatch;
            const subject = req.subject orelse return error.InvalidDispatch;
            const entity = s.population.?.registry.get(subject) orelse return error.StaleHandle;
            tile = walk.cell(&park.world.get().map, entity);
            if (tile < 0) return error.InvalidDispatch;
            if (req.task == .medical) {
                if (subject.kind != .guest) return error.InvalidDispatch;
                for (s.visits.parties.items) |*p| {
                    if (p.idAt(subject) == null) continue;
                    if (p.phase != .walking and p.phase != .choosing and p.phase != .queuing) return error.PatientUnavailable;
                    party = p.id;
                    break;
                }
                if (party == 0) return error.PatientUnavailable;
                limit = 150 * HZ;
            } else if (subject.kind != .dinosaur or !@import("construction.zig").exhibited(s, subject.index)) return error.InvalidDispatch;
        },
        else => return error.InvalidDispatch,
    }
    for (office.orders.items) |o| {
        if (o.work.task == req.task and o.work.lot == req.lot and std.meta.eql(o.work.subject, req.subject)) return error.AlreadyDispatched;
    }
    const id = office.stats.next_order;
    try office.orders.append(s.allocator, .{
        .id = id,
        .party = party,
        .opened = now,
        .deadline = now + limit,
        .work = .{ .order = id, .task = req.task, .cell = tile, .lot = req.lot, .subject = req.subject },
    });
    office.stats.next_order += 1;
    if (req.task == .medical) {
        office.stats.cases += 1;
        for (s.visits.parties.items) |*p| {
            if (p.id != party) continue;
            p.phase = .assisted;
            p.due = now + limit;
            @import("visitor_people.zig").mode(s, p, park.guests.S_PAUSE, 150, false);
            break;
        }
    }
    if (req.task == .security) office.stats.incidents += 1;
    return id;
}

pub fn before(s: *Simulation) !void {
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    try @import("bus_service.zig").tick(s);
    try @import("dispatch.zig").update(s);
    for (s.ops.actors.items) |*actor| {
        const shifts = @import("staff_shifts.zig");
        if (actor.duty.post.rotates()) try shifts.tick(s, actor);
        if (actor.duty.person.kind == .staff) try @import("staff_duties.zig").tick(s, actor);
        if (actor.duty.post.role == .bus) try @import("bus_driver.zig").tick(s, actor, shifts.reliefDue(s, actor));
        if (actor.duty.post.role == .tour) try @import("vehicle_travel.zig").tour(s, actor);
        if (actor.duty.person.kind == .vehicle and actor.duty.post.role != .tour and actor.duty.post.role != .bus) try @import("dispatch.zig").tick(s, actor);
    }
}

pub fn after(s: *Simulation) !void {
    try synchronize(s);
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    if (s.catalog == null) return error.GeneratedParkRequired;
    const bill = @import("economy.zig").projected(s);
    const office = &s.ops;
    try out.print("OPERATIONS tick={d} posts={d} shifts={d} lodge={d} hotel={d} mainland={d} requests={d} vehicles={d} travel={d}\n", .{
        s.time.tick, bill.employees, office.stats.changes, bill.lodged, bill.hotel, bill.commuters, office.orders.items.len, s.population.?.registry.count(.vehicle), office.rides.items.len,
    });
    try out.writeAll("TOTAL");
    inline for (@typeInfo(records.Totals).@"struct".field_names) |field| {
        const v = @field(office.stats, field);
        switch (@typeInfo(@TypeOf(v))) {
            .float => try out.print(" " ++ field ++ "={d:.4}", .{v}),
            else => try out.print(" " ++ field ++ "={d}", .{v}),
        }
    }
    try out.writeByte('\n');
    for (std.enums.values(payroll.Role)) |role| {
        try out.print("STAFF role={s} staffed={d} capacity={d} wage={d} permanent={}\n", .{
            @tagName(role), bill.filled.get(role), bill.capacity.get(role), role.wage(s.catalog.?.data()), role.permanent(),
        });
    }
    for (office.actors.items) |*a| {
        const d = &a.duty;
        try out.print("POST lot={d} position={d} role={s} home={d} kind={s} slot={d} generation={d} shift={d} relief={} phase={s} task={s} job={d} seats={d} stop={d} trips={d} jobs={d} meters={d:.2}\n", .{
            d.post.lot, d.post.slot, @tagName(d.post.role), d.post.home, @tagName(d.person.kind), d.person.index, d.person.generation, d.shift, d.change != null, @tagName(d.phase), @tagName(d.job.task), d.job.order, d.seats, d.stop, d.trips, d.finished, d.distance,
        });
    }
    for (office.orders.items) |o| try out.print("ORDER id={d} task={s} opened={d} deadline={d} lot={d} assigned={}\n", .{ o.id, @tagName(o.work.task), o.opened, o.deadline, o.work.lot, o.worker != null });
}

test {
    _ = @import("operation_records.zig");
    _ = @import("staff_walk.zig");
    _ = @import("vehicle_motion.zig");
    _ = @import("tour_route.zig");
    _ = @import("bus_map.zig");
}
