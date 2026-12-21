//! The coast station flies in from the edge of the island. As in
//! EvacFlight, the on-screen journey is separate from the radio wait.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Entity = @import("../game/simulation/entities.zig").Entity;
const station = @import("../game/survival/survival_outpost.zig");
const tick = @import("../integration/clock.zig").TICK;

fn f(x: f64) f32 {
    return @floatCast(x);
}
// The integral of a linear acceleration to unit speed. Working from
// flight time keeps the pose reproducible after a save or a missed pickup.
fn ramp(seconds: f64, duration: f64) f64 {
    const t = @max(0, seconds);
    return if (t < duration) t * t / (2 * duration) else t - duration / 2;
}

const Leg = struct { distance: f64, height: f64, turn: f64, spin: f64 };

fn flight(st: *const station.State, now: u64, alpha: f64) Leg {
    // Anchor both legs to the same idle rotation. The integral of the
    // extra rotor speed is zero at touchdown and at any departure time.
    const idle = 0.55;
    const spool = 3 * (1 - idle);
    const speed: f64 = 28;
    const brake = speed / 7.0;
    var spin = (@as(f64, @floatFromInt(now)) + alpha) * tick * idle;
    var height: f64 = 0;
    var distance: f64 = 0;
    var turn: f64 = 0;
    switch (st.flight) {
        .leaving => {
            const elapsed = (@as(f64, @floatFromInt(station.departure - st.timer)) + alpha) * tick;
            spin += (1 - idle) * ramp(elapsed, spool);
            const air = elapsed - spool;
            height = @max(0, air - 0.05) * 8;
            distance = ramp(air, 2 * spool) * speed;
            const u = std.math.clamp(air / 3, 0, 1);
            turn = u * u * (3 - 2 * u) * std.math.pi;
        },
        .approaching => {
            const left = (@as(f64, @floatFromInt(st.timer)) - alpha) * tick;
            const elapsed = @max(0, @as(f64, station.arrival) * tick - left);
            spin -= (1 - idle) * ramp(left, 2 * spool);
            distance = speed * ramp(600.0 / speed + brake * 0.5 - elapsed, brake);
            height = @min(45, ramp(left, 1) * 4.8);
        },
        else => {},
    }
    return .{ .distance = distance, .height = height, .turn = turn, .spin = spin };
}

fn rescue(mesh: *geo.Mesh, s: *const Sim, models: anytype, alpha: f64) !void {
    const st = &s.survival.outpost;
    if (st.flight == .idle or st.flight == .called) return;
    const at = station.point(st.pad);
    const map = &park.world.get().map;
    const mid = map.cellCenter(@divTrunc(map.n, 2), @divTrunc(map.n, 2));
    const heading = if (std.math.hypot(mid.x - at.x, mid.z - at.z) > 1) std.math.atan2(mid.x - at.x, mid.z - at.z) else 0;
    const leg = flight(st, s.time.tick, alpha);
    const distance = leg.distance;
    const height = leg.height;
    const turn = leg.turn;
    const spin = leg.spin;
    const x = at.x - @sin(heading) * distance;
    const z = at.z - @cos(heading) * distance;
    const y = @max(at.y + height, map.groundY(x, z) + @min(height, 6));
    const yaw = f(heading + turn);
    const base = geo.Vec{ f(x), f(y), f(z) };
    const e = Entity{ .role = .helicopter, .x = x, .y = y, .z = z };
    if (models != null and try models.?.vehicleAt(&e, base, yaw, .{ .spin = spin })) return;
    // Model-free builds have the same boarding point and a moving rotor.
    try mesh.ellipsoid(geo.local(base, yaw, .{ 0, 1.3, 0 }), .{ 2.1, 2.3, 4.5 }, yaw, 12, 6, 0xa34537);
    try mesh.ellipsoid(geo.local(base, yaw, .{ 0, 1.65, 0.9 }), .{ 2, 1.4, 2.9 }, yaw, 12, 6, 0x476c76);
    const tip = geo.local(base, yaw, .{ 0, 2.15, -5.35 });
    try mesh.tube(geo.local(base, yaw, .{ 0, 1.5, -1 }), tip, 0.5, 0.16, 8, 0xe7dbba);
    try mesh.box(tip, .{ 0.16, 1.75, 0.5 }, yaw, 0xac4738);
    for ([_]f32{ -0.83, 0.83 }) |side| {
        try mesh.box(geo.local(base, yaw, .{ side, 0.1, 0 }), .{ 0.15, 0.2, 3.7 }, yaw, 0x343e3d);
        try mesh.box(geo.local(base, yaw, .{ side, 0.56, 0 }), .{ 0.18, 1.1, 1.6 }, yaw, 0x41494a);
    }
    const hub = geo.local(base, yaw, .{ 0, 3.1, -0.64 });
    try mesh.tube(geo.local(base, yaw, .{ 0, 2, -0.64 }), hub, 0.16, 0.11, 6, 0x353d3f);
    const phase = yaw + f(@mod(spin * 38, std.math.tau));
    for ([_]f32{ phase, phase + @as(f32, std.math.pi) / 2 }) |heading_angle| try mesh.box(hub, .{ 8.6, 0.05, 0.16 }, heading_angle, 0x383a37);
}

pub fn draw(mesh: *geo.Mesh, s: *const Sim, models: anytype, alpha: f64, comptime fallback: anytype) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    try rescue(mesh, s, models, alpha);
    for (st.list()) |site| {
        const cell = site.crate orelse continue;
        const loc = s.buildings.get(site.lot).?.site;
        const at = station.point(cell);
        const base = geo.Vec{ f(at.x), f(at.y), f(at.z) };
        const yaw = @as(f32, @floatFromInt(loc.rotation)) * (std.math.pi / 2.0) + 0.3;
        if (models != null and try models.?.crate(base, yaw)) continue;
        try mesh.box(geo.add(base, .{ 0, 0.25, 0 }), .{ 1, 0.5, 0.6 }, yaw, 0x515737);
        for ([_]f32{ -0.31, 0.31 }) |x| try mesh.box(geo.local(base, yaw, .{ x, 0.26, 0 }), .{ 0.06, 0.52, 0.62 }, yaw, 0x353b2b);
    }
    const h = st.truck orelse return;
    const e = s.population.?.registry.read(h) orelse return;
    const dt = (1 - alpha) * tick;
    var base = geo.Vec{ f(e.x - e.vx * dt), f(e.y), f(e.z - e.vz * dt) };
    var yaw = f(st.heading);
    const aboard = s.owner.vehicle != null and s.owner.vehicle.?.eql(h);
    var tilt = @import("cockpit.zig").Tilt{};
    if (aboard) {
        const body = @import("../game/player/owner_ride.zig").pose(s, e, alpha);
        tilt = .of(body);
        base = .{ f(body.base[0]), f(body.base[1]), f(body.base[2]) };
        yaw = f(body.yaw);
    }
    const inside = aboard and (s.owner.first or (models != null and models.?.in_cab));
    const furnished = inside or (models != null and models.?.furnishedCab(e.role, base));
    if (models != null and try models.?.vehicleAt(e, base, yaw, .{ .cab = inside, .pitch = tilt.pitch, .roll = tilt.roll, .handle = h, .steering = if (aboard) s.owner.steering else null })) {
        if (furnished) try @import("cockpit.zig").drawModeled(mesh, models.?, e.role, tilt.matrix(base, yaw), if (aboard) f(s.owner.steering) else 0, if (aboard) f(s.owner.velocity) else 0, inside);
        return;
    }
    if (inside) return;
    try fallback(.{ .mesh = mesh, .base = base, .yaw = yaw }, e, 0);
}

test "field parity rescue flight tracks the 600 m approach, idle rotor and accelerating climb" {
    const t = std.testing;
    var st = station.State{ .flight = .approaching, .timer = station.arrival };
    const far = flight(&st, 0, 0);
    try t.expectApproxEqAbs(600, far.distance, 0.001);
    try t.expectEqual(45, far.height);
    st.timer -= 300;
    const braking = flight(&st, 300, 0);
    try t.expectApproxEqAbs(42.90, braking.distance, 2);
    st.timer = 1;
    const down = flight(&st, station.arrival - 1, 1);
    try t.expectEqual(0, down.height);
    try t.expectEqual(0, down.distance);
    st.flight = .landed;
    st.timer = station.stay;
    const landed = flight(&st, station.arrival, 0);
    try t.expectApproxEqAbs(down.spin, landed.spin, 1e-9);
    const idle = flight(&st, station.arrival + 15, 0);
    try t.expectApproxEqAbs(0.55, idle.spin - landed.spin, 1e-9);
    st.flight = .leaving;
    st.timer = station.departure - 60;
    const outbound = flight(&st, station.arrival + 75, 0);
    try t.expectApproxEqAbs(36.405, outbound.distance, 0.1);
    try t.expectApproxEqAbs(20.8, outbound.height, 0.1);
    st.timer = 1;
    const gone = flight(&st, station.arrival + station.departure + 14, 1);
    try t.expect(gone.height > 140 and gone.distance > 440);
    try t.expectApproxEqAbs(std.math.pi, gone.turn, 1e-9);
}
