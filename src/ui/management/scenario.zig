//! Challenges use the same left-hand title menu and parchment detail
//! panel as the shipping game. Render live goals from the actual rules.
const std = @import("std");
const clay = @import("../clay.zig");
const levels = @import("../../game/missions/scenario.zig");
const edition = @import("../../web/edition.zig");
const list = @import("../../game/missions/scenarios/list.zig");
const Preferences = @import("preferences.zig").Preferences;
const records = @import("../../game/progression/achievements.zig");
const designs = @import("designs.zig");
const edits = @import("designs_form.zig");
const design_ui = @import("designs_ui.zig");
const hud = @import("../hud/hud.zig");
const Canvas = hud.Canvas;
const Sim = @import("../../game/simulation/simulation.zig").Simulation;
const Text = []const u8;
const print = std.fmt.bufPrint;
const dark = 0x123f3e;
const ink = 0x392f23;
const green = 0x3d735d;
const amber = 0xa7641c;
const rule = 0xd1b47d;
const cream = 0xfff6df;
pub const Page = enum { exercises, missions, achievements, developer };
pub const Launch = struct { id: levels.Id, edit: bool = false, custom: bool = false, variant: u32 = 0 };
pub const Action = union(enum) {
    browse: Page,
    back,
    previous,
    next,
    launch: Launch,
    design: edits.Action,
    begin,
    retry,
    choose,
    keep_playing,
    summary,
    conditions: u8,
};
pub const Ui = struct {
    page: Page = .exercises,
    offset: usize = 0,
    focus_entry: ?usize = null,
    form: edits.Form = .{},
    library: designs.Index = .{},
    id: levels.Id = .none,
    editing: bool = false,
    practice: bool = false,
    dismissed: bool = false,
    detail: bool = false,
    conditions: u8 = 0,
    new_best: bool = false,

    pub fn refresh(self: *Ui, profile: ?std.Io.Dir, io: std.Io) void {
        self.form = .{};
        self.focus_entry = null;
        self.library.refresh(profile, io);
        self.offset = @min(self.offset, self.last());
    }

    pub fn design(self: *Ui, profile: ?std.Io.Dir, io: std.Io, a: edits.Action) !void {
        if (self.page != .developer) return;
        const target = self.form.action(&self.library, profile, io, a) catch |err| {
            self.form.report(err);
            return;
        };
        if (target) |key| {
            self.refresh(profile, io);
            self.focus_entry = self.library.find(key);
        }
    }

    pub fn typing(self: *const Ui) bool {
        return self.page == .developer and self.form.typing();
    }
    pub fn insert(self: *Ui, text: Text) void {
        if (self.typing()) self.form.insert(text);
    }
    pub fn editKey(self: *Ui, physical: u32) bool {
        return self.page == .developer and self.form.keypress(physical);
    }

    fn practices(self: *const Ui) usize {
        var count: usize = 0;
        for (self.library.rows[0..self.library.count]) |*entry| {
            if (!entry.broken and entry.saved and entry.key.id.mission() == (self.page == .missions)) count += 1;
        }
        return count;
    }

    fn last(self: *const Ui) usize {
        return switch (self.page) {
            .exercises => (5 + self.practices()) / 2 * 2,
            .missions => (4 + self.practices()) / 2 * 2,
            .achievements => (records.catalog.len - 1) / 7 * 7,
            .developer => (@max(self.library.count, levels.list.len) - 1) / 8 * 8,
        };
    }
    pub fn shift(self: *Ui, forward: bool) void {
        if (self.form.key != null) return self.form.wheel(forward);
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
const frame = @import("menu_frame.zig");

pub fn browse(c: Canvas) !void {
    const u = &c.ui.challenge;
    if (c.ui.at_desk and c.ui.menu == null) return officeAwards(c);
    if (u.page == .developer and u.form.key != null) {
        const left = @min(c.width * 0.3, c.width - 668);
        const editor = clay.anchor(.{ .x = left, .w = c.width - left, .h = c.height }, 656, 546, .center, .center);
        const x = editor.x;
        const y = editor.y;
        _ = c.area(0, 0, c.width, c.height, .block);
        try c.plate(x, y, 656, 546);
        return design_ui.draw(c, x + 14, y, 628);
    }
    if (u.page == .achievements and !c.ui.at_title and !c.ui.at_desk and c.ui.menu == null) {
        const panel = c.besideDock();
        const w: f32 = 576;
        const h: f32 = 490;
        try panel.plate(16, 64, w, h);
        var head: [2]clay.Rect = undefined;
        clay.row(.{ .x = 24, .y = 72, .w = w - 16, .h = 30 }, 8, &.{ 0, 34 }, &head);
        const size: f32 = 21.0 * 34.0 / 48.0;
        const head_col = @import("kit.zig").head;
        try panel.titleLine(head[0].x, head[0].y + (head[0].h - size) / 2, head[0].w, "Achievements", size, head_col);
        try panel.control(head[1], "", .{ .challenge = .back }, false);
        const hot = panel.ui.hits[panel.ui.used - 1].rect.contains(panel.ui.mouse[0], panel.ui.mouse[1]);
        const glyph = clay.anchor(head[1], 18, 18, .center, .center);
        try @import("../font.zig").symbol(panel.mesh, panel.width, panel.height, panel.inset + glyph.x, glyph.y, glyph.w, "ui_close", if (hot) head_col else frame.ink);
        try achievements(panel, .{ .x = 24, .y = 106, .w = w - 16 }, true);
        return;
    }
    const active: frame.Tab = switch (u.page) {
        inline else => |tag| @field(frame.Tab, @tagName(tag)),
    };
    const allow = (c.ui.mode == .sandbox or c.ui.mode == .park) and u.id == .none;
    const body = try frame.begin(c, active, allow, if (c.ui.at_title or c.ui.menu == null) .{ .challenge = .back } else .close);
    switch (u.page) {
        .achievements => try achievements(c, body, false),
        .developer => try developer(c, body),
        .exercises, .missions => try challenges(c, body),
    }
}

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

// The office window has its own dimensions, fonts and navigation.
fn officeAwards(c: Canvas) !void {
    const u = &c.ui.challenge;
    const x = @round(c.width * 0.5 - 326);
    const y = @round((c.height - 546) / 2);
    var buf: [80]u8 = undefined;
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, 652, 546);
    try c.title(x + 17, y + 16, "Dinosaur Park", 21, dark);
    try c.text(x + 487, y + 22, try print(&buf, "{d} / {d} achievements", .{ c.ui.awards.count(), records.catalog.len }), 12, green);
    try c.title(x + 16, y + 53, "Achievements", 18, dark);
    try medals(c, x + 14, y + 88, 624);
    try c.button(x + 14, y + 501, 180, 32, "Back to the computer", .{ .challenge = .back }, true);
    if (u.offset > 0) try c.button(x + 423, y + 501, 101, 32, "Previous", .{ .challenge = .previous }, false);
    if (u.offset < u.last()) try c.button(x + 533, y + 501, 105, 32, "Next", .{ .challenge = .next }, false);
}

fn developer(c: Canvas, b: frame.Body) !void {
    const u = &c.ui.challenge;
    if (u.library.count == 0) u.library.reset();
    if (u.focus_entry) |index| {
        c.ui.scroll = index;
        u.focus_entry = null;
    }
    const first = try b.scroll(c, u.library.count, 8);
    try c.text(b.x, b.y + 5, "Edit the briefing and rules or change the island itself.", 10, frame.ink);
    try c.text(b.x, b.y + 30, if (u.library.truncated) "The design list is full." else "Saved practices leave official records unchanged.", 10, frame.dim);
    var items: [8]clay.Rect = undefined;
    const heights: [items.len]f32 = @splat(42);
    clay.column(.{ .x = b.x, .y = b.y + 55, .w = b.w - 20, .h = frame.height - 55 }, 7, &heights, &items);
    for (u.library.rows[first..@min(u.library.count, first + 8)], 0..) |*entry, i| {
        var buf: [180]u8 = undefined;
        const y = items[i].y;
        var parts: [4]clay.Rect = undefined;
        clay.row(items[i], 6, &.{ 0, 80, 90, 100 }, &parts);
        const key = entry.key;
        const saved = entry.saved;
        try c.rect(b.x, y - 4, items[i].w, 1, rule);
        const tag: Text = if (entry.broken) "Unreadable file" else if (key.variant != 0) try print(&buf, "Copy {d}   •   {s}", .{ key.variant, key.id.definition().title }) else if (entry.island) "Saved island" else if (saved) "Edited rules" else if (key.id.mission()) "Mission" else "Exercise";
        try c.titleLine(b.x + 3, y + 3, parts[0].w - 6, entry.spec.text(.title), 12, frame.teal);
        try c.line(b.x + 3, y + 24, parts[0].w - 6, tag, 10, if (saved) amber else frame.dim);
        try c.button(parts[1].x, y + 4, parts[1].w, 30, "Details", .{ .challenge = .{ .design = .{ .select = key } } }, false);
        if (!edition.playable(entry.spec.size)) {
            try c.centered(parts[2].x, y + 14, parts[2].w + 6 + parts[3].w, edition.label, 10, frame.dim);
            continue;
        }
        if (entry.broken) continue;
        try c.button(parts[2].x, y + 4, parts[2].w, 30, if (saved) "Play edit" else "Play", .{ .challenge = .{ .launch = .{ .id = key.id, .custom = saved, .variant = key.variant } } }, false);
        try c.button(parts[3].x, y + 4, parts[3].w, 30, if (entry.island) "Edit again" else "Edit island", .{ .challenge = .{ .launch = .{ .id = key.id, .edit = true, .custom = saved, .variant = key.variant } } }, false);
    }
}

// Reserve the exact date width beside each achievement title.
fn earnedDate(c: Canvas, days: u32, right: f32, y: f32, size: f32, color: u32) !f32 {
    if (days == 0) return 0;
    const epoch = std.time.epoch.EpochSeconds{ .secs = @as(u64, days) * 86400 };
    const year = epoch.getEpochDay().calculateYearDay();
    const month = year.calculateMonthDay();
    var buf: [30]u8 = undefined;
    const date = try print(&buf, "{d}-{d:0>2}-{d:0>2}", .{ year.year, month.month.numeric(), month.day_index + 1 });
    const width = c.bodyWidth(date, size);
    try c.text(right - width, y, date, size, color);
    return width + 8;
}

// Both the title and office lists mask the same secret until the
// profile records its date. Keep the original wording in both places.
fn displayMedal(item: records.Medal, days: u32) records.Medal {
    if (days != 0 or item.id != .moby) return item;
    return .{ .id = .moby, .title = "???", .text = "A secret. Find out how to earn it." };
}

// 0.3.1's Achievements.fill: a count, then a 26 px medal beside the
// title and its date (15 px) over the requirement (13 px), 46 px a row in dock.
fn achievements(c: Canvas, b: frame.Body, dock: bool) !void {
    const em15 = Canvas.button_size;
    const em13 = Canvas.em(13);
    const page: usize = if (dock) 9 else 8;
    const step: f32 = if (dock) 46 else 50;
    const first = try b.scroll(c, records.catalog.len, page);
    var buf: [80]u8 = undefined;
    try c.text(b.x, b.y + 16 - em15, try print(&buf, "{d} of {d} earned.", .{ c.ui.awards.count(), records.catalog.len }), em15, frame.ink);
    for (records.catalog[first..@min(records.catalog.len, first + page)], 0..) |item, i| {
        const top = b.y + (if (dock) @as(f32, 34) else 30) + step * @as(f32, @floatFromInt(i));
        const days = c.ui.awards.earned(item.id);
        const shown = displayMedal(item, days);
        const hidden = days == 0 and item.id == .moby;
        const my = top + if (dock) @as(f32, 0) else 8;
        try c.box(b.x, my, 26, 26, 13, if (days > 0) 0x8c661f else 0x8c917f);
        try c.box(b.x + 2, my + 2, 22, 22, 11, if (days > 0) 0xfac75c else frame.paper);
        if (days > 0) try c.box(b.x + 7, my + 7, 12, 12, 6, 0xffe699);
        if (hidden) try c.centered(b.x, my + 13 - em13 / 2, 26, "?", em13, frame.dim);
        var title: [96]u8 = undefined;
        const name = if (days == 0) shown.title else blk: {
            const epoch = std.time.epoch.EpochSeconds{ .secs = @as(u64, days) * 86400 };
            const year = epoch.getEpochDay().calculateYearDay();
            const month = year.calculateMonthDay();
            break :blk try print(&title, "{s}   {d}-{d:0>2}-{d:0>2}", .{ shown.title, year.year, month.month.numeric(), month.day_index + 1 });
        };
        try c.line(b.x + 36, top + (if (dock) @as(f32, 8) else 16) - em15, b.w - 48, name, em15, frame.ink);
        try c.line(b.x + 36, top + (if (dock) @as(f32, 28) else 36) - em13, b.w - 48, shown.text, em13, frame.ink);
    }
}

fn challenges(c: Canvas, b: frame.Body) !void {
    const u = &c.ui.challenge;
    const missions = u.page == .missions;
    // A double pass keeps user-written goals and briefings intact. Only
    // visible lines produce geometry. A wheel step is a single line.
    for ([_]bool{ false, true }) |draw| {
        var y = if (draw) b.y - f(c.ui.scroll) * 25 else b.y;
        if (!missions) {
            if (draw and b.inside(y, 20)) try c.text(b.x, y + 5, "Exercises are ready-made parks, each with one assignment.", 10, frame.dim);
            y += 30;
        }
        for (&levels.list) |*def| {
            if (def.id.mission() != missions) continue;
            y += try card(c, b, y, def, null, draw);
        }
        for (u.library.rows[0..u.library.count]) |*entry| {
            if (!entry.saved or entry.broken or entry.key.id.mission() != missions) continue;
            const def = entry.spec.definition(entry.key.id);
            y += try card(c, b, y, &def, entry, draw);
        }
        if (!draw) _ = try b.scroll(c, @intFromFloat(@ceil((y - b.y - 8) / 25)), 18);
    }
}

// The title has no world to count. Avoid claiming the original herd still
// exists on a saved island and show the real census when the island opens.
fn briefing(buf: []u8, def: *const levels.Definition, keys: *const Preferences, pickup: u32, edited_island: bool, census: ?u32) !Text {
    const original = std.mem.eql(u8, def.brief, def.id.definition().brief);
    if (def.id == .stray) {
        if (original) {
            var time: [24]u8 = undefined;
            const wait: Text = switch (pickup) {
                120 => "two minutes",
                1 => "one second",
                else => try print(&time, "{d} seconds", .{pickup}),
            };
            return print(buf, list.stray_brief, .{ keys.label(.slot_4), wait });
        }
        // Preserve an author's prose. The shipping placeholder names the
        // current key even after editing the surrounding description.
        const key = "(key 4)";
        if (std.mem.find(u8, def.brief, key)) |at| return print(buf, "{s}(key {s}){s}", .{ def.brief[0..at], keys.label(.slot_4), def.brief[at + key.len ..] });
    }
    if (original and (def.id == .cull or def.id == .pig)) {
        const detail: Text = if (def.id == .cull) list.cull_brief else list.pig_brief;
        const count = census orelse return if (edited_island) detail else def.brief;
        if (count == 1) return print(buf, "One carnivore roams this island. {s}", .{detail});
        return print(buf, "{d} carnivores roam this island. {s}", .{ count, detail });
    }
    return def.brief;
}

const MissionOptions = @import("../../game/missions/scenarios/expedition.zig").Options;

fn practiceBrief(buf: []u8, def: *const levels.Definition, keys: *const Preferences, pickup: u32, edited: bool, count: ?u32, cfg: ?MissionOptions) !Text {
    // Respect the author's words, including their key placeholder.
    if (!std.mem.eql(u8, def.brief, def.id.definition().brief)) return briefing(buf, def, keys, pickup, edited, count);
    if (cfg) |*v| switch (def.id) {
        .stray => if (v.stray != .quetzalcoatlus or !std.mem.eql(u8, v.label(), "Jessica") or v.darts != 4 or pickup == 0) {
            var kit: [100]u8 = undefined;
            const supplies: Text = if (v.darts == 0) "No darts are supplied." else try print(&kit, "You have {d} tranquilizer {s} (key {s}).", .{ v.darts, if (v.darts == 1) @as(Text, "dart") else "darts", keys.label(.slot_4) });
            return print(buf, "{s}, a collared {s}, has wandered onto the reserve. Follow the bearing and distance. {s} Once the animal is asleep, keep it safe for {d} seconds until the rangers arrive.", .{ v.label(), @tagName(v.stray), supplies, pickup });
        },
        .cull => if (v.spare_rounds != 55) {
            var n: [70]u8 = undefined;
            const heading: Text = if (count) |total| try print(&n, "Carnivores left on the island    {d}", .{total}) else "Find the carnivores.";
            return print(buf, "{s}    The compass and map mark the nearest one. Your rifle starts with five rounds loaded and {d} in reserve.", .{ heading, v.spare_rounds });
        },
        .rex => if (v.animal != .tyrannosaurus) return print(buf, "You are playing as {s}. The owner has a rifle and knows where to hide. Look for his ring on the map.", .{@tagName(v.animal)}),
        .pig => if (v.livestock == .goat) {
            if (count) |total| return print(buf, "You're a feral goat on an island with {d} carnivores. Keep moving and use the trees for cover.", .{total});
            return "You're a feral goat on the reserve. Stay clear of the predators and keep moving.";
        },
        else => {},
    };
    return briefing(buf, def, keys, pickup, edited, count);
}

// A line may contain one long unbroken word in a custom scenario. Walk
// forward to a complete UTF-8 boundary before deciding where to break.
fn paragraph(c: Canvas, b: frame.Body, y: f32, text: Text, rgb: u32, draw: bool) !f32 {
    var top = y;
    var rest = text;
    while (rest.len != 0) {
        const line = c.wrap(&rest, b.w - 44, 10.75);
        if (draw and b.inside(top - 1, 15)) try c.text(b.x + 12, top, line, 10.75, rgb);
        top += 25;
    }
    return top - y;
}

fn card(c: Canvas, b: frame.Body, y: f32, def: *const levels.Definition, practice: ?*const designs.Entry, draw: bool) !f32 {
    const variant = if (practice) |entry| entry.key.variant else null;
    const pickup = if (practice) |entry| entry.spec.rules.pickup else levels.custom.Rules.init(def.id).pickup;
    const edited = if (practice) |entry| entry.island or entry.spec.custom_herd else false;
    var body: [720]u8 = undefined;
    var goal_buf: [280]u8 = undefined;
    const goal = try print(&goal_buf, "Goal: {s}", .{def.goal});
    const brief = try practiceBrief(&body, def, &c.ui.settings, pickup, edited, null, if (practice) |v| v.spec.options else null);
    const goal_h = try paragraph(c, b, y + 40, goal, frame.ink, false);
    const brief_h = try paragraph(c, b, y + 40 + goal_h, brief, frame.dim, false);
    const h = 75 + goal_h + brief_h;
    const bottom = y + h;
    const width = b.w - 20;
    if (!draw or y >= b.y + frame.height or bottom <= b.y) return h + 8;
    const start = @max(y, b.y);
    const end = @min(bottom, b.y + frame.height);
    // Each partially visible card keeps its side rules. The tab crops
    // clipped edges and never exposes a button over another control.
    if (end - start >= 16) {
        const before: f32 = if (start == y) 0 else 8;
        const after: f32 = if (end == bottom) 0 else 8;
        try c.box(b.x, start - before, width, end - start + before + after, 8, frame.ochre);
        try c.box(b.x + 1, start - before + 1, width - 2, end - start + before + after - 2, 7, frame.paper);
        if (before > 0) try c.rect(b.x, start - before, width, before, frame.paper);
        if (after > 0) try c.rect(b.x, end, width, after, frame.paper);
    }
    if (b.inside(y + 10, 19)) {
        const lesson: Text = if (def.id.mission()) "" else def.lesson;
        const lw = @min(280, c.bodyWidth(lesson, 10));
        if (lw > 0) try c.line(b.x + width - 12 - lw, y + 14, lw, lesson, 10, frame.dim);
        try c.titleLine(b.x + 12, y + 12, width - 34 - lw, def.title, 14, frame.teal);
    }
    _ = try paragraph(c, b, y + 40, goal, frame.ink, true);
    _ = try paragraph(c, b, y + 40 + goal_h, brief, frame.dim, true);
    if (b.inside(bottom - 38, 30)) {
        var buf: [160]u8 = undefined;
        var tmp: [48]u8 = undefined;
        const ticks = c.ui.awards.record(def.id);
        const size: Text = if (def.size <= 128) "Small" else if (def.size <= 192) "Medium" else if (def.size <= 256) "Large" else "Huge";
        const data = if (variant != null) try print(&buf, "{s} island   Practice", .{size}) else if (def.id.mission()) try print(&buf, "{s} island   Best time: {s}", .{ size, if (ticks == 0) "none yet" else levels.timeText(&tmp, ticks) }) else try print(&buf, "{s} island, {s} to start", .{ size, hud.dollars(tmp[0..28], def.money) });
        var bar: [2]clay.Rect = undefined;
        const bw: f32 = if (!edition.playable(def.size)) 166 else 102;
        clay.row(.{ .x = b.x + 12, .y = bottom - 38, .w = width - 24, .h = 30 }, 10, &.{ 0, bw }, &bar);
        const bx = bar[1].x;
        try c.line(bar[0].x, bar[0].y + 10, bar[0].w, data, 10.5, frame.dim);
        if (edition.playable(def.size)) {
            try c.button(bx, bottom - 38, bw, 30, if (variant != null) "Practice" else "Start", .{ .challenge = .{ .launch = .{ .id = def.id, .custom = variant != null, .variant = variant orelse 0 } } }, false);
        } else try c.centered(bx, bottom - 28, bw, edition.label, 10, frame.dim);
    }
    return h + 8;
}

fn medals(c: Canvas, x: f32, y: f32, width: f32) !void {
    const start = c.ui.challenge.offset;
    for (records.catalog[start..@min(records.catalog.len, start + 7)], 0..) |item, i| {
        const top = y + f(i) * 58;
        const days = c.ui.awards.earned(item.id);
        const shown = displayMedal(item, days);
        const hidden = days == 0 and item.id == .moby;
        const color: u32 = if (days == 0) 0xb5a88d else amber;
        try c.rect(x, top + 55, width, 1, rule);
        try c.box(x + 4, top + 10, 33, 33, 16, color);
        try c.box(x + 7, top + 13, 27, 27, 13, if (days == 0) 0xddd1b5 else 0xf6bf5b);
        try c.centered(x + 4, top + 20, 33, if (hidden) "?" else if (days == 0) "-" else "★", 14, ink);
        const date = try earnedDate(c, days, x + width - 5, top + 11, 12, green);
        try c.titleLine(x + 49, top + 6, width - 54 - date, shown.title, 16, dark);
        const text = shown.text;
        try c.line(x + 49, top + 31, width - 54, text, 12, ink);
    }
}
// Scored exercises use fixed funds. Only the current negative cash
// balance matters for this loss condition, including in older saves.
fn lossConditions(buf: []u8, def: levels.Definition) !Text {
    var cash: [28]u8 = undefined;
    var loss: [52]u8 = undefined;
    var fatalities: [30]u8 = undefined;
    var escape: [62]u8 = undefined;
    var items: [4]Text = undefined;
    var n: usize = 0;
    if (def.id == .apex) {
        items[n] = "the Tyrannosaurus escapes";
        n += 1;
    }
    if (def.deaths != 0) {
        items[n] = if (def.deaths == 1) "a guest dies" else try print(&fatalities, "{d} guests die", .{def.deaths});
        n += 1;
    }
    if (def.loose != 0) {
        items[n] = try print(&escape, "a dinosaur stays loose for over {d} s", .{def.loose});
        n += 1;
    }
    if (def.debt != 0) {
        items[n] = try print(&loss, "cash falls below {s}", .{hud.dollars(&cash, -def.debt)});
        n += 1;
    }
    if (n == 0) return "";
    var out = std.Io.Writer.fixed(buf);
    try out.writeAll("You lose if ");
    for (items[0..n], 0..) |item, i| {
        if (i > 0) try out.writeAll(if (i + 1 != n) ", " else if (n > 2) ", or " else " or ");
        try out.writeAll(item);
    }
    try out.writeByte('.');
    return out.buffered();
}

fn exerciseProgress(c: Canvas, w: *const Sim, x: f32, y: f32, width: f32) !void {
    const st = &w.scenario;
    const def = st.definition();
    const p = @import("../../game/missions/exercise.zig").progress(w);
    const hz = @import("../../integration/clock.zig").HZ;
    var buf: [240]u8 = undefined;
    var cash: [28]u8 = undefined;
    var target: [28]u8 = undefined;
    const progress: Text = switch (st.id) {
        .turnaround => if (p.day == 1)
            try print(&buf, "Today's operating profit so far    {s}    •    Target at close    {s}", .{
                hud.dollars(&cash, w.economy.?.today.profit()), hud.dollars(&target, def.profit),
            })
        else
            try print(&buf, "Yesterday's operating profit    {s}    •    Target    {s}", .{
                hud.dollars(&cash, p.profit), hud.dollars(&target, def.profit),
            }),
        .breakout => try print(&buf, "Loose    {d}     In transit    {d}     Fence gaps    {d}", .{ p.loose, p.carried, p.gaps }),
        .transit => try print(&buf, "Distinct guests who rode the bus    {d} of {d}", .{ st.riders, def.riders }),
        .storm_season, .five_star => if (p.reviews == 0)
            try print(&buf, "No reviews yet    •    Need {d} stars from at least {d} guests", .{ def.stars, def.reviews })
        else
            try print(&buf, "Rating   {d:.2}    Target   {d} stars      Reviews   {d}    Minimum   {d}", .{ p.stars, def.stars, p.reviews, def.reviews }),
        .apex => switch (p.security) {
            .absent => "No Tyrannosaurus on show yet",
            .loose => "The Tyrannosaurus is outside its exhibit",
            .weak => "The exhibit still has ordinary fence sections",
            .dry => "The exhibit needs drinking water",
            .secure => "Tyrannosaurus secure with drinking water",
        },
        else => unreachable,
    };
    try c.line(x, y, width, progress, 14, if (p.met(w)) green else dark);

    var row = std.Io.Writer.fixed(&buf);
    if (st.id == .storm_season) try row.print("Outside    {d}     ", .{p.loose + p.carried});
    if (def.hold != 0) try row.print("Held    {d} of {d} s     ", .{ st.hold / hz, def.hold });
    if (def.loose != 0) try row.print("Time loose    {d} s     ", .{st.loose / hz});
    if (def.deaths != 0) try row.print("Guest deaths    {d}", .{p.deaths});
    if (st.id == .breakout and p.gaps == 0 and p.loose != 0)
        try row.writeAll("     Ranger jeeps need a gate to return escapees.");
    if (row.end > 0) try c.line(x, y + 22, width, row.buffered(), 12, ink);
}

pub fn dialog(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    const def = st.definition();
    const width = std.math.clamp(@round(c.width * 0.55), 592, 696);
    const exercise = !st.mission() and (st.status == .ready or st.status == .running);
    const stats: f32 = if (exercise and st.status == .running) 48 else 0;
    const custom = exercise and st.customGoals();
    const extra: f32 = if (custom) 152 else if (exercise) stats + 40 else 0;
    const panel = clay.anchor(.{ .w = c.width, .h = c.height }, width, 366 + extra, .center, .center);
    const x = panel.x;
    const y = panel.y;
    var buttons: [3]clay.Rect = undefined;
    clay.row(.{ .x = x + 22, .y = y + 306 + extra, .w = width - 44, .h = 38 }, 10, &.{ 0, 0, 0 }, &buttons);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 366 + extra);
    const won = st.status == .won;
    const ready = st.status == .ready;
    const done = won or st.status == .lost;
    const title: Text = if (!done) if (st.mission()) @as(Text, "Mission") else "Exercise" else if (won) "Complete" else "Unsuccessful";
    var buf: [240]u8 = undefined;
    try c.text(x + 22, y + 20, if (st.practice) "Practice" else title, 14, if (st.status == .lost) 0xa23721 else amber);
    try c.titleLine(x + 22, y + 48, width - 44, def.title, 26, dark);
    try c.rect(x + 22, y + 87, width - 44, 1, rule);
    try design_ui.wrap(c, x + 22, y + 101, width - 44, def.goal, 2, 21, 12, ink);
    if (done) {
        var total: [32]u8 = undefined;
        var fastest: [32]u8 = undefined;
        const best = c.ui.awards.record(st.id);
        try c.line(x + 22, y + 158, width - 44, if (won) "Goal reached" else if (st.mission()) levels.line(w, &buf) else st.result(&buf), 16, if (won) green else 0xa23721);
        try c.text(x + 22, y + 204, try print(&buf, "Time    {s}", .{levels.timeText(&total, st.elapsed)}), 15, ink);
        if (st.mission() and !st.practice and best != 0) try c.text(x + 290, y + 204, try print(&buf, "{s}    {s}", .{ if (c.ui.challenge.new_best) @as(Text, "New best") else "Best", levels.timeText(&fastest, best) }), 15, green);
        try c.control(buttons[0], "Retry", .{ .challenge = .retry }, true);
        try c.control(buttons[1], "Try another", .{ .challenge = .choose }, false);
        try c.control(buttons[2], if (st.mission()) "Return to title" else "Keep managing", if (st.mission()) .to_title else .{ .challenge = .keep_playing }, false);
    } else {
        var body: [680]u8 = undefined;
        const count = if (st.id == .cull or st.id == .pig) @import("../../game/missions/mission.zig").hunters(w).count else null;
        const brief = try practiceBrief(&body, &def, &c.ui.settings, st.rules().pickup, st.practice, count, if (st.spec) |*v| v.extra.options else null);
        if (exercise) {
            var money: [28]u8 = undefined;
            const e = &w.economy.?;
            const date = try print(&buf, "Day {d} of {d}     Cash   {s}", .{ e.day, def.days, hud.dollars(&money, e.cash) });
            try c.line(x + 310, y + 20, width - 332, date, 13, green);
            if (custom) {
                try @import("scenario_goals.zig").draw(c, w, x + 22, y + 267, width - 44);
            } else {
                if (!ready) try exerciseProgress(c, w, x + 22, y + 145, width - 44);
                const risks = try lossConditions(&buf, def);
                if (risks.len != 0) try design_ui.wrap(c, x + 22, y + 267 + stats, width - 44, risks, 2, 17, 12, 0xa23721);
            }
        }
        try design_ui.wrap(c, x + 22, y + 145 + (if (custom) 0 else stats), width - 44, brief, 7, 17, 12, ink);
        if (st.mission() and !st.practice) {
            const best = c.ui.awards.record(st.id);
            var tmp: [48]u8 = undefined;
            try c.text(x + 386, y + 20, try print(&buf, "Best time    {s}", .{if (best == 0) "none yet" else levels.timeText(&tmp, best)}), 13, green);
        } else if (st.darts() != 0 and std.mem.find(u8, brief, "(key ") == null) {
            try c.text(x + 386, y + 20, try print(&buf, "Darts    {s}", .{c.ui.settings.label(.slot_4)}), 13, green);
        }
        const deadline = st.rules().deadline;
        try c.text(x + 22, y + 270 + extra, if (deadline != 0) try print(&buf, "Finish within {d} seconds. Practice leaves records unchanged.", .{deadline}) else if (st.practice) "Practice leaves records unchanged." else if (st.mission()) "Missions use a timer and restart from the beginning." else "You can save the exercise and finish it later.", 12, green);
        try c.control(buttons[0], if (ready) "Begin" else "Resume", .{ .challenge = if (ready) .begin else .keep_playing }, true);
        try c.control(buttons[1], "Try another", .{ .challenge = .choose }, false);
        try c.control(buttons[2], "Return to title", .to_title, false);
    }
}
pub fn objective(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    if (st.id == .none or st.mission() or st.status == .editing or c.ui.panel != .none) return;
    var buf: [192]u8 = undefined;
    var amount_buf: [240]u8 = undefined;
    const line = @import("counsel.zig").amounts(levels.line(w, &buf), &amount_buf);
    const width = @min(c.width - 215, 780);
    const body = width - 109;
    // Keep the summary button in the same spot as the figures change.
    // At compact sizes put the exercise name and day above the objective.
    const title_end = std.mem.find(u8, line, "   ");
    const day_at = std.mem.findLast(u8, line, "   (");
    const wrap = c.bodyWidth(line, 13) > body - 4 and title_end != null and day_at != null and day_at.? > title_end.?;
    const height: f32 = if (wrap) 59 else 39;
    const plate = clay.anchor(.{ .w = c.width, .y = 69, .h = height }, width, height, .center, .start);
    try c.plate(plate.x, plate.y, width, height);
    if (wrap) {
        var header: [192]u8 = undefined;
        const title = try print(&header, "{s}{s}", .{ line[0..title_end.?], line[day_at.?..] });
        try c.centered(plate.x + 8, plate.y + 9, body, title, 13, green);
        try c.centered(plate.x + 8, plate.y + 33, body, line[title_end.? + 3 .. day_at.?], 13, ink);
    } else try c.centered(plate.x + 8, plate.y + 13, body, line, 13, ink);
    try c.button(plate.x + width - 97, plate.y + (height - 29) / 2, 91, 29, "Objective", .{ .challenge = .summary }, false);
}

test "mission briefings follow active keys, pickup time and island population" {
    const t = std.testing;
    var keys = Preferences{};
    var body: [680]u8 = undefined;
    const stray = levels.Id.stray.definition();
    try t.expectEqualStrings(stray.brief, try briefing(&body, stray, &keys, 120, false, null));
    try keys.shortcuts.bind(.slot_4, 'k');
    const text = try briefing(&body, stray, &keys, 35, true, null);
    try t.expect(std.mem.find(u8, text, "(key K)") != null and std.mem.find(u8, text, "35 seconds") != null);
    var custom = stray.*;
    custom.brief = "Pick up Jessica (key 4).";
    try t.expectEqualStrings("Pick up Jessica (key K).", try briefing(&body, &custom, &keys, 1, true, null));
    const patrol = levels.Id.cull.definition();
    try t.expectEqualStrings(list.cull_brief, try briefing(&body, patrol, &keys, 0, true, null));
    try t.expect(std.mem.startsWith(u8, try briefing(&body, patrol, &keys, 0, true, 7), "7 carnivores roam"));
    try t.expect(std.mem.startsWith(u8, try briefing(&body, levels.Id.pig.definition(), &keys, 0, true, 1), "One carnivore roams"));
}

test "practice descriptions use the supplied animal, inventory and authored wording" {
    const t = std.testing;
    var buf: [680]u8 = undefined;
    var keys = Preferences{};
    const id = levels.Id.stray;
    const def = id.definition();
    var cfg = MissionOptions.init(def.*);
    cfg.stray = .triceratops;
    cfg.darts = 7;
    try levels.custom.assign(&cfg.name, "Poppy");
    try keys.shortcuts.bind(.slot_4, 'k');
    const story = try practiceBrief(&buf, def, &keys, 35, true, null, cfg);
    try t.expect(std.mem.find(u8, story, "Poppy") != null);
    try t.expect(std.mem.find(u8, story, "triceratops") != null);
    try t.expect(std.mem.find(u8, story, "7 tranquilizer darts (key K)") != null);
    cfg.darts = 0;
    try t.expect(std.mem.find(u8, try practiceBrief(&buf, def, &keys, 12, true, null, cfg), "No darts") != null);
    var custom = def.*;
    custom.brief = "Wait for a signal first.";
    try t.expectEqualStrings(custom.brief, try practiceBrief(&buf, &custom, &keys, 12, true, null, cfg));
}

test "challenge cards expose the full custom title and lesson in their own columns" {
    const t = std.testing;
    var ui: hud.Ui = .{ .at_title = true };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    const b = frame.Body{ .x = 0, .y = 0, .w = 620 };
    var def = levels.Id.turnaround.definition().*;
    def.title = "Rebuilding a park after an unexpectedly difficult first season";
    def.lesson = "Keep the park open and give guests a reason to come back";
    for ([_]f32{ 20, 560 }, [_]Text{ def.title, def.lesson }) |x, label| {
        mesh.clear();
        ui.used = 0;
        ui.tip_len = 0;
        ui.mouse = .{ x, 16 };
        _ = try card(c, b, 0, &def, null, true);
        try t.expectEqualStrings(label, ui.tip[0..ui.tip_len]);
    }
}

test "research-story both achievement lists keep the secret until its first award date" {
    const t = std.testing;
    for (records.catalog) |item| {
        const hidden = displayMedal(item, 0);
        if (item.id == .moby) {
            try t.expectEqualStrings("???", hidden.title);
            try t.expectEqualStrings("A secret. Find out how to earn it.", hidden.text);
        } else try t.expectEqualDeep(item, hidden);
        try t.expectEqualDeep(item, displayMedal(item, 20400));
    }
}
