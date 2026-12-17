//! The bus and the staff at its doors share one fixed-step clock. The
//! approach and exit waypoints follow Vehicle._way_round in local metres.
//! The commuter's current position is enough to resume after a save.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const rec = @import("../staff/operation_records.zig");
const Entity = @import("../simulation/entities.zig").Entity;
const clock = @import("../../integration/clock.zig");
const walk = @import("../staff/staff_walk.zig");
const manual = @import("vehicle_manual.zig");
const HZ = clock.HZ;
pub const dwell = 4 * HZ;
pub const swing = (6 * HZ + 9) / 10;
pub const manual_dwell = swing + HZ;
pub const limit = 45 * HZ;
pub const capacity = 22;
pub const last_exit = exitDelay(capacity - 1);

pub fn exitDelay(index: u64) u64 {
    return swing + (index * HZ + 3) / 4;
}

/// OwnerJobs._path_near searches a five-tile square by distance from
/// the bus itself. A staff entrance behind a bollard isn't a guest path.
pub fn nearby(e: *const Entity) i32 {
    const m = &park.world.get().map;
    const at = m.cellOf(e.x, e.z);
    var best: i32 = -1;
    var distance = std.math.inf(f64);
    var x = at.x - 5;
    while (x <= at.x + 5) : (x += 1) {
        var z = at.z - 5;
        while (z <= at.z + 5) : (z += 1) {
            if (!m.isVisitorCell(x, z)) continue;
            const p = m.cellCenter(x, z);
            const gap = (e.x - p.x) * (e.x - p.x) + (e.z - p.z) * (e.z - p.z);
            if (gap >= distance) continue;
            best = @intCast(m.index(x, z));
            distance = gap;
        }
    }
    return best;
}

pub fn holding(s: *const Sim, d: *const rec.Duty) bool {
    if (d.phase != .calling) return false;
    for (s.ops.rides.items) |ride| {
        if (ride.phase == .boarding or ride.phase == .alighting) {
            if (ride.carrier.?.eql(d.person)) return true;
        }
    }
    return false;
}

pub fn openness(s: *const Sim, d: *const rec.Duty) f64 {
    if (d.post.role != .bus or d.phase != .calling or d.until == 0) return 0;
    const now = s.time.tick;
    const owner = manual.active(s, d.person);
    if (owner and !manual.stopped(s)) return 0;
    const opening = if (owner) d.until else d.until -| dwell;
    const remaining = if (owner) (d.until +| manual_dwell) -| now else d.until -| now;
    return @as(f64, @floatFromInt(@min(swing, remaining, now -| opening))) / @as(f64, @floatFromInt(swing));
}

pub const Point = struct { x: f64, z: f64 };
const entrance = Point{ .x = -1.8, .z = 1.63 };
const exit = Point{ .x = -1.9, .z = 2.3 };
const tolerance = 1e-5;

pub const Frame = struct {
    x: f64,
    z: f64,
    sin: f64,
    cos: f64,
    pub fn init(s: *const Sim, d: *const rec.Duty) Frame {
        const bus = s.population.?.registry.read(d.person).?;
        const yaw = if (d.motor.oriented) d.motor.yaw else 0;
        return .{ .x = bus.x, .z = bus.z, .sin = @sin(yaw), .cos = @cos(yaw) };
    }
    pub fn local(frame: Frame, x: f64, z: f64) Point {
        const dx = x - frame.x;
        const dz = z - frame.z;
        return .{ .x = dx * frame.cos - dz * frame.sin, .z = dx * frame.sin + dz * frame.cos };
    }
    fn world(frame: Frame, p: Point) Point {
        return .{ .x = frame.x + p.x * frame.cos + p.z * frame.sin, .z = frame.z - p.x * frame.sin + p.z * frame.cos };
    }
};

fn waypoint(here: Point, target: Point, leaving: bool) Point {
    const outside = if (leaving) target else here;
    if (outside.x <= -1.35) return target;
    const end: f64 = if (outside.z > 0.3) 4.8 else -4.7;
    const wide = @max(1.75, outside.x);
    const left = Point{ .x = entrance.x, .z = end };
    const right = Point{ .x = wide, .z = end };
    if (leaving) {
        if (here.x <= entrance.x + tolerance and @abs(here.z - end) > tolerance) return left;
        if (@abs(here.z - end) <= tolerance and here.x < wide - tolerance) return right;
        return target;
    }
    return if (@abs(here.z) < @abs(end) - tolerance) right else left;
}

fn advance(frame: Frame, e: *Entity, target: Point, leaving: bool) bool {
    const here = frame.local(e.x, e.z);
    const aim = waypoint(here, target, leaving);
    const dest = frame.world(aim);
    const dx = dest.x - e.x;
    const dz = dest.z - e.z;
    const distance = std.math.hypot(dx, dz);
    const stride = 2.2 * clock.TICK;
    const fraction = if (distance > stride) stride / distance else 1;
    const x = e.x + fraction * dx;
    const z = e.z + fraction * dz;
    const m = &park.world.get().map;
    const at = m.cellOf(x, z);
    if (!m.inBounds(at.x, at.z)) return true;
    e.vx = (x - e.x) / clock.TICK;
    e.vz = (z - e.z) / clock.TICK;
    e.x = x;
    e.z = z;
    e.y = m.groundY(x, z);
    return fraction == 1 and aim.x == target.x and aim.z == target.z;
}

pub fn approach(s: *Sim, d: *const rec.Duty, ride: *const rec.Trip) bool {
    const e = s.population.?.registry.get(ride.commuter.?).?;
    if (s.time.tick - ride.from >= limit) return true;
    const done = advance(Frame.init(s, d), e, entrance, false);
    return done and s.time.tick - ride.from >= swing;
}

pub fn leave(s: *Sim, d: *const rec.Duty, ride: *const rec.Trip, platform: i32) bool {
    if (s.time.tick < ride.from) return false;
    if (s.time.tick - ride.from >= limit) return true;
    const e = s.population.?.registry.get(ride.commuter.?).?;
    const frame = Frame.init(s, d);
    const m = &park.world.get().map;
    if (e.vehicle != null) {
        const pos = frame.world(exit);
        const at = m.cellOf(pos.x, pos.z);
        if (!m.inBounds(at.x, at.z)) return true;
        walk.place(e, .{ .x = pos.x, .y = m.groundY(pos.x, pos.z), .z = pos.z });
        e.visible = true;
        e.vehicle = null;
    }
    const to = walk.center(m, platform);
    return advance(frame, e, frame.local(to.x, to.z), true);
}
