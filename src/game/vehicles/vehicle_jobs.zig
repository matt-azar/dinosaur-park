//! The owner and the crew use the same service charges and manifests.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const records = @import("../staff/operation_records.zig");
const Actor = records.Actor;
const walk = @import("../staff/staff_walk.zig");
const manual = @import("vehicle_manual.zig");
const travel = @import("vehicle_travel.zig");

const dispatch = @import("../staff/dispatch.zig");
const air = @import("../staff/dispatch_air.zig");
const medical = @import("../staff/dispatch_medical.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const ranger = @import("../staff/dispatch_ranger.zig");
const Entity = @import("../simulation/entities.zig").Entity;

// A boarder remains the same guest while their whole party rides. Use
// that guest's saved identity, including after a pilot or driver takes over.
fn patient(s: *const Sim, subject: ?records.Handle) []const u8 {
    const h = subject orelse return "the patient";
    const identity = @import("../simulation/people_names.zig").visitor(s, h) orelse return "the patient";
    return identity.first;
}

const Job = struct {
    text: []const u8 = "",
    action: enum { none, disembark, board, finish, complete, help, hand_over, load, unload } = .none,
    order: records.Assignment = .{},
    name: []const u8 = "",
    cost: u32 = 0,
    number: u32 = 0,
    off: u32 = 0,
    on: u32 = 0,
    crossing: bool = false,
    cell: i32 = -1,
    detail: []const u8 = "",
    destination: ?manual.Destination = null,
    pub fn label(job: Job, s: *const Sim, buf: []u8) []const u8 {
        var out = std.Io.Writer.fixed(buf);
        if (job.action != .none) out.writeAll("E  ") catch return job.text;
        out.writeAll(job.text) catch return job.text;
        if (job.order.task == .security) {
            const lot = s.buildings.get(job.order.lot) orelse return job.text;
            var title: [128]u8 = undefined;
            const name = lot.displayName(s.catalog.?.data(), &title) catch lot.definition(s.catalog.?.data()).name;
            out.print(" {s}", .{name}) catch return job.text;
        }
        if (job.name.len != 0) out.print(" {s}", .{job.name}) catch return job.text;
        if (job.detail.len != 0) out.writeAll(job.detail) catch return job.text;
        if (job.number != 0) out.print(" #{d}", .{job.number}) catch return job.text;
        if (job.crossing) {
            out.print("   {d} getting off, {d} getting on", .{ job.off, job.on }) catch return job.text;
        } else if (job.off + job.on != 0) {
            out.print("   {d} off, {d} waiting", .{ job.off, job.on }) catch return job.text;
        }
        if (job.cost != 0) out.print("  (${d})", .{job.cost}) catch return job.text;
        return out.buffered();
    }
    pub fn apply(job: Job, s: *Sim, a: *Actor) !void {
        const d = &a.duty;
        switch (job.action) {
            .none => return error.NoWorkHere,
            .complete => try dispatch.finishHere(s, a, job.order),
            .help => try dispatch.helpHere(s, a, job.order.order),
            .hand_over => try dispatch.conclude(s, d.job.order, true),
            .load => try dispatch.liftHere(s, a, job.order.subject.?),
            .unload => try dispatch.releaseHere(s, a, job.cell),
            .disembark => try @import("bus_service.zig").letOff(s, d, job.cell),
            .board => try travel.takeQueue(s, a),
            .finish => try travel.endTour(s, a, true),
        }
    }
};

pub fn pick(s: *const Sim, a: *const Actor) Job {
    const d = &a.duty;
    const e = s.population.?.registry.read(d.person) orelse return .{};
    const m = &park.world.get().map;
    const stopped = manual.stopped(s);
    switch (d.post.role) {
        .ranger, .medic, .helicopter => {
            const flying = d.post.role == .helicopter;
            const height = e.y - @max(m.waterY(e.x, e.z), m.groundY(e.x, e.z));
            const landed = if (flying) @import("../player/owner_motor.zig").landed(s, e) else stopped;
            if (d.phase == .delivering) {
                const drop = landing(e);
                if (drop == null or (if (flying) height > 14 else !stopped))
                    return .{ .text = if (flying) "Come down low over open ground to set the animal down" else "Stop on open ground to let the animal out" };
                if (d.job.task == .collect) {
                    if (!@import("../wildlife/stock_rescue.zig").validDrop(s, drop.?)) return .{ .text = "Drive into a carnivore exhibit to release the livestock" };
                    return .{ .text = "Let out", .name = if (a.passenger.kind == park.spatial.GOAT) "Goat" else "Feral hog", .action = .unload, .cell = drop.? };
                }
                return .{ .text = "Set down", .name = animalName(s, d.job.subject.?), .action = .unload, .cell = drop.? };
            }
            if (d.seats != 0) {
                const name = patient(s, d.job.subject);
                if (flying) {
                    const size = f(m.n) * m.cellSize();
                    if (@max(-e.x, -e.z, e.x - size, e.z - size) > 40)
                        return .{ .action = .hand_over, .text = "Fly", .name = name, .detail = " on to the mainland hospital" };
                }
                if (air.nearestClinic(s, e)) |id| {
                    const p = air.pad(s, id);
                    const range: f64 = if (flying) 22 else 13.2;
                    if (landed and gap(e, p.x, p.z) < range * range)
                        return .{ .action = .hand_over, .text = "Hand", .name = name, .detail = " over at the clinic" };
                    return .{ .text = name, .detail = if (flying) " is aboard. Land by a First Aid Clinic" else " is aboard. Drive to the clinic" };
                }
                return .{ .text = name, .detail = if (flying) " is aboard. Fly out to sea for the mainland hospital" else " needs a First Aid Clinic" };
            }
            if (d.post.role != .ranger) {
                if (nearCase(s, e, if (flying) 12 else 7)) |o| {
                    const name = patient(s, o.work.subject);
                    if (!landed) return .{ .text = if (flying) "Land beside" else "Stop beside", .name = name };
                    if (flying or medical.critical(s, o)) return .{
                        .action = .help,
                        .text = "Take",
                        .name = name,
                        .detail = if (flying) " aboard" else " aboard for the clinic",
                        .order = o.work,
                    };
                    return .{ .action = .help, .text = "Treat", .name = name, .order = o.work };
                }
                if (!flying) return .{};
            }
            return animalJob(s, e, flying, stopped);
        },
        .maintenance => return repairs(s, e),
        .security => {
            for (s.ops.orders.items) |o| {
                if (o.work.task != .security) continue;
                const lot = s.buildings.get(o.work.lot) orelse continue;
                const p = air.pad(s, lot.id);
                const dims = lot.size(s.catalog.?.data());
                const limit = 14 + @sqrt(f(dims[0]) * f(dims[0]) + f(dims[1]) * f(dims[1]));
                if (gap(e, p.x, p.z) >= limit * limit) return .{
                    .text = "Disturbance at",
                    .destination = manual.Destination.to(e, p.x, p.z, 1),
                    .order = o.work,
                };
                if (!stopped) return .{ .text = "Stop at", .order = o.work };
                return .{ .action = .complete, .text = "Calm the guest in", .order = o.work };
            }
            return .{};
        },
        .bus => {
            const doors = @import("bus_doors.zig");
            if (doors.holding(s, d)) {
                var job = Job{ .text = "Doors open", .crossing = true };
                // Members already waiting outside for their party have
                // finished walking. Commuters move in the registry.
                for ([_]*const @import("bus_cabin.zig").Cabin{ &a.exiting, &a.cabin }) |cabin| {
                    for (cabin.crossing, 0..) |item, seat| {
                        const step = item orelse continue;
                        if (step.at(seat, s.time.tick, 1).done) continue;
                        if (step.exiting) job.off += 1 else job.on += 1;
                    }
                }
                for (s.ops.rides.items) |leg| {
                    if (leg.commuter == null or leg.carrier == null or !leg.carrier.?.eql(d.person)) continue;
                    if (leg.phase == .boarding) job.on += 1;
                    if (leg.phase == .alighting) job.off += 1;
                }
                return job;
            }
            if (d.job.cell >= 0 or doors.openness(s, d) > 0.05) return .{ .text = "Doors closing" };
            if (@import("bus_driver.zig").exchange(s, a)) |call| {
                if (call.off + call.on != 0) return .{
                    .text = if (stopped) "Doors opening" else "Stop for passengers",
                    .off = call.off,
                    .on = call.on,
                };
                if (d.seats == 0) return .{ .text = "No passengers aboard or waiting here" };
                if (!stopped) return .{ .text = "Nobody for this stop" };
                return .{ .text = "Let everyone off here   •   Nobody for this stop", .action = .disembark, .cell = call.stop.walk };
            }
            if (d.seats == 0) return .{};
            const near = doors.nearby(e);
            if (near >= 0 and stopped) return .{ .text = "Let everyone off here", .action = .disembark, .cell = near };
            return .{ .text = "Stop beside a path to let everyone off" };
        },
        .tour => {
            const station = s.ops.station(d.post.lot) orelse return .{ .text = "A continuous safari track is needed" };
            const p = walk.center(m, station.access);
            if ((p.x - e.x) * (p.x - e.x) + (p.z - e.z) * (p.z - e.z) > 81) return .{ .text = "Drive back to the safari station" };
            if (!stopped) return .{ .text = "Stop at the safari station" };
            if (d.seats != 0) return .{ .text = "Let guests off", .action = .finish };
            for (s.visits.parties.items) |*party| {
                if (party.phase == .queuing and party.goal.lot == d.post.lot) return .{ .text = "Take waiting guests aboard", .action = .board };
            }
            return .{ .text = "No guests waiting for a tour" };
        },
        else => return .{},
    }
}

fn f(i: anytype) f64 {
    return @floatFromInt(i);
}
fn gap(e: *const Entity, x: f64, z: f64) f64 {
    return (e.x - x) * (e.x - x) + (e.z - z) * (e.z - z);
}
fn landing(e: *const Entity) ?i32 {
    const m = &park.world.get().map;
    const at = m.cellOf(e.x, e.z);
    var best: ?i32 = null;
    var nearest = std.math.inf(f64);
    var z = at.z - 3;
    while (z <= at.z + 3) : (z += 1) {
        var x = at.x - 3;
        while (x <= at.x + 3) : (x += 1) {
            if (!m.isWalkable(x, z) or m.isWater(x, z)) continue;
            const p = m.cellCenter(x, z);
            const dist = gap(e, p.x, p.z);
            if (dist >= nearest) continue;
            nearest = dist;
            best = @intCast(m.index(x, z));
        }
    }
    return best;
}
fn nearCase(s: *const Sim, e: *const Entity, reach: f64) ?*const records.Order {
    var closest: ?*const records.Order = null;
    var limit = reach * reach;
    for (s.ops.orders.items) |*o| {
        if (o.work.task != .medical) continue;
        const case = s.ops.cases.get(o.id) orelse continue;
        if (case.visit.clinic != 0) continue;
        const guest = s.population.?.registry.read(o.work.subject.?) orelse continue;
        const dist = gap(e, guest.x, guest.z);
        if (!guest.visible or guest.vehicle != null or dist >= limit) continue;
        closest = o;
        limit = dist;
    }
    return closest;
}
fn animalName(s: *const Sim, h: records.Handle) []const u8 {
    const w = &s.population.?.herd.plans[h.index].wild;
    return if (w.name_len != 0) w.label() else s.catalog.?.data().species[w.species].name;
}
fn animalJob(s: *const Sim, e: *const Entity, flying: bool, stopped: bool) Job {
    const pop = &s.population.?;
    const data = s.catalog.?.data();
    var selected = Job{};
    const from = walk.cell(&park.world.get().map, e);
    var nearest = std.math.inf(f64);
    var priority: u8 = 4;
    for (0..pop.registry.slots(.dinosaur)) |i| {
        const h = pop.registry.handle(.dinosaur, i) orelse continue;
        if (!ranger.ready(s, h)) continue;
        const d = pop.herd.kernel.dinoRow(h.index);
        const dist = gap(e, d.x, d.z);
        const asleep = d.state == park.animals.DS.DS_SLEEP;
        const sick = @as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_SICK != 0;
        const care = !flying and sick and ranger.canTreatFrom(s, .{ .dinosaur = h }, from, dist < 100);
        if (!care and dist > @as(f64, if (flying) 32 * 32 else 18 * 18)) continue;
        const spay = !sick and wildlife.canSpay(s, h);
        if (flying and (if (asleep) dist > 49 else e.y - d.y >= 45)) continue;
        // Reachable patients outrank closer healthy herd-mates, and a
        // helicopter above a sleeping animal offers the sling first.
        const urgent = if (flying) asleep else care or (dist < 100 and spay);
        // OwnerJobs._dino_near gave loose animals a full reach of
        // priority. Do not dart the nearer, safely enclosed animal.
        const rank: u8 = (if (urgent) @as(u8, 0) else 2) + @as(u8, @intFromBool(!wildlife.escaped(s, h)));
        if (rank > priority or (rank == priority and dist >= nearest)) continue;
        const entity = pop.registry.read(h).?;
        const cell = walk.cell(&park.world.get().map, entity);
        if (cell < 0) continue;
        var job = Job{ .name = animalName(s, h), .number = entity.number, .order = .{ .cell = cell, .subject = h }, .action = .complete };
        if (!flying and urgent) {
            job.order.task = if (sick) .care else .spay;
            job.text = if (sick) "Treat" else if (d.has(park.spatial.MALE)) "Neuter" else "Spay";
            job.cost = if (sick) data.settings.treat_cost else wildlife.spayCost(s, h);
        } else if (!asleep) {
            job.order.task = .settle;
            job.text = "Sedate";
            job.cost = data.settings.tranq_cost;
        } else if (flying and (e.y - d.y < 7 or e.y - d.y > 16)) {
            job.action = .none;
            job.text = if (e.y - d.y < 7) "Hover higher to lift" else "Hover lower to lift";
        } else if (!flying and (dist >= 49 or !stopped)) {
            job.action = .none;
            job.text = "Stop beside";
        } else {
            job.action = .load;
            job.text = if (flying) "Lift" else "Load";
        }
        selected = job;
        nearest = dist;
        priority = rank;
    }
    // A goat or pig whose treatment the player has asked for.
    if (!flying and priority > 1) for (s.ops.orders.items) |*o| {
        if (o.work.task != .care or o.work.subject != null) continue;
        const a = @import("../dinosaurs/animal_control.zig").stockAt(s, o.work.lot) orelse continue;
        if (!ranger.canTreatFrom(s, .of(o.work), from, gap(e, a.x, a.z) < 100)) continue;
        return .{ .action = .complete, .text = "Treat", .name = if (a.kind == park.spatial.GOAT) "Goat" else "Feral hog", .number = o.work.lot, .cost = data.settings.treat_cost, .order = o.work };
    };
    return selected;
}

fn repairs(s: *const Sim, e: *const Entity) Job {
    const data = s.catalog.?.data();
    const m = &park.world.get().map;
    for (s.buildings.rows.items) |row| {
        if (!row.broken or row.ready > s.time.tick) continue;
        const p = air.pad(s, row.id);
        const dims = row.size(data);
        const radius = f(@max(dims[0], dims[1])) * m.cellSize() * 0.5 + 6;
        if (gap(e, p.x, p.z) >= radius * radius) continue;
        return .{ .text = "Fix", .name = row.definition(data).name, .number = row.id, .cost = data.settings.fix_cost, .action = .complete, .order = .{ .task = .repair, .lot = row.id, .cell = walk.cell(m, e) } };
    }
    // Probe only edges within reach. This also works on a freshly loaded
    // park, before the first automatic maintenance pass builds its cache.
    const fence = @import("../staff/operation_fence.zig");
    const grid = @import("../../world/edit_fence.zig");
    const at = m.cellOf(e.x, e.z);
    const reach: i64 = @intFromFloat(@ceil(8 / m.cellSize()) + 1);
    var selected = Job{};
    var nearest: f64 = 64;
    var z = @max(0, at.z - reach);
    while (z <= @min(m.n, at.z + reach)) : (z += 1) {
        var x = @max(0, at.x - reach);
        while (x <= @min(m.n, at.x + reach)) : (x += 1) {
            for ([_]grid.Axis{ .x, .z }) |axis| {
                const edge = grid.Edge{ .axis = axis, .x = @intCast(x), .z = @intCast(z) };
                const dist = gap(e, (f(x) + if (axis == .x) @as(f64, 0.5) else 0) * m.cellSize(), (f(z) + if (axis == .z) @as(f64, 0.5) else 0) * m.cellSize());
                if (dist >= nearest) continue;
                const id: u32 = @intCast(edge.id());
                if (!fence.needed(s, id)) continue;
                nearest = dist;
                selected = .{ .text = "Mend the fence", .cost = data.settings.repair_cost, .action = .complete, .order = .{ .task = .mend, .lot = id, .cell = fence.cell(id, @intCast(m.n)).? } };
            }
        }
    }
    return selected;
}
