//! The owner rides beside the driver. No paying seat or family ticket is
//! consumed. Waiting belongs to the stop and survives a cold route cache.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const owner = @import("../player/owner.zig");
const ride = @import("../player/owner_ride.zig");
const walk = @import("../staff/staff_walk.zig");
const roster = @import("../staff/staff_roster.zig");
const Event = @import("../simulation/events.zig").Event;
const Handle = @import("../simulation/entities.zig").Handle;

pub fn riding(s: *const Sim, h: Handle) bool {
    return s.owner.mode == .ride and @import("vehicle_manual.zig").aboard(s, h);
}

pub fn validStop(s: *const Sim, p: *const owner.State) bool {
    const entry = s.buildings.get(p.lot) orelse return false;
    const data = (s.catalog orelse return false).data();
    if (p.mode != .foot or p.dead or p.swimming or s.isReserve() or entry.broken or
        entry.ready > s.time.tick or entry.definition(data).kind != .bus_stop) return false;
    const width, const depth = entry.size(data);
    const cell = park.world.get().map.cellSize();
    const x = cell * @as(f64, @floatFromInt(entry.site.x));
    const z = cell * @as(f64, @floatFromInt(entry.site.z));
    const dx = p.x - std.math.clamp(p.x, x, x + cell * @as(f64, @floatFromInt(width)));
    const dz = p.z - std.math.clamp(p.z, z, z + cell * @as(f64, @floatFromInt(depth)));
    return std.math.hypot(dx, dz) <= 3.01;
}

fn served(s: *const Sim, lot: u32) bool {
    const stop = s.network.stop(lot) orelse return false;
    const line = s.network.lines[stop.owner];
    return line.buses != 0 and line.stops.len >= 2;
}

fn board(s: *Sim, event: *Event) !void {
    for (s.ops.actors.items) |*a| {
        const d = &a.duty;
        if (d.post.role != .bus or d.phase != .calling or d.stop != s.owner.lot) continue;
        if (@import("../staff/staff_shifts.zig").reliefDue(s, a)) continue;
        const e = s.population.?.registry.read(d.person) orelse continue;
        if (ride.boardable(e)) return ride.enter(s, d.person, true, event);
    }
}

pub fn wait(s: *Sim, lot: u32, event: *Event) !void {
    try roster.ensureRoutes(s);
    if (!served(s, lot)) return error.NoBusService;
    const p = &s.owner;
    p.lot = lot;
    errdefer p.lot = 0;
    if (!validStop(s, p)) return error.MoveCloser;
    try board(s, event);
    if (p.mode == .foot) p.stop();
}

pub fn tick(s: *Sim) !void {
    const p = &s.owner;
    if (p.mode != .foot or p.lot == 0) return;
    if (!validStop(s, p) or !served(s, p.lot)) {
        p.lot = 0;
        return;
    }
    var event = Event{ .tick = s.time.tick, .kind = .owner };
    try board(s, &event);
    if (p.mode == .ride) s.events.emit(event);
}

fn door(s: *const Sim, lot: u32) i32 {
    const entry = s.buildings.get(lot) orelse return -1;
    return if (entry.broken) -1 else @import("../buildings/construction.zig").door(entry, s.catalog.?.data(), s.time.tick);
}

pub fn station(s: *Sim, lot: u32, event: *Event) !void {
    try roster.ensureRoutes(s);
    if (s.ops.station(lot) == null or door(s, lot) < 0) return error.NoTourRoute;
    const a = s.ops.at(lot, 0) orelse return error.VehicleUnavailable;
    const d = &a.duty;
    if (d.post.role != .tour or (d.phase != .idle and d.phase != .boarding)) return error.WaitForTour;
    if (@import("../staff/staff_shifts.zig").reliefDue(s, a)) return error.WaitForTour;
    try ride.enter(s, d.person, true, event);
}

/// Leave at a platform, never in the road or under a parked jeep. If the
/// route broke, return to a walkable point near the last known position.
pub fn alight(s: *Sim, h: Handle, cell: i32) void {
    if (!riding(s, h)) return;
    const p = &s.owner;
    if (cell >= 0) {
        const pt = walk.center(&park.world.get().map, cell);
        owner.place(s, pt.x, pt.z, p.yaw) catch return owner.leaveLot(s);
        return;
    }
    const at = owner.startSpot(p.x, p.z, true) orelse return owner.leaveLot(s);
    owner.place(s, at[0], at[2], p.yaw) catch owner.leaveLot(s);
}

pub fn finishTour(s: *Sim, h: Handle) void {
    if (riding(s, h)) alight(s, h, door(s, s.owner.lot));
}
