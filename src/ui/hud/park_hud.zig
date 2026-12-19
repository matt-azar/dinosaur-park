//! Park controls follow scripts/ui/hud.gd. Icon paths come from IconButton.
const std = @import("std");
const hud = @import("hud.zig");
const flow = @import("../clay.zig");
const font = @import("../font.zig");
const Simulation = @import("../../game/simulation/simulation.zig").Simulation;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
const Canvas = hud.Canvas;
const Severity = @import("../../game/simulation/park_log.zig").Severity;
const Text = []const u8;
const print = std.fmt.bufPrint;
const paper = 0xf3e7cb;
const teal = 0x1e4a48;
const ink = 0x2b231d;
const rust = 0xa8432f;
const ochre = 0xc68a2e;
const sand = 0xd8c49a;
const Point = @Vector(2, f32);

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

const dim = 0x554b3f;
const road_paint = 0xe6d6b2;

/// 0.3.1's IconButton (scripts/ui/icon_button.gd): the PlateIcon button
/// style around an 18 px symbol, with an optional name beside it.
fn icon(c: Canvas, x: f32, y: f32, w: f32, h: f32, id: Text, label: Text, action: ?hud.Action, on: bool) !bool {
    const hot = c.area(x, y, w, h, action orelse .block);
    const fg: u32 = if (action == null) dim else if (on) paper else ink;
    if (action == null) {
        try c.box(x, y, w, h, 3, 0xb9a77a);
        try c.box(x + 1, y + 1, w - 2, h - 2, 2, 0xe9dcc0);
    } else {
        try c.box(x, y, w, h, 3, teal);
        if (!on) try c.box(x + 1, y + 1, w - 2, h - 2, 2, if (hot) road_paint else paper);
    }
    const side = 18;
    const left = if (label.len == 0) (w - side) / 2 else 7;
    if (id.len != 0) try font.symbol(c.mesh, c.width, c.height, x + left, y + (h - side) / 2, side, id, fg);
    if (label.len != 0) {
        try c.line(x + left + side + 4, y + (h - Canvas.button_size) / 2, w - left - side - 7, label, Canvas.button_size, fg);
    }
    return hot;
}

/// 0.3.1's tooltip: a solid plate with 14 px text.
fn tip(c: Canvas, x: f32, y: f32, s: Text) !void {
    const size = Canvas.em(14);
    const w = font.measure(s, size, .sans) + 16;
    const left = @min(x, c.width - w - 8);
    try c.box(left, y, w, 29, 8, ochre);
    try c.box(left + 1, y + 1, w - 2, 27, 7, sand);
    try c.box(left + 2, y + 2, w - 4, 25, 6, paper);
    try c.text(left + 8, y + (29 - size) / 2, s, size, ink);
}

pub const Feed = struct {
    const Entry = struct {
        bytes: [256]u8 = undefined,
        level: Severity = .info,
        len: usize = 0,
        life: f32 = 0,
        patient: ?@import("../../game/simulation/entities.zig").Handle = null,
    };
    lines: [7]Entry = @splat(.{}),
    medal: ?Text = null,
    medal_time: f32 = 0,

    pub fn post(self: *Feed, text: Text, level: Severity) void {
        if (text.len == 0) return;
        const last = self.lines.len - 1;
        var n = @min(text.len, self.lines[last].bytes.len);
        while (n > 0 and !std.unicode.utf8ValidateSlice(text[0..n])) n -= 1;
        if (n == 0) return;
        // A burst of identical reports (e.g. lightning and fence damage)
        // refreshes one line per report. The log still keeps each event.
        const remove = for (&self.lines, 0..) |*line, index| {
            if (line.life > 0 and line.level == level and std.mem.eql(u8, line.bytes[0..line.len], text[0..n])) break index;
        } else 0;
        std.mem.copyForwards(Entry, self.lines[remove..last], self.lines[remove + 1 ..]);
        self.lines[last] = .{ .len = n, .life = 10, .level = level };
        @memcpy(self.lines[last].bytes[0..n], text[0..n]);
    }

    pub fn advance(self: *Feed, dt: f32) void {
        for (&self.lines) |*line| line.life = @max(0, line.life - dt);
        self.medal_time = @max(0, self.medal_time - dt);
    }
};

const Column = struct {
    c: Canvas,
    y: f32 = 70,
    obstacles: []const hud.Hit,

    // Only inset rows that actually touch the dock or an open panel. The
    // plate hitboxes already account for UI scale, labels and reserve mode.
    fn row(col: *Column) ?hud.Rect {
        while (col.y + 16 <= col.c.height - 125) : (col.y += 22) {
            var left: f32 = 8;
            var right = col.c.width - 8;
            for (col.obstacles) |hit| {
                if (hit.action != .block) continue;
                const r = hit.rect;
                if (r.y >= col.y + 20 or r.y + r.h <= col.y - 6) continue;
                if (r.x < 195) {
                    left = @max(left, r.x + r.w + 8);
                } else {
                    right = @min(right, r.x - 8);
                }
            }
            if (right - left >= 120) return .{ .x = left, .y = col.y, .w = @min(700, right - left), .h = 22 };
        }
        return null;
    }

    fn feed(col: *Column, news: *const Feed) !void {
        // Width can change within a message. Measure in reading order and
        // drop the oldest report until the newest reports fit together.
        var start: usize = 0;
        while (start < news.lines.len and news.lines[start].life <= 0) start += 1;
        while (start + 1 < news.lines.len) : (start += 1) {
            var probe = col.*;
            for (news.lines[start..]) |*line| {
                if (line.life <= 0) continue;
                if (!try probe.layout(line.bytes[0..line.len], null, false)) break;
            } else break;
        }
        for (news.lines[start..]) |*line| {
            if (line.life <= 0) continue;
            _ = try col.layout(line.bytes[0..line.len], switch (line.level) {
                .info => ink,
                .good => 0x205644,
                .warning => 0x6b5139,
                .alert => 0x913523,
            }, line.level != .info);
        }
    }

    fn write(col: *Column, text: Text, outline: u32) !void {
        _ = try col.layout(text, outline, false);
    }

    fn layout(col: *Column, text: Text, outline: ?u32, link: bool) !bool {
        const c = col.c;
        var rest = text;
        while (rest.len > 0) {
            const r = col.row() orelse return false;
            const line = @import("../management/development.zig").wrap(c, &rest, r.w, 10.25);
            col.y += r.h;
            const color = outline orelse continue;
            const size = 10.25;
            for ([_]Point{ .{ -1.25, -1 }, .{ 1.25, -1 }, .{ -1.25, 1 }, .{ 1.25, 1 }, .{ -1.6, 0 }, .{ 1.6, 0 }, .{ 0, -1.6 }, .{ 0, 1.6 } }) |d|
                try c.text(r.x + d[0], r.y + d[1], line, size, color);
            try c.text(r.x, r.y, line, size, paper);
            // Clickable text only. Instructions and action feedback must
            // never intercept a click on the park.
            if (link and c.ui.used < c.ui.hits.len)
                _ = c.area(r.x, r.y - 3, @min(r.w, c.bodyWidth(line, size)) + 2, 20, .notices);
        }
        col.y += 3;
        return true;
    }
};

pub fn messages(c: Canvas, w: *const Simulation) !void {
    const ui = c.ui;
    var col = Column{ .c = c, .obstacles = ui.hits[0..ui.used] };
    if (ui.intro > 0 and (w.progress.mode == .park or w.isReserve())) {
        try col.write(if (w.isReserve()) "Welcome to the reserve. Release animals from the Herbivores and Carnivores tabs." else "Welcome! The park is not open yet. Dave, your park manager, will take you through it.", 0x145134);
        try col.write("Esc or the menu button (top left) saves, loads and changes settings. Its Controls tab lists every key.", ink);
    }
    if (ui.walk_tips > 0 and w.owner.mode == .foot) {
        var buf: [224]u8 = undefined;
        try col.write(try print(&buf, "Walking. {s} talks to people and uses what is in front. {s} beside a vehicle drives it. {s} goes back to the park view.", .{ ui.settings.label(.use), ui.settings.label(.drive), ui.settings.label(.walk_mode) }), ink);
        try col.write("Carnivores hunt you on foot and in the water. Esc, then Controls, lists every key.", 0x693922);
    }
    const news = &ui.news;
    try col.feed(news);
    if (news.medal_time > 0) if (news.medal) |name| {
        var buffer: [160]u8 = undefined;
        const label = try print(&buffer, "Achievement   •   {s}", .{name});
        const right = c.width - 176 - @as(f32, if (ui.settings.stats and ui.fps != 0) 96 else 0);
        var left: f32 = 10;
        for (col.obstacles) |hit| {
            const r = hit.rect;
            if (hit.action == .block and r.y == 10 and r.x == 10) left = r.x + r.w + 10;
        }
        const width = @min(360, right - left);
        if (width < 218) return col.write(label, teal);
        const x = @max(left, @floor((c.width - width) / 2));
        try c.plate(x, 10, width, 46);
        try font.symbol(c.mesh, c.width, c.height, x + 9, 21, 24, "ui_awards", 0xa06417);
        try c.centered(x + 38, 27, width - 46, label, 12, teal);
    };
}

test "alert layout follows the left edge and avoids park and reserve docks" {
    const t = std.testing;
    var world = Simulation{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const info = hud.Info{ .guests = 0, .dinos = 0, .tick = 0, .paused = true, .speed = 1, .following = null, .can_build = true };
    var ui = hud.Ui{};
    ui.news.post("Thescelosaurus is ill. Check ranger staffing and access to the animal.", .alert);
    for (0..6) |i| {
        var buf: [40]u8 = undefined;
        ui.news.post(try print(&buf, "Fence broken at enclosure {d}.", .{i}), .warning);
    }
    for ([_]bool{ false, true }) |reserve| {
        world.progress.mode = if (reserve) .reserve else .park;
        for ([_]bool{ false, true }) |labels| {
            ui.settings.labels = labels;
            for ([_]Point{ .{ 1568.0 / 0.85, 1024.0 / 0.85 }, .{ 1024, 900 }, .{ 740, 550 } }) |view| {
                ui.used = 0;
                mesh.clear();
                const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = view[0], .height = view[1] };
                try dock(c, info, if (reserve) &world else null);
                const plate = ui.hits[0].rect;
                const start = ui.used;
                try messages(c, &world);
                try t.expect(ui.used >= start + 7);
                var bottom: f32 = 0;
                for (ui.hits[start..ui.used]) |hit| {
                    const r = hit.rect;
                    try t.expect(r.y >= bottom and r.x + r.w <= c.width);
                    try t.expect(ui.hit(r.x + 1, r.y + 5).?.action == .notices);
                    if (r.y + r.h + 3 <= plate.y or r.y >= plate.y + plate.h + 3) {
                        try t.expectEqual(8, r.x);
                    } else try t.expect(r.x >= plate.x + plate.w);
                    bottom = r.y + r.h;
                }
                try t.expect(ui.hit(plate.x + 10, plate.y + 11).?.action == .labels);
            }
        }
    }
}

// A fortnight stays legible in 48 points. Closed days use the same daily
// averages as Park & Tickets. The dot at the right is the live rating.
const rating_extra: f32 = 56;
const feedback = @import("../management/guests_feedback.zig");

fn ratingColor(score: f64) u32 {
    // 0.3.1's GOOD, WARN and BAD at Guest Feedback's 2 and 3.5 star bands.
    return switch (feedback.color(score)) {
        feedback.color(1) => 0x205644,
        feedback.color(0) => 0x913523,
        else => 0x6b5139,
    };
}

/// A status button as wide as its label plus the theme's 9 px margins.
fn fit(c: Canvas, s: Text, size: f32) f32 {
    _ = c;
    return Canvas.labelWidth(s, size) + 18;
}

fn ratingButton(c: Canvas, w: *const Simulation, x: f32) !f32 {
    const live = w.visits.rating() orelse {
        const width = fit(c, "Rating -", Canvas.button_size);
        try c.button(x, 18, width, 33, "", .feedback, false);
        try c.buttonLabel(x, 18, width, 33, "Rating -", ink);
        return width;
    };
    var label: [24]u8 = undefined;
    const text = try print(&label, "Rating {d:.1}", .{5 * live});
    const base = fit(c, text, Canvas.button_size);
    const width = base + rating_extra;
    try c.button(x, 18, width, 33, "", .feedback, false);
    const pressed = c.ui.pressed != null and c.ui.pressed.? == .feedback and c.ui.hits[c.ui.used - 1].rect.contains(c.ui.mouse[0], c.ui.mouse[1]);
    try c.buttonLabel(x, 18, base, 33, text, if (pressed) paper else ratingColor(live));

    const days = w.economy.?.history.rows();
    const recent = days[days.len -| 13..];
    var low = live;
    var high = live;
    var first = recent.len;
    for (recent, 0..) |*row, i| {
        const score = w.visits.books.rating(row.day) orelse continue;
        first = @min(first, i);
        low = @min(low, score);
        high = @max(high, score);
    }
    // Give small changes room to show, with a minimum one-star range so
    // rounding noise can never turn a flat series into a steep climb.
    const span = @max(0.2, high - low);
    const floor = std.math.clamp((low + high - span) / 2, 0, 1 - span);
    const history = recent[first..];
    const left = x + base + 3;
    const right = x + width - 7;
    try c.box(left - 4, 22, right - left + 8, 25, 3, road_paint);
    var last: ?Point = null;
    for (0..history.len + 1) |i| {
        const now = i == history.len;
        const score = if (now) live else w.visits.books.rating(history[i].day) orelse {
            last = null;
            continue;
        };
        const px = if (now) right else left + (right - left) * f(i) / f(history.len);
        const next = Point{ px, 42 - 16 * @as(f32, @floatCast((score - floor) / span)) };
        const color = ratingColor(score);
        if (last) |prev| {
            const d = next - prev;
            const normal = Point{ -d[1], d[0] } * @as(Point, @splat(1 / @sqrt(@reduce(.Add, d * d))));
            try c.quad(prev + normal, next + normal, next - normal, prev - normal, color);
        }
        if (now) try c.box(px - 2.5, next[1] - 2.5, 5, 5, 2.5, color) else try c.rect(px - 1, next[1] - 1, 2, 2, color);
        last = next;
    }
    return width;
}

test "park rating shows live stars and actual daily changes in one Feedback target" {
    const t = std.testing;
    const geo = @import("../../presentation/rendering/mesh.zig");
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    var ui = hud.Ui{};
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    var world = Simulation{ .allocator = t.allocator, .input = undefined, .time = undefined, .visitors = undefined, .population = null, .scenery = undefined };
    _ = try ratingButton(c, &world, 432);
    try t.expect(ui.hit(442, 32).?.action == .feedback);
    try t.expect(ui.hit(515, 32) == null);

    // Day one has only a dot. No line back to an imaginary zero.
    world.economy = .{ .cash = 0, .first = 1, .day = 1, .prices = undefined };
    world.visits.stats.recent_count = 1;
    world.visits.stats.recent_rating = 0.9;
    mesh.clear();
    ui.used = 0;
    _ = try ratingButton(c, &world, 432);
    const one = mesh.vertices.items.len;
    try t.expect(ui.hit(442, 32).?.action == .feedback and ui.hit(562, 32).?.action == .feedback);
    try t.expectEqual(1, ui.used);

    const history = &world.economy.?.history;
    for (58..61) |day| history.append(.{ .day = day, .cash = 0, .debt = 0, .fee = 0, .peak = 0, .totals = .{} });
    world.economy.?.day = 61;
    // A real zero is red. No rating on day 59 breaks the line. Day 60
    // wraps to slot zero in the books and should connect to today.
    world.visits.books.ratings[58] = 1;
    world.visits.books.ratings[0] = 5001;
    mesh.clear();
    ui.used = 0;
    _ = try ratingButton(c, &world, 432);
    try t.expectEqual(one + 18, mesh.vertices.items.len);
    for ([_]f64{ 0, 0.4, 0.7 }) |score| {
        const color = geo.color(ratingColor(score));
        for (mesh.vertices.items) |v| {
            if (std.mem.eql(f32, color[0..3], v.color[0..3])) break;
        } else return error.MissingRatingBand;
    }
}

fn counter(c: Canvas, right: f32, y: f32, line: Text, size: f32) !void {
    const x = right - c.bodyWidth(line, size);
    for ([_]Point{ .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 }, .{ 0, 1.5 } }) |d|
        try c.text(x + d[0], y + d[1], line, size, 0x131817);
    try c.text(x, y, line, size, paper);
}

/// 0.3.1's frame statistics: one outlined line left of the speed panel.
fn diagnostics(c: Canvas, right: f32) !void {
    var buf: [100]u8 = undefined;
    const frame = c.ui.submissions;
    const line = try print(&buf, "{d} fps  {d} draws  {d}k tris", .{ c.ui.fps, frame.calls, frame.triangles / 1000 });
    try counter(c, right - 7, 33 - Canvas.button_size / 2, line, Canvas.button_size);
}

pub fn status(c: Canvas, info: hud.Info, world: ?*Simulation) !void {
    var buf: [100]u8 = undefined;
    var money: [28]u8 = undefined;
    const report = @import("../management/report.zig");
    // 0.3.1: a panel at 10,10 with 8 px margins around one row, 4 px apart.
    const gap = 4;
    const row_h = 33;
    var x: f32 = 18;
    const reserve = world != null and world.?.isReserve();
    x += 34 + gap;
    // The plate goes under the row, so lay the row out before drawing.
    var clock_buf: [120]u8 = undefined;
    const clock = if (world) |w| report.clockLine(&clock_buf, w) else "";
    const clock_text = @ceil(c.bodyWidth(clock, Canvas.button_size));
    const clock_w = @max(170, clock_text);
    const cash_size = Canvas.em(17);
    if (reserve) {
        const s = world.?;
        const n = @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd);
        const dinos = try print(&buf, "Dinosaurs {d}", .{n.dinosaurs});
        const dinos_w = fit(c, dinos, Canvas.button_size);
        try c.plate(10, 10, x + clock_w + gap + dinos_w + 8 - 10, row_h + 16);
        _ = try icon(c, 18, 18, 34, row_h, "ui_menu", "", .menu, false);
        try c.text(x + (clock_w - clock_text) / 2, 18 + (row_h - Canvas.button_size) / 2, clock, Canvas.button_size, report.clockColor(s));
        x += clock_w + gap;
        try c.button(x, 18, dinos_w, row_h, dinos, .census, c.ui.panel == .reserve);
    } else if (info.can_build) {
        const closed = if (world) |s| !s.buildings.open and s.catalog != null and
            (s.buildings.count(s.catalog.?.data(), .entrance, s.time.tick) > 0 or @import("../../game/missions/story.zig").shut(s)) else false;
        const balance = hud.dollars(&money, info.cash orelse 0);
        const guests = try print(&buf, "Guests {d}{s}", .{ info.guests, if (closed) "  (closed)" else "" });
        const cash_w = fit(c, balance, cash_size);
        const guests_w = fit(c, guests, Canvas.button_size);
        var rating_w = fit(c, "Rating -", Canvas.button_size);
        if (world) |w| if (w.visits.rating()) |live| {
            var label: [24]u8 = undefined;
            rating_w = fit(c, try print(&label, "Rating {d:.1}", .{5 * live}), Canvas.button_size) + rating_extra;
        };
        try c.plate(10, 10, x + cash_w + clock_w + guests_w + rating_w + 3 * gap + 8 - 10, row_h + 16);
        _ = try icon(c, 18, 18, 34, row_h, "ui_menu", "", .menu, false);
        try c.button(x, 18, cash_w, row_h, "", .{ .key = 'f' }, false);
        try c.centered(x, 18 + (row_h - cash_size) / 2, cash_w, balance, cash_size, ink);
        x += cash_w + gap;
        const clock_rect = hud.Rect{ .x = x, .y = 18, .w = clock_w, .h = row_h };
        if (world) |w| try c.text(x + (clock_w - clock_text) / 2, 18 + (row_h - Canvas.button_size) / 2, clock, Canvas.button_size, report.clockColor(w));
        x += clock_w + gap;
        const guests_rect = hud.Rect{ .x = x, .y = 18, .w = guests_w, .h = row_h };
        try c.button(x, 18, guests_w, row_h, guests, .report, false);
        x += guests_w + gap;
        if (world) |w| _ = try ratingButton(c, w, x);
        if (world) |s| if (c.ui.panel == .none and info.roster == null and info.visitors == null and info.finances == null and info.editing == null) {
            const mouse = c.ui.mouse;
            if (guests_rect.contains(mouse[0], mouse[1])) try @import("../management/report_attendance.zig").tip(c, s) else if (clock_rect.contains(mouse[0], mouse[1])) try report.seasonTip(c, s);
        };
    } else {
        try c.plate(10, 10, 384, row_h + 16);
        _ = try icon(c, 18, 18, 34, row_h, "ui_menu", "", .menu, false);
        try c.centered(54, 18 + (row_h - Canvas.button_size) / 2, 101, "Field study", Canvas.button_size, ink);
        try c.button(158, 18, 112, row_h, try print(&buf, "Animals {d}", .{info.dinos}), .animals, false);
        try c.centered(273, 18 + (row_h - Canvas.button_size) / 2, 112, try print(&buf, "Guests {d}", .{info.guests}), Canvas.button_size, ink);
    }
    // 0.3.1's speed panel at the top right: four 34x30 buttons, 2 px apart.
    const right = c.width - 10 - 158;
    if (c.ui.settings.stats and c.ui.fps != 0) try diagnostics(c, right);
    try c.plate(right, 10, 158, 46);
    const settings = &c.ui.settings;
    for ([_]u8{ 0, 1, 2, 4 }, [_]Text{ "ui_pause", "ui_play", "ui_fast", "ui_faster" }, 0..) |speed, id, i| {
        const xx = right + 8 + f(i) * 36;
        const active = if (speed == 0) info.paused else !info.paused and info.speed == speed;
        if (try icon(c, xx, 18, 34, 30, id, "", .{ .speed = speed }, active)) {
            try tip(c, xx, 63, switch (speed) {
                0 => try print(&buf, "Pause ({s})", .{settings.label(.pause)}),
                1 => try print(&buf, "Normal speed ({s})", .{settings.label(.speed_1)}),
                2 => try print(&buf, "Fast ({s})", .{settings.label(.speed_2)}),
                else => try print(&buf, "Fastest ({s})", .{settings.label(.speed_3)}),
            });
        }
    }
}

// Match the order of the shipping management dock.
const Window = struct { Text, Text, hud.Action };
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
    .{ "ui_awards", "Achievements", .{ .challenge = .{ .browse = .achievements } } },
};

/// IconButton.set_badge in 0.3.1: a madder dot at the top right corner
/// with the count up to 9.
fn badge(c: Canvas, right: f32, top: f32, count: usize) !void {
    if (count == 0) return;
    var buf: [2]u8 = undefined;
    const value = try print(&buf, "{d}", .{@min(count, 9)});
    const size = Canvas.em(12);
    try c.box(right - 10, top - 1, 14, 14, 7, rust);
    try c.centered(right - 12, top + 6 - size / 2, 18, value, size, paper);
}

/// 0.3.1's dock (hud.gd _build_dock): a plate a little above the middle
/// of the left edge, a flat toggle and a 32 px IconButton per window.
const dock_button = 32;
const dock_wide = 124;
const dock_raise = 80;

fn dockToggle(c: Canvas, x: f32, y: f32, w: f32, labels: bool) !void {
    const hot = c.area(x, y, w, 26, .labels);
    const left = if (labels) x + w - dock_button else x;
    try font.symbol(c.mesh, c.width, c.height, left + 7, y + 4, 18, if (labels) "ui_collapse" else "ui_expand", if (hot) teal else dim);
}

pub fn dock(c: Canvas, info: hud.Info, world: ?*const Simulation) !void {
    const ui = c.ui;
    const labels = ui.settings.labels;
    const w: f32 = if (labels) dock_wide else dock_button;
    if (world != null and world.?.isReserve()) {
        const items = [_]Window{ .{ "ui_reserve", "Reserve", .census }, .{ "ui_journal", "Journal", .journal }, .{ "ui_notices", "Notifications", .notices } };
        const h = 8 + 26 + f(items.len) * (dock_button + 2) + 8;
        const start = @max(64, (c.height - h) * 0.5 - dock_raise);
        try c.plate(10, start, w + 16, h);
        try dockToggle(c, 18, start + 8, w, labels);
        for (items, 0..) |item, i| {
            const top = start + 8 + 28 + f(i) * (dock_button + 2);
            const active = switch (item[2]) {
                .census => ui.panel == .reserve,
                .journal => ui.panel == .journal,
                .notices => ui.panel == .notices,
                else => false,
            };
            if (try icon(c, 18, top, w, dock_button, item[0], if (labels) item[1] else "", item[2], active) and !labels) try tip(c, w + 34, top, item[1]);
            if (item[2] == .journal) try badge(c, 18 + w, top, world.?.story.unread);
        }
        return;
    }
    if (!info.can_build) {
        try c.plate(10, 68, w + 16, dock_button + 16);
        _ = try icon(c, 18, 76, w, dock_button, "ui_journal", if (labels) "Journal" else "", .journal, ui.panel == .journal);
        return;
    }
    const h = 8 + 26 + f(windows.len) * (dock_button + 2) + 8;
    const y = @max(64, (c.height - h) * 0.5 - dock_raise);
    try c.plate(10, y, w + 16, h);
    try dockToggle(c, 18, y + 8, w, labels);
    for (windows, 0..) |item, i| {
        const top = y + 8 + 28 + f(i) * (dock_button + 2);
        const active = switch (item[2]) {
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
            .key => |k| if (k == 'f') info.finances != null else k == 'j' and info.roster != null,
            else => false,
        };
        const hot = try icon(c, 18, top, w, dock_button, item[0], if (labels) item[1] else "", item[2], active);
        if (hot and !labels and !active and ui.panel == .none and info.finances == null and info.visitors == null and info.roster == null) try tip(c, w + 34, top, item[1]);
        const count: usize = switch (item[2]) {
            .key => |k| @intFromBool(k == 'f' and (info.cash orelse 0) < 0),
            .dinosaurs => if (world) |s| @import("../management/hatchery.zig").alerts(s) else 0,
            .journal => if (world) |s| s.story.unread else 0,
            .notices => ui.unread,
            .advice => if (world) |s| s.advisers.unseen(.dave) else 0,
            .paleo => if (world) |s| s.advisers.unseen(.paula) else 0,
            else => 0,
        };
        try badge(c, 18 + w, top, count);
    }
}

fn northNeedle(yaw: f32) Point {
    // World north is +Z. Project onto camera right and screen down.
    return .{ -@sin(yaw), @cos(yaw) };
}

pub fn navigation(c: Canvas, w: *Simulation, orbit: Orbit, editing: bool) !void {
    const layout = @import("../clay.zig");
    // 0.3.1: a 158 by 46 plate with four 34 by 30 buttons every 36 px.
    const strip = layout.anchor(.{ .w = c.width - 10, .h = c.height - 10 }, 158, 46, .end, .end);
    var items: [4]layout.Rect = undefined;
    for (&items, 0..) |*r, i| r.* = .{ .x = strip.x + 8 + 36 * @as(f32, @floatFromInt(i)), .y = strip.y + 8, .w = 34, .h = 30 };
    try c.plate(strip.x, strip.y, strip.w, strip.h);
    var help: ?Text = null;
    var buf: [128]u8 = undefined;
    const settings = &c.ui.settings;
    for (items, 0..) |r, i| {
        const id, const action, const active = switch (i) {
            0 => .{ @as(Text, ""), @as(hud.Action, .north), false },
            1 => .{ "ui_ruler", .ruler, c.ui.measuring },
            2 => .{ "ui_map", .minimap, settings.minimap },
            else => .{ "ui_walk", .walk, c.ui.placing_owner },
        };
        if (try icon(c, r.x, r.y, r.w, r.h, id, "", action, active)) help = switch (i) {
            0 => "Face north",
            1 => try print(&buf, "Measure distance and height   {s}", .{settings.label(.tool_measure)}),
            2 => try print(&buf, "Toggle map   {s}", .{settings.label(.map)}),
            else => try print(&buf, "{s}   {s}", .{ if (w.owner.active()) @as(Text, "Return to overview") else "Walk the park", settings.label(.walk_mode) }),
        };
    }
    const center: Point = .{ items[0].x + items[0].w / 2, items[0].y + items[0].h / 2 };
    try c.box(center[0] - 12, center[1] - 12, 24, 24, 12, teal);
    try c.box(center[0] - 10.5, center[1] - 10.5, 21, 21, 10.5, paper);
    const arrow = northNeedle(orbit.yaw);
    const side = Point{ -arrow[1], arrow[0] } * @as(Point, @splat(3.4));
    try c.tri(center + arrow * @as(Point, @splat(10)), center + side, center - side, rust);
    try c.tri(center - arrow * @as(Point, @splat(7)), center + side, center - side, ink);
    try c.box(center[0] - 1.25, center[1] - 1.25, 2.5, 2.5, 1.25, paper);
    if (!w.isReserve() or !w.owner.active()) try map(c, w, orbit, editing);
    if (help) |text| try tip(c, strip.x - c.bodyWidth(text, Canvas.em(14)) - 32, strip.y - 33, text);
}

pub fn map(c: Canvas, w: *Simulation, orbit: Orbit, editing: bool) !void {
    if (!c.ui.settings.minimap) return;
    const layer = @import("overlay.zig");
    c.ui.map.layers.walking = w.owner.active();
    const box = layer.bounds(c, editing);
    const frame = box.frame(c);
    try c.plate(frame.x, frame.y, frame.w, frame.h);
    try c.ui.map.parkView(c, box.left + 8, box.top + 8, box.side, orbit, w);
    _ = c.area(box.left + 8, box.top + 8, box.side, box.side, .jump);
    try layer.controls(c, box, w.catalog != null and !w.isReserve());
}

test "compass north faces left when the camera faces east" {
    const north = northNeedle(std.math.pi);
    try std.testing.expectApproxEqAbs(@as(f32, -1), north[1], 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, -1), northNeedle(std.math.pi / 2.0)[0], 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 1), northNeedle(-std.math.pi / 2.0)[0], 0.0001);
}

test "retracting a covered illness in the middle of the feed removes its link too" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 900, .height = 580 };
    ui.news.post("Fence damaged", .warning);
    ui.news.post("Sick animal", .alert);
    ui.news.post("Broken gate", .alert);
    ui.news.lines[5].life = 0;
    var col = Column{ .c = c, .obstacles = &.{} };
    try col.feed(&ui.news);
    try t.expectEqual(2, ui.used);
    try t.expectEqual(120, col.y);
}

test "frame statistics fit beside the clock and one slow suggestion stays out of the park log" {
    const t = std.testing;
    var ui = hud.Ui{};
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    ui.settings.preset(2);
    ui.settings.stats = true;
    ui.fps = 175;
    ui.submissions = .{ .calls = 1567, .triangles = 8765432 };
    const info = hud.Info{ .guests = 1200, .dinos = 430, .tick = 8, .paused = false, .speed = 1, .following = null, .can_build = true, .cash = 12345678 };
    for ([_]f32{ 900, 1280, 1920 }) |width| {
        const c = Canvas{ .mesh = &mesh, .width = width, .height = 620, .ui = &ui };
        var areas: usize = 0;
        var vertices: usize = 0;
        for ([_]bool{ false, true }) |enabled| {
            ui.used = 0;
            mesh.clear();
            ui.settings.stats = enabled;
            try status(c, info, null);
            if (enabled) {
                try t.expectEqual(areas, ui.used);
                try t.expect(mesh.vertices.items.len > vertices + 18 * 6);
            } else {
                areas = ui.used;
                vertices = mesh.vertices.items.len;
            }
        }
    }
    const slow = std.time.ns_per_s / 20;
    ui.menu = .graphics;
    for (0..700) |_| ui.watchPerformance(slow, true, true);
    ui.menu = null;
    ui.settings.preset(0);
    for (0..700) |_| ui.watchPerformance(slow, true, true);
    try t.expect(!ui.performance.advised);
    ui.settings.preset(2);
    for (0..601) |_| ui.watchPerformance(slow, true, true);
    const line = ui.news.lines[ui.news.lines.len - 1];
    try t.expect(ui.performance.advised and line.level == .info);
    try t.expect(std.mem.indexOf(u8, line.bytes[0..line.len], "20 FPS") != null);
    ui.news.advance(12);
    for (0..601) |_| ui.watchPerformance(slow, true, true);
    for (ui.news.lines) |l| try t.expect(l.life == 0);
}
