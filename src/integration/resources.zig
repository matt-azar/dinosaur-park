//! One immutable allocation owns all payloads. Lookups borrow the original
//! bytes, so clients can cache views until their Store is destroyed.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Sha256 = std.crypto.hash.sha2.Sha256;
const codec = @import("quick_codec.zig");

pub const magic = "DPASSET1";
pub const Count = u32;
pub const header_bytes = magic.len + @sizeOf(Count);

// Name length, kind, reserved flags and data length, followed by at least
// one byte each of name and data. Reject impossible counts before allocating.
pub const NameLength = u16;
pub const DataLength = u32;
pub const entry_bytes = @sizeOf(NameLength) + 2 * @sizeOf(u8) + @sizeOf(DataLength);
const min_entry_bytes = entry_bytes + 1 + 1;

pub const max_bytes: usize = 512 * 1024 * 1024;
pub const max_entries: usize = 65535;
pub const max_asset: usize = 128 * 1024 * 1024;
pub const max_name: usize = 512;
pub const Kind = enum(u8) { data = 1, model, image, audio, font, shader, binary };

/// Logical names are relative to a single content root. Use the same
/// spelling, separators and case on every platform.
pub fn validateName(name: []const u8) !void {
    if (name.len == 0 or name.len > max_name) return error.InvalidAssetName;
    var components = std.mem.splitScalar(u8, name, '/');
    while (components.next()) |part| {
        if (part.len == 0 or part.len > 255 or part[0] == '.' or part[part.len - 1] == '.') return error.InvalidAssetName;
        for (part) |b| if (!std.ascii.isAlphanumeric(b) and b != '-' and b != '_' and b != '.') return error.InvalidAssetName;
    }
}

pub fn kindOf(name: []const u8) Kind {
    const ext = std.fs.path.extension(name);
    const eq = std.ascii.eqlIgnoreCase;
    if (eq(ext, ".glb") or eq(ext, ".gltf")) return .model;
    if (eq(ext, ".png") or eq(ext, ".jpg") or eq(ext, ".jpeg") or eq(ext, ".webp")) return .image;
    if (eq(ext, ".ogg") or eq(ext, ".wav") or eq(ext, ".mp3")) return .audio;
    if (eq(ext, ".ttf") or eq(ext, ".otf")) return .font;
    if (eq(ext, ".spv") or eq(ext, ".vert") or eq(ext, ".frag")) return .shader;
    if (eq(ext, ".json") or eq(ext, ".hits") or eq(ext, ".csv") or eq(ext, ".txt") or eq(ext, ".md")) return .data;
    return .binary;
}

fn folded(_: void, lhs: []const u8, rhs: []const u8) bool {
    return std.ascii.lessThanIgnoreCase(lhs, rhs);
}

fn unique(names: [][]const u8) !void {
    std.mem.sortUnstable([]const u8, names, {}, folded);
    for (names, 0..) |name, i| {
        if (i != 0 and std.ascii.eqlIgnoreCase(names[i - 1], name)) return error.DuplicateAsset;
    }
}

pub const Entry = struct {
    name: []const u8,
    kind: Kind,
    data: []const u8,
};

pub const Store = struct {
    allocator: Allocator,
    bytes: []const u8,
    entries: []const Entry,

    pub fn open(allocator: Allocator, io: std.Io, path: []const u8) !Store {
        return openWithProgress(allocator, io, path, null);
    }

    pub fn openWithProgress(allocator: Allocator, io: std.Io, path: []const u8, progress: anytype) !Store {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_bytes));
        return verifyOwned(allocator, bytes, progress);
    }

    /// Takes ownership on both success and failure.
    pub fn initOwned(allocator: Allocator, bytes: []u8) !Store {
        return verifyOwned(allocator, bytes, null);
    }

    fn verifyOwned(allocator: Allocator, bytes: []u8, progress: anytype) !Store {
        errdefer allocator.free(bytes);
        if (bytes.len < header_bytes + Sha256.digest_length or bytes.len > max_bytes) return error.InvalidPackSize;
        if (!std.mem.eql(u8, bytes[0..magic.len], magic)) return error.UnknownPackVersion;
        const end = bytes.len - Sha256.digest_length;
        var actual: [Sha256.digest_length]u8 = undefined;
        if (progress == null or codec.linked) {
            codec.sha256(bytes[0..end], &actual);
        } else {
            // Bound the time between window updates even in unoptimized builds.
            var hash = Sha256.init(.{});
            var offset: usize = 0;
            while (offset < end) {
                const next = @min(end, offset + 512 * 1024);
                hash.update(bytes[offset..next]);
                offset = next;
                try progress.?.packProgress(offset, end);
            }
            hash.final(&actual);
        }
        if (!std.mem.eql(u8, &actual, bytes[end..])) return error.CorruptPack;
        var in = std.Io.Reader.fixed(bytes[magic.len..end]);
        const count = try in.takeInt(Count, .little);
        if (count == 0 or count > max_entries or count > in.bufferedLen() / min_entry_bytes) return error.InvalidAssetCount;

        const entries = try allocator.alloc(Entry, count);
        errdefer allocator.free(entries);
        const names = try allocator.alloc([]const u8, count);
        defer allocator.free(names);
        for (entries, 0..) |*entry, i| {
            const n = try in.takeInt(NameLength, .little);
            const kind = try in.takeByte();
            if (try in.takeByte() != 0) return error.UnsupportedAssetFlags;
            const len = try in.takeInt(DataLength, .little);
            if (len == 0 or len > max_asset) return error.InvalidAssetSize;
            const name = try in.take(n);
            try validateName(name);
            if (kind != @backingInt(kindOf(name))) return error.InvalidAssetType;
            if (i != 0) switch (std.mem.order(u8, names[i - 1], name)) {
                .gt => return error.UnsortedAssets,
                .eq => return error.DuplicateAsset,
                .lt => {},
            };
            names[i] = name;
            entry.* = .{ .name = name, .kind = @fromBackingInt(@intCast(kind)), .data = try in.take(len) };
        }
        if (in.bufferedLen() != 0) return error.TrailingPackData;
        try unique(names);
        return .{ .allocator = allocator, .bytes = bytes, .entries = entries };
    }

    pub fn deinit(self: *Store) void {
        self.allocator.free(self.entries);
        self.allocator.free(self.bytes);
        self.* = undefined;
    }

    pub fn lookup(self: *const Store, name: []const u8) !Entry {
        try validateName(name);
        var lo: usize = 0;
        var hi: usize = self.entries.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const entry = self.entries[mid];
            switch (std.mem.order(u8, name, entry.name)) {
                .lt => hi = mid,
                .gt => lo = mid + 1,
                .eq => return entry,
            }
        }
        return error.AssetNotFound;
    }

    pub fn get(self: *const Store, name: []const u8, kind: Kind) ![]const u8 {
        const entry = try self.lookup(name);
        if (entry.kind != kind) return error.WrongAssetKind;
        return entry.data;
    }
};

test {
    _ = @import("resource_test.zig");
}

test "interactive pack verification reports partial progress, preserves the digest and releases canceled reads" {
    const t = std.testing;
    const Probe = struct {
        last: usize = 0,
        calls: usize = 0,
        cancel: bool = false,

        pub fn packProgress(self: *@This(), checked: usize, total: usize) !void {
            try t.expect(checked > self.last and checked <= total);
            self.last = checked;
            self.calls += 1;
            if (self.cancel) return error.StartupClosed;
        }
    };
    const size = 600000;
    const end = header_bytes + entry_bytes + 1 + size;
    const bytes = try t.allocator.alloc(u8, end + Sha256.digest_length);
    defer t.allocator.free(bytes);
    var w = std.Io.Writer.fixed(bytes);
    try w.writeAll(magic);
    try w.writeInt(Count, 1, .little);
    try w.writeInt(NameLength, 1, .little);
    try w.writeByte(@backingInt(Kind.binary));
    try w.writeByte(0);
    try w.writeInt(DataLength, size, .little);
    try w.writeByte('a');
    @memset(try w.writableSlice(size), 42);
    Sha256.hash(bytes[0..end], bytes[end..][0..Sha256.digest_length], .{});

    var probe = Probe{};
    const progress: ?*Probe = &probe;
    var store = try Store.verifyOwned(t.allocator, try t.allocator.dupe(u8, bytes), progress);
    defer store.deinit();
    try t.expect(probe.calls > 1 and probe.last == end);
    try t.expectEqual(size, (try store.get("a", .binary)).len);
    probe = .{ .cancel = true };
    try t.expectError(error.StartupClosed, Store.verifyOwned(t.allocator, try t.allocator.dupe(u8, bytes), progress));
    try t.expect(probe.last < end);
    probe = .{};
    bytes[end - 1] ^= 1;
    try t.expectError(error.CorruptPack, Store.verifyOwned(t.allocator, try t.allocator.dupe(u8, bytes), progress));
}
