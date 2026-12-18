//! Camera clearance for the owner's third-person view. A short boom may
//! fall back to the owner's eyes indoors, but must stay outside a vehicle.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const rooms = @import("../game/buildings/rooms.zig");
const chase = @import("../game/player/owner_chase.zig");
const Orbit = @import("rendering/camera.zig").Orbit;
const geo = @import("rendering/mesh.zig");
const Vec = geo.Vec;

// Inside a crew garage, a lens in open air can still see only a post or
// the outside of the shed. Look through the assigned door. The available
// angle widens as the truck backs through it. Do not change the driver's yaw.
fn crewDoor(s: *const Sim, orbit: *Orbit) void {
    const h = s.owner.vehicle orelse return;
    const e = s.population.?.registry.read(h) orelse return;
    const bay = @import("../game/player/owner_motor.zig").inBay(s, e) orelse return;
    const dx = orbit.target[0] - bay.door.x;
    const dz = orbit.target[2] - bay.door.z;
    const depth = dx * @sin(bay.heading) + dz * @cos(bay.heading);
    const outward = bay.heading + std.math.pi;
    const limit = std.math.atan2(@as(f64, 0.48), depth);
    const yaw = park.map.wrapPi(orbit.yaw - outward);
    orbit.yaw = @floatCast(outward + std.math.clamp(yaw, -limit, limit));
    // Leave the driver's head framed under the lintel and above the sill.
    const pitch = std.math.atan2(@as(f64, 0.32), depth);
    orbit.pitch = @floatCast(std.math.clamp(@as(f64, orbit.pitch), -pitch, pitch));
}

// The reserve pickup faces the open end. The inner wall of this model
// is at local X = -2.02, only 22 cm behind its bumper. Look over the
// bed, between the 2.15 m cab roof and the 2.78 m garage lintel. The
// ordinary chase is clear once its minimum boom fits beyond the door.
fn overBed(s: *const Sim, orbit: *Orbit, clearance: f32) bool {
    const h = s.survival.outpost.truck orelse return false;
    if (!h.eql(s.owner.vehicle orelse return false)) return false;
    const truck = @import("../game/survival/survival_truck.zig");
    const lot = truck.garage(s) orelse return false;
    const bay = truck.Bay.init(lot.site);
    const dx = orbit.target[0] - bay.x;
    const dz = orbit.target[2] - bay.z;
    const x = dx * bay.cs - dz * bay.sn;
    const side = dx * bay.sn + dz * bay.cs;
    if (x < -1 or x > 4.25 + clearance or @abs(side) > 2.25) return false;

    const back = std.math.atan2(-bay.cs, bay.sn);
    const yaw = std.math.clamp(park.map.wrapPi(orbit.yaw - back), -0.47, 0.47);
    const depth = @min(clearance, x + 1.67);
    const offset = std.math.clamp(depth * @tan(yaw), -2.12 - side, 2.12 - side);
    const rise = park.world.get().map.groundY(bay.x, bay.z) + 2.58 - orbit.target[1];
    const length = std.math.hypot(depth, offset);
    orbit.yaw = @floatCast(back + std.math.atan2(offset, depth));
    orbit.pitch = @floatCast(std.math.atan2(rise, length));
    orbit.distance = @floatCast(std.math.hypot(length, rise));
    return true;
}

pub fn follow(s: *const Sim, orbit: *Orbit, requested: f32, clearance: f32) void {
    if (s.owner.mode == .drive) {
        if (overBed(s, orbit, clearance)) return;
        crewDoor(s, orbit);
    }
    const head = orbit.target;
    const m = &park.world.get().map;
    const p = &s.owner;
    const mounted = p.vehicle != null;
    const start = m.cellOf(head[0], head[2]);
    const inside = rooms.current(s);
    const ray = geo.local(.{ 0, 0, 0 }, orbit.yaw, .{ 0, @sin(orbit.pitch), @cos(orbit.pitch) });
    // A parked truck starts inside its own building footprint. Follow
    // the ray through the open bay until it first reaches the street.
    var bay = mounted and m.isBuilt(start.x, start.z);
    var d: f32 = 0.2;
    while (d <= requested + 0.125) : (d += 0.125) {
        const at = geo.add(head, geo.mul(ray, d));
        if (inside) |room| {
            if (!room.contains(at[0], at[2], 0.24) or at[1] < room.origin[1] + 0.2 or at[1] > room.origin[1] + room.layout.height - 0.23) break;
            if (at[1] - room.origin[1] < 1.05 and !room.passable(at[0], at[2])) break;
            continue;
        }
        const cell = m.cellOf(at[0], at[2]);
        if (!m.inBounds(cell.x, cell.z)) continue;
        const ground = m.groundY(at[0], at[2]);
        if (@max(ground, m.water_level) + 0.16 > at[1]) break;
        if (cell.eql(start)) continue;
        if (!m.isBuilt(cell.x, cell.z)) bay = false;
        if (p.mode == .balloon) continue;
        if (at[1] < ground + 9 and m.treeAt(cell.x, cell.z) != 0) break;
        if (!bay and (mounted or p.mode == .foot) and m.isBuilt(cell.x, cell.z) and !m.isVisitorCell(cell.x, cell.z) and at[1] < ground + chase.roof(s, cell)) break;
    }
    orbit.distance = @min(d - 0.2, requested);
    if (!mounted) return;
    // The minimum distance keeps the lens out of the body. If that
    // would put it below a ridge or inside a roof, raise the lens while
    // retaining its horizontal offset and the same vehicle pivot.
    orbit.distance = @max(orbit.distance, clearance);
    const eye = geo.add(head, geo.mul(ray, orbit.distance));
    const cell = m.cellOf(eye[0], eye[2]);
    const ground = m.groundY(eye[0], eye[2]);
    const roof = if (m.isBuilt(cell.x, cell.z) and !m.isVisitorCell(cell.x, cell.z)) chase.roof(s, cell) else 0;
    const floor: f32 = @floatCast(@max(ground + roof + 0.4, @max(ground, m.water_level) + 1));
    if (eye[1] < floor) {
        const rise = floor - head[1];
        const horizontal = orbit.distance * @cos(orbit.pitch);
        orbit.distance = @max(clearance, std.math.hypot(horizontal, rise));
        orbit.pitch = std.math.atan2(rise, horizontal);
    }
}
