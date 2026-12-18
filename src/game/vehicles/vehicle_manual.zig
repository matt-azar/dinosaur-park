//! A takeover keeps the same vehicle, post, travel manifests and dispatch
//! reservation. The owner moves its registry body. On release the crew plan
//! a new route from that body, even after the park was saved mid-job.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const records = @import("../staff/operation_records.zig");
const Handle = records.Handle;
const Actor = records.Actor;
const walk = @import("../staff/staff_walk.zig");
const travel = @import("vehicle_travel.zig");
const bus = @import("bus_service.zig");
const dispatch = @import("../staff/dispatch.zig");

pub fn aboard(s: *const Sim, h: Handle) bool {
    return if (s.owner.vehicle) |car| h.eql(car) else false;
}
pub fn active(s: *const Sim, h: Handle) bool {
    return (s.owner.mode == .drive or s.owner.mode == .fly) and aboard(s, h);
}
pub fn canTake(s: *const Sim, h: Handle) bool {
    if (h.kind != .vehicle or s.catalog == null or s.population == null or active(s, h)) return false;
    const a = s.ops.find(h) orelse return false;
    if (a.crew.onFoot()) return false;
    const e = s.population.?.registry.read(h) orelse return false;
    const d = &a.duty;
    if (d.post.role == .helicopter and aboard(s, h) and s.owner.mode == .ride)
        return d.job.order == 0 and d.seats == 0;
    if (d.post.role == .helicopter) {
        if (a.flight.stage != .docked) return s.owner.mode == .map and e.visible;
        return d.base >= 0 and @import("vehicle_garage.zig").parkedAtPost(s, h, e);
    }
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
    const yaw = @import("../player/owner_ride.zig").yaw(s, h, e);
    a.stop();
    a.crew = .{};
    d.motor.yaw = yaw;
    d.motor.oriented = true;
    e.visible = true;
    if (d.post.role != .helicopter) walk.halt(e);
    if (d.post.role == .tour and d.seats != 0) d.phase = .touring;
    if (d.post.role == .bus) d.until = 0;
    // Keep a live pickup, patient or sling attached. The manual controller
    // suspends automatic flight decisions until the pilot gets control back.
    if (d.post.role == .helicopter and d.job.order == 0) {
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
    try @import("../staff/operations.zig").synchronize(s);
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

/// Called by the steering update before the last tick of input expires.
/// A stopped driver still asking to move needs room beyond the bumper.
/// While braking, clear the actual direction of motion until it stops.
pub fn follow(s: *Sim, h: Handle) void {
    const a = s.ops.find(h) orelse return;
    const p = &s.owner;
    if (p.mode == .drive and aboard(s, h) and !s.time.paused) {
        const throttle = if (p.input.ticks > 0) p.input.forward else 0;
        if (p.velocity != 0 or throttle != 0) {
            const yaw = if (p.velocity == 0 and throttle < 0) p.driver_yaw + std.math.pi else p.driver_yaw;
            travel.requestRoom(s, s.population.?.registry.read(h) orelse return, yaw, p.velocity);
        }
    }
    followPassengers(s, a);
}

/// Only passengers already attached to this vehicle follow a steering
/// update. The ordinary party and animal controllers keep their ownership.
fn followPassengers(s: *Sim, a: *Actor) void {
    const d = &a.duty;
    const h = d.person;
    if (d.phase == .delivering) @import("../staff/dispatch_ranger.zig").carry(s, a);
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
    followPassengers(s, a);
}

pub fn stopped(s: *const Sim) bool {
    return @abs(s.owner.velocity) < 0.6;
}

fn compass(dx: f64, dz: f64) []const u8 {
    const bearing = std.math.atan2(-dx, dz);
    const sector: usize = @intFromFloat(@mod(@round(bearing * 4 / std.math.pi), 8));
    const names = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    return names[sector];
}

pub const Requests = struct {
    aboard: u16 = 0,
    staff: u16 = 0,
    stop: u32 = 0,
    people: u16 = 0,
    meters: f64 = 0,
    direction: []const u8 = "",
};

/// Like OwnerJobs._bound, group passengers by the next requested
/// platform. A transfer is more useful to the driver than the final stop.
pub fn requests(s: *const Sim, h: Handle) Requests {
    var result = Requests{};
    const e = s.population.?.registry.read(h) orelse return result;
    for (s.ops.rides.items) |ride| {
        if (ride.phase != .aboard or !ride.carrier.?.eql(h)) continue;
        const count = bus.groupSize(s, ride);
        result.aboard += count;
        if (ride.commuter != null) result.staff += count;
        if (ride.alight == result.stop) {
            result.people += count;
            continue;
        }
        const target = s.network.stop(ride.alight) orelse continue;
        const p = walk.center(&park.world.get().map, target.road);
        const dx = p.x - e.x;
        const dz = p.z - e.z;
        const distance = std.math.hypot(dx, dz);
        if (result.stop != 0 and distance >= result.meters) continue;
        result.stop = target.id;
        result.people = count;
        result.meters = distance;
        result.direction = compass(dx, dz);
    }
    return result;
}

pub const Destination = struct {
    meters: f64,
    direction: []const u8,
    step: u16,
    pub fn to(e: *const @import("../simulation/entities.zig").Entity, x: f64, z: f64, step: u16) Destination {
        return .{ .meters = std.math.hypot(x - e.x, z - e.z), .direction = compass(x - e.x, z - e.z), .step = step };
    }
};

pub const Notice = struct {
    text: []const u8 = "",
    destination: ?Destination = null,
};

pub fn notice(s: *const Sim, h: Handle, buf: []u8) Notice {
    if (!active(s, h)) return .{};
    const a = s.ops.find(h) orelse return .{};
    const job = @import("vehicle_jobs.zig").pick(s, a);
    if (job.text.len == 0 and a.duty.post.role == .helicopter) {
        if (a.duty.job.order != 0) return .{ .text = "H  Return this call to the pilot" };
        if (dispatch.waitingCall(s)) |o| {
            const id = o.work.subject.?;
            const subject = s.population.?.registry.read(id) orelse return .{};
            const e = s.population.?.registry.read(h).?;
            const destination = Destination.to(e, subject.x, subject.z, 10);
            const label = if (@import("../simulation/people_names.zig").visitor(s, id)) |name|
                std.fmt.bufPrint(buf, "H  Ask the pilot to collect {s} {s}", .{ name.first, name.last })
            else
                std.fmt.bufPrint(buf, "H  Ask the pilot to collect {s} #{d}", .{ if (o.work.task == .medical) "guest" else "animal", subject.number });
            return .{ .text = label catch "H  Pass the call to the pilot", .destination = destination };
        }
    }
    return .{ .text = job.label(s, buf), .destination = job.destination };
}

pub fn prompt(s: *const Sim, h: Handle, buf: []u8) []const u8 {
    return notice(s, h, buf).text;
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
