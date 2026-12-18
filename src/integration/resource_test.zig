const std = @import("std");
const t = std.testing;
const res = @import("resources.zig");
const Store = res.Store;
const Sha256 = std.crypto.hash.sha2.Sha256;

fn sign(bytes: []u8) void {
    const end = bytes.len - Sha256.digest_length;
    Sha256.hash(bytes[0..end], bytes[end..][0..32], .{});
}

fn fixture(allocator: std.mem.Allocator, names: []const []const u8) ![]u8 {
    var buf = std.Io.Writer.Allocating.init(allocator);
    defer buf.deinit();
    const w = &buf.writer;
    try w.writeAll(res.magic);
    try w.writeInt(u32, @intCast(names.len), .little);
    for (names) |name| {
        try w.writeInt(u16, @intCast(name.len), .little);
        try w.writeByte(@backingInt(res.kindOf(name)));
        try w.writeByte(0);
        try w.writeInt(u32, 4, .little);
        try w.writeAll(name);
        try w.writeAll("data");
    }
    try w.writeAll(&@as([32]u8, @splat(0)));
    const bytes = try buf.toOwnedSlice();
    sign(bytes);
    return bytes;
}

test "portable safe names and extension classification" {
    for ([_][]const u8{ "", "/file", "..", "file/", "dir//file", "./file", "dir/../x", "dir/./x", "a\\b", "c:/x", "a\x00z", "a.", ".hidden", &@as([256]u8, @splat('a')), &@as([513]u8, @splat('b')) }) |name|
        try t.expectError(error.InvalidAssetName, res.validateName(name));
    const names = [_][]const u8{ "one_v1.0/file.JSON", "d/raptor.glb", "x.png", "h.ogg", "A.ttf", "sh.spv", "unknown" };
    for (names, 1..) |name, kind| {
        try res.validateName(name);
        try t.expectEqual(kind, @as(usize, @backingInt(res.kindOf(name))));
    }
}

fn roundTrip(a: std.mem.Allocator, source: []const u8) !void {
    var store = try Store.initOwned(a, try a.dupe(u8, source));
    defer store.deinit();
    for (store.entries) |e| {
        const data = try store.get(e.name, e.kind);
        try t.expectEqualStrings("data", data);
        try t.expect(data.ptr == e.data.ptr and data.ptr == (try store.get(e.name, e.kind)).ptr);
    }
    try t.expectError(error.WrongAssetKind, store.get("b/c.glb", .audio));
    try t.expectError(error.AssetNotFound, store.lookup("a.png"));
    try t.expectError(error.InvalidAssetName, store.lookup("../z"));
}

test "single ownership and cached borrowed lookups survive allocation failure" {
    const source = try fixture(t.allocator, &.{ "A.png", "b/c.glb", "zz.json" });
    defer t.allocator.free(source);
    try t.checkAllAllocationFailures(t.allocator, roundTrip, .{source});
}

test "reject reordered, colliding and missing entries" {
    const a = t.allocator;
    try t.expectError(error.UnsortedAssets, Store.initOwned(a, try fixture(a, &.{ "z", "a" })));
    try t.expectError(error.DuplicateAsset, Store.initOwned(a, try fixture(a, &.{ "a", "a" })));
    try t.expectError(error.DuplicateAsset, Store.initOwned(a, try fixture(a, &.{ "A", "B", "a" })));
    try t.expectError(error.InvalidAssetCount, Store.initOwned(a, try fixture(a, &.{})));
    try t.expectError(error.InvalidAssetName, Store.initOwned(a, try fixture(a, &.{"../a"})));
}

test "check envelope and each field even with a fresh digest" {
    const a = t.allocator;
    const valid = try fixture(a, &.{"x.png"});
    defer a.free(valid);
    for (0..valid.len) |n| {
        if (Store.initOwned(a, try a.dupe(u8, valid[0..n]))) |s| {
            var store = s;
            defer store.deinit();
            return error.AcceptedTruncatedPack;
        } else |_| {}
    }
    const bad = try a.dupe(u8, valid);
    bad[20] ^= 1;
    try t.expectError(error.CorruptPack, Store.initOwned(a, bad));
    const Change = struct { usize, u8, anyerror };
    for ([_]Change{
        .{ 0, 0, error.UnknownPackVersion },
        .{ 8, 2, error.InvalidAssetCount },
        .{ 12, 255, error.EndOfStream },
        .{ 14, 255, error.InvalidAssetType },
        .{ 15, 1, error.UnsupportedAssetFlags },
        .{ 16, 0, error.InvalidAssetSize },
        .{ 16, 3, error.TrailingPackData },
        .{ 16, 5, error.EndOfStream },
        .{ 19, 128, error.InvalidAssetSize },
    }) |change| {
        const bytes = try a.dupe(u8, valid);
        bytes[change[0]] = change[1];
        sign(bytes);
        try t.expectError(change[2], Store.initOwned(a, bytes));
    }
}

test "count preflight accepts a ten-byte entry and rejects one byte less" {
    const a = t.allocator;
    const body = "DPASSET1\x01\x00\x00\x00\x01\x00\x07\x00\x01\x00\x00\x00xy";
    for (0..2) |cut| {
        const bytes = try a.alloc(u8, body.len - cut + Sha256.digest_length);
        @memcpy(bytes[0 .. body.len - cut], body[0 .. body.len - cut]);
        sign(bytes);
        if (cut == 0) {
            var store = try Store.initOwned(a, bytes);
            defer store.deinit();
            try t.expectEqualStrings("y", try store.get("x", .binary));
        } else try t.expectError(error.InvalidAssetCount, Store.initOwned(a, bytes));
    }
}
