//! The open park owns the save list. Rows and hit targets use absolute
//! indices so a second page never acts on the first page's saves.
const std = @import("std");
const clay = @import("../clay.zig");
const slots = @import("../../saves/slots.zig");
const edition = @import("../../web/edition.zig");

pub const Action = union(enum) {
    save,
    save_as,
    open,
    back,
    create,
    load: usize,
    overwrite: usize,
    confirm_overwrite: usize,
    cancel_overwrite,
    new_copy: usize,
    delete: usize,
    export_save: usize,
    import_save,
    backups,
    next,
    previous,
};

pub const Browser = struct {
    mode: enum { closed, save, open } = .closed,
    rows: []const slots.Info = &.{},
    first: usize = 0,
    synced: ?usize = null,
    backups: bool = false,
    unsupported: bool = false,
    dates: Dates = .{},
    current: slots.Id = 0,
    known: slots.Generations = .{},
    title: [slots.name_limit]u8 = undefined,
    title_len: usize = 0,

    park: slots.Id = 0,
    armed: ?Action = null,
    buffer: [slots.name_limit]u8 = undefined,
    suggestion: slots.Info = .{ .id = 0 },
    len: usize = 0,

    pub fn parentName(self: *const Browser, rows: []const slots.Info) []const u8 {
        return manualName(rows, self.park, self.current) orelse slots.default_name;
    }

    pub fn select(self: *Browser, row: ?*const slots.Info) void {
        self.current = if (row) |r| r.id else 0;
        self.known.seen[@backingInt(slots.Kind.manual)] = if (row) |r| r.digest else null;
        self.title_len = if (row) |r| r.name().len else 0;
        if (row) |r| @memcpy(self.title[0..self.title_len], r.name());
    }

    // A recovery is a branch. Subsequent F5, automatic and exit saves
    // must not replace later progress in the original park.
    pub fn resumePark(self: *Browser, store: slots.Store, row: slots.Info, rows: []const slots.Info) void {
        self.select(null);
        self.park = if (row.backup) store.newId() else row.park;
        self.known = .{};
        if (row.backup) return;
        // Rows are newest first. Only observe saves already present at load.
        for (rows) |candidate| {
            if (candidate.park == row.park and candidate.kind != .manual and !candidate.backup and !candidate.damaged and
                self.known.seen[@backingInt(candidate.kind)] == null) self.known.remember(candidate);
        }
        if (row.current == 0) return;
        for (rows) |*parent| {
            if (!parent.backup and !parent.damaged and parent.kind == .manual and parent.id == row.current and parent.park == row.park) {
                // A quick, automatic or exit save can predate the latest
                // manual save. Loading it must not retarget Save to that file.
                if (!row.newerThan(parent.*) and !std.mem.eql(u8, &parent.digest, &row.digest)) {
                    self.known = .{};
                    self.park = store.newId();
                    return;
                }
                self.select(parent);
                break;
            }
        }
    }

    pub fn canOverwrite(self: *const Browser, row: *const slots.Info) bool {
        return self.mode == .save and self.park != 0 and !self.backups and row.kind == .manual and
            !row.backup and !row.damaged and edition.playable(row.cells);
    }

    pub fn typedSlot(self: *const Browser) ?usize {
        return slots.namedSlot(self.rows, self.buffer[0..self.len]);
    }

    fn pending(self: *const Browser, action: Action) bool {
        return if (self.armed) |armed| std.meta.eql(armed, action) else false;
    }
};

pub const page_size = 6;
const hud = @import("../hud/hud.zig");
const frame = @import("menu_frame.zig");
const teal = frame.teal;
const madder = 0xa8432f;

pub fn population(buffer: []u8, row: *const slots.Info) ![]const u8 {
    const animals: []const u8 = if (row.animals == 1) "dinosaur" else "dinosaurs";
    const guests: []const u8 = if (row.guests == 1) "guest" else "guests";
    if (row.details()) |info| {
        if (info.reserve) return std.fmt.bufPrint(buffer, "Nature reserve, day {d}, {d} {s}", .{ info.day, row.animals, animals });
        var cash: [28]u8 = undefined;
        return std.fmt.bufPrint(buffer, "Day {d}, {s}, {d} {s}, {d} {s}", .{
            info.day, hud.dollars(&cash, info.cash), row.animals, animals, row.guests, guests,
        });
    }
    return std.fmt.bufPrint(buffer, "{d} {s}, {d} {s}", .{ row.animals, animals, row.guests, guests });
}

fn manualName(rows: []const slots.Info, park: slots.Id, current: slots.Id) ?[]const u8 {
    if (current == 0) return null;
    for (rows) |*row| {
        if (row.id == current and row.park == park and row.kind == .manual and !row.backup and !row.damaged) return row.name();
    }
    return null;
}

// SaveSystem.when used the current local offset for every row. Read the
// host clock once on opening the browser, never inside the draw loop.
const Dates = struct {
    now: i64 = 0,
    bias: i32 = 0,
    const Local = extern struct {
        year: c_int,
        month: c_int,
        day: c_int,
        hour: c_int,
        minute: c_int,
        second: c_int,
        nanosecond: c_int,
        weekday: c_int,
        utc_offset: c_int,
    };
    extern fn SDL_TimeToDateTime(time: i64, date: *Local, local: bool) bool;
    extern "browser" fn utcOffset() i32;

    pub fn init(io: std.Io) Dates {
        const now = std.Io.Timestamp.now(io, .real);
        var result = Dates{ .now = now.toSeconds() };
        if (edition.browser) {
            result.bias = utcOffset();
        } else if (!@import("builtin").is_test) {
            var local: Local = undefined;
            if (SDL_TimeToDateTime(@intCast(now.toNanoseconds()), &local, true)) result.bias = local.utc_offset;
        }
        return result;
    }

    fn timestamp(self: Dates, buffer: []u8, seconds: i64) ![]const u8 {
        const today = self.now + self.bias;
        const then = seconds +| self.bias;
        if (seconds <= 0 or then < 0 or then > 253402300799 or today < 0) return "Date unavailable";
        const epoch = std.time.epoch.EpochSeconds{ .secs = @intCast(then) };
        const clock = epoch.getDaySeconds();
        if (@divFloor(then, 86400) == @divFloor(today, 86400))
            return std.fmt.bufPrint(buffer, "Today {d:0>2}:{d:0>2}", .{ clock.getHoursIntoDay(), clock.getMinutesIntoHour() });
        const current = std.time.epoch.EpochSeconds{ .secs = @intCast(today) };
        const year = epoch.getEpochDay().calculateYearDay();
        const month = year.calculateMonthDay();
        const names = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
        const label = names[month.month.numeric() - 1];
        if (year.year != current.getEpochDay().calculateYearDay().year)
            return std.fmt.bufPrint(buffer, "{d} {s} {d}", .{ month.day_index + 1, label, year.year });
        return std.fmt.bufPrint(buffer, "{d} {s} {d:0>2}:{d:0>2}", .{ month.day_index + 1, label, clock.getHoursIntoDay(), clock.getMinutesIntoHour() });
    }
};

test "park dates use local midnight and recover the previous year's label" {
    const check = std.testing.expectEqualStrings;
    var buf: [48]u8 = undefined;
    const dates = Dates{ .now = 1735797600, .bias = -5 * 3600 }; // Jan 2, 2025 01:00
    try check("Today 00:00", try dates.timestamp(&buf, dates.now - 3600));
    try check("1 Jan 23:59", try dates.timestamp(&buf, dates.now - 3601));
    try check("31 Dec 2024", try dates.timestamp(&buf, dates.now - 90001));
    try check("Date unavailable", try dates.timestamp(&buf, 0));
    try check("Date unavailable", try dates.timestamp(&buf, std.math.maxInt(i64)));
    // Reopening the same profile after a timezone change reuses the UTC
    // timestamp. The previous day's save now falls on the current date.
    const pacific = Dates{ .now = dates.now, .bias = 13 * 3600 };
    try check("Today 17:59", try pacific.timestamp(&buf, dates.now - 3601));
}

fn input(c: hud.Canvas, r: clay.Rect, text: []const u8, suggestion: []const u8) !void {
    var boxes: [2]clay.Rect = undefined;
    clay.row(r, 8, &.{ 0, 112 }, &boxes);
    const x = boxes[0].x;
    const y = boxes[0].y;
    const w = boxes[0].w;
    try c.outlinedBox(x, y, w, 30, 4, teal, 0xfff7e6);
    const shown = c.editTail(text, w - 23, 11);
    if (shown.len == 0) {
        var buf: [slots.name_limit + 32]u8 = undefined;
        const hint = try std.fmt.bufPrint(&buf, "Name for a new save ({s})", .{suggestion});
        try c.line(x + 12, y + 10, w - 23, hint, 11, frame.dim);
    }
    try c.text(x + 8, y + 9, shown, 11, frame.ink);
    try c.rect(x + 9 + c.bodyWidth(shown, 11), y + 7, 1, 16, teal);
    try c.button(boxes[1].x, y, boxes[1].w, 30, "New Save", .{ .file = .create }, false);
}

fn entry(c: hud.Canvas, b: *const Browser, row: *const slots.Info, i: usize, x: f32, y: f32, w: f32) !void {
    const current = !row.backup and row.id != 0 and row.id == b.current;
    try c.plate(x, y, w, 56);
    var right = x + w - 8;
    // Move confirmation away from the original button so an ordinary
    // double click on Overwrite cannot replace a park.
    if (b.canOverwrite(row) and b.pending(.{ .overwrite = i })) {
        try c.button(right - 124, y + 8, 124, 40, "Confirm overwrite", .{ .file = .{ .confirm_overwrite = i } }, true);
        try c.button(right - 221, y + 13, 91, 30, "Cancel", .{ .file = .cancel_overwrite }, false);
        const duplicate = b.typedSlot() == i;
        if (duplicate) try c.button(right - 311, y + 13, 84, 30, "New copy", .{ .file = .{ .new_copy = i } }, false);
        const available = w - @as(f32, if (duplicate) 337 else 247);
        const warning: []const u8 = if (row.park == b.park) "Replace this save?" else "Replace a different park?";
        try c.titleLine(x + 8, y + 6, available, row.name(), 12, madder);
        try c.text(x + 8, y + 23, warning, 9, madder);
        try c.text(x + 8, y + 38, "The old save will be in Backups.", 9, frame.dim);
        return;
    }
    const remove = Action{ .delete = i };
    const confirm: []const u8 = if (row.backup) "Delete this backup?" else if (row.damaged) "Delete damaged file?" else "Delete save and any backup?";
    const remove_w: f32 = if (b.pending(remove)) 203 else 61;
    right -= remove_w;
    try c.button(right, y + 13, remove_w, 30, if (b.pending(remove)) confirm else "Delete", .{ .file = remove }, b.pending(remove));
    if (!row.damaged) {
        right -= 66;
        try c.button(right, y + 13, 60, 30, "Export", .{ .file = .{ .export_save = i } }, false);
        if (b.mode == .save) {
            if (b.canOverwrite(row)) {
                right -= 94;
                try c.button(right, y + 13, 88, 30, "Overwrite", .{ .file = .{ .overwrite = i } }, false);
            }
        } else if (edition.playable(row.cells)) {
            const open = Action{ .load = i };
            const lw: f32 = if (b.pending(open)) 218 else 50;
            right -= lw + 6;
            try c.button(right, y + 13, lw, 30, if (b.pending(open)) "Click again to leave this park" else "Load", .{ .file = open }, b.pending(open));
        }
    }

    const room = right - x - 16;
    var buf: [slots.name_limit + 192]u8 = undefined;
    var display: [slots.name_limit + 32]u8 = undefined;
    const name = try std.fmt.bufPrint(&buf, "{s}{s}", .{ try row.displayName(&display), if (current and !c.ui.at_title) @as([]const u8, "  (this park)") else "" });
    try c.titleLine(x + 8, y + 6, room, name, 12, teal);
    if (row.damaged) {
        try c.text(x + 8, y + 33, "Damaged save", 9, madder);
    } else if (!edition.playable(row.cells)) {
        try c.line(x + 8, y + 33, room, "Medium, Large and Huge parks need the desktop version.", 9, madder);
    } else {
        var stamp: [48]u8 = undefined;
        var counts: [128]u8 = undefined;
        // Quick saves are per park here. Keep the short title and show
        // the park in the summary when more than one slot has that title.
        const park_name = if (row.kind == .quick) manualName(b.rows, row.park, row.current) orelse "" else "";
        const summary = try population(&counts, row);
        try c.line(x + 8, y + 23, room, summary, 10, frame.ink);
        const when = try std.fmt.bufPrint(&buf, "{s}  -  {d} cells{s}{s}", .{
            try b.dates.timestamp(&stamp, row.saved_at), row.cells, if (park_name.len > 0) @as([]const u8, "  -  ") else "", park_name,
        });
        try c.line(x + 8, y + 38, room, when, 9.5, frame.dim);
    }
}

pub fn draw(c: hud.Canvas) !void {
    const b = &c.ui.browser;
    const save = b.mode == .save;
    var list: clay.Rect = undefined;
    var buf: [150]u8 = undefined;
    if (c.ui.at_title) {
        const em15 = hud.Canvas.button_size;
        const body = try frame.begin(c, .load, false, .{ .file = .back });
        var bands: [3]clay.Rect = undefined;
        clay.column(body.rect(), 8, &.{ 22, 0, 30 }, &bands);
        list = bands[1];
        const message = if (b.backups) "Previous versions open as new parks." else if (b.unsupported) "Incompatible saves are hidden and kept intact." else try std.fmt.bufPrint(&buf, "Saved parks, the newest first  (in the park, {s} quick-saves and {s} quick-loads)", .{ c.ui.settings.label(.quick_save), c.ui.settings.label(.quick_load) });
        try c.line(body.x, body.y + 16 - em15, body.w, message, em15, frame.dim);
        if (b.rows.len == 0) {
            try c.text(list.x, list.y + 16 - em15, if (b.backups) "No previous versions yet." else "No saved parks yet.", em15, frame.dim);
            const btn_y = list.y + 30;
            try c.control(.{ .x = body.x, .y = btn_y, .w = 139, .h = 30 }, "Import a save file...", .{ .file = .import_save }, false);
            try c.control(.{ .x = body.x + 149, .y = btn_y, .w = 125, .h = 30 }, if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
            try c.text(body.x + 284, btn_y + (30 - em15) * 0.5, "Or drop a .save file here.", em15, frame.dim);
            return;
        }
        var footer: [3]clay.Rect = undefined;
        clay.row(bands[2], 10, &.{ 139, 125, 0 }, &footer);
        try c.control(footer[0], "Import a save file...", .{ .file = .import_save }, false);
        try c.control(footer[1], if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
        try c.text(footer[2].x, footer[2].y + (30 - em15) * 0.5, "Or drop a .save file here.", em15, frame.dim);
    } else {
        c.ui.used = 0;
        _ = c.area(0, 0, c.width, c.height, .block);
        try c.shade(0, 0, c.width, c.height, 0, 0, 0.55);
        const w = std.math.clamp(@round(c.width * 0.61), 644, 774);
        const panel = clay.anchor(.{ .w = c.width, .h = c.height }, w, if (save) 558 else 518, .center, .center);
        try c.plate(panel.x, panel.y, panel.w, panel.h);
        var bands: [4]clay.Rect = undefined;
        const heights = [_]f32{ 30, 30, 0, 30 };
        const start: usize = if (save) 0 else 1;
        clay.column(panel.inset(16, 16), 10, heights[start..], bands[start..]);
        const label = if (save) "New save or overwrite" else if (b.backups) "Previous versions" else "Open park";
        try c.title(bands[start].x, bands[start].y + 6, label, 16, teal);
        list = bands[2];
        if (save) try input(c, bands[1], b.buffer[0..b.len], b.suggestion.name());
        var footer: [3]clay.Rect = undefined;
        const widths = [_]f32{ 0, 125, 178 };
        const back: usize = @intFromBool(save);
        clay.row(bands[3], 8, if (save) &.{ 0, 178 } else &widths, footer[back..]);
        try c.control(footer[back], "Back", .{ .file = .back }, false);
        if (!save) try c.control(footer[1], if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
        try c.control(footer[2], "Import a save file…", .{ .file = .import_save }, false);
    }
    // Imports and changing the backup filter can reposition the selected
    // save. A wheel or drag otherwise owns the first visible row.
    if (b.synced != b.first) c.ui.scroll = b.first;
    const first = try c.scrollbar(list.x + list.w - 12, list.y, list.h, page_size, b.rows.len);
    if (first != b.first and b.armed != null and b.armed.? == .overwrite) b.armed = null;
    b.first = first;
    b.synced = first;
    const end = @min(first + page_size, b.rows.len);
    if (b.rows.len > page_size) list.w -= 18;
    var boxes: [page_size]clay.Rect = undefined;
    const heights: [page_size]f32 = @splat(56);
    clay.column(list, 8, &heights, &boxes);
    for (b.rows[first..end], boxes[0 .. end - first], first..) |*row, box, i| try entry(c, b, row, i, box.x, box.y, box.w);
    if (b.rows.len == 0) try c.text(list.x, list.y + 5, if (b.backups) "No previous versions yet." else "No saved parks yet.", 11, frame.dim);
}
