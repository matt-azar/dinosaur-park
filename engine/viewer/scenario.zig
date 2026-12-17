//! Challenges use the same left-hand title menu and parchment detail
//! panel as the shipping game. Render live goals from the actual rules.
const std = @import("std");
const levels = @import("../scenario.zig");
const records = @import("../achievements.zig");
const hud = @import("hud.zig");
const Canvas = hud.Canvas;
const Sim = @import("../simulation.zig").Simulation;
const Text = []const u8;
const print = std.fmt.bufPrint;
const dark = 0x123f3e;
const ink = 0x392f23;
const green = 0x3d735d;
const amber = 0xa7641c;
const rule = 0xd1b47d;
const cream = 0xfff6df;
pub const Page = enum { exercises, missions, achievements, developer };
pub const Launch = struct { id: levels.Id, edit: bool = false, custom: bool = false };
pub const Action = union(enum) {
    browse: Page,
    back,
    previous,
    next,
    launch: Launch,
    begin,
    retry,
    choose,
    keep_playing,
    summary,
};
pub const Ui = struct {
    page: Page = .exercises,
    offset: usize = 0,
    available: [levels.list.len]bool = @splat(false),
    id: levels.Id = .none,
    editing: bool = false,
    practice: bool = false,
    dismissed: bool = false,
    detail: bool = false,
    new_best: bool = false,

    fn last(self: *const Ui) usize {
        return switch (self.page) {
            .exercises => 4,
            .missions => 4,
            .achievements => (records.catalog.len - 1) / 7 * 7,
            .developer => 8,
        };
    }
    pub fn shift(self: *Ui, forward: bool) void {
        const step: usize = switch (self.page) {
            .exercises, .missions => 2,
            .achievements => 7,
            .developer => 8,
        };
        self.offset = if (forward) @min(self.last(), self.offset + step) else self.offset -| step;
    }
    pub fn modal(self: *const Ui, w: *const Sim) bool {
        const st = &w.scenario;
        if (st.id == .none or st.status == .editing) return false;
        return self.detail or st.status == .ready or ((st.status == .won or st.status == .lost) and (!self.dismissed or st.mission()));
    }
};
pub fn browse(c: Canvas) !void {
    const u = &c.ui.challenge;
    const x = if (c.ui.at_title) @round(c.width - @min(c.width * 0.59, 700)) else @round(c.width * 0.5 - 326);
    const y = @round((c.height - 546) / 2);
    const width = if (c.ui.at_title) @min(c.width - x - 18, 654) else 652;
    const inner = width - 28;
    var buf: [180]u8 = undefined;
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 546);
    try c.title(x + 17, y + 16, "Dinosaur Park", 21, dark);
    try c.text(x + width - 165, y + 22, try print(&buf, "{d} / {d} achievements", .{ c.ui.awards.count(), records.catalog.len }), 12, green);
    const tabs = [_]Page{ .exercises, .missions, .achievements, .developer };
    const step = (inner + 4) / 4;
    for (tabs, [_]Text{ "Exercises", "Missions", "Achievements", "Developer tools" }, 0..) |tag, label, i| {
        if (c.ui.at_title) try c.button(x + 14 + f(i) * step, y + 49, step - 4, 30, label, .{ .challenge = .{ .browse = tag } }, tag == u.page) else if (i == 0) try c.title(x + 16, y + 53, "Achievements", 18, dark);
    }
    switch (u.page) {
        .achievements => try medals(c, x + 14, y + 88, inner),
        .exercises, .missions => {
            const start = if (u.page == .missions) @as(usize, 6) else 0;
            const end = if (u.page == .missions) levels.list.len else 6;
            for (levels.list[start + u.offset .. @min(start + u.offset + 2, end)], 0..) |*def, i| {
                try card(c, def, x + 14, y + 88 + 204 * f(i), inner);
            }
        },
        .developer => {
            try c.text(x + 16, y + 94, "Edit an island, then choose Save or Save and play.", 13, dark);
            try c.text(x + 16, y + 114, "Practice runs keep official records unchanged.", 12, ink);
            for (levels.list[u.offset..@min(levels.list.len, u.offset + 8)], 0..) |def, i| {
                const top = y + 142 + f(i) * 43;
                const saved = u.available[@backingInt(def.id) - 1];
                try c.rect(x + 14, top - 4, inner, 1, rule);
                try c.text(x + 17, top + 9, def.title, 14, ink);
                if (saved) try c.button(x + width - 210, top + 1, 91, 31, "Play edit", .{ .challenge = .{ .launch = .{ .id = def.id, .custom = true } } }, false);
                try c.button(x + width - 111, top + 1, 96, 31, if (saved) "Edit again" else "Edit island", .{ .challenge = .{ .launch = .{ .id = def.id, .edit = true, .custom = saved } } }, saved);
            }
        },
    }
    try c.button(x + 14, y + 501, 139, 32, "Back", .{ .challenge = .back }, true);
    if (u.offset > 0) try c.button(x + width - 229, y + 501, 101, 32, "Previous", .{ .challenge = .previous }, false);
    if (u.offset < u.last()) try c.button(x + width - 119, y + 501, 105, 32, "Next", .{ .challenge = .next }, false);
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
// Show a sentence boundary or an ellipsis when a description needs
// the full briefing. Never leave a clipped word at the bottom of a card.
fn preview(c: Canvas, x: f32, y: f32, width: f32, text: Text) !void {
    var rest = text;
    var buf: [500]u8 = undefined;
    for (0..4) |i| {
        if (rest.len == 0) break;
        var count: usize = 0;
        var it = std.mem.tokenizeScalar(u8, rest, ' ');
        while (it.next()) |word| {
            const end = @intFromPtr(word.ptr) - @intFromPtr(rest.ptr) + word.len;
            if (@import("font.zig").measure(rest[0..end], 12, .sans) > width - 13) break;
            count = end;
        }
        if (count == 0) break;
        const line = if (i == 3 and count < rest.len) try print(&buf, "{s}...", .{rest[0..count]}) else rest[0..count];
        try c.text(x, y + f(i) * 17, line, 12, ink);
        rest = std.mem.trimStart(u8, rest[count..], " ");
    }
}

fn card(c: Canvas, def: *const levels.Definition, x: f32, y: f32, width: f32) !void {
    try c.box(x, y, width, 196, 6, rule);
    try c.box(x + 1, y + 1, width - 2, 194, 5, 0xf8edcf);
    try c.title(x + 10, y + 9, def.title, 17, dark);
    const nickname = def.lesson;
    if (width > 543) try c.centered(x + width - 273, y + 14, 267, nickname, 11, ink);
    try c.paragraph(x + 11, y + 36, width - 22, def.goal, 2);
    try preview(c, x + 11, y + 80, width - 22, def.brief);
    var buf: [160]u8 = undefined;
    var tmp: [48]u8 = undefined;
    const ticks = c.ui.awards.record(def.id);
    const size: Text = if (def.size <= 128) "Small" else if (def.size <= 256) "Medium" else "Large";
    const data = if (def.id.mission()) try print(&buf, "{s} island    •    Best time   {s}", .{ size, if (ticks == 0) "none yet" else levels.timeText(&tmp, ticks) }) else try print(&buf, "{s} island    •    {s} to start", .{ size, hud.dollars(tmp[0..28], def.money, 140) });
    try c.text(x + 10, y + 164, data, 12, green);
    try c.button(x + width - 92, y + 152, 82, 33, "Start", .{ .challenge = .{ .launch = .{ .id = def.id } } }, true);
}
fn medals(c: Canvas, x: f32, y: f32, width: f32) !void {
    const start = c.ui.challenge.offset;
    for (records.catalog[start..@min(records.catalog.len, start + 7)], 0..) |item, i| {
        const top = y + f(i) * 58;
        const days = c.ui.awards.earned(item.id);
        const hidden = days == 0 and item.id == .moby;
        const color: u32 = if (days == 0) 0xb5a88d else amber;
        try c.rect(x, top + 55, width, 1, rule);
        try c.box(x + 4, top + 10, 33, 33, 16, color);
        try c.box(x + 7, top + 13, 27, 27, 13, if (days == 0) 0xddd1b5 else 0xf6bf5b);
        try c.centered(x + 4, top + 20, 33, if (hidden) "?" else if (days == 0) "-" else "★", 14, ink);
        try c.title(x + 49, top + 6, if (hidden) "Secret achievement" else item.title, 16, dark);
        const text = if (hidden) "Discover this achievement in the park." else item.text;
        const len = @import("font.zig").measure(text, 12, .sans);
        try c.text(x + 49, top + 31, text, @min(12, 12 * (width - 54) / @max(len, 1)), ink);
        if (days != 0) {
            const epoch = std.time.epoch.EpochSeconds{ .secs = @as(u64, days) * 86400 };
            const year = epoch.getEpochDay().calculateYearDay();
            const month = year.calculateMonthDay();
            var date: [30]u8 = undefined;
            try c.text(x + width - 88, top + 11, try print(&date, "{d}-{d:0>2}-{d:0>2}", .{ year.year, month.month.numeric(), month.day_index + 1 }), 12, green);
        }
    }
}
pub fn dialog(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    const def = st.id.definition();
    const width = 592;
    const x = (c.width - width) * 0.5;
    const y = (c.height - 366) * 0.5;
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 366);
    const won = st.status == .won;
    const ready = st.status == .ready;
    const done = won or st.status == .lost;
    const title: Text = if (!done) if (st.mission()) @as(Text, "Mission") else "Exercise" else if (won) "Complete" else "Unsuccessful";
    var buf: [240]u8 = undefined;
    try c.text(x + 22, y + 20, if (st.practice) "Practice" else title, 14, if (st.status == .lost) 0xa23721 else amber);
    try c.title(x + 22, y + 48, def.title, 26, dark);
    try c.rect(x + 22, y + 87, width - 44, 1, rule);
    try c.paragraph(x + 22, y + 101, width - 44, def.goal, 2);
    if (done) {
        var total: [32]u8 = undefined;
        var fastest: [32]u8 = undefined;
        const best = c.ui.awards.record(st.id);
        try c.text(x + 22, y + 158, if (won) "Goal reached" else st.reason.label(), 16, if (won) green else 0xa23721);
        try c.text(x + 22, y + 204, try print(&buf, "Time    {s}", .{levels.timeText(&total, st.elapsed)}), 15, ink);
        if (st.mission() and best != 0) try c.text(x + 290, y + 204, try print(&buf, "{s}    {s}", .{ if (c.ui.challenge.new_best) @as(Text, "New best") else "Best", levels.timeText(&fastest, best) }), 15, green);
        try c.button(x + 22, y + 306, 157, 38, "Retry", .{ .challenge = .retry }, true);
        try c.button(x + 188, y + 306, 166, 38, "Try another", .{ .challenge = .choose }, false);
        try c.button(x + 364, y + 306, 206, 38, if (st.mission()) "Return to title" else "Keep managing", if (st.mission()) .to_title else .{ .challenge = .keep_playing }, false);
    } else {
        try c.paragraph(x + 22, y + 145, width - 44, def.brief, 6);
        try c.text(x + 22, y + 270, if (st.mission()) "Missions use a timer and restart from the beginning." else if (st.practice) "This is a practice run." else "You can save the exercise and finish it later.", 12, green);
        try c.button(x + 22, y + 306, 200, 38, if (ready) "Begin" else "Resume", .{ .challenge = if (ready) .begin else .keep_playing }, true);
        try c.button(x + 232, y + 306, 158, 38, "Try another", .{ .challenge = .choose }, false);
        try c.button(x + 400, y + 306, 170, 38, "Return to title", .to_title, false);
    }
}
pub fn objective(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    if (st.id == .none or st.mission() or st.status == .editing or c.ui.panel != .none) return;
    const width = @min(c.width - 215, 624);
    const x = (c.width - width) * 0.5;
    const y: f32 = 69;
    var buf: [192]u8 = undefined;
    try c.plate(x, y, width, 39);
    try c.centered(x + 8, y + 13, width - 109, levels.line(w, &buf), 13, ink);
    try c.button(x + width - 97, y + 5, 91, 29, "Objective", .{ .challenge = .summary }, false);
}
