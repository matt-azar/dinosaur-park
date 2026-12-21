//! Player filenames for raw checkpoints shared between the desktop,
//! browser and CLI. A filename never becomes a private slot identifier.
const std = @import("std");
const slots = @import("slots.zig");

// Export the portable checkpoint untouched. Only this suggested filename
// uses the old lowercase, hyphenated convention. The private slots retain
// their stable identities and their original manual titles.
pub fn exportStem(row: slots.Info, buf: *[32]u8) []const u8 {
    switch (row.kind) {
        .auto => return "autosave",
        .quick => return "quick",
        .exit => return "last-visit",
        .manual => {},
    }
    var n: usize = 0;
    var name = std.unicode.Utf8View.initUnchecked(row.name()).iterator();
    while (name.nextCodepoint()) |rune| {
        const ch = @import("name_order.zig").lower(rune);
        if (ch < 128 and std.ascii.isAlphanumeric(@intCast(ch))) {
            buf[n] = @intCast(ch);
        } else if (n > 0 and buf[n - 1] != '-') {
            buf[n] = '-';
        } else continue;
        n += 1;
        if (n == buf.len) break;
    }
    if (n > 0 and buf[n - 1] == '-') n -= 1;
    return if (n == 0) "save" else buf[0..n];
}

pub fn suggestedFile(row: slots.Info, buf: []u8) ![]const u8 {
    var temp: [32]u8 = undefined;
    const base = exportStem(row, &temp);
    return std.fmt.bufPrint(buf, "{s}{s}.dinopark.save", .{ base, if (row.kind == .manual and reserved(base)) @as([]const u8, "-2") else "" });
}

pub fn reserved(stem: []const u8) bool {
    for ([_][]const u8{ "quick", "autosave", "auto1", "auto2", "auto3", "last-visit", "con", "prn", "aux", "nul" }) |name| {
        if (std.mem.eql(u8, stem, name)) return true;
    }
    return stem.len == 4 and std.ascii.isDigit(stem[3]) and (std.mem.eql(u8, stem[0..3], "com") or std.mem.eql(u8, stem[0..3], "lpt"));
}

// Importing an existing export in its original profile can recover case
// and punctuation. Require a unique title matching both the exact export
// stem and the checkpoint digest. Independent parks can have identical
// starting bytes, and two titles can yield the same filename.
fn sourceTitle(base: []const u8, rows: []const slots.Info, digest: [32]u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (rows) |*row| {
        if (row.damaged or !std.mem.eql(u8, &row.digest, &digest)) continue;
        var stem: [32]u8 = undefined;
        if (!std.mem.eql(u8, base, exportStem(row.*, &stem))) continue;
        if (row.kind == .manual and reserved(base)) continue;
        var title = row.name();
        if (row.kind == .auto or row.kind == .exit) {
            const prefix: []const u8 = if (row.kind == .auto) "Autosave: " else "Last visit: ";
            if (row.current == 0 or !std.mem.startsWith(u8, title, prefix)) return null;
            title = title[prefix.len..];
        }
        if (found) |first| if (!std.mem.eql(u8, title, first)) return null;
        found = title;
    }
    return found;
}

// A raw checkpoint has no directory record. For a file transferred from
// elsewhere, turn its .dinopark.save slug back into readable words.
pub fn importTitle(path: []const u8, rows: []const slots.Info, digest: [32]u8, buf: *[slots.name_limit]u8) []const u8 {
    const stem = std.fs.path.stem(path);
    const suffix = ".dinopark";
    if (!std.ascii.endsWithIgnoreCase(stem, suffix)) return stem;
    const base = stem[0 .. stem.len - suffix.len];
    if (sourceTitle(base, rows, digest)) |title| return title;
    if (std.mem.eql(u8, base, "quick")) return "Quick save";
    if (std.mem.eql(u8, base, "autosave") or std.mem.eql(u8, base, "last-visit")) return slots.default_name;
    if (base.len > buf.len) return base;
    var first = true;
    for (base, 0..) |c, i| {
        buf[i] = if (c == '-') ' ' else if (first) std.ascii.toUpper(c) else c;
        first = c == '-';
    }
    if (std.mem.startsWith(u8, base, "my-park") and (base.len == 7 or base[7] == '-')) buf[3] = 'p';
    return buf[0..base.len];
}
