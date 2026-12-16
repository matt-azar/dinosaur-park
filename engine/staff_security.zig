//! Security posts deter theft along the guard round. A scene still needs
//! a guard or cart to make the trip and spend eight seconds at the door.
const std = @import("std");
const park = @import("park");
const Simulation = @import("simulation.zig").Simulation;
const Entry = @import("building_records.zig").Entry;
const Actor = @import("operation_records.zig").Actor;
const people = @import("visitor_people.zig");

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
    const line = @import("economy.zig").Line{ .category = .theft, .amount = threat.amount };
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
