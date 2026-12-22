//! Checksums and pictures from the optimized object linked into a Debug
//! Godot host (src/host_codec.zig). Every other build does its own.
const std = @import("std");
const png = @import("../core/assets/png.zig");
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const linked = @import("builtin").optimize == .debug and @hasDecl(@import("root"), "quick_codec");

pub const Picture = extern struct { width: u32, height: u32, pixels: [*]u8 };
extern fn dinopark_codec_sha256(bytes: [*]const u8, len: usize, out: *[32]u8) void;
extern fn dinopark_codec_picture(bytes: [*]const u8, len: usize, limit: u32, out: *Picture) c_int;
extern fn dinopark_codec_free(p: *const Picture) void;

pub fn sha256(bytes: []const u8, out: *[32]u8) void {
    if (linked) dinopark_codec_sha256(bytes.ptr, bytes.len, out) else Sha256.hash(bytes, out, .{});
}

/// A decoded picture, shrunk to fit `limit` if it is larger.
pub fn picture(a: std.mem.Allocator, bytes: []const u8, limit: u32) !png.Image {
    if (linked) {
        var p: Picture = undefined;
        if (dinopark_codec_picture(bytes.ptr, bytes.len, limit, &p) == 0) {
            defer dinopark_codec_free(&p);
            return .{ .width = p.width, .height = p.height, .pixels = try a.dupe(u8, p.pixels[0 .. 4 * @as(usize, p.width) * p.height]) };
        }
        // Decode it again below for the exact error.
    }
    var raw = try png.decode(a, bytes);
    if (@max(raw.width, raw.height) <= limit) return raw;
    defer raw.deinit(a);
    return png.resize(a, raw, limit);
}
