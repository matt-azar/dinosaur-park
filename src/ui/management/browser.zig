//! The open park owns the save list. Rows and hit targets use absolute
//! indices so a second page never acts on the first page's saves.
const std = @import("std");
const slots = @import("../../saves/slots.zig");
const font = @import("../font.zig");

pub const Action = union(enum) {
    save,
    save_as,
    open,
    back,
    create,
    load: usize,
    overwrite: usize,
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
    return std.fmt.bufPrint(buffer, "{d} {s}, {d} {s}", .{
        row.animals, if (row.animals == 1) "dinosaur" else "dinosaurs",
        row.guests,  if (row.guests == 1) "guest" else "guests",
    });
}

fn manualName(rows: []const slots.Info, park: slots.Id, current: slots.Id) ?[]const u8 {
    if (current == 0) return null;
    for (rows) |*row| {
        if (row.id == current and row.park == park and row.kind == .manual and !row.backup and !row.damaged) return row.name();
    }
    return null;
}

fn timestamp(buffer: []u8, seconds: i64) ![]const u8 {
    // Keep corrupt dates out of the calendar's year loop.
    if (seconds <= 0 or seconds > 253402300799) return "Date unavailable";
    const epoch = std.time.epoch.EpochSeconds{ .secs = @intCast(seconds) };
    const year = epoch.getEpochDay().calculateYearDay();
    const month = year.calculateMonthDay();
    const time = epoch.getDaySeconds();
    return std.fmt.bufPrint(buffer, "{d}-{d:0>2}-{d:0>2}   {d:0>2}:{d:0>2} UTC", .{
        year.year, month.month.numeric(), month.day_index + 1, time.getHoursIntoDay(), time.getMinutesIntoHour(),
    });
}

fn input(c: hud.Canvas, x: f32, y: f32, text: []const u8, suggestion: []const u8) !void {
    try c.box(x, y, 474, 30, 4, teal);
    try c.box(x + 1, y + 1, 472, 28, 3, 0xfff7e6);
    var shown = text;
    while (c.bodyWidth(shown, 10) > 451) {
        shown = shown[1..];
        while (shown.len != 0 and shown[0] & 0xc0 == 0x80) shown = shown[1..];
    }
    if (shown.len == 0) {
        var buf: [slots.name_limit + 32]u8 = undefined;
        const hint = try std.fmt.bufPrint(&buf, "Name for a new save ({s})", .{suggestion});
        try c.text(x + 12, y + 10, hint, @min(10, 451 / c.bodyWidth(hint, 1)), frame.dim);
    }
    try c.text(x + 8, y + 10, shown, 10, frame.ink);
    try c.rect(x + 9 + c.bodyWidth(shown, 10), y + 7, 1, 16, teal);
    try c.button(x + 480, y, 100, 30, "New Save", .{ .file = .create }, false);
}

fn entry(c: hud.Canvas, b: *const Browser, row: *const slots.Info, i: usize, x: f32, y: f32, w: f32) !void {
    const current = !row.backup and row.id != 0 and row.id == b.current;
    try c.plate(x, y, w, 56);
    var right = x + w - 8;
    if (b.mode == .save) {
        if (!row.damaged and row.park == b.park and b.park != 0 and row.kind == .manual) {
            const a = Action{ .overwrite = i };
            const bw: f32 = if (b.pending(a)) 186 else 88;
            right -= bw;
            try c.button(right, y + 13, bw, 30, if (b.pending(a)) "Click again to overwrite" else "Overwrite", .{ .file = a }, b.pending(a));
        } else {
            right -= 71;
            try c.text(right, y + 23, "Protected", 10, frame.dim);
        }
    } else {
        const remove = Action{ .delete = i };
        const bw: f32 = if (b.pending(remove)) 155 else 61;
        right -= bw;
        try c.button(right, y + 13, bw, 30, if (b.pending(remove)) "Click again to delete" else "Delete", .{ .file = remove }, b.pending(remove));
        if (!row.damaged) {
            right -= 66;
            try c.button(right, y + 13, 60, 30, "Export", .{ .file = .{ .export_save = i } }, false);
            const open = Action{ .load = i };
            const lw: f32 = if (b.pending(open)) 190 else 50;
            right -= lw + 6;
            try c.button(right, y + 13, lw, 30, if (b.pending(open)) "Click again to leave this park" else "Load", .{ .file = open }, b.pending(open));
        }
    }

    const room = right - x - 16;
    var buf: [slots.name_limit + 128]u8 = undefined;
    var display: [slots.name_limit + 32]u8 = undefined;
    const name = try std.fmt.bufPrint(&buf, "{s}{s}", .{ try row.displayName(&display), if (current and !c.ui.at_title) @as([]const u8, "  (this park)") else "" });
    const cap = @min(11, room / @max(1, font.measure(name, 1, .heading)));
    try c.title(x + 8, y + 11, name, cap, teal);
    if (row.damaged) {
        try c.text(x + 8, y + 33, "Damaged save", 9, madder);
    } else {
        var stamp: [48]u8 = undefined;
        var counts: [48]u8 = undefined;
        // Quick saves are per park here. Keep the short title and show
        // the park in the summary when more than one slot has that title.
        const park_name = if (row.kind == .quick) manualName(b.rows, row.park, row.current) orelse "" else "";
        const summary = try std.fmt.bufPrint(&buf, "{s}{s}{s}, {d} cells  -  {s}", .{
            park_name, if (park_name.len > 0) @as([]const u8, "  -  ") else "", try population(&counts, row), row.cells, try timestamp(&stamp, row.saved_at),
        });
        try c.text(x + 8, y + 33, summary, @min(9, room / c.bodyWidth(summary, 1)), frame.dim);
    }
}

pub fn draw(c: hud.Canvas) !void {
    const b = &c.ui.browser;
    const save = b.mode == .save;
    var x: f32 = undefined;
    var y: f32 = undefined;
    const w: f32 = if (c.ui.at_title) 620 else 580;
    const list_h: f32 = if (c.ui.at_title) 375 else 420;
    var buf: [150]u8 = undefined;
    if (c.ui.at_title) {
        const body = try frame.begin(c, .load, false, .{ .file = .back });
        x = body.x;
        y = body.y + 30;
        const message = if (b.backups) "Previous versions open as new parks." else if (b.unsupported) "Incompatible saves are hidden and kept intact." else try std.fmt.bufPrint(&buf, "Saved parks, the newest first  (in the park, {s} quick-saves and {s} quick-loads)", .{ c.ui.settings.label(.quick_save), c.ui.settings.label(.quick_load) });
        try c.text(x, body.y + 5, message, 9.7, frame.dim);
        try c.button(x, body.y + 415, 156, 30, "Import a save file...", .{ .file = .import_save }, false);
        try c.button(x + 162, body.y + 415, 110, 30, if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
        try c.text(x + 282, body.y + 425, "Or drop a .save file here.", 10, frame.dim);
    } else {
        c.ui.used = 0;
        _ = c.area(0, 0, c.width, c.height, .block);
        try c.shade(0, 0, c.width, c.height, 0, 0, 0.55);
        const h: f32 = if (save) 552 else 514;
        const top = @round((c.height - h) / 2);
        x = @round((c.width - w) / 2);
        try c.plate(x - 8, top, w + 16, h);
        const label = if (save) "Save park" else if (b.backups) "Previous versions" else "Open park";
        try c.title(x + (w - font.measure(label, 15, .heading)) / 2, top + 15, label, 15, teal);
        y = top + 46;
        if (save) {
            try input(c, x, y, b.buffer[0..b.len], b.suggestion.name());
            y += 38;
        }
        const bottom = top + h - 38;
        const back_w: f32 = if (save) 418 else 302;
        try c.button(x, bottom, back_w, 30, "Back", .{ .file = .back }, false);
        if (!save) try c.button(x + 308, bottom, 110, 30, if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
        try c.button(x + 424, bottom, 156, 30, "Import a save file...", .{ .file = .import_save }, false);
    }
    // Imports and changing the backup filter can reposition the selected
    // save. A wheel or drag otherwise owns the first visible row.
    if (b.synced != b.first) c.ui.scroll = b.first;
    const first = try c.scrollbar(x + w - 12, y, list_h, page_size, b.rows.len);
    b.first = first;
    b.synced = first;
    const end = @min(first + page_size, b.rows.len);
    const row_w = w - @as(f32, if (b.rows.len > page_size) 12 else 0);
    for (b.rows[first..end], first..) |*row, i| try entry(c, b, row, i, x, y + @as(f32, @floatFromInt(i - first)) * 62, row_w);
    if (b.rows.len == 0) try c.text(x, y + 5, if (b.backups) "No previous versions yet." else "No saved parks yet.", 10, frame.dim);
}
