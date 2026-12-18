//! One immutable allocation owns all payloads. Lookups borrow the original
//! bytes, so clients can cache views until their Store is destroyed.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Sha256 = std.crypto.hash.sha2.Sha256;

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
        const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(max_bytes));
        return initOwned(allocator, bytes);
    }

    /// Takes ownership on both success and failure.
    pub fn initOwned(allocator: Allocator, bytes: []u8) !Store {
        errdefer allocator.free(bytes);
        if (bytes.len < header_bytes + Sha256.digest_length or bytes.len > max_bytes) return error.InvalidPackSize;
        if (!std.mem.eql(u8, bytes[0..magic.len], magic)) return error.UnknownPackVersion;
        const end = bytes.len - Sha256.digest_length;
        var actual: [Sha256.digest_length]u8 = undefined;
        Sha256.hash(bytes[0..end], &actual, .{});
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
