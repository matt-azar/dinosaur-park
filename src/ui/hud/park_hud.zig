//! Park controls follow scripts/ui/hud.gd. Icon paths come from IconButton.
const std = @import("std");
const hud = @import("hud.zig");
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

pub const Feed = struct {
    const Entry = struct {
        bytes: [256]u8 = undefined,
        level: Severity = .info,
        len: usize = 0,
        life: f32 = 0,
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
    left: f32,
    right: f32,
    y: f32 = 98,
    bottom: f32,
    fn feed(col: *Column, news: *const Feed) !void {
        const w = @min(700, col.right - col.left - 10);
        if (w < 120) return;
        // Budget actual wrapped lines from newest to oldest, then draw in
        // chronological order. A narrow gap between panels can fit very few.
        var start = news.lines.len;
        var room = col.bottom - col.y;
        while (start > 0 and room >= 16) {
            const line = &news.lines[start - 1];
            if (line.life <= 0) break;
            var rest = line.bytes[0..line.len];
            while (rest.len != 0 and room >= 16) : (room -= 22)
                _ = @import("../management/development.zig").wrap(col.c, &rest, w, 10.25);
            if (rest.len != 0 and start < news.lines.len) break;
            room -= 3;
            start -= 1;
        }
        for (news.lines[start..]) |*line| {
            try col.write(line.bytes[0..line.len], switch (line.level) {
                .info => ink,
                .good => 0x205644,
                .warning => 0x6b5139,
                .alert => 0x913523,
            });
        }
    }

    fn write(col: *Column, text: Text, outline: u32) !void {
        const c = col.c;
        const w = @min(700, col.right - col.left - 10);
        if (w < 120) return;
        var rest = text;
        while (rest.len > 0 and col.y + 16 <= col.bottom) {
            const line = @import("../management/development.zig").wrap(c, &rest, w, 10.25);
            const size = @min(10.25, 10.25 * w / @max(1, c.bodyWidth(line, 10.25)));
            for ([_]Point{ .{ -1.25, -1 }, .{ 1.25, -1 }, .{ -1.25, 1 }, .{ 1.25, 1 }, .{ -1.6, 0 }, .{ 1.6, 0 }, .{ 0, -1.6 }, .{ 0, 1.6 } }) |d|
                try c.text(col.left + d[0], col.y + d[1], line, size, outline);
            try c.text(col.left, col.y, line, size, paper);
            col.y += 22;
        }
        col.y += 3;
    }
};

// Hud._fit_messages reserves the space between the open window and
// the inspector. These labels have no hit boxes and never own the wheel.
pub fn messages(c: Canvas, w: *const Simulation) !void {
    const ui = c.ui;
    var col = Column{ .c = c, .left = if (w.isReserve()) 14 else if (ui.settings.labels and !w.owner.active()) 168 else 66, .right = c.width, .bottom = c.height - 125 };
    for (ui.hits[0..ui.used]) |hit| {
        if (hit.action != .block) continue;
        const r = hit.rect;
        if (r.y < 60 or r.h < 45) continue;
        if (r.y < 150 and r.x < 195 and r.w > 190) {
            col.left = @max(col.left, r.x + r.w + 8);
        } else if (r.y < 150 and r.x > 195) {
            col.right = @min(col.right, r.x);
        } else if (r.y >= 150 and r.x + r.w > col.left) {
            col.bottom = @min(col.bottom, r.y - 6);
        }
    }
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
        const right = c.width - 176;
        const left: f32 = if (w.isReserve()) 362 else 530;
        const width = @min(360, right - left);
        const x = @max(left, @floor((c.width - width) / 2));
        try c.plate(x, 10, width, 46);
        try font.symbol(c.mesh, c.width, c.height, x + 9, 21, 24, "ui_awards", 0xa06417);
        try c.centered(x + 38, 27, width - 46, label, 12, teal);
    };
}

pub fn status(c: Canvas, info: hud.Info, world: ?*Simulation) !void {
    var buf: [100]u8 = undefined;
    var money: [28]u8 = undefined;
    const x = c.width - 166;
    const closed = if (world) |s| info.can_build and !s.isReserve() and !s.buildings.open and s.catalog != null and
        (s.buildings.count(s.catalog.?.data(), .entrance, s.time.tick) > 0 or @import("../../game/missions/story.zig").shut(s)) else false;
    const extra: f32 = if (closed) 58 else 0;
    try c.plate(10, 10, if (world != null and world.?.isReserve()) 343 else if (info.can_build) 510 + extra else 337, 48);
    _ = try icon(c, 18, 18, 34, 32, "ui_menu", "", .menu, false);
    if (world != null and world.?.isReserve()) {
        const s = world.?;
        const n = @import("../../game/wildlife/stock_birth.zig").census(&s.population.?.herd);
        try @import("../management/report.zig").clock(c, s, 56, 21, 196);
        try c.button(256, 18, 89, 32, try print(&buf, "Dinosaurs {d}", .{n.dinosaurs}), .census, c.ui.panel == .reserve);
    } else if (info.can_build) {
        const cash = info.cash orelse 0;
        try c.button(56, 18, 91, 32, hud.cashBadge(&money, cash), .{ .key = 'f' }, false);
        if (world) |w| {
            try @import("../management/report.zig").clock(c, w, 149, 21, 197);
            const rating = w.visits.rating();
            try c.button(432 + extra, 18, 80, 32, if (rating) |v| try print(&buf, "Rating {d:.1}", .{5 * v}) else "Rating -", .feedback, false);
        }
        const guests = try print(&buf, "Guests {d}{s}", .{ info.guests, if (closed) @as(Text, "  (closed)") else "" });
        try c.button(348, 18, 80 + extra, 32, guests, .report, false);
        if (world) |s| if (c.ui.panel == .none and info.roster == null and info.visitors == null and info.finances == null and info.editing == null) {
            const mouse = c.ui.mouse;
            if (mouse[1] >= 18 and mouse[1] < 50) {
                if (mouse[0] >= 348 and mouse[0] < 428 + extra) try @import("../management/report_attendance.zig").tip(c, s) else if (mouse[0] >= 149 and mouse[0] < 348) try @import("../management/report.zig").seasonTip(c, s);
            }
        };
    } else {
        try c.centered(54, 28, 101, "Field study", 12, ink);
        try c.button(158, 18, 91, 32, try print(&buf, "Animals {d}", .{info.dinos}), .animals, false);
        try c.centered(252, 28, 85, try print(&buf, "Guests {d}", .{info.guests}), 12, ink);
    }
    if (c.ui.settings.stats and c.ui.fps != 0) {
        const fps = try print(&buf, "{d} FPS", .{c.ui.fps});
        const left = x - 13 - c.bodyWidth(fps, 14);
        for ([_]Point{ .{ -1, -1 }, .{ 1, -1 }, .{ -1, 1 }, .{ 1, 1 }, .{ 0, 1.5 } }) |d|
            try c.text(left + d[0], 27 + d[1], fps, 14, 0x131817);
        try c.text(left, 27, fps, 14, paper);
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

fn badge(c: Canvas, w: f32, top: f32, count: usize) !void {
    if (count == 0) return;
    var buf: [8]u8 = undefined;
    try c.box(w + 7, top - 3, 18, 18, 9, rust);
    try c.centered(w + 7, top + 1, 18, if (count > 99) "99+" else try print(&buf, "{d}", .{count}), 10, paper);
}

pub fn dock(c: Canvas, info: hud.Info, world: ?*const Simulation) !void {
    const ui = c.ui;
    const labels = ui.settings.labels;
    const w: f32 = if (labels) 134 else 32;
    const stride = @min(34, @floor((c.height - 208) / 14));
    const h = stride * 14 + 12;
    const y = @max(64, @floor((c.height - h) * 0.33));
    if (world != null and world.?.isReserve()) {
        const start = @max(64, @floor((c.height - 148) * 0.36));
        try c.plate(10, start, w + 16, 148);
        _ = c.area(18, start + 6, w, 34, .labels);
        try font.symbol(c.mesh, c.width, c.height, 18 + (w - 18) / 2, start + 14, 18, if (labels) "ui_collapse" else "ui_expand", ink);
        for ([_]Window{ .{ "ui_reserve", "Reserve", .census }, .{ "ui_journal", "Journal", .journal }, .{ "ui_notices", "Notifications", .notices } }, 0..) |item, i| {
            const top = start + 41 + f(i) * 34;
            const active = switch (item[2]) {
                .census => ui.panel == .reserve,
                .journal => ui.panel == .journal,
                .notices => ui.panel == .notices,
                else => false,
            };
            if (try icon(c, 18, top, w, 30, item[0], if (labels) item[1] else "", item[2], active)) try tip(c, w + 34, top, item[1]);
            if (item[2] == .journal) try badge(c, w, top, world.?.story.unread);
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
        const hot = try icon(c, 18, top, w, stride - 2, item[0], if (labels) item[1] else "", item[2], active);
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
        try badge(c, w, top, count);
    }
    if (world != null and !ui.welcome and info.editing == null and ui.panel == .none and info.following == null and info.finances == null and info.visitors == null and info.roster == null) {
        var yy = c.height - 67;
        for ([_]Text{ "dave", "paula" }, [_]Text{ "Dave here", "Paula here" }, 0..) |id, name, i| {
            if (world.?.advisers.unseen(if (i == 0) .dave else .paula) == 0) continue;
            if (yy < y + h + 6) break;
            try c.plate(10, yy, 130, 55);
            const hot = c.area(10, yy, 130, 55, if (i == 0) .advice else .paleo);
            try c.picture(18, yy + 7, 41, id);
            try c.centered(58, yy + 22, 77, name, 11, if (hot) rust else teal);
            yy -= 59;
        }
    }
}

pub fn navigation(c: Canvas, w: *Simulation, orbit: Orbit, editing: bool) !void {
    const x = c.width - 166;
    const y = c.height - 56;
    try c.plate(x, y, 156, 46);
    if (try icon(c, x + 8, y + 8, 33, 30, "", "", .north, false)) try tip(c, x, y - 32, "Face north");
    const center: Point = .{ x + 24, y + 23 };
    try c.rule(center[0] - 11, center[1] - 11, 22, 22, 11, ink);
    const arrow: Point = .{ @sin(orbit.yaw), @cos(orbit.yaw) };
    const side = Point{ -arrow[1], arrow[0] } * @as(Point, @splat(3));
    const tip_vec = arrow * @as(Point, @splat(11));
    try c.tri(center + tip_vec, center + side, center - side, rust);
    try c.tri(center - tip_vec, center + side, center - side, ink);
    _ = try icon(c, x + 44, y + 8, 33, 30, "ui_ruler", "", .ruler, c.ui.measuring);
    _ = try icon(c, x + 80, y + 8, 33, 30, "ui_map", "", .minimap, c.ui.settings.minimap);
    if (try icon(c, x + 116, y + 8, 33, 30, "ui_walk", "", .walk, c.ui.placing_owner)) try tip(c, x, y - 32, "Walk the park");
    if (!w.isReserve() or !w.owner.active()) try map(c, w, orbit, editing);
}

pub fn map(c: Canvas, w: *Simulation, orbit: Orbit, editing: bool) !void {
    if (!c.ui.settings.minimap) return;
    const layer = @import("overlay.zig");
    const box = layer.bounds(c, editing);

    const width = box.side + 16;
    try c.plate(box.left, box.top, width, width + box.footer);
    try c.ui.map.parkView(c, box.left + 8, box.top + 8, box.side, orbit, w);
    _ = c.area(box.left + 8, box.top + 8, box.side, box.side, .jump);
    try layer.controls(c, box, editing, w.catalog != null and !w.isReserve());
}
