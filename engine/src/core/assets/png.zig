//! Non-interlaced park textures. Leave colors and data channels in the
//! authored space so the material decides how to interpret them.
const std = @import("std");
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;
const signature = "\x89PNG\r\n\x1a\n";

pub const Image = struct {
    width: u32,
    height: u32,
    /// Owned RGBA8, top row first.
    pixels: []u8,

    pub fn deinit(self: *Image, a: Allocator) void {
        a.free(self.pixels);
        self.* = undefined;
    }
};

// Allow the tall tree atlas while bounding a decoded texture at 64 MiB.
fn pixelCount(width: u32, height: u32) !u32 {
    if (width == 0 or height == 0 or width > 8192 or height > 8192 or width * height > 4096 * 4096)
        return error.InvalidTextureSize;
    return width * height;
}

const Chunk = struct {
    name: []const u8,
    data: []const u8,

    fn next(bytes: *[]const u8) !Chunk {
        const src = bytes.*;
        if (src.len < 12) return error.TruncatedPng;
        const len = std.mem.readInt(u32, src[0..4], .big);
        if (len > src.len - 12) return error.TruncatedPng;
        const name = src[4..8];
        for (name) |letter| if (!std.ascii.isAlphabetic(letter)) return error.InvalidPngChunk;
        if (std.ascii.isLower(name[2])) return error.InvalidPngChunk;
        const crc = std.mem.readInt(u32, src[8 + len ..][0..4], .big);
        if (std.hash.Crc32.hash(src[4 .. 8 + len]) != crc) return error.PngCrcMismatch;
        bytes.* = src[12 + len ..];
        return .{ .name = name, .data = src[8 .. 8 + len] };
    }
};

const Color = enum(u8) { gray = 0, rgb = 2, indexed = 3, gray_alpha = 4, rgba = 6 };

const Header = struct {
    width: u32,
    height: u32,
    depth: u8,
    color: Color,
    palette: []const u8 = &.{},
    transparency: []const u8 = &.{},

    fn parse(bytes: []const u8, compressed: *std.ArrayList(u8)) !Header {
        var rest = bytes;
        const first = try Chunk.next(&rest);
        if (!std.mem.eql(u8, first.name, "IHDR") or first.data.len != 13) return error.InvalidPngHeader;
        const data = first.data;
        var h: Header = .{
            .width = std.mem.readInt(u32, data[0..4], .big),
            .height = std.mem.readInt(u32, data[4..8], .big),
            .depth = data[8],
            .color = std.enums.fromInt(Color, data[9]) orelse return error.InvalidPngHeader,
        };
        _ = try pixelCount(h.width, h.height);
        if (data[10] != 0 or data[11] != 0 or data[12] != 0) return error.UnsupportedPngFormat;
        switch (h.depth) {
            1, 2, 4 => if (h.color != .gray and h.color != .indexed) return error.InvalidPngHeader,
            8 => {},
            16 => if (h.color == .indexed) return error.InvalidPngHeader,
            else => return error.InvalidPngHeader,
        }

        var phase: enum { before, during, after } = .before;
        while (true) {
            const chunk = try Chunk.next(&rest);
            const payload = chunk.data;
            if (std.mem.eql(u8, chunk.name, "IDAT")) {
                if (phase == .after or (h.color == .indexed and h.palette.len == 0)) return error.InvalidPngChunk;
                phase = .during;
                compressed.appendSliceAssumeCapacity(payload);
                continue;
            }
            if (phase == .during) phase = .after;
            if (std.mem.eql(u8, chunk.name, "IEND")) {
                if (payload.len != 0 or rest.len != 0 or compressed.items.len == 0) return error.InvalidPngChunk;
                return h;
            } else if (std.mem.eql(u8, chunk.name, "PLTE")) {
                if (phase != .before or h.palette.len != 0 or h.transparency.len != 0 or
                    h.color == .gray or h.color == .gray_alpha or
                    payload.len == 0 or payload.len > 768 or payload.len % 3 != 0) return error.InvalidPngPalette;
                if (h.color == .indexed and payload.len / 3 > @as(usize, 1) << @intCast(h.depth))
                    return error.InvalidPngPalette;
                h.palette = payload;
            } else if (std.mem.eql(u8, chunk.name, "tRNS")) {
                if (phase != .before or h.transparency.len != 0 or payload.len == 0) return error.InvalidPngTransparency;
                switch (h.color) {
                    .indexed => if (payload.len > h.palette.len / 3) return error.InvalidPngTransparency,
                    .gray, .rgb => {
                        if (payload.len != h.channels() * 2) return error.InvalidPngTransparency;
                        for (0..h.channels()) |i| {
                            const sample = std.mem.readInt(u16, payload[2 * i ..][0..2], .big);
                            if (sample >= @as(u32, 1) << @intCast(h.depth)) return error.InvalidPngTransparency;
                        }
                    },
                    else => return error.InvalidPngTransparency,
                }
                h.transparency = payload;
            } else if (std.ascii.isUpper(chunk.name[0])) return error.UnsupportedPngChunk;
        }
    }

    fn channels(h: Header) usize {
        return switch (h.color) {
            .gray, .indexed => 1,
            .gray_alpha => 2,
            .rgb => 3,
            .rgba => 4,
        };
    }

    fn expand(h: Header, row: []const u8, out: []u8) !void {
        if (h.depth == 8 and h.color == .rgba) {
            @memcpy(out, row);
            return;
        }
        if (h.depth == 8 and h.color == .rgb and h.transparency.len == 0) {
            for (0..h.width) |x| {
                out[x * 4 ..][0..4].* = .{ row[x * 3], row[x * 3 + 1], row[x * 3 + 2], 255 };
            }
            return;
        }
        const channels_per_pixel = h.channels();
        const sample_bytes: usize = if (h.depth == 16) 2 else 1;
        for (0..h.width) |x| {
            const dst = out[4 * x ..][0..4];
            if (h.depth < 8 or h.color == .indexed) {
                const mask: u8 = @intCast((@as(u16, 1) << @intCast(h.depth)) - 1);
                const bit = x * h.depth;
                const value = (row[bit / 8] >> @intCast(8 - h.depth - bit % 8)) & mask;
                if (h.color == .indexed) {
                    const offset = @as(usize, value) * 3;
                    if (offset >= h.palette.len) return error.InvalidPngPalette;
                    @memcpy(dst[0..3], h.palette[offset..][0..3]);
                    dst[3] = if (value < h.transparency.len) h.transparency[value] else 255;
                } else {
                    const gray = value * (255 / mask);
                    dst.* = .{ gray, gray, gray, if (h.transparency.len != 0 and value == h.transparency[1]) 0 else 255 };
                }
                continue;
            }
            const src = row[x * channels_per_pixel * sample_bytes ..];
            switch (h.color) {
                .gray => dst.* = .{ src[0], src[0], src[0], 255 },
                .gray_alpha => dst.* = .{ src[0], src[0], src[0], src[sample_bytes] },
                .rgb => dst.* = .{ src[0], src[sample_bytes], src[2 * sample_bytes], 255 },
                .rgba => dst.* = .{ src[0], src[sample_bytes], src[2 * sample_bytes], src[3 * sample_bytes] },
                .indexed => unreachable,
            }
            // Compare the full sample before reducing a 16-bit color key.
            if (h.transparency.len != 0) {
                for (0..channels_per_pixel) |i| {
                    const value = if (sample_bytes == 1) src[i] else std.mem.readInt(u16, src[2 * i ..][0..2], .big);
                    if (value != std.mem.readInt(u16, h.transparency[2 * i ..][0..2], .big)) break;
                } else dst[3] = 0;
            }
        }
    }
};

fn paeth(left: u8, up: u8, corner: u8) u8 {
    // The predictor is left + up - corner. Comparing it with the midpoints
    // between each neighbor and the corner gives these two thresholds.
    // Ties go to the neighbor.
    const low = @min(left, up);
    const high = @max(left, up);
    const threshold = @as(i16, corner) * 3 - left - up;
    return if (threshold <= low) high else if (threshold >= high) low else corner;
}

fn unfilter(filter: u8, row: []u8, prior: []const u8, stride: usize) !void {
    switch (filter) {
        0 => {},
        inline 1...4 => |kind| {
            for (row, prior, 0..) |*value, up, i| {
                const left = if (i >= stride) row[i - stride] else 0;
                const corner = if (i >= stride) prior[i - stride] else 0;
                value.* +%= switch (kind) {
                    1 => left,
                    2 => up,
                    3 => @as(u8, @intCast((@as(u16, left) + up) / 2)),
                    4 => paeth(left, up, corner),
                    else => unreachable,
                };
            }
        },
        else => return error.InvalidPngFilter,
    }
}

pub fn decode(a: Allocator, bytes: []const u8) !Image {
    if (bytes.len > 128 * 1024 * 1024 or !std.mem.startsWith(u8, bytes, signature)) return error.InvalidPng;
    var compressed = try std.ArrayList(u8).initCapacity(a, bytes.len);
    defer compressed.deinit(a);
    const h = try Header.parse(bytes[signature.len..], &compressed);
    const stream = compressed.items;
    // Zig reads the zlib method/window and footer. Check FCHECK, reject
    // preset dictionaries and validate the recorded Adler-32 ourselves.
    if (stream.len < 8 or std.mem.readInt(u16, stream[0..2], .big) % 31 != 0 or stream[1] & 0x20 != 0)
        return error.InvalidPngStream;
    var input = std.Io.Reader.fixed(stream);
    var window: [flate.max_window_len]u8 = undefined;
    var zlib = flate.Decompress.init(&input, .zlib, &window);
    var adler: std.hash.Adler32 = .{};
    const bits = h.channels() * h.depth;
    const row_size = 1 + (h.width * bits + 7) / 8;
    const rows = try a.alloc(u8, 2 * row_size);
    defer a.free(rows);
    var prior = rows[0..row_size];
    var row = rows[row_size..];
    @memset(prior, 0);
    const pixels = try a.alloc(u8, h.width * h.height * 4);
    errdefer a.free(pixels);
    for (0..h.height) |y| {
        zlib.reader.readSliceAll(row) catch return error.InvalidPngStream;
        adler.update(row);
        try unfilter(row[0], row[1..], prior[1..], (bits + 7) / 8);
        try h.expand(row[1..], pixels[y * h.width * 4 ..][0 .. h.width * 4]);
        std.mem.swap([]u8, &prior, &row);
    }
    // Force the footer through the reader and reject extra scanlines.
    var extra: [1]u8 = undefined;
    if ((zlib.reader.readSliceShort(&extra) catch return error.InvalidPngStream) != 0 or input.bufferedLen() != 0 or
        zlib.container_metadata.zlib.adler != adler.adler) return error.InvalidPngStream;
    return .{ .width = h.width, .height = h.height, .pixels = pixels };
}

/// Independent, never enlarged. Average channels separately because alpha
/// can be a material mask. Integer overlap weights include fractional texels.
pub fn resize(a: Allocator, src: Image, limit: u32) !Image {
    const area = try pixelCount(src.width, src.height);
    if (limit == 0 or src.pixels.len != area * 4) return error.InvalidTextureSize;
    const longest = @max(src.width, src.height);
    if (longest <= limit) return .{ .width = src.width, .height = src.height, .pixels = try a.dupe(u8, src.pixels) };
    const width = @max(1, (src.width * limit + longest / 2) / longest);
    const height = @max(1, (src.height * limit + longest / 2) / longest);
    const pixels = try a.alloc(u8, width * height * 4);
    for (0..height) |y| {
        const top = y * src.height;
        const bottom = top + src.height;
        for (0..width) |x| {
            const left = x * src.width;
            const right = left + src.width;
            var sum: [4]u32 = @splat(0);
            for (top / height..(bottom + height - 1) / height) |sy| {
                const dy = @min(bottom, (sy + 1) * height) - @max(top, sy * height);
                for (left / width..(right + width - 1) / width) |sx| {
                    const dx = @min(right, (sx + 1) * width) - @max(left, sx * width);
                    const weight: u32 = @intCast(dx * dy);
                    const p = src.pixels[(sy * src.width + sx) * 4 ..][0..4];
                    inline for (0..4) |i| sum[i] += p[i] * weight;
                }
            }
            inline for (0..4) |i| pixels[(y * width + x) * 4 + i] = @intCast((sum[i] + area / 2) / area);
        }
    }
    return .{ .width = width, .height = height, .pixels = pixels };
}

const t = std.testing;

// Small fixtures use independently deflated rows. Recompute the PNG CRC to
// exercise errors inside a well-framed chunk.
const Fixture = struct {
    fn chunk(name: *const [4]u8, data: anytype) [12 + data.len]u8 {
        var bytes: [12 + data.len]u8 = undefined;
        std.mem.writeInt(u32, bytes[0..4], data.len, .big);
        @memcpy(bytes[4..8], name);
        @memcpy(bytes[8..][0..data.len], data);
        std.mem.writeInt(u32, bytes[8 + data.len ..][0..4], std.hash.Crc32.hash(bytes[4 .. 8 + data.len]), .big);
        return bytes;
    }

    fn header(width: u32, height: u32, depth: u8, color: Color) [33]u8 {
        var data: [13]u8 = @splat(0);
        std.mem.writeInt(u32, data[0..4], width, .big);
        std.mem.writeInt(u32, data[4..8], height, .big);
        data[8] = depth;
        data[9] = @backingInt(color);
        return signature.* ++ chunk("IHDR", &data);
    }

    const end = chunk("IEND", "");
    const values = chunk("IDAT", "\x78\x9c\x63\x90\x06\x00\x00\x1d\x00\x1c"); // filter 0, 0b00011011
    const gray = header(4, 1, 2, .gray) ++ values ++ end;
};

test "PNG reverses all five filters in order across IDAT boundaries" {
    const file = Fixture.header(2, 5, 8, .rgb) ++ Fixture.chunk("tRNS", "\x00\x2b\x00\xff\x00\xfd") ++
        Fixture.chunk("IDAT", "\x78") ++ Fixture.chunk("IDAT", "\x9c\x63\xf8\xc3\xe0\x2b\xf1\xe2\x36\x63\x40\xf4\x9d\x73\x27\xf6\x33\x55\xd6\xca\x09" ++
        "\x09\x2e\x63\xce\x4f\x6b\x5e\x55\x73\x97\xe5\x1f\x17\x2b\x23\x03\x33\x00\x08\xa0\x0d\x54") ++ Fixture.end;
    var image = try decode(t.allocator, &file);
    defer image.deinit(t.allocator);
    try t.expectEqualSlices(u8, &.{
        252, 0,   77,  255, 24, 232, 219, 255,
        80,  91,  220, 255, 30, 35,  155, 255,
        201, 216, 250, 255, 48, 52,  65,  255,
        211, 210, 0,   255, 43, 255, 253, 0,
        209, 220, 5,   255, 44, 255, 0,   255,
    }, image.pixels);
    var scaled = try resize(t.allocator, image, 2);
    defer scaled.deinit(t.allocator);
    try t.expectEqual(1, scaled.width);
    try t.expectEqual(2, scaled.height);
    try t.expectEqualSlices(u8, &.{ 102, 98, 166, 255, 126, 215, 83, 204 }, scaled.pixels);
}

test "PNG expands packed gray and palette values with partial transparency and row padding" {
    var gray = try decode(t.allocator, &Fixture.gray);
    defer gray.deinit(t.allocator);
    try t.expectEqualSlices(u8, &.{ 0, 0, 0, 255, 85, 85, 85, 255, 170, 170, 170, 255, 255, 255, 255, 255 }, gray.pixels);
    const palette = Fixture.chunk("PLTE", "abcABC123") ++ Fixture.chunk("tRNS", "\x00\x80");
    const file = Fixture.header(3, 1, 2, .indexed) ++ palette ++ Fixture.values ++ Fixture.end;
    var image = try decode(t.allocator, &file);
    defer image.deinit(t.allocator);
    try t.expectEqualSlices(u8, "abc\x00ABC\x80123\xff", image.pixels);
    const bad_index = Fixture.header(4, 1, 2, .indexed) ++ palette ++ Fixture.values ++ Fixture.end;
    try t.expectError(error.InvalidPngPalette, decode(t.allocator, &bad_index));
}

test "PNG keeps alpha masks and compares 16-bit color keys before reducing depth" {
    const keyed = Fixture.header(2, 1, 16, .gray) ++ Fixture.chunk("tRNS", "\x20\x99") ++
        Fixture.chunk("IDAT", "\x78\x9c\x63\x50\x98\xa9\x30\x03\x00\x03\x28\x01\x72") ++ Fixture.end;
    var gray = try decode(t.allocator, &keyed);
    defer gray.deinit(t.allocator);
    try t.expectEqualSlices(u8, &.{ 32, 32, 32, 0, 32, 32, 32, 255 }, gray.pixels);
    const data = Fixture.chunk("IDAT", "\x78\x9c\x63\x50\x70\x74\x68\x00\x00\x02\x48\x01\x22");
    const mask = Fixture.header(2, 1, 8, .gray_alpha) ++ data ++ Fixture.end;
    var ga = try decode(t.allocator, &mask);
    defer ga.deinit(t.allocator);
    try t.expectEqualSlices(u8, &.{ 32, 32, 32, 65, 64, 64, 64, 128 }, ga.pixels);
    const color = Fixture.header(1, 1, 8, .rgba) ++ data ++ Fixture.end;
    var rgba = try decode(t.allocator, &color);
    defer rgba.deinit(t.allocator);
    try t.expectEqualSlices(u8, &.{ 32, 65, 64, 128 }, rgba.pixels);
}

test "PNG refuses incomplete files, malformed chunks and corrupt or oversized scanlines" {
    for (0..Fixture.gray.len) |n| {
        if (decode(t.allocator, Fixture.gray[0..n])) |image| {
            t.allocator.free(image.pixels);
            return error.AcceptedTruncatedPng;
        } else |_| {}
    }
    var broken = Fixture.gray;
    broken[43] ^= 1;
    try t.expectError(error.PngCrcMismatch, decode(t.allocator, &broken));
    const header = Fixture.header(1, 1, 8, .gray);
    const extra = header ++ Fixture.values ++ Fixture.chunk("tEXt", "a\x00b") ++ Fixture.values ++ Fixture.end;
    try t.expectError(error.InvalidPngChunk, decode(t.allocator, &extra));
    const oversized = Fixture.header(8192, 8192, 8, .gray) ++ Fixture.values ++ Fixture.end;
    try t.expectError(error.InvalidTextureSize, decode(t.allocator, &oversized));
    const filter = header ++ Fixture.chunk("IDAT", "\x78\x9c\x63\x65\x00\x00\x00\x0c\x00\x06") ++ Fixture.end;
    try t.expectError(error.InvalidPngFilter, decode(t.allocator, &filter));
    const adler = header ++ Fixture.chunk("IDAT", "\x78\x9c\x63\x90\x06\x00\x00\x1d\x00\x1d") ++ Fixture.end;
    try t.expectError(error.InvalidPngStream, decode(t.allocator, &adler));
    const long = header ++ Fixture.chunk("IDAT", "\x78\x9c\x63\x50\x70\x74\x68\x00\x00\x02\x48\x01\x22") ++ Fixture.end;
    try t.expectError(error.InvalidPngStream, decode(t.allocator, &long));
}

fn checkOwnership(a: Allocator) !void {
    var image = try decode(a, &Fixture.gray);
    defer image.deinit(a);
    var copy = try resize(a, image, 8);
    defer copy.deinit(a);
    try t.expect(copy.pixels.ptr != image.pixels.ptr);
    try t.expectEqualSlices(u8, image.pixels, copy.pixels);
    var small = try resize(a, image, 3);
    defer small.deinit(a);
    try t.expectEqual(3, small.width);
    try t.expectEqual(1, small.height);
    try t.expectEqualSlices(u8, &.{ 21, 21, 21, 255, 128, 128, 128, 255, 234, 234, 234, 255 }, small.pixels);
    try t.expectError(error.InvalidTextureSize, resize(a, image, 0));
}

test "PNG resize owns its output and integrates fractional edge texels without leaks" {
    try t.checkAllAllocationFailures(t.allocator, checkOwnership, .{});
}
