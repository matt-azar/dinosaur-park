//! Security posts deter theft along the guard round. A scene still needs
//! a guard or cart to make the trip and spend eight seconds at the door.
const std = @import("std");
const park = @import("park");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Entry = @import("../buildings/building_records.zig").Entry;
const Actor = @import("operation_records.zig").Actor;
const people = @import("../visitors/visitor_people.zig");

pub fn scenes(id: []const u8) bool {
    return std.mem.eql(u8, id, "restaurant") or std.mem.eql(u8, id, "resort");
}

pub fn covers(post: Entry, lot: Entry, cells: u32) bool {
    const dx = @as(i32, post.site.x) - lot.site.x;
    const dz = @as(i32, post.site.z) - lot.site.z;
    return dx * dx + dz * dz <= cells * cells;
}

fn nearest(s: *const Simulation, lot: Entry) ?*Actor {
    var best: ?*Actor = null;
    var distance: i32 = 70 * 70;
    for (s.ops.actors.items) |*a| {
        const p = a.duty.post;
        if (p.role != .guard or p.slot != 0) continue;
        const post = s.buildings.get(p.lot) orelse continue;
        const dx = @as(i32, post.site.x) - lot.site.x;
        const dz = @as(i32, post.site.z) - lot.site.z;
        const d = dx * dx + dz * dz;
        if (d > distance) continue;
        distance = d;
        best = a;
    }
    return best;
}

const Risk = struct { amount: u32, days: f64 };
pub fn risk(id: []const u8) ?Risk {
    if (std.mem.eql(u8, id, "souvenir_shop")) return .{ .amount = 1000, .days = 5 };
    if (std.mem.eql(u8, id, "fossil_museum")) return .{ .amount = 5000, .days = 10 };
    return null;
}

pub fn theft(s: *Simulation, lot: Entry) !void {
    const id = lot.definition(s.catalog.?.data()).id;
    const threat = risk(id) orelse return error.InvalidDispatch;
    const state = &s.ops.services;
    if (nearest(s, lot)) |a| {
        const row = try state.record(s.allocator, a.duty.post.lot);
        row.kept += 1;
        state.totals.prevented += 1;
        s.events.emit(.{ .kind = .theft_prevented, .tick = s.time.tick, .value = lot.id, .subject = a.duty.person, .detail = id });
        return;
    }
    const bill = &s.economy.?;
    const line = @import("../economy/economy.zig").Line{ .category = .theft, .amount = threat.amount };
    try bill.check(line);
    bill.record(line, &s.events, s.time.tick, 0);
    state.totals.thefts += 1;
    state.totals.losses += threat.amount;
    s.events.emit(.{ .kind = .theft, .tick = s.time.tick, .value = lot.id, .detail = id });
}

// A guest who saw the unanswered scene remembers it after walking away.
pub fn witnesses(s: *Simulation, lot: Entry) void {
    const size = lot.size(s.catalog.?.data());
    const cell = park.world.get().map.cellSize();
    const x = @as(f64, @floatFromInt(2 * lot.site.x + size[0])) * cell / 2;
    const z = @as(f64, @floatFromInt(2 * lot.site.z + size[1])) * cell / 2;
    const reg = &s.population.?.registry;
    for (s.visits.parties.items) |*p| {
        for (p.people()) |member| {
            const e = reg.get(member.handle) orelse continue;
            if (!e.visible) continue;
            const dx = x - e.x;
            const dz = z - e.z;
            if (dx * dx + dz * dz < 24 * 24) people.incident(s, member.handle, .rowdy);
        }
    }
}

// A guard en route holds the scene for the foot patrol. A medical call
// can have a foot responder and a rescue vehicle simultaneously.
pub fn responder(s: *const Simulation, lot: u32) ?*Actor {
    for (s.ops.actors.items) |*worker| {
        const d = &worker.duty;
        if (d.post.role == .guard and d.job.task == .assist and d.job.lot == lot) return worker;
    }
    return null;
}

const rec = @import("operation_records.zig");
const walk = @import("staff_walk.zig");
const Point = struct { x: f64, z: f64 };

// Staff.threat_for is broader than a guest's personal fright check.
// A loose high-security herbivore also needs an escort. The giant has
// no herd slot and counts only during its active story appearance.
fn hazard(s: *const Simulation, post: park.map.Point) ?Point {
    const pop = &s.population.?;
    const herd = &pop.herd;
    const range = 70 * park.world.get().map.cellSize() + 60;
    var best = range * range;
    var chosen: ?Point = null;
    for (herd.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = herd.kernel.dinoRow(i);
        if (d.state == park.animals.DS.DS_SLEEP) continue;
        const species = herd.plans[i].wild.species;
        if (!d.has(park.spatial.CARNIVORE) and
            (species >= herd.ecology.species.len or herd.ecology.species[species].security == 0)) continue;
        const dx = d.x - post.x;
        const dz = d.z - post.z;
        const gap = dx * dx + dz * dz;
        if (gap >= best) continue;
        const h = pop.registry.handle(.dinosaur, i) orelse continue;
        if (!@import("../wildlife/wildlife.zig").escaped(s, h)) continue;
        best = gap;
        chosen = .{ .x = d.x, .z = d.z };
    }
    const giant = &s.story.moby;
    if (giant.scares(giant.x, giant.z)) {
        const dx = giant.x - post.x;
        const dz = giant.z - post.z;
        if (dx * dx + dz * dz < best) return .{ .x = giant.x, .z = giant.z };
    }
    return chosen;
}

pub fn close(s: *const Simulation, d: *const rec.Duty, job: rec.Assignment, radius: f64) bool {
    const reg = &s.population.?.registry;
    const a = reg.read(d.person) orelse return false;
    const b = reg.read(job.subject orelse return false) orelse return false;
    if (!b.visible or b.vehicle != null) return false;
    const crew = (s.ops.find(d.person) orelse return false).crew;
    const dx = (if (crew.onFoot()) crew.x else a.x) - b.x;
    const dz = (if (crew.onFoot()) crew.z else a.z) - b.z;
    return dx * dx + dz * dz <= radius * radius;
}

// Guard._nearest_guest and SecurityCart._work. Send the patrol to guests
// at risk. Keep the actual animal reservation available to the rangers.
pub fn ward(s: *Simulation, d: *const rec.Duty) ?rec.Assignment {
    if (d.base < 0 or s.visits.parties.items.len == 0) return null;
    const m = &park.world.get().map;
    const post = walk.center(m, d.base);
    const reg = &s.population.?.registry;
    const threat = hazard(s, post) orelse return null;
    var best: ?rec.Assignment = null;
    var nearest_guest: f64 = 60 * 60;
    for (s.visits.parties.items) |*p| {
        guests: for (p.people()) |member| {
            const guest = reg.get(member.handle) orelse continue;
            if (!guest.visible or guest.vehicle != null) continue;
            const dx = guest.x - threat.x;
            const dz = guest.z - threat.z;
            const distance = dx * dx + dz * dz;
            if (distance >= nearest_guest) continue;
            const cell = walk.cell(m, guest);
            if (cell < 0) continue;
            if (d.post.role == .guard) {
                const r = 70 * m.cellSize();
                const x = guest.x - post.x;
                const z = guest.z - post.z;
                if (x * x + z * z > r * r or s.visits.graph.distance(cell) == null) continue;
                for (s.ops.actors.items) |*other| {
                    if (other.duty.post.role != .guard or other.duty.person.eql(d.person)) continue;
                    const job = other.duty.job;
                    if ((job.task == .shield or job.task == .assist) and job.subject != null and job.subject.?.eql(member.handle)) continue :guests;
                }
            }
            nearest_guest = distance;
            best = .{ .task = .shield, .cell = cell, .subject = member.handle };
        }
    }
    return best;
}
