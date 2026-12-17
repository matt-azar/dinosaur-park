//! Travel one routed leg on the simulation clock. The host owns the route,
//! visible registry record and job. Only the progress and steering live here.
//! The curve samples, body probes and traffic checks allocate no tick storage.
const std = @import("std");
const park = @import("park");
const entities = @import("../simulation/entities.zig");
const Registry = entities.Registry;
const Handle = entities.Handle;
const Entity = entities.Entity;
const Role = entities.Role;
const Map = park.map.Map;
const Point = park.map.Point;
const Cell = park.map.Cell;
const pi = std.math.pi;

pub const Outcome = enum { moving, waiting, arrived, blocked };

const Profile = struct {
    length: f64 = 4.2,
    width: f64 = 2.1,
    accel: f64 = 5,
    brake: f64 = 10,
    top: f64 = 11,

    fn of(kind: Role) Profile {
        // Vehicle._ready, Vehicle._accel_rate and Medic.setup.
        return switch (kind) {
            .bus => .{ .length = 8, .width = 2.8, .accel = 3.2, .brake = 7, .top = 10.5 },
            .maintenance => .{ .length = 4.9, .width = 2.2, .accel = 4, .brake = 8.5 },
            .tour => .{ .length = 5.6, .width = 2.3, .accel = 2.6, .top = 4.5 },
            .old_truck => .{ .length = 4.4 },
            .medic, .security => .{ .length = 3, .width = 1.5, .accel = 6, .brake = 14, .top = 10 },
            else => .{},
        };
    }

    fn shape(p: Profile) park.map.Shape {
        const radius = p.length * 0.5 + 0.2;
        return .{ .front = radius, .back = radius, .half = @min(0.75, p.width * 0.5), .pivot = 0, .round = 0, .most = 0, .angle = 0 };
    }
};

/// A parked truck is hidden until it leaves its garage. Give traffic
/// already on the road enough time to pass before entering the same lane.
pub fn canPullOut(reg: *Registry, h: Handle) bool {
    const e = reg.get(h) orelse return false;
    if (e.visible or (e.role != .maintenance and e.role != .ranger)) return true;
    return clearanceAt(reg, h, e);
}

/// Time to get from the apron to the other side of a four-cell road.
/// A visible vehicle inside its bay must check the lane it will enter.
pub fn clearanceAt(reg: *Registry, h: Handle, e: *const Entity) bool {
    const us = Profile.of(e.role);
    // Time from rest to clear the width of a four-cell road plus the rear
    // of the truck. A bus can accelerate on the approach to the workshop.
    const seconds = @sqrt(2 * (4 * park.world.get().map.cellSize() + us.length) / us.accel);
    for (0..reg.slots(.vehicle)) |i| {
        if (i == h.index) continue;
        const other = reg.get(reg.handle(.vehicle, i) orelse continue) orelse continue;
        if (!other.visible or other.role == .helicopter or other.role == .tour or @abs(other.y - e.y) > 2.5) continue;
        const them = Profile.of(other.role);
        const dx = e.x - other.x;
        const dz = e.z - other.z;
        const gap = (us.length + them.length) * 0.5 + 0.5;
        // Leave a bus room to turn out of a nearby stop as well as
        // passing on the straight. Its rear swings across the adjacent lane.
        const clearance = if (other.role == .bus) gap + them.length else gap;
        if (dx * dx + dz * dz < clearance * clearance) return false;
        const speed = @sqrt(other.vx * other.vx + other.vz * other.vz);
        if (speed < 0.01) continue;
        const ahead = (dx * other.vx + dz * other.vz) / speed;
        if (ahead <= 0 or ahead > gap + them.top * seconds) continue;
        const side = @abs(dx * other.vz - dz * other.vx) / speed;
        if (side < (us.width + them.width) * 0.5 + 0.1) return false;
    }
    return true;
}

/// The route planner and the driver use the same bumper and flank limits.
pub fn body(kind: Role) park.map.Shape {
    return Profile.of(kind).shape();
}

pub fn halfWidth(kind: Role) f64 {
    return Profile.of(kind).width * 0.5;
}

pub fn fullBody(kind: Role) park.map.Shape {
    var shape = body(kind);
    shape.half = halfWidth(kind) + 0.15;
    return shape;
}

pub fn bodyLength(kind: Role) f64 {
    return Profile.of(kind).length;
}

fn cellAt(m: *const Map, id: i32) ?Cell {
    if (id < 0 or id >= m.n * m.n) return null;
    return .{ .x = @mod(id, m.n), .z = @divTrunc(id, m.n) };
}

/// The same centerline as ParkMap.track_point. A two-cell track uses the
/// shared corner. On whole bends project it onto the terrain's center arc.
pub fn trackPoint(m: *const Map, cell: i32) ?Point {
    const c = cellAt(m, cell) orelse return null;
    if (!m.isTrack(c.x, c.z)) return null;
    var p = m.cellCenter(c.x, c.z);
    const w = m.cellSize();
    if (m.isTrack(c.x + 1, c.z) and m.isTrack(c.x, c.z + 1) and m.isTrack(c.x + 1, c.z + 1)) {
        p.x += w * 0.5;
        p.z += w * 0.5;
    }
    const code = park.ground.bendCode(m, c.x, c.z);
    if (code >= 401 and code < 465) {
        const b = code - 401;
        const sx: i64 = if (b & 16 == 0) 1 else -1;
        const sz: i64 = if (b & 32 == 0) 1 else -1;
        const gx = c.x - @divTrunc(@mod(b, 16), 4) * sx + @as(i64, @intFromBool(sx < 0));
        const gz = c.z - @mod(b, 4) * sz + @as(i64, @intFromBool(sz < 0));
        const x = @as(f64, @floatFromInt(gx)) * w;
        const z = @as(f64, @floatFromInt(gz)) * w;
        const dx = p.x - x;
        const dz = p.z - z;
        const d = @sqrt(dx * dx + dz * dz);
        if (d > 0.001) {
            p.x = x + dx * (2 * w / d);
            p.z = z + dz * (2 * w / d);
        }
    }
    p.y = m.groundY(p.x, p.z);
    return p;
}

fn cart(kind: Role) bool {
    return kind == .medic or kind == .security;
}

fn drivable(m: *const Map, c: Cell, kind: Role) bool {
    if (m.isBuilt(c.x, c.z)) return false;
    if (cart(kind) and m.isStaffCell(c.x, c.z)) return true;
    return m.isDrivable(c.x, c.z);
}

fn edge(m: *const Map, a: Cell, b: Cell, kind: Role) bool {
    if (!drivable(m, b, kind)) return false;
    if (a.eql(b)) return true;
    if (m.vehicleFenced(a.x, a.z, b.x, b.z, kind != .bus)) return false;
    if (a.x != b.x and a.z != b.z) {
        // Require both shoulders and all four edges. No diagonal approach
        // to a gate is allowed, even at the end of a whole run of gates.
        if (!drivable(m, .{ .x = a.x, .z = b.z }, kind) or !drivable(m, .{ .x = b.x, .z = a.z }, kind)) return false;
        if (m.fenced(a.x, a.z, b.x, b.z)) return false;
    }
    return true;
}

const Vec = struct {
    x: f64,
    z: f64,

    fn here(e: *const Entity) Vec {
        return .{ .x = e.x, .z = e.z };
    }
    fn delta(a: Vec, b: Vec) Vec {
        return .{ .x = a.x - b.x, .z = a.z - b.z };
    }
    fn add(a: Vec, b: Vec) Vec {
        return .{ .x = a.x + b.x, .z = a.z + b.z };
    }
    fn scale(a: Vec, v: f64) Vec {
        return .{ .x = a.x * v, .z = a.z * v };
    }
    fn len(a: Vec) f64 {
        return @sqrt(a.x * a.x + a.z * a.z);
    }
    fn dot(a: Vec, b: Vec) f64 {
        return a.x * b.x + a.z * b.z;
    }
};

fn center(m: *const Map, id: i32, kind: Role) ?Vec {
    const c = cellAt(m, id) orelse return null;
    if (!drivable(m, c, kind)) return null;
    if (kind == .tour) {
        var p = trackPoint(m, id) orelse return null;
        // At a platform the double track can narrow to a single lane.
        // Hold that line until the rear bumper clears the building before
        // returning to the center of the two-cell track.
        const at = m.cellCenter(c.x, c.z);
        if (p.x != at.x or p.z != at.z) {
            const reach: i64 = @intFromFloat(@ceil(body(.tour).back / m.cellSize()) + 1);
            var k = -reach;
            while (k <= reach) : (k += 1) {
                if (m.isTrack(c.x, c.z + k) and m.isBuilt(c.x + 1, c.z + k)) p.x = at.x;
                if (m.isTrack(c.x + k, c.z) and m.isBuilt(c.x + k, c.z + 1)) p.z = at.z;
            }
        }
        return .{ .x = p.x, .z = p.z };
    }
    const w = m.cellSize();
    return .{ .x = (@as(f64, @floatFromInt(c.x)) + 0.5) * w, .z = (@as(f64, @floatFromInt(c.z)) + 0.5) * w };
}

const Aim = struct {
    at: Vec,
    // Finish the cell here, or continue around the corner to another sample.
    last: bool = true,
};

const steps = 4;
const tiny = 1e-7;

// Incoming and outgoing lines meet at the tile center. Four small chords
// round off a bend inside that tile. Never cut a corner across a fence.
fn curve(m: *const Map, prev: Vec, mid: Vec, next: Vec, stage: u8) Aim {
    const a = prev.delta(mid);
    const b = next.delta(mid);
    const length = @min(a.len(), b.len());
    if (length < tiny or @abs(a.dot(b)) >= 0.9999 * a.len() * b.len()) return .{ .at = mid };
    const radius = @min(length * 0.45, m.cellSize() * 0.46);
    const fraction = @as(f64, @floatFromInt(stage)) / steps;
    const off = a.scale(radius * (1 - fraction) * (1 - fraction) / a.len()).add(b.scale(radius * fraction * fraction / b.len()));
    return .{ .at = mid.add(off), .last = stage == steps };
}

// The next velocity can use only the room left after this step. With
// distance (v + next) * dt / 2 and stopping distance next² / (2 * brake),
// solving for next avoids braking a whole tick too late.
fn approach(room: f64, v: f64, brake: f64, dt: f64) f64 {
    const half = 0.5 * brake * dt;
    return @max(0, @sqrt(@max(0, half * half + 2 * brake * room - 2 * half * v)) - half);
}

// Project each visible body into this lane. A vehicle moving the same way
// retains its own speed in the following limit. A stopped one never grants
// permission to creep through it. Pedestrians have a brief grace period,
// then the driver inches through the crossing until the crowd clears.
const Traffic = struct {
    speed: f64,
    gap: f64 = std.math.inf(f64),
    crowd: bool = false,

    fn scan(e: *const Entity, registry: *Registry, h: Handle, dir: Vec, p: Profile, limit: f64, wait: f64, goal: Vec, speed: f64, time: f64) Traffic {
        var result: Traffic = .{ .speed = limit };
        const half = if (e.half_width > 0) e.half_width else p.width * 0.5;
        const nose = p.length * 0.5;
        const far = nose + 5 + p.top * p.top / (2 * p.brake) + 2;
        for ([_]entities.Kind{ .vehicle, .guest, .staff, .dinosaur }) |kind| {
            for (0..registry.slots(kind)) |i| {
                if (kind == .vehicle and i == h.index) continue;
                const other = registry.get(registry.handle(kind, i) orelse continue).?;
                if (!other.visible or other.role == .helicopter or other.vehicle != null or @abs(other.x - e.x) > far or @abs(other.z - e.z) > far or @abs(other.y - e.y) > 2.5) continue;
                const d = Vec.here(other).delta(Vec.here(e));
                const ahead = d.dot(dir);
                if (ahead <= tiny) continue;
                const side = @abs(d.x * dir.z - d.z * dir.x);
                if (kind == .vehicle) {
                    const op = Profile.of(other.role);
                    const width = if (other.half_width > 0) other.half_width else op.width * 0.5;
                    const velocity = Vec{ .x = other.vx, .z = other.vz };
                    const v = velocity.len();
                    const follow = velocity.dot(dir);
                    const forward = if (v > tiny) @min(1, @abs(follow) / v) else 1;
                    const across = @sqrt(1 - forward * forward);
                    const radius = op.length * 0.5;
                    if (side > half + width * forward + radius * across + 0.1) continue;
                    const clearance = ahead - nose - radius * forward - width * across - 0.5;
                    result.gap = @min(result.gap, @max(0, clearance));
                    const leader = @max(0, follow);
                    const room = @max(0, clearance - 0.25 * leader);
                    result.speed = @min(result.speed, approach(room + leader * leader / (2 * p.brake), speed, p.brake, time));
                } else {
                    if (side > half + 0.4 or ahead < nose - 0.5) continue;
                    if (e.role == .bus and kind != .dinosaur and goal.delta(Vec.here(e)).len() < 14 and goal.delta(Vec.here(other)).len() < 6) continue;
                    const room = @max(0, ahead - nose - 0.7);
                    if (room < 1.0) result.crowd = true;
                    if (wait >= 4 and room < 1.0) {
                        result.speed = @min(result.speed, 1.2);
                    } else {
                        result.speed = @min(result.speed, approach(room, speed, p.brake, time));
                        result.gap = @min(result.gap, room);
                    }
                }
            }
        }
        return result;
    }
};

// Backing out and the final garage turn use the road driver's traffic
// scan as well. Pass the actual direction of travel, not the bonnet yaw.
pub fn apronClear(reg: *Registry, h: Handle, x: f64, z: f64, driver: *Motor) bool {
    const e = reg.get(h) orelse return false;
    const goal = Vec{ .x = x, .z = z };
    const travel = goal.delta(Vec.here(e));
    const distance = travel.len();
    if (distance < tiny) return true;
    const dt = @import("../../integration/clock.zig").TICK;
    const scan = Traffic.scan(e, reg, h, travel.scale(1 / distance), Profile.of(e.role), 3, driver.crowd_wait, goal, driver.speed, dt);
    driver.crowd_wait = if (scan.crowd) @min(4, driver.crowd_wait + dt) else 0;
    return scan.gap >= distance;
}

pub const Motor = struct {
    index: u32 = 0,
    stage: u8 = 0,
    speed: f64 = 0,
    yaw: f64 = 0,
    crowd_wait: f64 = 0,
    oriented: bool = false,
    start: Vec = .{ .x = 0, .z = 0 },

    pub fn valid(self: Motor, count: usize) bool {
        return count <= std.math.maxInt(u32) - 8 and self.index <= count and self.stage <= steps and (self.index < count or self.stage == 0) and
            self.speed >= 0 and self.speed <= 11 and @abs(self.yaw) <= pi + 1e-6 and self.crowd_wait >= 0 and self.crowd_wait <= 4 and
            @abs(self.start.x) <= 1e9 and @abs(self.start.z) <= 1e9;
    }

    fn aim(self: *const Motor, m: *const Map, cells: []const i32, kind: Role) ?Aim {
        const i = self.index;
        const goal = cellAt(m, cells[i]) orelse return null;
        const mid = center(m, cells[i], kind) orelse return null;
        var prev = self.start;
        if (i != 0) {
            const last = cellAt(m, cells[i - 1]) orelse return null;
            if (!edge(m, last, goal, kind)) return null;
            prev = center(m, cells[i - 1], kind) orelse return null;
        } else if (kind != .tour) {
            const last = m.cellOf(prev.x, prev.z);
            if (!m.inBounds(last.x, last.z) or !edge(m, last, goal, kind)) return null;
        } else if (mid.delta(prev).len() > m.cellSize() * 3) return null;
        if (i + 1 < cells.len) {
            const next = center(m, cells[i + 1], kind) orelse return null;
            return curve(m, prev, mid, next, self.stage);
        }
        return .{ .at = mid };
    }

    // Enough cells to anticipate the stopping distance of the bus, the
    // heaviest vehicle. Reduce the target speed before entering a bend.
    fn limit(self: *const Motor, m: *const Map, e: *const Entity, cells: []const i32, p: Profile, kind: Role, time: f64) ?f64 {
        const c = m.cellOf(e.x, e.z);
        // A cart can enter a one-cell passage between buildings. Slow
        // before the first chord and hold through the bend so its nose
        // turns with the route at the three-radian/second steering limit.
        const cart_turn = 1.7;
        var speed = if (cart(kind) and self.stage != 0) @min(p.top, cart_turn) else p.top;
        if (kind != .tour and !m.isRoad(c.x, c.z)) speed *= if (cart(kind)) @as(f64, 0.65) else 0.6;
        var prev = Vec.here(e);
        var d: f64 = 0;
        var dir: Vec = .{ .x = 0, .z = 0 };
        for (cells[self.index..], self.index..) |id, i| {
            const cell = cellAt(m, id) orelse return null;
            const at = Vec{ .x = (@as(f64, @floatFromInt(cell.x)) + 0.5) * m.cellSize(), .z = (@as(f64, @floatFromInt(cell.z)) + 0.5) * m.cellSize() };
            const diff = at.delta(prev);
            const length = diff.len();
            if (length > tiny) {
                const incoming = diff.scale(1 / length);
                if (i > self.index and dir.dot(incoming) < 0.85) {
                    const corner: f64 = if (cart(kind)) cart_turn else 2.5;
                    const room = if (cart(kind)) @max(0, d - 0.45 * m.cellSize()) else d;
                    speed = @min(speed, @sqrt(corner * corner + 2 * p.brake * room));
                }
                dir = incoming;
                d += length;
            }
            if (i == cells.len - 1) {
                const stop = center(m, id, kind) orelse return null;
                const remain = if (i == self.index) stop.delta(Vec.here(e)).len() else d;
                return @min(speed, approach(remain, self.speed, p.brake, time));
            }
            if (d > 12 or i >= self.index + 8) break;
            prev = at;
        }
        return speed;
    }

    /// When turning away from a platform a bus's tail swings toward it.
    /// Try easing off the steering for this step, keeping every candidate
    /// subject to the same full body sweep and turn-rate limit.
    fn steer(self: Motor, m: *const Map, e: *const Entity, pos: Vec, facing: f64, turn: f64, shape: park.map.Shape, mode: u64) ?f64 {
        const change = std.math.clamp(park.map.wrapPi(facing - self.yaw), -turn, turn);
        for ([_]f64{ 1, 0.5, 0 }) |fraction| {
            const yaw = park.map.wrapPi(self.yaw + fraction * change);
            if (fraction != 1 and (@abs(change) < tiny or @abs(park.map.wrapPi(facing - yaw)) > pi / 3.0)) break;
            if (m.bodySweep(e.x, e.z, self.yaw, pos.x, pos.z, yaw, &.{shape}, mode) >= 1) return yaw;
        }
        return null;
    }

    fn stopped(self: *Motor, e: *Entity, outcome: Outcome) Outcome {
        self.speed = 0;
        e.vx = 0;
        e.vz = 0;
        return outcome;
    }

    /// A bus bumper can reach the garage from three route samples away.
    /// A returning jeep may stop within a metre of its station, like
    /// Vehicle._tour. A fence on the approach still blocks the journey.
    fn curb(self: *Motor, m: *const Map, e: *Entity, cells: []const i32, kind: Role, shape: park.map.Shape) bool {
        if (self.index + @as(u32, if (kind == .bus) 3 else 2) < cells.len) return false;
        const goal = center(m, cells[cells.len - 1], kind) orelse return false;
        const reach = if (kind == .tour) 1.0 else shape.front + 0.1;
        if (goal.delta(Vec.here(e)).len() > reach) return false;
        const mode: u64 = if (kind == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
        if (m.bodySweep(e.x, e.z, self.yaw, goal.x, goal.z, self.yaw, &.{shape}, mode) < 1) return false;
        var prev = m.cellOf(e.x, e.z);
        for (cells[self.index..]) |id| {
            const next = cellAt(m, id) orelse return false;
            if (!edge(m, prev, next, kind) or (!prev.eql(next) and m.fenced(prev.x, prev.z, next.x, next.z))) return false;
            prev = next;
        }
        self.index = @intCast(cells.len);
        self.stage = 0;
        return true;
    }

    /// Cells exclude the starting tile and include the destination. Pass
    /// the entire same leg until .arrived or .blocked. Replace the motor
    /// with .{} when replacing that leg. Waiting preserves progress.
    pub fn advance(self: *Motor, m: *const Map, registry: *Registry, handle: Handle, cells: []const i32, kind: Role, dt: f64) Outcome {
        return self.advancePath(m, registry, handle, cells, kind, dt, false);
    }

    /// A safari jeep leaves the track only while taking the shortest
    /// viable route back from where the owner parked it. Keep its own
    /// body, turning envelope and speed profile throughout.
    pub fn advancePath(self: *Motor, m: *const Map, registry: *Registry, handle: Handle, cells: []const i32, kind: Role, dt: f64, rejoining: bool) Outcome {
        const route_kind: Role = if (rejoining and kind == .tour) .ranger else kind;
        if (handle.kind != .vehicle) return .blocked;
        const e = registry.get(handle) orelse return .blocked;
        if (!self.valid(cells.len) or !std.math.isFinite(dt) or dt < 0 or dt > 1 or !m.hasCells() or !(m.cellSize() > 0) or
            !std.math.isFinite(e.x) or !std.math.isFinite(e.z) or !m.inBounds(m.cellOf(e.x, e.z).x, m.cellOf(e.x, e.z).z)) return self.stopped(e, .blocked);
        if (self.index == cells.len) return self.stopped(e, .arrived);
        if (dt == 0) return .waiting;
        const goal = center(m, cells[cells.len - 1], route_kind) orelse return self.stopped(e, .blocked);
        const p = Profile.of(kind);
        const shape = p.shape();
        const mode: u64 = park.map.BODY_WALLS | if (kind == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
        const start = Vec.here(e);
        if (!self.oriented) self.start = start;
        var left = dt;
        while (left > tiny) {
            if (self.index == cells.len) break;
            const target = self.aim(m, cells, route_kind) orelse return self.stopped(e, .blocked);
            const delta = target.at.delta(Vec.here(e));
            const length = delta.len();
            var reached = length < tiny;
            if (!reached) {
                const dir = delta.scale(1 / length);
                const facing = std.math.atan2(dir.x, dir.z);
                if (!self.oriented) {
                    self.yaw = facing;
                    self.oriented = true;
                }
                const time = @min(left, 1.0 / 15.0);
                const limit_speed = self.limit(m, e, cells, p, route_kind, time) orelse return self.stopped(e, .blocked);
                const traffic = Traffic.scan(e, registry, handle, dir, p, limit_speed, self.crowd_wait, goal, self.speed, time);
                const speed = std.math.clamp(traffic.speed, @max(0, self.speed - p.brake * time), self.speed + p.accel * time);
                const distance = @min(length, traffic.gap, (self.speed + speed) * time * 0.5);
                // Carry the unused part of a tick into the next chord. The
                // energy equation gives speed at the intermediate point.
                const acceleration = (speed - self.speed) / time;
                const end = @sqrt(@max(0, self.speed * self.speed + 2 * acceleration * distance));
                const spent = if (distance == length and self.speed + end > tiny) @min(time, 2 * distance / (self.speed + end)) else time;
                self.crowd_wait = if (traffic.crowd) @min(4, self.crowd_wait + spent) else 0;
                if (distance == 0) return self.stopped(e, .waiting);
                const pos = Vec.here(e).add(dir.scale(distance));
                const turn = 3.0 * spent;
                const from = m.cellOf(e.x, e.z);
                const dest = m.cellOf(pos.x, pos.z);
                if (!edge(m, from, dest, kind)) return self.stopped(e, .blocked);
                const yaw = self.steer(m, e, pos, facing, turn, shape, mode) orelse {
                    if (self.curb(m, e, cells, kind, shape)) return self.stopped(e, .arrived);
                    return self.stopped(e, .blocked);
                };
                self.yaw = yaw;
                self.speed = std.math.clamp(speed, @max(0, self.speed - p.brake * spent), self.speed + p.accel * spent);
                e.x = pos.x;
                e.z = pos.z;
                e.y = if (cart(kind) and m.isStaffCell(dest.x, dest.z)) m.groundY(e.x, e.z) else m.roadY(e.x, e.z);
                left -= spent;
                reached = distance == length;
            }
            if (reached) {
                if (target.last) {
                    self.stage = 0;
                    self.index += 1;
                } else self.stage += 1;
            }
        }
        if (self.index == cells.len) return self.stopped(e, .arrived);
        e.vx = (e.x - start.x) / dt;
        e.vz = (e.z - start.z) / dt;
        return .moving;
    }
};

const t = std.testing;
const size = 32;
const tick = 1.0 / 15.0;

fn fixture() !*Map {
    const m = &park.world.get().map;
    const empty: [size * size]u8 = @splat(0);
    const deck: [size * size]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.fromSlice(&@as([(size + 1) * (size + 1)]f32, @splat(1)));
    defer heights.deinit();
    try t.expect(m.setHeights(&heights, size, 2));
    try t.expect(m.setCells(size, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    return m;
}
fn tile(x: i32, z: i32) i32 {
    return z * size + x;
}
fn spawn(r: *Registry, m: *const Map, id: i32, kind: Role) !Handle {
    const p = center(m, id, kind).?;
    return r.create(.vehicle, .{ .x = p.x, .y = m.roadY(p.x, p.z), .z = p.z, .role = kind, .half_width = halfWidth(kind) });
}

test "a rider reaches the end of a road, braking smoothly and ignoring repeated points" {
    defer park.world.shutdown();
    const m = try fixture();
    var registry = Registry.init(t.allocator);
    defer registry.deinit();
    const h = try spawn(&registry, m, tile(2, 10), .bus);
    const e = registry.get(h).?;
    var motor = Motor{};
    var cells: [26]i32 = undefined;
    for (&cells, 0..) |*id, i| {
        id.* = tile(@intCast(i + 2), 10);
        _ = m.setCell(id.*, park.map.ROAD, 0, 0, 0, false);
    }
    var high: f64 = 0;
    var decel = false;
    for (0..180) |_| {
        const x = e.x;
        const speed = motor.speed;
        const outcome = motor.advance(m, &registry, h, &cells, .bus, tick);
        try t.expect(motor.valid(cells.len));
        try t.expect(e.x >= x and e.x - x <= 10.5 * tick + tiny);
        if (outcome == .arrived) break;
        try t.expectEqual(.moving, outcome);
        if (motor.speed < speed - tiny) decel = true;
        high = @max(high, motor.speed);
        try t.expect(motor.speed <= speed + 3.2 * tick + tiny);
        try t.expect(motor.speed >= speed - 7.0 * tick - tiny);
    }
    try t.expect(high > 10 and decel);
    try t.expectEqual(cells.len, motor.index);
    try t.expectApproxEqAbs(55, e.x, tiny);
    try t.expectEqual(0, e.vx);
    try t.expectEqual(.arrived, motor.advance(m, &registry, h, &cells, .bus, tick));
}

fn finish(m: *const Map, reg: *Registry, h: Handle, cells: []const i32, motor: *Motor) !Outcome {
    const e = reg.get(h).?;
    for (0..1600) |_| {
        const yaw = motor.yaw;
        const moving = motor.oriented;
        const at = Vec.here(e);
        const outcome = motor.advance(m, reg, h, cells, e.role, tick);
        try t.expect(motor.valid(cells.len));
        try t.expect(Vec.here(e).delta(at).len() <= Profile.of(e.role).top * tick + tiny);
        if (moving) try t.expect(@abs(park.map.wrapPi(motor.yaw - yaw)) <= 3 * tick + tiny);
        if (outcome == .arrived or outcome == .blocked) return outcome;
    }
    return error.Stalled;
}

test "the safari follows a curved two-cell loop in both directions and resumes in mid-turn" {
    defer park.world.shutdown();
    const m = try fixture();
    // The 66-cell circuit from attractions.json translated to a small map.
    var loop: [66]i32 = undefined;
    for (0..25) |i| {
        const k: i32 = @intCast(i);
        loop[i] = tile(15, 3 + k);
        loop[33 + i] = tile(7, 28 - k);
    }
    for (0..8) |i| {
        const k: i32 = @intCast(i);
        loop[25 + i] = tile(15 - k, 28);
        loop[58 + i] = tile(7 + k, 3);
    }
    for (loop) |id| {
        for ([_]i32{ 0, 1, size, size + 1 }) |off| {
            _ = m.setCell(id + off, park.map.TRACK, 0, 0, 0, false);
        }
    }
    for (loop) |id| _ = m.setCell(id, park.map.TRACK | park.map.TRACK_MID, 0, 0, 0, false);
    for ([_]i32{ 0, 1, size, size + 1 }) |off| _ = m.setCell(tile(15, 1) + off, park.map.BUILT, 0, 0, 0, false);
    for (8..30) |z| _ = m.setEdge(1, @intCast(z * (size + 1) + 17), park.map.FENCE_BASIC);
    const straight = trackPoint(m, tile(15, 12)).?;
    try t.expectEqual(32, straight.x);
    try t.expectEqual(26, straight.z);
    const first = trackPoint(m, loop[0]).?;
    try t.expect(first.x < 32 and first.z > 8);
    for (0..2) |_| {
        var reg = Registry.init(t.allocator);
        defer reg.deinit();
        const h = try spawn(&reg, m, loop[0], .tour);
        const e = reg.get(h).?;
        std.mem.reverse(i32, loop[1..]);
        var route = loop;
        std.mem.rotate(i32, &route, 1);
        var motor = Motor{};
        for (0..240) |_| {
            try t.expectEqual(.moving, motor.advance(m, &reg, h, &route, .tour, tick));
            if (motor.stage != 0) break;
        }
        try t.expect(motor.stage != 0);
        const codec = @import("../visitors/visitor_codec.zig");
        var out = std.Io.Writer.Allocating.init(t.allocator);
        defer out.deinit();
        try codec.put(&out.writer, motor);
        var r = std.Io.Reader.fixed(out.written());
        var second = try codec.take(Motor, &r);
        const at = e.*;
        try t.expectEqual(.arrived, try finish(m, &reg, h, &route, &motor));
        try t.expectApproxEqAbs(first.x, e.x, tiny);
        try t.expectApproxEqAbs(first.z, e.z, tiny);
        const last = e.*;
        e.* = at;
        try t.expectEqual(.arrived, try finish(m, &reg, h, &route, &second));
        try t.expectEqualDeep(last, e.*);
        try t.expectEqualDeep(motor, second);
    }
}

test "whole bodies stop for fences or buildings, crews use gates and buses stay outside" {
    defer park.world.shutdown();
    const m = try fixture();
    var path: [12]i32 = undefined;
    for (&path, 0..) |*id, i| id.* = tile(@intCast(i + 4), 5);
    const cross = 5 * (size + 1) + 9;
    _ = m.setEdge(1, cross, park.map.FENCE_BASIC);
    for ([_]Role{ .ranger, .bus }) |role| {
        for ([_]bool{ false, true }) |gate| {
            if (gate) m.setGates(&.{9 | (5 << 12) | (1 << 24)}) else m.setGates(&.{});
            var reg = Registry.init(t.allocator);
            defer reg.deinit();
            const h = try spawn(&reg, m, tile(3, 5), role);
            var motor = Motor{};
            const expected: Outcome = if (role == .ranger and gate) .arrived else .blocked;
            try t.expectEqual(expected, try finish(m, &reg, h, &path, &motor));
            if (expected == .blocked) try t.expect(reg.get(h).?.x + Profile.of(role).shape().front < 18);
        }
    }
    _ = m.setEdge(1, cross, park.map.FENCE_NONE);
    _ = m.setCell(tile(10, 5), park.map.BUILT, 0, 0, 0, false);
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(3, 5), .maintenance);
    var motor = Motor{};
    try t.expectEqual(.blocked, try finish(m, &reg, h, &path, &motor));
    try t.expect(reg.get(h).?.x + Profile.of(.maintenance).shape().front < 20);
    reg.get(h).?.x = 7;
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, h, path[0..6], &motor));
    try t.expect(reg.get(h).?.x + Profile.of(.maintenance).shape().front < 20);
}

test "waiting behind stopped traffic keeps a bumper gap and resumes when the lane clears" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .bus);
    const other = try spawn(&reg, m, tile(13, 9), .maintenance);
    _ = try spawn(&reg, m, tile(13, 11), .bus);
    const e = reg.get(h).?;
    var path: [22]i32 = undefined;
    for (&path, 0..) |*id, i| {
        id.* = tile(@intCast(i + 3), 9);
        _ = m.setCell(id.*, park.map.ROAD, 0, 0, 0, false);
    }
    var motor = Motor{};
    var stopped: u32 = 0;
    for (0..200) |_| {
        const outcome = motor.advance(m, &reg, h, &path, .bus, tick);
        try t.expect(e.x + 4.0 + 2.45 + 0.49 < reg.get(other).?.x);
        if (outcome == .waiting) stopped += 1;
    }
    try t.expect(stopped > 60);
    try t.expectEqual(0, e.vx);
    reg.get(other).?.visible = false;
    try t.expectEqual(.arrived, try finish(m, &reg, h, &path, &motor));
    try t.expectApproxEqAbs(49, e.x, tiny);
}

test "crossing traffic waits for a pedestrian, creeps after four seconds and skips a passenger" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .ranger);
    const e = reg.get(h).?;
    const person = try reg.create(.guest, .{ .x = e.x + 2.5, .z = e.z, .y = 1 });
    _ = try reg.create(.staff, .{ .x = e.x + 4.0, .z = e.z, .y = 1, .vehicle = h });
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9), tile(6, 9) };
    var motor = Motor{};
    for (0..60) |_| try t.expectEqual(.waiting, motor.advance(m, &reg, h, &path, .ranger, tick));
    try t.expectEqual(5, e.x);
    try t.expectEqual(.moving, motor.advance(m, &reg, h, &path, .ranger, tick));
    try t.expect(motor.speed <= 1.2);
    reg.get(person).?.y += 4;
    for (0..30) |_| {
        const outcome = motor.advance(m, &reg, h, &path, .ranger, tick);
        if (outcome == .arrived) break;
        try t.expectEqual(.moving, outcome);
    }
    try t.expectEqual(.arrived, try finish(m, &reg, h, &path, &motor));
}

test "road wheels pass under footbridges and rise with a road deck, path carts use foot decks" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const foot = park.map.BRIDGE_FOOT | park.map.BRIDGE_OVER;
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9), tile(6, 9) };
    for (path) |id| _ = m.setCell(id, park.map.ROAD | park.map.PATH, foot, 0, 7, false);
    const bus = try spawn(&reg, m, tile(2, 9), .bus);
    var motor = Motor{};
    try t.expectEqual(.arrived, try finish(m, &reg, bus, &path, &motor));
    try t.expectEqual(1, reg.get(bus).?.y);
    reg.get(bus).?.visible = false;
    const medic = try spawn(&reg, m, tile(2, 9), .medic);
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, medic, &path, &motor));
    try t.expectApproxEqAbs(7, reg.get(medic).?.y, tiny);
    const road = [_]i32{ tile(7, 9), tile(8, 9), tile(9, 9) };
    for (road) |id| _ = m.setCell(id, park.map.WATER | park.map.ROAD, park.map.BRIDGE_ROAD, 0, 5, false);
    motor = .{};
    try t.expectEqual(.arrived, try finish(m, &reg, bus, &road, &motor));
    try t.expectApproxEqAbs(5, reg.get(bus).?.y, tiny);
}

test "zero time, empty and stale routes, invalid progress and removed handles are bounded" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const h = try spawn(&reg, m, tile(2, 9), .security);
    const path = [_]i32{ tile(3, 9), tile(4, 9), tile(5, 9) };
    var motor = Motor{};
    try t.expectEqual(.arrived, motor.advance(m, &reg, h, &.{}, .security, tick));
    try t.expectEqual(.waiting, motor.advance(m, &reg, h, &path, .security, 0));
    try t.expectEqualDeep(Motor{}, motor);
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, std.math.nan(f64)));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{-1}, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{ path[0], path[1], -1, path[2] }, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{size * size}, .security, tick));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &.{tile(10, 5)}, .security, tick));
    try t.expectEqual(.moving, motor.advance(m, &reg, h, &path, .security, tick));
    _ = m.setCell(path[0], park.map.WATER, 0, 0, 0, false);
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, tick));
    try t.expect(!(Motor{ .stage = 7 }).valid(2));
    try t.expect(!(Motor{ .index = 9 }).valid(2));
    try t.expect(!(Motor{ .speed = std.math.nan(f64) }).valid(2));
    try t.expect(!(Motor{ .yaw = 7 }).valid(2));
    try t.expect(reg.remove(h));
    try t.expectEqual(.blocked, motor.advance(m, &reg, h, &path, .security, tick));
}

test "lane change near a platform eases steering to keep the tail clear" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    for (2..16) |z| {
        _ = m.setCell(tile(4, @intCast(z)), park.map.BUILT, 0, 0, 0, false);
        for (5..9) |x| _ = m.setCell(tile(@intCast(x), @intCast(z)), park.map.ROAD, 0, 0, 0, false);
    }
    const h = try spawn(&reg, m, tile(5, 4), .bus);
    const e = reg.get(h).?;
    var motor = Motor{};
    const path = [_]i32{ tile(5, 5), tile(5, 6), tile(5, 7), tile(6, 8), tile(7, 9), tile(7, 10), tile(7, 11), tile(7, 12), tile(7, 13) };
    const shape = Profile.of(.bus).shape();
    for (0..250) |_| {
        const result = motor.advance(m, &reg, h, &path, .bus, tick);
        try t.expect(m.bodyFits(e.x, e.z, motor.yaw, &.{shape}, park.map.BODY_ALL | park.map.BODY_WALLS));
        if (result == .arrived) return;
        try t.expectEqual(.moving, result);
    }
    return error.Stalled;
}

test "a jeep cruises at tour speed along a wide straight between curves" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    var route: [24]i32 = undefined;
    for (&route, 0..) |*id, i| {
        id.* = tile(12, @intCast(i + 3));
        _ = m.setCell(id.*, park.map.TRACK | park.map.TRACK_MID, 0, 0, 0, false);
        _ = m.setCell(id.* + 1, park.map.TRACK, 0, 0, 0, false);
    }
    const h = try spawn(&reg, m, route[0], .tour);
    var motor = Motor{};
    for (0..100) |tick_id| {
        try t.expectEqual(.moving, motor.advance(m, &reg, h, route[1..], .tour, tick));
        if (tick_id > 55) {
            try t.expectApproxEqAbs(4.5, motor.speed, tiny);
            try t.expectApproxEqAbs(26, reg.get(h).?.x, tiny);
        }
    }
}

test "a departing service truck waits for an approaching bus in its lane" {
    defer park.world.shutdown();
    const m = try fixture();
    var reg = Registry.init(t.allocator);
    defer reg.deinit();
    const truck = try spawn(&reg, m, tile(8, 6), .maintenance);
    reg.get(truck).?.visible = false;
    const bus = reg.get(try spawn(&reg, m, tile(8, 18), .bus)).?;
    bus.vz = -3;
    try t.expect(!canPullOut(&reg, truck));
    bus.vz = 3;
    try t.expect(canPullOut(&reg, truck));
    bus.vz = -3;
    bus.x += 6;
    try t.expect(canPullOut(&reg, truck));
}
