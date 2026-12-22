//! The minigun, reticle and the white rex health bar all follow the last
//! fixed-step result. Drawing them does not advance a gun or a timer.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const gunner = @import("../game/missions/moby_gun.zig");
const aim = @import("../game/missions/moby_aim.zig");
const Orbit = @import("rendering/camera.zig").Orbit;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Canvas = @import("../ui/hud/hud.zig").Canvas;
const HZ = @import("../integration/clock.zig").HZ;
const Text = []const u8;
const print = std.fmt.bufPrint;
const pi: f32 = std.math.pi;

fn vector(v: aim.Vec) Vec {
    return .{ @floatCast(v[0]), @floatCast(v[1]), @floatCast(v[2]) };
}

/// A model transform: origin and the model's x, y and z axes in the world.
fn frame(origin: Vec, x: Vec, y: Vec, z: Vec) [16]f32 {
    return .{ x[0], x[1], x[2], 0, y[0], y[1], y[2], 0, z[0], z[1], z[2], 0, origin[0], origin[1], origin[2], 1 };
}

/// The Blender gun (tools/blender/props/shapes_gear.py minigun_*): the mount
/// turned to the gun's heading, the body along the aim, and the barrel
/// cluster turned `spin` about the aim. False without the models, and the
/// caller draws the code gun. `models` is the optional model Library
/// (anytype, see docs/handoffs/standins-audit.md).
fn modeled(models: anytype, swivel: Vec, axis: Vec, right: Vec, up: Vec, spin: f32) !bool {
    const lib = models orelse return false;
    // Model x is the gun's left, so x, y (up) and z (the aim) turn right-handed.
    if (!try lib.furnishing("camp/minigun_body", frame(swivel, geo.mul(right, -1), up, axis))) return false;
    const level = Vec{ axis[0], 0, axis[2] };
    const heading = if (geo.dot(level, level) > 1e-4) geo.unit(level) else geo.unit(geo.cross(.{ 0, 1, 0 }, right));
    _ = try lib.furnishing("camp/minigun_mount", frame(swivel, geo.cross(.{ 0, 1, 0 }, heading), .{ 0, 1, 0 }, heading));
    const turned = geo.add(geo.mul(right, @cos(spin)), geo.mul(up, @sin(spin)));
    const lifted = geo.sub(geo.mul(up, @cos(spin)), geo.mul(right, @sin(spin)));
    _ = try lib.furnishing("camp/minigun_barrels", frame(swivel, geo.mul(turned, -1), lifted, axis));
    return true;
}

pub fn world(mesh: *Mesh, models: anytype, s: *const Sim, orbit: Orbit) !void {
    const e = gunner.pilot(s) orelse return;
    const g = &s.story.gun;
    const sight = aim.sight(s, e, orbit.distance);
    const secs: f32 = @floatCast((@as(f64, @floatFromInt(s.time.tick % (120 * HZ))) + s.time.alpha()) / HZ);
    // The rendered craft is interpolated between game steps.
    const shift = geo.sub(@import("residents.zig").dutyPosition(e, s.time.alpha()), .{ @floatCast(e.x), @floatCast(e.y), @floatCast(e.z) });
    const swivel = geo.add(geo.add(vector(sight.nose), shift), .{ 0, -0.22, 0 });
    const axis = if (g.armed) vector(sight.muzzle.dir) else geo.local(.{ 0, 0, 0 }, @floatCast(s.owner.driver_yaw), .{ 0, 0, 1 });
    const right = geo.unit(geo.cross(axis, if (@abs(axis[1]) < 0.99) .{ 0, 1, 0 } else .{ 1, 0, 0 }));
    const up = geo.cross(right, axis);
    var tip = geo.add(swivel, geo.mul(axis, 1.1));
    const spin = if (g.firing) 40 * secs else 0;
    if (orbit.distance > 0) {
        if (!try modeled(models, swivel, axis, right, up, spin)) {
            try mesh.tube(swivel, geo.add(swivel, .{ 0, 0.38, 0 }), 0.09, 0.09, 8, 0x929798);
            try mesh.tube(geo.sub(swivel, geo.mul(axis, 0.33)), geo.add(swivel, geo.mul(axis, 0.15)), 0.13, 0.12, 8, 0x575e5f);
            const motor = geo.add(swivel, geo.mul(right, 0.19));
            try mesh.tube(geo.sub(motor, geo.mul(axis, 0.27)), geo.add(motor, geo.mul(axis, 0.1)), 0.1, 0.09, 6, 0x5f6c52);
            for (0..6) |i| {
                const a = pi * @as(f32, @floatFromInt(i)) / 3 + spin;
                const start = geo.add(swivel, geo.add(geo.mul(right, 0.0675 * @cos(a)), geo.mul(up, 0.0675 * @sin(a))));
                try mesh.tube(start, geo.add(start, geo.mul(axis, 1.05)), 0.02, 0.02, 5, 0x3c4141);
            }
            for ([_]f32{ 0.4, 0.88 }) |at| {
                try mesh.tube(geo.add(swivel, geo.mul(axis, at)), geo.add(swivel, geo.mul(axis, at + 0.046)), 0.10, 0.10, 8, 0x72797a);
            }
        }
    } else {
        const camera = orbit.camera(1);
        const forward = vector(sight.eye.dir);
        const vertical = geo.unit(geo.cross(right, forward));
        tip = geo.add(camera.eye, geo.sub(geo.mul(forward, 0.9), geo.mul(vertical, 0.55)));
    }
    if (!g.firing) return;
    const point = vector(g.strike);
    const line = geo.sub(point, tip);
    const far = @max(0.5, @sqrt(geo.dot(line, line)));
    const along = geo.mul(line, 1 / far);
    const length = @min(far * 0.3, 14);
    const start = @mod(secs * 320 / far, 1) * @max(0.1, far - length);
    const a = geo.add(tip, geo.mul(along, start));
    const b = geo.add(a, geo.mul(along, length));
    try mesh.tube(a, b, 0.031, 0.017, 5, 0xffe378);
    if (@mod(secs * 35, 1) < 0.5) try mesh.tube(tip, geo.add(tip, geo.mul(along, 0.65)), 0.13, 0.01, 6, 0xffad2d);
    if (far >= aim.reach) return;
    const wet = point[1] <= park.world.get().map.waterY(point[0], point[2]) + 0.05;
    const phase = @mod(secs * 5, 1);
    for (0..5) |i| {
        const angle = @as(f32, @floatFromInt(i)) * 2.4;
        const d = Vec{ 0.52 * @cos(angle), if (wet) 1.05 else 0.57, 0.52 * @sin(angle) };
        try mesh.tube(geo.add(point, geo.mul(d, phase * 0.6)), geo.add(point, geo.mul(d, phase + 0.15)), 0.06, 0.02, 4, if (wet) 0xb7ebe6 else 0xe2cc9f);
    }
}

fn marker(c: Canvas, s: *const Sim) !void {
    const sight = @import("../ui/hud/hit_marker.zig");
    const p = sight.center(c);
    // The helicopter's chase ray is elevated 0.2 radians. Keep the ring
    // and each hit at the same projected point in both cameras.
    const chase = !s.owner.first and s.story.gun.boom >= 0.64;
    const y = if (chase) p.y * (1 - @tan(@as(f32, 0.2)) / @tan(58 * pi / 360)) else p.y;
    try sight.gunSight(c, p.x, y);
    try c.ui.survival.fx.mounted.draw(c, p.x, y, true);
}

pub fn pilot(c: Canvas, s: *const Sim) !void {
    if (gunner.pilot(s) == null or c.ui.panel != .none) return;
    const g = &s.story.gun;
    if (g.armed and !c.ui.survival.free_pointer) try marker(c, s);
}

pub fn status(c: Canvas, s: *const Sim, buf: []u8) !Text {
    if (gunner.pilot(s) == null) return "";
    const g = &s.story.gun;
    const key = c.ui.settings.label(.gun);
    if (!g.armed) {
        if (g.shot_today == 0) return print(buf, "{s}  Arm gun", .{key});
        return print(buf, "{s}  Arm gun   •   {d} livestock taken today", .{ key, g.shot_today });
    }
    return print(buf, "{s}   •   {s}  Safe", .{ if (gunner.ready(s)) @as(Text, "Gun live") else "Armed, waiting for rotor", key });
}
