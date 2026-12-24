//! Standalone host for the staff, dispatch and vehicle controllers.
//! Only generated parks have facilities to employ or dispatch a crew.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const roster = @import("staff_roster.zig");
const walk = @import("staff_walk.zig");
const payroll = @import("../economy/economy_payroll.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Handle = records.Handle;
const medical = @import("dispatch_medical.zig");
pub const emergency = medical.emergency;
pub const fatality = medical.fatality;
const services = @import("../visitors/services.zig");
const HZ = @import("../../integration/clock.zig").HZ;

pub const guardNear = services.guardNear;

// Wildlife records the staff-work line before moving an animal or a nest.
pub fn transferCost(s: *Simulation, amount: u32) void {
    s.ops.stats.work_cost += amount;
    s.ops.services.totals.transfers_cost += amount;
}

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
    try @import("operation_validation.zig").validate(s);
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

/// Jobs.contract. Zero selects every broken lot. Check every reservation
/// and the entire bill before reopening even one door.
pub fn contract(s: *Simulation, id: u32, command: u64) !u32 {
    if (s.catalog == null) return error.GeneratedParkRequired;
    var count: u32 = 0;
    for (s.buildings.rows.items) |e| {
        if (!e.broken or (id != 0 and e.id != id)) continue;
        if (s.ops.repairing(e.id)) return error.AlreadyDispatched;
        count += 1;
    }
    if (count == 0) return error.NoBrokenBuildings;
    const bill = &s.economy.?;
    const line = @import("../economy/economy.zig").Line{ .category = .staff_work, .amount = @as(u64, count) * s.catalog.?.data().settings.contractor_cost };
    try bill.check(line);
    if (s.ops.contracted > @as(u64, std.math.maxInt(u64)) - count) return error.AccountLimit;
    for (s.buildings.rows.items) |*e| {
        if (e.broken and (id == 0 or e.id == id)) e.fix();
    }
    bill.record(line, &s.events, s.time.tick, command);
    s.ops.stats.work_cost += line.amount;
    s.ops.contracted += count;
    return count;
}

pub fn request(s: *Simulation, req: Dispatch) !u32 {
    return requestAs(s, req, .dispatch);
}

pub fn requestAs(s: *Simulation, req: Dispatch, cause: medical.Cause) !u32 {
    const office = &s.ops;
    if (s.catalog == null) return error.GeneratedParkRequired;
    const now = s.time.tick;
    if (office.orders.items.len >= records.max_orders or office.stats.next_order == std.math.maxInt(u32)) return error.DispatchLimit;
    var tile: i32 = -1;
    var party: u32 = 0;
    var limit: u64 = @import("../economy/economy.zig").dayTicks(s.catalog.?.data());
    switch (req.task) {
        .collect => {
            if (req.subject != null) return error.InvalidDispatch;
            tile = (try @import("../wildlife/stock_rescue.zig").request(s, req.lot)).destination;
        },
        .mend => {
            const fences = @import("operation_fence.zig");
            if (req.subject != null or !fences.needed(s, req.lot)) return error.InvalidDispatch;
            tile = fences.cell(req.lot, @intCast(park.world.get().map.n)).?;
        },
        .repair, .inspect, .security => {
            if (req.subject != null) return error.InvalidDispatch;
            const e = s.buildings.get(req.lot) orelse return error.NoSuchBuilding;
            if (e.ready > now) return error.BuildingNotReady;
            const b = e.definition(s.catalog.?.data());
            if (req.task == .security) {
                if (e.broken or !@import("staff_security.zig").scenes(b.id)) return error.InvalidDispatch;
                limit = 45 * HZ;
            }
            if (req.task == .repair) {
                if (!e.canBreak(s.catalog.?.data())) return error.InvalidDispatch;
                // With a real breakdown the crew can work while existing
                // riders finish the tour or hotel guests keep their rooms.
                if (!e.broken and (s.visits.activeAt(e.id) or s.ops.held(e.id))) return error.BuildingInUse;
            }
            const site = @import("../buildings/building_site.zig");
            tile = site.workAccess(&park.world.get().map, b, e.site);
            if (tile < 0) return error.InaccessibleBuilding;
        },
        .medical, .care, .spay, .rescue, .settle => if (req.task == .care and req.subject == null) {
            tile = try @import("dispatch_ranger.zig").requestStock(s, req.lot);
        } else {
            if (req.lot != 0) return error.InvalidDispatch;
            const subject = req.subject orelse return error.InvalidDispatch;
            const entity = s.population.?.registry.get(subject) orelse return error.StaleHandle;
            tile = walk.cell(&park.world.get().map, entity);
            if (tile < 0) return error.InvalidDispatch;
            if (req.task == .medical) {
                if (subject.kind != .guest) return error.InvalidDispatch;
                for (s.visits.parties.items) |*p| {
                    if (p.idAt(subject) == null) continue;
                    if (!medical.reachable(s, p)) return error.PatientUnavailable;
                    party = p.id;
                    break;
                }
                if (party == 0) return error.PatientUnavailable;
                limit = cause.limit();
            } else {
                const ranger = @import("dispatch_ranger.zig");
                if (!ranger.ready(s, subject)) return error.InvalidDispatch;
                if (ranger.reserved(s, subject)) return error.AlreadyDispatched;
                const wildlife = @import("../wildlife/wildlife.zig");
                if (req.task == .settle) {
                    if (s.population.?.herd.kernel.dinoRow(subject.index).state == park.animals.DS.DS_SLEEP) return error.AlreadyAsleep;
                }
                if (req.task == .settle or req.task == .care or req.task == .spay) try ranger.requireCrew(s);
                if (req.task == .spay and !wildlife.canSpay(s, subject)) return error.InvalidDispatch;
                if (req.task == .rescue and !wildlife.escaped(s, subject)) return error.InvalidDispatch;
            }
        },
        else => return error.InvalidDispatch,
    }
    for (office.orders.items) |o| {
        if (o.work.task == req.task and o.work.lot == req.lot and std.meta.eql(o.work.subject, req.subject)) return error.AlreadyDispatched;
    }
    const id = office.stats.next_order;
    try office.orders.ensureUnusedCapacity(s.allocator, 1);
    if (req.task == .medical) try medical.open(s, id, req.subject.?, cause);
    office.orders.appendAssumeCapacity(.{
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
            medical.interruptTrip(s, p);
            p.phase = .assisted;
            p.due = now + limit;
            @import("../visitors/visitor_people.zig").mode(s, p, park.guests.S_PAUSE, @floatFromInt(limit / HZ), false);
            break;
        }
    }
    if (req.task == .security) office.stats.incidents += 1;
    return id;
}

pub fn before(s: *Simulation) !void {
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    try @import("../vehicles/bus_service.zig").tick(s);
    try @import("dispatch.zig").update(s);
    try @import("staff_outings.zig").fromLodge(s);
    for (s.ops.actors.items) |*actor| {
        const manual = @import("../vehicles/vehicle_manual.zig");
        if (manual.active(s, actor.duty.person)) {
            try manual.tick(s, actor);
            continue;
        }
        const shifts = @import("staff_shifts.zig");
        if (actor.duty.post.rotates()) try shifts.tick(s, actor);
        @import("staff_effort.zig").work(s, &actor.duty);
        if (actor.duty.person.kind == .staff) try @import("staff_duties.zig").tick(s, actor);
        if (actor.duty.post.role == .bus) try @import("../vehicles/bus_driver.zig").tick(s, actor, shifts.reliefDue(s, actor));
        if (actor.duty.post.role == .tour) try @import("../vehicles/vehicle_travel.zig").tour(s, actor);
        if (actor.duty.person.kind == .vehicle and actor.duty.post.role != .tour and actor.duty.post.role != .bus) try @import("dispatch.zig").tick(s, actor);
    }
    try @import("../vehicles/vehicle_passenger.zig").tick(s);
    services.positions(s);
    @import("overflow.zig").check(s);
}

pub fn after(s: *Simulation) !void {
    try @import("dispatch.zig").lostTargets(s);
    try synchronize(s);
}

pub fn inspect(s: *const Simulation, out: *std.Io.Writer) !void {
    if (s.catalog == null) return error.GeneratedParkRequired;
    const bill = @import("../economy/economy.zig").projected(s);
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
    try out.writeAll("SERVICES");
    inline for (@typeInfo(services.Totals).@"struct".field_names) |field|
        try out.print(" " ++ field ++ "={d}", .{@field(office.services.totals, field)});
    try out.print(" outings={d} outing_sales={d}\n", .{ office.services.outings, office.services.outing_sales });
    for (office.services.results.items) |row|
        try out.print("SITE lot={d} tended={d} kept={d}\n", .{ row.lot, row.tended, row.kept });
    try out.print("MAINTENANCE mended={d} patched={d} contracted={d}\n", .{ office.mended, office.billed.patches, office.contracted });
    for (std.enums.values(payroll.Role)) |role| {
        try out.print("STAFF role={s} staffed={d} capacity={d} wage={d} permanent={}\n", .{
            @tagName(role), bill.filled.get(role), bill.capacity.get(role), role.wage(s.catalog.?.data()), role.permanent(),
        });
    }
    for (office.actors.items) |*a| {
        const d = &a.duty;
        if (d.post.role == .ranger or d.post.role == .maintenance) try out.print("GARAGE lot={d} position={d} stage={s} progress={d:.2}\n", .{
            d.post.lot, d.post.slot, if (d.phase == .idle and @import("../vehicles/vehicle_garage.zig").forPost(s, d.post) != null) "parked" else @tagName(a.garage.stage), a.garage.through,
        });
        if (a.outing.active()) try out.print("OUTING lot={d} position={d} venue={d} cell={d} until={d}\n", .{
            d.post.lot, d.post.slot, a.outing.venue, a.outing.goal, a.outing.until,
        });
        if (d.post.role == .helicopter) try out.print("FLIGHT lot={d} stage={s} destination={s} cell={d} clinic={d}\n", .{
            d.post.lot, @tagName(a.flight.stage), @tagName(a.flight.landing), a.flight.goal, a.flight.clinic,
        });
        try out.print("POST lot={d} position={d} role={s} home={d} kind={s} slot={d} generation={d} shift={d} relief={} phase={s} task={s} job={d} seats={d} stop={d} trips={d} jobs={d} meters={d:.2}\n", .{
            d.post.lot, d.post.slot, @tagName(d.post.role), d.post.home, @tagName(d.person.kind), d.person.index, d.person.generation, d.shift, d.change != null, @tagName(d.phase), @tagName(d.job.task), d.job.order, d.seats, d.stop, d.trips, d.finished, d.distance,
        });
    }
    for (office.cases.rows.items) |*case| {
        const v = case.visit;
        try out.print("CASE order={d} cause={s} critical={} clinic={d} on_foot={} witnesses={d}\n", .{
            v.id, @tagName(v.cause), v.cause.critical(), v.clinic, v.on_foot, case.witnesses.items.len,
        });
    }
    for (office.orders.items) |o| try out.print("ORDER id={d} task={s} opened={d} deadline={d} lot={d} assigned={}\n", .{ o.id, @tagName(o.work.task), o.opened, o.deadline, o.work.lot, o.worker != null });
}

test {
    _ = @import("operation_records.zig");
    _ = @import("operation_test.zig");
    _ = @import("staff_response_test.zig");
    _ = @import("staff_walk.zig");
    _ = @import("../vehicles/vehicle_motion.zig");
    _ = @import("../vehicles/tour_route.zig");
    _ = @import("../vehicles/bus_map.zig");
}
