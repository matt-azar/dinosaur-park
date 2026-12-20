//! The objectives window has separate park and story tabs. Only the
//! story decisions cross the simulation boundary. Camera jumps, tabs
//! and confirmation live in the local viewer.
const std = @import("std");
const clay = @import("../ui/clay.zig");
const Rect = clay.Rect;
const park = @import("park");
const hud = @import("../ui/hud/hud.zig");
const dev = @import("../ui/management/development.zig");
const Body = @import("../ui/management/counsel.zig").Body;
const Canvas = hud.Canvas;
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const plot = @import("../game/missions/plot.zig");
const tale = @import("../game/missions/story.zig");
const cast = @import("../game/player/conversation.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const HZ = @import("../integration/clock.zig").HZ;
const paper = 0xf3e7cb;
const ink = 0x2b231d;
const dim = 0x635948;
const teal = 0x1e4a48;
const jade = 0x347568;
const ochre = 0xb58031;
const alert = 0x993f2c;
const sand = 0xd8c49a;
const faint = 0xe8d9b9;

pub const Ui = struct {
    tab: enum { park, story } = .park,
    // SDL's monotonic clock also advances while the simulation is paused.
    now_ns: u64 = 0,
    until_ns: u64 = 0,
    stage: u8 = 0,
    // Anchor older pages by their newest entry, even as new events arrive.
    journal_end: u32 = 0,

    fn armed(ui: Ui, stage: u8) bool {
        return ui.stage == stage and ui.until_ns > ui.now_ns;
    }
};
pub const Action = union(enum) {
    tab: bool,
    arm,
    confirm,
    mark: [2]f64,
    journal_end: u32,
};
pub fn click(ui: *hud.Ui, s: *Sim, a: Action) !?[2]f64 {
    const state = &ui.story_ui;
    switch (a) {
        .tab => |on| {
            state.tab = if (on) .story else .park;
            state.until_ns = 0;
            ui.scroll = 0;
        },
        .arm, .confirm => {
            if (a == .arm or !state.armed(s.story.stage)) {
                state.stage = s.story.stage;
                state.until_ns = state.now_ns +| 4 * std.time.ns_per_s;
                return null;
            }
            state.until_ns = 0;
            try s.submit(.{ .story = .{ .decide = .chase } });
        },
        .journal_end => |last| {
            state.journal_end = last;
            ui.scroll = 0;
        },
        .mark => |p| return p,
    }
    return null;
}

fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn width(c: Canvas) f32 {
    return @min(576, @max(360, c.bounds().w - 32));
}
fn frame(c: Canvas, w: f32, h: f32, name: Text) !Rect {
    try dev.frame(c, name, w, h);
    return .{ .x = 24, .y = 106, .w = w - 16, .h = h - 50 };
}

// Cap text measurement work per frame even in parks with years of notes.
const pages_per_view = 48;
fn entries(b: *Body, c: Canvas, s: *const Sim, end: u32) !void {
    const st = &s.story;
    if (st.written == 0) {
        var buf: [220]u8 = undefined;
        const msg = if (s.isReserve())
            "Nothing found yet. Notes in the old outpost's buildings are kept here."
        else
            try print(&buf, "Nothing written yet. Talk to the people who work in your buildings ({s} to walk, {s} to talk).", .{ c.ui.settings.label(.walk_mode), c.ui.settings.label(.use) });
        try b.paragraph(0, b.w, msg, hud.Canvas.button_size, 25, 0x554b3f);
        return;
    }
    const day = @import("../game/economy/economy.zig").dayTicks(s.catalog.?.data());
    var i: usize = end;
    while (i > end -| pages_per_view) {
        i -= 1;
        const e = st.at(i);
        const minutes = 6 * 60 + e.tick % day * (16 * 60) / day;
        var buf: [256]u8 = undefined;
        const heading = try print(&buf, "Day {d}, {d:0>2}:{d:0>2}.  {s}", .{ 1 + e.tick / day, minutes / 60, minutes % 60, e.title() });
        try b.paragraph(0, b.w, heading, hud.Canvas.em(14), 23, teal);
        var note: [512]u8 = undefined;
        try b.paragraph(0, b.w, try st.caption(i, &note), hud.Canvas.button_size, 24, ink);
        b.y += 10;
    }
}
pub fn journal(c: Canvas, s: *const Sim) !void {
    const w = width(c);
    var measure = Body{ .w = w - 16 };
    const total = s.story.written;
    const anchor = c.ui.story_ui.journal_end;
    const end = if (anchor == 0 or anchor >= total) total else anchor;
    try entries(&measure, c, s, end);
    const paged = total > pages_per_view;
    const max_vis = @max(120, @min(440, c.height - 116));
    const vis = std.math.clamp(measure.y + (if (paged) @as(f32, 36) else 0), @min(60, max_vis), max_vis);
    const h = 50 + vis;
    var r = try frame(c, w, h, "Journal");
    if (paged) {
        var sections: [2]Rect = undefined;
        clay.column(r, 6, &.{ 30, 0 }, &sections);
        var nav: [3]Rect = undefined;
        clay.row(sections[0], 5, &.{ 82, 0, 82 }, &nav);
        const first = end -| pages_per_view;
        if (end < total) try c.control(nav[0], "Newer", .{ .story_ui = .{ .journal_end = if (end + pages_per_view >= total) 0 else end + pages_per_view } }, false);
        var label: [64]u8 = undefined;
        try c.centered(nav[1].x, nav[1].y + 7, nav[1].w, try print(&label, "{d}–{d} of {d}", .{ first + 1, end, total }), hud.Canvas.button_size, teal);
        if (first > 0) try c.control(nav[2], "Older", .{ .story_ui = .{ .journal_end = first } }, false);
        r = sections[1];
    }
    var b = try Body.scroll(c, r.x, r.y, r.w, r.h, measure.y);
    try entries(&b, c, s, end);
}

const prefs = @import("../ui/management/preferences.zig");
const pg = @import("../game/progression/progress.zig");

fn progressRow(b: *Body, m: pg.Measure) !void {
    if (m.target <= 1) return;
    if (b.visible(b.y, 18)) {
        const c = b.c.?;
        var buf: [120]u8 = undefined;
        const caption = if (m.raters_missing > 0) try print(&buf, "{d} more reviews", .{m.raters_missing}) else if (std.mem.eql(u8, m.unit, "stars")) try print(&buf, "{d:.1} of {d:.1} stars", .{ m.value, m.target }) else if (std.mem.eql(u8, m.unit, "profit")) try print(&buf, "${d:.0} of ${d:.0}", .{ m.value, m.target }) else try print(&buf, "{d:.0} of {d:.0} {s}", .{ m.value, m.target, m.unit });
        const length = @min(160, b.w * 0.32);
        try dev.progress(c, b.x + 38, b.y + 5, length, 8, m.value / m.target, ochre);
        try b.label(48 + length, b.y, caption, hud.Canvas.em(13), 0x554b3f);
    }
    b.y += 18;
}
fn objectiveRows(b: *Body, s: *const Sim, report: pg.Report) !void {
    const data = s.catalog.?.data();
    const current = s.progress.next(data);
    const em15 = hud.Canvas.button_size;
    for (data.objectives, 0..) |o, i| {
        const goal = std.meta.stringToEnum(pg.Goal, o.id) orelse continue;
        const now = current == i;
        const done = s.progress.done(goal);
        const tColor: u32 = if (done) 0x554b3f else if (now) 0x6b5139 else ink;
        var row = Body{ .w = b.w };
        var cells: [3]Rect = undefined;
        const has_reward = o.reward != 0;
        const count: usize = if (has_reward) 3 else 2;
        clay.row(.{ .x = b.x, .y = b.y, .w = b.w - 6, .h = 26 }, 6, (&[_]f32{ 32, 0, 84 })[0..count], cells[0..count]);
        const words = cells[1].w;
        try row.paragraph(38, words, o.text, em15, 25, tColor);
        const m = report.measure(s, goal);
        if (now) try progressRow(&row, m);
        const height = row.y + 3;
        const y = b.y;
        if (b.visible(y, height)) {
            const c = b.c.?;
            if (i % 2 == 0) try c.shade(b.x, y, b.w, height - 1, 4, ink, 0.05);
            if (now) try c.rect(b.x + 3, y + 2, 3, height - 5, 0x6b5139);
            const mid = y + (height - 1) / 2;
            const mark_col: u32 = if (done) 0x205644 else if (now) 0x6b5139 else 0x554b3f;
            try c.box(b.x + 12, mid - 7, 14, 14, 7, mark_col);
            try c.box(b.x + 13.5, mid - 5.5, 11, 11, 5.5, paper);
            if (now) try c.box(b.x + 16, mid - 3, 6, 6, 3, mark_col);
            if (done) {
                try c.quad(.{ b.x + 15, mid }, .{ b.x + 16, mid - 1 }, .{ b.x + 19, mid + 2 }, .{ b.x + 18, mid + 4 }, mark_col);
                try c.quad(.{ b.x + 18, mid + 4 }, .{ b.x + 17, mid + 2 }, .{ b.x + 22, mid - 3 }, .{ b.x + 24, mid - 2 }, mark_col);
            }
            if (o.reward != 0) {
                var money: [28]u8 = undefined;
                const badge = cells[2];
                try dev.chip(c, badge.x, y + 2, badge.w, hud.dollars(&money, o.reward), 0x205644);
            }
        }
        b.y += 1;
        try b.paragraph(38, words, o.text, em15, 25, tColor);
        if (now) try progressRow(b, m);
        b.y = y + height;
    }
}
fn direction(dx: f64, dz: f64) Text {
    const names = [_]Text{ "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" };
    const index: i32 = @intFromFloat(@round(std.math.atan2(-dx, dz) * (4.0 / std.math.pi)));
    return names[@intCast(@mod(index, 8))];
}
fn toothHint(s: *const Sim, unit: prefs.Distance, buf: []u8) !Text {
    const to = tale.tooth(s) orelse return "Search the empty country on foot.";
    const map = &park.world.get().map;
    const centre = map.cellCenter(@divTrunc(map.n, 2), @divTrunc(map.n, 2));
    const from = tale.pos(map.gate[0]) orelse [2]f64{ centre.x, centre.z };
    const dx = to[0] - from[0];
    const dz = to[1] - from[1];
    const metres = @max(50, std.math.hypot(dx, dz));
    var d: [32]u8 = undefined;
    return print(buf, "Search on foot about {s} {s} of {s}.", .{ prefs.steppedDistance(&d, metres, unit, 50), direction(dx, dz), if (map.gate[0] < 0) @as(Text, "the middle of the island") else "the gate" });
}
fn lineGoal(s: *const Sim, buf: []u8) !Text {
    const st = &s.story;
    const pact = @import("../game/missions/plot_line.zig");
    if (st.flags.final) return "The peace was broken. Another line cannot end The Chase.";
    if (st.flags.line_down) return "Have the mechanics mend the damage. The peace still holds.";
    if (st.flags.breach) {
        if (pact.status(s).fed()) return "The line has been restored. Let time run to confirm the peace.";
        var detail: [196]u8 = undefined;
        const reason = try pact.breach(s).describe(&detail);
        return print(buf, "{s} Put it right before dawn to keep the peace.", .{reason});
    }
    if (st.quests.done(.line)) return "The fence and feeder stand. Keep the park on your side.";
    if (pact.status(s).split) return "The wild side is large enough. Put a working Livestock Feeder on it.";
    return "Fence off at least a quarter of the island’s land. Leave the wild side empty except for a working Livestock Feeder.";
}

fn questText(s: *const Sim, q: tale.Quest, unit: prefs.Distance, buf: []u8) !Text {
    const st = &s.story;
    const mem = &st.memory;
    const done = st.quests.done(q);
    var d: [32]u8 = undefined;
    return switch (q) {
        .sea => if (done) "Rupert can hear the sea. His hotel earns 10% more." else try print(buf, "{s} a Resort Hotel within {s} of the sea.", .{ if (mem.job("rupert") == null) @as(Text, "Build") else "Move", prefs.length(&d, park.world.get().map.cellSize() * 10, unit) }),
        .noises => if (done) "You found a giant tooth in the wilds." else try toothHint(s, unit, buf),
        .read => if (done) "Ansel read the tooth." else "Show the tooth to Ansel at a Fossil Lab.",
        .seen => if (done) "Silas and Horatio have told you what they saw." else try print(buf, "Hear all that Silas at a Ranger Station and Horatio at a Drinks Stand have to tell ({d} of 2).", .{@as(u8, @intFromBool(mem.heardLine("silas", "z"))) + @intFromBool(mem.heardLine("horatio", "z"))}),
        .starbuck => if (done) "Starbuck named him Moby. Building farther out provokes him." else if (mem.job("starbuck") == null) "Build another Ranger Station for Starbuck." else "Ask Starbuck what is out there.",
        .nights => if (done) try print(buf, "It has come {d} nights.", .{st.incidents}) else try print(buf, "Keep the park running and see what the nights bring ({d} of 3).", .{st.incidents}),
        .log => if (done) "Rupert has every night in his log." else "Ask Rupert at a Resort Hotel about these nights.",
        .counsel => if (done) "Starbuck offered peace or The Chase." else if (mem.job("starbuck") == null) "Build another Ranger Station for Starbuck." else "Take the log to Starbuck at his Ranger Station.",
        .choice => if (!done) "Make peace or choose The Chase below." else if (st.quests.has(.line)) "You chose the line." else "You chose The Chase.",
        .line => try lineGoal(s, buf),
        .rachel => if (!done) "Her boy is lost. Use the helicopter for the search or continue The Chase." else if (st.flags.gave_up) "You called off the search." else if (st.stage == 6) "Starbuck flies the search each day. Keep the line." else "The helicopter is searching. Finish the line before Moby returns.",
        .chase => if (done) if (st.stage == 6) "You turned back after the first day." else if (st.flags.escaped) "Moby walked away unbeaten." else if (st.moby.wrecked_hq) "Moby tore down the headquarters and ran for the wilds." else "The Chase is over." else if (st.stage == 7 or (st.stage == 3 and st.flags.turned)) "Moby is keeping to the wilds, wounded." else if (st.moby.active()) try print(buf, "Day {d}. Shoot Moby from the helicopter. Hold left to fire.", .{st.chase_day}) else "He comes at dawn. Have a helicopter ready on a Helipad.",
    };
}
fn at(s: *const Sim, lot: u32) ?[2]f64 {
    const e = s.buildings.get(lot) orelse return null;
    const span = e.size(s.catalog.?.data());
    const p = park.world.get().map.cellCenter(e.site.x + span[0] / 2, e.site.z + span[1] / 2);
    return .{ p.x, p.z };
}
fn show(b: *Body, x: *f32, t: Text, p: ?[2]f64) !void {
    const pos = p orelse return;
    const w = @min(148, b.w / 2 - 5);
    if (b.visible(b.y, 30)) try b.c.?.button(b.x + x.*, b.y, w, 30, t, .{ .story_ui = .{ .mark = pos } }, false);
    x.* += w + 5;
}
fn marks(b: *Body, s: *const Sim, q: tale.Quest) !void {
    const st = &s.story;
    var x: f32 = 0;
    switch (q) {
        .sea, .log, .starbuck, .counsel, .read => {
            const employee: Text = switch (q) {
                .sea, .log => "rupert",
                .read => "ansel",
                else => "starbuck",
            };
            if (st.memory.job(employee)) |id| try show(b, &x, "Show me", at(s, id));
        },
        .seen => {
            for ([_]Text{ "silas", "horatio" }, [_]Text{ "Show me Silas", "Show me Horatio" }) |employee, caption| {
                if (st.memory.heardLine(employee, "z")) continue;
                if (st.memory.job(employee)) |id| try show(b, &x, caption, at(s, id));
            }
        },
        .line => if (st.flags.breach) {
            const trouble = @import("../game/missions/plot_line.zig").breach(s);
            try show(b, &x, "Show me", if (trouble.lot == 0) tale.pos(trouble.cell) else at(s, trouble.lot));
        },
        .chase => if (st.stage == 4) {
            if (st.moby.active()) try show(b, &x, "Show me Moby", .{ st.moby.x, st.moby.z }) else for (s.buildings.rows.items) |e| {
                if (std.mem.eql(u8, e.definition(s.catalog.?.data()).id, "helipad")) {
                    try show(b, &x, "Show me", at(s, e.id));
                    break;
                }
            }
        },
        else => {},
    }
    if (x > 0) b.y += 35;
}
fn flightAdvice(b: *Body, s: *const Sim) !void {
    if (s.owner.mode == .fly or (s.story.stage == 4 and s.story.chase_day == 3 and s.story.moby.mode != .rage)) return;
    const data = s.catalog.?.data();
    const pad = data.buildingById("helipad") orelse return;
    var exists = false;
    var broken = false;
    for (s.buildings.rows.items) |e| {
        if (e.definition(data).kind != .helipad) continue;
        if (!e.broken and e.ready <= s.time.tick) return;
        exists = true;
        if (e.broken) broken = true;
    }
    var buf: [256]u8 = undefined;
    var cost: [28]u8 = undefined;
    const price = hud.dollars(&cost, pad.cost);
    const project = if (s.research) |*research| research.required(data, pad.id) else null;
    const message = if (exists)
        if (broken) @as(Text, "Repair the Helipad before flying The Chase.") else "Your Helipad is under construction. You will need a helicopter for The Chase."
    else if (project) |i|
        try print(&buf, "The Chase needs a helicopter. Develop {s} in Engineering, then build a Helipad for {s}.", .{ data.tech[i].name, price })
    else
        try print(&buf, "Build a Helipad for {s} before The Chase. Arm the helicopter gun and aim at Moby.", .{price});
    try b.paragraph(0, b.w, message, 12, 23, alert);
    if (project != null and !exists) {
        if (b.visible(b.y, 30)) try b.c.?.button(b.x, b.y, 146, 30, "Engineering", .engineering, false);
        b.y += 35;
    }
    b.y += 4;
}

fn questRows(b: *Body, c: Canvas, s: *const Sim) !void {
    const st = &s.story;
    if (st.quests.len == 0) {
        var buf: [220]u8 = undefined;
        const msg = try print(&buf, "No story goals yet. Talk to the people who work in your buildings ({s} to walk, {s} to talk).", .{ c.ui.settings.label(.walk_mode), c.ui.settings.label(.use) });
        try b.paragraph(0, b.w, msg, Canvas.button_size, 25, 0x554b3f);
        return;
    }
    if (st.flags.shut and (st.stage == 5 or st.stage == 6)) {
        const data = s.catalog.?.data();
        const issue: Text = if (s.buildings.count(data, .entrance, s.time.tick) == 0)
            "The gate stays closed until there is a working entrance."
        else if (s.buildings.count(data, .hq, s.time.tick) == 0)
            "Rebuild Park Headquarters. The gate will reopen once the office and an exhibit are ready."
        else
            "Mend the fences and put a dinosaur on exhibit. The gate will reopen automatically.";
        try b.text(issue, alert);
    }
    for (st.quests.items()) |q| {
        const done = st.quests.done(q);
        var tmp: [256]u8 = undefined;
        var buf: [512]u8 = undefined;
        const message = try questText(s, q, c.ui.settings.dist_unit, &tmp);
        const text = try print(&buf, "[{s}]  {s}.  {s}", .{ if (done) @as(Text, "done") else "now", q.title(), message });
        try b.paragraph(0, b.w, text, Canvas.button_size, 24, if (done) 0x205644 else 0x6b5139);
        if (!done) try marks(b, s, q);
        b.y += 7;
    }
    if (st.stage == 3 or st.stage == 7 or st.stage == 4) try flightAdvice(b, s);
    if (st.stage == 3 or st.stage == 7) {
        const turn = st.stage == 7;
        const armed = c.ui.story_ui.armed(s.story.stage);
        if (b.visible(b.y, 30)) {
            var options: [2]Rect = undefined;
            const choice = turn or !st.quests.has(.line);
            const start: usize = if (choice) 0 else 1;
            clay.row(.{ .x = b.x, .y = b.y, .w = b.w, .h = 30 }, 6, (&[_]f32{ 0, 0 })[start..], options[start..]);
            if (choice) try c.control(options[0], if (turn) "Turn back and search" else "Make peace", .{ .story = .{ .decide = .peace } }, false);
            try c.control(options[1], if (armed) "Click again to be sure" else if (st.flags.rachel) "Go on with The Chase" else "Hunt Moby", .{ .story_ui = if (armed) .confirm else .arm }, armed);
        }
        b.y += 34;
        if (armed) try b.text(if (st.flags.rachel) "Continuing The Chase calls off the search for Rachel's son." else "Moby will return at dawn. You will need a helicopter.", alert);
    }
}
pub fn goals(c: Canvas, s: *const Sim) !void {
    if (s.progress.mode != .park) return dev.goals(c, s);
    const w = width(c);
    const story_tab = c.ui.story_ui.tab == .story;
    const report = pg.Report.collect(s);
    const max_vis = @max(120, @min(440, c.height - 116));
    var measure = Body{ .w = w - 16 };
    if (story_tab) try questRows(&measure, c, s) else try objectiveRows(&measure, s, report);
    if (34 + measure.y > max_vis) {
        measure = Body{ .w = w - 32 };
        if (story_tab) try questRows(&measure, c, s) else try objectiveRows(&measure, s, report);
    }
    const vis = std.math.clamp(34 + measure.y, @min(60, max_vis), max_vis);
    const h = 50 + vis;
    const r = try frame(c, w, h, "Objectives");
    var parts: [2]Rect = undefined;
    clay.column(r, 4, &.{ 30, 0 }, &parts);
    var open: usize = 0;
    for (s.story.quests.items()) |q| if (!s.story.quests.done(q)) {
        open += 1;
    };
    var buf: [32]u8 = undefined;
    const tab: Text = if (open == 0) "Story" else try print(&buf, "Story ({d})", .{open});
    const em15 = Canvas.button_size;
    var tabs: [2]Rect = undefined;
    clay.row(parts[0], 4, &.{ Canvas.labelWidth("Park objectives", em15) + 18, Canvas.labelWidth(tab, em15) + 18 }, &tabs);
    try c.control(tabs[0], "Park objectives", .{ .story_ui = .{ .tab = false } }, !story_tab);
    try c.control(tabs[1], tab, .{ .story_ui = .{ .tab = true } }, story_tab);
    var b = try Body.scroll(c, parts[1].x, parts[1].y, parts[1].w, parts[1].h, measure.y);
    if (story_tab) try questRows(&b, c, s) else try objectiveRows(&b, s, report);
}

fn replyRows(b: *Body, s: *const Sim, line: cast.Line) !void {
    const talk = s.story.talk.?;
    const person = cast.get(talk.person).?;
    var quote: [2050]u8 = undefined;
    try b.paragraph(0, b.w, try print(&quote, "\"{s}\"", .{line.text}), 14, 24, ink);
    if (line.kind == .hello or line.kind == .again or line.kind == .told or line.kind == .greet) {
        var buf: [512]u8 = undefined;
        try b.paragraph(0, b.w, try tale.fact(s, &buf), 12, 22, dim);
    }
    b.y += 6;
    const choices = tale.choices(s);
    for (0..choices.len + 1) |index| {
        const bye = index == choices.len;
        const node = if (bye) 0 else choices.rows[index];
        const before = !bye and s.story.memory.knows(talk.person, node);
        const action = if (bye) hud.Action{ .story = .leave } else hud.Action{ .story = .{ .reply = node } };
        var buf: [432]u8 = undefined;
        const msg = try print(&buf, "{d}.  {s}", .{ index + 1, if (bye) @as(Text, "Goodbye") else person.rows[node].ask });
        var row = Body{ .w = b.w };
        try row.paragraph(8, b.w - 16, msg, 13, 23, ink);
        const height = row.y + 10;
        const on = b.visible(b.y, height) and b.c.?.area(b.x, b.y, b.w, height, action);
        if (b.visible(b.y, height)) try b.c.?.box(b.x, b.y, b.w, height, 5, if (on) teal else faint);
        b.y += 5;
        try b.paragraph(8, b.w - 16, msg, 13, 23, if (on) paper else if (bye or before) dim else ink);
        b.y += 9;
    }
}
pub fn dialog(c: Canvas, s: *const Sim) !void {
    const line = tale.current(s) orelse return;
    const talk = s.story.talk.?;
    const w = @min(632, @max(280, c.bounds().w - 24));
    var measure = Body{ .w = w - 48 };
    try replyRows(&measure, s, line);
    const h = @min(@max(190, c.height - 144), measure.y + 66);
    const panel = clay.anchor(.{ .w = c.bounds().w, .h = c.height - 74 }, w, h, .center, .end);
    var sections: [2]Rect = undefined;
    clay.column(panel.inset(16, 14), 10, &.{ 24, 0 }, &sections);
    var header: [2]Rect = undefined;
    clay.row(sections[0], 10, &.{ 0, 132 }, &header);
    const count = s.story.memory.progress(talk.person);
    var buf: [64]u8 = undefined;
    const progress: Text = if (count[0] == count[1]) "Story told" else try print(&buf, "Story {d} of {d}", .{ count[0], count[1] });
    try c.plate(panel.x, panel.y, panel.w, panel.h);
    try c.title(header[0].x, header[0].y + 3, tale.speaker(s, talk.lot) orelse line.name, 17, teal);
    try c.centered(header[1].x, header[1].y + 6, header[1].w, progress, 12, dim);
    const r = sections[1];
    var body = try Body.scroll(c, r.x, r.y, r.w, r.h, measure.y);
    try replyRows(&body, s, line);
}

pub fn encounter(c: Canvas, s: *const Sim) !void {
    const st = &s.story;
    const m = &st.moby;
    if (st.talk != null or c.ui.panel != .none) return;
    try @import("story_gun.zig").pilot(c, s);
    if (!m.active()) return;
    const gun = &st.gun;
    const dx = m.x - s.owner.x;
    const dz = m.z - s.owner.z;
    const dist = std.math.hypot(dx, dz);
    const name: Text = if (m.mode == .dying) "Moby is down" else switch (m.day) {
        1 => "The Chase  ·  First Day",
        2 => "The Chase  ·  Second Day",
        3 => "The Chase  ·  Third Day",
        else => "Moby",
    };
    var title: [148]u8 = undefined;
    var units: [32]u8 = undefined;
    const nearest = if (s.owner.active()) try print(&title, "{s}    •    {s} {s}", .{ name, prefs.length(&units, dist, c.ui.settings.dist_unit), direction(dx, dz) }) else name;
    const secs = (m.timeLeft() + HZ - 1) / HZ;
    var buf: [192]u8 = undefined;
    const detail: Text = switch (m.mode) {
        .rage => if (s.owner.mode != .fly)
            "Fly a helicopter from a Helipad. Aim at the white rex."
        else if (!gun.armed)
            try print(&buf, "{s}  Arm the helicopter gun. Keep Moby within {s}.", .{ c.ui.settings.label(.gun), prefs.length(&units, @import("../game/missions/moby_aim.zig").reach, c.ui.settings.dist_unit) })
        else if (gun.cue == .slowing and gun.cue_until > s.time.tick)
            "Moby is slowing. Keep firing."
        else if (dist > @import("../game/missions/moby_aim.zig").reach)
            "Out of range. Fly closer to Moby."
        else if (m.day == 3)
            "Keep firing until Moby turns on the headquarters."
        else if (m.day != 0)
            "Fire until the bar reaches the white line. He returns at dawn."
        else
            "Keep the reticle on the white rex.",
        .leaving => if (m.day == 3 and s.story.flags.beaten)
            if (m.wrecked_hq) "Headquarters lost. Rebuild to reopen the park." else "He is running for the wilds."
        else if (m.day == 1 and !st.flags.final and !st.flags.rachel)
            "He is leaving. Open Objectives after he goes."
        else if (m.day == 1 or m.day == 2) "Moby is heading back. He returns at dawn." else "Moby is leaving. You can still reach him before he goes.",
        .final => "He is still on his feet and making for the headquarters!",
        .dying => "Moby has fallen. The park is safe for now.",
        else => return,
    };
    const max = @import("../game/missions/moby.zig").max_health;
    var time: [32]u8 = undefined;
    try healthBar(c, .{
        .title = nearest,
        .clock = if (m.mode == .rage) try print(&time, "{d}:{d:0>2} left", .{ secs / 60, secs % 60 }) else null,
        .fraction = @floatCast(m.health / max),
        .lit = gun.last == .giant and gun.marked > s.time.tick,
        .floor = @floatCast(m.floor() / max),
        .detail = detail,
    });
}

/// One animal's health at the top of the screen, centered: Moby in The
/// Chase and any animal a carnivore attacks (`attack_bar.zig`).
pub const Bar = struct {
    title: Text,
    clock: ?Text = null,
    fraction: f32,
    // A recent hit brightens the bar.
    lit: bool = false,
    // A white mark across the bar, 0 for none.
    floor: f32 = 0,
    detail: Text,
};

/// Where `healthBar` draws, for what must stay clear of it.
pub fn barPanel(c: Canvas) Rect {
    return clay.anchor(c.bounds().inset(12, 68), @min(c.width - 24, 490), 86, .center, .start);
}

pub fn healthBar(c: Canvas, bar: Bar) !void {
    const panel = barPanel(c);
    try c.box(panel.x, panel.y, panel.w, panel.h, 8, 0x221e19);
    var parts: [3]Rect = undefined;
    clay.column(panel.inset(12, 10), 6, &.{ 18, 16, 0 }, &parts);
    var header: [2]Rect = undefined;
    const count: usize = if (bar.clock != null) 2 else 1;
    clay.row(parts[0], 8, (&[_]f32{ 0, 90 })[0..count], header[0..count]);
    try dev.line(c, header[0].x, header[0].y + 1, header[0].w, bar.title, 14, paper);
    if (bar.clock) |clock| try c.centered(header[1].x, header[1].y + 2, header[1].w, clock, 13, 0xffde90);
    const left = parts[1].x;
    const w = parts[1].w;
    const y = parts[1].y;
    const fraction = std.math.clamp(bar.fraction, 0, 1);
    try c.rect(left, y, w, 16, 0x42120f);
    if (bar.lit and fraction < 1) try c.rect(left, y, @min(w, w * fraction + 4), 16, 0xeacc8f);
    if (fraction > 0) {
        try c.rect(left, y, w * fraction, 16, if (bar.lit) 0xf75b38 else 0xc22d1b);
        try c.rect(left, y, w * fraction, 5, if (bar.lit) 0xff9568 else 0xde5642);
    }
    if (bar.floor > 0) try c.rect(left + w * bar.floor - 1, y - 2, 2, 20, paper);
    try c.centered(parts[2].x, parts[2].y + 3, parts[2].w, bar.detail, 12, paper);
}

test "research-story hunt confirmation expires after four real seconds at pause and fourfold speed" {
    const t = std.testing;
    var catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    defer park.world.shutdown();
    const bytes = (try @import("../world/island.zig").createMode(t.allocator, &catalog, 12345, 128, .park)).bytes;
    defer t.allocator.free(bytes);
    var s = try Sim.init(try @import("../saves/format.zig").Capture.parse(bytes), t.allocator);
    defer s.deinit();
    var ui = hud.Ui{};
    for ([_]u64{ 0, 4 }) |speed| {
        s.story.stage = if (speed == 0) 3 else 7;
        const stage = s.story.stage;
        _ = try click(&ui, &s, .arm);
        s.time.tick += 4 * HZ * speed;
        ui.story_ui.now_ns += 4 * std.time.ns_per_s;
        try t.expect(!ui.story_ui.armed(stage));
        // A click queued while the old frame was visible only arms again.
        _ = try click(&ui, &s, .confirm);
        try t.expectEqual(stage, s.story.stage);
        ui.story_ui.now_ns += 4 * std.time.ns_per_s - 1;
        s.time.tick += 4 * HZ * speed;
        try t.expect(ui.story_ui.armed(stage));
        _ = try click(&ui, &s, .confirm);
        try t.expectEqual(4, s.story.stage);
        try t.expect(!ui.story_ui.armed(stage));
    }
}

test "research-story compass, distance rounding and quest destinations follow moved employees" {
    const t = std.testing;
    const source = @import("../game/research/program_test.zig");
    var dir = try std.Io.Dir.cwd().openDir(t.io, "assets/staff", .{});
    defer dir.close(t.io);
    try tale.load(t.allocator, t.io, dir);
    defer tale.unload();
    var p = try source.Park.init();
    defer p.deinit();
    const s = &p.sim;
    var ui = hud.Ui{};
    var mesh = @import("rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .mesh = &mesh, .ui = &ui, .width = 900, .height = 640 };
    var buf: [320]u8 = undefined;
    const m = &park.world.get().map;
    for ([_][2]i64{ .{ 0, 1 }, .{ -1, 1 }, .{ -1, 0 }, .{ -1, -1 }, .{ 0, -1 }, .{ 1, -1 }, .{ 1, 0 }, .{ 1, 1 } }, [_]Text{ "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" }) |step, compass| {
        s.story.fang = @intCast(m.index(64 + 44 * step[0], 64 + 44 * step[1]));
        const hint = try questText(s, .noises, .meters, &buf);
        try t.expect(std.mem.find(u8, hint, compass) != null);
        try t.expect(std.mem.find(u8, hint, "100 m") != null);
        const diagonal = step[0] != 0 and step[1] != 0;
        const yd = try questText(s, .noises, .yards, &buf);
        try t.expect(std.mem.find(u8, yd, if (diagonal) "150 yd" else "100 yd") != null);
        const ft = try questText(s, .noises, .feet, &buf);
        try t.expect(std.mem.find(u8, ft, if (diagonal) "400 ft" else "300 ft") != null);
    }
    for ([_]Text{ "resort", "fossil_lab", "ranger_station", "ranger_station" }) |id| try p.place(id);
    s.story.memory.settle(s);
    s.owner.mode = .foot;
    for ([_]tale.Quest{ .sea, .read, .log, .starbuck, .counsel }) |quest| {
        const id: Text = switch (quest) {
            .sea, .log => "rupert",
            .read => "ansel",
            else => "starbuck",
        };
        const lot = s.story.memory.job(id) orelse return error.MissingCast;
        const number = s.buildings.index(lot).?;
        var last: ?[2]f64 = null;
        for (0..2) |_| {
            ui.used = 0;
            var b = Body{ .c = c, .hi = 520, .y = 82 };
            try marks(&b, s, quest);
            try t.expectEqual(1, ui.used);
            const pos = (try click(&ui, s, ui.hits[0].action.story_ui)).?;
            try t.expectEqualDeep(at(s, lot).?, pos);
            if (last) |old| try t.expect(pos[0] > old[0]);
            last = pos;
            s.buildings.rows.items[number].site.x += 1;
        }
        s.story.quests.add(quest);
        const before = try t.allocator.dupe(u8, try questText(s, quest, .meters, &buf));
        defer t.allocator.free(before);
        s.story.quests.finish(quest);
        try t.expect(!std.mem.eql(u8, before, try questText(s, quest, .meters, &buf)));
    }
}
