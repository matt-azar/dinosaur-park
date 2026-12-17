//! Text, conditions and private author notes share the title's parchment.
//! All controls submit the same design actions used by keyboard navigation.
const std = @import("std");
const Canvas = @import("hud.zig").Canvas;
const font = @import("font.zig");
const designs = @import("designs.zig");
const edit = @import("designs_form.zig");
const custom = @import("../scenarios/custom.zig");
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

fn button(c: Canvas, x: f32, y: f32, width: f32, height: f32, label: Text, a: edit.Action, active: bool) !void {
    try c.button(x, y, width, height, label, .{ .challenge = .{ .design = a } }, active);
}

pub fn fit(c: Canvas, x: f32, y: f32, w: f32, text: Text, size: f32, color: u32, face: font.Face) !void {
    const scale = @min(1, w / @max(1, font.measure(text, size, face)));
    const top = y + (1 - scale) * size / 2;
    if (face == .serif) try c.title(x, top, text, size * scale, color) else try c.text(x, top, text, size * scale, color);
}

// A long pasted word or a narrow title panel must still show the content.
// Split only at code point boundaries and use the same font as rendering.
fn split(rest: Text, w: f32, size: f32) usize {
    var count: usize = 0;
    var it = std.mem.tokenizeScalar(u8, rest, ' ');
    while (it.next()) |word| {
        const end = @intFromPtr(word.ptr) - @intFromPtr(rest.ptr) + word.len;
        if (font.measure(rest[0..end], size, .sans) > w) break;
        count = end;
    }
    if (count > 0) return count;
    var i: usize = 0;
    while (i < rest.len) {
        i += std.unicode.utf8ByteSequenceLength(rest[i]) catch 1;
        if (count != 0 and font.measure(rest[0..i], size, .sans) > w) break;
        count = i;
    }
    return count;
}

pub fn wrap(c: Canvas, x: f32, y: f32, w: f32, text: Text, rows: usize, spacing: f32, size: f32, color: u32) !void {
    var lines: [14]Text = undefined;
    var current = size;
    var used: usize = 0;
    while (true) {
        var rest = text;
        used = 0;
        while (used < rows and rest.len != 0) : (used += 1) {
            const end = split(rest, w, current);
            lines[used] = rest[0..end];
            rest = std.mem.trimStart(u8, rest[end..], " ");
        }
        if (rest.len == 0) break;
        if (current <= 8) {
            // Very wide text still fits by balancing code points over rows.
            const count = std.unicode.utf8CountCodepoints(text) catch return;
            const block = (count + rows - 1) / rows;
            rest = text;
            used = 0;
            while (used < rows and rest.len != 0) : (used += 1) {
                var i: usize = 0;
                for (0..block) |_| {
                    if (i == rest.len) break;
                    i += std.unicode.utf8ByteSequenceLength(rest[i]) catch 1;
                }
                lines[used] = rest[0..i];
                rest = rest[i..];
            }
            break;
        }
        current -= 0.5;
    }
    for (lines[0..used], 0..) |line, i| try fit(c, x, y + spacing * n(i), w, line, current, color, .sans);
}

fn input(c: Canvas, x: f32, y: f32, width: f32, height: f32, action: edit.Action, text: Text, lines: usize) !void {
    const form = &c.ui.challenge.form;
    const focused = if (form.focus) |target| switch (target) {
        .field => |f| action == .field and action.field == f,
        .number => |r| action == .number and action.number == r,
    } else false;
    const hot = c.area(x, y, width, height, .{ .challenge = .{ .design = action } });
    try c.box(x, y, width, height, 4, if (focused) teal else if (hot) amber else edge);
    const inset: f32 = if (focused) 2 else 1;
    try c.box(x + inset, y + inset, width - 2 * inset, height - 2 * inset, 3, if (focused and form.replace) 0xcfdfcf else 0xfff6df);
    var buf: [641]u8 = undefined;
    const value: Text = if (focused) if (form.replace) form.buffer[0..form.used] else try print(&buf, "{s}|{s}", .{ form.buffer[0..form.cursor], form.buffer[form.cursor..form.used] }) else text;
    if (action == .number) return c.centered(x, y + 9, width, value, 12, teal);
    try wrap(c, x + 8, y + 9, width - 16, value, lines, 16, 12, ink);
}

fn briefing(c: Canvas, x: f32, y: f32, w: f32) !void {
    const spec = &c.ui.challenge.form.draft.spec;
    try c.text(x, y + 99, "Title", 12, teal);
    try input(c, x, y + 117, w, 31, .{ .field = .title }, spec.text(.title), 1);
    try c.text(x, y + 159, "Objective", 12, teal);
    try button(c, x + w - 146, y + 151, 146, 25, "Use goal from rules", .generate, false);
    try input(c, x, y + 179, w, 62, .{ .field = .goal }, spec.text(.goal), 3);
    try c.text(x, y + 252, "Briefing", 12, teal);
    try input(c, x, y + 270, w, 143, .{ .field = .brief }, spec.text(.brief), 8);
    try c.text(x, y + 423, "Lesson or subtitle", 12, teal);
    try input(c, x, y + 441, w, 31, .{ .field = .lesson }, spec.text(.lesson), 1);
}

fn rules(c: Canvas, x: f32, y: f32, w: f32) !void {
    const form = &c.ui.challenge.form;
    const id = form.key.?.id;
    var buf: [200]u8 = undefined;
    const list = custom.Rule.fields(id);
    for (list, 0..) |r, i| {
        const top = y + 101 + n(i) * 38;
        const range = r.range();
        try fit(c, x, top + 9, w - 280, r.label(), 12, ink, .sans);
        try c.centered(x + w - 282, top + 11, 110, try print(&buf, "{d} – {d}", .{ range.min, range.max }), 10, amber);
        try button(c, x + w - 167, top, 31, 30, "-", .{ .bump = .{ .rule = r, .up = false } }, false);
        try input(c, x + w - 132, top, 97, 30, .{ .number = r }, try print(&buf, "{d}", .{form.draft.spec.rules.get(r)}), 1);
        try button(c, x + w - 31, top, 31, 30, "+", .{ .bump = .{ .rule = r, .up = true } }, false);
    }
    const top = y + 108 + n(list.len) * 38;
    try c.rect(x, top, w, 1, edge);
    const note: Text = if (id == .pig) "Set zero for the original challenge of surviving a full day." else if (id.mission()) "A time limit of zero lets you finish at your own pace." else "Set a debt, death or escape limit to zero to switch it off.";
    try fit(c, x, top + 13, w, note, 12, teal, .sans);
    try wrap(c, x, top + 41, w, try form.draft.spec.rules.goal(id, &buf), 2, 16, 12, ink);
    if (id.mission()) {
        const hint: Text = switch (id) {
            .summit => "Use Edit island to move the start or the summit flag.",
            .stray => "Use Edit island to move the start or the stray's hiding place.",
            .cull => "Use Edit island to change the herds on the reserve.",
            else => "Use Edit island to change the starting point and animal population.",
        };
        try wrap(c, x, top + 89, w, hint, 2, 17, 12, teal);
    }
}

fn notes(c: Canvas, x: f32, y: f32, w: f32) !void {
    const form = &c.ui.challenge.form;
    var path: [64]u8 = undefined;
    var buf: [192]u8 = undefined;
    try c.text(x, y + 105, "Author notes", 15, teal);
    try c.text(x, y + 132, "These stay in the design file. Players never see them.", 12, ink);
    try input(c, x, y + 157, w, 141, .{ .field = .notes }, custom.read(&form.draft.notes), 8);
    try c.text(x, y + 325, "Local profile files", 14, teal);
    try c.text(x, y + 352, try print(&buf, "designs/{s}", .{try form.key.?.name(.json, &path)}), 12, ink);
    try c.text(x, y + 375, if (form.island) try print(&buf, "designs/{s}", .{try form.key.?.name(.island, &path)}) else "Uses the original island.", 12, ink);
    try wrap(c, x, y + 417, w, "Save as new copies the brief, conditions and any saved island. The original design stays in the list.", 3, 17, 12, teal);
}

pub fn draw(c: Canvas, x: f32, y: f32, w: f32) !void {
    const form = &c.ui.challenge.form;
    const key = form.key.?;
    var buf: [180]u8 = undefined;
    try fit(c, x, y + 15, w, try print(&buf, "Edit  {s}", .{key.id.definition().title}), 21, teal, .serif);
    if (form.ask) |question| {
        const warning: Text = if (question == .discard) "Discard your unsaved changes?" else if (key.variant == 0) "Restore the original challenge?" else "Delete this practice?";
        try fit(c, x, y + 140, w, warning, 23, teal, .serif);
        try wrap(c, x, y + 198, w, if (question == .discard) "Your last save will stay on disk." else "The saved briefing, notes, conditions and island for this practice will be removed. Other copies will stay in the list.", 3, 19, 13, ink);
        try button(c, x, y + 304, 160, 37, "Cancel", .cancel, true);
        try button(c, x + 173, y + 304, 160, 37, if (question == .discard) "Discard" else if (key.variant == 0) "Restore" else "Delete", .confirm, false);
        if (form.notice.len > 0) try fit(c, x, y + 365, w, form.notice, 12, error_color, .sans);
        return;
    }
    if (!form.broken) {
        const span = (w + 5) / 3;
        try button(c, x, y + 49, span - 5, 31, "Briefing", .{ .tab = .briefing }, form.tab == .briefing);
        try button(c, x + span, y + 49, span - 5, 31, "Rules", .{ .tab = .rules }, form.tab == .rules);
        try button(c, x + span * 2, y + 49, span - 5, 31, "Notes", .{ .tab = .notes }, form.tab == .notes);
        switch (form.tab) {
            .briefing => try briefing(c, x, y, w),
            .rules => try rules(c, x, y, w),
            .notes => try notes(c, x, y, w),
        }
    } else try wrap(c, x, y + 112, w, "The design could not be read. Check the file in your profile or remove this edit to start over.", 4, 18, 13, ink);
    const msg = if (form.notice.len > 0) form.notice else if (form.typing()) "Type to replace. Arrows move the cursor. Enter accepts. Esc cancels." else if (form.changed) "There are unsaved changes." else "Save, then choose Play edit or Edit island.";
    try fit(c, x, y + 481, w, msg, 11, if (form.notice.len > 0) error_color else teal, .sans);
    const span = (w + 6) / 4;
    try button(c, x, y + 502, span - 6, 32, "Back", .back, false);
    if (form.saved) try button(c, x + span, y + 502, span - 6, 32, if (key.variant == 0) "Revert" else "Delete", .revert, false);
    if (!form.broken) {
        try button(c, x + span * 2, y + 502, span - 6, 32, "Save as new", .copy, false);
        try button(c, x + span * 3, y + 502, span - 6, 32, "Save", .save, true);
    }
}
