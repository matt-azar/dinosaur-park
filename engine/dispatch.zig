//! An incident owns its target and deadline until a crew finishes or time
//! runs out. A crew may be reassigned after a disruption without losing
//! the case, duplicating payment or abandoning a family inside a clinic.
const std = @import("std");
const park = @import("park");
const records = @import("operation_records.zig");
const Actor = records.Actor;
const Order = records.Order;
const Role = @import("entities.zig").Role;
const Simulation = @import("simulation.zig").Simulation;
const operations = @import("operations.zig");
const shifts = @import("staff_shifts.zig");
const walk = @import("staff_walk.zig");
const travel = @import("vehicle_travel.zig");
const people = @import("visitor_people.zig");
const economy = @import("economy.zig");
const security = @import("staff_security.zig");
const HZ = @import("clock.zig").HZ;

pub fn team(task: records.Task) ?Role {
    return switch (task) {
        .medical => .medic,
        .security => .security,
        .repair, .inspect, .mend => .maintenance,
        .care => .ranger,
        else => null,
    };
}

fn charge(s: *Simulation, amount: u32, compensation: bool) !void {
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

fn patient(s: *Simulation, o: *const Order) ?*@import("visitor_records.zig").Party {
    return if (o.work.task == .medical) s.visits.party(o.party) else null;
}

fn target(s: *Simulation, o: *const Order) ?i32 {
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
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    const m = &park.world.get().map;
    const from = walk.cell(m, e);
    if (from < 0 or to < 0 or to >= m.n * m.n) return false;
    if (!try @import("vehicle_route.zig").plan(s, a, to)) {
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
    const at = walk.center(m, tile);
    var nearest: ?*Actor = null;
    var best: f64 = if (o.work.task == .medical) 180 else if (o.work.task == .security) 240 else std.math.inf(f64);
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (d.post.role != role or d.phase != .idle or d.base < 0 or d.until > s.time.tick or shifts.reliefDue(s, a)) continue;
        const e = s.population.?.registry.get(d.person).?;
        if (!@import("vehicle_motion.zig").canPullOut(&s.population.?.registry, d.person)) continue;
        const distance = separation(e.x, e.z, at.x, at.z);
        if (distance < best) {
            best = distance;
            nearest = a;
        }
    }
    const a = nearest orelse return;
    const d = &a.duty;
    if (!try path(s, a, tile)) {
        d.until = s.time.tick + 5 * HZ;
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

fn release(s: *Simulation, o: *Order, success: bool) void {
    const p = patient(s, o) orelse return;
    const m = &park.world.get().map;
    // An interrupted rescue must clear every seat. Drop a stranded family
    // at the nearest path to the cart, even if the clinic lost access.
    if (s.population.?.registry.get(p.leader()).?.vehicle != null) {
        const near = walk.access(m, people.cell(s, p), 8);
        const fallback = if (m.gate[0] >= 0) m.gate[0] else p.entrance;
        travel.place(s, p, walk.center(m, if (near >= 0) near else fallback), null);
    }
    for (p.people()) |*member| {
        const row = member.row(&s.visitors);
        if (success) {
            member.mood.service(.first_aid);
            row[park.guests.ENERGY] = 1;
            row[park.guests.THIRST] = 0;
        } else {
            member.mood.refuse(.first_aid);
        }
    }
    @import("visitor_service.zig").idle(s, p, HZ);
}

fn conclude(s: *Simulation, id: u32, success: bool) !void {
    try concludeAs(s, id, success, null);
}

fn concludeAs(s: *Simulation, id: u32, success: bool, guard: ?records.Handle) !void {
    for (s.ops.orders.items, 0..) |*o, i| {
        if (o.id != id) continue;
        const stats = &s.ops.stats;
        if (success) {
            const rates = &s.catalog.?.data().settings;
            const amount: u32 = switch (o.work.task) {
                .repair => rates.fix_cost,
                .mend => rates.repair_cost,
                .care => rates.treat_cost,
                else => 0,
            };
            if (o.work.task == .mend) {
                try s.economy.?.lifetime.check(.{ .category = .staff_work, .amount = amount });
                if (!try @import("operation_fence.zig").mend(s, o.work.lot)) return concludeAs(s, id, false, null);
            }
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
        release(s, o, success);
        s.events.emit(.{ .kind = if (success) .work_done else .expired, .tick = s.time.tick, .subject = guard orelse o.worker, .value = o.id, .detail = @tagName(o.work.task) });
        const h = o.worker;
        _ = s.ops.orders.orderedRemove(i);
        if (h) |worker| {
            const a = s.ops.find(worker).?;
            if (success) a.duty.finished +|= 1;
            a.duty.seats = 0;
            if (a.duty.post.role == .medic and success) idle(s, a) else try returnHome(s, a);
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
    if (s.ops.request(d.job.order)) |o| o.worker = null;
    s.ops.stats.reroutes += 1;
    idle(s, a);
    d.until += 4 * HZ;
}

fn treat(s: *Simulation, a: *Actor, o: *Order) void {
    const d = &a.duty;
    const p = patient(s, o).?;
    travel.place(s, p, walk.center(&park.world.get().map, d.base), null);
    people.mode(s, p, park.guests.S_USE, 15, true);
    d.seats = 0;
    d.phase = .working;
    d.until = s.time.tick + 15 * HZ;
    const vehicle = s.population.?.registry.get(d.person).?;
    walk.halt(vehicle);
    vehicle.visible = false;
}

fn arrive(s: *Simulation, a: *Actor) !void {
    a.stop();
    const d = &a.duty;
    const e = s.population.?.registry.get(d.person).?;
    walk.halt(e);
    if (d.job.order == 0) return idle(s, a);
    const o = s.ops.request(d.job.order) orelse return idle(s, a);
    if (o.work.task == .medical) {
        if (o.helped) return treat(s, a, o);
        const p = patient(s, o).?;
        o.helped = true;
        d.phase = .returning;
        d.seats = p.size;
        people.mode(s, p, park.guests.S_RIDE, 0, true);
        travel.carry(s, p, d.person);
        if (!try path(s, a, d.base)) {
            return conclude(s, o.id, false);
        }
        return;
    }
    if (o.work.task == .care) {
        const tile = target(s, o) orelse return conclude(s, o.id, false);
        const live = walk.center(&park.world.get().map, tile);
        if (separation(e.x, e.z, live.x, live.z) > 12) {
            if (!try path(s, a, tile)) return retry(s, a);
            d.job.cell = tile;
            return;
        }
    }
    d.phase = .working;
    const duration: u32 = switch (o.work.task) {
        .repair => 6,
        .care, .mend => 4,
        .security => 8,
        .inspect => 5,
        else => unreachable,
    };
    d.until = s.time.tick + duration * HZ;
    o.helped = true;
}

pub fn tick(s: *Simulation, a: *Actor) !void {
    const d = &a.duty;
    switch (d.phase) {
        .idle => return,
        .working => {
            if (s.time.tick >= d.until) try conclude(s, d.job.order, true);
        },
        .outbound, .returning => {
            if (d.version != s.input.graph_version) {
                if (!try path(s, a, if (d.phase == .returning) d.base else d.job.cell)) {
                    if (d.seats > 0) return conclude(s, d.job.order, false);
                    return retry(s, a);
                }
            }
            const outcome = travel.drive(s, a);
            if (d.seats != 0) {
                const o = s.ops.request(d.job.order) orelse return error.InvalidDispatch;
                travel.carry(s, patient(s, o).?, d.person);
            }
            switch (outcome) {
                .arrived => try arrive(s, a),
                .waiting, .moving => {},
                .blocked => {
                    if (d.seats > 0) return conclude(s, d.job.order, false);
                    retry(s, a);
                },
            }
        },
        else => return error.InvalidDispatch,
    }
}

fn aid(s: *Simulation, o: *Order) void {
    const h = o.work.subject orelse return;
    const reg = &s.population.?.registry;
    const guest = reg.get(h) orelse return;
    for (s.ops.actors.items) |*worker| {
        const d = &worker.duty;
        if (d.post.role != .guard) continue;
        const e = reg.get(d.person).?;
        if (!e.visible or separation(e.x, e.z, guest.x, guest.z) > 3.5) continue;
        o.aided +|= 1;
        if (o.aided % 2 == 0) o.deadline +|= 1;
        break;
    }
}

fn issue(s: *Simulation, req: operations.Dispatch) !void {
    const id = operations.request(s, req) catch |err| switch (err) {
        error.InvalidDispatch, error.PatientUnavailable, error.AlreadyDispatched, error.BuildingInUse, error.DispatchLimit, error.InaccessibleBuilding => return,
        else => return err,
    };
    s.events.emit(.{ .kind = .urgent, .tick = s.time.tick, .subject = req.subject, .value = id, .detail = @tagName(req.task) });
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
        s.events.emit(.{ .kind = .breakdown, .tick = s.time.tick, .value = e.id, .detail = e.definition(data).id });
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
        if (@import("building_site.zig").workAccess(&park.world.get().map, e.definition(s.catalog.?.data()), e.site) >= 0)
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
        if (!@import("vehicle_motion.zig").canPullOut(&s.population.?.registry, d.person)) continue;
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
    for (s.visits.parties.items) |*p| {
        if (p.phase != .walking and p.phase != .choosing and p.phase != .queuing) continue;
        for (p.people()) |member| {
            var risk: f64 = if (member.age == .senior) 2 else 1;
            const row = member.row(&s.visitors);
            if (row[park.guests.ENERGY] < 0.15 or row[park.guests.THIRST] > 0.9) risk *= 2;
            var draw = w.random(member.handle.index, 0x656d657267);
            if (draw.float() < risk / (1200 * day)) {
                try issue(s, .{ .task = .medical, .subject = member.handle });
                break;
            }
        }
    }
    if (now % (15 * HZ) == 0) {
        const herd = s.population.?.herd.kernel;
        for (herd.d_live, 0..) |live, i| {
            if (live == 0) continue;
            const animal = herd.dinoRow(i);
            const sick = @as(u32, @intFromFloat(animal.dflags)) & park.animals.DF.DF_SICK != 0;
            if (!sick or animal.has(park.spatial.DEAD | park.spatial.GONE | park.spatial.CARRIED)) continue;
            const h = s.population.?.registry.handle(.dinosaur, i) orelse continue;
            try issue(s, .{ .task = .care, .subject = h });
        }
    }
}

/// A carcass or dead animal can disappear in the animal step, after
/// dispatch has already run. Never save an order for a recycled slot.
pub fn lostTargets(s: *Simulation) !void {
    var i: usize = 0;
    while (i < s.ops.orders.items.len) {
        const o = &s.ops.orders.items[i];
        if (o.work.task == .care and target(s, o) == null) {
            try conclude(s, o.id, false);
        } else i += 1;
    }
}

pub fn update(s: *Simulation) !void {
    const now = s.time.tick;
    if (now % HZ == 0) try monitor(s);
    var i: usize = 0;
    while (i < s.ops.orders.items.len) {
        const o = &s.ops.orders.items[i];
        if (o.work.task == .medical and !o.helped) aid(s, o);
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
}
