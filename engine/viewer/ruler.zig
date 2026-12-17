//! Ground compass and elevation labels. The measure is horizontal distance
//! independent of the camera and of how much the ground slopes.
const std = @import("std");
const park = @import("park");
const prefs = @import("preferences.zig");
const geo = @import("mesh.zig");
const Canvas = @import("hud.zig").Canvas;
const Orbit = @import("camera.zig").Orbit;
const Camera = @import("types.zig").Camera;
const Point = @Vector(2, f32);
const Vec = geo.Vec;
const ink = 0x213830;
const paper = 0xfff1d6;
const red = 0xb44730;
const print = std.fmt.bufPrint;
const compass = [_][]const u8{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };

fn screen(c: Canvas, cam: Camera, v: Vec) ?Point {
    var p: [4]f32 = undefined;
    for (&p, 0..) |*cpt, i| cpt.* = cam.mvp[i] * v[0] + cam.mvp[i + 4] * v[1] + cam.mvp[i + 8] * v[2] + cam.mvp[i + 12];
    if (p[3] < 0.001 or p[2] < 0 or p[2] > p[3]) return null;
    return .{ (1 + p[0] / p[3]) * 0.5 * c.width, (1 - p[1] / p[3]) * 0.5 * c.height };
}

fn line(c: Canvas, a: Point, b: Point, width: f32, color: u32) !void {
    const v = b - a;
    const d = std.math.hypot(v[0], v[1]);
    if (d < 0.0001) return;
    const n = Point{ -v[1], v[0] } * @as(Point, @splat(0.5 * width / d));
    try c.quad(a - n, b - n, b + n, a + n, color);
}

fn round(center: Vec, r: f32, i: usize, n: usize) Vec {
    const a: f32 = std.math.tau * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
    return geo.add(center, .{ -r * @sin(a), 0.3, r * @cos(a) });
}

fn ring(c: Canvas, cam: Camera, v: Vec) !void {
    const delta = geo.sub(v, cam.eye);
    const r = std.math.clamp(@sqrt(geo.dot(delta, delta)) * 0.085, 1.5, 60);
    var arc: [73]Point = undefined;
    for (&arc, 0..) |*p, i| p.* = screen(c, cam, round(v, r, i, 72)) orelse return;
    for ([_]u32{ ink, paper }, [_]f32{ 3.9, 1.5 }) |color, width| {
        for (0..72) |i| try line(c, arc[i], arc[i + 1], width, color);
    }
    for (0..16) |i| {
        const inner = screen(c, cam, round(v, r * if (i % 2 == 0) @as(f32, 0.86) else 0.93, i, 16)) orelse continue;
        const outer = screen(c, cam, round(v, r, i, 16)) orelse continue;
        try line(c, inner, outer, 4, ink);
        try line(c, inner, outer, if (i == 0) 3 else 1.6, if (i == 0) red else paper);
        if (i % 4 == 0) {
            const pt = screen(c, cam, round(v, r * 1.18, i, 16)) orelse continue;
            try c.box(pt[0] - 10, pt[1] - 10, 20, 20, 9, if (i == 0) red else ink);
            try c.centered(pt[0] - 10, pt[1] - 6, 20, compass[i / 2], 13, paper);
        }
    }
}

fn elevation(c: Canvas, cam: Camera, at: Vec) !void {
    const p = screen(c, cam, at) orelse return;
    if (p[0] < -36 or p[1] < 18 or p[0] > c.width + 36 or p[1] > c.height + 32) return;
    var buf: [32]u8 = undefined;
    const meters = @max(0, @as(f64, at[1]) - park.world.get().map.water_level);
    const label = prefs.length(&buf, meters, c.ui.settings.height_unit);
    const w = @import("font.zig").measure(label, 13, .sans) + 32;
    const x = p[0] - w / 2;
    const y = p[1] - 32;
    try c.box(x, y, w, 21, 7, ink);
    try c.tri(.{ x + 6, y + 15 }, .{ x + 17, y + 15 }, .{ x + 12, y + 5 }, 0xfcc161);
    try c.text(x + 21, y + 4, label, 13, paper);
}

pub fn draw(c: Canvas, orbit: Orbit) !void {
    const ui = c.ui;
    const start = ui.from;
    const cam = orbit.camera(c.width / c.height);
    const w = @min(c.width - 32, 460);
    try c.plate((c.width - w) / 2, c.height - 108, w, 36);
    try c.centered((c.width - w) / 2, c.height - 96, w, if (start == null) "Right-click to start    •    ▲ Elevation above sea level    •    Esc to leave" else if (ui.to == null) "Right-click to set the end    •    Esc to clear" else "Right-click to start a new line    •    Esc to clear", 12, ink);
    const a = start orelse ui.hover_point orelse return;
    try ring(c, cam, a);
    try elevation(c, cam, a);
    if (start == null) return;
    const b = ui.to orelse ui.hover_point orelse return;
    const dx = b[0] - a[0];
    const dz = b[2] - a[2];
    const run = std.math.hypot(dx, dz);
    if (ui.to != null) if (ui.hover_point) |p| {
        if (std.math.hypot(p[0] - b[0], p[2] - b[2]) > 2) try elevation(c, cam, p);
    };
    if (run <= 0.5) return;
    const bearing = @mod(std.math.radiansToDegrees(std.math.atan2(-dx, dz)), 360);
    const degrees = @as(u16, @intFromFloat(@round(bearing))) % 360;
    if (screen(c, cam, a)) |first| if (screen(c, cam, b)) |last| {
        try line(c, first, last, 4, ink);
        try line(c, first, last, 2, 0xffdf81);
        if (@abs(first[0] - last[0]) > 70 or @abs(first[1] - last[1]) > 24) try elevation(c, cam, b);
    };
    var mid = geo.mul(geo.add(a, b), 0.5);
    const map = &park.world.get().map;
    mid[1] = @floatCast(@max(map.groundY(mid[0], mid[2]), map.water_level));
    const spot = screen(c, cam, mid) orelse return;
    const x = std.math.clamp(spot[0] - 60, 8, c.width - 128);
    const y = std.math.clamp(spot[1] + 9, 65, c.height - 167);
    var buf: [48]u8 = undefined;
    try c.plate(x, y, 120, 51);
    try c.centered(x, y + 8, 120, prefs.length(&buf, run, c.ui.settings.dist_unit), 17, ink);
    try c.centered(x, y + 29, 120, try print(&buf, "{d}°   {s}", .{ degrees, compass[((degrees + 22) / 45) % 8] }), 13, red);
}
