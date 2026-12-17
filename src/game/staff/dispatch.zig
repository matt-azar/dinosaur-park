//! An incident owns its target and deadline until a crew finishes or time
//! runs out. A crew may be reassigned after a disruption without losing
//! the case, duplicating payment or abandoning a family inside a clinic.
const std = @import("std");
const garage = @import("../vehicles/vehicle_dock.zig");
const park = @import("park");
const records = @import("operation_records.zig");
const Actor = records.Actor;
const Order = records.Order;
const Role = @import("../simulation/entities.zig").Role;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const operations = @import("operations.zig");
const shifts = @import("staff_shifts.zig");
const walk = @import("staff_walk.zig");
const travel = @import("../vehicles/vehicle_travel.zig");
const people = @import("../visitors/visitor_people.zig");
const economy = @import("../economy/economy.zig");
const ranger = @import("dispatch_ranger.zig");
const stock = @import("../wildlife/stock_rescue.zig");
const passenger = @import("../wildlife/stock_passenger.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const air = @import("dispatch_air.zig");
const medical = @import("dispatch_medical.zig");
const security = @import("staff_security.zig");
const manual = @import("../vehicles/vehicle_manual.zig");
const HZ = @import("../../integration/clock.zig").HZ;

pub fn team(task: records.Task) ?Role {
    return switch (task) {
        .medical => .medic,
        .security => .security,
        .repair, .inspect, .mend => .maintenance,
        .care, .spay, .rescue, .settle, .collect => .ranger,
        else => null,
    };
}

pub fn charge(s: *Simulation, amount: u32, compensation: bool) !void {
    if (amount == 0) return;
    const bill = &s.economy.?;
    const line = economy.Line{ .category = if (compensation) .compensation else .staff_work, .amount = amount };
    // Jobs.fix and Jobs.treat use Game.charge, even in the red.
    try bill.lifetime.check(line);
    bill.record(line, &s.events, s.time.tick, 0);
    if (compensation) s.ops.stats.compensation += amount else s.ops.stats.work_cost += amount;
}

fn separation(x: f64, z: f64, other_x: f64, other_z: f64) f64 {
    const dx = x - other_x;
    const dz = z - other_z;
    return @sqrt(dx * dx + dz * dz);
}

fn patient(s: *Simulation, o: *const Order) ?*@import("../visitors/visitor_records.zig").Party {
    return if (o.work.task == .medical) s.visits.party(o.party) else null;
}

fn target(s: *Simulation, o: *const Order) ?i32 {
    if (o.work.task == .collect and o.worker != null) {
        const actor = s.ops.find(o.worker.?) orelse return null;
        if (actor.duty.phase == .delivering) return if (stock.validDrop(s, o.work.cell)) o.work.cell else null;
    }
    if ((o.work.task == .rescue or o.work.task == .medical) and o.worker != null) {
        const d = &s.ops.find(o.worker.?).?.duty;
        // A party aboard the owner's flight may be crossing the sea edge.
        if (d.phase == .delivering or d.seats != 0) return d.job.cell;
    }
    if (ranger.animal(o.work.task) or o.work.task == .collect) return ranger.targetCell(s, o.work);
    if (o.work.task == .mend and !@import("operation_fence.zig").needed(s, o.work.lot)) return null;
    if (o.work.subject) |h| {
        const e = s.population.?.registry.get(h) orelse return null;
        if (h.kind == .dinosaur and s.population.?.herd.kernel.dinoRow(h.index).has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) return null;
        const at = walk.cell(&park.world.get().map, e);
        return if (at >= 0) at else null;
    }
    return o.work.cell;
}

fn path(s: *Simulation, a: *Actor, to: i32) !bool {
    return route(s, a, to, a.duty.job.task == .care);
}

fn route(s: *Simulation, a: *Actor, to: i32, treatment: bool) !bool {
    const pen = if (treatment) ranger.exhibit(to) else null;
    if (try garage.launch(s, a, to, pen)) |ready| return ready;
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    const m = &park.world.get().map;
    const from = walk.cell(m, e);
    if (from < 0 or to < 0 or to >= m.n * m.n) return false;
    if (!try @import("../vehicles/vehicle_route.zig").planFrom(s, a, e, to, pen)) {
        // The buggy can also follow a narrow staff path or footbridge.
        if (d.post.role != .medic and d.post.role != .security) return false;
        const graph = &s.visits.graph;
        graph.search(from, .staff);
        const goal = graph.nearest(to, 2) orelse return false;
        const tiles = graph.path(goal) orelse return false;
        try a.path.set(s.allocator, tiles);
    }
    d.motor = .{};
    d.blocked_since = 0;
    d.version = s.input.graph_version;
    e.visible = true;
    return true;
}

fn send(s: *Simulation, o: *Order) !void {
    const role = team(o.work.task) orelse return;
    const tile = target(s, o) orelse return;
    const m = &park.world.get().map;
    const at = switch (o.work.task) {
        .medical => blk: {
            const e = s.population.?.registry.get(o.work.subject.?).?;
            break :blk park.map.Point{ .x = e.x, .y = e.y, .z = e.z };
        },
        .security => air.pad(s, o.work.lot),
        else => walk.center(m, tile),
    };
    var nearest: ?*Actor = null;
    var best = std.math.inf(f64);
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (manual.active(s, d.person)) continue;
        if (d.post.role != role or d.phase != .idle or d.base < 0 or d.until > s.time.tick or shifts.reliefDue(s, a)) continue;
        if (role == .ranger and (!ranger.reachable(d.base, tile) or (o.work.task == .collect and !ranger.reachable(d.base, o.work.cell)))) continue;
        // Coverage belongs to the home building. Rank eligible crews from
        // their current positions, including their race against a helicopter.
        if (role == .security and !security.covers(s.buildings.get(d.post.lot).?, s.buildings.get(o.work.lot).?, 120)) continue;
        if (role == .medic) {
            const clinic = s.buildings.get(d.post.lot) orelse continue;
            if (clinic.broken or clinic.ready > s.time.tick or medical.distanceSquared(s, clinic, at.x, at.z) > 180 * 180) continue;
        }
        const e = s.population.?.registry.get(d.person).?;
        if (!garage.canLeave(s, a)) continue;
        const distance = separation(e.x, e.z, at.x, at.z);
        if (distance < best) {
            best = distance;
            nearest = a;
        }
    }
    if (air.nearest(s, o, at, if (nearest != null) best else null)) |heli| {
        air.begin(s, heli, o, tile);
        assign(s, o, heli, tile);
        return;
    }
    const a = nearest orelse return;
    const d = &a.duty;
    if (!try route(s, a, tile, o.work.task == .care)) {
        if (role == .medic) {
            assign(s, o, a, tile);
            stabilize(s, a, o, true);
        } else d.until = s.time.tick + 5 * HZ;
        return;
    }
    assign(s, o, a, tile);
}

fn assign(s: *Simulation, o: *Order, a: *Actor, tile: i32) void {
    const d = &a.duty;
    d.job = o.work;
    d.job.cell = tile;
    d.phase = .outbound;
    o.worker = d.person;
    s.population.?.registry.get(d.person).?.target = o.work.subject;
    s.events.emit(.{ .kind = .dispatched, .tick = s.time.tick, .subject = d.person, .value = o.id, .detail = @tagName(d.job.task) });
}

fn returnHome(s: *Simulation, a: *Actor) !void {
    if (a.duty.post.role == .helicopter) return air.returnHome(s, a);
    const d = &a.duty;
    d.job = .{};
    const e = s.population.?.registry.get(d.person).?;
    e.target = null;
    a.stop();
    if (try path(s, a, d.base)) {
        d.phase = .returning;
        return;
    }
    d.phase = .idle;
    d.until = s.time.tick + 4 * HZ;
    @import("staff_roster.zig").parkAt(s, d, e);
}

pub fn conclude(s: *Simulation, id: u32, success: bool) !void {
    try concludeAs(s, id, success, null);
}

fn concludeAs(s: *Simulation, id: u32, success: bool, guard: ?records.Handle) !void {
    for (s.ops.orders.items, 0..) |*o, i| {
        if (o.id != id) continue;
        const stats = &s.ops.stats;
        if (o.work.task == .collect and o.worker != null) {
            const a = s.ops.find(o.worker.?) orelse return error.InvalidDispatch;
            if (a.duty.phase == .delivering) {
                if (success and !stock.validDrop(s, o.work.cell)) return concludeAs(s, id, false, null);
                try passenger.release(s, a, if (success) o.work.cell else null);
            } else if (success) return error.InvalidDispatch;
        }
        if (o.work.task == .rescue and o.worker != null) {
            const a = s.ops.find(o.worker.?).?;
            if (a.duty.phase == .delivering) {
                if (success and wildlife.returnHome(s, o.work.subject.?)) {
                    s.ops.services.totals.recovered += 1;
                } else {
                    try ranger.drop(s, a);
                }
            }
        }
        if (success) {
            const rates = &s.catalog.?.data().settings;
            const amount: u32 = switch (o.work.task) {
                .repair => rates.fix_cost,
                .mend => rates.repair_cost,
                .care => rates.treat_cost,
                .spay => wildlife.spayCost(s, o.work.subject.?),
                else => 0,
            };
            if (o.work.task == .mend) {
                try s.economy.?.lifetime.check(.{ .category = .staff_work, .amount = amount });
                if (!try @import("operation_fence.zig").mend(s, o.work.lot)) return concludeAs(s, id, false, null);
            }
            if (o.work.task == .spay and !wildlife.canSpay(s, o.work.subject.?)) return concludeAs(s, id, false, null);
            try charge(s, amount, false);
            switch (o.work.task) {
                .medical => stats.treated += 1,
                .mend => s.ops.mended += 1,
                .security => stats.resolved += 1,
                .inspect => stats.inspections += 1,
                .repair => {
                    const lot = &s.buildings.rows.items[s.buildings.index(o.work.lot).?];
                    lot.fix();
                    s.ops.billed.fixes += 1;
                    stats.repaired += 1;
                },
                .collect => s.ops.services.totals.collected += 1,
                .rescue => s.ops.services.totals.rescued += 1,
                .settle => s.ops.services.rangers.settled += 1,
                .spay => {
                    wildlife.sterilize(s, o.work.subject.?);
                    s.ops.services.totals.spay_cost += amount;
                    s.ops.services.totals.sterilized += 1;
                },
                .care => {
                    const d = s.population.?.herd.kernel.dinoRow(o.work.subject.?.index);
                    // Dinosaur.cure and Jobs.treat.
                    d.dflags = @floatFromInt(@as(u32, @intFromFloat(d.dflags)) & ~@as(u32, park.animals.DF.DF_SICK));
                    d.health = @min(1, d.health + 0.15);
                    s.ops.billed.treatments += 1;
                    stats.care += 1;
                },
                else => unreachable,
            }
        } else {
            if (o.work.task == .security) {
                try charge(s, 1000, true);
                security.witnesses(s, s.buildings.get(o.work.lot).?);
            }
            stats.expired += 1;
        }
        if (o.work.task == .medical) {
            if (o.worker) |h| {
                const crew = &s.ops.find(h).?.duty;
                if (crew.seats != 0) s.events.emit(.{ .kind = .alighted, .tick = s.time.tick, .subject = h, .value = crew.seats, .detail = @tagName(crew.post.role) });
            }
            try medical.release(s, o, success);
        }
        // A flight or pickup can cancel a visit. The ranger checks again
        // after landing. A missed deadline with a patient still matters.
        const lost_patient = !success and o.work.task == .care and !ranger.careReady(s, o.work.subject.?);
        s.events.emit(.{ .kind = if (success) .work_done else .expired, .tick = s.time.tick, .subject = guard orelse o.worker, .value = o.id, .detail = @tagName(o.work.task), .history_only = lost_patient });
        const h = o.worker;
        _ = s.ops.orders.orderedRemove(i);
        if (h) |worker| {
            const a = s.ops.find(worker).?;
            if (success and (guard == null or guard.?.eql(worker))) a.duty.finished +|= 1;
            a.duty.seats = 0;
            if (manual.active(s, worker)) {
                // The owner keeps the wheel wherever the job finished.
                a.duty.phase = .idle;
                a.duty.job = .{};
                a.duty.until = 0;
                a.flight = .{};
                s.population.?.registry.get(worker).?.target = null;
            } else if (a.duty.post.role == .medic and success and a.duty.phase == .returning) idle(s, a) else try returnHome(s, a);
        }
        return;
    }
}

fn idle(s: *Simulation, a: *Actor) void {
    a.stop();
    const d = &a.duty;
    d.phase = .idle;
    d.until = s.time.tick + 2 * HZ;
    d.job = .{};
    const e = s.population.?.registry.get(d.person).?;
    e.target = null;
    @import("staff_roster.zig").parkAt(s, d, e);
}

fn retry(s: *Simulation, a: *Actor) void {
    const d = &a.duty;
    if (s.ops.request(d.job.order)) |o| {
        o.worker = null;
        o.helped = false;
    }
    s.ops.stats.reroutes += 1;
    idle(s, a);
    d.until += 4 * HZ;
}

fn stabilize(s: *Simulation, a: *Actor, o: *Order, on_foot: bool) void {
    a.stop();
    const d = &a.duty;
    walk.halt(s.population.?.registry.get(d.person).?);
    o.helped = true;
    d.phase = .working;
    d.until = s.time.tick + 8 * HZ;
    s.ops.cases.get(o.id).?.visit.on_foot = on_foot;
}

fn transportPatient(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
    const case = s.ops.cases.get(o.id).?;
    if (medical.critical(s, o) and !case.visit.on_foot) {
        if (try path(s, a, d.base)) {
            return boardPatient(s, a, o);
        }
        case.visit.on_foot = true;
    }
    try conclude(s, o.id, true);
}

// If a road is cut after the paramedic reached the guest, the crew
// completes treatment where they stand. Never strand a family in a cart.
fn interrupted(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.phase == .delivering) return conclude(s, d.job.order, false);
    if (d.post.role == .medic and d.job.order != 0) {
        const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
        if (o.helped) {
            s.ops.cases.get(o.id).?.visit.on_foot = true;
            return conclude(s, o.id, true);
        }
        return stabilize(s, a, o, true);
    }
    retry(s, a);
}

fn collect(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
    const tile = target(s, o) orelse return conclude(s, o.id, false);
    const animal = @import("../dinosaurs/animal_control.zig").stockAt(s, o.work.lot) orelse return conclude(s, o.id, false);
    const e = s.population.?.registry.read(d.person).?;
    const from = walk.cell(&park.world.get().map, e);
    // A goat can move during the three seconds the rangers need to catch
    // it. Approach again if it has run twice the initial catch distance.
    if (separation(e.x, e.z, animal.x, animal.z) > 14) {
        o.helped = false;
        if (!ranger.reachable(from, tile) or !try path(s, a, tile)) return retry(s, a);
        d.phase = .outbound;
        d.job.cell = tile;
        return;
    }
    if (!ranger.reachable(from, o.work.cell) or !try path(s, a, o.work.cell)) {
        o.helped = false;
        return retry(s, a);
    }
    try passenger.board(s, a);
    d.job.cell = o.work.cell;
    d.phase = .delivering;
}

fn retrieve(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    const h = d.job.subject.?;
    if (!try ranger.settle(s, a)) return conclude(s, d.job.order, false);
    if (s.population.?.herd.plans[h.index].home < 0) return conclude(s, d.job.order, true);
    const home = wildlife.homeCell(s, h) orelse return;
    const e = s.population.?.registry.get(d.person).?;
    const from = walk.cell(&park.world.get().map, e);
    if (!ranger.reachable(from, home) or !try path(s, a, home)) {
        // A jeep can guard an escapee but cannot carry it through a
        // closed fence. Pass the same reservation to an air crew.
        const o = s.ops.request(d.job.order).?;
        const tile = walk.cell(&park.world.get().map, s.population.?.registry.get(h).?);
        if (tile < 0) return;
        const point = walk.center(&park.world.get().map, tile);
        if (air.nearest(s, o, point, null)) |heli| {
            try returnHome(s, a);
            o.helped = false;
            air.begin(s, heli, o, tile);
            assign(s, o, heli, tile);
        }
        return;
    }
    if (!wildlife.load(s, h)) return conclude(s, d.job.order, false);
    d.job.cell = home;
    d.phase = .delivering;
    ranger.carry(s, a);
}

fn arrive(s: *Simulation, a: *Actor) !void {
    if (garage.dock(s, a)) return;
    a.stop();
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    walk.halt(e);
    if (d.job.task == .shield) {
        d.phase = .working;
        d.until = s.time.tick + 3 * HZ;
        if (security.close(s, d, d.job, 6)) s.ops.stats.guards += 1;
        return;
    }
    if (d.job.order == 0) return idle(s, a);
    const o = s.ops.request(d.job.order) orelse return idle(s, a);
    if (o.work.task == .medical) {
        if (o.helped) {
            travel.place(s, patient(s, o).?, walk.center(&park.world.get().map, d.base), null);
            return conclude(s, o.id, true);
        }
        return stabilize(s, a, o, false);
    }
    if (d.phase == .delivering) return conclude(s, o.id, true);
    if (d.post.role == .ranger) {
        const tile = target(s, o) orelse return conclude(s, o.id, false);
        const live = walk.center(&park.world.get().map, tile);
        const at = walk.cell(&park.world.get().map, e);
        if (o.work.task != .care and !ranger.reachable(at, tile)) return retry(s, a);
        const distance = if (o.work.task == .collect) blk: {
            const animal = @import("../dinosaurs/animal_control.zig").stockAt(s, o.work.lot) orelse return conclude(s, o.id, false);
            break :blk separation(e.x, e.z, animal.x, animal.z);
        } else separation(e.x, e.z, live.x, live.z);
        const here = switch (o.work.task) {
            .care => ranger.canTreatFrom(s, o.work.subject.?, at, distance <= 9.01),
            .collect => distance <= 7,
            else => distance <= 9.01,
        };
        if (!here) {
            if (!try path(s, a, tile)) return retry(s, a);
            d.job.cell = tile;
            return;
        }
    }
    d.phase = .working;
    const duration: u32 = switch (o.work.task) {
        .repair => 6,
        .care, .mend => 4,
        .spay => 10,
        .rescue, .settle => 1,
        .collect => 3,
        .security => 8,
        .inspect => 5,
        else => unreachable,
    };
    d.until = s.time.tick + duration * HZ;
    o.helped = true;
}

// The officer follows the closest exposed visitor, rechecking their
// position every three seconds as in SecurityCart._work.
fn protect(s: *Simulation, a: *Actor) !bool {
    const d = &a.duty;
    const job = security.ward(s, d) orelse return false;
    const e = s.population.?.registry.get(d.person).?;
    const yaw = d.motor.yaw;
    if (security.close(s, d, job, 6)) {
        if (d.phase != .working or !d.job.subject.?.eql(job.subject.?)) s.ops.stats.guards += 1;
        a.stop();
        walk.halt(e);
        d.motor.yaw = yaw;
        d.phase = .working;
    } else if (d.phase != .outbound or d.job.cell != job.cell) {
        if (!try path(s, a, job.cell)) return false;
        d.motor.yaw = yaw;
        d.phase = .outbound;
    }
    d.job = job;
    d.until = s.time.tick + 3 * HZ;
    e.target = job.subject;
    return true;
}

pub fn tick(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    if (d.post.role == .helicopter) {
        switch (try air.tick(s, a)) {
            .moving => {},
            .success => try conclude(s, d.job.order, true),
            .interrupted => try conclude(s, d.job.order, false),
            .landed => {
                a.flight = .{};
                d.trips +|= 1;
                idle(s, a);
            },
        }
        return;
    }
    if (a.garage.stage != .none) {
        switch (garage.advance(s, a)) {
            .launched, .moving => {},
            .parked => idle(s, a),
            .blocked => try interrupted(s, a),
        }
        return;
    }
    if (d.job.task == .shield and s.time.tick >= d.until and !try protect(s, a)) return returnHome(s, a);
    switch (d.phase) {
        .idle => return,
        .working => {
            if (s.time.tick < d.until) return;
            if (d.job.task == .care) {
                // A gate may disappear, a pen may split, or a flyer may leave
                // during treatment. Recheck before curing and billing.
                const m = &park.world.get().map;
                const jeep = s.population.?.registry.get(d.person).?;
                const h = d.job.subject.?;
                const site = ranger.targetCell(s, d.job) orelse return conclude(s, d.job.order, false);
                const point = walk.center(m, site);
                if (!ranger.canTreatFrom(s, h, walk.cell(m, jeep), separation(jeep.x, jeep.z, point.x, point.z) <= 9.01))
                    return retry(s, a);
            }
            if (d.job.task == .medical) return transportPatient(s, a);
            if (d.job.task == .rescue) return retrieve(s, a);
            if (d.job.task == .collect) return collect(s, a);
            if (d.job.task == .settle) return conclude(s, d.job.order, try ranger.settle(s, a));
            try conclude(s, d.job.order, true);
        },
        .outbound, .returning, .delivering => {
            if (d.version != s.input.graph_version) {
                if (!try path(s, a, if (d.phase == .returning) d.base else d.job.cell)) {
                    return interrupted(s, a);
                }
            }
            if (d.phase == .returning and a.path.cells.items.len -| d.motor.index <= 2 and garage.dock(s, a)) return;
            const outcome = travel.drive(s, a);
            if (d.phase == .delivering) ranger.carry(s, a);
            if (d.seats != 0) {
                const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
                travel.carry(s, patient(s, o).?, d.person);
            }
            switch (outcome) {
                .arrived => try arrive(s, a),
                .waiting, .moving => {},
                .blocked => try interrupted(s, a),
            }
        },
        else => return error.InvalidDispatch,
    }
}

fn aid(s: *Simulation, o: *Order) void {
    const h = o.work.subject orelse return;
    const reg = &s.population.?.registry;
    const guest = reg.get(h) orelse return;
    if (operations.guardNear(s, guest.x, guest.z, 3.5)) {
        o.aided +|= 1;
        if (o.aided % 2 == 0) o.deadline +|= 1;
    }
}

fn issue(s: *Simulation, req: operations.Dispatch) !void {
    _ = operations.request(s, req) catch |err| switch (err) {
        error.InvalidDispatch, error.PatientUnavailable, error.AlreadyDispatched, error.BuildingInUse, error.DispatchLimit, error.InaccessibleBuilding => return,
        else => return err,
    };
}

// An occupied mechanic will take the next repair in turn. A depot with
// no driver or no usable departure point cannot handle the incident.
pub fn maintenanceStaffed(s: *const Simulation) bool {
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (d.post.role == .maintenance and d.base >= 0 and !manual.active(s, d.person)) return true;
    }
    return false;
}

pub fn maintenanceCovered(s: *const Simulation, lot: @import("../buildings/building_records.zig").Entry) bool {
    const b = lot.definition(s.catalog.?.data());
    return maintenanceStaffed(s) and @import("../buildings/building_site.zig").workAccess(&park.world.get().map, b, lot.site) >= 0;
}

pub fn breakdown(s: *Simulation, lot: @import("../buildings/building_records.zig").Entry) void {
    const b = lot.definition(s.catalog.?.data());
    const covered = maintenanceCovered(s, lot);
    s.events.emit(.{ .kind = .breakdown, .tick = s.time.tick, .value = lot.id, .detail = b.id, .history_only = covered });
}

// Building.can_break and Events._roll_breakdowns. Roll by permanent
// lot ID so finishing a new building never rerolls its neighbors.
fn breakdowns(s: *Simulation) !void {
    const data = s.catalog.?.data();
    for (s.buildings.rows.items) |*e| {
        if (e.ready > s.time.tick or e.broken or !e.canBreak(data) or s.ops.repairing(e.id)) continue;
        var draw = park.world.get().random(e.id, 0x627265616b);
        if (draw.float() >= e.breakdownRate() * 10 / data.settings.day_length) continue;
        e.broken = true;
        breakdown(s, e.*);
    }
}

// Staff._maintenance_jobs. An existing work order claims an edge until
// completion or cancellation. A manual repair while en route costs only once.
fn nextFence(s: *Simulation, ids: []const u32) ?operations.Dispatch {
    outer: for (ids) |id| {
        for (s.ops.orders.items) |o| {
            if (o.work.task == .mend and o.work.lot == id) continue :outer;
        }
        return .{ .task = .mend, .lot = id };
    }
    return null;
}

fn nextRepair(s: *Simulation) !?operations.Dispatch {
    const office = &s.ops;
    try office.fences.refresh(s);
    if (nextFence(s, office.fences.gaps.items)) |urgent| return urgent;
    for (s.buildings.rows.items) |e| {
        if (!e.broken or office.repairing(e.id)) continue;
        if (@import("../buildings/building_site.zig").workAccess(&park.world.get().map, e.definition(s.catalog.?.data()), e.site) >= 0)
            return .{ .task = .repair, .lot = e.id };
    }
    return nextFence(s, office.fences.damaged.items);
}

fn maintenance(s: *Simulation) !void {
    const office = &s.ops;
    for (office.actors.items) |*a| {
        const d = &a.duty;
        if (d.post.role != .maintenance or d.phase != .idle or d.base < 0 or d.until > s.time.tick or shifts.reliefDue(s, a)) continue;
        if (office.orders.items.len >= records.max_orders or office.stats.next_order == std.math.maxInt(u32)) break;
        const req = try nextRepair(s) orelse break;
        if (!garage.canLeave(s, a)) continue;
        const id = try operations.request(s, req);
        const o = office.request(id).?;
        const tile = o.work.cell;
        const driving = try path(s, a, tile);
        assign(s, o, a, tile);
        if (!driving) {
            // Vehicle._process_ranger sends the crew by boat for isolated
            // fences. They work beside inaccessible venues. Leave the truck
            // parked rather than relocating it through walls.
            d.phase = .working;
            d.until = s.time.tick + @as(u64, if (req.task == .mend) 8 else 6) * HZ;
            o.helped = true;
        }
    }
}

fn monitor(s: *Simulation) !void {
    const now = s.time.tick;
    const data = s.catalog.?.data();
    const day = data.settings.day_length;
    const w = park.world.get();
    if (now % (10 * HZ) == 0) try breakdowns(s);
    try maintenance(s);
    if (s.buildings.open and s.visits.count() >= 40) {
        for (s.buildings.rows.items) |lot| {
            if (lot.ready > now or lot.broken) continue;
            const id = lot.definition(data).id;
            if (security.scenes(id)) {
                var draw = w.random(lot.id, 0x7363656e65);
                if (draw.float() < 1 / (4 * day)) try issue(s, .{ .task = .security, .lot = lot.id });
            } else if (security.risk(id)) |risk| {
                var draw = w.random(lot.id, 0x7468656674);
                if (draw.float() < 1 / (risk.days * day)) try security.theft(s, lot);
            }
        }
    }
    try medical.monitor(s);
}

fn rangers(s: *Simulation) !void {
    const office = &s.ops;
    for (office.actors.items) |*a| {
        const d = &a.duty;
        if (manual.active(s, d.person) or (d.post.role == .helicopter and manual.aboard(s, d.person))) continue;
        if (d.phase != .idle or d.base < 0 or d.until > s.time.tick or shifts.reliefDue(s, a)) continue;
        if (d.post.role == .security) {
            _ = try protect(s, a);
            continue;
        }
        if (d.post.role != .ranger and d.post.role != .helicopter) continue;
        if (office.orders.items.len >= records.max_orders or office.stats.next_order == std.math.maxInt(u32)) break;
        if (!garage.canLeave(s, a)) continue;
        const id = try ranger.next(s, a) orelse continue;
        try send(s, office.request(id).?);
    }
}

/// A carcass or dead animal can disappear in the animal step, after
/// dispatch has already run. Never save an order for a recycled slot.
pub fn lostTargets(s: *Simulation) !void {
    var i: usize = 0;
    while (i < s.ops.orders.items.len) {
        const o = &s.ops.orders.items[i];
        if ((ranger.animal(o.work.task) or o.work.task == .collect) and target(s, o) == null) {
            try conclude(s, o.id, false);
        } else i += 1;
    }
}

// Wait for the first dispatch pass. A walk-in, foot patrol or assigned
// vehicle needs a history entry, but no demand for the owner's attention.
fn reportResponse(s: *Simulation, id: u32) void {
    const o = s.ops.request(id) orelse return;
    const assigned = o.helped or o.worker != null;
    if (o.work.task == .medical) {
        const case = s.ops.cases.get(id) orelse return;
        s.events.emit(.{ .kind = .emergency, .tick = s.time.tick, .subject = o.work.subject, .value = id, .detail = @tagName(case.visit.cause), .history_only = assigned or case.visit.clinic != 0 });
    } else if (o.work.task == .security) {
        s.events.emit(.{ .kind = .urgent, .tick = s.time.tick, .value = id, .detail = "security", .history_only = assigned or security.responder(s, o.work.lot) != null });
    }
}

pub fn update(s: *Simulation) !void {
    const now = s.time.tick;
    if (now % HZ == 0) try monitor(s);
    var i: usize = 0;
    while (i < s.ops.orders.items.len) {
        const o = &s.ops.orders.items[i];
        const report = if (o.urgent() and now == o.opened + 1) o.id else null;
        defer if (report) |id| reportResponse(s, id);
        if (o.work.task == .medical) {
            if (!o.helped) aid(s, o);
            if (now < o.deadline or o.helped) {
                if (try medical.walking(s, o)) |done| {
                    if (done) try conclude(s, o.id, true) else i += 1;
                    continue;
                }
            }
        }
        if (o.work.task == .security and o.worker == null) {
            if (security.responder(s, o.work.lot)) |a| {
                if (a.duty.phase == .working) {
                    if (now >= a.duty.until) {
                        try concludeAs(s, o.id, true, a.duty.person);
                    } else i += 1;
                    continue;
                }
                if (now < o.deadline) {
                    i += 1;
                    continue;
                }
            }
        }
        if (target(s, o) == null or (now >= o.deadline and (!o.urgent() or !o.helped))) {
            try conclude(s, o.id, false);
            continue;
        }
        if (o.worker == null and (now == o.opened + 1 or now % HZ == 0)) try send(s, o);
        i += 1;
    }
    if (now % HZ == 0) try rangers(s);
}

/// The crew resumes unfinished work where the owner left them. A missing
/// route has the same outcome here as an interruption during automatic work.
pub fn rejoin(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    d.until = 0;
    const o = s.ops.request(d.job.order) orelse return returnHome(s, a);
    if (d.post.role == .helicopter) {
        if (d.seats != 0) {
            air.divert(s, a, s.population.?.registry.get(d.person).?);
            return;
        }
        if (d.phase == .delivering) {
            if (wildlife.homeCell(s, d.job.subject.?)) |home| {
                d.job.cell = home;
                a.flight = .{ .stage = .rising, .landing = .home, .goal = home };
                return;
            }
            try conclude(s, o.id, false);
            return returnHome(s, a);
        }
        air.begin(s, a, o, o.work.cell);
        assign(s, o, a, o.work.cell);
        return;
    }
    if (d.phase == .delivering) {
        if (d.job.task == .collect) {
            if (stock.validDrop(s, o.work.cell) and try path(s, a, o.work.cell)) return;
            return conclude(s, o.id, false);
        }
        if (wildlife.homeCell(s, d.job.subject.?)) |home| {
            d.job.cell = home;
            if (try path(s, a, home)) return;
        }
        try conclude(s, o.id, false);
        return returnHome(s, a);
    }
    if (d.seats != 0) {
        if (!try path(s, a, d.base)) {
            try interrupted(s, a);
            try returnHome(s, a);
        }
        return;
    }
    if (target(s, o)) |tile| {
        if (try path(s, a, tile)) {
            o.helped = false;
            d.phase = .outbound;
            d.job.cell = tile;
            return;
        }
    }
    if (d.phase == .working) o.helped = false;
    if (s.ops.cases.get(o.id)) |case| case.visit.on_foot = false;
    o.worker = null;
    try returnHome(s, a);
}

fn boardPatient(s: *Simulation, a: *Actor, o: *const Order) void {
    const d = &a.duty;
    const p = s.visits.party(o.party).?;
    d.phase = .returning;
    d.seats = p.size;
    people.mode(s, p, park.guests.S_RIDE, 0, true);
    travel.carry(s, p, d.person);
    s.events.emit(.{ .kind = .boarded, .tick = s.time.tick, .subject = d.person, .value = p.size, .detail = "medic" });
}

/// Owner jobs can be done on the spot with no route from a garage. Reuse
/// a reservation when one exists, otherwise issue a numbered work record
/// here. Both paths pass through the same accounting as automatic crews.
fn manualOrder(s: *Simulation, work: records.Assignment) !*Order {
    const office = &s.ops;
    for (office.orders.items) |*o| {
        if (o.work.task == work.task and o.work.lot == work.lot and std.meta.eql(o.work.subject, work.subject)) return o;
    }
    if (work.task == .security or work.task == .medical or work.cell < 0) return error.InvalidDispatch;
    if (office.orders.items.len >= records.max_orders or office.stats.next_order == std.math.maxInt(u32)) return error.DispatchLimit;
    const id = office.stats.next_order;
    try office.orders.append(s.allocator, .{
        .id = id,
        .work = work,
        .opened = s.time.tick,
        .deadline = s.time.tick + economy.dayTicks(s.catalog.?.data()),
    });
    office.stats.next_order += 1;
    const o = &office.orders.items[office.orders.items.len - 1];
    o.work.order = id;
    return o;
}

pub fn finishHere(s: *Simulation, a: *Actor, work: records.Assignment) !void {
    const o = try manualOrder(s, work);
    const own = if (o.worker) |h| h.eql(a.duty.person) else false;
    if (work.task == .settle and !try ranger.sleep(s, work.subject.?, o.id, true))
        return conclude(s, o.id, false);
    try concludeAs(s, o.id, true, a.duty.person);
    if (!own) a.duty.finished +|= 1;
}

// Take over a call from another crew without duplicating a patient, a
// charge, or a waiting order. Unfinished work returns to the dispatcher.
fn claim(s: *Simulation, a: *Actor, o: *Order) !void {
    const d = &a.duty;
    if (d.seats != 0 or d.phase == .delivering) return error.VehicleOccupied;
    if (o.worker) |h| {
        if (!h.eql(d.person)) {
            const old = s.ops.find(h) orelse return error.InvalidDispatch;
            if (old.duty.seats != 0 or old.duty.phase == .delivering) return error.VehicleOccupied;
            try returnHome(s, old);
        }
    }
    if (s.ops.request(d.job.order)) |prior| {
        prior.worker = null;
        prior.helped = false;
        if (s.ops.cases.get(prior.id)) |case| case.visit.on_foot = false;
    }
    assign(s, o, a, o.work.cell);
    o.helped = true;
    d.until = 0;
}
pub fn helpHere(s: *Simulation, a: *Actor, id: u32) !void {
    const o = s.ops.request(id) orelse return error.InvalidDispatch;
    const case = s.ops.cases.get(o.id) orelse return error.InvalidDispatch;
    if (case.visit.clinic != 0) return error.PatientUnavailable;
    try claim(s, a, o);
    case.visit.on_foot = false;
    if (a.duty.post.role == .helicopter)
        return air.carryPatient(s, a, o, s.population.?.registry.get(a.duty.person).?);
    if (medical.critical(s, o)) return boardPatient(s, a, o);
    try conclude(s, id, true);
}
pub fn liftHere(s: *Simulation, a: *Actor, h: records.Handle) !void {
    const d = &a.duty;
    const m = &park.world.get().map;
    const tile = walk.cell(m, s.population.?.registry.get(h) orelse return error.StaleHandle);
    const o = try manualOrder(s, .{ .task = .rescue, .subject = h, .cell = tile });
    try claim(s, a, o);
    if (!wildlife.load(s, h)) return conclude(s, o.id, false);
    d.phase = .delivering;
    d.job.cell = wildlife.homeCell(s, h) orelse tile;
    if (d.post.role == .helicopter) a.flight = .{ .stage = .rising, .landing = .home, .goal = d.job.cell };
    ranger.carry(s, a);
    try lostTargets(s);
}
pub fn releaseHere(s: *Simulation, a: *Actor, cell: i32) !void {
    const d = &a.duty;
    if (d.job.task == .collect and d.phase == .delivering) {
        if (!stock.validDrop(s, cell)) return error.NoSafeLanding;
        const order = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
        order.work.cell = cell;
        return conclude(s, order.id, true);
    }
    const h = d.job.subject orelse return error.InvalidDispatch;
    if (!wildlife.unload(s, h, cell)) return error.NoSafeLanding;
    // The destination is the owner's choice, so skip the crew's automatic
    // unload at the old exhibit.
    d.phase = .working;
    const at = walk.cell(&park.world.get().map, s.population.?.registry.read(h).?);
    s.events.emit(.{ .kind = .wildlife_moved, .tick = s.time.tick, .subject = h, .value = at });
    try conclude(s, d.job.order, true);
}

pub fn waitingCall(s: *const Simulation) ?*Order {
    var best: ?*Order = null;
    var priority: u8 = 3;
    for (s.ops.orders.items) |*o| {
        if (o.worker != null or o.helped or o.deadline <= s.time.tick) continue;
        const rank: u8 = switch (o.work.task) {
            .medical => blk: {
                const case = s.ops.cases.get(o.id) orelse continue;
                if (case.visit.clinic != 0) continue;
                break :blk @intFromBool(!case.visit.cause.critical());
            },
            .rescue => if (wildlife.escaped(s, o.work.subject.?)) 2 else continue,
            else => continue,
        };
        if (rank >= priority) continue;
        best = o;
        priority = rank;
    }
    return best;
}

pub fn pilot(s: *Simulation, a: *Actor) !void {
    const o = waitingCall(s) orelse return error.NoWaitingCall;
    const tile = target(s, o) orelse return error.NoWaitingCall;
    air.begin(s, a, o, tile);
    assign(s, o, a, tile);
    // The rotor is already turning when the owner hands over.
    a.duty.until = 0;
}
