//! The coast station flies in from the edge of the island. As in
//! EvacFlight, the on-screen journey is separate from the radio wait.
const std = @import("std");
const park = @import("park");
const geo = @import("mesh.zig");
const Sim = @import("../simulation.zig").Simulation;
const Entity = @import("../entities.zig").Entity;
const station = @import("../survival_outpost.zig");
const tick = @import("../clock.zig").TICK;

fn f(x: f64) f32 {
    return @floatCast(x);
}
fn rescue(mesh: *geo.Mesh, st: *const station.State, models: anytype, alpha: f64) !void {
    if (st.flight == .idle or st.flight == .called) return;
    const at = station.point(st.pad);
    const map = &park.world.get().map;
    const mid = map.cellCenter(@divTrunc(map.n, 2), @divTrunc(map.n, 2));
    const heading = if (std.math.hypot(mid.x - at.x, mid.z - at.z) > 1) std.math.atan2(mid.x - at.x, mid.z - at.z) else 0;
    var height: f64 = 0;
    var distance: f64 = 0;
    switch (st.flight) {
        .leaving => {
            const elapsed = (@as(f64, @floatFromInt(station.departure - st.timer)) + alpha) * tick;
            height = elapsed * 8;
            distance = @max(0, elapsed - 5) * 28;
        },
        .approaching => {
            const elapsed = (@as(f64, @floatFromInt(station.arrival - st.timer)) + alpha) * tick;
            distance = @max(0, 600 - elapsed * 28);
            height = @min(45, @max(0, 31 - elapsed) * 4.8);
        },
        else => {},
    }
    const x = at.x - @sin(heading) * distance;
    const z = at.z - @cos(heading) * distance;
    const y = @max(at.y, map.groundY(x, z)) + height;
    const yaw = f(heading + if (st.flight == .leaving) @as(f64, std.math.pi) else 0);
    const base = geo.Vec{ f(x), f(y), f(z) };
    const e = Entity{ .role = .helicopter, .x = x, .y = y, .z = z };
    const spin: f64 = switch (st.flight) {
        .approaching => (@as(f64, @floatFromInt(station.arrival - st.timer)) + alpha) * tick,
        .landed => 31 + 0.55 * (@as(f64, @floatFromInt(station.stay - st.timer)) + alpha) * tick,
        else => (@as(f64, @floatFromInt(station.departure - st.timer)) + alpha) * tick,
    };
    if (models != null and try models.?.vehicleAt(&e, base, yaw, spin)) return;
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
    const phase = f(@as(f64, @floatFromInt(st.timer)) + alpha) * 0.9;
    for ([_]f32{ phase, phase + @as(f32, std.math.pi) / 2 }) |turn| try mesh.box(hub, .{ 8.6, 0.05, 0.16 }, turn, 0x383a37);
}

pub fn draw(mesh: *geo.Mesh, s: *const Sim, models: anytype, alpha: f64, comptime fallback: anytype) !void {
    const st = &s.survival.outpost;
    if (st.count == 0) return;
    try rescue(mesh, st, models, alpha);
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
    const base = geo.Vec{ f(e.x - e.vx * dt), f(e.y), f(e.z - e.vz * dt) };
    const yaw = f(st.heading);
    // The baked windows on this truck are opaque. Keep the road visible
    // in first person and when the camera backs into the garage roof.
    if (s.owner.vehicle) |driving| if (driving.eql(h)) {
        if (s.owner.first or (models != null and models.?.view.distance2(base) < 3.2 * 3.2)) return;
    };
    if (models != null and try models.?.vehicle(e, base, yaw)) return;
    try fallback(.{ .mesh = mesh, .base = base, .yaw = yaw }, e, 0);
}
