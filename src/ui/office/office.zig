//! The owner's desktop. Shortcuts and Start dispatch the same actions
//! as the park, and reports use the same live controls in a CRT window.
const std = @import("std");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const clay = @import("../clay.zig");
const Rect = clay.Rect;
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
    try c.buttonLabel(x + shift, y + shift, w, h, text, if (hot or on) white else ink);
}

const shortcut_size = 13;

fn label(c: Canvas, mid: f32, y: f32, s: Text, hot: bool) !void {
    const size = shortcut_size;
    const w = c.bodyWidth(s, size);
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

// The desktop is a virtual 800 × 640 display. The physical CRT projects
// this same layout (including the hit regions) at the current game scale.
pub fn workArea(c: Canvas) Rect {
    var parts: [2]Rect = undefined;
    clay.column(.{ .w = c.width, .h = c.height }, 0, &.{ 0, 40 }, &parts);
    return parts[0];
}

fn shortcuts(c: Canvas) !void {
    const work = workArea(c).inset(9, 12);
    var cols: [3]Rect = undefined;
    clay.row(clay.anchor(work, 408, work.h, .start, .start), 6, &.{ 0, 0, 0 }, &cols);
    for (cols, 0..) |col, j| {
        var rows: [windows.len / cols.len]Rect = undefined;
        clay.column(col, 13, &(@as([rows.len]f32, @splat(0))), &rows);
        for (rows, 0..) |slot, k| {
            const i = j * rows.len + k;
            const entry = windows[i];
            const x = slot.x + slot.w / 2;
            const y = @round(slot.y + (slot.h - 94) / 2);
            const hot = c.area(slot.x, slot.y, slot.w, slot.h, entry[1]);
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
}

fn row(c: Canvas, box: Rect, name: Text, value: Text, color: u32) !void {
    const r = box.inset(10, 0);
    const amount = @min(r.w * 0.65, c.bodyWidth(value, 15) + 1);
    try c.line(r.x, r.y + (r.h - 14) / 2, r.w - amount - 10, name, 14, ink);
    try c.right(r.x + r.w - amount, r.y + (r.h - 15) / 2, amount, value, 15, color);
}

fn overview(c: Canvas, s: *Simulation) !void {
    const panel = clay.anchor(workArea(c).inset(24, 23), 344, 236, .end, .start);
    const x = panel.x;
    const y = panel.y;
    const w = panel.w;
    const h = panel.h;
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
    var sections: [3]Rect = undefined;
    clay.column(panel.inset(10, 0), 0, &.{ 45, 0, 39 }, &sections);
    const table = sections[1];
    try c.rect(table.x, table.y, table.w, table.h, 0x99a7b5);
    var lines: [5]Rect = undefined;
    clay.column(table.inset(1, 1), 0, &.{ 0, 0, 0, 0, 0 }, &lines);
    for (lines, 0..) |line, i| try c.rect(line.x, line.y, line.w, line.h, if (i % 2 == 0) white else 0xe9f2ff);
    const book = &s.economy.?;
    var buf: [28]u8 = undefined;
    try row(c, lines[0], "Cash", hud.dollars(&buf, book.cash), if (book.cash < 0) 0xb13124 else 0x147432);
    try row(c, lines[1], "Yesterday’s profit", hud.dollars(&buf, book.lastProfit()), if (book.lastProfit() < 0) 0xb13124 else ink);
    try row(c, lines[2], "Guests in park", try print(&buf, "{d}", .{s.visits.count()}), ink);
    const rating = if (s.visits.rating()) |r| try print(&buf, "{d:.1} / 5", .{5 * r}) else "Unrated";
    try row(c, lines[3], "Guest rating", rating, ink);
    try row(c, lines[4], "Achievements", try print(&buf, "{d} of {d}", .{ c.ui.awards.count(), medals.catalog.len }), ink);
    const open = s.buildings.open;
    const footer = sections[2].y + 12;
    try c.box(x + 16, footer, 13, 13, 6.5, if (open) 0x337822 else 0xad3216);
    try c.box(x + 18, footer + 1, 8, 7, 3, if (open) 0x8aee56 else 0xff9745);
    try c.text(x + 36, footer, if (open) "Open to guests" else "Closed to new guests", 12, ink);
    const day = try print(&buf, "Day {d}", .{book.day});
    try c.text(x + w - 16 - font.measure(day, 12, .sans), footer, day, 12, ink);
}

fn startMenu(c: Canvas) !void {
    const work = workArea(c);
    const menu = clay.anchor(work.inset(3, 0), 273, @min(580, work.h), .start, .end);
    const x = menu.x;
    const y = menu.y;
    const w = menu.w;
    const h = menu.h;
    _ = c.area(work.x, work.y, work.w, work.h, .{ .desktop = .start });
    _ = c.area(x, y, w, h, .block);
    try c.box(x + 4, y + 3, w, h, 7, 0x1c3256);
    try bar(c, x, y, w, 53);
    try icon(c, 13, x + 9, y + 5, 42);
    try caption(c, x + 59, y + 17, "Park Office", 19);
    try c.rect(x, y + 50, w, h - 50, 0x064fc6);
    try c.rect(x + 3, y + 53, w - 6, 3, 0xf69c3d);
    var sections: [3]Rect = undefined;
    clay.column(menu, 0, &.{ 56, 0, 44 }, &sections);
    const body = sections[1].inset(3, 0);
    try c.rect(body.x, body.y, body.w, body.h, white);
    var items: [windows.len]Rect = undefined;
    clay.column(body.inset(1, 0), 0, &(@as([windows.len]f32, @splat(0))), &items);
    for (windows, items, 0..) |entry, item, i| {
        const hot = c.area(item.x, item.y, item.w, item.h, entry[1]);
        if (hot) try c.rect(item.x, item.y, item.w, item.h, 0x236bcd);
        try appIcon(c, i, item.x + 7, item.y, item.h);
        try c.text(item.x + 48, item.y + (item.h - Canvas.button_size) / 2, entry[0], Canvas.button_size, if (hot) white else ink);
    }
    const footer = sections[2].inset(2, 0);
    try shade(c, footer.x, footer.y, footer.w, footer.h, 0x4399f6, 0x0751bc);
    const back = footer.inset(2, 2);
    if (c.area(back.x, back.y, back.w, back.h, .walk)) try c.rect(back.x, back.y, back.w, back.h, 0x154598);
    try icon(c, 0, back.x + 7, back.y + 3, 33);
    try caption(c, back.x + 48, back.y + (back.h - Canvas.button_size) / 2, "Return to park view", Canvas.button_size);
}

fn tab(c: Canvas, r: Rect, name: Text, index: ?usize, action: hud.Action, selected: bool) !void {
    const hot = c.area(r.x, r.y, r.w, r.h, action);
    try c.box(r.x, r.y, r.w, r.h, 4, if (selected) 0x0b3388 else 0x8ebcfc);
    try shade(c, r.x + 2, r.y + 2, r.w - 4, r.h - 4, if (selected) 0x0d3e9d else if (hot) 0x6cacff else 0x4d96f9, if (selected) 0x215ab7 else 0x1e60c7);
    if (index) |i| try appIcon(c, i, r.x + 6, r.y + 3, 26) else try icon(c, 13, r.x + 6, r.y + 3, 26);
    try caption(c, r.x + 37, r.y + (r.h - Canvas.button_size) / 2, name, Canvas.button_size);
}

fn taskbar(c: Canvas, s: *Simulation, home: bool) !void {
    const state = c.ui.desktop;
    const rail = clay.anchor(.{ .w = c.width, .h = c.height }, c.width, 40, .start, .end);
    var cells: [5]Rect = undefined;
    clay.row(rail, 7, &.{ 108, 150, 0, 132, 105 }, &cells);
    const y = rail.y;
    try shade(c, 0, y, rail.w, 7, 0x94c9ff, 0x2465dc);
    try shade(c, 0, y + 7, rail.w, 28, 0x2465dc, 0x1045b9);
    try shade(c, 0, y + 35, rail.w, 5, 0x1045b9, 0x2064e2);
    const start = cells[0];
    const hot = c.area(start.x, start.y, start.w, start.h, .{ .desktop = .start });
    try c.box(0, y, start.w + 3, 40, 14, 0x093780);
    try c.box(0, y, start.w, 40, 13, 0x246d22);
    try c.box(0, y + 1, start.w - 2, 36, 12, if (hot) 0x63c94b else 0x399937);
    try c.rect(0, y, 36, 40, 0x246d22);
    try c.rect(0, y + 1, 40, 36, if (hot) 0x63c94b else 0x399937);
    try shade(c, 0, y + 1, start.w - 10, 9, if (hot) 0xb8f199 else 0x8ddd78, if (hot) 0x63c94b else 0x399937);
    try shade(c, 0, y + 30, start.w - 10, 10, if (hot) 0x63c94b else 0x399937, 0x195c27);
    if (state.start) try c.box(0, y + 2, start.w - 1, 36, 12, 0x277c2d);
    try icon(c, 13, 6, y + 1, 37);
    try caption(c, 47, y + (start.h - Canvas.button_size) / 2, "Start", Canvas.button_size);

    try tab(c, cells[1].inset(0, 4), if (home) "Park Monitor" else "Desktop", null, if (home) .{ .desktop = .overview } else .office, home and !state.minimized);
    var buf: [48]u8 = undefined;
    const now = @import("../management/report.zig").Calendar.read(s);
    const weather = now.sky.warning orelse now.sky.kind;
    const status = try print(&buf, "{s} season • {s}{s}", .{ if (now.sky.wet) @as(Text, "Wet") else "Dry", weather.label(), if (now.sky.warning == null) @as(Text, "") else " soon" });
    const cards = c.ui.panel == .solitaire or c.ui.cards.minimized;
    const table = c.ui.panel == .pinball or c.ui.pinball.minimized;
    const area = cells[2].inset(0, 4);
    var apps: [2]Rect = undefined;
    clay.row(area, 4, &.{ 0, 0 }, &apps);
    const one = clay.anchor(area, 176, area.h, .start, .center);
    if (cards) try tab(c, if (table) apps[0] else one, "Solitaire", 13, if (c.ui.panel == .solitaire) .{ .cards = .minimize } else .solitaire, c.ui.panel == .solitaire);
    if (table) try tab(c, if (cards) apps[1] else one, "Pinball", 14, if (c.ui.panel == .pinball) .{ .pin = .minimize } else .pinball, c.ui.panel == .pinball);
    if (!table and !cards) try c.centered(area.x, area.y + 10, area.w, status, 12, white);

    const stand = cells[3];
    if (c.area(stand.x, stand.y, stand.w, stand.h, if (home) .close else .{ .desktop = .stand }))
        try c.box(stand.x, stand.y + 4, stand.w, stand.h - 8, 4, 0x0a3a99);
    try icon(c, 14, stand.x + 10, stand.y + 4, 32);
    try caption(c, stand.x + 49, stand.y + (stand.h - Canvas.button_size) / 2, "Stand up", Canvas.button_size);
    const tray = cells[4];
    try c.rect(tray.x, tray.y, tray.w, tray.h, 0x043c91);
    try shade(c, tray.x + 2, tray.y + 1, tray.w - 2, 6, 0x6ae4ff, 0x159edf);
    try shade(c, tray.x + 2, tray.y + 7, tray.w - 2, 33, 0x159edf, 0x0484d2);
    try c.rect(tray.x + 2, tray.y + 1, 1, 39, 0x70c8fc);
    try c.centered(tray.x + 3, tray.y + 14, tray.w - 3, try print(&buf, "{d:0>2}:{d:0>2}", .{ now.minutes / 60, now.minutes % 60 }), 12, white);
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
        const notice = clay.anchor(workArea(c).inset(10, 6), 505, 37, .end, .end);
        try c.box(notice.x, notice.y, notice.w, notice.h, 5, 0x3c3c39);
        try c.box(notice.x + 1, notice.y + 1, notice.w - 2, notice.h - 2, 4, 0xffffdd);
        try c.centered(notice.x + 8, notice.y + 12, notice.w - 16, ui.notice[0..ui.notice_len], 13, ink);
    }
    if (ui.desktop.start) {
        ui.tip_len = 0;
        try startMenu(c);
    }
    try taskbar(c, s, home);
    try @import("../management/development.zig").tooltip(c);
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

// Both games share the shell. Keep the actual board at its original
// resolution: pinball ball and flipper positions are physical coordinates.
pub fn gameBar(c: Canvas, title: Text, toolbar: Rect, minimize: hud.Action) !void {
    const header = Rect{ .x = 10, .y = 6, .w = c.width - 20, .h = toolbar.y - 6 };
    try c.box(header.x, header.y, header.w, workArea(c).h - 12, 7, 0x06389b);
    try bar(c, header.x, header.y, header.w, header.h);
    var cells: [4]Rect = undefined;
    clay.row(header.inset(4, 1), 0, &.{ 36, 0, 30, 30 }, &cells);
    const app = cells[0];
    if (minimize == .pin) try pinball.icon(c, app.x + 2, app.y, 30) else try icon(c, 15, app.x + 2, app.y, 30);
    try caption(c, cells[1].x + 3, cells[1].y + (cells[1].h - 16) / 2, title, 16);
    for (cells[2..], [_]hud.Action{ minimize, .close }, 0..) |r, action, i| {
        const hot = c.area(r.x, r.y, r.w, r.h, action);
        const b = clay.anchor(r, 26, 25, .center, .center);
        const color: u32 = if (i == 0) (if (hot) @as(u32, 0x559af2) else 0x2061db) else if (hot) 0xff683e else 0xd74124;
        try c.box(b.x, b.y, b.w, b.h, 4, white);
        try c.box(b.x + 2, b.y + 2, b.w - 4, b.h - 4, 3, color);
        if (i == 0) try c.rect(b.x + 5, b.y + 17, 12, 3, white) else try font.symbol(c.mesh, c.width, c.height, b.x + 4, b.y + 3, 18, "ui_close", white);
    }
    try c.rect(toolbar.x, toolbar.y, toolbar.w, toolbar.h, stone);
    const paused = clay.anchor(toolbar, 120, 13, .end, .center);
    try c.rect(paused.x, paused.y, 4, 13, 0x465c76);
    try c.rect(paused.x + 7, paused.y, 4, 13, 0x465c76);
    try c.text(paused.x + 19, paused.y, "Park paused", 13, 0x35475c);
}

pub fn gameMenu(c: Canvas, r: Rect, name: Text, action: ?hud.Action) !void {
    const hot = if (action) |a| c.area(r.x, r.y, r.w, r.h, a) else false;
    if (hot) try c.rect(r.x, r.y, r.w, r.h, 0x145ec7);
    try c.buttonLabel(r.x, r.y, r.w, r.h, name, if (hot) white else if (action == null) 0x797a76 else ink);
}

pub fn gameDialog(c: Canvas, bounds: Rect, title: Text, lines: []const Text, accept: ?struct { Text, hud.Action }, cancel: Text, dismiss: hud.Action, won: bool) !void {
    _ = c.area(bounds.x, bounds.y, bounds.w, bounds.h, .block);
    const r = clay.anchor(bounds, 560, 132 + f(lines.len) * 30, .center, .center);
    var parts: [3]Rect = undefined;
    clay.column(r, 0, &.{ 39, 0, 55 }, &parts);
    try c.box(r.x + 3, r.y + 4, r.w, r.h, 7, 0x142747);
    try c.box(r.x, r.y, r.w, r.h, 7, 0x0b56c4);
    try bar(c, r.x, r.y, r.w, parts[0].h);
    if (dismiss == .pin) try pinball.icon(c, r.x + 7, r.y + 3, 33) else try icon(c, if (won) 11 else 15, r.x + 7, r.y + 3, 33);
    try caption(c, r.x + 48, r.y + 11, title, 16);
    try c.rect(r.x + 3, parts[1].y, r.w - 6, r.h - parts[0].h - 3, stone);

    var rows: [8]Rect = undefined;
    const heights: [rows.len]f32 = @splat(30);
    clay.flow(parts[1].inset(22, 0), true, .start, .center, 0, heights[0..lines.len], -1, rows[0..lines.len]);
    for (lines, rows[0..lines.len]) |line, box| {
        if (lines.len == 1) try c.centered(box.x, box.y + 8, box.w, line, 14, ink) else try c.line(box.x, box.y + 8, box.w, line, 14, ink);
    }
    var buttons: [2]Rect = undefined;
    const offset: usize = if (accept == null) 1 else 0;
    const widths = [_]f32{ 144, 144 };
    clay.flow(parts[2], false, .center, .start, 14, widths[offset..], 36, buttons[offset..]);
    if (accept) |choice| try gameButton(c, buttons[0], choice[0], choice[1], true);
    try gameButton(c, buttons[1], cancel, dismiss, accept == null);
}

fn gameButton(c: Canvas, r: Rect, name: Text, action: hud.Action, on: bool) !void {
    const hot = c.area(r.x, r.y, r.w, r.h, action);
    try button(c, r.x, r.y, r.w, r.h, name, on, hot, hot and c.ui.pressed != null and std.meta.eql(c.ui.pressed.?, action));
}

test "office Clay shortcuts and Start point to the same apps and game dialogs capture clicks" {
    const t = std.testing;
    var ui = hud.Ui{ .at_desk = true, .panel = .office };
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 800, .height = 640 };
    try shortcuts(c);
    try t.expectEqual(windows.len, ui.used);
    for (windows, ui.hits[0..ui.used]) |entry, h| {
        const r = h.rect;
        try t.expect(r.y + r.h <= workArea(c).h);
        try t.expect(r.x + r.w <= c.width - 24 - 344);
        var words = std.mem.splitScalar(u8, entry[0], ' ');
        while (words.next()) |word| try t.expect(c.bodyWidth(word, shortcut_size) + 6 <= r.w);
        try t.expect(std.meta.eql(entry[1], ui.hit(r.x + r.w / 2, r.y + r.h / 2).?.action));
    }
    try startMenu(c);
    for (windows, 0..) |entry, i| {
        const h = ui.hit(100, 92 + 32 * f(i)).?;
        try t.expect(std.meta.eql(entry[1], h.action));
    }
    try t.expect(ui.hit(100, 580).?.action == .walk);

    ui.used = 0;
    ui.panel = .solitaire;
    ui.cards.start(10);
    const cards = @import("card_table.zig");
    try cards.draw(c);
    try t.expect(ui.hit(82, 130).?.action.cards == .draw);
    try t.expect(ui.hit(742, 22).?.action.cards == .minimize);
    ui.cards.dialog = .restart;
    try cards.draw(c);
    try t.expect(ui.hit(82, 130).?.action == .block);
    try t.expect(ui.hit(325, 340).?.action.cards == .confirm);
    try t.expect(ui.hit(475, 340).?.action.cards == .dismiss);

    ui.used = 0;
    ui.panel = .pinball;
    ui.pinball.restart();
    try pinball.draw(c);
    try t.expect(ui.hit(492, 555).?.action.pin == .left);
    try t.expect(ui.hit(610, 555).?.action.pin == .launch);
    try t.expect(ui.hit(740, 555).?.action.pin == .right);
    ui.pinball.help = true;
    try pinball.draw(c);
    try t.expect(ui.hit(610, 555).?.action == .block);
    try t.expect(ui.hit(400, 465).?.action.pin == .cancel);
}
