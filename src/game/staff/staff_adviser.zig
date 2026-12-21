//! ParkManager's rounds. The office and fossil lab keep their permanent
//! posts. A walk follows the highest-priority advice with a nearby path,
//! then the adviser looks around, goes home and works at the desk again.
const std = @import("std");
const park = @import("park");
const tips = @import("../advisers/advisers.zig");
const rec = @import("operation_records.zig");
const entities = @import("../simulation/entities.zig");
const walk = @import("staff_walk.zig");
const clock = @import("../../integration/clock.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const HZ = clock.HZ;
const desk = 25 * HZ;
const look = 8 * HZ;
const radius = 60;
const speed = 1.6;

pub fn role(id: entities.Role) ?tips.Role {
    return switch (id) {
        .manager => .dave,
        .paleontologist => .paula,
        else => null,
    };
}
pub fn start(d: *rec.Duty, now: u64) void {
    var rng = park.world.get().random(d.key(), 0x6465736b);
    d.until = now + rng.below(6 * HZ);
}

pub fn line(d: *const rec.Duty) []const u8 {
    const paula = d.post.role == .paleontologist;
    return switch (d.phase) {
        .idle => if (paula) "paula_desk" else "dave_desk",
        .returning => if (paula) "paula_back" else "dave_back",
        .outbound => if (d.job.task == .patrol) (if (paula) "paula_walk" else "dave_walk") else if (paula) "paula_out" else "dave_out",
        .working => if (paula) "paula_out" else "dave_out",
        else => if (paula) "paula_talk" else "dave_talk",
    };
}

pub fn status(d: *const rec.Duty) []const u8 {
    return switch (d.phase) {
        .idle => if (d.post.role == .paleontologist) "In the lab, going over the fossils" else "At the desk, going over the figures",
        .outbound => if (d.job.task == .patrol) "Walking around the park" else "Going to check a report",
        .working => if (d.job.task == .patrol) "Checking on the guests" else "Checking a report",
        .returning => if (d.blocked_since == 0) "Heading back to the office" else "Waiting for a path back",
        else => "At work",
    };
}

pub fn valid(a: *const rec.Actor) bool {
    const d = &a.duty;
    if (d.job.order != 0 or d.seats != 0 or d.job.lot != 0 or d.job.subject != null or d.change != null) return false;
    const out = d.job.task == .inspect or d.job.task == .patrol;
    return switch (d.phase) {
        .idle => d.job.task == .patrol and d.job.cell == -1 and a.path.done(),
        .outbound => out and d.job.cell >= 0 and !a.path.done(),
        .working => out and d.job.cell >= 0 and a.path.done(),
        .returning => d.job.task == .patrol and (if (d.blocked_since != 0) a.path.done() else d.job.cell >= 0 and !a.path.done()),
        else => false,
    };
}

fn within(m: *const park.map.Map, at: i32, x: i32, z: i32, reach: i32) bool {
    const dx = @mod(at, m.n) - x;
    const dz = @divTrunc(at, m.n) - z;
    return dx * dx + dz * dz < reach * reach;
}

fn destination(s: *Simulation, d: *const rec.Duty) ?rec.Assignment {
    const m = &park.world.get().map;
    const home = s.buildings.get(d.post.lot) orelse return null;
    const x: i32 = home.site.x;
    const z: i32 = home.site.z;
    const list = tips.listFor(s, role(d.post.role).?, .rounds);
    const graph = &s.visits.graph;
    graph.search(d.base, .staff);
    for (list.items()) |*card| {
        const pos = card.target.position(s) orelse continue;
        const c = m.cellOf(pos[0], pos[1]);
        if (!m.inBounds(c.x, c.z)) continue;
        const at = graph.nearest(@intCast(m.index(c.x, c.z)), 10) orelse continue;
        if (at != d.base and within(m, at, x, z, radius)) return .{ .task = .inspect, .cell = at };
    }
    // Sample only reachable paths inside the half-radius. In a big
    // park, eight random points from the whole island often miss them.
    const r = radius / 2;
    var rng = park.world.get().random(d.key(), 0x726f756e6473);
    var chosen: ?rec.Assignment = null;
    var count: u32 = 0;
    var row = @max(0, z - r);
    while (row <= @min(m.n - 1, z + r)) : (row += 1) {
        var col = @max(0, x - r);
        while (col <= @min(m.n - 1, x + r)) : (col += 1) {
            const at: i32 = @intCast(m.index(col, row));
            if (at == d.base or !within(m, at, x, z, r) or graph.distance(at) == null) continue;
            count += 1;
            if (rng.below(count) == 0) chosen = .{ .cell = at };
        }
    }
    return chosen;
}

fn atDesk(a: *rec.Actor, e: *entities.Entity, until: u64) void {
    a.stop();
    const d = &a.duty;
    d.job = .{};
    d.phase = .idle;
    d.until = until;
    e.visible = d.base >= 0;
    if (e.visible) walk.place(e, walk.center(&park.world.get().map, d.base)) else walk.halt(e);
}

fn blocked(a: *rec.Actor, e: *entities.Entity, now: u64) void {
    a.path.finish();
    const d = &a.duty;
    d.phase = .returning;
    d.job = .{ .cell = d.base };
    d.blocked_since = now;
    walk.halt(e);
}

fn route(s: *Simulation, a: *rec.Actor, e: *entities.Entity, to: i32) !bool {
    const m = &park.world.get().map;
    const at = walk.cell(m, e);
    const graph = &s.visits.graph;
    var origin = at;
    if (!graph.accepts(at, .staff)) {
        // If the paving underfoot just disappeared, allow one safe
        // step back onto the path, never a jump over a fence.
        origin = walk.access(m, at, 1);
        if (origin < 0 or m.fenceBetween(@mod(at, m.n), @divTrunc(at, m.n), @mod(origin, m.n), @divTrunc(origin, m.n)) != 0) return false;
    }
    if (!try a.path.plan(s.allocator, graph, origin, to)) return false;
    if (origin != at) try a.path.cells.insert(s.allocator, 0, origin);
    a.duty.blocked_since = 0;
    return true;
}

fn comeBack(s: *Simulation, a: *rec.Actor, e: *entities.Entity) !void {
    const d = &a.duty;
    if (!try route(s, a, e, d.base)) return blocked(a, e, s.time.tick);
    if (a.path.done()) return atDesk(a, e, s.time.tick + desk);
    d.phase = .returning;
    d.job = .{ .cell = d.base };
}

pub fn tick(s: *Simulation, a: *rec.Actor, e: *entities.Entity) !void {
    const d = &a.duty;
    const now = s.time.tick;
    const changed = d.version != s.input.graph_version;
    d.version = s.input.graph_version;
    if (d.base < 0) {
        // A disconnected office must not teleport someone back inside.
        if (d.phase == .idle) return atDesk(a, e, now);
        if (d.blocked_since == 0) blocked(a, e, now);
        return;
    }
    if (!e.visible) atDesk(a, e, d.until);
    switch (d.phase) {
        .idle => {
            if (now < d.until) return;
            d.until = now + desk;
            const next = destination(s, d) orelse return;
            try a.path.set(s.allocator, s.visits.graph.path(next.cell) orelse return);
            d.job = next;
            d.phase = .outbound;
        },
        .working => {
            d.motor.yaw = park.map.wrapPi(d.motor.yaw + 0.4 * clock.TICK);
            if (now < d.until) return;
            d.finished +|= 1;
            return comeBack(s, a, e);
        },
        .outbound => if (changed and !try route(s, a, e, d.job.cell)) return comeBack(s, a, e),
        .returning => {
            if (changed) return comeBack(s, a, e);
            if (d.blocked_since != 0) return;
        },
        else => return error.InvalidStaffTask,
    }
    const x = e.x;
    const z = e.z;
    const done = a.path.advance(&park.world.get().map, e, speed);
    d.distance += std.math.hypot(e.x - x, e.z - z);
    d.motor.oriented = true;
    if (e.vx != 0 or e.vz != 0) d.motor.yaw = std.math.atan2(e.vx, e.vz);
    if (!done) return;
    if (d.phase == .returning) return atDesk(a, e, now + desk);
    a.path.finish();
    walk.halt(e);
    d.phase = .working;
    d.until = now + look;
}
