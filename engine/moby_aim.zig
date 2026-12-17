//! Helicopter.gun_ray and Strike.ray. Both cameras aim through the same
//! terrain intersection. The effect and the hit test share one strike point.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const Handle = @import("entities.zig").Handle;
const Entity = @import("entities.zig").Entity;
const species = @import("wild_water.zig");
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
pub const Ray = struct {
    origin: Vec,
    dir: Vec,

    pub fn at(r: Ray, d: f64) Vec {
        return r.origin + scale(r.dir, d);
    }
    pub fn surface(r: Ray) f64 {
        const map = &park.world.get().map;
        var d: f64 = 2;
        while (d <= reach) : (d += 1.5) {
            const p = r.at(d);
            if (p[1] <= @max(map.water_level, map.heightAt(p[0], p[2]))) return d;
        }
        return reach;
    }
};
pub const Sight = struct {
    eye: Ray,
    muzzle: Ray,
    nose: Vec,
};
pub fn sight(s: *const Sim, e: *const Entity, boom: f64) Sight {
    const p = &s.owner;
    const body = Vec{ e.x, e.y, e.z };
    const ahead = direction(p.driver_yaw, 0);
    const nose = body + scale(ahead, 1.75) + Vec{ 0, 0.66, 0 };
    const muzzle = nose + scale(ahead, 1.1) - Vec{ 0, 0.22, 0 };
    const cockpit = body + scale(ahead, 1.35) + Vec{ 0, 1.72, 0 };
    const elevation = std.math.clamp(p.pitch - 0.22, -1.47, 1.32);
    const chase = body + Vec{ 0, 1.5, 0 } - scale(direction(p.yaw, elevation), boom);
    const eye: Ray = if (p.first or boom < 0.64)
        .{ .origin = cockpit, .dir = direction(p.yaw, p.pitch) }
    else
        .{ .origin = chase, .dir = direction(p.yaw, elevation + 0.2) };
    const delta = eye.at(eye.surface()) - muzzle;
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
    var result = Hit{ .distance = r.surface() };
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
    const stock = b.kernel.stockPick(r.origin, r.dir, result.distance + @as(f64, @floatFromInt(@intFromBool(result.kind == .ground))), spread, true);
    if (stock >= 0) {
        const a = b.kernel.stockRow(@intCast(stock));
        result = .{ .kind = .stock, .row = @intCast(stock), .distance = @max(0, dot(Vec{ a.x, a.y, a.z } - r.origin, r.dir)) };
    }
    const limit = result.distance + @as(f64, @floatFromInt(@intFromBool(result.kind == .ground)));
    if (giant(&s.story.moby, r, limit)) |t| result = .{ .kind = .giant, .distance = t };
    return result;
}
