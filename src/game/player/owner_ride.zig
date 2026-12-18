//! The vehicle stays in its regular slot while the player is aboard. A
//! rider uses the spare crew seat. The driver moves there on a takeover.
const std = @import("std");
const park = @import("park");
const owner = @import("owner.zig");
const entities = @import("../simulation/entities.zig");
const pool = @import("../survival/survival_truck.zig");
const manual = @import("../vehicles/vehicle_manual.zig");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Point = @import("../buildings/decks.zig").Point;
const Event = @import("../simulation/events.zig").Event;
const Handle = entities.Handle;
const Role = entities.Role;
const Entity = entities.Entity;
const HZ = @import("../../integration/clock.zig").HZ;
const pi = std.math.pi;
const Text = []const u8;
const motor = @import("owner_motor.zig");
const eq = std.mem.eql;
pub fn label(role: Role) Text {
    return switch (role) {
        .bus => "Shuttle bus",
        .tour => "Safari jeep",
        .helicopter => "Helicopter",
        .medic => "Medical buggy",
        .security => "Security buggy",
        .ranger => "Ranger jeep",
        .old_truck => "Station truck",
        .maintenance => "Maintenance truck",
        else => "Park vehicle",
    };
}
pub fn canRide(role: Role) bool {
    return role == .tour or role == .bus;
}
/// A traffic halt is not a platform. The approach prompt, boarding
/// command and passenger exit all use the same service state.
pub fn boardable(s: *const Sim, h: Handle) bool {
    const e = s.population.?.registry.read(h) orelse return false;
    if (!canRide(e.role) or !e.visible or std.math.hypot(e.vx, e.vz) >= 0.6) return false;
    const a = s.ops.find(h) orelse return false;
    const d = &a.duty;
    return if (e.role == .bus) d.phase == .calling and d.stop != 0 else d.phase == .idle or d.phase == .boarding;
}
pub fn name(s: *const Sim) Text {
    const h = s.owner.vehicle orelse return "";
    const e = s.population.?.registry.read(h) orelse return "";
    return label(e.role);
}
pub const Seat = struct { offset: Point, standing: bool = false };
// Interior measurements come from Seating.plan and RideModels. The
// people vertex shader takes 38 cm off the standing pose when seated.
pub fn driver(role: Role, crew: bool) Seat {
    var p: Point = switch (role) {
        .bus => if (crew) .{ 0.78, 1.33, 1.29 } else .{ 0.53, 1.30, 2.52 },
        .tour => .{ 0.45, 1.22, 0.29 },
        .maintenance => .{ 0.42, 1.30, 0.72 },
        .medic, .security => .{ 0.33, 0.82, -0.15 },
        // The nose slopes below head height by the cockpit camera.
        // Both seat backs sit behind the glass under the cabin roof.
        .helicopter => .{ 0.31, 0.91, 0.22 },
        else => .{ 0.40, 1.12, 0.05 },
    };
    if (crew and role != .bus) p[0] = -p[0];
    p[1] -= 0.49;
    p[2] -= 0.01;
    return .{ .offset = p };
}
pub fn passenger(role: Role, i: usize) ?Seat {
    switch (role) {
        .tour => {
            if (i >= 6) return null;
            return .{ .offset = .{ @as(f64, @floatFromInt(i % 3)) * 0.5 - 0.5, 0.73, if (i < 3) -0.94 else -2.07 } };
        },
        .bus => {
            const across = [_]f64{ -0.76, 0.27, 0.78 };
            if (i < 15) return .{ .offset = .{ across[i % 3], 0.84, 0.4 - @as(f64, @floatFromInt(i / 3)) * 0.88 } };
            if (i == 15) return .{ .offset = .{ 0.27, 0.84, 1.28 } };
            const aisle = [_]f64{ 0.85, -0.03, -0.91, -1.79, -2.67, 0.2 };
            if (i < 22) return .{ .offset = .{ -0.235, 0.95, aisle[i - 16] }, .standing = true };
        },
        else => {},
    }
    return null;
}
pub fn yaw(s: *const Sim, h: Handle, e: *const Entity) f64 {
    if (e.role == .old_truck) return s.survival.outpost.heading;
    // A docked vehicle has a bay heading before its first routed leg.
    if (s.ops.find(h)) |a| {
        if (a.duty.motor.oriented or (e.vx == 0 and e.vz == 0)) return a.duty.motor.yaw;
    }
    return if (e.vx != 0 or e.vz != 0) std.math.atan2(e.vx, e.vz) else 0;
}
fn at(e: *const Entity, heading: f64, off: Point) Point {
    const sn = @sin(heading);
    const cs = @cos(heading);
    return .{ e.x + off[0] * cs + off[2] * sn, e.y + off[1], e.z + off[2] * cs - off[0] * sn };
}
pub const Nearby = struct { h: Handle, role: Role, d: f64 };
pub fn nearby(s: *const Sim) ?Nearby {
    const p = &s.owner;
    if (p.mode != .foot or p.dead or p.swimming or s.isReserve()) return null;
    var hit: ?Nearby = null;
    for (s.ops.actors.items) |*a| {
        const h = a.duty.person;
        if (h.kind != .vehicle or !manual.canTake(s, h)) continue;
        const e = s.population.?.registry.read(h) orelse continue;
        const x = e.x - p.x;
        const z = e.z - p.z;
        if (@abs(e.y - p.y) > 3.5 or @abs(x) > 7 or @abs(z) > 7) continue;
        const angle = yaw(s, h, e);
        const local_x = x * @cos(angle) - z * @sin(angle);
        const local_z = x * @sin(angle) + z * @cos(angle);
        const length: f64 = switch (e.role) {
            .bus => 4,
            .tour => 2.8,
            .helicopter => 3.5,
            else => 2.1,
        };
        const gap = std.math.hypot(@max(0, @abs(local_x) - @max(e.half_width, 1)), @max(0, @abs(local_z) - length));
        if (gap > 2.6 or (gap > 0.9 and x * @sin(p.yaw) + z * @cos(p.yaw) < 0)) continue;
        if (hit == null or hit.?.d > gap) hit = .{ .h = h, .role = e.role, .d = gap };
    }
    return hit;
}
pub fn enter(s: *Sim, h: Handle, ride: bool, event: *Event) !void {
    const p = &s.owner;
    const private = !ride and pool.canEnter(s, h);
    if ((p.mode != .foot and p.mode != .map) or p.dead or (s.isReserve() and !private)) return error.StepOutside;
    if (!private and !manual.canTake(s, h)) return error.VehicleUnavailable;
    const e = s.population.?.registry.get(h) orelse return error.VehicleUnavailable;
    const lot = if (private) pool.garage(s).?.id else (s.ops.find(h) orelse return error.VehicleUnavailable).duty.post.lot;
    if (ride and !boardable(s, h)) return error.WaitForStop;
    const heading = yaw(s, h, e);
    const flying = e.role == .helicopter and s.ops.find(h).?.flight.stage != .docked;
    const speed = if (flying) std.math.hypot(e.vx, e.vz) else e.vx * @sin(heading) + e.vz * @cos(heading);
    if (!ride and !private) try manual.take(s, h);
    p.mode = if (ride) .ride else if (e.role == .helicopter) .fly else .drive;
    s.previous_vehicle = null;
    s.suspension = .{};
    p.vehicle = h;
    p.lot = lot;
    p.entrance_x = p.x;
    p.entrance_z = p.z;
    // An airborne rotor is already at speed.
    p.entered = if (flying) s.time.tick -| motor.spool else s.time.tick;
    p.rotor_wait = if (p.mode == .fly and !flying) motor.spool * motor.substeps else 0;
    p.yaw = heading;
    p.driver_yaw = heading;
    p.pitch = -0.04;
    p.stance = .stand;
    p.falling = 0;
    p.jump = 0;
    p.swimming = false;
    p.under_deck = false;
    p.velocity = speed;
    p.steering = 0;
    p.climb = 0;
    p.stop();
    position(s, e, heading);
    p.sync();
    event.subject = h;
    event.detail = @tagName(p.mode);
}
fn position(s: *Sim, e: *const Entity, heading: f64) void {
    const p = &s.owner;
    const pos = at(e, heading, driver(e.role, p.mode == .ride).offset);
    p.x = pos[0];
    p.y = pos[1];
    p.z = pos[2];
}
// Probe both doors before asking for a nearby tile. A blocked left
// door used to snap the driver back to the middle of the vehicle.
fn exitSpot(e: *const Entity, heading: f64) ?Point {
    const m = &park.world.get().map;
    const from = m.cellOf(e.x, e.z);
    const indoors = m.inBounds(from.x, from.z) and m.isBuilt(from.x, from.z);
    const flags = if (indoors) park.map.BODY_OPEN else park.map.BODY_OPEN | park.map.BODY_WALLS;
    const gap = @max(1.7, e.half_width + 0.95);
    const body = @import("../vehicles/vehicle_motion.zig").body(e.role);
    const walker = park.map.Shape{ .front = 0.2, .back = 0.2, .half = 0.2, .round = 0, .pivot = 0, .most = 0, .angle = 0 };
    for ([_]Point{ .{ -gap, 0, 0 }, .{ gap, 0, 0 }, .{ 0, 0, -body.back - 0.7 }, .{ 0, 0, body.front + 0.7 } }) |offset| {
        const point = at(e, heading, offset);
        const c = m.cellOf(point[0], point[2]);
        if (!m.inBounds(c.x, c.z) or !(m.isVisitorCell(c.x, c.z) or m.isWalkable(c.x, c.z))) continue;
        const pos = owner.startSpot(point[0], point[2], false) orelse continue;
        if (m.bodySweep(e.x, e.z, heading, pos[0], pos[2], heading, &.{walker}, flags) < 1) continue;
        return pos;
    }
    // Parked vehicles can be entirely inside a garage or on a helipad.
    return if (indoors) owner.startSpot(e.x, e.z, true) else null;
}

pub fn leave(s: *Sim) !void {
    return leaveRide(s, false);
}

/// Tab returns to the park view at once. Getting out with F still waits
/// until the vehicle has stopped or landed.
pub fn leaveForMap(s: *Sim) !void {
    return leaveRide(s, true);
}

/// If Tab could not finish a normal exit, still give the aircraft or
/// truck back so the crew can fly or drive it away.
pub fn handBackForMap(s: *Sim) void {
    const p = &s.owner;
    const h = p.vehicle orelse return;
    const e = s.population.?.registry.read(h) orelse return;
    if (e.role == .old_truck) {
        pool.stop(s);
    } else if (p.mode != .ride) manual.handBack(s, h) catch {};
}

fn leaveRide(s: *Sim, force: bool) !void {
    const p = &s.owner;
    const h = p.vehicle orelse return error.NoVehicle;
    const e = s.population.?.registry.read(h) orelse return error.VehicleUnavailable;
    if (!force) {
        if (p.mode == .ride and e.role == .helicopter) return error.PilotBusy;
        if (p.mode == .fly) {
            if (!motor.canLand(s, e)) return error.LandFirst;
        } else if (!manual.stopped(s) or std.math.hypot(e.vx, e.vz) > 0.6) return error.StopFirst;
    }
    if (p.mode == .ride and e.role == .bus) {
        const a = s.ops.find(h) orelse return error.VehicleUnavailable;
        if (a.duty.phase == .calling) {
            try @import("../staff/staff_roster.zig").ensureRoutes(s);
            if (s.network.stop(a.duty.stop)) |stop| return @import("../vehicles/vehicle_passenger.zig").alight(s, h, stop.walk);
        }
    }
    const grounded = p.mode != .fly or motor.canLand(s, e);
    const out = (if (grounded) exitSpot(e, p.driver_yaw) else null) orelse
        owner.startSpot(e.x, e.z, true) orelse
        owner.startSpot(p.x, p.z, true) orelse
        if (force) owner.startSpot(p.entrance_x, p.entrance_z, true) else null;
    const spot = out orelse return error.FindOpenGround;
    if (e.role == .old_truck) {
        pool.stop(s);
    } else if (p.mode != .ride) try manual.handBack(s, h);
    try owner.place(s, spot[0], spot[2], p.yaw);
    p.velocity = 0;
    p.steering = 0;
    p.climb = 0;
}
pub fn use(s: *Sim, drive: bool, event: *Event) !void {
    const p = &s.owner;
    if (p.vehicle) |h| {
        // The guide brings riders back to the station. While a bus is
        // between stops, an incidental use press must not drop a passenger
        // in the road. Switching to the map is a separate action.
        if (p.mode == .ride and !boardable(s, h)) return;
        if (drive and p.mode != .ride) {
            try manual.work(s, h);
            event.detail = "crew";
        } else {
            try leave(s);
            event.detail = "dismount";
        }
    } else {
        const t = nearby(s) orelse return error.NoVehicle;
        try enter(s, t.h, !drive, event);
    }
}
pub fn pilot(s: *Sim, event: *Event) !void {
    const p = &s.owner;
    if (p.mode != .fly) return error.NoVehicle;
    const h = p.vehicle orelse return error.NoVehicle;
    try manual.yieldCall(s, h);
    s.previous_vehicle = null;
    p.mode = .ride;
    p.rotor_wait = 0;
    p.stop();
    p.climb = 0;
    p.steering = 0;
    try follow(s);
    p.sync();
    event.subject = h;
}

pub fn follow(s: *Sim) !void {
    const p = &s.owner;
    const h = p.vehicle orelse return;
    const e = s.population.?.registry.read(h) orelse return owner.leaveLot(s);
    if (p.mode == .ride) {
        const heading = yaw(s, h, e);
        const speed = std.math.hypot(e.vx, e.vz);
        const distance = if (s.ops.find(h)) |a| a.duty.distance else 0;
        s.suspension.settle(e, heading, park.map.wrapPi(heading - p.driver_yaw), speed, speed - p.velocity, distance, motor.substeps);
        p.yaw = @mod(p.yaw + heading - p.driver_yaw, 2 * pi);
        p.driver_yaw = heading;
        p.velocity = speed;
        p.speed = p.velocity;
        if (e.role == .helicopter and manual.canTake(s, h)) {
            try manual.take(s, h);
            p.mode = .fly;
            p.stop();
            p.velocity = 0;
            position(s, e, heading);
            p.sync();
        }
    }
    position(s, e, p.driver_yaw);
}
pub const Pose = struct {
    base: Point,
    yaw: f64,

    // Radians. Positive pitch dips the nose and positive roll lifts
    // the local +X side. The helicopter has no wheel suspension.
    pitch: f64 = 0,
    roll: f64 = 0,

    pub fn point(self: Pose, local: Point) Point {
        // Roll about the nose, then pitch and yaw, as in vehicle_wheels.body.
        const x = local[0] * @cos(self.roll) - local[1] * @sin(self.roll);
        const y = local[0] * @sin(self.roll) + local[1] * @cos(self.roll);
        const z = local[2] * @cos(self.pitch) + y * @sin(self.pitch);
        return self.base + Point{
            x * @cos(self.yaw) + z * @sin(self.yaw),
            y * @cos(self.pitch) - local[2] * @sin(self.pitch),
            z * @cos(self.yaw) - x * @sin(self.yaw),
        };
    }

    pub fn slope(self: Pose, glance: f64) f64 {
        return self.pitch * @cos(glance) - self.roll * @sin(glance);
    }

    fn current(s: *const Sim, e: *const Entity) Pose {
        if (e.role == .helicopter) {
            const heading = s.owner.driver_yaw;
            const forward = e.vx * @sin(heading) + e.vz * @cos(heading);
            return .{ .base = .{ e.x, e.y, e.z }, .yaw = heading, .pitch = forward / 32 * 0.22, .roll = s.owner.steering };
        }
        return .{
            .base = .{ e.x, e.y + s.suspension.rise, e.z },
            .yaw = s.owner.driver_yaw,
            .pitch = s.suspension.pitch.angle,
            .roll = s.suspension.roll.angle,
        };
    }
};

/// Use the same interpolated body for the vehicle, occupants and camera.
pub fn pose(s: *const Sim, e: *const Entity, alpha: f64) Pose {
    var now = Pose.current(s, e);
    const prev = s.previous_vehicle orelse return now;
    now.base = prev.base + (now.base - prev.base) * @as(Point, @splat(alpha));
    now.yaw = prev.yaw + park.map.wrapPi(now.yaw - prev.yaw) * alpha;
    now.pitch = prev.pitch + (now.pitch - prev.pitch) * alpha;
    now.roll = prev.roll + (now.roll - prev.roll) * alpha;
    return now;
}

pub fn advance(s: *Sim, drive_rate: u8) void {
    const p = &s.owner;
    const h = p.vehicle orelse return;
    const e = s.population.?.registry.get(h) orelse return owner.leaveLot(s);
    s.previous_vehicle = Pose.current(s, e);
    if (p.mode != .ride) move(s, h, e, motor.substeps / drive_rate);
}

fn move(s: *Sim, h: Handle, e: *Entity, steps: u8) void {
    const p = &s.owner;
    const a = s.ops.find(h);
    if (a == null and e.role != .old_truck) return owner.leaveLot(s);
    const old = p.driver_yaw;
    const i = if (p.input.ticks == 0) owner.Input{} else p.input;
    const duration = motor.dt * @as(f64, @floatFromInt(steps));
    var distance: f64 = 0;
    if (p.mode == .fly) {
        for (0..steps) |_| {
            const x = e.x;
            const y = e.y;
            const z = e.z;
            motor.fly(s, e, i);
            const flat = std.math.hypot(e.x - x, e.z - z);
            distance += flat;
            p.flown += std.math.hypot(flat, e.y - y);
        }
    } else {
        s.gates.driving(s, e, p.driver_yaw, if (p.velocity != 0) p.velocity else i.forward);
        for (0..steps) |_| {
            const x = e.x;
            const z = e.z;
            const heading = p.driver_yaw;
            const speed = p.velocity;
            motor.drive(s, e, i);
            distance += std.math.hypot(e.x - x, e.z - z);
            s.suspension.settle(e, p.driver_yaw, park.map.wrapPi(p.driver_yaw - heading), p.velocity, p.velocity - speed, p.travelled + distance, 1);
        }
        p.travelled += distance;
    }
    p.speed = distance / duration;
    p.yaw = @mod(p.yaw + (p.driver_yaw - old), 2 * pi);
    if (a) |actor| {
        actor.duty.distance += distance;
        actor.duty.motor.oriented = true;
        actor.duty.motor.yaw = p.driver_yaw;
        manual.follow(s, h);
    } else s.survival.outpost.heading = p.driver_yaw;
    position(s, e, p.driver_yaw);
}

/// A paused park has no ticks. Arm only on deliberate controls, then coast
/// and brake normally without running jobs, visitors or the economy.
pub const PausedDrive = struct {
    phase: u64 = 0,
    armed: ?Handle = null,

    pub fn update(self: *PausedDrive, s: *Sim, elapsed: u64, controls: bool) !void {
        const p = &s.owner;
        if (!controls or !s.time.paused or (p.mode != .drive and p.mode != .fly) or p.dead or
            s.story.talk != null or s.scenario.locked() or p.vehicle == null)
        {
            self.* = .{};
            return;
        }
        const h = p.vehicle.?;
        if (self.armed == null or !self.armed.?.eql(h)) {
            if (p.input.ticks == 0 or (p.input.forward == 0 and p.input.side == 0 and (p.mode != .fly or p.input.lift == 0))) return;
            self.* = .{ .armed = h };
        }
        self.phase += @as(u64, @min(elapsed, std.time.ns_per_s / 10)) * HZ * motor.substeps;
        const due: u8 = @intCast(self.phase / std.time.ns_per_s);
        self.phase %= std.time.ns_per_s;
        if (due == 0) return;
        const e = s.population.?.registry.get(h) orelse return owner.leaveLot(s);
        if (e.role == .bus and p.input.forward != 0) {
            if (s.ops.find(h)) |a| try @import("../vehicles/bus_service.zig").close(s, &a.duty);
        }
        move(s, h, e, due);
        p.sync();
        s.previous_vehicle = null;
        try s.population.?.traffic(&s.visitors);
    }
};
