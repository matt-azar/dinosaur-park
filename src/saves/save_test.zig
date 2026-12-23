const std = @import("std");
const format = @import("format.zig");
const save = @import("save.zig");
const Clock = @import("../integration/clock.zig").Clock;
const t = std.testing;

const Table = struct {
    bytes: []const u8,
    pub fn writeState(self: Table, writer: *std.Io.Writer) !void {
        try writer.writeAll(self.bytes);
    }
};
const start = format.Capture{
    .kind = .capture,
    .seed = 0xfedcba9876543210,
    .tick = 239,
    .time = .{ .tick = 239 },
    .graph_version = 1234,
    .map = "map",
    .routes = "queries",
    .entities = "old IDs",
    .guests = "old guests",
    .dinos = "old animals",
    .scenery = "trees",
};

fn checkpoint(input: format.Capture, time: Clock) ![]u8 {
    return save.encode(t.allocator, input, time, Table{ .bytes = "residents" }, Table{ .bytes = "party" }, Table{ .bytes = "herd" });
}

test "save resumes a paused clock at a fractional tick and retains only live rows" {
    var time = Clock{ .tick = 3210, .speed = 4 };
    _ = try time.frame(11_000_000);
    time.pause();
    const bytes = try checkpoint(start, time);
    defer t.allocator.free(bytes);
    const loaded = try format.Capture.parse(bytes);
    try t.expectEqual(format.Kind.save, loaded.kind);
    try t.expectEqual(start.seed, loaded.seed);
    try t.expectEqual(start.graph_version, loaded.graph_version);
    try t.expectEqual(time.tick, loaded.tick);
    try t.expectEqualDeep(time, loaded.time);
    try t.expectEqualStrings("map", loaded.map);
    try t.expectEqualStrings("trees", loaded.scenery);
    try t.expectEqualStrings("", loaded.routes);
    try t.expectEqualStrings("residents", loaded.entities);
    try t.expectEqualStrings("party", loaded.guests);
    try t.expectEqualStrings("herd", loaded.dinos);
    const again = try checkpoint(loaded, loaded.time);
    defer t.allocator.free(again);
    try t.expectEqualSlices(u8, bytes, again);
    var resumed = loaded.time;
    try t.expectEqual(0, try resumed.frame(1_000_000_000));
    resumed.unpause();
    try t.expectEqual(1, try resumed.frame(6_000_000));
    try t.expectEqual(20_000_000, resumed.phase);
}

test "optional sections retain their original tags and order after the catalog" {
    var input = start;
    input.catalog = "catalog";
    input.commands = "commands";
    inline for (format.optional_fields) |field| @field(input, field) = field;

    // Recorded with the separate writer, so changing both loops cannot hide a format change.
    // It predates CLM1 and LAK1, which come last and leave the others where they were.
    input.climate = "";
    input.lakes = "";
    const earlier = try checkpoint(input, input.time);
    defer t.allocator.free(earlier);
    const digest = earlier[earlier.len - 32 ..][0..32].*;
    try t.expectEqualStrings("6498711b7f9917ea38d65f93d69ad2d7f7d61f839a184177c256fbcd093178fb", &std.fmt.bytesToHex(digest, .lower));
    input.climate = "climate";
    input.lakes = "lakes";
    const bytes = try checkpoint(input, input.time);
    defer t.allocator.free(bytes);
    try t.expect(std.mem.endsWith(u8, bytes[0 .. bytes.len - 32], "lakes"));
    const loaded = try format.Capture.parse(bytes);
    try t.expectEqualStrings("trees", loaded.scenery);
    inline for (format.optional_fields) |field| try t.expectEqualStrings(field, @field(loaded, field));
}

test "a checkpoint can skip sections before and after the second SCN1" {
    var input = start;
    input.catalog = "catalog";
    input.scenario = "mission";
    input.advisers = "tips";
    const bytes = try checkpoint(input, input.time);
    defer t.allocator.free(bytes);
    const loaded = try format.Capture.parse(bytes);
    try t.expectEqualStrings("trees", loaded.scenery);
    try t.expectEqualStrings("", loaded.park_log);
    try t.expectEqualStrings("mission", loaded.scenario);
    try t.expectEqualStrings("", loaded.survival);
    try t.expectEqualStrings("tips", loaded.advisers);
}

fn sign(bytes: []u8) void {
    const n = bytes.len - 32;
    std.crypto.hash.sha2.Sha256.hash(bytes[0..n], bytes[n..][0..32], .{});
}

test "reject broken saves, including invalid clocks with valid checksums" {
    try t.expectError(error.InvalidSpeed, checkpoint(start, .{ .speed = 3 }));
    try t.expectError(error.InvalidPhase, checkpoint(start, .{ .phase = 1_000_000_000 }));
    try t.expectError(error.TickOverflow, checkpoint(start, .{ .tick = std.math.maxInt(u64) }));
    const bytes = try checkpoint(start, start.time);
    defer t.allocator.free(bytes);
    for (0..bytes.len) |n| {
        if (format.Capture.parse(bytes[0..n])) |_| return error.TruncatedAccepted else |_| {}
    }
    const at = 32 + 8 + start.map.len + 8;
    bytes[at + 5] = 2;
    try t.expectError(error.CorruptPark, format.Capture.parse(bytes));
    sign(bytes);
    try t.expectError(error.InvalidSavedClock, format.Capture.parse(bytes));
    bytes[at + 5] = 0;
    bytes[at + 4] = 0;
    sign(bytes);
    try t.expectError(error.InvalidSpeed, format.Capture.parse(bytes));
    bytes[at + 4] = 1;
    std.mem.writeInt(u32, bytes[at..][0..4], 1_000_000_000, .little);
    sign(bytes);
    try t.expectError(error.InvalidPhase, format.Capture.parse(bytes));
}

test "a second save cannot overwrite the first or leave any other file" {
    var tmp = t.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try save.create(tmp.dir, t.io, "park.save", "first");
    try t.expectError(error.PathAlreadyExists, save.create(tmp.dir, t.io, "park.save", "second"));
    const saved = try tmp.dir.readFileAlloc(t.io, "park.save", t.allocator, .limited(30));
    defer t.allocator.free(saved);
    try t.expectEqualStrings("first", saved);
    var it = tmp.dir.iterate();
    try t.expectEqualStrings("park.save", (try it.next(t.io)).?.name);
    try t.expect(try it.next(t.io) == null);
}
