//! The minigun, reticle and the white rex health bar all follow the last
//! fixed-step result. Drawing them does not advance a gun or a timer.
const std = @import("std");
const park = @import("park");
const geo = @import("mesh.zig");
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const gunner = @import("../moby_gun.zig");
const aim = @import("../moby_aim.zig");
const Orbit = @import("camera.zig").Orbit;
const Sim = @import("../simulation.zig").Simulation;
const Canvas = @import("hud.zig").Canvas;
const font = @import("font.zig");
const HZ = @import("../clock.zig").HZ;
const Text = []const u8;
const print = std.fmt.bufPrint;
const paper = 0xfff3d8;
const ink = 0x1a1c19;
const red = 0xc53221;
const pi: f32 = std.math.pi;

fn vector(v: aim.Vec) Vec {
    return .{ @floatCast(v[0]), @floatCast(v[1]), @floatCast(v[2]) };
}

pub fn world(mesh: *Mesh, s: *const Sim, orbit: Orbit) !void {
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
    if (orbit.distance > 0) {
        try mesh.tube(swivel, geo.add(swivel, .{ 0, 0.38, 0 }), 0.09, 0.09, 8, 0x929798);
        try mesh.tube(geo.sub(swivel, geo.mul(axis, 0.33)), geo.add(swivel, geo.mul(axis, 0.15)), 0.13, 0.12, 8, 0x575e5f);
        const motor = geo.add(swivel, geo.mul(right, 0.19));
        try mesh.tube(geo.sub(motor, geo.mul(axis, 0.27)), geo.add(motor, geo.mul(axis, 0.1)), 0.1, 0.09, 6, 0x5f6c52);
        for (0..6) |i| {
            const a = pi * @as(f32, @floatFromInt(i)) / 3 + (if (g.firing) 40 * secs else 0);
            const start = geo.add(swivel, geo.add(geo.mul(right, 0.0675 * @cos(a)), geo.mul(up, 0.0675 * @sin(a))));
            try mesh.tube(start, geo.add(start, geo.mul(axis, 1.05)), 0.02, 0.02, 5, 0x3c4141);
        }
        for ([_]f32{ 0.4, 0.88 }) |at| {
            try mesh.tube(geo.add(swivel, geo.mul(axis, at)), geo.add(swivel, geo.mul(axis, at + 0.046)), 0.10, 0.10, 8, 0x72797a);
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
    const wet = point[1] <= park.world.get().map.water_level + 0.05;
    const phase = @mod(secs * 5, 1);
    for (0..5) |i| {
        const angle = @as(f32, @floatFromInt(i)) * 2.4;
        const d = Vec{ 0.52 * @cos(angle), if (wet) 1.05 else 0.57, 0.52 * @sin(angle) };
        try mesh.tube(geo.add(point, geo.mul(d, phase * 0.6)), geo.add(point, geo.mul(d, phase + 0.15)), 0.06, 0.02, 4, if (wet) 0xb7ebe6 else 0xe2cc9f);
    }
}

fn stroke(c: Canvas, x: f32, y: f32, a: f32, b: f32, angle: f32, t: f32, color: u32) !void {
    const dx = @cos(angle);
    const dy = @sin(angle);
    try c.quad(.{ x + dx * a - dy * t, y + dy * a + dx * t }, .{ x + dx * b - dy * t, y + dy * b + dx * t }, .{ x + dx * b + dy * t, y + dy * b - dx * t }, .{ x + dx * a + dy * t, y + dy * a - dx * t }, color);
}

fn marker(c: Canvas, s: *const Sim) !void {
    const g = &s.story.gun;
    const x = c.width * 0.5;
    // Helicopter.gun_ray raises the view by 0.2 rad in chase view.
    const y = c.height * 0.5 * if (s.owner.first or g.boom < 0.64) @as(f32, 1) else @as(f32, 1 - @tan(0.2) / @tan(@as(f32, 58) * pi / 360));
    const marked = g.marked > s.time.tick;
    for ([_]f32{ 2, 1 }, 0..) |w, layer| {
        const color: u32 = if (layer == 0) 0x171612 else 0xff5537;
        for (0..40) |i| {
            const theta = pi * @as(f32, @floatFromInt(i)) / 20;
            const next = theta + pi / 20;
            try c.quad(.{ x + (15 - w) * @cos(theta), y + (15 - w) * @sin(theta) }, .{ x + (15 + w) * @cos(theta), y + (15 + w) * @sin(theta) }, .{ x + (15 + w) * @cos(next), y + (15 + w) * @sin(next) }, .{ x + (15 - w) * @cos(next), y + (15 - w) * @sin(next) }, color);
        }
        for (0..4) |i| {
            const theta = pi * @as(f32, @floatFromInt(i)) * 0.5;
            try stroke(c, x, y, 9, 24, theta, w, color);
            if (marked) try stroke(c, x, y, if (g.heavy_mark) 30 else 27, if (g.heavy_mark) 46 else 38, theta + pi / 4, w + 0.5, if (layer == 0) ink else if (g.heavy_mark) red else paper);
        }
        try c.box(x - w - 0.6, y - w - 0.6, 2 * w + 1.2, 2 * w + 1.2, w, color);
    }
}

pub fn pilot(c: Canvas, s: *const Sim) !void {
    if (gunner.pilot(s) == null or c.ui.panel != .none) return;
    const g = &s.story.gun;
    if (g.armed) try marker(c, s);
    var buf: [196]u8 = undefined;
    const key = c.ui.settings.label('g');
    const view = c.ui.settings.label('v');
    const words: Text = if (!g.armed)
        try print(&buf, "{s}  Arm helicopter gun    •    {d} livestock taken today", .{ key, g.shot_today })
    else if (!gunner.ready(s))
        try print(&buf, "Gun armed    •    Waiting for the rotor    •    {s}  Safe", .{key})
    else if (s.owner.first)
        try print(&buf, "Gun live    •    Aim with the mouse and hold left to fire    •    {s}  Safe", .{key})
    else
        try print(&buf, "Gun live    •    Hold left to fire    •    {s}  Cockpit view    •    {s}  Safe", .{ view, key });
    const width = @min(c.width - 22, font.measure(words, 12, .sans) + 30);
    try c.box((c.width - width) * 0.5, c.height - 136, width, 31, 6, if (g.armed) 0x853221 else 0x1e4a48);
    try c.centered((c.width - width) * 0.5, c.height - 127, width, words, 12, paper);
}
