//! The player's own equipment meshes. The same frames place tools at the
//! camera, on the third-person figure, or on the AI owner in The Tables Turn.
const std = @import("std");
const Sim = @import("../simulation.zig").Simulation;
const kit = @import("../survival_gear.zig");
const gear = @import("survival.zig");
const Owner = @import("../owner.zig").State;
const Library = @import("models.zig").Library;
const geo = @import("mesh.zig");
const Mat = @import("model_data.zig").Mat4;
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const add = geo.add;
const mul = geo.mul;
const cross = geo.cross;
const up: Vec = .{ 0, 1, 0 };

fn frame(x: Vec, y: Vec, z: Vec, origin: Vec) Mat {
    return .{
        x[0],      x[1],      x[2],      0,
        y[0],      y[1],      y[2],      0,
        z[0],      z[1],      z[2],      0,
        origin[0], origin[1], origin[2], 1,
    };
}

fn rod(mesh: *Mesh, models: ?*Library, at: Vec, dir: Vec) !void {
    const z = geo.unit(cross(dir, if (@abs(dir[1]) < 0.95) up else .{ 1, 0, 0 }));
    const y = cross(z, dir);
    if (models) |lib| if (try lib.furnishing("camp/camp_spear", frame(dir, y, z, add(at, mul(y, -0.095))))) return;
    try mesh.tube(geo.sub(at, dir), add(at, mul(dir, 0.8)), 0.022, 0.021, 6, 0x9a6b42);
    try mesh.tube(add(at, mul(dir, 0.8)), add(at, dir), 0.065, 0.003, 5, 0xe4d6bb);
}

fn gun(mesh: *Mesh, models: ?*Library, at: Vec, forward: Vec, top: Vec, kick: bool) !void {
    const x = geo.unit(cross(top, forward));
    const y = cross(forward, x);
    const tip = add(at, mul(forward, 1.12));
    const loaded = if (models) |lib| try lib.furnishing("camp/rifle_iron", frame(x, y, forward, at)) else false;
    if (!loaded) {
        try mesh.tube(add(at, mul(y, -0.09)), add(at, mul(forward, 0.63)), 0.05, 0.034, 7, 0x8e5131);
        try mesh.tube(add(at, mul(forward, 0.57)), tip, 0.025, 0.013, 7, 0x474342);
    }
    if (kick) try mesh.tube(tip, add(tip, mul(forward, 0.16)), 0.04, 0.005, 6, 0xffdf94);
}

pub fn runner(mesh: *Mesh, models: ?*Library, s: *const Sim, at: Vec, yaw: f32) !void {
    const r = &s.scenario.runner;
    const carry = r.speed > 0;
    const pos = geo.local(at, yaw, .{ -0.14, if (carry) 1 else 0.88, 0.16 });
    const angle: f32 = if (carry) -0.5 else 0.10;
    const dir = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(angle), @cos(angle) });
    try gun(mesh, models, pos, dir, up, s.survival.gear.cycle >= kit.cycle_ticks - 1);
}

fn fraction(left: u8, total: u8, alpha: f64) f32 {
    if (left == 0) return 0;
    return @floatCast((@as(f64, @floatFromInt(left)) - alpha) / @as(f64, @floatFromInt(total)));
}

pub fn draw(mesh: *Mesh, models: ?*Library, ui: *const @import("hud.zig").Ui, s: *const Sim, orbit: @import("camera.zig").Orbit) !void {
    const g = &s.survival.gear;
    const alpha = s.time.alpha();
    const p = &s.owner;
    if (g.spear == .down or g.spear == .flying) {
        const a = &g.shaft;
        const v: Vec = .{ @floatCast(a.dx), if (g.spear == .down) 0 else @floatCast(a.dy), @floatCast(a.dz) };
        const dir = if (geo.dot(v, v) > 0.00001) geo.unit(v) else Vec{ 1, 0, 0 };
        const here: Vec = .{ @floatCast(a.x), @floatCast(a.y), @floatCast(a.z) };
        try rod(mesh, models, if (g.spear == .flying) add(here, mul(v, @floatCast((alpha - 1) / 15))) else here, dir);
    }
    if (p.mode != .foot or p.dead or p.swimming or s.survival.life.asleep) return;
    const first = orbit.distance < 0.64;
    const yaw: f32 = if (first) orbit.yaw - std.math.pi else @floatCast(p.yaw);
    const pitch: f32 = if (first) -orbit.pitch else 0;
    const left: Vec = .{ @cos(yaw), 0, -@sin(yaw) };
    const dir: Vec = .{ @sin(yaw) * @cos(pitch), @sin(pitch), @cos(yaw) * @cos(pitch) };
    const top = cross(dir, left);
    const origin = p.position(alpha);
    const base: Vec = .{ @floatCast(origin[0]), @floatCast(origin[1]), @floatCast(origin[2]) };
    const q = &ui.survival;
    const low: f32 = switch (p.stance) {
        .stand => 0,
        .crouch => -0.54,
        .prone => -0.66,
    };
    const sight = q.held == .rifle or q.held == .darts;
    if (!first and (p.stance != .prone or !sight)) {
        const along = geo.unit(geo.local(.{ 0, 0, 0 }, yaw, .{ 0.4, 0.9, -0.04 }));
        try gun(mesh, models, geo.local(base, yaw, .{ -0.2, 0.78 + low, -0.20 }), along, mul(dir, -1), false);
    }
    switch (q.held) {
        .rifle, .darts => {
            if (!first and p.stance != .prone) return;
            const kick = if (q.held == .rifle) g.cycle >= kit.cycle_ticks - 1 else g.dart_cycle >= 37;
            const reload = @sin(fraction(g.reload, kit.refill_ticks, alpha) * std.math.pi);
            const angle: f32 = (if (kick) @as(f32, 0.08) else if (q.aiming) @as(f32, 0) else 0.04) - reload * 0.32;
            const pos = if (!first) geo.local(base, yaw, .{ -0.17, 0.21, 0.64 }) else add(add(add(orbit.target, mul(left, if (q.aiming) 0 else -0.16)), mul(top, if (q.aiming) -0.034 else -0.2)), mul(dir, -0.04 - if (kick) @as(f32, 0.042) else 0));
            try gun(mesh, models, pos, add(mul(dir, @cos(angle)), mul(top, @sin(angle))), top, kick);
        },
        .spear => {
            if (g.spear != .carried) return;
            const jab = @sin(fraction(g.jab, kit.swing_ticks, alpha) * std.math.pi);
            const at = if (first) add(add(add(orbit.target, mul(left, -0.32)), mul(top, -0.36)), mul(dir, 0.5 + jab * 0.7)) else geo.local(base, yaw, .{ -0.32, 1.05 + low, 0.25 + jab * 0.8 });
            try rod(mesh, models, at, if (first) geo.unit(add(add(dir, mul(left, 0.12)), mul(top, 0.12))) else dir);
        },
        .timber => {
            const swing = @sin(fraction(g.axe, kit.axe_ticks, alpha) * std.math.pi);
            const angle: f32 = if (first) 0.45 + swing * 1.05 else 2.7 - swing * 2.5;
            const along = add(mul(top, @cos(angle)), mul(dir, @sin(angle)));
            const at = if (first) add(add(add(orbit.target, mul(left, -0.30)), mul(top, -0.42)), mul(dir, 0.45)) else geo.local(base, yaw, .{ -0.32, 0.91 + low, 0.15 });
            if (models) |lib| if (try lib.furnishing("camp/axe", frame(left, along, cross(left, along), at))) return;
            const head = add(at, mul(along, 0.73));
            try mesh.tube(at, head, 0.021, 0.024, 6, 0x9f7648);
            try mesh.box(head, .{ 0.04, 0.16, 0.24 }, yaw, 0x655e53);
        },
        .build => {},
    }
}
