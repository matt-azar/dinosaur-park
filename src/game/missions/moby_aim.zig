//! Helicopter.gun_ray and Strike.ray. Both cameras aim through the same
//! terrain intersection. The effect and the hit test share one strike point.
const std = @import("std");
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const Handle = @import("../simulation/entities.zig").Handle;
const Entity = @import("../simulation/entities.zig").Entity;
const species = @import("../wildlife/wild_water.zig");
const g = park.guests;

pub const reach = 180.0;
pub const height = 10.2;
const spread = 0.9;
pub const Kind = enum { ground, giant, dinosaur, guest, staff, stock };
pub const Vec = @Vector(3, f64);
pub fn scale(x: Vec, m: f64) Vec {
    return x * @as(Vec, @splat(m));
}
pub fn dot(x: Vec, y: Vec) f64 {
    return @reduce(.Add, x * y);
}
fn direction(yaw: f64, pitch: f64) Vec {
    return .{ @sin(yaw) * @cos(pitch), @sin(pitch), @cos(yaw) * @cos(pitch) };
}
pub const Ray = @import("../wildlife/wild_target.zig").Line;
pub const Sight = struct {
    eye: Ray,
    muzzle: Ray,
    nose: Vec,
};
pub fn sight(s: *const Sim, e: *const Entity, boom: f64) Sight {
    const p = &s.owner;
    const aircraft = @import("../player/owner_ride.zig").pose(s, e, 1);
    const body = aircraft.base;
    const nose = aircraft.point(.{ 0, 0.66, 1.75 });
    const muzzle = aircraft.point(.{ 0, 0.44, 2.85 });
    const cockpit = aircraft.point(@import("../player/owner_motor.zig").pilot_eye);
    const eye: Ray = if (p.first or boom < 0.64)
        .{ .origin = cockpit, .dir = direction(p.yaw, p.pitch - aircraft.slope(p.yaw - p.driver_yaw)) }
    else blk: {
        const view = @import("../player/owner_chase.zig");
        const head = body + Vec{ 0, view.flight_height, 0 };
        const elevation = -view.flight(s, head, p.yaw, -p.chasePitch(), boom);
        const chase = head - scale(direction(p.yaw, elevation), boom);
        break :blk .{ .origin = chase, .dir = direction(p.yaw, elevation + 0.2) };
    };
    const delta = eye.at(eye.surface(reach, 1.5, 2)) - muzzle;
    const d = @sqrt(dot(delta, delta));
    return .{ .eye = eye, .muzzle = .{ .origin = muzzle, .dir = if (d < 0.0001) eye.dir else scale(delta, 1 / d) }, .nose = nose };
}

pub const Hit = struct {
    kind: Kind = .ground,
    distance: f64,
    row: usize = 0,
    person: ?Handle = null,

    fn testBall(h: *Hit, r: Ray, center: Vec, radius: f64, kind: Kind, i: usize, person: ?Handle) void {
        const t = dot(center - r.origin, r.dir);
        if (t < 0 or t >= h.distance) return;
        const delta = r.at(t) - center;
        if (dot(delta, delta) <= radius * radius) h.* = .{ .kind = kind, .distance = t, .row = i, .person = person };
    }
};

/// Moby's four overlapping volumes run from hip to snout. Count the
/// entry at the near surface, including when the helicopter is overhead.
pub fn giant(m: *const @import("moby.zig").Moby, r: Ray, limit: f64) ?f64 {
    if (!m.active() or m.mode == .dying) return null;
    const base = Vec{ m.x, park.world.get().map.heightAt(m.x, m.z), m.z };
    const along = direction(m.yaw, 0);
    const radius = height * 0.2 + spread;
    var nearest = limit;
    for (0..4) |i| {
        const k: f64 = @floatFromInt(i);
        const center = base + scale(along, (k - 1.5) * height * 0.3) + Vec{ 0, height * (0.5 + 0.1 * k), 0 };
        const t = dot(center - r.origin, r.dir);
        if (t < 0 or t > nearest + radius) continue;
        const delta = r.at(t) - center;
        const inside = radius * radius - dot(delta, delta);
        if (inside >= 0) nearest = @min(nearest, @max(0, t - @sqrt(inside)));
    }
    return if (nearest < limit) nearest else null;
}

pub fn trace(s: *Sim, r: Ray) Hit {
    var result = Hit{ .distance = r.surface(reach, 1.5, 2) };
    const b = &s.population.?.herd;
    for (b.kernel.d_live, 0..) |live, i| {
        if (live == 0) continue;
        const d = b.kernel.dinoRow(i);
        if (d.has(park.spatial.DEAD | park.spatial.GONE)) continue;
        const high = species.head(&b.plans[i], d);
        result.testBall(r, .{ d.x, d.y + 0.45 * high, d.z }, @max(d.girth, 0.35 * high) + spread * 0.5, .dinosaur, i, null);
    }
    // Interpolated guests may stand a few steps away from the path row.
    // Use the same crowd offsets as the renderer, excluding hidden riders.
    for (s.visits.parties.items) |*party| {
        for (party.people()) |person| {
            const row = person.row(&s.visitors);
            if (g.int(row[g.FLAGS]) & (g.IN_PARK | g.DEAD | g.HIDDEN) != g.IN_PARK) continue;
            const x = row[g.SX] + std.math.clamp(row[g.PTX], -0.36, 0.36);
            const z = row[g.SZ] + std.math.clamp(row[g.PTZ], -0.36, 0.36);
            result.testBall(r, .{ x, row[g.SY] + 0.9 * row[g.SCALE], z }, 0.5 + spread * 0.5, .guest, person.handle.index, person.handle);
        }
    }
    const reg = &s.population.?.registry;
    for (s.ops.actors.items) |*actor| {
        const h = actor.duty.person;
        if (h.kind != .staff) continue;
        const e = reg.read(h) orelse continue;
        if (!e.visible or e.vehicle != null) continue;
        switch (e.role) {
            .cleaner, .gardener, .surveyor, .guard => result.testBall(r, .{ e.x, e.y + 0.9, e.z }, 0.5 + spread * 0.5, .staff, h.index, h),
            else => {},
        }
    }
    // Up to one metre of slack on a slope for stock or the giant. A
    // nearer foreground actor always cuts off the test first.
    const slack: f64 = @floatFromInt(@intFromBool(result.kind == .ground));
    if (r.livestock(s, result.distance + slack, spread)) |stock| {
        result = .{ .kind = .stock, .row = stock.row, .distance = stock.distance };
    }
    const limit = result.distance + @as(f64, @floatFromInt(@intFromBool(result.kind == .ground)));
    if (giant(&s.story.moby, r, limit)) |t| result = .{ .kind = .giant, .distance = t };
    return result;
}
