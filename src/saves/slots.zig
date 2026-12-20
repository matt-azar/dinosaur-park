//! Player saves. A fixed, independently checked directory record precedes
//! each portable checkpoint. A browser can list all parks without decoding
//! their maps. Only a random id ever becomes a file name.
const std = @import("std");
const format = @import("format.zig");
const Io = std.Io;
const Sha = std.crypto.hash.sha2.Sha256;
const titles = @import("name_order.zig");
const Text = []const u8;

pub const Id = u128;
// `exit` only names files written before 2026-12-20: leaving a park now
// writes the one autosave (Matt: one autosave slot, no other automatic saves).
pub const Kind = enum(u8) { manual, quick, auto, exit };
pub const Details = struct { day: u64, cash: i64, reserve: bool };
pub const Summary = struct { cells: u32, guests: u32, animals: u32, details: ?Details = null };
// Unchanged slot header capacity in bytes. New titles use the original
// 40-character convention, leaving any generated number outside that limit.
pub const name_limit = 96;
pub const title_chars = 40;
pub const default_name = "My park";
const quick_name = "Quick save";
const unsaved = "unsaved park";

pub const Info = struct {
    id: Id,
    park: Id = 0,
    current: Id = 0,
    kind: Kind = .manual,
    tick: u64 = 0,
    seed: u64 = 0,
    saved_at: i64 = 0,
    cells: u32 = 0,
    guests: u32 = 0,
    animals: u32 = 0,
    damaged: bool = false,
    // Retained generations keep their original reader compatibility.
    original_format: bool = false,

    // The extra precision orders multiple saves in one second.
    nanos: u32 = 0,
    length: u32 = 0,
    digest: [32]u8 = @splat(0),
    label: [name_limit]u8 = @splat(0),
    used: u8 = 0,

    pub fn name(self: *const Info) Text {
        return if (self.used == 0) "Damaged save" else self.label[0..self.used];
    }

    // The label is length-prefixed. Its unused tail fits an optional
    // dashboard summary for ordinary names, inside the same checksummed header.
    // Readers that predate this summary can still open and overwrite slots.
    // A digest prefix prevents an old writer copying a stale summary to
    // the next generation along with the title.
    const details_start = name_limit - 29;
    const details_tag = "\x00DS1";

    fn setDetails(self: *Info, summary: ?Details) void {
        @memset(self.label[self.used..], 0);
        const d = summary orelse return;
        if (self.used > details_start) return;
        const area = self.label[details_start..];
        @memcpy(area[0..4], details_tag);
        @memcpy(area[4..12], self.digest[0..8]);
        std.mem.writeInt(u64, area[12..20], d.day, .little);
        std.mem.writeInt(i64, area[20..28], d.cash, .little);
        area[28] = @intFromBool(d.reserve);
    }

    pub fn details(self: *const Info) ?Details {
        if (self.damaged or self.used > details_start) return null;
        const area = self.label[details_start..];
        if (!std.mem.eql(u8, area[0..4], details_tag) or
            !std.mem.eql(u8, area[4..12], self.digest[0..8]) or area[28] > 1) return null;
        return .{
            .day = std.mem.readInt(u64, area[12..20], .little),
            .cash = std.mem.readInt(i64, area[20..28], .little),
            .reserve = area[28] != 0,
        };
    }

    /// Older Zig slots used a bullet and sometimes a numeric suffix for
    /// automatic saves. Render those without changing their checked headers.
    pub fn displayName(self: *const Info, buf: []u8) !Text {
        if (self.damaged or self.kind == .manual) return self.name();
        if (self.kind == .quick) return quick_name;
        const prefix: Text = if (self.kind == .auto) "Autosave" else "Last visit";
        var park_name: Text = unsaved;
        if (self.current != 0) {
            const stored = self.name();
            if (std.mem.startsWith(u8, stored, prefix)) {
                const rest = stored[prefix.len..];
                if (std.mem.startsWith(u8, rest, ": ")) return stored;
                if (std.mem.startsWith(u8, rest, " • ")) park_name = rest[" • ".len..];
            } else park_name = stored;
        }
        return std.fmt.bufPrint(buf, "{s}: {s}", .{ prefix, park_name });
    }

    // Recovery labels never consume a player's chosen park name.
    fn nameKey(self: *const Info) Text {
        return switch (self.kind) {
            .manual => self.name(),
            .quick => quick_name,
            .auto, .exit => "",
        };
    }

    fn byName(_: void, a: Info, b: Info) bool {
        return titles.order(a.nameKey(), b.nameKey()) == .lt;
    }

    fn compareName(key: Text, row: Info) std.math.Order {
        return titles.order(key, row.nameKey());
    }

    pub fn newerThan(a: Info, b: Info) bool {
        return a.saved_at > b.saved_at or (a.saved_at == b.saved_at and a.nanos > b.nanos);
    }

    fn newest(_: void, a: Info, b: Info) bool {
        if (a.saved_at != b.saved_at or a.nanos != b.nanos) return a.newerThan(b);
        return a.id > b.id;
    }
};

pub fn filename(id: Id) [36]u8 {
    var buf: [36]u8 = undefined;
    _ = std.fmt.bufPrint(&buf, "{x:0>32}.dps", .{id}) catch unreachable;
    return buf;
}

// Builds before 2026-12-20 kept the previous generation of every
// overwritten slot beside it. Those copies are removed, never listed.
fn backupName(id: Id) [40]u8 {
    return filename(id) ++ ".bak".*;
}

fn isAutomatic(kind: Kind) bool {
    return kind == .auto or kind == .exit;
}

fn slotId(file: Text) ?Id {
    if (file.len != 36 or !std.mem.endsWith(u8, file, ".dps")) return null;
    const id = std.fmt.parseInt(Id, file[0..32], 16) catch return null;
    if (id == 0 or !std.mem.eql(u8, file, &filename(id))) return null;
    return id;
}

// DPSLOT02 tells older builds to skip checkpoints that can contain ECO4
// animal plans. The layout is still little endian, identical to DPSLOT01.
// The checkpoint digest is followed by a SHA-256 of the preceding bytes.
const Header = [264]u8;
const original_magic = "DPSLOT01";
const current_magic = "DPSLOT02";

// Wire order differs from Info, which also has fields that never go to disk.
const header_integers = .{ "id", "park", "current", "tick", "seed", "saved_at", "nanos", "cells", "guests", "animals", "length" };
const checksum_offset = blk: {
    var size: usize = current_magic.len;
    for (header_integers) |name| size += @bitSizeOf(@FieldType(Info, name)) / 8;
    // Kind, label length, label storage, reserved word and checkpoint digest.
    size += 1 + 1 + @sizeOf(@FieldType(Info, "label")) + @sizeOf(u16) + @sizeOf(@FieldType(Info, "digest"));
    if (original_magic.len != current_magic.len or size + Sha.digest_length != @sizeOf(Header))
        @compileError("Check the DPSLOT header layout before changing its size");
    break :blk size;
};

fn supported(prefix: []const u8) bool {
    return std.mem.eql(u8, prefix, original_magic) or std.mem.eql(u8, prefix, current_magic);
}

fn encode(info: Info) !Header {
    var bytes: Header = @splat(0);
    var w = Io.Writer.fixed(&bytes);
    try w.writeAll(if (info.original_format) original_magic else current_magic);
    inline for (header_integers) |name|
        try w.writeInt(@FieldType(Info, name), @field(info, name), .little);
    try w.writeByte(@backingInt(info.kind));
    try w.writeByte(info.used);
    try w.writeAll(&info.label);
    try w.writeInt(u16, 0, .little);
    try w.writeAll(&info.digest);
    std.debug.assert(w.buffered().len == checksum_offset);
    Sha.hash(w.buffered(), bytes[checksum_offset..], .{});
    return bytes;
}

fn decode(bytes: *const Header, id: Id) !Info {
    const magic = bytes[0..current_magic.len];
    var checksum: [Sha.digest_length]u8 = undefined;
    Sha.hash(bytes[0..checksum_offset], &checksum, .{});
    if (!std.mem.eql(u8, &checksum, bytes[checksum_offset..]) or !supported(magic)) return error.DamagedSlot;
    var r = Io.Reader.fixed(bytes[magic.len..checksum_offset]);
    var info: Info = .{ .id = id, .original_format = std.mem.eql(u8, magic, original_magic) };
    inline for (header_integers) |name|
        @field(info, name) = try r.takeInt(@FieldType(Info, name), .little);
    info.kind = std.enums.fromInt(Kind, try r.takeByte()) orelse return error.DamagedSlot;
    info.used = try r.takeByte();
    @memcpy(&info.label, try r.take(info.label.len));
    if (try r.takeInt(u16, .little) != 0) return error.DamagedSlot;
    @memcpy(&info.digest, try r.take(info.digest.len));
    if (info.id != id or info.park == 0 or (info.kind == .manual) != (info.current == id) or
        info.used == 0 or info.used > name_limit or info.length < 64 or info.length > format.max_bytes or
        info.nanos >= std.time.ns_per_s or info.tick > std.math.maxInt(i64) or !std.unicode.utf8ValidateSlice(info.name())) return error.DamagedSlot;
    for (info.name()) |ch| if (std.ascii.isControl(ch)) return error.DamagedSlot;
    return info;
}

// Never split a UTF-8 sequence to fit a suffix. Paths pasted from another
// application become ordinary labels, and empty input has a usable default.
fn makeName(info: *Info, raw: Text, rows: []const Info) !void {
    var buf: [name_limit]u8 = undefined;
    var n: usize = 0;
    var chars: usize = 0;
    var it = (try std.unicode.Utf8View.init(std.mem.trim(u8, raw, &std.ascii.whitespace))).iterator();
    while (it.nextCodepointSlice()) |part| {
        if (std.ascii.isControl(part[0])) continue;
        // Neither the private slot ID nor the portable filename is made
        // from this display string verbatim. Slashes are safe here.
        if (n + part.len > buf.len or chars >= title_chars) break;
        chars += 1;
        @memcpy(buf[n..][0..part.len], part);
        n += part.len;
    }
    const base: Text = if (n != 0) buf[0..n] else default_name;
    var serial: usize = 1;
    // The original name may itself end in " 2" at the byte limit.
    // Try one more numbered suffix than there are rows.
    while (serial <= rows.len + 2) : (serial += 1) {
        var suffix: [32]u8 = undefined;
        const tail: Text = if (serial == 1) "" else try std.fmt.bufPrint(&suffix, " {d}", .{serial});
        var end = @min(name_limit - tail.len, base.len);
        while (end < base.len and base[end] & 0xc0 == 0x80) end -= 1;
        info.used = @intCast((try std.fmt.bufPrint(&info.label, "{s}{s}", .{ base[0..end], tail })).len);
        const match = std.sort.binarySearch(Info, rows, info.name(), Info.compareName) orelse return;
        if (rows[match].id == info.id) return;
    }
    unreachable; // More distinct labels were tried than there are files.
}

/// Match exactly the name a new save would request before suffix numbering.
/// Leaving the field blank always requests a new, automatically named slot.
pub fn namedSlot(rows: []const Info, raw: Text) ?usize {
    if (std.mem.trim(u8, raw, " ").len == 0) return null;
    var requested = Info{ .id = 0 };
    makeName(&requested, raw, &.{}) catch return null;
    for (rows, 0..) |*row, i| {
        if (row.kind == .manual and !row.damaged and
            titles.order(row.name(), requested.name()) == .eq) return i;
    }
    return null;
}

/// Sort a temporary copy once when opening Save As. Keep the visible list
/// in date order and repeat name selection under the writer lock on save.
pub fn suggest(alloc: std.mem.Allocator, rows: []const Info, base: Text) !Info {
    const sorted = try alloc.dupe(Info, rows);
    defer alloc.free(sorted);
    std.mem.sort(Info, sorted, {}, Info.byName);
    var suggestion = Info{ .id = 0 };
    try makeName(&suggestion, base, sorted);
    return suggestion;
}

fn automaticName(info: *Info, parent: Text) !void {
    const prefix: Text = switch (info.kind) {
        .auto => "Autosave: ",
        .exit => "Last visit: ",
        .quick => "",
        .manual => unreachable,
    };
    const title: Text = if (info.kind == .quick) quick_name else if (parent.len == 0) unsaved else parent;
    var end = @min(title.len, name_limit - prefix.len);
    while (end < title.len and title[end] & 0xc0 == 0x80) end -= 1;
    info.used = @intCast((try std.fmt.bufPrint(&info.label, "{s}{s}", .{ prefix, title[0..end] })).len);
}

fn validate(data: Text) !format.Capture {
    const input = try format.Capture.parse(data);
    if (input.kind != .save) return error.SaveRequired;
    return input;
}

// Only a load or a successful save advances a visit's view. Browsing a
// refreshed list must never authorize replacing someone else's progress.
pub const Generations = struct {
    seen: [std.enums.values(Kind).len]?[32]u8 = @splat(null),

    pub fn from(row: Info) Generations {
        var result = Generations{};
        result.remember(row);
        return result;
    }

    pub fn remember(self: *Generations, row: Info) void {
        self.seen[@backingInt(row.kind)] = row.digest;
    }

    pub fn matches(self: *const Generations, row: Info) bool {
        const known = self.seen[@backingInt(row.kind)] orelse return false;
        return std.mem.eql(u8, &known, &row.digest);
    }
};

pub const Store = struct {
    alloc: std.mem.Allocator,
    io: Io,
    dir: Io.Dir,

    pub fn newId(self: Store) Id {
        var id: Id = 0;
        while (id == 0) self.io.random(std.mem.asBytes(&id));
        return id;
    }

    fn open(self: Store, id: Id) !Io.File {
        if (id == 0) return error.InvalidSlot;
        return self.dir.openFile(self.io, &filename(id), .{ .allow_directory = false, .follow_symlinks = false });
    }

    fn inspect(self: Store, file: Io.File, id: Id) !Info {
        var header: Header = undefined;
        const size = try file.readPositionalAll(self.io, &header, 0);
        // Never offer deletion or replacement of another version's slots.
        // Check the prefix even when its directory record has a different size.
        if (size >= current_magic.len and std.mem.eql(u8, header[0..6], "DPSLOT") and
            !supported(header[0..current_magic.len])) return error.UnsupportedSlotVersion;
        var row = if (size == header.len) decode(&header, id) catch null else null;
        if (row) |*info| {
            info.damaged = try file.length(self.io) != header.len + info.length;
            // A newer game can keep the slot envelope but change the
            // checkpoint version. Do not rotate or delete that file.
            var prefix: [8]u8 = undefined;
            if (try file.readPositionalAll(self.io, &prefix, header.len) == prefix.len and
                std.mem.startsWith(u8, &prefix, "DPSAVE") and
                !std.mem.eql(u8, &prefix, format.save_magic) and
                !std.mem.eql(u8, &prefix, format.island_magic) and
                !std.mem.eql(u8, &prefix, format.session_magic)) return error.UnsupportedSlotVersion;
            return info.*;
        }
        // Keep broken files visible and deletable. Retain a fingerprint so
        // a refreshed file cannot be deleted using an old confirmation.
        var damaged = Info{ .id = id, .damaged = true };
        Sha.hash(header[0..size], &damaged.digest, .{});
        return damaged;
    }

    fn head(self: Store, id: Id) !Info {
        const file = try self.open(id);
        defer file.close(self.io);
        return self.inspect(file, id);
    }

    fn scan(self: Store, comptime order: fn (void, Info, Info) bool, unsupported: ?*bool) ![]Info {
        if (unsupported) |flag| flag.* = false;
        var rows: std.ArrayList(Info) = .empty;
        defer rows.deinit(self.alloc);
        // Give each scan its own directory position, including when the
        // profile handle supplied by the caller cannot iterate directly.
        const dir = try self.dir.openDir(self.io, ".", .{ .iterate = true });
        defer dir.close(self.io);
        var it = dir.iterate();
        while (try it.next(self.io)) |entry| {
            if (entry.kind != .file) continue;
            const id = slotId(entry.name) orelse continue;
            // An unreadable neighbor cannot prevent Continue or a new
            // save. Manual overwrite and delete still recheck that file.
            const info = self.head(id) catch |err| switch (err) {
                error.FileNotFound => continue,
                error.UnsupportedSlotVersion => {
                    if (unsupported) |flag| flag.* = true;
                    continue;
                },
                error.AccessDenied, error.PermissionDenied, error.InputOutput, error.IsDir, error.WouldBlock, error.SymLinkLoop => {
                    std.log.warn("Skipped save {s} ({s})", .{ filename(id), @errorName(err) });
                    continue;
                },
                else => return err,
            };
            try rows.append(self.alloc, info);
        }
        std.mem.sort(Info, rows.items, {}, order);
        return rows.toOwnedSlice(self.alloc);
    }

    pub fn list(self: Store) ![]Info {
        return self.browse(null);
    }

    /// Every save, the newest first, with one automatic row at most: the
    /// newest autosave. Older autosaves and "Last visit" files left by
    /// earlier builds stay hidden until the next autosave removes them.
    pub fn browse(self: Store, unsupported: ?*bool) ![]Info {
        const rows = try self.scan(Info.newest, unsupported);
        errdefer self.alloc.free(rows);
        var kept: usize = 0;
        var auto_seen = false;
        for (rows) |row| {
            if (!row.damaged and isAutomatic(row.kind)) {
                if (auto_seen) continue;
                auto_seen = true;
            }
            rows[kept] = row;
            kept += 1;
        }
        return self.alloc.realloc(rows, kept);
    }

    pub fn read(self: Store, info: Info) ![]u8 {
        if (info.damaged) return error.DamagedSlot;
        const file = try self.open(info.id);
        defer file.close(self.io);
        const disk = try self.inspect(file, info.id);
        if (disk.damaged) return error.DamagedSlot;
        if (!std.meta.eql(info, disk)) return error.StaleSlot;
        const bytes = try self.alloc.alloc(u8, disk.length);
        errdefer self.alloc.free(bytes);
        if (try file.readPositionalAll(self.io, bytes, @sizeOf(Header)) != bytes.len) return error.DamagedSlot;
        const input = try validate(bytes);
        if (input.tick != disk.tick or input.seed != disk.seed or !std.mem.eql(u8, &disk.digest, bytes[bytes.len - 32 ..])) return error.DamagedSlot;
        return bytes;
    }

    // Serialize name selection and replacement across viewers of one
    // profile. Readers always see one complete generation of each file.
    fn lock(self: Store) !Io.File {
        return @import("../integration/desktop_lock.zig").acquire(self.dir, self.io, ".slots.lock");
    }

    pub fn put(self: Store, park: Id, current: Id, kind: Kind, overwrite: ?Info, name: Text, summary: Summary, data: Text) !Info {
        return self.write(park, current, kind, overwrite, null, .{ .typed = name }, summary, data);
    }

    /// Only Save As can explicitly transfer a named slot to another park.
    /// One-click Save and background writers still require the original owner.
    pub fn overwriteManual(self: Store, park: Id, target: Info, summary: Summary, data: Text) !Info {
        return self.write(park, 0, .manual, target, null, .confirmed, summary, data);
    }

    pub fn putImported(self: Store, path: Text, summary: Summary, data: Text) !Info {
        return self.write(self.newId(), 0, .manual, null, null, .{ .import_path = path }, summary, data);
    }

    /// Compare the selected manual and the destination under the same
    /// writer lock as the two renames, even for parks with no manual save.
    pub fn saveVisit(self: Store, park: Id, current: Id, known: *const Generations, kind: Kind, summary: Summary, data: Text) !Info {
        return self.write(park, current, kind, null, known, .{ .typed = "" }, summary, data);
    }

    const Title = union(enum) { typed: Text, import_path: Text, confirmed };

    fn write(self: Store, park: Id, current: Id, requested: Kind, overwrite: ?Info, expected: ?*const Generations, title: Title, summary: Summary, data: Text) !Info {
        if (park == 0) return error.InvalidPark;
        // Leaving a park writes the one autosave like the daily one.
        const kind: Kind = if (requested == .exit) .auto else requested;
        const input = try validate(data);
        const writer = try self.lock();
        defer writer.close(self.io);
        // A sorted name index avoids a full scan for each numeric suffix
        // when the player imports many files with the same name.
        const rows = try self.scan(Info.byName, null);
        defer self.alloc.free(rows);
        var replace: ?Info = null;
        var manual: Id = 0;
        var parent: Text = "";
        if (overwrite) |old| {
            if (old.park != park and title != .confirmed) return error.WrongPark;
            if (old.kind != .manual or kind != .manual) return error.ProtectedSlot;
            if (old.damaged) return error.DamagedSlot;
            if (!std.meta.eql(try self.head(old.id), old)) return error.StaleSlot;
            replace = old;
        }
        // There is one autosave for every park: the newest readable one is
        // rewritten and every other automatic file goes.
        var autosave: ?Info = null;
        for (rows) |*row| {
            if (kind == .auto and isAutomatic(row.kind) and !row.damaged and
                (autosave == null or Info.newest({}, row.*, autosave.?))) autosave = row.*;
            if (row.park != park) continue;
            if (row.kind == .manual and row.id == current and !row.damaged) {
                if (expected) |known| {
                    if (!known.matches(row.*)) continue;
                    if (kind == .manual) replace = row.*;
                }
                manual = current;
                parent = row.name();
            }
            if (kind == .quick and row.kind == .quick and !row.damaged) {
                // Keep truncated slots for recovery. If a previously
                // unreadable slot comes back, continue the newest one.
                if (replace == null or Info.newest({}, row.*, replace.?)) replace = row.*;
            }
        }
        const separate = if (expected) |known|
            (current != 0 and manual == 0) or (kind == .quick and replace != null and !known.matches(replace.?))
        else
            false;
        if (separate) {
            replace = null;
            manual = 0;
            parent = "";
        }
        if (kind == .auto) replace = autosave;
        // A header alone cannot tell us that a checkpoint survived. A named
        // save whose park no longer reads is kept for the player to delete.
        if (kind == .manual) if (replace) |old| {
            const previous = self.read(old) catch |err| switch (err) {
                error.CorruptPark, error.DamagedSlot, error.UnknownParkVersion => return error.DamagedSlot,
                else => return err,
            };
            self.alloc.free(previous);
        };
        const id = if (replace) |old| old.id else self.newId();
        const now = Io.Timestamp.now(self.io, .real);
        var info = Info{
            .id = id,
            .park = if (separate) self.newId() else park,
            .current = if (kind == .manual) id else manual,
            .kind = kind,
            .tick = input.tick,
            .seed = input.seed,
            .saved_at = now.toSeconds(),
            .nanos = @intCast(@mod(now.toNanoseconds(), std.time.ns_per_s)),
            .cells = summary.cells,
            .guests = summary.guests,
            .animals = summary.animals,
            .length = @intCast(data.len),
            .digest = data[data.len - 32 ..][0..32].*,
        };
        var imported: [name_limit]u8 = undefined;
        const name: Text = switch (title) {
            .confirmed => "",
            .typed => |text| text,
            .import_path => |path| @import("portable.zig").importTitle(path, rows, info.digest, &imported),
        };
        if (kind != .manual) {
            try automaticName(&info, parent);
        } else if (replace != null and (expected != null or name.len == 0 or std.mem.eql(u8, replace.?.name(), name))) {
            // A one-click save must keep the original title, including
            // names from older builds longer than the current input limit.
            info.label = replace.?.label;
            info.used = replace.?.used;
        } else {
            try makeName(&info, if (separate) "Recovered visit" else name, rows);
        }
        info.setDetails(summary.details);
        const header = try encode(info);
        const path = filename(id);
        // Written whole to a temporary file, synced, then renamed over the
        // old one: a crash leaves either the old save or the new.
        var file = try self.dir.createFileAtomic(self.io, &path, .{ .replace = replace != null });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, &header);
        try file.file.writeStreamingAll(self.io, data);
        try file.file.sync(self.io);
        if (replace != null) try file.replace(self.io) else try file.link(self.io);
        // The new save is complete. Clearing what is left over is best effort.
        if (kind == .auto) for (rows) |row| {
            if (row.id != id and isAutomatic(row.kind) and !row.damaged)
                self.dir.deleteFile(self.io, &filename(row.id)) catch {};
        };
        self.clearBackups();
        return info;
    }

    /// Remove the previous-generation copies earlier builds kept beside
    /// overwritten saves. A copy from a newer build is left alone.
    fn clearBackups(self: Store) void {
        const dir = self.dir.openDir(self.io, ".", .{ .iterate = true }) catch return;
        defer dir.close(self.io);
        var stale: std.ArrayList(Id) = .empty;
        defer stale.deinit(self.alloc);
        var it = dir.iterate();
        while (it.next(self.io) catch return) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".bak")) continue;
            const id = slotId(entry.name[0 .. entry.name.len - 4]) orelse continue;
            const file = self.dir.openFile(self.io, &backupName(id), .{ .allow_directory = false, .follow_symlinks = false }) catch continue;
            defer file.close(self.io);
            _ = self.inspect(file, id) catch continue;
            stale.append(self.alloc, id) catch return;
        }
        for (stale.items) |id| self.dir.deleteFile(self.io, &backupName(id)) catch {};
    }

    pub fn delete(self: Store, info: Info) !void {
        const writer = try self.lock();
        defer writer.close(self.io);
        if (!std.meta.eql(info, try self.head(info.id))) return error.StaleSlot;
        try self.dir.deleteFile(self.io, &filename(info.id));
        self.clearBackups();
    }
};

// Keep corruption and disk-failure checks independent of the simulation.
const fixture_body = format.save_magic ++ @as([24]u8, @splat(0)) ++ "MAP1\x01\x00\x00\x00mCLK1\x06\x00\x00\x00\x00\x00\x00\x00\x01\x00SCN1\x01\x00\x00\x00sENT1\x01\x00\x00\x00eGST1\x01\x00\x00\x00gDIN1\x01\x00\x00\x00d";

fn fixture(tick: u8) [fixture_body.len + 32]u8 {
    const body = fixture_body;
    var bytes: [body.len + 32]u8 = undefined;
    @memcpy(bytes[0..body.len], body);
    bytes[16] = tick;
    Sha.hash(bytes[0..body.len], bytes[body.len..], .{});
    return bytes;
}

test "slot header checksums pin the field order and widths for both versions" {
    // A round trip alone would miss an equal-width swap in the shared list.
    const sums = [_][]const u8{
        "ea8e46a50a0a9390470326ef4b238b8dbd6c79f55b374261ac14d83e3a449ba8",
        "195668c925f54c6deb2ad6681aff646e9b87ddabccd9b3c13dabddb2d73b35de",
    };
    for (sums, [_]bool{ true, false }) |sum, original| {
        var info: Info = .{
            .id = (1 << 112) + 1,
            .park = (1 << 71) + 2,
            .current = 3,
            .kind = .quick,
            .tick = 1234,
            .seed = 5678,
            .saved_at = -20,
            .nanos = 987654321,
            .cells = 128,
            .guests = 1000,
            .animals = 17,
            .length = 64000,
            .original_format = original,
            .digest = @splat(0xa5),
            .used = 4,
        };
        @memcpy(info.label[0..4], "Park");
        const bytes = try encode(info);
        try std.testing.expectEqualStrings(sum, &std.fmt.bytesToHex(bytes[checksum_offset..].*, .lower));
        try std.testing.expectEqualDeep(info, try decode(&bytes, info.id));
    }
}

test "slot names survive UTF-8 truncation and protected or stale slots cannot be replaced" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const bytes = fixture(0);
    const summary = Summary{ .cells = 128, .guests = 20, .animals = 3 };
    const park = store.newId();
    const herd = "🦕🦕🦕🦕🦕🦕🦕";
    const title = "  Isla/\t Verde " ++ herd ++ herd ++ herd ++ "éabc";
    const first = try store.put(park, 0, .manual, null, title, summary, &bytes);
    const second = try store.put(park, 0, .manual, null, title, summary, &bytes);
    try t.expect(std.mem.startsWith(u8, first.name(), "Isla/ Verde "));
    try t.expectEqual(name_limit, first.name().len);
    try t.expect(std.unicode.utf8ValidateSlice(second.name()));
    try t.expect(std.mem.endsWith(u8, second.name(), " 2"));
    const suffix = herd ++ herd ++ herd ++ "🦕🦕aa 2";
    const long = try store.put(park, 0, .manual, null, suffix, summary, &bytes);
    const copy = try store.put(park, 0, .manual, null, suffix, summary, &bytes);
    try t.expect(std.mem.endsWith(u8, copy.name(), " 3"));
    try store.delete(copy);
    try store.delete(long);
    const auto = try store.put(park, first.id, .auto, null, "", summary, &bytes);
    try t.expectError(error.ProtectedSlot, store.put(park, first.id, .manual, auto, title, summary, &bytes));
    try t.expectError(error.WrongPark, store.put(store.newId(), 0, .manual, first, title, summary, &bytes));
    const changed = try store.put(park, 0, .manual, first, "Revised", summary, &bytes);
    try t.expectError(error.StaleSlot, store.delete(first));
    try t.expectError(error.CorruptPark, store.put(park, changed.id, .manual, changed, title, summary, bytes[0 .. bytes.len - 1]));
    const restored = try store.read(changed);
    defer t.allocator.free(restored);
    try t.expectEqualSlices(u8, &bytes, restored);
    try tmp.dir.writeFile(t.io, .{ .sub_path = &filename(second.id), .data = "truncated" });
    const rows = try store.list();
    defer t.allocator.free(rows);
    try t.expectEqual(changed.id, rows[0].id);
    try t.expect(rows[2].damaged);
    try t.expectError(error.DamagedSlot, store.read(rows[2]));
    try store.delete(rows[2]);

    // A valid header with a missing body still identifies its park.
    // Retain it, start a usable replacement, then update just that one.
    const header = try encode(auto);
    try tmp.dir.writeFile(t.io, .{ .sub_path = &filename(auto.id), .data = &header });
    const fresh = try store.put(park, changed.id, .auto, null, "", summary, &bytes);
    try t.expect(fresh.id != auto.id);
    try t.expect((try store.head(auto.id)).damaged);
    const again = try store.put(park, changed.id, .auto, null, "", summary, &bytes);
    try t.expectEqual(fresh.id, again.id);
    try tmp.dir.writeFile(t.io, .{ .sub_path = &filename(again.id), .data = "DPSLOT03future" });
    try t.expectError(error.UnsupportedSlotVersion, store.delete(again));
    const alternate = try store.put(park, changed.id, .auto, null, "", summary, &bytes);
    try t.expect(alternate.id != auto.id and alternate.id != again.id);
    const usable = try store.list();
    defer t.allocator.free(usable);
    for (usable) |row| try t.expect(row.id != again.id);
}

test "an overwrite keeps no copy and clears the copies older builds kept" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 4, .animals = 3 };
    for ([_]Kind{ .manual, .auto, .quick }) |kind| {
        const id = store.newId();
        const first = try store.put(id, 0, kind, null, "Rain", summary, &fixture(1));
        // The previous generation an earlier build kept beside the save.
        try tmp.dir.writeFile(t.io, .{ .sub_path = &backupName(first.id), .data = &((try encode(first)) ++ fixture(1)) });
        const second = try store.put(id, 0, kind, if (kind == .manual) first else null, "Rain", summary, &fixture(2));
        try t.expectEqual(first.id, second.id);
        try t.expectError(error.FileNotFound, tmp.dir.openFile(t.io, &backupName(first.id), .{}));
        const saved = try store.read(second);
        defer t.allocator.free(saved);
        try t.expectEqualSlices(u8, &fixture(2), saved);
        try t.expectError(error.StaleSlot, store.read(first));
        try store.delete(second);
    }
    const rows = try store.list();
    defer t.allocator.free(rows);
    try t.expectEqual(0, rows.len);
}

test "files from newer builds are never replaced or removed" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 1 };
    const id = store.newId();
    const first = try store.put(id, 0, .manual, null, "Island", summary, &fixture(1));
    const target = backupName(first.id);
    try tmp.dir.writeFile(t.io, .{ .sub_path = &target, .data = "DPSLOT09future" });
    const later = try store.put(id, 0, .manual, first, "Later", summary, &fixture(2));
    try store.delete(later);
    var kept: [14]u8 = undefined;
    try t.expectEqualStrings("DPSLOT09future", try tmp.dir.readFile(t.io, &target, &kept));

    const automatic_row = try store.put(id, 0, .auto, null, "", summary, &fixture(1));
    {
        const f = try tmp.dir.openFile(t.io, &filename(automatic_row.id), .{ .mode = .write_only });
        defer f.close(t.io);
        try f.writePositionalAll(t.io, "DPSAVE19", @sizeOf(Header));
    }
    try t.expectError(error.UnsupportedSlotVersion, store.delete(automatic_row));
    const fresh = try store.put(id, 0, .auto, null, "", summary, &fixture(2));
    try t.expect(automatic_row.id != fresh.id);
    try t.expectError(error.UnsupportedSlotVersion, store.head(automatic_row.id));
}

test "saving from a stale visit preserves the other visit and its quick save" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const first = try store.put(store.newId(), 0, .manual, null, "Brook Falls", summary, &fixture(1));
    const next = try store.saveVisit(first.park, first.id, &Generations.from(first), .manual, summary, &fixture(9));
    try t.expectEqual(first.id, next.id);
    try t.expectEqualStrings(first.name(), next.name());
    const quick = try store.saveVisit(next.park, next.id, &Generations.from(next), .quick, summary, &fixture(10));
    for ([_]Kind{ .manual, .quick, .auto, .exit }) |kind| {
        const other = try store.saveVisit(first.park, first.id, &Generations.from(first), kind, summary, &fixture(4));
        try t.expect(other.park != first.park and other.id != first.id and other.id != quick.id);
        try t.expectEqual(if (kind == .manual) other.id else 0, other.current);
        const saved = try store.read(other);
        defer t.allocator.free(saved);
        try t.expectEqualSlices(u8, &fixture(4), saved);
    }
    const original = try store.read(next);
    defer t.allocator.free(original);
    try t.expectEqualSlices(u8, &fixture(9), original);
    const automatic = try store.read(quick);
    defer t.allocator.free(automatic);
    try t.expectEqualSlices(u8, &fixture(10), automatic);
}

test "a save from the first slot format is read and rewritten in the current one" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 0 };
    var old = try store.put(store.newId(), 0, .manual, null, "North shore", summary, &fixture(1));
    old.original_format = true;
    const original = try encode(old);
    {
        const file = try tmp.dir.openFile(t.io, &filename(old.id), .{ .mode = .write_only });
        defer file.close(t.io);
        try file.writePositionalAll(t.io, &original, 0);
    }
    const bytes = try store.read(old);
    defer t.allocator.free(bytes);
    try t.expectEqualSlices(u8, &fixture(1), bytes);
    const upgraded = try store.saveVisit(old.park, old.id, &Generations.from(old), .manual, summary, &fixture(2));
    try t.expectEqual(old.id, upgraded.id);
    try t.expect(!(try store.head(old.id)).original_format);
    const file = try store.open(old.id);
    defer file.close(t.io);
    var magic: [8]u8 = undefined;
    try t.expectEqual(magic.len, try file.readPositionalAll(t.io, &magic, 0));
    try t.expectEqualStrings("DPSLOT02", &magic);
}

// A file as a build before 2026-12-20 wrote it: an older autosave or a
// "Last visit" save, one of each park.
fn legacyAutomatic(store: Store, kind: Kind, park: Id, saved_at: i64) !Info {
    const body = fixture(5);
    var info = Info{ .id = store.newId(), .park = park, .kind = kind, .saved_at = saved_at, .length = body.len, .digest = body[body.len - 32 ..][0..32].* };
    try automaticName(&info, "");
    try store.dir.writeFile(store.io, .{ .sub_path = &filename(info.id), .data = &((try encode(info)) ++ body) });
    return info;
}

test "every park shares one autosave, written daily and on leaving" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const first = try store.saveVisit(store.newId(), 0, &.{}, .auto, summary, &fixture(1));
    const other = try store.saveVisit(store.newId(), 0, &.{}, .auto, summary, &fixture(2));
    try t.expect(other.id == first.id and other.park != first.park);
    const left = try store.saveVisit(first.park, 0, &Generations.from(first), .exit, summary, &fixture(3));
    try t.expect(left.id == first.id and left.park == first.park and left.kind == .auto);
    const saved = try store.read(left);
    defer t.allocator.free(saved);
    try t.expectEqualSlices(u8, &fixture(3), saved);

    // Automatic files of earlier builds: only the newest is listed, and
    // the next autosave replaces it and removes the rest.
    const visit = try legacyAutomatic(store, .exit, store.newId(), std.math.maxInt(i32));
    const old = try legacyAutomatic(store, .auto, store.newId(), 1);
    const manual = try store.put(store.newId(), 0, .manual, null, "Kept", summary, &fixture(4));
    const quick = try store.put(manual.park, manual.id, .quick, null, "", summary, &fixture(6));
    {
        const rows = try store.list();
        defer t.allocator.free(rows);
        try t.expectEqual(3, rows.len);
        try t.expectEqual(visit.id, rows[0].id);
    }
    const next = try store.saveVisit(manual.park, manual.id, &Generations.from(manual), .auto, summary, &fixture(7));
    try t.expectEqual(visit.id, next.id);
    try t.expectEqualStrings("Autosave: Kept", next.name());
    try t.expectError(error.FileNotFound, store.head(old.id));
    try t.expectError(error.FileNotFound, store.head(first.id));
    try t.expectEqualDeep(manual, try store.head(manual.id));
    try t.expectEqualDeep(quick, try store.head(quick.id));
    const rows = try store.list();
    defer t.allocator.free(rows);
    try t.expectEqual(3, rows.len);
}

test "suggestions and save titles use My park, the first free number and stable recovery names" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const park = store.newId();
    const stats = Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const first = try store.put(park, 0, .manual, null, "  ", stats, &fixture(1));
    const second = try store.put(park, first.id, .manual, null, "MY PARK", stats, &fixture(2));
    const third = try store.put(park, first.id, .manual, null, first.name(), stats, &fixture(3));
    try t.expectEqualStrings("My park", first.name());
    try t.expectEqualStrings("MY PARK 2", second.name());
    try t.expectEqualStrings("My park 3", third.name());
    try store.delete(second);
    const autosave = try store.put(park, first.id, .auto, null, "", stats, &fixture(4));
    const unsaved_auto = try store.put(store.newId(), 0, .auto, null, "", stats, &fixture(5));
    const quick = try store.put(park, first.id, .quick, null, "", stats, &fixture(6));
    const another = try store.put(store.newId(), 0, .quick, null, "", stats, &fixture(7));
    try t.expectEqualStrings("Quick save", quick.name());
    try t.expectEqualStrings("Quick save", another.name());
    try t.expectEqualStrings("Autosave: My park", autosave.name());
    try t.expectEqualStrings("Autosave: unsaved park", unsaved_auto.name());
    try t.expectEqual(first.id, quick.current);
    const rows = try store.list();
    defer t.allocator.free(rows);
    const next = try suggest(t.allocator, rows, first.name());
    try t.expectEqualStrings("My park 2", next.name());
    const saved = try store.put(park, first.id, .manual, null, first.name(), stats, &fixture(8));
    try t.expectEqualStrings(next.name(), saved.name());
    try t.expectEqualStrings("My park", (try store.head(first.id)).name());
    var long: Info = .{ .id = 0 };
    try makeName(&long, &@as([50]u8, @splat('a')), &.{});
    try t.expectEqual(title_chars, long.name().len);
}

test "legacy recovery labels are displayed without changing the stored record" {
    const t = std.testing;
    var old = Info{ .id = 9, .current = 2, .kind = .auto };
    const label = "Autosave • Moonwater";
    @memcpy(old.label[0..label.len], label);
    old.used = label.len;
    var text: [name_limit + 32]u8 = undefined;
    try t.expectEqualStrings("Autosave: Moonwater", try old.displayName(&text));
    try t.expectEqualStrings(label, old.name());
    old.kind = .quick;
    try t.expectEqualStrings("Quick save", try old.displayName(&text));
}

test "slot day and balance survive listing, recovery and changes by older writers" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const park = store.newId();
    var summary = Summary{ .cells = 128, .guests = 4, .animals = 3, .details = .{ .day = 3, .cash = -5432, .reserve = false } };
    const row = try store.put(park, 0, .manual, null, "Fern Bay", summary, &fixture(0));
    try t.expectEqual(summary.details, (try store.head(row.id)).details());
    var legacy = row;
    legacy.digest[0] +%= 1;
    try t.expectEqual(null, legacy.details());
    const eight = "海海海海海海海海";
    const wide = eight ++ eight ++ eight ++ eight;
    const long = try store.put(park, 0, .manual, null, wide, summary, &fixture(1));
    try t.expectEqualStrings(wide, long.name());
    try t.expectEqual(null, long.details());
    summary.details = .{ .day = 10, .cash = 1222333, .reserve = false };
    const updated = try store.put(park, row.id, .manual, row, "", summary, &fixture(2));
    try t.expectEqualStrings("Fern Bay", updated.name());
    try t.expectEqual(summary.details, (try store.head(row.id)).details());
    summary.details.?.reserve = true;
    const auto = try store.put(park, row.id, .auto, null, "", summary, &fixture(3));
    try t.expectEqualStrings("Autosave: Fern Bay", auto.name());
    try t.expectEqual(summary.details, (try store.head(auto.id)).details());
}

test "a confirmed manual overwrite transfers the slot and keeps the label" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const stats = Summary{ .cells = 128, .guests = 3, .animals = 8 };
    const original = try store.put(store.newId(), 0, .manual, null, "Río Verde", stats, &fixture(1));
    const other = try store.put(store.newId(), 0, .manual, null, "Highland", stats, &fixture(2));
    const quick = try store.put(original.park, original.id, .quick, null, "", stats, &fixture(3));
    try t.expectError(error.ProtectedSlot, store.overwriteManual(other.park, quick, stats, &fixture(4)));
    try t.expectError(error.WrongPark, store.put(other.park, other.id, .manual, original, "", stats, &fixture(4)));

    const next = try store.overwriteManual(other.park, original, stats, &fixture(4));
    try t.expectEqual(original.id, next.id);
    try t.expectEqual(next.id, next.current);
    try t.expectEqual(other.park, next.park);
    try t.expectEqualStrings("Río Verde", next.name());
    try t.expectEqualDeep(other, try store.head(other.id));
    try t.expectEqualDeep(quick, try store.head(quick.id));
    try t.expectError(error.StaleSlot, store.overwriteManual(original.park, original, stats, &fixture(5)));

    // An older session in the displaced park cannot silently reclaim it.
    const stale = try store.saveVisit(original.park, original.id, &Generations.from(original), .manual, stats, &fixture(5));
    try t.expect(stale.id != next.id and stale.park != other.park);
    try t.expectEqualDeep(next, try store.head(next.id));
    const saved = try store.saveVisit(next.park, next.id, &Generations.from(next), .manual, stats, &fixture(6));
    try t.expectEqual(next.id, saved.id);

    const final = try store.overwriteManual(original.park, saved, stats, &fixture(7));
    try store.delete(final);
    const rows = try store.list();
    defer t.allocator.free(rows);
    for (rows) |row| try t.expect(row.id != final.id);
}
