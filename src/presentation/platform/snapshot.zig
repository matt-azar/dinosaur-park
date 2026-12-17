//! One offscreen frame in the same top-left RGBA order as SDL readback.
//! Use PNG's Sub filter, deterministic zlib and no metadata or timestamps.
const std = @import("std");
const flate = std.compress.flate;
const Writer = std.Io.Writer;

fn chunk(w: *Writer, tag: *const [4]u8, bytes: []const u8) !void {
    try w.writeInt(u32, @intCast(bytes.len), .big);
    try w.writeAll(tag);
    try w.writeAll(bytes);
    var crc = std.hash.Crc32.init();
    crc.update(tag);
    crc.update(bytes);
    try w.writeInt(u32, crc.final(), .big);
}

pub fn encode(a: std.mem.Allocator, width: u32, height: u32, pixels: []const u8) ![]u8 {
    if (width == 0 or height == 0 or width > 4096 or height > 4096 or
        pixels.len != width * height * 4) return error.InvalidFrameSize;
    var out = Writer.Allocating.init(a);
    defer out.deinit();
    try out.writer.writeAll("\x89PNG\r\n\x1a\n");
    var ihdr = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 8, 6, 0, 0, 0 };
    std.mem.writeInt(u32, ihdr[0..4], width, .big);
    std.mem.writeInt(u32, ihdr[4..8], height, .big);
    try chunk(&out.writer, "IHDR", &ihdr);

    const window = try a.alloc(u8, flate.max_window_len);
    defer a.free(window);
    var z = try Writer.Allocating.initCapacity(a, 64 * 1024);
    defer z.deinit();
    var stream = try flate.Compress.init(&z.writer, window, .zlib, .level_3);
    const stride = width * 4;
    const row = try a.alloc(u8, stride + 1);
    defer a.free(row);
    row[0] = 1;
    for (0..height) |y| {
        const src = pixels[y * stride ..][0..stride];
        @memcpy(row[1..5], src[0..4]);
        for (row[5..], src[4..], src[0 .. stride - 4]) |*v, x, left| v.* = x -% left;
        try stream.writer.writeAll(row);
    }
    try stream.finish();
    try chunk(&out.writer, "IDAT", z.written());
    try chunk(&out.writer, "IEND", "");
    return out.toOwnedSlice();
}

test "a written frame round-trips corners and alpha, including a scanline across a block boundary" {
    const a = std.testing.allocator;
    const width = 543;
    const height = 147;
    const pixels = try a.alloc(u8, width * height * 4);
    defer a.free(pixels);
    for (pixels, 0..) |*v, i| v.* = @truncate(i * i + 17 * i);
    const bytes = try encode(a, width, height, pixels);
    defer a.free(bytes);
    var decoded = try @import("../../core/assets/png.zig").decode(a, bytes);
    defer decoded.deinit(a);
    try std.testing.expectEqual(width, decoded.width);
    try std.testing.expectEqual(height, decoded.height);
    try std.testing.expectEqualSlices(u8, pixels, decoded.pixels);
    try std.testing.expectError(error.InvalidFrameSize, encode(a, width, height, pixels[1..]));
}
