//! The owner's desktop. Shortcuts and Start dispatch the same actions
//! as the park, and reports use the same live controls in a CRT window.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const font = @import("../font.zig");
const geo = @import("../../presentation/rendering/mesh.zig");
const Layer = @import("workstation.zig").Layer;
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const medals = @import("../../game/progression/achievements.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const pinball = @import("pinball_table.zig");
const white = 0xffffff;
const blue = 0x174aaf;
const ink = 0x142747;
const stone = 0xeeeade;

pub const Action = enum { start, overview, stand };
pub const State = struct {
    start: bool = false,
    minimized: bool = false,
    approach: f32 = 0,
};

pub const windows = [_]struct { Text, hud.Action }{
    .{ "Park & Tickets", .report },
    .{ "Park Manager", .advice },
    .{ "Finances", .{ .key = 'f' } },
    .{ "Staff", .{ .key = 'j' } },
    .{ "Marketing", .marketing },
    .{ "Guest Feedback", .feedback },
    .{ "Dinosaurs", .dinosaurs },
    .{ "Paleontology", .paleo },
    .{ "Engineering", .engineering },
    .{ "Objectives", .goals },
    .{ "Journal", .journal },
    .{ "Achievements", .{ .challenge = .{ .browse = .achievements } } },
    .{ "Notifications", .notices },
    .{ "Solitaire", .solitaire },
    .{ "Pinball", .pinball },
};

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

pub fn icon(c: Canvas, i: usize, x: f32, y: f32, side: f32) !void {
    try font.quad(c.mesh, c.width, c.height, .{ x + c.inset, y, side, side }, .{ font.office_x + 64 * f(i), font.office_y, 64, 64 }, white);
}

// Interpolate directly across the two triangles of each strip.
fn shade(c: Canvas, x: f32, y: f32, w: f32, h: f32, top: u32, base: u32) !void {
    const start = c.mesh.vertices.items.len;
    try c.rect(x, y, w, h, top);
    var bottom = geo.color(base);
    bottom[3] = -1;
    const v = c.mesh.vertices.items[start..];
    v[2].color = bottom;
    v[4].color = bottom;
    v[5].color = bottom;
}

pub fn caption(c: Canvas, x: f32, y: f32, name: Text, size: f32) !void {
    try c.text(x + 1, y + 1.5, name, size, 0x143469);
    try c.text(x, y, name, size, white);
}

pub fn bar(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
    try c.box(x, y, w, h, 8, 0x0036a3);
    try c.box(x + 1, y + 1, w - 2, h - 2, 7, 0x388af4);
    try shade(c, x + 3, y + 3, w - 6, 6, 0x73b8ff, 0x216be8);
    try shade(c, x + 2, y + 9, w - 4, h - 14, 0x216be8, 0x0948ca);
    try shade(c, x + 2, y + h - 5, w - 4, 5, 0x0948ca, 0x277aef);
}

// Give the park's reports a common window surround. Their original
// title, navigation, scrollbars and controls remain in charge inside it.
pub fn frame(c: Canvas, x: f32, y: f32, w: f32, h: f32) !void {
    try c.box(x + 2, y + 4, w, h, 8, 0x193050);
    try c.box(x, y, w, h, 8, 0x0039a7);
    try c.box(x + 1, y + 1, w - 2, h - 2, 7, 0x2475ec);
    try c.rect(x + 3, y + 5, w - 6, h - 8, stone);
    try shade(c, x + 3, y + 5, w - 6, 35, 0xffffff, 0xd6e4fa);
    try c.rect(x + 3, y + 40, w - 6, 1, 0x9db6da);
}

pub fn button(c: Canvas, x: f32, y: f32, w: f32, h: f32, text: Text, on: bool, hot: bool, down: bool) !void {
    try c.box(x, y, w, h, 4, if (hot) 0xcb7505 else 0x23446d);
    try c.box(x + 1, y + 1, w - 2, h - 2, 3, if (hot) 0xffcf76 else white);
    if (hot or on) {
        try shade(c, x + 2, y + 2, w - 4, h - 4, if (down) 0x132f77 else 0x438bef, if (down) 0x2860b0 else 0x114cb5);
    } else {
        try shade(c, x + 2, y + 2, w - 4, h - 4, 0xffffff, 0xe0ded4);
        try c.rect(x + 3, y + h - 3, w - 6, 1, 0xcdc7b7);
    }
    const shift: f32 = if (down) 1 else 0;
    try c.centered(x + shift, y + (h - 12) / 2 + shift, w, text, 12, if (hot or on) white else ink);
}

fn label(c: Canvas, mid: f32, y: f32, s: Text, hot: bool) !void {
    const size = @min(13, 13 * 108 / font.measure(s, 13, .sans));
    const w = font.measure(s, size, .sans);
    const x = @round(mid - w / 2);
    if (hot) {
        try c.rect(x - 3, y - 3, w + 6, 20, 0x164dae);
    } else {
        try c.text(x - 1, y, s, size, 0x172c46);
        try c.text(x, y - 1, s, size, 0x172c46);
    }
    try caption(c, x, y, s, size);
}

fn appIcon(c: Canvas, i: usize, x: f32, y: f32, size: f32) !void {
    switch (windows[i][1]) {
        .pinball => try pinball.icon(c, x, y, size),
        .solitaire => try icon(c, 15, x, y, size),
        else => try icon(c, i, x, y, size),
    }
}

fn shortcuts(c: Canvas) !void {
    for (windows, 0..) |entry, i| {
        const x = 64 + 116 * f(i / 5);
        const y = 18 + 116 * f(i % 5);
        const hot = c.area(x - 55, y - 6, 110, 103, entry[1]);
        const shift: f32 = if (hot and c.ui.pressed != null) 2 else 0;
        try appIcon(c, i, x - 30 + shift, y + shift, 60);
        // The small folded shortcut arrow belongs to the shell.
        const a = x - 29 + shift;
        const b = y + 43 + shift;
        try c.rect(a, b, 16, 15, 0x455369);
        try c.rect(a + 1, b + 1, 14, 13, white);
        try c.tri(.{ a + 3, b + 12 }, .{ a + 5, b + 5 }, .{ a + 10, b + 5 }, blue);
        try c.tri(.{ a + 7, b + 2 }, .{ a + 14, b + 6 }, .{ a + 7, b + 10 }, blue);
        const name = entry[0];
        if (std.mem.lastIndexOfScalar(u8, name, ' ')) |sep| {
            try label(c, x, y + 64, name[0..sep], hot);
            try label(c, x, y + 83, name[sep + 1 ..], hot);
        } else try label(c, x, y + 64, name, hot);
    }
}

fn row(c: Canvas, x: f32, y: f32, name: Text, value: Text, color: u32) !void {
    try c.text(x, y, name, 13, ink);
    const size = @min(14, 14 * 122 / font.measure(value, 14, .sans));
    try c.text(x + 273 - font.measure(value, size, .sans), y, value, size, color);
}

fn overview(c: Canvas, s: *Simulation) !void {
    const x = 464;
    const y = 23;
    const w = 312;
    const h = 222;
    _ = c.area(x, y, w, h, .block);
    try c.box(x + 3, y + 5, w, h, 8, 0x1a3554);
    try c.box(x, y, w, h, 8, 0x0036a3);
    try c.rect(x + 1, y + 9, w - 2, h - 10, 0x277aef);
    try bar(c, x, y, w, 37);
    try icon(c, 13, x + 7, y + 4, 29);
    try caption(c, x + 43, y + 11, "Park Monitor", 15);
    const hot = c.area(x + w - 35, y + 4, 31, 29, .{ .desktop = .overview });
    try c.box(x + w - 32, y + 6, 25, 25, 4, white);
    try shade(c, x + w - 30, y + 8, 21, 21, if (hot) 0xadd7ff else 0x64a1f8, if (hot) 0x2c7afd else 0x0641bd);
    try c.rect(x + w - 27, y + 23, 12, 3, white);
    try c.rect(x + 3, y + 37, w - 6, h - 40, stone);
    try c.rect(x + 10, y + 45, w - 20, 138, 0x99a7b5);
    try c.rect(x + 11, y + 46, w - 22, 136, white);
    for ([_]f32{ 73, 127 }) |offset| try c.rect(x + 11, y + offset, w - 22, 27, 0xe9f2ff);
    const book = &s.economy.?;
    var buf: [28]u8 = undefined;
    try row(c, x + 19, y + 53, "Cash", hud.dollars(&buf, book.cash, 122), if (book.cash < 0) 0xb13124 else 0x147432);
    try row(c, x + 19, y + 80, "Yesterday’s profit", hud.dollars(&buf, book.lastProfit(), 122), if (book.lastProfit() < 0) 0xb13124 else ink);
    try row(c, x + 19, y + 107, "Guests in park", try print(&buf, "{d}", .{s.visits.count()}), ink);
    const rating = if (s.visits.rating()) |r| try print(&buf, "{d:.1} / 5", .{5 * r}) else "Unrated";
    try row(c, x + 19, y + 134, "Guest rating", rating, ink);
    try row(c, x + 19, y + 161, "Achievements", try print(&buf, "{d} of {d}", .{ c.ui.awards.count(), medals.catalog.len }), ink);
    const open = s.buildings.open;
    try c.box(x + 16, y + 195, 13, 13, 6.5, if (open) 0x337822 else 0xad3216);
    try c.box(x + 18, y + 196, 8, 7, 3, if (open) 0x8aee56 else 0xff9745);
    try c.text(x + 36, y + 195, if (open) "Open to guests" else "Closed to new guests", 12, ink);
    const day = try print(&buf, "Day {d}", .{book.day});
    try c.text(x + w - 16 - font.measure(day, 12, .sans), y + 195, day, 12, ink);
}

fn startMenu(c: Canvas) !void {
    const x = 3;
    const y = 20;
    const w = 273;
    const h = 580;
    _ = c.area(0, 0, 800, 600, .{ .desktop = .start });
    _ = c.area(x, y, w, h, .block);
    try c.box(x + 4, y + 3, w, h, 7, 0x1c3256);
    try bar(c, x, y, w, 53);
    try icon(c, 13, x + 9, y + 5, 42);
    try caption(c, x + 59, y + 17, "Park Office", 19);
    try c.rect(x, y + 50, w, h - 50, 0x064fc6);
    try c.rect(x + 3, y + 53, w - 6, 3, 0xf69c3d);
    try c.rect(x + 3, y + 56, w - 6, 480, white);
    for (windows, 0..) |entry, i| {
        const top = y + 56 + 32 * f(i);
        const hot = c.area(x + 4, top, w - 8, 32, entry[1]);
        if (hot) try c.rect(x + 4, top, w - 8, 32, 0x236bcd);
        try appIcon(c, i, x + 11, top, 32);
        try c.text(x + 52, top + 9, entry[0], 14, if (hot) white else ink);
    }
    try shade(c, x + 2, y + 536, w - 4, 44, 0x4399f6, 0x0751bc);
    if (c.area(x + 4, y + 537, w - 8, 41, .walk)) try c.rect(x + 4, y + 537, w - 8, 41, 0x154598);
    try icon(c, 0, x + 11, y + 540, 33);
    try caption(c, x + 52, y + 551, "Return to park view", 13);
}

fn gameTab(c: Canvas, x: f32, w: f32, table: bool) !void {
    const active = if (table) c.ui.panel == .pinball else c.ui.panel == .solitaire;
    const action: hud.Action = if (table) (if (active) .{ .pin = .minimize } else .pinball) else if (active) .{ .cards = .minimize } else .solitaire;
    const hover = c.area(x, 604, w, 33, action);
    try c.box(x, 604, w, 33, 4, if (active) 0x0b3388 else 0x8ebcfc);
    try shade(c, x + 2, 606, w - 4, 29, if (active) 0x0d3e9d else if (hover) 0x6cacff else 0x4d96f9, if (active) 0x215ab7 else 0x1e60c7);
    if (table) try pinball.icon(c, x + 6, 607, 26) else try icon(c, 15, x + 6, 607, 26);
    try caption(c, x + 37, 614, if (table) "Pinball" else "Solitaire", 13);
}

fn taskbar(c: Canvas, s: *Simulation, home: bool) !void {
    const state = c.ui.desktop;
    try shade(c, 0, 600, 800, 7, 0x94c9ff, 0x2465dc);
    try shade(c, 0, 607, 800, 28, 0x2465dc, 0x1045b9);
    try shade(c, 0, 635, 800, 5, 0x1045b9, 0x2064e2);
    const hot = c.area(0, 600, 116, 40, .{ .desktop = .start });
    try c.box(0, 600, 119, 40, 14, 0x093780);
    try c.box(0, 600, 116, 40, 13, 0x246d22);
    try c.box(0, 601, 114, 36, 12, if (hot) 0x63c94b else 0x399937);
    try c.rect(0, 600, 36, 40, 0x246d22);
    try c.rect(0, 601, 40, 36, if (hot) 0x63c94b else 0x399937);
    try shade(c, 0, 601, 106, 9, if (hot) 0xb8f199 else 0x8ddd78, if (hot) 0x63c94b else 0x399937);
    try shade(c, 0, 630, 106, 10, if (hot) 0x63c94b else 0x399937, 0x195c27);
    if (state.start) try c.box(0, 602, 115, 36, 12, 0x277c2d);
    try icon(c, 13, 6, 601, 37);
    try caption(c, 47, 611, "Start", 18);

    const selected = home and !state.minimized;
    const over = c.area(128, 604, 179, 33, if (home) .{ .desktop = .overview } else .office);
    try c.box(128, 604, 179, 33, 4, if (selected) 0x0b3388 else 0x8ebcfc);
    try shade(c, 130, 606, 175, 29, if (selected) 0x0d3e9d else if (over) 0x6cacff else 0x4d96f9, if (selected) 0x215ab7 else 0x1e60c7);
    try icon(c, 13, 136, 607, 26);
    try caption(c, 167, 614, if (home) "Park Monitor" else "Desktop", 13);

    var buf: [48]u8 = undefined;
    const now = @import("../management/report.zig").Calendar.read(s);
    const weather = now.sky.warning orelse now.sky.kind;
    const status = try print(&buf, "{s} season   •   {s}{s}", .{ if (now.sky.wet) @as(Text, "Wet") else "Dry", weather.label(), if (now.sky.warning == null) @as(Text, "") else " soon" });
    const cards = c.ui.panel == .solitaire or c.ui.cards.minimized;
    const table = c.ui.panel == .pinball or c.ui.pinball.minimized;
    const w: f32 = if (cards and table) 111 else 176;
    if (cards) try gameTab(c, 316, w, false);
    if (table) try gameTab(c, if (cards) 431 else 316, w, true);
    if (!table and !cards) try c.centered(318, 614, 226, status, 12, white);
    if (c.area(550, 601, 139, 39, if (home) .close else .{ .desktop = .stand }))
        try c.box(550, 604, 139, 33, 4, 0x0a3a99);
    try icon(c, 14, 560, 604, 32);
    try caption(c, 599, 614, "Stand up", 13);
    try c.rect(695, 600, 105, 40, 0x043c91);
    try shade(c, 697, 601, 103, 6, 0x6ae4ff, 0x159edf);
    try shade(c, 697, 607, 103, 33, 0x159edf, 0x0484d2);
    try c.rect(697, 601, 1, 39, 0x70c8fc);
    try c.centered(698, 613, 102, try print(&buf, "{d:0>2}:{d:0>2}", .{ now.minutes / 60, now.minutes % 60 }), 14, white);
}

pub fn draw(c: Canvas, s: *Simulation, info: hud.Info) !void {
    // Keep a dark reveal around the lit surface of the original CRT.
    try c.box(-12, -24, 824, 688, 39, 0x282b2c);
    try c.box(-10, -23, 820, 684, 36, 0x171b1f);
    try c.box(-5, -9, 810, 658, 24, 0x0c1118);
    try c.rect(0, 0, 800, 600, 0x087d7e);
    const ui = c.ui;
    const home = ui.panel == .office and !ui.show_awards;
    if (home) {
        try shortcuts(c);
        if (!ui.desktop.minimized) try overview(c, s);
    } else if (ui.panel == .solitaire) {
        try @import("card_table.zig").draw(c);
    } else if (ui.panel == .pinball) {
        try pinball.draw(c);
    } else {
        var layer = Layer.begin(c);
        const app = Canvas{ .ui = ui, .mesh = c.mesh, .width = 900, .height = 640, .window = &layer };
        try hud.management(app, s, info);
        layer.end(app, c);
    }

    if (ui.panel != .solitaire and ui.panel != .pinball and ui.remaining > 0 and ui.attendant == null and !ui.desktop.start) {
        try c.box(285, 557, 505, 37, 5, 0x3c3c39);
        try c.box(286, 558, 503, 35, 4, 0xffffdd);
        try c.centered(292, 569, 489, ui.notice[0..ui.notice_len], 13, ink);
    }
    if (ui.desktop.start) try startMenu(c);
    try taskbar(c, s, home);
    // The raster rounds into the glass at each corner. Keep all
    // controls on the flat portion so their hit areas need no clipping.
    for ([_]f32{ -1, 1 }) |dx| for ([_]f32{ -1, 1 }) |dy| {
        const x = 400 - dx * 400;
        const y = 320 - dy * 320;
        const rim = [_]f32{ 0, 1, 4, 9, 16 };
        for (1..rim.len) |i| {
            try c.tri(.{ x, y }, .{ x + dx * rim[i - 1], y + dy * rim[5 - i] }, .{ x + dx * rim[i], y + dy * rim[4 - i] }, 0x0c1118);
        }
    };
}
