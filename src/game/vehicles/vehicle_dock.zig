//! Last few meters of a garage trip. Back out straight. On return,
//! try the four tangent paths between the current and required headings,
//! with the option of backing up first. The path survives a save, while
//! every move is still swept against the current buildings and fences.
const std = @import("std");
const park = @import("park");
const garage = @import("vehicle_garage.zig");
const motion = @import("vehicle_motion.zig");
const entities = @import("../simulation/entities.zig");
const records = @import("../staff/operation_records.zig");
const walk = @import("../staff/staff_walk.zig");
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Actor = records.Actor;
const Entity = entities.Entity;
const Bay = garage.Bay;
const Shape = park.map.Shape;
const Map = park.map.Map;
const pi: f64 = std.math.pi;

const Pose = struct {
    x: f64 = 0,
    z: f64 = 0,
    yaw: f64 = 0,

    fn at(p: park.map.Point, heading: f64) Pose {
        return .{ .x = p.x, .z = p.z, .yaw = heading };
    }

    fn gap(p: Pose, q: Pose) f64 {
        const dx = p.x - q.x;
        const dz = p.z - q.z;
        return @sqrt(dx * dx + dz * dz);
    }

    // Signed distance (negative for backing) and signed curvature.
    fn move(p: Pose, distance: f64, k: f64) Pose {
        if (k == 0) return .{ .x = p.x + distance * @sin(p.yaw), .z = p.z + distance * @cos(p.yaw), .yaw = p.yaw };
        const yaw = park.map.wrapPi(p.yaw + distance * k);
        return .{ .x = p.x + (@cos(p.yaw) - @cos(yaw)) / k, .z = p.z + (@sin(yaw) - @sin(p.yaw)) / k, .yaw = yaw };
    }

    fn center(p: Pose, radius: f64) Pose {
        return .{ .x = p.x + radius * @cos(p.yaw), .z = p.z - radius * @sin(p.yaw) };
    }

    fn clear(p: Pose, q: Pose, m: *const Map, shape: Shape, bay: Bay, doorway: bool) bool {
        const c = m.cellOf(q.x, q.z);
        if (!m.isDrivable(c.x, c.z) and !(doorway and bay.footprint.contains(c.x, c.z))) return false;
        const mode = if (doorway) bay.mode else park.map.BODY_OPEN | park.map.BODY_WALLS;
        return m.bodySweep(p.x, p.z, p.yaw, q.x, q.z, q.yaw, &.{shape}, mode) >= 1;
    }
};

const Piece = struct { meters: f64 = 0, curve: f64 = 0 };
const Stage = enum { none, reversing, docking };
pub const Drive = struct {
    stage: Stage = .none,
    origin: Pose = .{},
    pieces: [5]Piece = @splat(.{}),
    // In a cramped yard only, line up at a crawl before the straight leg.
    alignment: ?Pose = null,
    through: f64 = 0,

    fn length(self: *const Drive) f64 {
        var n: f64 = 0;
        for (self.pieces) |p| n += @abs(p.meters);
        return n;
    }

    fn next(self: *const Drive, at: f64) Pose {
        var p = self.origin;
        var left = at;
        for (self.pieces, 0..) |leg, i| {
            const span = @abs(leg.meters);
            if (span == 0) continue;
            const step = @min(left, span);
            if (i == 0 and self.alignment != null) {
                const goal = self.alignment.?;
                const t = step / span;
                p.x += (goal.x - p.x) * t;
                p.z += (goal.z - p.z) * t;
                p.yaw = park.map.wrapPi(p.yaw + park.map.wrapPi(goal.yaw - p.yaw) * t);
            } else p = p.move(if (leg.meters < 0) -step else step, leg.curve);
            if (left <= span) break;
            left -= span;
        }
        return p;
    }

    fn clear(self: *const Drive, m: *const Map, shape: Shape, bay: Bay) bool {
        var p = self.origin;
        const total = self.length();
        const entry = total - self.pieces[4].meters;
        var at: f64 = 0;
        while (at < total) {
            at = @min(total, at + 0.4);
            const q = self.next(at);
            if (!p.clear(q, m, shape, bay, at > entry)) return false;
            p = q;
        }
        return true;
    }

    pub fn valid(self: *const Drive, a: *const Actor, e: *const Entity) bool {
        if (self.stage == .none) return std.meta.eql(self.*, Drive{});
        if (e.role != .maintenance and e.role != .ranger) return false;
        if (self.stage == .reversing and a.duty.phase != .outbound) return false;
        if (self.stage == .docking and (a.duty.phase != .returning or a.duty.job.order != 0)) return false;
        for (self.pieces) |leg| if (@abs(leg.meters) > 512 or @abs(leg.curve) > 1) return false;
        if (self.through < 0 or self.through >= self.length() or @abs(self.origin.yaw) > pi + 1e-6) return false;
        const p = self.next(self.through);
        return @abs(e.x - p.x) < 1e-5 and @abs(e.z - p.z) < 1e-5 and @abs(park.map.wrapPi(a.duty.motor.yaw - p.yaw)) < 1e-5;
    }
};

fn arc(from: f64, to: f64, sign: f64, radius: f64) Piece {
    const yaw = park.map.wrapPi(to - from);
    const theta = if (@abs(yaw) < 1e-8) 0 else @mod(sign * yaw, 2 * pi);
    return .{ .meters = theta * radius, .curve = sign / radius };
}

// The signed distance of the two circle centers from their common
// tangent differs by (b-a)*r. Of the two tangents, only the forward one
// connects the centers in the direction of travel.
fn tangent(p: Pose, q: Pose, r: f64, a: f64, b: f64) ?[3]Piece {
    const c = p.center(a * r);
    const h = q.center(b * r);
    const distance = c.gap(h);
    const offset = (b - a) * r;
    if (distance < @abs(offset) or distance < 1e-8) return null;
    const yaw = std.math.atan2(h.x - c.x, h.z - c.z) - std.math.asin(offset / distance);
    return .{ arc(p.yaw, yaw, a, r), .{ .meters = @sqrt(@max(0, distance * distance - offset * offset)) }, arc(yaw, q.yaw, b, r) };
}

fn approach(m: *const Map, bay: Bay, from: Pose, role: entities.Role) ?Drive {
    const spot = Pose.at(bay.spot, bay.heading);
    const shape = motion.body(role);
    const reach = spot.gap(Pose.at(bay.door, bay.heading)) + shape.front + 0.1;
    const entry = spot.move(-reach, 0);
    const wheelbase: f64 = if (role == .maintenance) 3 else 2.55;
    const tight = wheelbase / @tan(@as(f64, 0.8));
    for ([_]f64{ 0, 1.5, 3, 4.5, 6 }) |back| {
        for ([_]f64{ 1.6, 1.3, 1.08 }) |width| {
            var best: ?Drive = null;
            var cost = std.math.inf(f64);
            for ([_]f64{ 1, -1, 0 }) |steer| {
                if (back == 0 and steer != 0) continue;
                const k = steer / tight;
                const start = from.move(-back, k);
                const limit = start.gap(entry) * 1.5 + 6;
                for ([_]f64{ -1, 1 }) |a| {
                    for ([_]f64{ -1, 1 }) |b| {
                        const legs = tangent(start, entry, width * tight, a, b) orelse continue;
                        const meters = legs[0].meters + legs[1].meters + legs[2].meters;
                        if (meters >= limit or meters >= cost) continue;
                        const path = Drive{ .stage = .docking, .origin = from, .pieces = .{ .{ .meters = -back, .curve = k }, legs[0], legs[1], legs[2], .{ .meters = reach } } };
                        if (!path.clear(m, shape, bay)) continue;
                        best = path;
                        cost = meters;
                    }
                }
            }
            if (best) |ok| return ok;
        }
    }
    // The approach is too short for a full turn. Keep the same swept
    // clearance checks, including the swing of the rear while aligning.
    var path = Drive{ .stage = .docking, .origin = from, .alignment = entry };
    path.pieces[0].meters = @max(from.gap(entry), @abs(park.map.wrapPi(from.yaw - entry.yaw)) * 2);
    path.pieces[4].meters = reach;
    return if (path.clear(m, shape, bay)) path else null;
}

fn parked(s: *const Simulation, d: *const records.Duty, e: *const Entity) ?Bay {
    const bay = garage.forPost(s, d.post) orelse return null;
    if (!bay.parked(e)) return null;
    return bay;
}

pub fn canLeave(s: *Simulation, a: *const Actor) bool {
    const d = &a.duty;
    const reg = &s.population.?.registry;
    const e = reg.get(d.person) orelse return false;
    const bay = parked(s, d, e) orelse return motion.canPullOut(reg, d.person);
    // The same two crews share the apron. Keep one bay free to maneuver.
    for (s.ops.actors.items) |*other| {
        if (other.duty.post.lot == d.post.lot and other.garage.stage != .none) return false;
    }
    var start = e.*;
    walk.place(&start, bay.apron);
    return motion.clearanceAt(reg, d.person, &start);
}

pub fn launch(s: *Simulation, a: *Actor, to: i32, pen: ?i32) !?bool {
    const d = &a.duty;
    if (d.phase != .idle) return null;
    const e = s.population.?.registry.get(d.person).?;
    const bay = parked(s, d, e) orelse return null;
    var start = e.*;
    walk.place(&start, bay.apron);
    if (!try @import("vehicle_route.zig").planFrom(s, a, &start, to, pen)) return false;
    const origin = Pose.at(bay.spot, bay.heading);
    a.garage = .{ .stage = .reversing, .origin = origin };
    a.garage.pieces[0].meters = -origin.gap(Pose.at(bay.apron, bay.heading));
    d.motor = .{ .yaw = bay.heading };
    d.blocked_since = 0;
    d.version = s.input.graph_version;
    return true;
}

pub fn dock(s: *Simulation, a: *Actor) bool {
    const d = &a.duty;
    if (d.phase != .returning or d.job.order != 0) return false;
    const bay = garage.forPost(s, d.post) orelse return false;
    const e = s.population.?.registry.get(d.person).?;
    const here = Pose{ .x = e.x, .z = e.z, .yaw = d.motor.yaw };
    if (here.gap(Pose.at(bay.line, bay.heading)) > 6) return false;
    const drive = approach(&park.world.get().map, bay, here, d.post.role) orelse return false;
    walk.halt(e);
    a.stop();
    d.motor.yaw = here.yaw;
    a.garage = drive;
    return true;
}

pub const Result = enum { moving, launched, parked, blocked };
pub fn advance(s: *Simulation, a: *Actor) Result {
    const drive = &a.garage;
    const d = &a.duty;
    const reg = &s.population.?.registry;
    const e = reg.get(d.person).?;
    const bay = garage.forPost(s, d.post) orelse return .blocked;
    const m = &park.world.get().map;
    const leaving = drive.stage == .reversing;
    const total = drive.length();
    const last = drive.next(total);
    if (last.gap(Pose.at(if (leaving) bay.apron else bay.spot, bay.heading)) > 1e-4) return .blocked;
    const backing = drive.pieces[0].meters < 0 and drive.through < -drive.pieces[0].meters;
    const stop = if (backing) -drive.pieces[0].meters else total;
    const top: f64 = if (leaving) 3 else if (backing or drive.alignment != null) 1.4 else 2.4;
    const accel: f64 = if (e.role == .maintenance) 4 else 5;
    const dt = @import("../staff/staff_effort.zig").tick(s, d.person);
    const speed = @min(top, d.motor.speed + dt * accel, @sqrt(@max(0, 2 * accel * (stop - drive.through))) + 0.15);
    const next = @min(stop, drive.through + dt * speed);
    const old = drive.next(drive.through);
    const pos = drive.next(next);
    if (!old.clear(pos, m, motion.body(e.role), bay, leaving or next > total - drive.pieces[4].meters)) return .blocked;
    @import("vehicle_travel.zig").requestRoom(s, e, pos.yaw, if (backing) -speed else speed);
    if (!motion.apronClear(reg, d.person, pos.x, pos.z, &d.motor)) {
        if (d.blocked_since == 0) d.blocked_since = s.time.tick;
        walk.halt(e);
        d.motor.speed = 0;
        if (s.time.tick - d.blocked_since >= 12 * @import("../../integration/clock.zig").HZ) return .blocked;
        return .moving;
    }
    d.blocked_since = 0;
    d.distance += old.gap(pos);
    d.motor.speed = if (next == stop) 0 else speed;
    d.motor.yaw = pos.yaw;
    e.vx = (pos.x - e.x) / dt;
    e.vz = (pos.z - e.z) / dt;
    e.x = pos.x;
    e.z = pos.z;
    e.y = m.groundY(pos.x, pos.z);
    drive.through = next;
    if (next < total) return .moving;
    drive.* = .{};
    walk.halt(e);
    if (!leaving) return .parked;
    d.motor = .{ .yaw = pos.yaw, .oriented = true, .start = .{ .x = e.x, .z = e.z } };
    return .launched;
}

test "the four tangent routes end at the exact entry position and heading" {
    const t = std.testing;
    const p = Pose{ .x = 5, .z = 2, .yaw = -pi * 0.25 };
    const q = Pose{ .x = 26, .z = 16, .yaw = pi * 0.5 };
    for ([_]f64{ -1, 1 }) |a| {
        for ([_]f64{ -1, 1 }) |b| {
            const legs = tangent(p, q, 3, a, b).?;
            var result = p;
            for (legs) |leg| result = result.move(leg.meters, leg.curve);
            try t.expect(result.gap(q) < 1e-6);
            try t.expect(@abs(park.map.wrapPi(result.yaw - q.yaw)) < 1e-6);
        }
    }
}
