//! Challenges use the same left-hand title menu and parchment detail
//! panel as the shipping game. Render live goals from the actual rules.
const std = @import("std");
const levels = @import("../scenario.zig");
const edition = @import("../web/edition.zig");
const list = @import("../scenarios/list.zig");
const Preferences = @import("preferences.zig").Preferences;
const records = @import("../achievements.zig");
const designs = @import("designs.zig");
const edits = @import("designs_form.zig");
const design_ui = @import("designs_ui.zig");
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
            self.offset = (self.library.find(key) orelse 0) / 8 * 8;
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
pub fn browse(c: Canvas) !void {
    const u = &c.ui.challenge;
    const x = if (c.ui.at_title) @round(c.width - @min(c.width * 0.59, 700)) else @round(c.width * 0.5 - 326);
    const y = @round((c.height - 546) / 2);
    const width = if (c.ui.at_title) @min(c.width - x - 18, 654) else 652;
    const inner = width - 28;
    var buf: [180]u8 = undefined;
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 546);
    if (u.page == .developer and u.form.key != null) return design_ui.draw(c, x + 14, y, inner);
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
            var slot: usize = 0;
            for (levels.list[start..end]) |*def| {
                if (slot >= u.offset and slot < u.offset + 2) try card(c, def, null, x + 14, y + 88 + 204 * f(slot - u.offset), inner);
                slot += 1;
            }
            for (u.library.rows[0..u.library.count]) |*row| {
                if (slot >= u.offset + 2) break;
                if (!row.saved or row.broken or row.key.id.mission() != (u.page == .missions)) continue;
                if (slot >= u.offset) {
                    const def = row.spec.definition(row.key.id);
                    try card(c, &def, row, x + 14, y + 88 + 204 * f(slot - u.offset), inner);
                }
                slot += 1;
            }
        },
        .developer => {
            if (u.library.count == 0) u.library.reset();
            try design_ui.fit(c, x + 16, y + 94, inner - 4, "Edit the briefing and rules or change the island itself.", 13, dark, .sans);
            try design_ui.fit(c, x + 16, y + 114, inner - 4, if (u.library.truncated) "The design list is full." else "Saved practices leave official records unchanged.", 12, ink, .sans);
            for (u.library.rows[u.offset..@min(u.library.count, u.offset + 8)], 0..) |*entry, i| {
                const top = y + 142 + f(i) * 43;
                const key = entry.key;
                const saved = entry.saved;
                try c.rect(x + 14, top - 4, inner, 1, rule);
                const tag: Text = if (entry.broken) "Unreadable file" else if (key.variant != 0) try print(&buf, "Copy {d}   •   {s}", .{ key.variant, key.id.definition().title }) else if (entry.island) "Saved island" else if (saved) "Edited rules" else if (key.id.mission()) "Mission" else "Exercise";
                try design_ui.fit(c, x + 17, top, inner - 300, entry.spec.text(.title), 14, ink, .sans);
                try design_ui.fit(c, x + 17, top + 20, inner - 300, tag, 10, if (saved) amber else green, .sans);
                try c.button(x + width - 299, top + 1, 82, 31, "Details", .{ .challenge = .{ .design = .{ .select = key } } }, false);
                if (!edition.playable(entry.spec.size)) {
                    try c.centered(x + width - 210, top + 10, 195, edition.label, 12, ink);
                    continue;
                }
                if (entry.broken) continue;
                try c.button(x + width - 210, top + 1, 91, 31, if (saved) "Play edit" else "Play", .{ .challenge = .{ .launch = .{ .id = key.id, .custom = saved, .variant = key.variant } } }, false);
                try c.button(x + width - 111, top + 1, 96, 31, if (entry.island) "Edit again" else "Edit island", .{ .challenge = .{ .launch = .{ .id = key.id, .edit = true, .custom = saved, .variant = key.variant } } }, saved);
            }
        },
    }
    try c.button(x + 14, y + 501, 139, 32, if (c.ui.at_desk) "Back to the computer" else "Back", .{ .challenge = .back }, true);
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

const MissionOptions = @import("../scenarios/expedition.zig").Options;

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

fn card(c: Canvas, def: *const levels.Definition, practice: ?*const designs.Entry, x: f32, y: f32, width: f32) !void {
    const variant = if (practice) |entry| entry.key.variant else null;
    try c.box(x, y, width, 196, 6, rule);
    try c.box(x + 1, y + 1, width - 2, 194, 5, 0xf8edcf);
    try design_ui.fit(c, x + 10, y + 9, if (width > 543) width - 294 else width - 20, def.title, 17, dark, .serif);
    const nickname = def.lesson;
    if (width > 543) try c.centered(x + width - 273, y + 14, 267, nickname, 11, ink);
    try design_ui.wrap(c, x + 11, y + 36, width - 22, def.goal, 2, 21, 12, ink);
    var body: [680]u8 = undefined;
    const pickup = if (practice) |entry| entry.spec.rules.pickup else levels.custom.Rules.init(def.id).pickup;
    const edited = if (practice) |entry| entry.island or entry.spec.custom_herd else false;
    try preview(c, x + 11, y + 80, width - 22, try practiceBrief(&body, def, &c.ui.settings, pickup, edited, null, if (practice) |v| v.spec.options else null));
    var buf: [160]u8 = undefined;
    var tmp: [48]u8 = undefined;
    const ticks = c.ui.awards.record(def.id);
    const size: Text = if (def.size <= 128) "Small" else if (def.size <= 192) "Medium" else if (def.size <= 256) "Large" else "Huge";
    const data = if (variant != null) try print(&buf, "{s} island    •    Practice", .{size}) else if (def.id.mission()) try print(&buf, "{s} island    •    Best time   {s}", .{ size, if (ticks == 0) "none yet" else levels.timeText(&tmp, ticks) }) else try print(&buf, "{s} island    •    {s} to start", .{ size, hud.dollars(tmp[0..28], def.money, 140) });
    try c.text(x + 10, y + 164, data, 12, green);
    if (!edition.playable(def.size)) {
        try c.box(x + width - 179, y + 152, 169, 33, 5, rule);
        try c.centered(x + width - 179, y + 162, 169, edition.label, 12, ink);
        return;
    }
    try c.button(x + width - 92, y + 152, 82, 33, if (variant != null) "Practice" else "Start", .{ .challenge = .{ .launch = .{ .id = def.id, .custom = variant != null, .variant = variant orelse 0 } } }, true);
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
// Keep loan principal separate from negative cash. The exercise checks
// the latter against the limit, so borrowing for repairs is still allowed.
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
        items[n] = try print(&loss, "cash falls below {s}", .{hud.dollars(&cash, -def.debt, 300)});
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
    const p = @import("../exercise.zig").progress(w);
    const hz = @import("../clock.zig").HZ;
    var buf: [240]u8 = undefined;
    var cash: [28]u8 = undefined;
    var target: [28]u8 = undefined;
    const progress: Text = switch (st.id) {
        .turnaround => if (p.day == 1)
            try print(&buf, "Today's operating profit so far    {s}    •    Target at close    {s}", .{
                hud.dollars(&cash, w.economy.?.today.profit(), 300), hud.dollars(&target, def.profit, 300),
            })
        else
            try print(&buf, "Yesterday's operating profit    {s}    •    Target    {s}", .{
                hud.dollars(&cash, p.profit, 300), hud.dollars(&target, def.profit, 300),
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
    try design_ui.fit(c, x, y, width, progress, 14, if (p.met(w)) green else dark, .sans);

    var row = std.Io.Writer.fixed(&buf);
    if (st.id == .storm_season) try row.print("Outside    {d}     ", .{p.loose + p.carried});
    if (def.hold != 0) try row.print("Held    {d} of {d} s     ", .{ st.hold / hz, def.hold });
    if (def.loose != 0) try row.print("Time loose    {d} s     ", .{st.loose / hz});
    if (def.deaths != 0) try row.print("Guest deaths    {d}", .{p.deaths});
    if (st.id == .breakout and p.gaps == 0 and p.loose != 0)
        try row.writeAll("     Ranger jeeps need a gate to return escapees.");
    if (row.end > 0) try design_ui.fit(c, x, y + 22, width, row.buffered(), 12, ink, .sans);
}

pub fn dialog(c: Canvas, w: *const Sim) !void {
    const st = &w.scenario;
    const def = st.definition();
    const width = 592;
    const x = (c.width - width) * 0.5;
    const exercise = !st.mission() and (st.status == .ready or st.status == .running);
    const stats: f32 = if (exercise and st.status == .running) 48 else 0;
    const custom = exercise and st.customGoals();
    const extra: f32 = if (custom) 152 else if (exercise) stats + 40 else 0;
    const y = (c.height - 366 - extra) * 0.5;
    _ = c.area(0, 0, c.width, c.height, .block);
    try c.plate(x, y, width, 366 + extra);
    const won = st.status == .won;
    const ready = st.status == .ready;
    const done = won or st.status == .lost;
    const title: Text = if (!done) if (st.mission()) @as(Text, "Mission") else "Exercise" else if (won) "Complete" else "Unsuccessful";
    var buf: [240]u8 = undefined;
    try c.text(x + 22, y + 20, if (st.practice) "Practice" else title, 14, if (st.status == .lost) 0xa23721 else amber);
    try design_ui.fit(c, x + 22, y + 48, width - 44, def.title, 26, dark, .serif);
    try c.rect(x + 22, y + 87, width - 44, 1, rule);
    try design_ui.wrap(c, x + 22, y + 101, width - 44, def.goal, 2, 21, 12, ink);
    if (done) {
        var total: [32]u8 = undefined;
        var fastest: [32]u8 = undefined;
        const best = c.ui.awards.record(st.id);
        try design_ui.fit(c, x + 22, y + 158, width - 44, if (won) "Goal reached" else st.result(&buf), 16, if (won) green else 0xa23721, .sans);
        try c.text(x + 22, y + 204, try print(&buf, "Time    {s}", .{levels.timeText(&total, st.elapsed)}), 15, ink);
        if (st.mission() and !st.practice and best != 0) try c.text(x + 290, y + 204, try print(&buf, "{s}    {s}", .{ if (c.ui.challenge.new_best) @as(Text, "New best") else "Best", levels.timeText(&fastest, best) }), 15, green);
        try c.button(x + 22, y + 306, 157, 38, "Retry", .{ .challenge = .retry }, true);
        try c.button(x + 188, y + 306, 166, 38, "Try another", .{ .challenge = .choose }, false);
        try c.button(x + 364, y + 306, 206, 38, if (st.mission()) "Return to title" else "Keep managing", if (st.mission()) .to_title else .{ .challenge = .keep_playing }, false);
    } else {
        var body: [680]u8 = undefined;
        const count = if (st.id == .cull or st.id == .pig) @import("../mission.zig").hunters(w).count else null;
        const brief = try practiceBrief(&body, &def, &c.ui.settings, st.rules().pickup, st.practice, count, if (st.spec) |*v| v.extra.options else null);
        if (exercise) {
            var money: [28]u8 = undefined;
            const e = &w.economy.?;
            const date = try print(&buf, "Day {d} of {d}     Cash   {s}", .{ e.day, def.days, hud.dollars(&money, e.cash, 220) });
            try design_ui.fit(c, x + 310, y + 20, width - 332, date, 13, green, .sans);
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
        try c.button(x + 22, y + 306 + extra, 200, 38, if (ready) "Begin" else "Resume", .{ .challenge = if (ready) .begin else .keep_playing }, true);
        try c.button(x + 232, y + 306 + extra, 158, 38, "Try another", .{ .challenge = .choose }, false);
        try c.button(x + 400, y + 306 + extra, 170, 38, "Return to title", .to_title, false);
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
