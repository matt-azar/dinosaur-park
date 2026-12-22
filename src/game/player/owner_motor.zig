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
const thermals = @import("../../world/thermals.zig");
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
/// The helicopter treats every built cell as 9 m tall and a tree as a
/// 10 m wall. A wing (`Glider`) flies through tree crowns and meets a
/// building only up to its drawn roof (Matt, 2026-12-20: "trees aren't an
/// obstacle", no invisible obstacles).
fn ground(s: *const Sim, x: f64, z: f64) Ground {
    return groundFor(s, x, z, false);
}
fn groundFor(s: *const Sim, x: f64, z: f64, wing: bool) Ground {
    const m = &park.world.get().map;
    const c = m.cellOf(x, z);
    if (!m.inBounds(c.x, c.z)) return .{ .y = m.water_level + 1 };
    const y = m.groundY(x, z);
    if (m.isBuilt(c.x, c.z)) {
        if (s.buildings.at(s.catalog.?.data(), @intCast(c.x), @intCast(c.z))) |id| {
            if (s.buildings.get(id).?.definition(s.catalog.?.data()).kind == .helipad) return .{ .y = y + 0.3, .landing = true };
            if (wing) return .{ .y = y + @import("owner_chase.zig").roofHeight(s, id), .obstacle = true };
        }
        if (!wing) return .{ .y = y + 9, .obstacle = true };
    }
    if (m.tree[m.index(c.x, c.z)] != 0 and !wing) return .{ .y = y + 10, .obstacle = true };
    if (m.isWater(c.x, c.z)) return .{ .y = @max(m.levelAt(c.x, c.z), y) + 1 };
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
    /// A fixed wing that cannot hover flies by `Glider` instead of the
    /// helicopter's figures above (Matt, 2026-12-20: "real glider physics").
    glider: ?Glider = null,
};
/// Fixed-wing flight of a point mass: lift and drag from airspeed, lift
/// tilted by the bank turns it, gravity trades height for speed, and
/// flapping is thrust limited by the animal's power. Figures are for a
/// Quetzalcoatlus northropi of 250 kg with 10 m of span and about 10 m²
/// of wing (estimates by Witton and Habib, 2010): best glide about 15 to 1
/// near 22 m/s, sinking 1.5 m/s, stalling near 16 m/s.
pub const Glider = struct {
    mass: f64 = 250,
    area: f64 = 10,
    span: f64 = 10,
    /// Lift coefficients: the most the wing gives, trimmed for best glide
    /// with no input, full forward (nose down, fast) and full back (slow).
    cl_max: f64 = 1.5,
    cl_trim: f64 = 0.84,
    cl_fast: f64 = 0.35,
    cl_slow: f64 = 1.4,
    /// Drag with no lift, and the span efficiency for drag due to lift.
    cd0: f64 = 0.028,
    efficiency: f64 = 0.8,
    /// Descend folds the wings: most of the lift goes and drag rises
    /// (membrane slack, legs down), so it drops at about 16 m/s, steeply.
    /// Matt (2026-12-20): C descends fast, not just a nose-down glide (it
    /// spilled only 30% of its lift and sank 4 to 7 m/s).
    brake_cd: f64 = 1.2,
    brake_cl: f64 = 0.2,
    /// Near the floor, Descend lets it sink no faster than this much plus
    /// `flare_rate` per meter of height left: it beats its wings against
    /// the drop and comes down softly. The most it brakes, in g.
    flare_floor: f64 = 2,
    flare_rate: f64 = 1.2,
    flare_g: f64 = 2,
    /// Flapping: the most thrust (newtons), the power it can keep up in
    /// cruise and the burst it gives near stall (watts). Slow, the
    /// downstroke also bears up part of its weight: the thrust tilts up by
    /// as much as `heave` (radians). Power is spent over no less than
    /// `power_floor` m/s, so it cannot hang in the air on cruise power.
    /// Matt (2026-12-20): with 3,000 N and 16 kW it could not take off; it
    /// fell back after the leap and needed some 90 m of open ground.
    thrust: f64 = 5000,
    power: f64 = 8000,
    burst: f64 = 24000,
    heave: f64 = 1.2,
    power_floor: f64 = 4,
    /// Share of the burst it has whatever its speed: 1 during the
    /// climb-out after a takeoff, set by the flyer (`played_flight`).
    launch: f64 = 0,
    /// Bank at full stick (radians), how fast it rolls, and the most load
    /// the wings take, in g.
    max_bank: f64 = 0.8,
    /// How strongly it steadies its glide path against porpoising (the
    /// phugoid), as a flying animal or a pilot does: lift eased while
    /// climbing, added while sinking.
    damping: f64 = 1.2,
    roll_rate: f64 = 1.4,
    load: f64 = 2.5,

    pub const gravity = 9.81;
    pub const air_density = 1.225;
    /// Lowest airspeed it can hold level flight at.
    pub fn stall(gl: Glider) f64 {
        return @sqrt(2 * gl.mass * gravity / (air_density * gl.area * gl.cl_max));
    }
    /// Sink rate and airspeed in a steady straight glide at a lift coefficient.
    pub fn steady(gl: Glider, cl: f64) struct { speed: f64, sink: f64 } {
        const speed = @sqrt(2 * gl.mass * gravity / (air_density * gl.area * cl));
        return .{ .speed = speed, .sink = speed * gl.drag(cl, 0) / cl };
    }
    fn drag(gl: Glider, cl: f64, brake: f64) f64 {
        const aspect = gl.span * gl.span / gl.area;
        return gl.cd0 + brake * gl.brake_cd + cl * cl / (pi * gl.efficiency * aspect);
    }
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
    /// Joules flapped (`Glider`), added up for its energy.
    work: f64 = 0,
};
/// The floor a flyer can come down to here and whether it may land.
pub fn floorAt(s: *const Sim, x: f64, z: f64) struct { y: f64, landing: bool } {
    const g = groundFor(s, x, z, true);
    return .{ .y = g.y, .landing = g.landing };
}
/// One substep of free flight: turn, bank, airspeed, climb, the floor
/// under it (trees, buildings, water) and the ceiling.
pub fn glide(s: *const Sim, c: *Craft, i: Input, w: Wings, hang: f64, sling: bool) void {
    if (w.glider) |gl| return soar(s, c, i, w, gl);
    const duration = dt;
    const m = &park.world.get().map;
    const site = ground(s, c.x, c.z);
    const air = c.y > site.y + hang + 0.4;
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
/// One substep of `Glider` flight. W/S set the lift coefficient (pitch),
/// A/D the bank, Climb flaps, Descend spills lift. `climb` is the vertical
/// airspeed, so the velocity (vx, climb, vz) is the whole state, and the
/// heading follows it.
fn soar(s: *const Sim, c: *Craft, i: Input, w: Wings, gl: Glider) void {
    const g = Glider.gravity;
    const m = &park.world.get().map;
    c.bank = toward(c.bank, i.side * gl.max_bank, gl.roll_rate * dt);
    var v = @Vector(3, f64){ c.vx, c.climb, c.vz };
    // It flies through the air, which rises in a thermal: lift and drag
    // come from the airspeed, not the speed over the ground.
    const updraft = thermals.rising(m, sky(s), c.x, c.y, c.z);
    const air = v - @Vector(3, f64){ 0, updraft, 0 };
    const speed = @max(0.5, @sqrt(@reduce(.Add, air * air)));
    const along = air / @as(@Vector(3, f64), @splat(speed));
    const pitch = std.math.clamp(i.forward, -1, 1);
    const brake = std.math.clamp(-i.lift, 0, 1);
    var cl = if (pitch >= 0) gl.cl_trim + (gl.cl_fast - gl.cl_trim) * pitch else gl.cl_trim + (gl.cl_slow - gl.cl_trim) * -pitch;
    const flap = std.math.clamp(i.lift, 0, 1);
    // Flapping, it holds its wings at a high angle. Pushed forward it
    // flattens them only halfway, and not at all near stall, so forward
    // and Climb together still climb.
    // Tired wings (`flap` below 1) hold it in proportion.
    if (flap > 0) {
        const level = cl;
        if (pitch <= 0) {
            cl = @max(cl, gl.cl_slow);
        } else {
            const low = std.math.clamp((1.3 * gl.stall() - speed) / (0.3 * gl.stall()), 0, 1);
            const half = (gl.cl_trim + gl.cl_fast) / 2;
            cl = @max(cl, half + (gl.cl_slow - half) * low);
        }
        cl = level + (cl - level) * flap;
    }
    // In a bank it pulls up to keep the vertical share of its lift.
    cl /= @max(0.5, @cos(c.bank));
    cl *= std.math.clamp(1 - gl.damping * along[1], 0.5, 1.6);
    cl = @min(cl, gl.cl_max) * (1 - (1 - gl.brake_cl) * brake);
    const pressure = 0.5 * Glider.air_density * speed * speed * gl.area;
    const lift = @min(pressure * cl, gl.load * gl.mass * g);
    const drag = pressure * gl.drag(cl, brake);
    const slow = std.math.clamp(1 - speed / gl.stall(), 0, 1);
    const thrust = flap * @min(gl.thrust, (gl.power + (gl.burst - gl.power) * @max(slow, gl.launch)) / @max(speed, gl.power_floor));
    c.work += thrust * @max(speed, gl.power_floor) * dt;
    const heave = gl.heave * slow;
    // Lift is square to the airflow, tilted toward the bank. The right
    // hand side turns the heading down, as the helicopter's stick does.
    var up = @Vector(3, f64){ -along[1] * along[0], 1 - along[1] * along[1], -along[1] * along[2] };
    const up_len = @sqrt(@reduce(.Add, up * up));
    up = if (up_len > 1e-6) up / @as(@Vector(3, f64), @splat(up_len)) else .{ 0, 0, 1 };
    const right = @Vector(3, f64){ along[1] * up[2] - along[2] * up[1], along[2] * up[0] - along[0] * up[2], along[0] * up[1] - along[1] * up[0] };
    const lift_dir = up * @as(@Vector(3, f64), @splat(@cos(c.bank))) + right * @as(@Vector(3, f64), @splat(@sin(c.bank)));
    const push = along * @as(@Vector(3, f64), @splat(@cos(heave))) + up * @as(@Vector(3, f64), @splat(@sin(heave)));
    const force = lift_dir * @as(@Vector(3, f64), @splat(lift)) - along * @as(@Vector(3, f64), @splat(drag)) + push * @as(@Vector(3, f64), @splat(thrust));
    v += (force / @as(@Vector(3, f64), @splat(gl.mass)) - @Vector(3, f64){ 0, g, 0 }) * @as(@Vector(3, f64), @splat(dt));
    if (brake > 0) {
        const left = @max(0, c.y - groundFor(s, c.x, c.z, true).y);
        const most = gl.flare_floor + gl.flare_rate * left;
        if (v[1] < -most) v[1] = @min(-most, v[1] + gl.flare_g * g * dt);
    }
    if (std.math.hypot(v[0], v[2]) > 0.5) c.yaw = std.math.atan2(v[0], v[2]);
    const edge = @as(f64, @floatFromInt(m.n)) * m.cellSize();
    const x = std.math.clamp(c.x + dt * v[0], -w.margin, edge + w.margin);
    const z = std.math.clamp(c.z + dt * v[2], -w.margin, edge + w.margin);
    // At the map's edge it keeps its airspeed and turns along it, and in a
    // corner it turns back.
    const along_edge = std.math.hypot(v[0], v[2]);
    const at_x = x != c.x + dt * v[0];
    const at_z = z != c.z + dt * v[2];
    if (at_x and at_z) {
        v = .{ -v[0], v[1], -v[2] };
    } else if (at_x) {
        // Along the edge the way it was going, or away from the corner.
        const way = if (v[2] != 0) v[2] > 0 else z < edge / 2;
        v = .{ 0, v[1], if (way) along_edge else -along_edge };
    } else if (at_z) {
        const way = if (v[0] != 0) v[0] > 0 else x < edge / 2;
        v = .{ if (way) along_edge else -along_edge, v[1], 0 };
    }
    const site = groundFor(s, c.x, c.z, true);
    const pass = struct {
        fn at(sim: *const Sim, cx: f64, cy: f64, cz: f64, from: Ground) ?Ground {
            const here = groundFor(sim, cx, cz, true);
            return if (here.obstacle and here.y > cy + 0.6 and here.y > from.y + 1) null else here;
        }
    }.at;
    var next = site;
    if (pass(s, x, c.y, z, site)) |open| {
        next = open;
        c.x = x;
        c.z = z;
    } else if (pass(s, x, c.y, c.z, site)) |open| {
        // Against a wall it glances off and slides along it, keeping its
        // speed, rather than stopping dead.
        next = open;
        c.x = x;
        v = .{ std.math.copysign(along_edge, v[0]), v[1], 0 };
    } else if (pass(s, c.x, c.y, z, site)) |open| {
        next = open;
        c.z = z;
        v = .{ 0, v[1], std.math.copysign(along_edge, v[2]) };
    } else {
        // Square into a corner: it turns back.
        v = .{ -v[0], @min(v[1], 0), -v[2] };
    }
    c.vx = v[0];
    c.vz = v[2];
    const y = c.y + v[1] * dt;
    const ceiling = m.water_level + 140;
    c.y = std.math.clamp(y, next.y, ceiling);
    c.climb = if (y <= next.y) @max(0, v[1]) else if (y >= ceiling) @min(0, v[1]) else v[1];
}
/// The hour, weather and clock that drive thermals (`world/thermals.zig`).
/// The wind is the one the animals smell by (`hunting_owner.wind`).
pub fn sky(s: *const Sim) thermals.Sky {
    const w = @import("../dinosaurs/hunting_owner.zig").wind(s);
    return .{
        .day_fraction = if (s.population) |p| p.herd.ecology.day_fraction else 0.5,
        .weather = s.forecast,
        .seconds = @as(f64, @floatFromInt(s.time.tick)) / @as(f64, @floatFromInt(@import("../../integration/clock.zig").HZ)),
        .wind_x = w.x * w.strength * thermals.wind_speed,
        .wind_z = w.z * w.strength * thermals.wind_speed,
    };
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
