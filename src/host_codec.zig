//! The bulk byte work of opening a park (checksums, PNG textures), built
//! optimized and linked into the Debug Godot host. That host builds in
//! seconds but took over a minute to unpack the models by itself
//! (docs/build-speed.md). `integration/quick_codec.zig` calls it.
const std = @import("std");
const png = @import("core/assets/png.zig");
const Picture = @import("integration/quick_codec.zig").Picture;

export fn dinopark_codec_sha256(bytes: [*]const u8, len: usize, out: *[32]u8) void {
    std.crypto.hash.sha2.Sha256.hash(bytes[0..len], out, .{});
}

/// Zero when `out` holds the picture, no wider or taller than `limit`.
export fn dinopark_codec_picture(bytes: [*]const u8, len: usize, limit: u32, out: *Picture) c_int {
    out.* = picture(bytes[0..len], limit) catch return 1;
    return 0;
}

fn picture(bytes: []const u8, limit: u32) !Picture {
    const a = std.heap.c_allocator;
    var raw = try png.decode(a, bytes);
    if (@max(raw.width, raw.height) > limit) {
        const small = png.resize(a, raw, limit);
        raw.deinit(a);
        raw = try small;
    }
    return .{ .width = raw.width, .height = raw.height, .pixels = raw.pixels.ptr };
}

export fn dinopark_codec_free(p: *const Picture) void {
    std.heap.c_allocator.free(p.pixels[0 .. 4 * @as(usize, p.width) * p.height]);
}
