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
pub const substeps = 4;
pub const dt = @import("../../integration/clock.zig").TICK / substeps;
pub const pilot_eye = @Vector(3, f64){ 0, 1.72, 1.35 };
pub const spool = 3 * @import("../../integration/clock.zig").HZ;
const pi = std.math.pi;

fn toward(value: f64, target: f64, amount: f64) f64 {
    return value + std.math.clamp(target - value, -amount, amount);
}
pub const Car = struct {
    top: f64 = 21,
    wheelbase: f64 = 2.55,
    accel: f64 = 5,
    brake: f64 = 10,
    lock: f64 = 0.8,
    rough: f64 = 0.6,
    pub fn of(role: Role) Car {
        return switch (role) {
            .bus => .{ .wheelbase = 5, .top = 16.5, .accel = 3.2, .brake = 7, .lock = 0.85 },
            .tour => .{ .wheelbase = 3.3, .top = 13.5, .accel = 2.6, .lock = 0.9, .rough = 1 },
            .old_truck => .{ .top = 11, .rough = 1 },
            .maintenance => .{ .wheelbase = 3, .accel = 4, .brake = 8.5 },
            .medic, .security => .{ .wheelbase = 1.9, .top = 18, .accel = 6, .brake = 14, .rough = 0.65 },
            else => .{},
        };
    }
};
// Look along the actual direction of travel, including when backing out.
// Someone at a door beside the cabin must not pin a vehicle in place.
fn speedLimit(s: *const Sim, e: *const Entity, speed: f64, brake: f64) f64 {
    if (@abs(speed) < 0.01) return 0;
    const reg = &s.population.?.registry;
    const m = &park.world.get().map;
    const yaw = s.owner.driver_yaw;
    const sign = std.math.sign(speed);
    const sn = @sin(yaw) * sign;
    const cs = @cos(yaw) * sign;
    const nose = motion.bodyLength(e.role) * 0.5;
    const reach = nose + 1.2 + @abs(speed) * 0.6;
    var gap: f64 = std.math.inf(f64);
    for ([_]entities.Kind{ .guest, .staff, .vehicle }) |kind| {
        for (0..reg.slots(kind)) |i| {
            const h = reg.handle(kind, i) orelse continue;
            if (h.eql(s.owner.vehicle.?)) continue;
            const other = reg.read(h).?;
            if (!other.visible or other.vehicle != null or @abs(other.y - e.y) > 2.2) continue;
            const dx = other.x - e.x;
            const dz = other.z - e.z;
            const along = dx * sn + dz * cs;
            const side = @abs(dx * cs - dz * sn);
            if (kind != .vehicle) {
                if (along < nose - 0.5 or along > reach or side > e.half_width + 0.4) continue;
                const c = m.cellOf(other.x, other.z);
                if (m.isOver(c.x, c.z)) continue;
                gap = @min(gap, along - nose - 0.7);
            } else {
                if (along <= 0 or along > reach + 5 or side > e.half_width + 5) continue;
                const angle = @import("owner_ride.zig").yaw(s, h, other) - yaw;
                const cs2 = @abs(@cos(angle));
                const sn2 = @abs(@sin(angle));
                const half = 0.5 * motion.bodyLength(other.role);
                if (side > e.half_width + cs2 * other.half_width + sn2 * half + 0.1) continue;
                gap = @min(gap, along - nose - cs2 * half - sn2 * other.half_width - 0.35);
            }
        }
    }
    const safe = @sqrt(5 * brake * @max(0, gap));
    return sign * @min(@abs(speed), safe);
}

const garage = @import("../vehicles/vehicle_garage.zig");

// The crew parks nose-in. Only the assigned door is open, until the
// front bumper has cleared it. The apron never exempts adjoining lots.
pub fn inBay(s: *const Sim, e: *const Entity) ?garage.Bay {
    if (e.role != .ranger and e.role != .maintenance) return null;
    const lot = s.buildings.get(s.owner.lot) orelse return null;
    const actor = s.ops.find(s.owner.vehicle orelse return null) orelse return null;
    const m = &park.world.get().map;
    const bay = garage.geometry(m, lot.definition(s.catalog.?.data()), lot.site, actor.duty.post.slot) orelse return null;
    const sn = @sin(bay.heading);
    const cs = @cos(bay.heading);
    const dx = e.x - bay.door.x;
    const dz = e.z - bay.door.z;
    const along = dx * sn + dz * cs;
    if (along < -motion.body(e.role).front - 0.45 or along > 3.2 or @abs(dx * cs - dz * sn) > 0.32 or
        @abs(park.map.wrapPi(s.owner.driver_yaw - bay.heading)) > 0.12) return null;
    return bay;
}

pub fn backingOut(s: *const Sim, e: *const Entity) bool {
    return inBay(s, e) != null;
}

fn clear(s: *Sim, e: *const Entity, x: f64, z: f64, angle: f64, bay: ?garage.Bay) f64 {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z)) return 0;
    if (e.role == .old_truck) return @import("../survival/survival_truck.zig").drive(s, e, x, z, angle);
    var flags: u64 = park.map.BODY_WALLS | (if (e.role == .bus) park.map.BODY_ALL else park.map.BODY_OPEN);
    if (bay) |b| {
        if ((x - b.spot.x) * @sin(b.heading) + (z - b.spot.z) * @cos(b.heading) > 1e-5) return 0;
        flags = b.mode;
    }
    if (!m.isDrivable(c.x, c.z) and !(bay != null and bay.?.footprint.contains(c.x, c.z)) and
        !c.eql(m.cellOf(e.x, e.z))) return 0;
    return m.bodySweep(e.x, e.z, s.owner.driver_yaw, x, z, angle, &.{motion.fullBody(e.role)}, flags);
}

pub fn drive(s: *Sim, e: *Entity, i: Input) void {
    const m = &park.world.get().map;
    const p = &s.owner;
    const car = Car.of(e.role);
    const c = m.cellOf(e.x, e.z);
    const fast = car.top * if (m.isRoad(c.x, c.z)) @as(f64, 1) else car.rough;
    const v = p.velocity;
    const braking = i.forward * v < 0;
    const target = i.forward * fast * if (i.forward < 0) @as(f64, 0.4) else 1;
    const power = if (braking) car.brake else if (i.forward < 0) car.accel * 0.6 else if (i.forward > 0) car.accel else 2.5;
    // A sustained brake can cross zero during a substep. Keep that small
    // reversal so it does not turn into an extra frame of standing still.
    var wanted = toward(v, target, power * dt);
    if (v > fast) wanted = @min(wanted, @max(fast, v - car.brake * dt));
    wanted = speedLimit(s, e, wanted, car.brake);
    const bay = inBay(s, e);
    const steer = -i.side * car.lock / (1 + @abs(wanted) * 0.1);
    p.steering = if (bay != null) 0 else toward(p.steering, steer, 2.2 * dt);
    const turn = wanted * @tan(p.steering) * dt / car.wheelbase;
    const heading = park.map.wrapPi(p.driver_yaw + turn);
    e.vx = 0;
    e.vz = 0;
    p.velocity = 0;
    if (@abs(wanted) < 0.01) return;
    const dx = @sin(heading) * wanted;
    const dz = @cos(heading) * wanted;
    const fraction = clear(s, e, e.x + dx * dt, e.z + dz * dt, heading, bay);
    if (fraction == 0) return;
    e.x += dx * dt * fraction;
    e.z += dz * dt * fraction;
    e.y = m.roadY(e.x, e.z);
    p.driver_yaw = park.map.wrapPi(p.driver_yaw + turn * fraction);
    if (fraction < 1) return;
    e.vx = dx;
    e.vz = dz;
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
// Reaching a patient or handing them over requires a stationary aircraft
// at its local floor. Stepping out also requires firm, accessible ground.
pub fn landed(s: *const Sim, e: *const Entity) bool {
    return e.y <= ground(s, e.x, e.z).y + 0.1 and std.math.hypot(e.vx, e.vz) < 0.5;
}
pub fn canLand(s: *const Sim, e: *const Entity) bool {
    const site = ground(s, e.x, e.z);
    return site.landing and e.y <= site.y + 0.1 and std.math.hypot(e.vx, e.vz) < 0.5 and @abs(s.owner.climb) < 0.5;
}
/// How a flyer answers the stick. The helicopter's figures are the
/// defaults. A played Quetzalcoatlus uses the same flight with its own
/// (`played_animal.zig`), so there is one free-flight model in the game.
pub const Wings = struct {
    /// Yaw rate at full stick (radians a second) and the bank it shows.
    turn: f64 = 1.5,
    bank: f64 = 0.25,
    /// Forward speed with no input, at full forward and at full back.
    idle: f64 = 0,
    fast: f64 = 32,
    slow: f64 = -12.8,
    accel: f64 = 10.5,
    ground_accel: f64 = 42,
    rise: f64 = 7,
    sink: f64 = 7,
    climb_accel: f64 = 16,
    /// How far past the map's edge it may fly.
    margin: f64 = 120,
};
/// A flyer's state between steps: the vehicle's or the animal's.
pub const Craft = struct {
    x: f64,
    y: f64,
    z: f64,
    vx: f64,
    vz: f64,
    yaw: f64,
    bank: f64,
    climb: f64,
};
/// The floor a flyer can come down to here and whether it may land.
pub fn floorAt(s: *const Sim, x: f64, z: f64) struct { y: f64, landing: bool } {
    const g = ground(s, x, z);
    return .{ .y = g.y, .landing = g.landing };
}
/// One substep of free flight: turn, bank, airspeed, climb, the floor
/// under it (trees, buildings, water) and the ceiling.
pub fn glide(s: *const Sim, c: *Craft, i: Input, w: Wings, hang: f64, sling: bool) void {
    const duration = dt;
    const m = &park.world.get().map;
    const site = ground(s, c.x, c.z);
    // A craft that cannot hover (`idle` > 0, the played Quetzalcoatlus) is
    // always flying here: it lands only through its owner's own check, so
    // low over trees or water it keeps its airspeed and can still turn.
    const air = c.y > site.y + hang + 0.4 or w.idle > 0;
    if (air) c.yaw = park.map.wrapPi(c.yaw - w.turn * i.side * duration);
    const bank = if (air) i.side * w.bank else 0;
    c.bank += (bank - c.bank) * 4 * duration;
    const speed = if (!air) 0 else if (i.forward < 0) w.idle + (w.idle - w.slow) * i.forward else w.idle + (w.fast - w.idle) * i.forward;
    const dx = speed * @sin(c.yaw) - c.vx;
    const dz = speed * @cos(c.yaw) - c.vz;
    const adjust = @min(1, (if (air) w.accel else w.ground_accel) * duration / @max(0.001, std.math.hypot(dx, dz)));
    c.vx += dx * adjust;
    c.vz += dz * adjust;
    c.climb = toward(c.climb, i.lift * if (i.lift > 0) w.rise else w.sink, w.climb_accel * duration);
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
    const x = std.math.clamp(c.x + duration * c.vx, -w.margin, edge + w.margin);
    const z = std.math.clamp(c.z + duration * c.vz, -w.margin, edge + w.margin);
    var next = ground(s, x, z);
    if ((next.obstacle or sling) and next.y + hang > c.y + 0.6 and next.y > site.y + 1) {
        next = site;
        c.vx = 0;
        c.vz = 0;
    } else {
        c.vx = (x - c.x) / duration;
        c.vz = (z - c.z) / duration;
        c.x = x;
        c.z = z;
    }
    const y = c.y + c.climb * duration;
    const floor = next.y + hang;
    const ceiling = m.water_level + 140;
    c.y = std.math.clamp(y, floor, ceiling);
    if (y <= floor) c.climb = @max(0, c.climb);
    if (y >= ceiling) c.climb = @min(0, c.climb);
}
pub fn fly(s: *Sim, e: *Entity, i: Input) void {
    const p = &s.owner;
    if (p.rotor_wait != 0) {
        p.rotor_wait -= 1;
        return;
    }
    const sling = if (s.ops.find(p.vehicle.?)) |a| a.duty.phase == .delivering else false;
    const hang: f64 = if (sling) 8.5 else 0;
    var c = Craft{ .x = e.x, .y = e.y, .z = e.z, .vx = e.vx, .vz = e.vz, .yaw = p.driver_yaw, .bank = p.steering, .climb = p.climb };
    glide(s, &c, i, .{}, hang, sling);
    e.x = c.x;
    e.y = c.y;
    e.z = c.z;
    e.vx = c.vx;
    e.vz = c.vz;
    p.driver_yaw = c.yaw;
    p.steering = c.bank;
    p.climb = c.climb;
    p.velocity = std.math.hypot(e.vx, e.vz);
}

test {
    _ = @import("drive_test.zig");
}
