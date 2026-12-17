//! A takeover keeps the same vehicle, post, travel manifests and dispatch
//! reservation. The owner moves its registry body. On release the crew plan
//! a new route from that body, even after the park was saved mid-job.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const records = @import("operation_records.zig");
const Handle = records.Handle;
const Actor = records.Actor;
const walk = @import("staff_walk.zig");
const travel = @import("vehicle_travel.zig");
const bus = @import("bus_service.zig");
const dispatch = @import("dispatch.zig");

pub fn aboard(s: *const Sim, h: Handle) bool {
    return if (s.owner.vehicle) |car| h.eql(car) else false;
}
pub fn active(s: *const Sim, h: Handle) bool {
    return (s.owner.mode == .drive or s.owner.mode == .fly) and aboard(s, h);
}
pub fn canTake(s: *const Sim, h: Handle) bool {
    if (h.kind != .vehicle or s.catalog == null or s.population == null or active(s, h)) return false;
    const a = s.ops.find(h) orelse return false;
    const e = s.population.?.registry.read(h) orelse return false;
    const d = &a.duty;
    if (d.post.role == .helicopter and aboard(s, h) and s.owner.mode == .ride)
        return d.job.order == 0 and d.seats == 0;
    if (d.post.role == .helicopter)
        return d.base >= 0 and a.flight.stage == .docked and @import("vehicle_garage.zig").parkedAtPost(s, h, e);
    // A garage with no road can still present a parked jeep in its bay.
    // An invisible post with no base has no place to put a driver.
    return e.visible or d.base >= 0;
}
pub fn take(s: *Sim, h: Handle) !void {
    if (!canTake(s, h)) return error.VehicleUnavailable;
    const a = s.ops.find(h).?;
    const d = &a.duty;
    const e = s.population.?.registry.get(h).?;
    if (d.post.role == .bus) try bus.close(s, d);
    const yaw = d.motor.yaw;
    a.stop();
    d.motor.yaw = yaw;
    e.visible = true;
    walk.halt(e);
    if (d.post.role == .tour and d.seats != 0) d.phase = .touring;
    if (d.post.role == .bus) d.until = 0;
    if (d.post.role == .helicopter) {
        d.phase = .idle;
        d.until = 0;
        a.flight = .{};
    }
    try s.population.?.traffic(&s.visitors);
}

fn current(s: *Sim, h: Handle) !*Actor {
    if (!active(s, h)) return error.NotDriving;
    // A control can be the first command after a save has loaded. Resolve
    // derived transit lines and station tracks before reading the actor.
    try @import("operations.zig").synchronize(s);
    return s.ops.find(h) orelse error.VehicleUnavailable;
}

pub fn handBack(s: *Sim, h: Handle) !void {
    const a = try current(s, h);
    const d = &a.duty;
    const e = s.population.?.registry.get(h) orelse return error.VehicleUnavailable;
    walk.halt(e);
    d.motor.speed = 0;
    try s.visits.graph.ensure(s.allocator, &park.world.get().map, s.input.graph_version);
    switch (d.post.role) {
        .bus => try @import("bus_driver.zig").rejoin(s, a),
        .tour => try travel.rejoin(s, a),
        else => try dispatch.rejoin(s, a),
    }
    try s.population.?.traffic(&s.visitors);
}

/// Only passengers already attached to this vehicle follow a steering
/// update. The ordinary party and animal controllers keep their ownership.
pub fn follow(s: *Sim, h: Handle) void {
    const a = s.ops.find(h) orelse return;
    const d = &a.duty;
    if (d.phase == .delivering) @import("dispatch_ranger.zig").carry(s, a);
    if (d.seats == 0) return;
    switch (d.post.role) {
        .bus => bus.followBus(s, h),
        .tour => travel.followTour(s, h),
        .medic, .helicopter => {
            const order = s.ops.request(d.job.order) orelse return;
            travel.carry(s, s.visits.party(order.party) orelse return, h);
        },
        else => {},
    }
}

pub fn tick(s: *Sim, a: *Actor) !void {
    if (a.duty.post.role == .bus) try @import("bus_driver.zig").manual(s, a);
    follow(s, a.duty.person);
}

pub fn stopped(s: *const Sim) bool {
    return @abs(s.owner.velocity) < 0.6;
}

pub fn prompt(s: *const Sim, h: Handle, buf: []u8) []const u8 {
    if (!active(s, h)) return "";
    const a = s.ops.find(h) orelse return "";
    const job = @import("vehicle_jobs.zig").pick(s, a);
    if (job.text.len == 0 and a.duty.post.role == .helicopter) {
        if (dispatch.waitingCall(s)) |o| {
            const subject = s.population.?.registry.read(o.work.subject.?) orelse return "";
            const e = s.population.?.registry.read(h).?;
            const bearing = std.math.atan2(e.x - subject.x, subject.z - e.z);
            const sector: usize = @intFromFloat(@mod(@round(bearing * 4 / std.math.pi), 8));
            const names = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
            return std.fmt.bufPrint(buf, "H  Ask the pilot to collect {s} #{d} ({s})", .{ if (o.work.task == .medical) "guest" else "animal", subject.number, names[sector] }) catch "H  Pass the call to the pilot";
        }
    }
    return job.label(buf);
}
pub fn work(s: *Sim, h: Handle) !void {
    const a = try current(s, h);
    const job = @import("vehicle_jobs.zig").pick(s, a);
    try job.apply(s, a);
    try s.population.?.traffic(&s.visitors);
}

/// H lends the pilot the controls for this call only. The owner controller
/// switches to .ride after success and can reclaim the wheel at order 0.
pub fn yieldCall(s: *Sim, h: Handle) !void {
    const a = try current(s, h);
    if (a.duty.post.role != .helicopter) return handBack(s, h);
    if (a.duty.job.order != 0) return handBack(s, h);
    try dispatch.pilot(s, a);
}
