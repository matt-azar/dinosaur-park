//! Player saves. A fixed, independently checked directory record precedes
//! each portable checkpoint. A browser can list all parks without decoding
//! their maps. Only a random id ever becomes a file name.
const std = @import("std");
const format = @import("format.zig");
const Io = std.Io;
const Sha = std.crypto.hash.sha2.Sha256;
const Text = []const u8;

pub const Id = u128;
pub const Versions = enum { current, backups, both };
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
    // A copy is never a target for a new save. Its file has the same
    // portable header as the original and a separate directory entry.
    backup: bool = false,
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
        return std.ascii.lessThanIgnoreCase(a.nameKey(), b.nameKey());
    }

    fn compareName(key: Text, row: Info) std.math.Order {
        return std.ascii.orderIgnoreCase(key, row.nameKey());
    }

    pub fn newerThan(a: Info, b: Info) bool {
        return a.saved_at > b.saved_at or (a.saved_at == b.saved_at and a.nanos > b.nanos);
    }

    fn newest(_: void, a: Info, b: Info) bool {
        if (a.saved_at != b.saved_at or a.nanos != b.nanos) return a.newerThan(b);
        if (a.backup != b.backup) return !a.backup;
        return a.id > b.id;
    }
};

pub fn filename(id: Id) [36]u8 {
    var buf: [36]u8 = undefined;
    _ = std.fmt.bufPrint(&buf, "{x:0>32}.dps", .{id}) catch unreachable;
    return buf;
}

fn backupName(id: Id) [40]u8 {
    return filename(id) ++ ".bak".*;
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
    var space = false;
    var chars: usize = 0;
    var it = (try std.unicode.Utf8View.init(raw)).iterator();
    while (it.nextCodepointSlice()) |part| {
        const ch = part[0];
        if (std.ascii.isControl(ch) or ch == ' ' or ch == '/' or ch == '\\') {
            space = n != 0;
            continue;
        }
        const gap: usize = @intFromBool(space);
        if (n + gap + part.len > buf.len or chars + gap + 1 > title_chars) break;
        chars += gap + 1;
        if (space) {
            buf[n] = ' ';
            n += 1;
            space = false;
        }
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
        if (row.kind == .manual and !row.backup and !row.damaged and
            std.ascii.eqlIgnoreCase(row.name(), requested.name())) return i;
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

    fn open(self: Store, id: Id, backup: bool) !Io.File {
        if (id == 0) return error.InvalidSlot;
        return self.dir.openFile(self.io, if (backup) &backupName(id) else &filename(id), .{ .allow_directory = false, .follow_symlinks = false });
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
        return self.version(id, false);
    }

    fn version(self: Store, id: Id, backup: bool) !Info {
        const file = try self.open(id, backup);
        defer file.close(self.io);
        var info = try self.inspect(file, id);
        info.backup = backup;
        return info;
    }

    fn scan(self: Store, comptime order: fn (void, Info, Info) bool, versions: Versions, unsupported: ?*bool) ![]Info {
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
            const backup = std.mem.endsWith(u8, entry.name, ".bak");
            if (versions != .both and backup != (versions == .backups)) continue;
            const id = slotId(if (backup) entry.name[0 .. entry.name.len - 4] else entry.name) orelse continue;
            // An unreadable neighbor cannot prevent Continue or a new
            // save. Manual overwrite and delete still recheck that file.
            const info = self.version(id, backup) catch |err| switch (err) {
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
        return self.browse(.current, null);
    }

    pub fn browse(self: Store, versions: Versions, unsupported: ?*bool) ![]Info {
        return self.scan(Info.newest, versions, unsupported);
    }

    pub fn read(self: Store, info: Info) ![]u8 {
        if (info.damaged) return error.DamagedSlot;
        const file = try self.open(info.id, info.backup);
        defer file.close(self.io);
        var disk = try self.inspect(file, info.id);
        disk.backup = info.backup;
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

    fn write(self: Store, park: Id, current: Id, kind: Kind, overwrite: ?Info, expected: ?*const Generations, title: Title, summary: Summary, data: Text) !Info {
        if (park == 0) return error.InvalidPark;
        const input = try validate(data);
        const writer = try self.lock();
        defer writer.close(self.io);
        // A sorted name index avoids a full scan for each numeric suffix
        // when the player imports many files with the same name.
        const rows = try self.scan(Info.byName, .current, null);
        defer self.alloc.free(rows);
        var replace: ?Info = null;
        var manual: Id = 0;
        var parent: Text = "";
        if (overwrite) |old| {
            if (old.park != park and title != .confirmed) return error.WrongPark;
            if (old.backup or old.kind != .manual or kind != .manual) return error.ProtectedSlot;
            if (old.damaged) return error.DamagedSlot;
            if (!std.meta.eql(try self.head(old.id), old)) return error.StaleSlot;
            replace = old;
        }
        for (rows) |*row| {
            if (row.park != park) continue;
            if (row.kind == .manual and row.id == current and !row.damaged) {
                if (expected) |known| {
                    if (!known.matches(row.*)) continue;
                    if (kind == .manual) replace = row.*;
                }
                manual = current;
                parent = row.name();
            }
            if (kind != .manual and row.kind == kind and !row.damaged) {
                // Keep truncated slots for recovery. If a previously
                // unreadable slot comes back, continue the newest one.
                if (replace == null or Info.newest({}, row.*, replace.?)) replace = row.*;
            }
        }
        const separate = if (expected) |known|
            (current != 0 and manual == 0) or (replace != null and !known.matches(replace.?))
        else
            false;
        if (separate) {
            replace = null;
            manual = 0;
            parent = "";
        }
        // A header alone cannot tell us that a checkpoint survived. Only
        // rotate verified bytes, and leave damaged originals in place.
        const previous = if (replace) |old| self.read(old) catch |err| switch (err) {
            error.CorruptPark, error.DamagedSlot, error.UnknownParkVersion => blk: {
                if (kind == .manual) return error.DamagedSlot;
                replace = null;
                break :blk null;
            },
            else => return err,
        } else null;
        defer if (previous) |bytes| self.alloc.free(bytes);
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
        var file = try self.dir.createFileAtomic(self.io, &path, .{ .replace = replace != null });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, &header);
        try file.file.writeStreamingAll(self.io, data);
        try file.file.sync(self.io);
        if (replace) |old| {
            try self.retain(old, previous.?);
            try file.replace(self.io);
        } else try file.link(self.io);
        return info;
    }

    // A confirmed overwrite keeps the slot ID and label. Its previous
    // generation still belongs to the displaced park, never the new one.
    fn checkBackup(primary: Info, backup: Info) !void {
        if (backup.damaged or backup.park == primary.park) return;
        if (primary.kind == .manual and backup.kind == .manual and primary.id == backup.id and
            std.mem.eql(u8, primary.name(), backup.name())) return;
        return error.WrongPark;
    }

    // The new primary is already complete and synced. A failed copy or
    // interruption on either side of this rename leaves a readable primary.
    // Keep separate bytes so damage in place cannot spread to the other copy.
    fn retain(self: Store, old: Info, bytes: Text) !void {
        if (try self.prior(old.id)) |other| try checkBackup(old, other);
        const path = backupName(old.id);
        var copy = try self.dir.createFileAtomic(self.io, &path, .{ .replace = true });
        defer copy.deinit(self.io);
        try copy.file.writeStreamingAll(self.io, &try encode(old));
        try copy.file.writeStreamingAll(self.io, bytes);
        try copy.file.sync(self.io);
        try copy.replace(self.io);
    }

    fn prior(self: Store, id: Id) !?Info {
        return self.version(id, true) catch |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };
    }

    pub fn delete(self: Store, info: Info) !void {
        const writer = try self.lock();
        defer writer.close(self.io);
        if (!std.meta.eql(info, try self.version(info.id, info.backup))) return error.StaleSlot;
        if (info.backup) return self.dir.deleteFile(self.io, &backupName(info.id));
        // Never erase a good backup when removing an unreadable primary.
        // A confirmed deletion of a healthy slot must not resurrect it on Continue.
        if (!info.damaged) {
            if (try self.prior(info.id)) |other| {
                try checkBackup(info, other);
                if (self.read(info)) |data| {
                    self.alloc.free(data);
                    try self.dir.deleteFile(self.io, &backupName(info.id));
                } else |err| switch (err) {
                    error.CorruptPark, error.DamagedSlot, error.UnknownParkVersion => {},
                    else => return err,
                }
            }
        }
        try self.dir.deleteFile(self.io, &filename(info.id));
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
    try t.expect(std.mem.startsWith(u8, first.name(), "Isla Verde "));
    try t.expectEqual(name_limit - 1, first.name().len);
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

test "retain one verified generation and never rotate damage over it" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 4, .animals = 3 };
    for ([_]Kind{ .manual, .auto, .quick, .exit }) |kind| {
        const id = store.newId();
        const first = try store.put(id, 0, kind, null, "Rain", summary, &fixture(1));
        const second = try store.put(id, 0, kind, if (kind == .manual) first else null, "Rain", summary, &fixture(2));
        const backup = (try store.prior(first.id)).?;
        try t.expect(backup.backup);
        try t.expectError(error.ProtectedSlot, store.put(id, 0, .manual, backup, "Rain", summary, &fixture(3)));
        const last = try store.put(id, 0, kind, if (kind == .manual) second else null, "Rain", summary, &fixture(3));
        try t.expectError(error.StaleSlot, store.read(backup));
        try t.expectError(error.StaleSlot, store.delete(backup));
        const generations = try store.browse(.both, null);
        defer t.allocator.free(generations);
        try t.expectEqual(2, generations.len);
        const prior_copy = (try store.prior(last.id)).?;
        try t.expectEqual(2, prior_copy.tick);
        {
            const file = try tmp.dir.openFile(t.io, &filename(last.id), .{ .mode = .write_only });
            defer file.close(t.io);
            try file.writePositionalAll(t.io, "x", @sizeOf(Header) + 20);
        }
        try t.expectError(error.CorruptPark, store.read(last));
        if (kind == .manual) {
            try t.expectError(error.DamagedSlot, store.put(id, 0, kind, last, "Rain", summary, &fixture(4)));
        } else {
            const fresh = try store.put(id, 0, kind, null, "Rain", summary, &fixture(4));
            try t.expect(fresh.id != last.id);
            try store.delete(fresh);
        }
        try store.delete(last);
        const saved = try store.read(prior_copy);
        defer t.allocator.free(saved);
        try t.expectEqualSlices(u8, &fixture(2), saved);
        try store.delete(prior_copy);
    }
}

test "a failed backup or unsupported checkpoint never replaces the playable primary" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 1 };
    const id = store.newId();
    const first = try store.put(id, 0, .manual, null, "Island", summary, &fixture(1));
    const target = backupName(first.id);
    // The new primary is fully staged when publishing its backup fails.
    try tmp.dir.writeFile(t.io, .{ .sub_path = &target, .data = "DPSLOT09future" });
    try t.expectError(error.UnsupportedSlotVersion, store.put(id, 0, .manual, first, "Later", summary, &fixture(2)));
    const saved = try store.read(first);
    defer t.allocator.free(saved);
    try t.expectEqualSlices(u8, &fixture(1), saved);
    var unsupported = false;
    const rows = try store.browse(.both, &unsupported);
    defer t.allocator.free(rows);
    try t.expect(unsupported);
    try t.expectEqual(1, rows.len);
    try tmp.dir.deleteFile(t.io, &target);
    const later = try store.put(id, 0, .manual, first, "Later", summary, &fixture(2));
    try store.delete(later);
    try t.expectEqual(null, try store.prior(first.id));

    const automatic = try store.put(id, 0, .auto, null, "", summary, &fixture(1));
    {
        const f = try tmp.dir.openFile(t.io, &filename(automatic.id), .{ .mode = .write_only });
        defer f.close(t.io);
        try f.writePositionalAll(t.io, "DPSAVE19", @sizeOf(Header));
    }
    try t.expectError(error.UnsupportedSlotVersion, store.delete(automatic));
    const fresh = try store.put(id, 0, .auto, null, "", summary, &fixture(2));
    try t.expect(automatic.id != fresh.id);
    try t.expectError(error.UnsupportedSlotVersion, store.head(automatic.id));
}

test "saving from a stale visit preserves the other visit and its automatic saves" {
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
    const previous = try store.read((try store.prior(next.id)).?);
    defer t.allocator.free(previous);
    try t.expectEqualSlices(u8, &fixture(1), previous);
}

test "upgrading a profile keeps the previous generation readable by the older build" {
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
    const backup = (try store.prior(old.id)).?;
    try t.expect(backup.original_format);
    const retained = try store.read(backup);
    defer t.allocator.free(retained);
    try t.expectEqualSlices(u8, bytes, retained);
    for ([_]bool{ false, true }) |previous| {
        const file = try store.open(old.id, previous);
        defer file.close(t.io);
        var magic: [8]u8 = undefined;
        try t.expectEqual(magic.len, try file.readPositionalAll(t.io, &magic, 0));
        try t.expectEqualStrings(if (previous) "DPSLOT01" else "DPSLOT02", &magic);
    }
}

test "two visits without a manual save cannot rotate away each other's autosaves" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const summary = Summary{ .cells = 128, .guests = 0, .animals = 0 };
    const id = store.newId();
    const first = try store.saveVisit(id, 0, &.{}, .auto, summary, &fixture(1));
    const old = Generations.from(first);
    const a = try store.saveVisit(id, 0, &old, .auto, summary, &fixture(10));
    const b = try store.saveVisit(id, 0, &old, .auto, summary, &fixture(3));
    try t.expect(a.id == first.id and b.park != id and b.id != a.id);
    const again = try store.saveVisit(b.park, 0, &Generations.from(b), .auto, summary, &fixture(4));
    try t.expectEqual(b.id, again.id);
    const saved = try store.read(a);
    defer t.allocator.free(saved);
    try t.expectEqualSlices(u8, &fixture(10), saved);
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
    const first = summary.details;
    summary.details = .{ .day = 10, .cash = 1222333, .reserve = false };
    const updated = try store.put(park, row.id, .manual, row, "", summary, &fixture(2));
    try t.expectEqualStrings("Fern Bay", updated.name());
    try t.expectEqual(summary.details, (try store.head(row.id)).details());
    try t.expectEqual(first, (try store.prior(row.id)).?.details());
    summary.details.?.reserve = true;
    const auto = try store.put(park, row.id, .auto, null, "", summary, &fixture(3));
    try t.expectEqualStrings("Autosave: Fern Bay", auto.name());
    try t.expectEqual(summary.details, (try store.head(auto.id)).details());
}

test "a confirmed manual overwrite transfers the slot, keeps the label and backs up the displaced park" {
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
    const previous = (try store.prior(next.id)).?;
    try t.expectEqual(original.park, previous.park);
    const old_bytes = try store.read(previous);
    defer t.allocator.free(old_bytes);
    try t.expectEqualSlices(u8, &fixture(1), old_bytes);
    try t.expectError(error.ProtectedSlot, store.overwriteManual(other.park, previous, stats, &fixture(5)));

    // An older session in the displaced park cannot silently reclaim it.
    const stale = try store.saveVisit(original.park, original.id, &Generations.from(original), .manual, stats, &fixture(5));
    try t.expect(stale.id != next.id and stale.park != other.park);
    try t.expectEqualDeep(next, try store.head(next.id));
    const saved = try store.saveVisit(next.park, next.id, &Generations.from(next), .manual, stats, &fixture(6));
    try t.expectEqual(next.id, saved.id);
    try t.expectEqual(4, (try store.prior(saved.id)).?.tick);

    const final = try store.overwriteManual(original.park, saved, stats, &fixture(7));
    try store.delete(final);
    try t.expectEqual(null, try store.prior(final.id));
}
