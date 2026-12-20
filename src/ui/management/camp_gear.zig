//! The player's own equipment meshes. The same frames place tools at the
//! camera, on the third-person figure, or on the AI owner in The Tables Turn.
const std = @import("std");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const kit = @import("../../game/survival/survival_gear.zig");
const gear = @import("../../presentation/survival.zig");
const model = @import("../../presentation/gear_model.zig");
const Library = @import("../../presentation/models.zig").Library;
const geo = @import("../../presentation/rendering/mesh.zig");
const Mat = @import("../../core/assets/model_data.zig").Mat4;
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

pub fn runner(mesh: *Mesh, models: ?*Library, s: *const Sim, at: Vec, yaw: f32) !void {
    const r = &s.scenario.runner;
    const carry = r.speed > 0;
    const pos = geo.local(at, yaw, .{ -0.14, if (carry) 1 else 0.88, 0.16 });
    const angle: f32 = if (carry) -0.5 else 0.10;
    const dir = geo.local(.{ 0, 0, 0 }, yaw, .{ 0, @sin(angle), @cos(angle) });
    try model.draw(mesh, models, pos, dir, up, model.Work.at(&s.survival.gear, s.survival.controls.weaponAlpha()), s.survival.gear.cycle >= kit.cycle_ticks - 1);
}

/// Handle angles from straight up toward the front: raised over the
/// shoulder, at the blow, and at rest. At the hip the axe hangs head down.
/// In first person it rests forward and up from the lower right of the
/// screen, so the head shows while the axe is held (Matt, 2026-12-20).
const raised: f32 = -0.7;
const struck: f32 = 1.75;
const hanging: f32 = 2.7;
const in_view: f32 = 1.35;

fn chopAngle(elapsed: ?f64, rest: f32) f32 {
    const t: f32 = @floatCast(elapsed orelse return rest);
    if (t < 0.28) {
        const k = t / 0.28;
        return rest + (raised - rest) * k * k * (3 - 2 * k);
    }
    if (t < 0.42) return raised + (struck - raised) * (t - 0.28) / 0.14;
    const k = (t - 0.42) / 0.3;
    return struck + (rest - struck) * k * k * (3 - 2 * k);
}

pub fn draw(mesh: *Mesh, models: ?*Library, ui: *const @import("../hud/hud.zig").Ui, s: *const Sim, orbit: @import("../../presentation/rendering/camera.zig").Orbit) !void {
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
    try ui.survival.fx.draw(mesh);
    if ((p.mode != .foot and !kit.lookout(s)) or p.dead or p.swimming or s.survival.life.asleep) return;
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
    const hands = sight and (p.stance == .prone or q.fx.raised > 0.02);
    const equipment = if (!first and models != null) try models.?.prepareOwner(base, yaw, p, true, .{
        .aim = if (hands) (if (p.stance == .prone) 1 else q.fx.raised) else 0,
        .recoil = if (hands) q.fx.recoil * 5 else 0,
        .chop = s.survival.controls.chop(g.axe),
    }) else null;
    if (!first and !hands) {
        if (equipment) |body| {
            try model.draw(mesh, models, body.back.at, body.back.forward, body.back.top, .{}, false);
        } else {
            const along = geo.unit(geo.local(.{ 0, 0, 0 }, yaw, .{ 0.4, 0.9, -0.04 }));
            try model.draw(mesh, models, geo.local(base, yaw, .{ -0.2, 0.78 + low, -0.20 }), along, mul(dir, -1), .{}, false);
        }
    }
    switch (q.held) {
        .rifle, .darts => {
            if (!first and !hands) return;
            const work = model.Work.at(g, s.survival.controls.weaponAlpha());
            const flash = q.fx.flash > 0 and q.held == .rifle;
            if (first) {
                const k = q.fx.raised;
                const angle = 0.04 * (1 - k) + 4 * q.fx.recoil;
                const at = add(add(add(orbit.target, mul(left, -0.16 * (1 - k))), mul(top, -0.2 + 0.166 * k)), mul(dir, -0.05 + 0.01 * k));
                try model.draw(mesh, models, at, add(mul(dir, @cos(angle)), mul(top, @sin(angle))), top, work, flash);
            } else if (equipment) |body| {
                try model.draw(mesh, models, body.held.at, body.held.forward, body.held.top, work, flash);
            } else if (p.stance == .prone) {
                try model.draw(mesh, models, geo.local(base, yaw, .{ 0.15, 0.18, 0.6 }), dir, top, work, flash);
            } else {
                const along = geo.unit(geo.local(.{ 0, 0, 0 }, yaw, .{ 0.42, 0.8, 0.28 }));
                const hip: f32 = if (p.stance == .crouch) 0.45 else 0.92;
                try model.draw(mesh, models, geo.local(base, yaw, .{ -0.18, hip, 0.2 }), along, dir, work, flash);
            }
        },
        .spear => {
            if (g.spear != .carried) return;
            const jab = s.survival.controls.jab(g.jab);
            if (equipment) |body| {
                return rod(mesh, models, add(body.fist, mul(body.facing, jab * 0.8)), body.facing);
            }
            const at = if (first) add(add(add(orbit.target, mul(left, -0.32)), mul(top, -0.36)), mul(dir, 0.5 + jab * 0.7)) else geo.local(base, yaw, .{ -0.32, 1.05 + low, 0.25 + jab * 0.8 });
            try rod(mesh, models, at, if (first) geo.unit(add(add(dir, mul(left, 0.12)), mul(top, 0.12))) else dir);
        },
        .timber => {
            if (equipment) |body| {
                const axe = body.axe;
                if (try models.?.furnishing("camp/axe", frame(cross(axe.top, axe.forward), axe.top, axe.forward, axe.at))) return;
            }
            const angle = chopAngle(s.survival.controls.chop(g.axe), if (first) in_view else hanging);
            const along = add(mul(top, @cos(angle)), mul(dir, @sin(angle)));
            const at = if (first) add(add(add(orbit.target, mul(left, -0.28)), mul(top, -0.34)), mul(dir, 0.35)) else geo.local(base, yaw, .{ -0.32, 0.91 + low, 0.15 });
            if (models) |lib| if (try lib.furnishing("camp/axe", frame(left, along, cross(left, along), at))) return;
            const head = add(at, mul(along, 0.73));
            try mesh.tube(at, head, 0.021, 0.024, 6, 0x9f7648);
            try mesh.box(head, .{ 0.04, 0.16, 0.24 }, yaw, 0x655e53);
        },
        .build => {},
    }
}

test "first person axe reaches the chopping angle at impact" {
    const t = std.testing;
    for ([_]f32{ hanging, in_view }) |rest| {
        try t.expectEqual(rest, chopAngle(null, rest));
        try t.expectApproxEqAbs(raised, chopAngle(0.28, rest), 0.0001);
        try t.expectApproxEqAbs(struck, chopAngle(0.42, rest), 0.0001);
        try t.expectApproxEqAbs(rest, chopAngle(0.72, rest), 0.0001);
    }
}

test "the resting first-person axe head is on screen" {
    // Camera space: x right, y up, z forward. The view is 70 degrees tall.
    const grip: Vec = .{ 0.28, -0.34, 0.35 };
    const along: Vec = .{ 0, @cos(in_view), @sin(in_view) };
    const head = add(grip, mul(along, 0.73));
    const half = std.math.degreesToRadians(35.0);
    try std.testing.expect(head[2] > 0.5);
    try std.testing.expect(@abs(std.math.atan2(head[1], head[2])) < half * 0.8);
    try std.testing.expect(@abs(std.math.atan2(head[0], head[2])) < half);
}
