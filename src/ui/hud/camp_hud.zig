//! On-foot reserve overlay, sized from scripts/ui/survival_hud.gd. The HUD
//! atlas takes cap height, so a 13 px body font draws 9 px tall capitals.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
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

pub fn slot(c: Canvas, box: Rect, active: bool, key: Text, title: Text, sub: Text, low: bool) !void {
    try c.shade(box.x, box.y, box.w, box.h, 4, if (active) 0x1f241f else back, if (active) 0.88 else 0.74);
    const stroke: f32 = if (active) 2 else 1;
    const rgb: u32 = if (active) gold else 0xffffff;
    const opacity: f32 = if (active) 1 else 0.18;
    for ([_]f32{ 0, box.h - stroke }) |dy| try c.shade(box.x + 1, box.y + dy, box.w - 2, stroke, 0, rgb, opacity);
    for ([_]f32{ 0, box.w - stroke }) |dx| try c.shade(box.x + dx, box.y + stroke, stroke, box.h - 2 * stroke, 0, rgb, opacity);
    var fields: [3]Rect = undefined;
    clay.column(box.inset(5, 5), 1, &.{ 11, 0, if (sub.len == 0) 11 else 17 }, &fields);
    const k = fields[0];
    try c.line(k.x + 1, k.y, k.w - 1, key, 10, if (active) gold else dim);
    const name = fields[1];
    try label(c, name.x, name.y + (name.h - 12) / 2, name.w, title, 12, if (active) ink else dim);
    if (sub.len != 0) try label(c, fields[2].x, fields[2].y + 1, fields[2].w, sub, 11, if (low) 0xff9973 else ink);
}

pub fn missionMap(c: Canvas) Rect {
    const side: f32 = if (c.height < 660 or c.width < 960) 160 else 208;
    return clay.anchor(.{ .w = c.width - 10, .h = c.height - 10 }, side + 16, side + 16, .end, .end);
}

pub fn rightEdge(c: Canvas, s: *const Sim) f32 {
    if (s.scenario.mission() and c.ui.settings.minimap) return missionMap(c).x - 12;
    if (c.ui.settings.minimap) return @min(c.width - 250, @import("overlay.zig").bounds(c, false).left - 12);
    return c.width - 250;
}

pub const Compass = struct {
    mid: f32,
    width: f32,
    bearing: f32,
    top: f32 = 10,
    labels: [8]struct { left: f32, right: f32 } = undefined,
    used: usize = 0,
    pub const span: f32 = pi * 2.0 / 3.0;

    pub fn mark(self: *Compass, c: Canvas, dx: f64, dz: f64, title: Text, color: u32, wind: bool) !void {
        const dist = std.math.hypot(dx, dz);
        if (!wind and dist < 3) return;
        const heading: f32 = @floatCast(std.math.atan2(-dx, dz));
        const off = @mod(heading - self.bearing + pi, 2 * pi) - pi;
        const x = self.mid + std.math.clamp(off / span, -0.5, 0.5) * self.width;
        const start = c.mesh.vertices.items.len;
        try c.tri(.{ x, self.top + 30 }, .{ x - 5, self.top + 38 }, .{ x + 5, self.top + 38 }, color);
        if (@abs(off) > 0.5 * span) {
            for (c.mesh.vertices.items[start..]) |*v| v.normal = .{ 0.5, 0, -1 };
            return;
        }
        if (self.used == self.labels.len) return;
        var buf: [88]u8 = undefined;
        var units: [24]u8 = undefined;
        const far = if (wind) "drifts" else @import("../management/preferences.zig").steppedDistance(&units, dist, c.ui.settings.dist_unit, 1);
        const text = try print(&buf, "{s} {s}", .{ title, far });
        const w = @min(self.width, c.bodyWidth(text, 10.5) + 12);
        const left = std.math.clamp(x - w / 2, self.mid - self.width / 2, self.mid + self.width / 2 - w);
        for (self.labels[0..self.used]) |r| if (r.left < left + w and r.right > left) return;
        self.labels[self.used] = .{ .left = left, .right = left + w };
        self.used += 1;
        try c.shade(left, self.top + 39, w, 19, 3, back, 0.64);
        try label(c, left, self.top + 43, w, text, 10.5, color);
    }
};

pub fn compass(c: Canvas, yaw: f64, min_left: f32, max_right: f32) !?Compass {
    return compassAt(c, yaw, min_left, max_right, 10);
}

fn compassAt(c: Canvas, yaw: f64, min_left: f32, max_right: f32, top: f32) !?Compass {
    const readout_width = 48;
    const gap = 4;
    const total = @min(420 + gap + readout_width, max_right - min_left);
    if (total < 132) return null;
    // Align the needle with the camera. The numeric bearing sits beside
    // the scale and should only displace it when space runs out.
    const origin = std.math.clamp((c.width - (total - gap - readout_width)) / 2, min_left, max_right - total);
    var parts: [2]Rect = undefined;
    clay.row(.{ .x = origin, .y = top, .w = total, .h = 28 }, gap, &.{ 0, readout_width }, &parts);
    const x = parts[0].x;
    const width = parts[0].w;
    const bearing = @mod(-@as(f32, @floatCast(yaw)), 2 * pi);
    const strip = Compass{ .mid = x + width / 2, .width = width, .bearing = bearing, .top = top };
    try plate(c, x, parts[0].y, width, parts[0].h);
    const names = [_]Text{ "N", "NE", "E", "SE", "S", "SW", "W", "NW" };
    for (0..24) |k| {
        const off = @mod(@as(f32, @floatFromInt(k)) * pi / 12 - bearing + pi, 2 * pi) - pi;
        const offset = width * off / Compass.span;
        if (@abs(offset) >= width / 2 - 1) continue;
        const u = strip.mid + offset;
        if (k % 3 == 0) {
            const title = names[k / 3];
            const size: f32 = if (k % 6 == 0) 12 else 10.5;
            if (@abs(offset) + c.bodyWidth(title, size) / 2 + 1 < width / 2) {
                try label(c, u - 18, top + 8, 36, title, size, if (k == 0) gold else ink);
                continue;
            }
        }
        try c.rect(u, top + 19, 1, 5, dim);
    }
    try c.rect(strip.mid - 1, top - 2, 2, 6, gold);
    const readout = parts[1];
    try plate(c, readout.x, readout.y, readout.w, readout.h);
    var number: [4]u8 = undefined;
    const degrees: u32 = @intFromFloat(@round(bearing * (180.0 / pi)));
    try label(c, readout.x, readout.y + 8, readout.w, try print(&number, "{d:0>3}", .{degrees % 360}), 12, ink);

    return strip;
}

fn compassEnd(c: Canvas) f32 {
    const fps: f32 = if (c.ui.settings.stats and c.ui.fps != 0) 80 else 0;
    return c.width - 184 - fps;
}

pub fn secondRow(c: Canvas) bool {
    return compassEnd(c) - 410 < 220;
}

fn reserveCompass(c: Canvas, yaw: f64) !?Compass {
    if (!secondRow(c)) return compass(c, yaw, 410, compassEnd(c));
    // The upper row belongs to the clock and speed controls. The lower
    // left corner on a short screen is also used by condition warnings.
    return compassAt(c, yaw, if (c.height < 460) 260 else 12, c.width - 12, 64);
}

pub fn direction(c: Canvas, s: *const Sim) !void {
    if (c.ui.panel == .inventory or s.survival.outpost.card != null) return;
    const p = &s.owner;
    var strip = try reserveCompass(c, p.yaw) orelse return;
    try @import("../../presentation/survival_outpost.zig").bearing(c, s, &strip);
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

fn meterColumns(c: Canvas, title_width: f32, row: Rect) [3]Rect {
    var cells: [3]Rect = undefined;
    // Include the numeric column's side bearings. The full percentage
    // has to fit with either face and with Clay rounding to pixels.
    const digits = @ceil(c.bodyWidth("100", 12)) + 6;
    clay.row(row, 6, &.{ title_width, 0, digits }, &cells);
    return cells;
}

pub fn meters(c: Canvas, s: *const Sim, rows: []const Rect, labels: []const Text, values: []const f64, colors: []const u32) !void {
    var buf: [28]u8 = undefined;
    var title_width: f32 = 0;
    for (labels) |title| title_width = @max(title_width, @ceil(c.bodyWidth(title, 12)));
    for (labels, values, colors, 0..) |title, value, color, i| {
        const cells = meterColumns(c, title_width, rows[i]);
        const v: f32 = @floatCast(std.math.clamp(value, 0, 1));
        const text_y = cells[0].y + (cells[0].h - 12) / 2;
        try c.text(cells[0].x, text_y, title, 12, if (v < 0.25) 0xffb399 else ink);
        const bar = clay.anchor(cells[1], cells[1].w, 10, .start, .center);
        try c.shade(bar.x, bar.y, bar.w, bar.h, 0, 0, 0.55);
        if (v > 0) {
            try c.rect(bar.x, bar.y, bar.w * v, bar.h, color);
            if (v < 0.25) {
                const t: f32 = @floatCast((@as(f64, @floatFromInt(s.time.tick)) + s.time.alpha()) * @import("../../integration/clock.zig").TICK);
                try c.shade(bar.x, bar.y, bar.w * v, bar.h, 0, 0xffffff, 0.175 * (1 + @sin(t * 7)));
            }
            try c.shade(bar.x, bar.y, bar.w * v, 3, 0, 0xffffff, 0.18);
        }
        try c.right(cells[2].x, text_y, cells[2].w, try print(&buf, "{d:.0}", .{v * 100}), 12, dim);
    }
}

test "Clay compass centers the camera bearing and keeps the degree readout clear of the clock" {
    const t = std.testing;
    var ui = @import("hud.zig").Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 900, 1280, 1920 }) |width| {
        const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = 650 };
        const right = width - 264;
        for ([_]f64{ 0, pi / 6.0, -pi, 1.25 }) |yaw| {
            mesh.clear();
            const strip = (try compass(c, yaw, 410, right)).?;
            if (width >= 1280) try t.expectEqual(width / 2, strip.mid);
            try t.expect(strip.mid - strip.width / 2 >= 410);
            try t.expect(strip.mid + strip.width / 2 + 52 <= right);
        }
    }
}

test "Clay reserve meters show full 100 at both font faces and keep the maximum bar in bounds" {
    const t = std.testing;
    var ui = @import("hud.zig").Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]bool{ false, true }) |desk| {
        ui.at_desk = desk;
        for ([_]f32{ 800, 960, 1280, 1920 }) |width| {
            const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = 540 };
            const panel = clay.anchor(c.bounds().inset(12, 12), 240, 132, .start, .end);
            const cells = meterColumns(c, @ceil(c.bodyWidth("Health", 12)), panel.inset(10, 8));
            try t.expect(cells[2].w >= c.bodyWidth("100", 12) + 4);
            try t.expect(cells[1].w > 95);
            try t.expect(cells[1].x + cells[1].w < cells[2].x);
            try t.expect(cells[2].x + cells[2].w <= panel.x + panel.w);
        }
    }
}

test "Clay reserve compass keeps the pack, camp, scent and relay visible without overlapping labels" {
    const t = std.testing;
    var ui = @import("hud.zig").Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    ui.fps = 60;
    for ([_]bool{ true, false }) |stats| {
        ui.settings.stats = stats;
        for ([_]f32{ 640, 800, 960, 1280 }) |width| {
            const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = width, .height = width * 9 / 16 };
            mesh.clear();
            var strip = (try reserveCompass(c, 0)) orelse return error.MissingCompass;
            if (secondRow(c)) {
                try t.expect(strip.top >= 62 and strip.top + 58 < 128);
                if (c.height < 460) try t.expect(strip.mid - strip.width / 2 >= 260);
            } else {
                try t.expect(strip.top == 10 and strip.mid - strip.width / 2 >= 410);
                try t.expect(strip.mid + strip.width / 2 + 52 <= compassEnd(c));
            }
            const start = mesh.vertices.items.len;
            for ([_]Text{ "Your pack", "Radio relay", "Cabin", "Scent", "Fire", "Lookout", "Fire", "Fire" }, 0..) |name, i| {
                const angle: f64 = if (i < 4) 0 else (@as(f64, @floatFromInt(i)) - 5.5) * 0.6;
                try strip.mark(c, @sin(angle) * 60, @cos(angle) * 60, name, gold, i == 3);
            }
            try t.expect(mesh.vertices.items.len >= start + 8 * 3 and strip.used >= 1);
            for (strip.labels[0..strip.used], 0..) |a, i| {
                try t.expect(a.left >= strip.mid - strip.width / 2 - 0.01 and a.right <= strip.mid + strip.width / 2 + 0.01);
                for (strip.labels[0..i]) |b| try t.expect(a.right <= b.left or a.left >= b.right);
            }
        }
    }
}
