//! Short-lived effects tied to simulation time. Pausing or repeating a
//! draw keeps the wave, airborne drops and fish in the same place.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const geo = @import("rendering/mesh.zig");
const ai = @import("../game/dinosaurs/behavior.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const tau = 2 * std.math.pi;

fn f(x: f64) f32 {
    return @floatCast(x);
}
fn wave(mesh: *Mesh, at: Vec, phase: f32, radius: f32, tint: u32) !void {
    // A broken edge lets the underlying water show between glints.
    const r = (0.12 + phase * 0.88) * radius;
    const outer = r + (0.04 - 0.034 * phase) * radius;
    for (0..14) |i| {
        if (i % 4 == 0) continue;
        const a = @as(f32, @floatFromInt(i)) * tau / 14;
        const b = a + 0.43;
        const p = geo.local(at, a, .{ 0, 0, r });
        const q = geo.local(at, b, .{ 0, 0, outer });
        try mesh.tri(p, geo.local(at, a, .{ 0, 0, outer }), q, tint);
        try mesh.tri(p, q, geo.local(at, b, .{ 0, 0, r }), tint);
    }
}
fn spray(mesh: *Mesh, position: Vec, age: f32, power: f32, dust: bool) !void {
    if (age >= 0.8 or age < 0) return;
    const at = if (dust) position else Vec{ position[0], f(park.world.get().map.water_level) + 0.035, position[2] };
    if (!dust) try wave(mesh, at, age / 0.8, 1.3 * power, 0x9accc1);
    for (0..8) |i| {
        const seed: f32 = @floatFromInt(i);
        const t = age - seed * 0.011;
        if (t < 0) continue;
        const height = t * ((1.5 + 0.85 * @cos(seed * 2.8)) * @sqrt(power) - 4.9 * t);
        if (height <= 0) continue;
        const radius = power * (0.065 + t * (1.4 + 0.34 * @sin(seed)));
        const pos = geo.local(at, seed * 2.39996, .{ 0, height, radius });
        const size = @min(0.12, 0.037 * power * (1 - t));
        const tint: u32 = if (dust) (if (i % 2 == 0) 0x99764d else 0x8f6646) else if (i % 2 == 0) 0xb3dfe2 else 0xe3f2e8;
        try mesh.box(pos, .{ size, size * 1.7, size }, seed, tint);
    }
}

/// One wriggling fish. The center is a joint from the current skin palette.
fn fish(mesh: *Mesh, center: Vec, yaw: f32, growth: f32, age: f32) !void {
    const wiggle = @sin((1.1 - age) * 24);
    const size = growth * (1 - 0.9 * std.math.clamp((age - 0.92) / 0.18, 0, 1));
    const tail = geo.local(center, yaw, geo.mul(.{ -0.47, -0.13 * wiggle, 0.05 * wiggle }, size));
    const head = geo.local(center, yaw, geo.mul(.{ 0.44, 0.1 * wiggle, -0.03 * wiggle }, size));
    try mesh.tube(tail, center, 0.032 * size, 0.14 * size, 6, 0x709998);
    try mesh.tube(center, head, 0.14 * size, 0.055 * size, 6, 0xb0ccca);
    const upper = geo.local(tail, yaw, geo.mul(.{ -0.2, 0.14, 0.06 * wiggle }, size));
    const lower = geo.local(tail, yaw, geo.mul(.{ -0.2, -0.14, 0.06 * wiggle }, size));
    try mesh.tri(tail, upper, lower, 0x40676b);
    try mesh.tri(tail, lower, upper, 0x40676b);
    for ([_]f32{ -1, 1 }) |side| {
        const dot = geo.local(head, yaw, geo.mul(.{ -0.074, 0.026, side * 0.06 }, size));
        try mesh.ellipsoid(dot, @splat(0.045 * size), yaw, 5, 3, 0x1c2927);
    }
}

pub fn swimmer(mesh: *Mesh, s: *const Sim, a: *const park.animals.Stock) !void {
    if (a.speed < 0.2 or !@import("../game/dinosaurs/animal_control.zig").swimming(a)) return;
    const at = geo.between(.{ a.px, a.py, a.pz }, .{ a.x, a.y, a.z }, s.time.alpha());
    const seconds = (@as(f64, @floatFromInt(s.time.tick)) + s.time.alpha()) / 15;
    const age = f(@mod(seconds, 0.65));
    const p = geo.local(at, f(a.heading), .{ 0, 0, -age * f(a.speed) });
    try wave(mesh, .{ p[0], f(park.world.get().map.water_level) + 0.035, p[2] }, age / 0.65, 0.81, 0xbcdfdc);
}

pub fn animal(mesh: *Mesh, s: *const Sim, i: usize, base: Vec, yaw: f32, muzzle: ?Vec, seconds: f64) !void {
    const b = &s.population.?.herd;
    const p = &b.plans[i];
    const d = b.kernel.dinoRow(i);
    const w = &p.wild;
    const state = ai.state(d);
    const last = w.water.catch_tick;
    const caught = w.water.catch_kg > 0 and last <= s.time.tick and s.time.tick - last < 18;
    if (!caught and state != .drink and state != .spar and !@import("../game/wildlife/wild_water.zig").moving(d)) return;
    if (d.has(park.spatial.DEAD | park.spatial.CARRIED)) return;
    const m = &park.world.get().map;
    const species = &s.catalog.?.data().species[w.species];
    const ratio = f(p.growth.build * (0.4 + 0.6 * d.growth));
    const size = f(p.growth.scale) * ratio;
    const bulk = std.math.clamp(size * @max(0.7, species.bulk), 0.35, 2.6);
    const at = m.cellOf(base[0], base[2]);
    const wet = m.isWater(at.x, at.z);
    const reach = @max(0.36, f(d.head_front) * 0.8);
    const jaw = muzzle orelse geo.local(base, yaw, .{ 0, f(d.girth) * 0.5, reach });
    if (caught) {
        const age = f((@as(f64, @floatFromInt(s.time.tick - last)) + s.time.alpha()) / 15);
        const pos = if (wet) base else if (w.food_cell >= 0) blk: {
            const cell: i64 = w.food_cell;
            const pt = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
            break :blk Vec{ f(pt.x), f(pt.y), f(pt.z) };
        } else jaw;
        try spray(mesh, pos, age, size * @as(f32, if (wet) 1 else 0.6), false);
        if (age < 1.1) try fish(mesh, jaw, yaw, size, age);
        return;
    }
    const offset = @mod(d.number * 0.378, 0.55);
    if (state == .spar) {
        const contact = geo.local(base, yaw, .{ 0, 0.08, reach });
        try spray(mesh, contact, f(@mod(seconds + offset, 0.72)), bulk * 0.72, true);
    } else if (state == .drink) {
        const cell = m.cellOf(jaw[0], jaw[2]);
        if (m.inBounds(cell.x, cell.z) and m.isWater(cell.x, cell.z)) {
            try spray(mesh, jaw, f(@mod(seconds + offset, 0.84)), bulk * 0.5, false);
        }
    } else if (wet and @abs(d.speed) > 0.3) {
        const age = f(@mod(seconds + offset, 0.55));
        const pos = geo.local(base, yaw, .{ 0, 0, -age * @min(3.5, f(d.speed)) });
        if (state == .swim or state == .return_bank) {
            try wave(mesh, .{ pos[0], f(m.water_level) + 0.033, pos[2] }, age / 0.55, bulk * 1.2, 0x93c0bc);
        } else {
            try spray(mesh, pos, age, bulk * 0.6, false);
        }
    }
}
