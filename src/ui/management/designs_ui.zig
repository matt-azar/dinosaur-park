//! Text, conditions and private author notes share the title's parchment.
//! All controls submit the same design actions used by keyboard navigation.
const std = @import("std");
const clay = @import("../clay.zig");
const Rect = clay.Rect;
const Canvas = @import("../hud/hud.zig").Canvas;
const designs = @import("designs.zig");
const edit = @import("designs_form.zig");
const sections = @import("designs_data.zig");
const text_lines = @import("designs_text.zig");
const files = @import("designs_files.zig");
const custom = @import("../../game/missions/scenarios/custom.zig");
const Text = []const u8;
const print = std.fmt.bufPrint;
const teal = 0x164c4a;
const ink = 0x392f23;
const amber = 0xa7641c;
const edge = 0xbfa574;
const error_color = 0xa23721;
fn n(i: anytype) f32 {
    return @floatFromInt(i);
}

fn button(c: Canvas, r: Rect, label: Text, a: edit.Action, active: bool) !void {
    try c.control(r, label, .{ .challenge = .{ .design = a } }, active);
}

pub fn wrap(c: Canvas, x: f32, y: f32, w: f32, text: Text, rows: usize, spacing: f32, size: f32, color: u32) !void {
    var rest = text;
    for (0..rows) |i| {
        if (rest.len == 0) break;
        // Leave all remaining text available to the last row's hover hint.
        const line = if (i + 1 == rows) rest else c.wrap(&rest, w, size);
        try c.line(x, y + spacing * n(i), w, line, size, color);
    }
}

// The inserted caret occupies one byte. Scroll a short field horizontally
// and a paragraph by wrapped rows so it never disappears behind an ellipsis.
fn editingLines(c: Canvas, value: Text, caret: usize, w: f32, rows: []Text) []Text {
    if (rows.len == 1) {
        var first: usize = 0;
        var end = caret + 1;
        while (first < caret and c.bodyWidth(value[first..end], 12) > w) first = text_lines.advance(value, first);
        while (end < value.len) {
            const next = text_lines.advance(value, end);
            if (c.bodyWidth(value[first..next], 12) > w) break;
            end = next;
        }
        rows[0] = value[first..end];
        return rows;
    }

    var rest = value;
    var used: usize = 0;
    while (rest.len != 0) {
        rows[used] = c.wrap(&rest, w, 12);
        used += 1;
        if (used == rows.len) {
            if (value.len - rest.len > caret) break;
            std.mem.copyForwards(Text, rows[0 .. used - 1], rows[1..used]);
            used -= 1;
        }
    }
    return rows[0..used];
}

fn input(c: Canvas, rect: Rect, action: edit.Action, text: Text, lines: usize) !void {
    const form = &c.ui.challenge.form;
    const x = rect.x;
    const y = rect.y;
    const width = rect.w;
    const height = rect.h;
    const focused = if (form.focus) |target| switch (target) {
        .field => |f| action == .field and action.field == f,
        .number => |r| action == .number and action.number == r,
        .json => false,
    } else false;
    const hot = c.area(x, y, width, height, .{ .challenge = .{ .design = action } });
    try c.box(x, y, width, height, 4, if (focused) teal else if (hot) amber else edge);
    const inset: f32 = if (focused) 2 else 1;
    try c.box(x + inset, y + inset, width - 2 * inset, height - 2 * inset, 3, if (focused and form.replace) 0xcfdfcf else 0xfff6df);
    var buf: [641]u8 = undefined;
    const value: Text = if (focused) if (form.replace) form.buffer[0..form.used] else try print(&buf, "{s}|{s}", .{ form.buffer[0..form.cursor], form.buffer[form.cursor..form.used] }) else text;
    if (action == .number) {
        var row: [1]Text = undefined;
        const visible = if (focused and !form.replace) editingLines(c, value, form.cursor, width - 8, &row)[0] else value;
        return c.centered(x, y + 9, width, visible, 12, teal);
    }
    if (!focused or form.replace) return wrap(c, x + 8, y + 9, width - 16, value, lines, 16, 12, ink);
    var rows: [8]Text = undefined;
    for (editingLines(c, value, form.cursor, width - 16, rows[0..lines]), 0..) |line, i| {
        try c.text(x + 8, y + 9 + 16 * n(i), line, 12, ink);
    }
}

fn briefing(c: Canvas, body: Rect) !void {
    const spec = &c.ui.challenge.form.draft.spec;
    var lines: [8]Rect = undefined;
    clay.column(body, 5, &.{ 16, 31, 25, 62, 16, 0, 16, 31 }, &lines);
    try c.text(body.x, lines[0].y + 2, "Title", 12, teal);
    try input(c, lines[1], .{ .field = .title }, spec.text(.title), 1);
    try c.text(body.x, lines[2].y + 6, "Objective", 12, teal);
    try button(c, clay.anchor(lines[2], 156, 25, .end, .center), "Use goal from rules", .generate, false);
    try input(c, lines[3], .{ .field = .goal }, spec.text(.goal), 3);
    try c.text(body.x, lines[4].y + 2, "Briefing", 12, teal);
    try input(c, lines[5], .{ .field = .brief }, spec.text(.brief), 8);
    try c.text(body.x, lines[6].y + 2, "Lesson or subtitle", 12, teal);
    try input(c, lines[7], .{ .field = .lesson }, spec.text(.lesson), 1);
}

fn rules(c: Canvas, body: Rect) !void {
    const form = &c.ui.challenge.form;
    const id = form.key.?.id;
    var buf: [200]u8 = undefined;
    const list = custom.Rule.fields(id);
    var rows: [std.enums.values(custom.Rule).len + 1]Rect = undefined;
    const heights: [rows.len]f32 = @splat(30);
    clay.column(body, 7, heights[0 .. list.len + 1], rows[0 .. list.len + 1]);
    for (list, rows[0..list.len]) |r, item| {
        var boxes: [5]Rect = undefined;
        clay.row(item, 5, &.{ 0, 115, 32, 96, 32 }, &boxes);
        const range = r.range();
        try c.line(body.x, item.y + 9, boxes[0].w, r.label(), 12, ink);
        if (form.draft.spec.overridden(r)) {
            try button(c, clay.anchor(item, 170, 30, .end, .center), "Edit in Data", .{ .section = .objectives }, false);
            continue;
        }
        try c.centered(boxes[1].x, item.y + 10, boxes[1].w, try print(&buf, "{d} – {d}", .{ range.min, range.max }), 10, amber);
        try button(c, boxes[2], "-", .{ .bump = .{ .rule = r, .up = false } }, false);
        try input(c, boxes[3], .{ .number = r }, try print(&buf, "{d}", .{form.draft.spec.rules.get(r)}), 1);
        try button(c, boxes[4], "+", .{ .bump = .{ .rule = r, .up = true } }, false);
    }
    const top = rows[list.len].y + 3;
    try c.rect(body.x, top, body.w, 1, edge);
    const note: Text = if (id == .pig) "Set zero for the original challenge of surviving a full day." else if (id.mission()) "A time limit of zero lets you finish at your own pace." else "Set a debt, death or escape limit to zero to switch it off.";
    try c.line(body.x, top + 11, body.w, note, 12, teal);
    try wrap(c, body.x, top + 37, body.w, try form.draft.spec.summary(id, &buf), 2, 16, 12, ink);
    if (id.mission()) {
        const hint: Text = switch (id) {
            .summit => "Use Edit island to move the start or the summit flag.",
            .stray => "Use Edit island to move the start or the stray's hiding place.",
            .cull => "Use Edit island to change the herds on the reserve.",
            else => "Use Edit island to change the starting point and animal population.",
        };
        try wrap(c, body.x, top + 85, body.w, hint, 2, 17, 12, teal);
    }
}

fn notes(c: Canvas, body: Rect) !void {
    const form = &c.ui.challenge.form;
    var path: [64]u8 = undefined;
    var buf: [192]u8 = undefined;
    var lines: [7]Rect = undefined;
    clay.column(body, 12, &.{ 18, 16, 0, 18, 16, 16, 51 }, &lines);
    try c.title(body.x, lines[0].y + 2, "Author notes", 15, teal);
    try c.text(body.x, lines[1].y, "These stay in the design file. Players never see them.", 12, ink);
    try input(c, lines[2], .{ .field = .notes }, custom.read(&form.draft.notes), 8);
    try c.title(body.x, lines[3].y + 2, "Local profile files", 15, teal);
    try c.text(body.x, lines[4].y, try print(&buf, "designs/{s}", .{try form.key.?.name(.json, &path)}), 12, ink);
    try c.text(body.x, lines[5].y, if (form.island) try print(&buf, "designs/{s}", .{try form.key.?.name(.island, &path)}) else "Builds from this design's island settings.", 12, ink);
    try wrap(c, body.x, lines[6].y, body.w, "Save as new copies the brief, conditions and any saved island. The original design stays in the list.", 3, 17, 12, teal);
}

pub fn draw(c: Canvas, x: f32, y: f32, w: f32) !void {
    const form = &c.ui.challenge.form;
    const key = form.key.?;
    var buf: [180]u8 = undefined;
    var bands: [5]Rect = undefined;
    clay.column(.{ .x = x, .y = y + 10, .w = w, .h = 524 }, 10, &.{ 29, 31, 0, 13, 32 }, &bands);
    var heading: [2]Rect = undefined;
    clay.row(bands[0], 12, &.{ 0, 127 }, &heading);
    try c.titleLine(x, heading[0].y + 5, heading[0].w, try print(&buf, "Edit  {s}", .{key.id.definition().title}), 21, teal);
    if (form.ask == null and (!files.web or !form.broken)) try button(c, heading[1], if (files.web) "Copy design" else "Open folder", .files, false);
    const body = bands[2];
    if (form.ask) |question| {
        const warning: Text = if (question == .discard) "Discard your unsaved changes?" else if (key.variant == 0) "Restore the original challenge?" else "Delete this practice?";
        try c.titleLine(x, body.y + 50, w, warning, 23, teal);
        try wrap(c, x, body.y + 108, w, if (question == .discard) "Your last save will stay on disk." else "The saved briefing, notes, conditions and island for this practice will be removed. Other copies will stay in the list.", 3, 19, 13, ink);
        var confirm: [2]Rect = undefined;
        clay.row(.{ .x = x, .y = body.y + 214, .w = w, .h = 37 }, 12, &.{ 0, 0 }, &confirm);
        try button(c, confirm[0], "Cancel", .cancel, true);
        try button(c, confirm[1], if (question == .discard) "Discard" else if (key.variant == 0) "Restore" else "Delete", .confirm, false);
        if (form.notice.len > 0) try c.line(x, body.y + 275, w, form.notice, 12, error_color);
        return;
    }
    if (!form.broken) {
        const tabs = std.enums.values(@TypeOf(form.tab));
        var nav: [tabs.len]Rect = undefined;
        const widths: [tabs.len]f32 = @splat(0);
        clay.row(bands[1], 6, &widths, &nav);
        for (tabs, nav, [_]Text{ "Briefing", "Rules", "Data", "Notes" }) |tab, r, name| try button(c, r, name, .{ .tab = tab }, form.tab == tab);
        switch (form.tab) {
            .briefing => try briefing(c, body),
            .rules => try rules(c, body),
            .notes => try notes(c, body),
            .data => try structured(c, body),
        }
    } else try wrap(c, x, body.y + 22, w, "The design could not be read. Check the file in your profile or remove this edit to start over.", 4, 18, 13, ink);
    const msg = if (form.notice.len > 0) form.notice else if (form.tab == .data) "Enter adds a line. Ctrl+A selects all. Ctrl+V pastes. Esc cancels this edit." else if (form.typing()) "Type to replace. Arrows move the cursor. Enter accepts. Esc cancels." else if (form.changed) "There are unsaved changes." else "Save, then choose Play edit or Edit island.";
    try c.line(x, bands[3].y, w, msg, 11, if (form.notice.len > 0) error_color else teal);
    var footer: [4]Rect = undefined;
    clay.row(bands[4], 6, &.{ 0, 0, 0, 0 }, &footer);
    try button(c, footer[0], "Back", .back, false);
    if (form.saved) try button(c, footer[1], if (key.variant == 0) "Revert" else "Delete", .revert, false);
    if (!form.broken) {
        try button(c, footer[2], "Save as new", .copy, false);
        try button(c, footer[3], "Save", .save, true);
    }
}

// Show long lines at a fixed readable size. Scroll just the current line
// when the caret would run past the right edge, keeping whole code points.
fn codeLine(c: Canvas, x: f32, y: f32, width: f32, bytes: Text, from: usize, end: usize) !void {
    const form = &c.ui.challenge.form;
    const current = form.cursor >= from and form.cursor <= end;
    const text_x = x + 42;
    const available = width - 56;
    var first = from;
    if (current and !form.replace) {
        first = @max(first, form.cursor -| 192);
        while (first < form.cursor and bytes[first] & 0xc0 == 0x80) first += 1;
        while (first < form.cursor and c.bodyWidth(bytes[first..form.cursor], 12) > available - 3) first = text_lines.advance(bytes, first);
    }
    var last = first;
    var click = first;
    const mx = c.ui.mouse[0] - (text_x + c.inset);
    var drawn: f32 = 0;
    while (last < end) {
        const next = text_lines.advance(bytes, last);
        const wide = c.bodyWidth(bytes[first..next], 12);
        if (wide > available) break;
        if (mx >= (drawn + wide) * 0.5) click = next;
        drawn = wide;
        last = next;
    }
    const hot = c.area(x + 1, y, width - 2, 16, .{ .challenge = .{ .design = .{ .caret = @intCast(click) } } });
    if (form.replace or current or hot) try c.rect(x + 35, y, width - 37, 16, if (form.replace) 0xc3dece else if (current) 0xdfeadb else 0xf6eed6);
    if (first > from) try c.text(x + 35, y + 2, "‹", 11, amber);
    if (last < end) try c.text(x + width - 12, y + 2, "›", 11, amber);
    const key = std.mem.findScalar(u8, bytes[first..last], ':');
    if (key) |stop| {
        const label = bytes[first .. first + stop + 1];
        try c.text(text_x, y + 2, label, 12, teal);
        try c.text(text_x + c.bodyWidth(label, 12), y + 2, bytes[first + stop + 1 .. last], 12, ink);
    } else try c.text(text_x, y + 2, bytes[first..last], 12, ink);
    if (current and form.typing() and !form.replace) try c.rect(text_x + c.bodyWidth(bytes[first..form.cursor], 12), y + 1, 1.4, 14, teal);
}

fn structured(c: Canvas, body: Rect) !void {
    const x = body.x;
    const w = body.w;
    const form = &c.ui.challenge.form;
    const id = form.key.?.id;
    const sec = form.section;
    const choices = sections.Section.listFor(id);
    const h = text_lines.page_lines * 16 + 12;
    var bands: [5]Rect = undefined;
    clay.column(body, 8, &.{ 28, 16, h, 28, 0 }, &bands);
    var nav: [std.enums.values(sections.Section).len]Rect = undefined;
    const widths: [nav.len]f32 = @splat(0);
    clay.row(bands[0], 4, widths[0..choices.len], nav[0..choices.len]);
    for (choices, nav[0..choices.len]) |tag, r| {
        try button(c, r, tag.title(), .{ .section = tag }, sec == tag);
        if (tag.changed(&form.draft)) try c.box(r.x + r.w - 10, r.y + 4, 6, 6, 3, 0xd29325);
    }
    try c.line(x + 2, bands[1].y + 2, w - 4, sec.hint(id), 12, teal);
    const sheet = bands[2];
    const bytes = form.buffer[0..form.used];
    const top = text_lines.first(bytes, form.cursor);
    const count = text_lines.row(bytes, bytes.len) + 1;
    try c.box(x, sheet.y, w, h, 5, if (form.typing()) teal else edge);
    try c.box(x + 1, sheet.y + 1, w - 2, h - 2, 4, 0xfffae8);
    try c.rect(x + 2, sheet.y + 3, 33, h - 6, 0xede2c6);
    var i: usize = 0;
    var offset: usize = 0;
    var buf: [100]u8 = undefined;
    while (i < top) : (i += 1) offset = text_lines.end(bytes, offset) + 1;
    while (i < @min(count, top + text_lines.page_lines)) : (i += 1) {
        const base = sheet.y + 6 + 16 * n(i - top);
        const last = text_lines.end(bytes, offset);
        try c.centered(x + 1, base + 3, 33, try print(&buf, "{d}", .{i + 1}), 10, amber);
        try codeLine(c, x, base, w, bytes, offset, last);
        offset = last + 1;
    }
    if (count > text_lines.page_lines) {
        const track: f32 = h - 8;
        const height = @max(12, track * n(text_lines.page_lines) / n(count));
        try c.rect(x + w - 5, sheet.y + 4 + (track - height) * n(top) / n(count - text_lines.page_lines), 3, height, teal);
    }
    const row = text_lines.row(bytes, form.cursor) + 1;
    var actions: [4]Rect = undefined;
    clay.row(bands[3], 6, &.{ 0, 74, 92, 77 }, &actions);
    try c.line(x + 2, bands[3].y + 9, actions[0].w - 4, try print(&buf, "Line {d} of {d}{s}", .{ row, count, if (form.dirty) @as(Text, " • edited") else "" }), 11, ink);
    try button(c, actions[1], "Reset", .reset, false);
    try button(c, actions[2], "Copy text", .copy_text, false);
    try button(c, actions[3], "Apply", .apply, true);
    if (form.island) {
        const kept = form.draft.use_island;
        var island: [2]Rect = undefined;
        clay.row(bands[4], 10, &.{ 150, 0 }, &island);
        try button(c, island[0], if (kept) "Use saved island" else "Build from data", .use_island, kept);
        try wrap(c, island[1].x, island[1].y + 2, island[1].w, if (kept) "Using the saved terrain. Switch to rebuild from the seed and layout." else "Using the seed and layout. The saved island stays on disk until you save another.", 2, 15, 11, teal);
    } else {
        const help: Text = switch (sec) {
            .layout => "Steps include kit, flat, entrance, path, road, fence, gap, pond, b and dino. Use Edit island to place things on the map.",
            .objectives => "Win with money, profit, rating, bus_riders, day, secure, contained or fences_whole. Lose on deaths, debt, loose_time or species_loose.",
            .opening => "Use IDs such as food_stand, sanitation or triceratops. Put an empty list in unlock to start without research.",
            .mission => "Use [x, z] for a cell or [] for automatic placement. Use Edit island to set the positions on the map.",
            .herd => "A new roster replaces the starting herd. Save as new to leave the original practice untouched.",
            .storms => "Use [] for no storms. Add up to 16 storms. The first day is 1 and midday falls at 0.5.",
            .island => "Save as new to try another seed. Author a custom layout in Data or choose Edit island to work directly on the terrain.",
        };
        try wrap(c, x + 2, bands[4].y + 2, w - 4, help, 2, 15, 11, teal);
    }
}

test "challenge fields keep the same font size and show the caret in long UTF-8 edits" {
    const t = std.testing;
    var ui: @import("../hud/hud.zig").Ui = .{ .at_title = true };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    const w = c.bodyWidth("WWWW", 12);
    try c.text(8, 9, "W", 12, ink);
    const glyph = mesh.vertices.items[0..6].*;
    mesh.clear();
    try wrap(c, 8, 9, w, "WWWWWWWWWWWWWWWW", 2, 16, 12, ink);
    try t.expectEqualDeep(glyph, mesh.vertices.items[0..6].*);

    var rows: [3]Text = undefined;
    for ([_]Text{ "|Überlange Wörter ohne Ende", "Wörter ohne |Ende", "ÜberlangeWörterOhneEnde|", "               |" }) |value| {
        const caret = std.mem.findScalar(u8, value, '|').?;
        for (1..rows.len + 1) |count| {
            var found = false;
            for (editingLines(c, value, caret, w, rows[0..count])) |line| {
                try t.expect(std.unicode.utf8ValidateSlice(line));
                try t.expect(c.bodyWidth(line, 12) <= w);
                if (std.mem.findScalar(u8, line, '|') != null) found = true;
            }
            try t.expect(found);
        }
    }
}

test "Clay challenge editor keeps fields, tabs and save actions distinct" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var ui: @import("../hud/hud.zig").Ui = .{ .at_title = true };
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .ui = &ui, .mesh = &mesh, .width = 716, .height = 660 };
    const index = &ui.challenge.library;
    const form = &ui.challenge.form;
    index.refresh(tmp.dir, t.io);
    _ = try form.action(index, tmp.dir, t.io, .{ .select = .{ .id = .storm_season } });
    for (std.enums.values(@TypeOf(form.tab))) |tab| {
        _ = try form.action(index, tmp.dir, t.io, .{ .tab = tab });
        mesh.clear();
        ui.used = 0;
        try draw(c, 44, 54, 628);
        var numbers: usize = 0;
        var saved = false;
        for (ui.hits[0..ui.used]) |hit| {
            const r = hit.rect;
            try t.expect(r.x >= 44 and r.x + r.w <= 672 and r.y >= 54 and r.y + r.h <= 588);
            const target = ui.hit(r.x + r.w / 2, r.y + r.h / 2).?;
            try t.expectEqualDeep(hit.action, target.action);
            if (hit.action.challenge.design == .number) numbers += 1;
            if (hit.action.challenge.design == .save) saved = true;
        }
        if (tab == .rules) try t.expectEqual(custom.Rule.fields(.storm_season).len, numbers);
        try t.expect(saved);
    }
}
