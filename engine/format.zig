//! A captured park is an input to the simulation, with a few sections of
//! reference data used only by verify. Numbers are little endian throughout.
const std = @import("std");
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const max_bytes = 128 * 1024 * 1024;
const magic = "DPARK001";

pub const Capture = struct {
    seed: u64,
    tick: u64,
    graph_version: u64,
    map: []const u8,
    routes: []const u8,
    guests: []const u8,

    /// Every section borrows the file buffer. Check the envelope before any
    /// section can allocate simulation state. SHA-256 checks transport only.
    pub fn parse(bytes: []const u8) !Capture {
        if (bytes.len < 64 or bytes.len > max_bytes) return error.InvalidParkLength;
        if (!std.mem.eql(u8, bytes[0..8], magic)) return error.UnknownParkVersion;
        const end = bytes.len - Sha256.digest_length;
        var actual: [Sha256.digest_length]u8 = undefined;
        Sha256.hash(bytes[0..end], &actual, .{});
        if (!std.mem.eql(u8, &actual, bytes[end..])) return error.CorruptPark;
        var in = std.Io.Reader.fixed(bytes[8..end]);
        const seed = try in.takeInt(u64, .little);
        const tick = try in.takeInt(u64, .little);
        const graph_version = try in.takeInt(u64, .little);
        if (tick > std.math.maxInt(i64) or graph_version > (1 << 53)) return error.InvalidParkCounters;
        const map = try section(&in, "MAP1");
        const routes = try section(&in, "RTE1");
        const guests = try section(&in, "GST1");
        if (in.bufferedLen() != 0) return error.TrailingParkData;
        return .{ .seed = seed, .tick = tick, .graph_version = graph_version, .map = map, .routes = routes, .guests = guests };
    }

    fn section(in: *std.Io.Reader, tag: *const [4]u8) ![]const u8 {
        if (!std.mem.eql(u8, try in.take(4), tag)) return error.WrongParkSection;
        const size = try in.takeInt(u32, .little);
        if (size == 0 or size > in.bufferedLen()) return error.InvalidSectionSize;
        return in.take(size);
    }
};

test "sections are ordered, bounded and covered by the digest" {
    const t = std.testing;
    const body = magic ++ @as([24]u8, @splat(0)) ++ "MAP1\x01\x00\x00\x00mRTE1\x01\x00\x00\x00rGST1\x01\x00\x00\x00g";
    var bytes: [body.len + 32]u8 = undefined;
    @memcpy(bytes[0..body.len], body);
    const end = body.len;
    Sha256.hash(bytes[0..end], bytes[end..], .{});
    const capture = try Capture.parse(&bytes);
    try t.expectEqualStrings("m", capture.map);
    try t.expectEqualStrings("r", capture.routes);
    try t.expectEqualStrings("g", capture.guests);
    for (0..bytes.len) |i| {
        if (Capture.parse(bytes[0..i])) |_| return error.TruncatedAccepted else |_| {}
    }
    bytes[36] = 255;
    try t.expectError(error.CorruptPark, Capture.parse(&bytes));
    Sha256.hash(bytes[0..end], bytes[end..], .{});
    try t.expectError(error.InvalidSectionSize, Capture.parse(&bytes));
    bytes[32] = 'X';
    Sha256.hash(bytes[0..end], bytes[end..], .{});
    try t.expectError(error.WrongParkSection, Capture.parse(&bytes));
}
