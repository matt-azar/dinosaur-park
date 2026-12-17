//! Park controls follow scripts/ui/hud.gd. Icon paths come from IconButton.
const std = @import("std");
const hud = @import("hud.zig");
const font = @import("font.zig");
const Simulation = @import("../simulation.zig").Simulation;
const Orbit = @import("camera.zig").Orbit;
const Canvas = hud.Canvas;
const Text = []const u8;
const print = std.fmt.bufPrint;
const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const rust = 0xa8432f;
const Point = @Vector(2, f32);

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

fn icon(c: Canvas, x: f32, y: f32, w: f32, h: f32, id: Text, label: Text, action: ?hud.Action, on: bool) !bool {
    const hot = c.area(x, y, w, h, action orelse .block);
    const fg: u32 = if (action == null) 0xa69d85 else if (on or hot) paper else ink;
    if (action != null) {
        try c.box(x, y, w, h, 4, teal);
        try c.box(x + 1, y + 1, w - 2, h - 2, 3, if (hot) 0x327569 else if (on) teal else paper);
    }
    const side = @min(18, h - 3);
    const left = if (label.len == 0) (w - side) / 2 else 6;
    if (id.len != 0) try font.symbol(c.mesh, c.width, c.height, x + left, y + (h - side) / 2, side, id, fg);
    if (label.len != 0) try c.text(x + 31, y + (h - 11) / 2, label, 11, fg);
    return hot;
}

fn tip(c: Canvas, x: f32, y: f32, s: Text) !void {
    const w = font.measure(s, 11, .sans) + 22;
    const left = @min(x, c.width - w - 8);
    try c.box(left, y, w, 29, 6, teal);
    try c.centered(left, y + 9, w, s, 11, paper);
}

pub fn status(c: Canvas, info: hud.Info, world: ?*Simulation) !void {
    var buf: [100]u8 = undefined;
    var money: [28]u8 = undefined;
    const x = c.width - 166;
    try c.plate(10, 10, if (info.can_build) 510 else 337, 48);
    _ = try icon(c, 18, 18, 34, 32, "ui_menu", "", .menu, false);
    if (world != null and world.?.isReserve()) {
        const s = world.?;
        const n = @import("../stock_birth.zig").census(&s.population.?.herd);
        try c.button(56, 18, 151, 32, try print(&buf, "{d} animals", .{n.dinosaurs + n.stock}), .census, c.ui.panel == .reserve);
        try @import("report.zig").clock(c, s, 213, 21, 215);
        try c.centered(430, 26, 81, try print(&buf, "{d} eggs", .{n.eggs}), 12, teal);
    } else if (info.can_build) {
        const cash = info.cash orelse 0;
        try c.button(56, 18, 91, 32, hud.dollars(&money, cash, 87), .{ .key = 'f' }, false);
        if (world) |w| {
            try @import("report.zig").clock(c, w, 149, 21, 197);
            const rating = w.visits.rating();
            try c.button(432, 18, 80, 32, if (rating) |v| try print(&buf, "Rating {d:.1}", .{5 * v}) else "Rating -", .feedback, false);
        }
        try c.button(348, 18, 80, 32, try print(&buf, "Guests {d}", .{info.guests}), .{ .key = 'g' }, false);
    } else {
        try c.centered(54, 28, 101, "Field study", 12, ink);
        try c.button(158, 18, 91, 32, try print(&buf, "Animals {d}", .{info.dinos}), .animals, false);
        try c.centered(252, 28, 85, try print(&buf, "Guests {d}", .{info.guests}), 12, ink);
    }
    try c.plate(x, 10, 156, 48);
    for ([_]u8{ 0, 1, 2, 4 }, [_]Text{ "ui_pause", "ui_play", "ui_fast", "ui_faster" }, 0..) |speed, id, i| {
        const xx = x + 8 + f(i) * 36;
        const active = if (speed == 0) info.paused else !info.paused and info.speed == speed;
        if (try icon(c, xx, 18, 33, 32, id, "", .{ .speed = speed }, active)) {
            try tip(c, xx, 63, if (speed == 0) if (info.paused) "Resume" else "Pause" else try print(&buf, "{d}x speed", .{speed}));
        }
    }
}

// Keep the window order stable while game systems are being ported.
// Unavailable windows have no input binding and explain their state on hover.
const Window = struct { Text, Text, ?hud.Action };
const windows = [_]Window{
    .{ "ui_park", "Park", .report },
    .{ "ui_manager", "Manager", .advice },
    .{ "ui_dinos", "Dinosaurs", .dinosaurs },
    .{ "ui_research", "Paleontology", .paleo },
    .{ "ui_engineering", "Engineering", .engineering },
    .{ "ui_finances", "Finances", .{ .key = 'f' } },
    .{ "ui_marketing", "Marketing", .marketing },
    .{ "ui_staff", "Staff", .{ .key = 'j' } },
    .{ "ui_feedback", "Feedback", .feedback },
    .{ "ui_goals", "Goals", .goals },
    .{ "ui_journal", "Journal", .journal },
    .{ "ui_notices", "Notifications", .notices },
    .{ "ui_awards", "Achievements", null },
};

pub fn dock(c: Canvas, info: hud.Info, world: ?*const Simulation) !void {
    const ui = c.ui;
    const labels = ui.settings.labels;
    const w: f32 = if (labels) 134 else 32;
    const stride = @min(34, @floor((c.height - 208) / 14));
    const h = stride * 14 + 12;
    const y = @max(64, @floor((c.height - h) * 0.33));
    if (world != null and world.?.isReserve()) {
        try c.plate(10, 64, w + 16, 148);
        _ = try icon(c, 18, 72, w, 30, if (labels) "ui_collapse" else "ui_expand", "", .labels, false);
        for ([_]Window{ .{ "ui_dinos", "Reserve", .census }, .{ "ui_journal", "Journal", .journal }, .{ "ui_notices", "Notifications", .notices } }, 0..) |item, i| {
            const top = 106 + f(i) * 34;
            if (try icon(c, 18, top, w, 30, item[0], if (labels) item[1] else "", item[2], false)) try tip(c, w + 34, top, item[1]);
        }
        return;
    }
    if (!info.can_build) {
        try c.plate(10, 68, w + 16, 48);
        _ = try icon(c, 18, 76, w, 32, "ui_journal", if (labels) "Journal" else "", .journal, ui.panel == .journal);
        return;
    }
    try c.plate(10, y, w + 16, h);
    _ = c.area(18, y + 6, w, stride, .labels);
    try font.symbol(c.mesh, c.width, c.height, 18 + (w - 18) / 2, y + 6 + (stride - 18) / 2, 18, if (labels) "ui_collapse" else "ui_expand", ink);
    for (windows, 1..) |item, i| {
        const top = y + 6 + f(i) * stride;
        const active = if (item[2]) |a| switch (a) {
            .report => ui.panel == .report,
            .journal => ui.panel == .journal,
            .notices => ui.panel == .notices,
            .advice => ui.panel == .advice,
            .marketing => ui.panel == .marketing,
            .paleo => ui.panel == .paleo,
            .engineering => ui.panel == .engineering,
            .goals => ui.panel == .goals,
            .feedback => ui.panel == .feedback,
            .dinosaurs => ui.panel == .dinosaurs or info.following != null,
            else => false,
        } else false;
        const hot = try icon(c, 18, top, w, stride - 2, item[0], if (labels) item[1] else "", item[2], active);
        var buf: [96]u8 = undefined;
        if (hot and (item[2] == null or !labels)) try tip(c, w + 34, top, if (item[2] == null) try print(&buf, "{s} is pending in Zig", .{item[1]}) else item[1]);
        const count: usize = if (item[2]) |action| switch (action) {
            .journal => if (world) |s| s.story.unread else 0,
            .notices => ui.unread,
            .advice => if (world) |s| s.advisers.unseen(.dave) else 0,
            .paleo => if (world) |s| s.advisers.unseen(.paula) else 0,
            else => 0,
        } else 0;
        if (count > 0) {
            try c.box(w + 7, top - 3, 18, 18, 9, rust);
            try c.centered(w + 7, top + 1, 18, try print(&buf, "{d}", .{count}), 10, paper);
        }
    }
    if (info.editing == null and ui.panel == .none and info.following == null) {
        for ([_]Text{ "dave", "paula" }, [_]Text{ "Dave here", "Paula here" }, 0..) |id, name, i| {
            const yy = c.height - 126 + 59 * f(i);
            try c.plate(10, yy, 130, 55);
            const hot = c.area(10, yy, 130, 55, if (i == 0) .advice else .paleo);
            try c.picture(18, yy + 7, 41, id);
            try c.centered(58, yy + 22, 77, name, 11, if (hot) rust else teal);
        }
    }
}

pub fn navigation(c: Canvas, w: *Simulation, orbit: Orbit, editing: bool) !void {
    const x = c.width - 166;
    const y = c.height - 56;
    try c.plate(x, y, 156, 46);
    if (try icon(c, x + 8, y + 8, 33, 30, "", "", .north, false)) try tip(c, x, y - 32, "Face north");
    const center: Point = .{ x + 24, y + 23 };
    const arrow: Point = .{ @sin(orbit.yaw), @cos(orbit.yaw) };
    const side = Point{ -arrow[1], arrow[0] } * @as(Point, @splat(3));
    const tip_vec = arrow * @as(Point, @splat(11));
    try c.tri(center + tip_vec, center + side, center - side, rust);
    try c.tri(center - tip_vec, center + side, center - side, ink);
    _ = try icon(c, x + 44, y + 8, 33, 30, "ui_ruler", "", .ruler, c.ui.measuring);
    _ = try icon(c, x + 80, y + 8, 33, 30, "ui_map", "", .minimap, c.ui.settings.minimap);
    if (try icon(c, x + 116, y + 8, 33, 30, "ui_walk", "", .walk, c.ui.placing_owner)) try tip(c, x, y - 32, "Walk the park");
    if (!c.ui.settings.minimap) return;
    const size = if (c.ui.large_map and !editing) @min(520, c.height - 180) else if (editing or c.width < 1060) @as(f32, 146) else 208;
    const left = c.width - size - 26;
    const top = y - size - 20;
    const mouse = c.ui.mouse;
    const over = mouse[0] >= left and mouse[1] >= top - 36 and mouse[1] < y and mouse[0] < c.width - 10;
    try c.plate(left, top, size + 16, size + 16);
    try c.ui.map.draw(c, left + 8, top + 8, size, orbit, w);
    _ = c.area(left + 8, top + 8, size, size, .jump);
    if (over and !editing) {
        try c.plate(left, top - 37, size + 16, 43);
        try c.button(left + 7, top - 31, size * 0.5 - 1, 30, if (c.ui.large_map) "Smaller" else "Larger", .map_size, false);
        try c.button(left + 10 + size * 0.5, top - 31, size * 0.5 - 2, 30, "Home", .home, false);
    }
}

pub fn measure(c: Canvas) !void {
    const x = (c.width - 446) * 0.5;
    const y = c.height - 108;
    try c.plate(x, y, 446, 45);
    const a = c.ui.from orelse return c.centered(x, y + 16, 446, "Click the start point. Right-click to put the ruler away.", 12, teal);
    const b = c.ui.to orelse c.ui.hover_point orelse return;
    const dx = b[0] - a[0];
    const dz = b[2] - a[2];
    const bearing = @mod(std.math.radiansToDegrees(std.math.atan2(-dx, dz)), 360);
    var buf: [110]u8 = undefined;
    const prefs = @import("preferences.zig");
    var distance: [32]u8 = undefined;
    var height: [32]u8 = undefined;
    try c.centered(x, y + 16, 446, try print(&buf, "{s}   •   Bearing {d:.0}°   •   Height change {s}", .{ prefs.length(&distance, std.math.hypot(dx, dz), c.ui.settings.dist_unit), bearing, prefs.length(&height, b[1] - a[1], c.ui.settings.height_unit) }), 13, teal);
}
