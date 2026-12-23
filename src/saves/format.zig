//! A captured park is an input to the simulation, with a few sections of
//! reference data used only by verify. Numbers are little endian throughout.
const std = @import("std");
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const max_bytes = 128 * 1024 * 1024;
const Clock = @import("../integration/clock.zig").Clock;
const magic = "DPARK001";
pub const park_magic = "DPARK002";
pub const save_magic = "DPSAVE01";
pub const island_magic = "DPSAVE02";
pub const session_magic = "DPSAVE03";
pub const Kind = enum { legacy, capture, save };

// Wire order after CAT1. The earlier, mandatory SCN1 holds scenery.
pub const optional_tags = .{
    .buildings = "BLD1",
    .finance = "FIN1",
    .visits = "VIS1",
    .operations = "OPS1",
    .research = "RSR1",
    .progress = "PRG1",
    .gates = "GAT1",
    .park_log = "LOG1",
    .scenario = "SCN1",
    .survival = "SVL1",
    .story = "STY1",
    .owner = "OWN1",
    .advisers = "ADV1",
    .climate = "CLM1",
    .lakes = "LAK1",
};
pub const optional_fields = std.meta.fieldNames(@TypeOf(optional_tags));

pub const Capture = struct {
    kind: Kind,
    seed: u64,
    tick: u64,
    graph_version: u64,
    map: []const u8,
    routes: []const u8,
    guests: []const u8,
    scenery: []const u8 = &.{},
    entities: []const u8 = &.{},
    dinos: []const u8 = &.{},
    catalog: []const u8 = &.{},
    commands: []const u8 = &.{},
    buildings: []const u8 = &.{},
    finance: []const u8 = &.{},
    visits: []const u8 = &.{},
    operations: []const u8 = &.{},
    research: []const u8 = &.{},
    progress: []const u8 = &.{},
    gates: []const u8 = &.{},
    park_log: []const u8 = &.{},
    scenario: []const u8 = &.{},
    survival: []const u8 = &.{},
    story: []const u8 = &.{},
    owner: []const u8 = &.{},
    advisers: []const u8 = &.{},
    /// How dry or lush the island's ground was made (generation/climate.zig).
    climate: []const u8 = &.{},
    /// What animals drank from the lakes and dropped into them (world/lakes.zig).
    lakes: []const u8 = &.{},
    time: Clock,

    /// Every section borrows the file buffer. Check the envelope before any
    /// section can allocate simulation state. SHA-256 checks transport only.
    pub fn parse(bytes: []const u8) !Capture {
        if (bytes.len < 64 or bytes.len > max_bytes) return error.InvalidParkLength;
        const session = std.mem.eql(u8, bytes[0..8], session_magic);
        const island = std.mem.eql(u8, bytes[0..8], island_magic);
        const kind: Kind = if (std.mem.eql(u8, bytes[0..8], magic))
            .legacy
        else if (std.mem.eql(u8, bytes[0..8], park_magic))
            .capture
        else if (session or island or std.mem.eql(u8, bytes[0..8], save_magic))
            .save
        else
            return error.UnknownParkVersion;
        const end = bytes.len - Sha256.digest_length;
        var actual: [Sha256.digest_length]u8 = undefined;
        Sha256.hash(bytes[0..end], &actual, .{});
        if (!std.mem.eql(u8, &actual, bytes[end..])) return error.CorruptPark;
        var in = std.Io.Reader.fixed(bytes[8..end]);
        const seed = try in.takeInt(u64, .little);
        const tick = try in.takeInt(u64, .little);
        const graph_version = try in.takeInt(u64, .little);
        if (tick > std.math.maxInt(i64) or graph_version > (1 << 53)) return error.InvalidParkCounters;
        var result: Capture = .{
            .kind = kind,
            .seed = seed,
            .tick = tick,
            .graph_version = graph_version,
            .time = .{ .tick = tick },
            .map = try section(&in, "MAP1"),
            .routes = &.{},
            .guests = undefined,
        };
        if (kind == .save) {
            const clock = try section(&in, "CLK1");
            if (clock.len != 6 or clock[5] > 1) return error.InvalidSavedClock;
            result.time.phase = std.mem.readInt(u32, clock[0..4], .little);
            result.time.speed = clock[4];
            result.time.paused = clock[5] != 0;
            try result.time.validate();
        } else {
            result.routes = try section(&in, "RTE1");
        }
        if (kind != .legacy) {
            result.scenery = try section(&in, "SCN1");
            result.entities = try section(&in, "ENT1");
        }
        result.guests = try section(&in, "GST1");
        if (kind != .legacy) result.dinos = try section(&in, "DIN1");
        if (session) result.commands = try section(&in, "CMD1");
        if (island or (session and in.bufferedLen() != 0)) {
            result.catalog = try section(&in, "CAT1");
            if (result.catalog.len > @import("../integration/catalog.zig").max_bytes) return error.InvalidCatalogSize;
            inline for (optional_fields) |field| {
                @field(result, field) = try optional(&in, @field(optional_tags, field));
            }
        }
        if (in.bufferedLen() != 0) return error.TrailingParkData;
        return result;
    }

    fn optional(in: *std.Io.Reader, tag: *const [4]u8) ![]const u8 {
        if (in.bufferedLen() < 4 or !std.mem.eql(u8, try in.peek(4), tag)) return &.{};
        return section(in, tag);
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
