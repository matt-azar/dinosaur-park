//! Direct control uses the regular actor's body, clearance and duty. Only
//! the active owner accumulates manual steering and vertical velocity.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const entities = @import("../simulation/entities.zig");
const Entity = entities.Entity;
const Role = entities.Role;
const motion = @import("../vehicles/vehicle_motion.zig");
const Input = @import("owner.zig").Input;
const dt = @import("../../integration/clock.zig").TICK;
pub const spool = 3 * @import("../../integration/clock.zig").HZ;
const pi = std.math.pi;

fn toward(value: f64, target: f64, amount: f64) f64 {
    return value + std.math.clamp(target - value, -amount, amount);
}
const Car = struct {
    top: f64 = 21,
    wheelbase: f64 = 2.55,
    accel: f64 = 5,
    brake: f64 = 10,
    lock: f64 = 0.8,
    rough: f64 = 0.6,
    fn of(role: Role) Car {
        return switch (role) {
            .bus => .{ .wheelbase = 5, .top = 16.5, .accel = 3.2, .brake = 7, .lock = 0.85 },
            .tour => .{ .wheelbase = 3.3, .top = 13.5, .accel = 2.6, .lock = 0.9, .rough = 1 },
            .old_truck => .{ .top = 11, .wheelbase = 2.75 },
            .maintenance => .{ .wheelbase = 3, .accel = 4, .brake = 8.5 },
            .medic, .security => .{ .wheelbase = 1.9, .top = 18, .accel = 6, .brake = 14, .rough = 0.65 },
            else => .{},
        };
    }
};
// Look along the actual direction of travel, including when backing out.
fn speedLimit(s: *const Sim, e: *const Entity, speed: f64, b: f64) f64 {
    const reg = &s.population.?.registry;
    const yaw = s.owner.driver_yaw;
    const side = std.math.sign(speed);
    const sn = @sin(yaw);
    const cs = @cos(yaw);
    const reach = motion.body(e.role).front;
    const stop = reach + 1.2 + @abs(speed) * 0.6;
    var gap: f64 = std.math.inf(f64);
    for ([_]entities.Kind{ .guest, .staff, .vehicle }) |kind| {
        for (0..reg.slots(kind)) |i| {
            const h = reg.handle(kind, i) orelse continue;
            if (h.eql(s.owner.vehicle.?)) continue;
            const other = reg.read(h).?;
            if (!other.visible or other.vehicle != null or @abs(other.y - e.y) > 2.2) continue;
            const dx = other.x - e.x;
            const dz = other.z - e.z;
            const along = (dx * sn + dz * cs) * side;
            if (along <= 0 or along > stop + 4 or @abs(dx * cs - dz * sn) > e.half_width + @max(0.28, other.half_width)) continue;
            gap = @min(gap, along - reach - @max(0.4, other.half_width));
        }
    }
    return side * @min(@abs(speed), @sqrt(5 * b * @max(0, gap)));
}
fn clear(s: *Sim, e: *const Entity, x: f64, z: f64, angle: f64) bool {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z) or (m.isWater(c.x, c.z) and !m.isBridge(c.x, c.z) and !m.isRoad(c.x, c.z))) return false;
    if (e.role == .old_truck) return @import("../survival/survival_truck.zig").drive(s, e, x, z, angle);
    const home = s.buildings.get(s.owner.lot);
    const footprint = motion.body(e.role);
    var flags: u64 = if (e.role == .bus) park.map.BODY_ALL else park.map.BODY_GATES;
    // Garage bays are part of the building footprint. Allow the driver's
    // own apron and probes through that door, never through an adjoining lot.
    var garage = false;
    if (home) |lot| {
        const b = lot.definition(s.catalog.?.data());
        if (b.garage != null) {
            const place = @import("../vehicles/vehicle_garage.zig");
            const before = m.cellOf(e.x, e.z);
            garage = place.driveway(m, b, lot.site, @intCast(m.index(c.x, c.z))) or place.driveway(m, b, lot.site, @intCast(m.index(before.x, before.z)));
            if (garage and m.isBuilt(c.x, c.z) and !place.driveway(m, b, lot.site, @intCast(m.index(c.x, c.z)))) return false;
        }
    }
    if (!garage) flags |= park.map.BODY_WALLS;
    if (m.bodySweep(e.x, e.z, s.owner.driver_yaw, x, z, angle, &.{footprint}, flags) < 1) return false;
    return garage or !m.isBuilt(c.x, c.z) or m.isRoad(c.x, c.z) or m.isVisitorCell(c.x, c.z);
}
pub fn drive(s: *Sim, e: *Entity, i: Input) void {
    const m = &park.world.get().map;
    const p = &s.owner;
    const car = Car.of(e.role);
    const c = m.cellOf(e.x, e.z);
    const fast = car.top * if (m.isRoad(c.x, c.z)) @as(f64, 1) else car.rough;
    const v = p.velocity;
    var wanted = if (i.forward > 0) toward(v, i.forward * fast, (if (v < 0) car.brake else car.accel) * dt) else if (i.forward < 0) toward(v, i.forward * fast * 0.4, (if (v > 0) car.brake else car.accel * 0.6) * dt) else toward(v, 0, 2.5 * dt);
    if (v > fast) wanted = @min(wanted, @max(fast, v - car.brake * dt));
    wanted = speedLimit(s, e, wanted, car.brake);
    const steer = -i.side * car.lock / (1 + @abs(wanted) * 0.1);
    p.steering = toward(p.steering, steer, 2.2 * dt);
    const heading = park.map.wrapPi(p.driver_yaw + wanted * @tan(p.steering) * dt / car.wheelbase);
    e.vx = 0;
    e.vz = 0;
    p.velocity = 0;
    if (@abs(wanted) < 0.01) return;
    const dx = @sin(heading) * wanted;
    const dz = @cos(heading) * wanted;
    const x = e.x + dx * dt;
    const z = e.z + dz * dt;
    if (e.role != .bus) {
        const f = motion.body(e.role).front * std.math.sign(wanted);
        s.gates.onFoot(s, e.x + @sin(heading) * f, e.z + @cos(heading) * f);
        s.gates.onFoot(s, x, z);
    }
    if (!clear(s, e, x, z, heading)) return;
    const dest = m.cellOf(x, z);
    e.x = x;
    e.z = z;
    e.vx = dx;
    e.vz = dz;
    e.y = if (m.isRoad(dest.x, dest.z)) m.roadY(x, z) else m.groundY(x, z);
    p.driver_yaw = heading;
    p.velocity = wanted;
}
const Ground = struct { y: f64, landing: bool = false, obstacle: bool = false };
fn ground(s: *const Sim, x: f64, z: f64) Ground {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z)) return .{ .y = m.water_level + 1 };
    const y = m.groundY(x, z);
    if (m.isBuilt(c.x, c.z)) {
        if (s.buildings.at(s.catalog.?.data(), @intCast(c.x), @intCast(c.z))) |id| {
            if (s.buildings.get(id).?.definition(s.catalog.?.data()).kind == .helipad) return .{ .y = y + 0.3, .landing = true };
        }
        return .{ .y = y + 9, .obstacle = true };
    }
    if (m.tree[m.index(c.x, c.z)] != 0) return .{ .y = y + 10, .obstacle = true };
    if (m.isWater(c.x, c.z)) return .{ .y = @max(m.water_level, y) + 1 };
    return .{ .y = y, .landing = true };
}
pub fn canLand(s: *const Sim, e: *const Entity) bool {
    const site = ground(s, e.x, e.z);
    return site.landing and e.y <= site.y + 0.1 and std.math.hypot(e.vx, e.vz) <= 0.5 and @abs(s.owner.climb) < 0.5;
}
pub fn fly(s: *Sim, e: *Entity, i: Input) void {
    const m = &park.world.get().map;
    const p = &s.owner;
    if (s.time.tick - p.entered < spool) return;
    const site = ground(s, e.x, e.z);
    const air = e.y > site.y + 0.4;
    if (air) p.driver_yaw = park.map.wrapPi(p.driver_yaw - 1.5 * i.side * dt);
    p.steering = toward(p.steering, if (air) -i.side * 0.25 else 0, dt);
    const speed = if (!air) 0 else i.forward * if (i.forward < 0) @as(f64, 12.8) else 32;
    const dx = speed * @sin(p.driver_yaw) - e.vx;
    const dz = speed * @cos(p.driver_yaw) - e.vz;
    const adjust = @min(1, (if (air) @as(f64, 10.5) else 42) * dt / @max(0.001, std.math.hypot(dx, dz)));
    e.vx += dx * adjust;
    e.vz += dz * adjust;
    p.climb = toward(p.climb, i.lift * 7, 16 * dt);
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
    const x = std.math.clamp(e.x + dt * e.vx, -120, edge + 120);
    const z = std.math.clamp(e.z + dt * e.vz, -120, edge + 120);
    var next = ground(s, x, z);
    if (next.obstacle and next.y > e.y + 0.6 and next.y > site.y + 1) {
        next = site;
        e.vx = 0;
        e.vz = 0;
    } else {
        e.vx = (x - e.x) / dt;
        e.vz = (z - e.z) / dt;
        e.x = x;
        e.z = z;
    }
    const y = e.y + p.climb * dt;
    const sling = if (s.ops.find(p.vehicle.?)) |a| a.duty.phase == .delivering else false;
    e.y = std.math.clamp(y, next.y + if (sling) @as(f64, 8.5) else 0, m.water_level + 140);
    if (y != e.y) p.climb = 0;
    p.velocity = std.math.hypot(e.vx, e.vz);
}
