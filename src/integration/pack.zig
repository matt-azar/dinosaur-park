//! Deterministic DPASSET1 writer for an explicit list of files under a trusted root.
const std = @import("std");
const resources = @import("resources.zig");
const Sha256 = std.crypto.hash.sha2.Sha256;

const Entry = struct {
    name: []const u8,
    size: usize = 0,

    fn less(_: void, a: Entry, b: Entry) bool {
        return std.mem.lessThan(u8, a.name, b.name);
    }

    fn lessFolded(_: void, a: Entry, b: Entry) bool {
        return std.ascii.lessThanIgnoreCase(a.name, b.name);
    }
};

/// The caller owns the returned bytes. Keep the source tree stable during both
/// passes. Measure first so the second pass can read into the final allocation.
pub fn build(alloc: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, paths: []const []const u8) ![]u8 {
    if (paths.len == 0 or paths.len > resources.max_entries) return error.InvalidAssetCount;
    const entries = try alloc.alloc(Entry, paths.len);
    defer alloc.free(entries);
    for (entries, paths) |*entry, name| {
        if (name.len == 0 or name.len > std.math.maxInt(resources.NameLength)) return error.InvalidAssetName;
        try resources.validateName(name);
        entry.* = .{ .name = name };
    }
    // Case variants can be far apart in wire order. Check them before any I/O.
    std.mem.sortUnstable(Entry, entries, {}, Entry.lessFolded);
    for (entries[1..], entries[0 .. entries.len - 1]) |cur, prev| {
        if (std.ascii.eqlIgnoreCase(cur.name, prev.name)) return error.DuplicateAsset;
    }
    std.mem.sortUnstable(Entry, entries, {}, Entry.less);

    var total: usize = resources.header_bytes + Sha256.digest_length;
    for (entries) |*entry| {
        entry.size = try asset(io, dir, entry.name, null);
        const length = resources.entry_bytes + entry.name.len + entry.size;
        if (length > resources.max_bytes - total) return error.PackTooLarge;
        total += length;
    }

    const bytes = try alloc.alloc(u8, total);
    errdefer alloc.free(bytes);
    const end = total - Sha256.digest_length;
    var out = std.Io.Writer.fixed(bytes[0..end]);
    try out.writeAll(resources.magic);
    try out.writeInt(resources.Count, @intCast(entries.len), .little);
    for (entries) |entry| {
        try out.writeInt(resources.NameLength, @intCast(entry.name.len), .little);
        try out.writeByte(@backingInt(resources.kindOf(entry.name)));
        try out.writeByte(0);
        try out.writeInt(resources.DataLength, @intCast(entry.size), .little);
        try out.writeAll(entry.name);
        _ = try asset(io, dir, entry.name, try out.writableSlice(entry.size));
    }
    std.debug.assert(out.buffered().len == end);
    Sha256.hash(bytes[0..end], bytes[end..][0..Sha256.digest_length], .{});
    return bytes;
}

// No-follow applies to the final component of each open. Walk one component
// at a time, keeping at most two directory handles besides the borrowed root.
fn asset(io: std.Io, root: std.Io.Dir, name: []const u8, dest: ?[]u8) !usize {
    var subdir: ?std.Io.Dir = null;
    defer if (subdir) |dir| dir.close(io);
    var parts = std.mem.splitScalar(u8, name, '/');
    var part = parts.first();
    while (parts.next()) |next| {
        const parent = subdir orelse root;
        const stat = try parent.statFile(io, part, .{ .follow_symlinks = false });
        if (stat.kind != .directory) return error.InvalidAssetType;
        const child = try parent.openDir(io, part, .{ .follow_symlinks = false });
        if (subdir) |dir| dir.close(io);
        subdir = child;
        part = next;
    }
    const dir = subdir orelse root;
    const stat = try dir.statFile(io, part, .{ .follow_symlinks = false });
    if (stat.kind != .file) return error.InvalidAssetType;
    if (stat.size == 0 or stat.size > resources.max_asset) return error.InvalidAssetSize;
    if (dest) |buf| {
        if (stat.size != buf.len) return error.AssetChanged;
        const file = try dir.openFile(io, part, .{ .follow_symlinks = false });
        defer file.close(io);
        if (try file.readPositionalAll(io, buf, 0) != buf.len) return error.AssetChanged;
        const after = try file.stat(io);
        if (after.kind != .file or after.size != stat.size or after.inode != stat.inode or
            after.mtime.nanoseconds != stat.mtime.nanoseconds) return error.AssetChanged;
    }
    return @intCast(stat.size);
}

const t = std.testing;

test "pack order, kinds, lengths, binary data and digest match the wire format" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "a/b");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "a/b/x.png", .data = "\x00\xff\x04" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "Z.glb", .data = "model" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "ignored.json", .data = "unused" });

    const pack = try build(t.allocator, t.io, tmp.dir, &.{ "a/b/x.png", "Z.glb" });
    defer t.allocator.free(pack);
    const expected = "DPASSET1\x02\x00\x00\x00" ++
        "\x05\x00\x02\x00\x05\x00\x00\x00Z.glbmodel" ++
        "\x09\x00\x03\x00\x03\x00\x00\x00a/b/x.png\x00\xff\x04";
    try t.expectEqual(expected.len + Sha256.digest_length, pack.len);
    try t.expectEqualSlices(u8, expected, pack[0..expected.len]);
    var digest: [Sha256.digest_length]u8 = undefined;
    Sha256.hash(expected, &digest, .{});
    try t.expectEqualSlices(u8, &digest, pack[expected.len..]);

    var store = try resources.Store.initOwned(t.allocator, try build(t.allocator, t.io, tmp.dir, &.{ "Z.glb", "a/b/x.png" }));
    defer store.deinit();
    try t.expectEqualSlices(u8, pack, store.bytes);
    try t.expectEqualStrings("model", try store.get("Z.glb", .model));
    try t.expectEqualSlices(u8, "\x00\xff\x04", try store.get("a/b/x.png", .image));
    try t.expectError(error.AssetNotFound, store.lookup("ignored.json"));
}

test "invalid lists and portable name collisions fail before opening files" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try t.expectError(error.InvalidAssetCount, build(t.allocator, t.io, tmp.dir, &.{}));
    const too_many = try t.allocator.alloc([]const u8, resources.max_entries + 1);
    defer t.allocator.free(too_many);
    try t.expectError(error.InvalidAssetCount, build(t.allocator, t.io, tmp.dir, too_many));
    try t.expectError(error.InvalidAssetName, build(t.allocator, t.io, tmp.dir, &.{""}));
    try t.expectError(error.InvalidAssetName, build(t.allocator, t.io, tmp.dir, &.{"assets/../x.png"}));
    try t.expectError(error.DuplicateAsset, build(t.allocator, t.io, tmp.dir, &.{ "x.png", "x.png" }));
    try t.expectError(error.DuplicateAsset, build(t.allocator, t.io, tmp.dir, &.{ "A/x.png", "B.png", "a/X.png" }));
}

test "missing files, directories, empty and oversized files are rejected" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "assets");
    try t.expectError(error.FileNotFound, build(t.allocator, t.io, tmp.dir, &.{"assets/x.png"}));
    try t.expectError(error.InvalidAssetType, build(t.allocator, t.io, tmp.dir, &.{"assets"}));
    const file = try tmp.dir.createFile(t.io, "x.png", .{});
    defer file.close(t.io);
    try t.expectError(error.InvalidAssetSize, build(t.allocator, t.io, tmp.dir, &.{"x.png"}));
    try file.setLength(t.io, resources.max_asset + 1);
    try t.expectError(error.InvalidAssetSize, build(t.allocator, t.io, tmp.dir, &.{"x.png"}));
}

test "the pack size limit includes metadata and repeated file content" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const paths = [_][]const u8{ "a.bin", "b.bin", "c.bin", "d.bin" };
    {
        const file = try tmp.dir.createFile(t.io, paths[0], .{});
        defer file.close(t.io);
        try file.setLength(t.io, resources.max_bytes / paths.len);
    }
    for (paths[1..]) |name| {
        tmp.dir.hardLink(paths[0], tmp.dir, name, t.io, .{}) catch |err| switch (err) {
            error.OperationUnsupported, error.PermissionDenied, error.AccessDenied => return error.SkipZigTest,
            else => return err,
        };
    }
    try t.expectError(error.PackTooLarge, build(t.allocator, t.io, tmp.dir, &paths));
}

test "symlinks are rejected at the leaf and in intermediate directories" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "assets");
    try tmp.dir.writeFile(t.io, .{ .sub_path = "x.png", .data = "image" });
    tmp.dir.symLink(t.io, "x.png", "link.png", .{}) catch |err| switch (err) {
        error.PermissionDenied, error.AccessDenied => return error.SkipZigTest,
        else => return err,
    };
    try tmp.dir.symLink(t.io, "..", "assets/escape", .{ .is_directory = true });
    try t.expectError(error.InvalidAssetType, build(t.allocator, t.io, tmp.dir, &.{"link.png"}));
    try t.expectError(error.InvalidAssetType, build(t.allocator, t.io, tmp.dir, &.{"assets/escape/x.png"}));
}

fn testBuild(allocator: std.mem.Allocator, dir: std.Io.Dir) !void {
    const pack = try build(allocator, t.io, dir, &.{"x.png"});
    defer allocator.free(pack);
}

test "allocation failures release metadata and changed sizes abort copying" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{ .sub_path = "x.png", .data = "image" });
    try t.checkAllAllocationFailures(t.allocator, testBuild, .{tmp.dir});
    var buf: [4]u8 = undefined;
    try t.expectError(error.AssetChanged, asset(t.io, tmp.dir, "x.png", &buf));
}
