//! The open park owns the save list. Rows and hit targets use absolute
//! indices so a second page never acts on the first page's saves.
const std = @import("std");
const slots = @import("../slots.zig");
const font = @import("font.zig");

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
    backups: bool = false,
    unsupported: bool = false,
    current: slots.Id = 0,
    title: [slots.name_limit]u8 = undefined,
    title_len: usize = 0,

    park: slots.Id = 0,
    armed: ?Action = null,
    buffer: [64]u8 = undefined,
    len: usize = 0,

    pub fn select(self: *Browser, row: ?*const slots.Info) void {
        self.current = if (row) |r| r.id else 0;
        self.title_len = if (row) |r| r.name().len else 0;
        if (row) |r| @memcpy(self.title[0..self.title_len], r.name());
    }

    // A recovery is a branch. Subsequent F5, automatic and exit saves
    // must not replace later progress in the original park.
    pub fn resumePark(self: *Browser, store: slots.Store, row: slots.Info, rows: []const slots.Info) void {
        self.select(null);
        self.park = if (row.backup) store.newId() else row.park;
        if (row.backup or row.current == 0) return;
        for (rows) |*parent| {
            if (!parent.backup and !parent.damaged and parent.kind == .manual and parent.id == row.current and parent.park == row.park) {
                self.select(parent);
                break;
            }
        }
    }

    fn pending(self: *const Browser, action: Action) bool {
        return if (self.armed) |armed| std.meta.eql(armed, action) else false;
    }
};

pub const page_size = 4;
const teal = 0x1e4a48;
const paper = 0xf3e7cb;
const ink = 0x2b231d;
const sand = 0xd8c49a;
const umber = 0x754817;
const madder = 0xa8432f;
const inner = 736;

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

fn input(c: anytype, x: f32, y: f32, text: []const u8) !void {
    try c.box(x, y, 578, 40, 7, teal);
    try c.box(x + 1, y + 1, 576, 38, 6, 0xfff7e6);
    // New text appears at the right edge even with a very long name.
    var shown = text;
    while (font.measure(shown, 14, .sans) > 544) {
        shown = shown[1..];
        while (shown.len != 0 and shown[0] & 0xc0 == 0x80) shown = shown[1..];
    }
    if (shown.len == 0) try c.text(x + 16, y + 13, "Type a name for this save", 13, umber);
    try c.text(x + 12, y + 13, shown, 14, ink);
    try c.rect(x + 12 + font.measure(shown, 14, .sans), y + 9, 2, 22, teal);
    try c.button(x + 590, y, 146, 40, "Create save", .{ .file = .create }, true);
}

fn entry(c: anytype, b: *const Browser, row: *const slots.Info, i: usize, x: f32, y: f32) !void {
    const current = !row.backup and row.id != 0 and row.id == b.current;
    const tag: []const u8 = switch (row.kind) {
        .manual => "Manual",
        .quick => "Quick",
        .auto => "Auto",
        .exit => "Last visit",
    };
    try c.rect(x, y, inner, 1, sand);
    if (current) {
        try c.box(x, y + 4, inner, 64, 5, 0xdee1bf);
        try c.rect(x, y + 5, 3, 62, teal);
    }
    try c.box(x + 12, y + 10, 78, 24, 5, if (current) teal else sand);
    try c.centered(x + 12, y + 17, 78, if (current) "Current" else tag, 10, if (current) paper else ink);
    const name = row.name();
    const cap = @min(15, 15 * 344 / @max(1, font.measure(name, 15, .sans)));
    try c.text(x + 100, y + 22 - cap / 2, name, cap, teal);
    var buf: [128]u8 = undefined;
    if (row.damaged) {
        try c.text(x + 12, y + 44, "Damaged save", 12, madder);
    } else {
        try c.text(x + 12, y + 44, try timestamp(&buf, row.saved_at), 11, ink);
        const summary = try std.fmt.bufPrint(&buf, "{d} guests    {d} animals    {d} cells", .{ row.guests, row.animals, row.cells });
        try c.centered(x + 208, y + 44, 243, summary, 11, ink);
    }
    if (b.mode == .save) {
        if (!row.damaged and row.park == b.park and b.park != 0 and row.kind == .manual) {
            const a = Action{ .overwrite = i };
            try c.button(x + 568, y + 18, 156, 36, if (b.pending(a)) "Confirm replace" else "Replace", .{ .file = a }, b.pending(a));
        } else try c.centered(x + 568, y + 30, 156, "Protected", 11, umber);
        return;
    }
    if (!row.damaged) {
        const load = Action{ .load = i };
        try c.button(x + 462, y + 18, 84, 36, if (b.pending(load)) "Confirm" else "Load", .{ .file = load }, b.pending(load));
        try c.button(x + 552, y + 18, 82, 36, "Export", .{ .file = .{ .export_save = i } }, false);
    }
    const remove = Action{ .delete = i };
    try c.button(x + 640, y + 18, 84, 36, if (b.pending(remove)) "Confirm" else "Delete", .{ .file = remove }, b.pending(remove));
}

pub fn draw(c: anytype) !void {
    const b = &c.ui.browser;
    const save = b.mode == .save;
    const x = @round((c.width - inner) / 2);
    const y = @round((c.height - 510) / 2);
    try c.plate(x - 26, y, inner + 52, 510);
    try c.picture(x, y + 10, 52, "park_hq");
    try c.title(x + 64, y + 23, if (save) "Save as" else if (b.backups) "Previous versions" else "Load park", 22, teal);
    try c.button(x + 614, y + 18, 122, 36, "Back", .{ .file = .back }, false);
    if (save) {
        try input(c, x, y + 72, b.buffer[0..b.len]);
    } else {
        const tip = if (b.unsupported) "Incompatible saves are hidden and kept intact." else if (b.backups) "Load a backup as a new park." else "Drop a .save file here to import a park.";
        try c.text(x, y + 84, tip, 13, if (b.unsupported) madder else ink);
        try c.button(x + 398, y + 72, 156, 38, if (b.backups) "Current saves" else "Backups", .{ .file = .backups }, b.backups);
        try c.button(x + 566, y + 72, 170, 38, "Import a save", .{ .file = .import_save }, false);
    }
    const first = @min(b.first, b.rows.len);
    const end = @min(first + page_size, b.rows.len);
    for (b.rows[first..end], first..) |*row, i| {
        try entry(c, b, row, i, x, y + 128 + @as(f32, @floatFromInt(i - first)) * 72);
    }
    if (b.rows.len == 0) {
        try c.picture(x + inner / 2 - 54, y + 166, 108, "entrance");
        try c.centered(x, y + 297, inner, if (b.backups) "No previous versions yet" else "No saved parks yet", 16, teal);
        try c.centered(x, y + 334, inner, if (save) "Enter a name above to make your first save." else if (b.backups) "Replacing a save keeps one previous version." else "Save this park or import a previous visit.", 12, ink);
        return;
    }
    try c.rect(x, y + 416, inner, 1, sand);
    const help: []const u8 = if (b.armed) |a| switch (a) {
        .delete => |i| if (b.backups) "Delete this backup permanently?" else if (b.rows[i].damaged) "Delete this damaged save?" else "Delete this save and its backup permanently?",
        .load => if (b.backups) "Open this backup and lose unsaved changes?" else "Load this park and lose unsaved changes?",
        .overwrite => "Replace this save with the current park?",
        else => "Drop a .save file in the window.",
    } else if (save) "Only manual saves for this park can be replaced." else if (b.backups) "Opening a backup keeps your current saves intact." else if (@import("../web/edition.zig").browser) "Export downloads a .save file you can take to the desktop game." else "Exports go to the exports folder in your profile.";
    try c.text(x, y + 451, help, 11, if (b.armed != null) madder else ink);
    if (first > 0) try c.button(x + 436, y + 438, 92, 36, "Previous", .{ .file = .previous }, false);
    var range: [80]u8 = undefined;
    try c.centered(x + 532, y + 451, 120, try std.fmt.bufPrint(&range, "{d} - {d} of {d}", .{ first + 1, end, b.rows.len }), 11, teal);
    if (end < b.rows.len) try c.button(x + 656, y + 438, 80, 36, "Next", .{ .file = .next }, false);
}
