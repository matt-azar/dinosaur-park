//! On-foot reserve overlay, sized from scripts/ui/survival_hud.gd. The HUD
//! atlas takes cap height, so a 13 px body font draws 9 px tall capitals.
const std = @import("std");
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Canvas = @import("hud.zig").Canvas;
const camp = @import("../../game/survival/camp.zig");
const station = @import("../../game/survival/survival_outpost.zig");
const print = std.fmt.bufPrint;
const Text = []const u8;
const pi = std.math.pi;
pub const back = 0x0d1211;
pub const ink = 0xf5f2e6;
pub const dim = 0xc7ccc2;
pub const gold = 0xfacc59;

pub fn plate(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
    try c.shade(x, y, w, h, 0, back, 0.62);
}

pub fn label(c: Canvas, x: f32, y: f32, w: f32, text: Text, size: f32, color: u32) !void {
    try c.centered(x + 1, y + 1, w, text, size, 0x080909);
    try c.centered(x, y, w, text, size, color);
}

pub fn slot(c: Canvas, x: f32, y: f32, active: bool, key: Text, title: Text, sub: Text, low: bool) !void {
    try c.shade(x, y, 78, 54, 0, if (active) 0x1f241f else back, if (active) 0.85 else 0.62);
    const width: f32 = if (active) 2 else 1;
    const rgb: u32 = if (active) gold else 0xffffff;
    const opacity: f32 = if (active) 1 else 0.18;
    for ([_]f32{ 0, 54 - width }) |dy| try c.shade(x, y + dy, 78, width, 0, rgb, opacity);
    for ([_]f32{ 0, 78 - width }) |dx| try c.shade(x + dx, y + width, width, 54 - 2 * width, 0, rgb, opacity);
    try c.text(x + 5, y + 5, key, 8.5, if (active) gold else dim);
    try label(c, x, y + if (sub.len == 0) @as(f32, 22) else 14, 78, title, 10.5, if (active) ink else dim);
    if (sub.len != 0) try label(c, x, y + 35, 78, sub, 9.25, if (low) 0xff9973 else dim);
}

pub fn rightEdge(c: Canvas, s: *const Sim) f32 {
    if (s.scenario.mission()) return c.width - 250;
    if (c.ui.settings.minimap) return @min(c.width - 250, @import("overlay.zig").bounds(c, false).left - 12);
    return c.width - 250;
}

pub const Compass = struct {
    mid: f32,
    width: f32,
    bearing: f32,
    labels: [8]struct { left: f32, right: f32 } = undefined,
    used: usize = 0,
    const span: f32 = pi * 2.0 / 3.0;

    pub fn mark(self: *Compass, c: Canvas, dx: f64, dz: f64, title: Text, color: u32, wind: bool) !void {
        const dist = std.math.hypot(dx, dz);
        if (!wind and dist < 3) return;
        const heading: f32 = @floatCast(std.math.atan2(-dx, dz));
        const off = @mod(heading - self.bearing + pi, 2 * pi) - pi;
        const x = self.mid + std.math.clamp(off / span, -0.5, 0.5) * self.width;
        const start = c.mesh.vertices.items.len;
        try c.tri(.{ x, 40 }, .{ x - 5, 48 }, .{ x + 5, 48 }, color);
        if (@abs(off) > 0.5 * span) {
            for (c.mesh.vertices.items[start..]) |*v| v.normal = .{ 0.5, 0, -1 };
            return;
        }
        if (self.used == self.labels.len) return;
        var buf: [88]u8 = undefined;
        var units: [24]u8 = undefined;
        const far = if (wind) "drifts" else @import("../management/preferences.zig").steppedDistance(&units, dist, c.ui.settings.dist_unit, 1);
        const text = try print(&buf, "{s} {s}", .{ title, far });
        const w = c.bodyWidth(text, 8) + 10;
        const left = @max(436, x - w / 2);
        for (self.labels[0..self.used]) |r| if (r.left < left + w and r.right > left) return;
        self.labels[self.used] = .{ .left = left, .right = left + w };
        self.used += 1;
        try label(c, left, 50, w, text, 8, color);
    }
};

pub fn direction(c: Canvas, s: *const Sim) !void {
    // The status and speed strips keep their own space in a tiled window.
    const min_left: f32 = 432 + 12;
    const max_right = c.width - 178 - 44;
    const width = @min(420, max_right - min_left);
    const x = std.math.clamp((c.width - width) / 2, min_left, max_right - width);
    const p = &s.owner;
    const bearing = @mod(-@as(f32, @floatCast(p.yaw)), 2 * pi);
    var strip = Compass{ .mid = x + width / 2, .width = width, .bearing = bearing };
    try plate(c, x, 10, width, 26);
    const names = [_]Text{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    for (0..24) |k| {
        const off = @mod(@as(f32, @floatFromInt(k)) * pi / 12 - bearing + pi, 2 * pi) - pi;
        if (@abs(off) > Compass.span * 0.49) continue;
        const u = strip.mid + width * off / Compass.span;
        if (k % 3 == 0) {
            try label(c, u - 18, 18, 36, names[k / 3], if (k % 6 == 0) 10.5 else 8.5, if (k == 0) gold else ink);
        } else try c.rect(u, 29, 1, 5, dim);
    }
    try c.rect(strip.mid - 1, 8, 2, 6, gold);
    try plate(c, x + width + 4, 10, 40, 26);
    var number: [4]u8 = undefined;
    const degrees: u32 = @intFromFloat(@round(bearing * (180.0 / pi)));
    try label(c, x + width + 4, 18, 40, try print(&number, "{d:0>3}", .{degrees % 360}), 9.25, ink);

    if (c.ui.panel != .inventory) try @import("../../presentation/survival_outpost.zig").bearing(c, s, &strip);
    if (s.survival.drop) |drop| try strip.mark(c, drop.x - p.x, drop.z - p.z, "Your pack", 0x99f2ff, false);
    const wind = @import("../../game/dinosaurs/hunting_owner.zig").wind(s);
    try strip.mark(c, wind.x, wind.z, "Scent", 0xbfe0ff, true);
    for (s.buildings.rows.items) |lot| {
        const id = lot.definition(s.catalog.?.data()).id;
        const cabin = std.mem.eql(u8, id, "camp_cabin");
        if (!cabin and !std.mem.eql(u8, id, "camp_tower")) continue;
        const at = station.center(s, lot);
        try strip.mark(c, at.x - p.x, at.z - p.z, if (cabin) "Cabin" else "Lookout", if (cabin) 0xf2d98c else 0xcce6b3, false);
    }
    for (s.survival.sites.items) |site| {
        if (!site.lit()) continue;
        const fire = camp.point(site.cell);
        try strip.mark(c, fire.x - p.x, fire.z - p.z, "Fire", 0xff994d, false);
    }
}
