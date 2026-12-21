//! Missions use the same left-hand title menu and parchment detail panel
//! as the shipping game.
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
pub const Page = enum { missions, achievements, developer };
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
};
pub const Ui = struct {
    page: Page = .missions,
    offset: usize = 0,
    focus_entry: ?usize = null,
    form: edits.Form = .{},
    library: designs.Index = .{},
    id: levels.Id = .none,
    editing: bool = false,
    practice: bool = false,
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
            if (!entry.broken and entry.saved) count += 1;
        }
        return count;
    }

    fn last(self: *const Ui) usize {
        return switch (self.page) {
            .missions => (4 + self.practices()) / 2 * 2,
            .achievements => (records.catalog.len - 1) / 7 * 7,
            .developer => (@max(self.library.count, levels.list.len) - 1) / 8 * 8,
        };
    }
    pub fn shift(self: *Ui, forward: bool) void {
        if (self.form.key != null) return self.form.wheel(forward);
        const step: usize = switch (self.page) {
            .missions => 2,
            .achievements => 7,
            .developer => 8,
        };
        self.offset = if (forward) @min(self.last(), self.offset + step) else self.offset -| step;
    }
    pub fn modal(_: *const Ui, w: *const Sim) bool {
        const st = &w.scenario;
        if (st.id == .none or st.status == .editing) return false;
        return st.status == .ready or st.status == .won or st.status == .lost;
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
        .missions => try challenges(c, body),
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
        const tag: Text = if (entry.broken) "Unreadable file" else if (key.variant != 0) try print(&buf, "Copy {d}   •   {s}", .{ key.variant, key.id.definition().title }) else if (entry.island) "Saved island" else if (saved) "Edited rules" else "Mission";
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
    // A double pass keeps user-written goals and briefings intact. Only
    // visible lines produce geometry. A wheel step is a single line.
    for ([_]bool{ false, true }) |draw| {
        var y = if (draw) b.y - f(c.ui.scroll) * 25 else b.y;
        for (&levels.list) |*def| y += try card(c, b, y, def, null, draw);
        for (u.library.rows[0..u.library.count]) |*entry| {
            if (!entry.saved or entry.broken) continue;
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
    const em15 = Canvas.button_size;
    var top = y;
    var rest = text;
    while (rest.len != 0) {
        const line = c.wrap(&rest, b.w - 28, em15);
        if (draw and b.inside(top - 1, 18)) try c.text(b.x + 8, top, line, em15, rgb);
        top += 25;
    }
    return top - y;
}

fn card(c: Canvas, b: frame.Body, y: f32, def: *const levels.Definition, practice: ?*const designs.Entry, draw: bool) !f32 {
    const em15 = Canvas.button_size;
    const title_em: f32 = 18.0 * 34.0 / 48.0;
    const variant = if (practice) |entry| entry.key.variant else null;
    const pickup = if (practice) |entry| entry.spec.rules.pickup else levels.custom.Rules.init(def.id).pickup;
    const edited = if (practice) |entry| entry.island or entry.spec.custom_herd else false;
    var body: [720]u8 = undefined;
    var goal_buf: [280]u8 = undefined;
    const goal = try print(&goal_buf, "Goal: {s}", .{def.goal});
    const brief = try practiceBrief(&body, def, &c.ui.settings, pickup, edited, null, if (practice) |v| v.spec.options else null);
    const goal_h = try paragraph(c, b, y + 36, goal, frame.ink, false);
    const brief_h = try paragraph(c, b, y + 36 + goal_h, brief, frame.dim, false);
    const h = 75 + goal_h + brief_h;
    const bottom = y + h;
    const width = b.w - 12;
    if (!draw or y >= b.y + frame.height or bottom <= b.y) return h + 8;
    const start = @max(y, b.y);
    const end = @min(bottom, b.y + frame.height);
    if (end - start >= 16) {
        try c.plate(b.x, start, width, end - start);
    }
    if (b.inside(y + 8, 22)) try c.titleLine(b.x + 8, y + 26 - title_em, width - 24, def.title, title_em, frame.teal);
    _ = try paragraph(c, b, y + 36 + 15 - em15, goal, frame.ink, true);
    _ = try paragraph(c, b, y + 36 + goal_h + 15 - em15, brief, frame.dim, true);
    if (b.inside(bottom - 38, 30)) {
        var buf: [160]u8 = undefined;
        var tmp: [48]u8 = undefined;
        const ticks = c.ui.awards.record(def.id);
        const size: Text = @import("../../integration/settings.zig").Settings.islandName(def.size);
        const data = if (variant != null) try print(&buf, "{s} island   Practice", .{size}) else try print(&buf, "{s} island   Best time: {s}", .{ size, if (ticks == 0) "none yet" else levels.timeText(&tmp, ticks) });
        const bw: f32 = if (!edition.playable(def.size)) 166 else @ceil(c.bodyWidth(if (variant != null) "Practice" else "Start", em15) + 18);
        const bx = b.x + width - 8 - bw;
        const nw = c.bodyWidth(data, em15);
        try c.line(bx - 12 - nw, bottom - 38 + (30 - em15) * 0.5, nw + 2, data, em15, frame.dim);
        if (edition.playable(def.size)) {
            try c.button(bx, bottom - 38, bw, 30, if (variant != null) "Practice" else "Start", .{ .challenge = .{ .launch = .{ .id = def.id, .custom = variant != null, .variant = variant orelse 0 } } }, false);
        } else try c.centered(bx, bottom - 38 + (30 - em15) * 0.5, bw, edition.label, em15, frame.dim);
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
pub fn dialog(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    const def = st.definition();
    const width = std.math.clamp(@round(c.width * 0.55), 592, 696);
    const panel = clay.anchor(.{ .w = c.width, .h = c.height }, width, 366, .center, .center);
    const x = panel.x;
    const y = panel.y;
    var buttons: [3]clay.Rect = undefined;
    clay.row(.{ .x = x + 22, .y = y + 306, .w = width - 44, .h = 38 }, 10, &.{ 0, 0, 0 }, &buttons);
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 366);
    const won = st.status == .won;
    const done = won or st.status == .lost;
    const title: Text = if (!done) "Mission" else if (won) "Complete" else "Unsuccessful";
    var buf: [240]u8 = undefined;
    try c.text(x + 22, y + 20, if (st.practice) "Practice" else title, 14, if (st.status == .lost) 0xa23721 else amber);
    try c.titleLine(x + 22, y + 48, width - 44, def.title, 26, dark);
    try c.rect(x + 22, y + 87, width - 44, 1, rule);
    try design_ui.wrap(c, x + 22, y + 101, width - 44, def.goal, 2, 21, 12, ink);
    if (done) {
        var total: [32]u8 = undefined;
        var fastest: [32]u8 = undefined;
        const best = c.ui.awards.record(st.id);
        try c.line(x + 22, y + 158, width - 44, if (won) "Goal reached" else levels.line(w, &buf), 16, if (won) green else 0xa23721);
        try c.text(x + 22, y + 204, try print(&buf, "Time    {s}", .{levels.timeText(&total, st.elapsed)}), 15, ink);
        if (!st.practice and best != 0) try c.text(x + 290, y + 204, try print(&buf, "{s}    {s}", .{ if (c.ui.challenge.new_best) @as(Text, "New best") else "Best", levels.timeText(&fastest, best) }), 15, green);
        try c.control(buttons[0], "Retry", .{ .challenge = .retry }, true);
        try c.control(buttons[1], "Try another", .{ .challenge = .choose }, false);
        try c.control(buttons[2], "Return to title", .to_title, false);
    } else {
        var body: [680]u8 = undefined;
        const count = if (st.id == .cull or st.id == .pig) @import("../../game/missions/mission.zig").hunters(w).count else null;
        const brief = try practiceBrief(&body, &def, &c.ui.settings, st.rules().pickup, st.practice, count, if (st.spec) |*v| v.extra.options else null);
        try design_ui.wrap(c, x + 22, y + 145, width - 44, brief, 7, 17, 12, ink);
        if (!st.practice) {
            const best = c.ui.awards.record(st.id);
            var tmp: [48]u8 = undefined;
            try c.text(x + 386, y + 20, try print(&buf, "Best time    {s}", .{if (best == 0) "none yet" else levels.timeText(&tmp, best)}), 13, green);
        } else if (st.darts() != 0 and std.mem.find(u8, brief, "(key ") == null) {
            try c.text(x + 386, y + 20, try print(&buf, "Darts    {s}", .{c.ui.settings.label(.slot_4)}), 13, green);
        }
        const deadline = st.rules().deadline;
        try c.text(x + 22, y + 270, if (deadline != 0) try print(&buf, "Finish within {d} seconds. Practice leaves records unchanged.", .{deadline}) else if (st.practice) "Practice leaves records unchanged." else "Missions use a timer and restart from the beginning.", 12, green);
        try c.control(buttons[0], "Begin", .{ .challenge = .begin }, true);
        try c.control(buttons[1], "Try another", .{ .challenge = .choose }, false);
        try c.control(buttons[2], "Return to title", .to_title, false);
    }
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
