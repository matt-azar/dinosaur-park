//! Player saves. A fixed, independently checked directory record precedes
//! each portable checkpoint. A browser can list all parks without decoding
//! their maps. Only a random id ever becomes a file name.
const std = @import("std");
const format = @import("format.zig");
const Io = std.Io;
const Sha = std.crypto.hash.sha2.Sha256;
const Text = []const u8;

pub const Id = u128;
pub const Kind = enum(u8) { manual, quick, auto, exit };
pub const Summary = struct { cells: u32, guests: u32, animals: u32 };
pub const name_limit = 96;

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

    // The extra precision orders multiple saves in one second.
    nanos: u32 = 0,
    length: u32 = 0,
    digest: [32]u8 = @splat(0),
    label: [name_limit]u8 = @splat(0),
    used: u8 = 0,

    pub fn name(self: *const Info) Text {
        return if (self.used == 0) "Damaged save" else self.label[0..self.used];
    }

    fn byName(_: void, a: Info, b: Info) bool {
        return std.ascii.lessThanIgnoreCase(a.name(), b.name());
    }

    fn compareName(key: Text, row: Info) std.math.Order {
        return std.ascii.orderIgnoreCase(key, row.name());
    }

    fn newest(_: void, a: Info, b: Info) bool {
        if (a.saved_at != b.saved_at) return a.saved_at > b.saved_at;
        if (a.nanos != b.nanos) return a.nanos > b.nanos;
        return a.id > b.id;
    }
};

pub fn filename(id: Id) [36]u8 {
    var buf: [36]u8 = undefined;
    _ = std.fmt.bufPrint(&buf, "{x:0>32}.dps", .{id}) catch unreachable;
    return buf;
}

fn slotId(file: Text) ?Id {
    if (file.len != 36 or !std.mem.endsWith(u8, file, ".dps")) return null;
    const id = std.fmt.parseInt(Id, file[0..32], 16) catch return null;
    if (id == 0 or !std.mem.eql(u8, file, &filename(id))) return null;
    return id;
}

// DPSLOT01 is little endian. The last two fields are the checkpoint's
// own digest and a SHA-256 of everything preceding the header checksum.
const Header = [264]u8;

fn encode(info: Info) !Header {
    var bytes: Header = @splat(0);
    var w = Io.Writer.fixed(&bytes);
    try w.writeAll("DPSLOT01");
    inline for (.{ info.id, info.park, info.current, info.tick, info.seed, info.saved_at, info.nanos, info.cells, info.guests, info.animals, info.length }) |field|
        try w.writeInt(@TypeOf(field), field, .little);
    try w.writeByte(@backingInt(info.kind));
    try w.writeByte(info.used);
    try w.writeAll(&info.label);
    try w.writeInt(u16, 0, .little);
    try w.writeAll(&info.digest);
    std.debug.assert(w.buffered().len == bytes.len - 32);
    Sha.hash(w.buffered(), bytes[232..], .{});
    return bytes;
}

fn decode(bytes: *const Header, id: Id) !Info {
    var checksum: [32]u8 = undefined;
    Sha.hash(bytes[0..232], &checksum, .{});
    if (!std.mem.eql(u8, &checksum, bytes[232..]) or !std.mem.eql(u8, bytes[0..8], "DPSLOT01")) return error.DamagedSlot;
    var r = Io.Reader.fixed(bytes[8..232]);
    var info: Info = .{ .id = id };
    inline for (.{ "id", "park", "current", "tick", "seed", "saved_at", "nanos", "cells", "guests", "animals", "length" }) |field|
        @field(info, field) = try r.takeInt(@FieldType(Info, field), .little);
    info.kind = std.enums.fromInt(Kind, try r.takeByte()) orelse return error.DamagedSlot;
    info.used = try r.takeByte();
    @memcpy(&info.label, try r.take(name_limit));
    if (try r.takeInt(u16, .little) != 0) return error.DamagedSlot;
    @memcpy(&info.digest, try r.take(32));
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
    var it = (try std.unicode.Utf8View.init(raw)).iterator();
    while (it.nextCodepointSlice()) |part| {
        const ch = part[0];
        if (std.ascii.isControl(ch) or ch == ' ' or ch == '/' or ch == '\\') {
            space = n != 0;
            continue;
        }
        if (n + @as(usize, @intFromBool(space)) + part.len > buf.len) break;
        if (space) {
            buf[n] = ' ';
            n += 1;
            space = false;
        }
        @memcpy(buf[n..][0..part.len], part);
        n += part.len;
    }
    const base: Text = if (n != 0) buf[0..n] else switch (info.kind) {
        .manual => "Untitled park",
        .quick => "Quick save",
        .auto => "Autosave",
        .exit => "Last visit",
    };
    var serial: usize = 1;
    // The original name may itself end in " (2)" at the byte limit.
    // Try one more numbered suffix than there are rows.
    while (serial <= rows.len + 2) : (serial += 1) {
        var suffix: [32]u8 = undefined;
        const tail: Text = if (serial == 1) "" else try std.fmt.bufPrint(&suffix, " ({d})", .{serial});
        var end = @min(name_limit - tail.len, base.len);
        while (end < base.len and base[end] & 0xc0 == 0x80) end -= 1;
        info.used = @intCast((try std.fmt.bufPrint(&info.label, "{s}{s}", .{ base[0..end], tail })).len);
        const match = std.sort.binarySearch(Info, rows, info.name(), Info.compareName) orelse return;
        if (rows[match].id == info.id) return;
    }
    unreachable; // More distinct labels were tried than there are files.
}

fn validate(data: Text) !format.Capture {
    const input = try format.Capture.parse(data);
    if (input.kind != .save) return error.SaveRequired;
    return input;
}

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
        if (size >= 8 and std.mem.eql(u8, header[0..6], "DPSLOT") and
            !std.mem.eql(u8, header[6..8], "01")) return error.UnsupportedSlotVersion;
        var row = if (size == header.len) decode(&header, id) catch null else null;
        if (row) |*info| {
            info.damaged = try file.length(self.io) != header.len + info.length;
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

    fn scan(self: Store, comptime order: fn (void, Info, Info) bool) ![]Info {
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
                error.FileNotFound, error.UnsupportedSlotVersion => continue,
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
        return self.scan(Info.newest);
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
        return self.dir.createFile(self.io, ".slots.lock", .{ .truncate = false, .lock = .exclusive, .resolve_beneath = true });
    }

    pub fn put(self: Store, park: Id, current: Id, kind: Kind, overwrite: ?Info, name: Text, summary: Summary, data: Text) !Info {
        if (park == 0) return error.InvalidPark;
        const input = try validate(data);
        const writer = try self.lock();
        defer writer.close(self.io);
        // A sorted name index avoids a full scan for each numeric suffix
        // when the player imports many files with the same name.
        const rows = try self.scan(Info.byName);
        defer self.alloc.free(rows);
        var replace: ?Id = null;
        var latest: ?Info = null;
        var manual: Id = 0;
        var parent: Text = "";
        if (overwrite) |old| {
            if (old.park != park) return error.WrongPark;
            if (old.kind != .manual or kind != .manual) return error.ProtectedSlot;
            if (old.damaged) return error.DamagedSlot;
            if (!std.meta.eql(try self.head(old.id), old)) return error.StaleSlot;
            replace = old.id;
        }
        for (rows) |*row| {
            if (row.park != park) continue;
            if (row.kind == .manual and row.id == current and !row.damaged) {
                manual = current;
                parent = row.name();
            }
            if (kind != .manual and row.kind == kind and !row.damaged) {
                // Keep truncated slots for recovery. If a previously
                // unreadable slot comes back, continue the newest one.
                if (latest == null or Info.newest({}, row.*, latest.?)) latest = row.*;
            }
        }
        if (latest) |row| replace = row.id;
        const id = replace orelse self.newId();
        const now = Io.Timestamp.now(self.io, .real);
        var info = Info{
            .id = id,
            .park = park,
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
        var label: [name_limit + 32]u8 = undefined;
        const automatic: Text = switch (kind) {
            .manual => "",
            .quick => "Quick save",
            .auto => "Autosave",
            .exit => "Last visit",
        };
        const title = if (name.len == 0 and kind != .manual and parent.len != 0)
            try std.fmt.bufPrint(&label, "{s} • {s}", .{ automatic, parent })
        else
            name;
        try makeName(&info, title, rows);
        const header = try encode(info);
        const path = filename(id);
        var file = try self.dir.createFileAtomic(self.io, &path, .{ .replace = replace != null });
        defer file.deinit(self.io);
        try file.file.writeStreamingAll(self.io, &header);
        try file.file.writeStreamingAll(self.io, data);
        try file.file.sync(self.io);
        if (replace != null) try file.replace(self.io) else try file.link(self.io);
        return info;
    }

    pub fn delete(self: Store, info: Info) !void {
        const writer = try self.lock();
        defer writer.close(self.io);
        if (!std.meta.eql(info, try self.head(info.id))) return error.StaleSlot;
        try self.dir.deleteFile(self.io, &filename(info.id));
    }
};

test "slot names survive UTF-8 truncation and protected or stale slots cannot be replaced" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const store = Store{ .alloc = t.allocator, .io = t.io, .dir = tmp.dir };
    const body = format.save_magic ++ @as([24]u8, @splat(0)) ++ "MAP1\x01\x00\x00\x00mCLK1\x06\x00\x00\x00\x00\x00\x00\x00\x01\x00SCN1\x01\x00\x00\x00sENT1\x01\x00\x00\x00eGST1\x01\x00\x00\x00gDIN1\x01\x00\x00\x00d";
    var bytes: [body.len + 32]u8 = undefined;
    @memcpy(bytes[0..body.len], body);
    Sha.hash(body, bytes[body.len..], .{});
    const summary = Summary{ .cells = 128, .guests = 20, .animals = 3 };
    const park = store.newId();
    const title = "  Isla/\t Verde " ++ @as([80]u8, @splat('x')) ++ "éabc";
    const first = try store.put(park, 0, .manual, null, title, summary, &bytes);
    const second = try store.put(park, 0, .manual, null, title, summary, &bytes);
    try t.expect(std.mem.startsWith(u8, first.name(), "Isla Verde "));
    try t.expectEqual(name_limit, first.name().len);
    try t.expect(std.unicode.utf8ValidateSlice(second.name()));
    try t.expect(std.mem.endsWith(u8, second.name(), " (2)"));
    const suffix = @as([92]u8, @splat('a')) ++ " (2)";
    const long = try store.put(park, 0, .manual, null, suffix, summary, &bytes);
    const copy = try store.put(park, 0, .manual, null, suffix, summary, &bytes);
    try t.expect(std.mem.endsWith(u8, copy.name(), " (3)"));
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
    try tmp.dir.writeFile(t.io, .{ .sub_path = &filename(again.id), .data = "DPSLOT02future" });
    try t.expectError(error.UnsupportedSlotVersion, store.delete(again));
    const alternate = try store.put(park, changed.id, .auto, null, "", summary, &bytes);
    try t.expect(alternate.id != auto.id and alternate.id != again.id);
    const usable = try store.list();
    defer t.allocator.free(usable);
    for (usable) |row| try t.expect(row.id != again.id);
}
