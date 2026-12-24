//! OPS1 stores work and travel separately from the people, vehicles and
//! park ledger. Check both sides of each link before a controller can run.
const std = @import("std");
const records = @import("operation_records.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const entities = @import("../simulation/entities.zig");
const Handle = entities.Handle;
const visits = @import("../visitors/visitor_records.zig");

fn post(s: *Simulation, worker_actor: *const records.Actor) !void {
    const d = &worker_actor.duty;
    try worker_actor.cabin.validate(s, d, false);
    try worker_actor.exiting.validate(s, d, true);
    if (!worker_actor.passenger.valid(s, worker_actor)) return error.InvalidDispatch;
    const worker = s.population.?.registry.get(d.person) orelse return error.MissingEmployee;
    if (worker.vehicle != null or worker.number != @import("staff_roster.zig").number(d.post, d.shift)) return error.InvalidRoster;
    if (d.change) |c| {
        const relief = s.population.?.registry.get(c.person) orelse return error.MissingEmployee;
        if (relief.number != @import("staff_roster.zig").number(d.post, d.shift ^ 1)) return error.InvalidCommute;
    }
    if (d.person.kind == .staff) {
        const adviser = @import("staff_adviser.zig");
        if (adviser.role(d.post.role) != null) {
            if (!adviser.valid(worker_actor)) return error.InvalidStaffTask;
            return;
        }
        if (d.seats != 0 or d.job.order != 0) return error.InvalidRoster;
        switch (d.phase) {
            .idle, .returning => if (d.job.task != .patrol) return error.InvalidStaffTask,
            .outbound, .working => {
                const ok = switch (d.job.task) {
                    .patrol => d.phase == .outbound,
                    .sweep => d.post.role == .cleaner,
                    .survey => d.post.role == .surveyor and d.job.subject != null,
                    .tend, .mow => d.post.role == .gardener,
                    .assist => d.post.role == .guard,
                    .shield => d.post.role == .guard and d.job.subject != null,
                    else => false,
                };
                if (!ok or d.job.cell < 0) return error.InvalidStaffTask;
            },
            else => return error.InvalidStaffTask,
        }
        return;
    }
    switch (d.post.role) {
        .bus => {
            if (d.job.order != 0 or d.seats > 22) return error.InvalidBoarding;
            // A temporary set-down retains its chosen tile even if a
            // bulldozer just removed the path. Recheck access on tick.
            if (d.job.cell >= 0 and (d.phase != .calling or d.until == 0 or d.until > s.time.tick))
                return error.InvalidBoarding;
            switch (d.phase) {
                .idle, .returning => if (d.seats != 0) return error.InvalidBoarding,
                .driving => if (d.next_stop == 0) return error.InvalidBoarding,
                .calling => if (d.stop == 0) return error.InvalidBoarding,
                else => return error.InvalidBoarding,
            }
        },
        .tour => {
            if (d.job.order != 0 or d.seats > 6) return error.InvalidBoarding;
            switch (d.phase) {
                .idle => if (d.seats != 0) return error.InvalidBoarding,
                .boarding => if (d.seats == 0) return error.InvalidBoarding,
                // The owner can start a lap without a paying party. Such
                // a jeep must have the actual circuit to drive.
                .touring => if (d.seats == 0 and worker_actor.path.cells.items.len < 6) return error.InvalidBoarding,
                .returning => if (d.job.cell < 0) return error.InvalidBoarding,
                else => return error.InvalidBoarding,
            }
        },
        else => {
            switch (d.phase) {
                .outbound, .working => {
                    const shielding = d.job.task == .shield and d.post.role == .security and d.job.subject != null;
                    if ((d.job.order == 0) != shielding or d.seats != 0) return error.InvalidDispatch;
                },
                .delivering => if ((d.job.task != .rescue and d.job.task != .collect) or d.job.order == 0 or d.seats != 0) return error.InvalidDispatch,
                .idle => if (d.occupied()) return error.InvalidDispatch,
                .returning => {
                    if (d.job.order != 0 and ((d.post.role != .medic and d.post.role != .helicopter) or d.seats == 0)) return error.InvalidDispatch;
                    if (d.job.order == 0 and d.seats != 0) return error.InvalidDispatch;
                },
                else => return error.InvalidDispatch,
            }
        },
    }
}

fn party(s: *Simulation, p: *visits.Party, carrier: ?Handle) !void {
    for (p.people()) |member| {
        const e = s.population.?.registry.get(member.handle) orelse return error.InvalidBoarding;
        if (!std.meta.eql(carrier, e.vehicle) or (carrier != null and e.visible)) return error.InvalidBoarding;
    }
}

fn order(s: *Simulation, o: *const records.Order) !void {
    const role = @import("dispatch.zig").team(o.work.task) orelse return error.InvalidDispatch;
    const case = s.ops.cases.get(o.id);
    if ((case != null) != (o.work.task == .medical)) return error.InvalidDispatch;
    const walking = case != null and case.?.visit.clinic != 0;
    if (o.work.cell < 0 or o.deadline <= o.opened or (o.helped and o.worker == null and !walking)) return error.InvalidDispatch;
    if (walking and (o.worker != null or (case.?.visit.treated_at != 0) != o.helped)) return error.InvalidDispatch;
    if (case) |row| {
        const visit = row.visit;
        if (visit.clinic >= s.buildings.next_id or (visit.on_foot and o.worker == null)) return error.InvalidDispatch;
        if (visit.treated_at != 0 or (walking and visit.version == s.input.graph_version)) {
            const clinic = s.buildings.get(visit.clinic) orelse return error.InvalidDispatch;
            if (clinic.definition(s.catalog.?.data()).kind != .clinic or clinic.ready > s.time.tick) return error.InvalidDispatch;
        }
    }
    var carrier: ?Handle = null;
    if (o.worker) |h| {
        const d = &(s.ops.find(h) orelse return error.InvalidDispatch).duty;
        const flying = d.post.role == .helicopter and (o.work.task == .rescue or o.work.task == .medical);
        if ((!flying and d.post.role != role) or d.job.order != o.id or d.job.task != o.work.task or d.job.lot != o.work.lot or
            !std.meta.eql(d.job.subject, o.work.subject) or d.job.cell < 0 or
            (d.phase == .outbound) == o.helped) return error.InvalidDispatch;
        if (d.phase == .returning) carrier = h;
    }
    if (o.work.task == .medical) {
        const h = o.work.subject orelse return error.InvalidDispatch;
        const p = s.visits.party(o.party) orelse return error.InvalidDispatch;
        if (o.work.lot != 0 or p.idAt(h) == null or p.phase != .assisted) return error.InvalidDispatch;
        try party(s, p, carrier);
    } else if (o.work.task == .mend) {
        const cell = @import("operation_fence.zig").cell(o.work.lot, @intCast(@import("park").world.get().map.n)) orelse return error.InvalidDispatch;
        if (o.work.subject != null or o.party != 0 or o.work.cell != cell) return error.InvalidDispatch;
    } else if (o.work.task == .collect) {
        if (o.work.subject != null or o.party != 0 or o.work.cell < 0 or o.work.lot == 0) return error.InvalidDispatch;
        for (s.ops.orders.items) |other| if (other.id != o.id and other.work.task == .collect and other.work.lot == o.work.lot) return error.InvalidDispatch;
        if (@import("../wildlife/stock_passenger.zig").aboard(s, o.work.lot)) |a| {
            if (a.duty.job.order != o.id or a.duty.job.cell != o.work.cell) return error.InvalidDispatch;
        } else if (@import("../dinosaurs/animal_control.zig").stockAt(s, o.work.lot) == null) return error.InvalidDispatch;
    } else if (o.work.task == .care and o.work.subject == null) {
        // A goat or pig (`dispatch_ranger.Patient`).
        if (o.party != 0 or o.work.lot == 0 or @import("../dinosaurs/animal_control.zig").stockAt(s, o.work.lot) == null) return error.InvalidDispatch;
        for (s.ops.orders.items) |other| if (other.id != o.id and other.work.subject == null and other.work.lot == o.work.lot and
            (other.work.task == .care or other.work.task == .collect)) return error.InvalidDispatch;
    } else if (@import("dispatch_ranger.zig").animal(o.work.task)) {
        const h = o.work.subject orelse return error.InvalidDispatch;
        if (h.kind != .dinosaur or !s.population.?.registry.contains(h) or o.party != 0 or o.work.lot != 0) return error.InvalidDispatch;
        const hauling = if (o.worker) |worker| s.ops.find(worker).?.duty.phase == .delivering else false;
        if (hauling != s.population.?.herd.kernel.dinoRow(h.index).has(@import("park").spatial.CARRIED)) return error.InvalidDispatch;
    } else {
        const e = s.buildings.get(o.work.lot) orelse return error.InvalidDispatch;
        if (o.work.subject != null or e.ready > s.time.tick or o.party != 0) return error.InvalidDispatch;
    }
}

fn account(s: *Simulation) !void {
    const stats = &s.ops.stats;
    const billed = s.ops.billed;
    const rates = &s.catalog.?.data().settings;
    if (billed.fixes > stats.repaired or billed.treatments > stats.care) return error.InvalidWorkTotals;
    const work = @as(u128, stats.repaired - billed.fixes) * 100 + @as(u128, stats.care - billed.treatments) * 75 +
        @as(u128, billed.fixes) * rates.fix_cost + @as(u128, billed.treatments) * rates.treat_cost +
        (@as(u128, billed.patches) + s.ops.mended) * rates.repair_cost + @as(u128, s.ops.contracted) * rates.contractor_cost +
        s.ops.services.totals.transfers_cost + s.ops.services.totals.spay_cost + @as(u128, s.ops.services.rangers.billed) * rates.tranq_cost;
    const totals = s.ops.services.totals;
    const done = @as(u128, totals.collected) + totals.sterilized + totals.rescued + s.ops.services.rangers.settled + stats.treated + s.ops.mended + stats.inspections + stats.repaired + stats.care + stats.resolved;
    if (totals.recovered > totals.rescued or @as(u128, totals.walked) + totals.flown + totals.onsite > stats.treated or
        @as(u128, totals.evacuated) + totals.lost > stats.cases -| stats.treated or
        stats.treated > stats.cases or stats.resolved > stats.incidents or stats.late > stats.changes or
        stats.bus_staff > stats.boardings or stats.safari_guests > 6 * @as(u128, stats.tours) or
        done + stats.canceled + stats.expired + s.ops.orders.items.len + 1 != stats.next_order or
        stats.work_cost != work or
        stats.work_cost != s.economy.?.lifetime.get(.staff_work) or stats.compensation != s.economy.?.lifetime.get(.compensation)) return error.InvalidWorkTotals;
}

pub fn validate(s: *Simulation) !void {
    try account(s);
    try @import("../visitors/services.zig").validate(s);
    const reg = &s.population.?.registry;
    const seats = try s.allocator.alloc(u32, reg.slots(.vehicle));
    defer s.allocator.free(seats);
    @memset(seats, 0);
    // Count passengers in the registry independently. Records on both
    // sides must agree, including unoccupied vehicles and waiting groups.
    var commuters: usize = 0;
    var cases: usize = 0;
    var trips: usize = 0;
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        try post(s, a);
        if (!a.crew.valid(s, a)) return error.InvalidStaffPath;
        if (!a.flight.valid(s, d)) return error.InvalidFlight;
        if (!a.garage.valid(a, reg.get(d.person).?)) return error.InvalidGarageTrip;
        if (!a.yield.valid(s, a)) return error.InvalidStaffYield;
        if (!a.outing.valid(s, a)) return error.InvalidCommute;
        if (d.change) |c| {
            if (reg.get(c.person).?.vehicle) |h| {
                commuters += 1;
                seats[h.index] += 1;
            }
        }
    }
    for (s.visits.parties.items) |*p| {
        const carrier = reg.get(p.leader()).?.vehicle;
        if (carrier) |h| seats[h.index] += p.size;
        switch (p.phase) {
            .transit => trips += 1,
            .assisted => cases += 1,
            .riding => {
                // Timed rides from pre-OPS1 parks and balloons have no driver.
                if (p.goal.service == .tour and p.due == std.math.maxInt(i64)) {
                    const driver = s.ops.at(p.goal.lot, 0) orelse return error.InvalidBoarding;
                    if (driver.duty.post.role != .tour) return error.InvalidBoarding;
                    try party(s, p, driver.duty.person);
                } else try party(s, p, null);
            },
            else => try party(s, p, null),
        }
    }
    for (s.ops.tickets.items) |bill| {
        const p = s.visits.party(bill.party) orelse return error.InvalidTicket;
        if (p.phase != .riding or p.goal.service != .tour or p.due != std.math.maxInt(i64) or
            bill.fare == 0 or bill.fare > (p.budget - p.purse) / p.size) return error.InvalidTicket;
        for (p.people()) |member| if (member.spent < bill.fare) return error.InvalidTicket;
    }
    var patients = std.AutoHashMapUnmanaged(u32, void).empty;
    defer patients.deinit(s.allocator);
    for (s.ops.orders.items) |*o| {
        try order(s, o);
        if (o.party != 0 and (try patients.getOrPut(s.allocator, o.party)).found_existing) return error.InvalidDispatch;
    }
    if (patients.count() != cases or s.ops.cases.rows.items.len != cases) return error.InvalidDispatch;
    for (s.ops.rides.items) |ride| {
        if (ride.board == ride.alight or ride.line == 0 or ride.board >= s.buildings.next_id or
            ride.alight >= s.buildings.next_id or ride.final >= s.buildings.next_id) return error.InvalidBoarding;
        if (ride.carrier) |h| {
            const a = s.ops.find(h) orelse return error.InvalidBoarding;
            if (a.duty.job.cell >= 0 and ride.phase != .alighting) return error.InvalidBoarding;
        }
        if (ride.commuter) |h| {
            const e = reg.get(h) orelse return error.InvalidBoarding;
            const at_door = ride.phase == .boarding or ride.phase == .alighting;
            if (at_door) {
                const carrier = ride.carrier orelse return error.InvalidBoarding;
                const d = &(s.ops.find(carrier) orelse return error.InvalidBoarding).duty;
                if (d.post.role != .bus or d.phase != .calling or (ride.phase == .boarding and d.stop != ride.board)) return error.InvalidBoarding;
                if (e.vehicle == null) {
                    // A reserved place counts towards capacity while its
                    // owner walks on the curb. There is no seated copy.
                    if (!e.visible or @import("../vehicles/bus_service.zig").runner(s, h) == null) return error.InvalidBoarding;
                    seats[carrier.index] += 1;
                    continue;
                }
                if (ride.phase != .alighting) return error.InvalidBoarding;
            }
            if (!std.meta.eql(ride.carrier, e.vehicle) or (ride.carrier != null and e.visible)) return error.InvalidBoarding;
            if (ride.carrier != null) {
                if (commuters == 0) return error.InvalidBoarding;
                commuters -= 1;
            }
        } else {
            const p = s.visits.party(ride.party) orelse return error.InvalidBoarding;
            if (p.phase != .transit or p.goal.cell < 0) return error.InvalidBoarding;
            try party(s, p, ride.carrier);
            if (ride.carrier) |h| {
                const a = s.ops.find(h) orelse return error.InvalidBoarding;
                if (ride.phase == .boarding and a.duty.stop != ride.board) return error.InvalidBoarding;
                const manifest = if (ride.phase == .alighting) &a.exiting else &a.cabin;
                try manifest.checkParty(p, ride);
            }
            trips -= 1;
        }
    }
    if (commuters != 0 or trips != 0) return error.InvalidBoarding;
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (d.person.kind == .vehicle and seats[d.person.index] != d.seats + a.exiting.countRiders()) return error.InvalidBoarding;
    }
}
