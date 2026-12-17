//! Standalone checkpoints contain everything needed to resume. Static sections
//! come from the latest published landscape. Other sections use live tables.
const std = @import("std");
const format = @import("format.zig");
const Clock = @import("../integration/clock.zig").Clock;
const Writer = std.Io.Writer;
const Sha256 = std.crypto.hash.sha2.Sha256;

fn putBytes(out: *Writer, tag: *const [4]u8, data: []const u8) !void {
    if (data.len == 0 or data.len > format.max_bytes) return error.InvalidSectionSize;
    try out.writeAll(tag);
    try out.writeInt(u32, @intCast(data.len), .little);
    try out.writeAll(data);
}

fn putState(buffer: *Writer.Allocating, tag: *const [4]u8, table: anytype) !void {
    const w = &buffer.writer;
    try w.writeAll(tag);
    try w.writeInt(u32, 0, .little);
    const start = buffer.written().len;
    try table.writeState(w);
    const bytes = buffer.written();
    if (start == bytes.len or bytes.len > format.max_bytes - Sha256.digest_length) return error.InvalidSectionSize;
    std.mem.writeInt(u32, bytes[start - 4 ..][0..4], @intCast(bytes.len - start), .little);
}

/// Map and scenery are the most recently published landscape sections.
pub fn encode(allocator: std.mem.Allocator, input: format.Capture, time: Clock, entities: anytype, guests: anytype, dinosaurs: anytype) ![]u8 {
    if (input.kind == .legacy) return error.CaptureRequired;
    if (time.tick > std.math.maxInt(i64)) return error.TickOverflow;
    try time.validate();
    var buffer = Writer.Allocating.init(allocator);
    defer buffer.deinit();
    const w = &buffer.writer;
    try w.writeAll(if (input.commands.len != 0) format.session_magic else if (input.catalog.len != 0) format.island_magic else format.save_magic);
    try w.writeInt(u64, input.seed, .little);
    try w.writeInt(u64, time.tick, .little);
    try w.writeInt(u64, input.graph_version, .little);
    try putBytes(w, "MAP1", input.map);
    var clock: [6]u8 = undefined;
    std.mem.writeInt(u32, clock[0..4], time.phase, .little);
    clock[4] = time.speed;
    clock[5] = @intFromBool(time.paused);
    try putBytes(w, "CLK1", &clock);
    try putBytes(w, "SCN1", input.scenery);
    try putState(&buffer, "ENT1", entities);
    try putState(&buffer, "GST1", guests);
    try putState(&buffer, "DIN1", dinosaurs);
    if (input.commands.len != 0) try putBytes(w, "CMD1", input.commands);
    if (input.catalog.len != 0) {
        if (input.catalog.len > @import("../integration/catalog.zig").max_bytes) return error.InvalidCatalogSize;
        try putBytes(w, "CAT1", input.catalog);
        if (input.buildings.len != 0) try putBytes(w, "BLD1", input.buildings);
        if (input.finance.len != 0) try putBytes(w, "FIN1", input.finance);
        if (input.visits.len != 0) try putBytes(w, "VIS1", input.visits);
        if (input.operations.len != 0) try putBytes(w, "OPS1", input.operations);
        if (input.research.len != 0) try putBytes(w, "RSR1", input.research);
        if (input.progress.len != 0) try putBytes(w, "PRG1", input.progress);
        if (input.gates.len != 0) try putBytes(w, "GAT1", input.gates);
        if (input.park_log.len != 0) try putBytes(w, "LOG1", input.park_log);
        if (input.scenario.len != 0) try putBytes(w, "SCN1", input.scenario);
        if (input.survival.len != 0) try putBytes(w, "SVL1", input.survival);
        if (input.story.len != 0) try putBytes(w, "STY1", input.story);
        if (input.owner.len != 0) try putBytes(w, "OWN1", input.owner);
        if (input.advisers.len != 0) try putBytes(w, "ADV1", input.advisers);
    }
    if (buffer.written().len > format.max_bytes - Sha256.digest_length) return error.InvalidSectionSize;

    var digest: [Sha256.digest_length]u8 = undefined;
    Sha256.hash(buffer.written(), &digest, .{});
    try w.writeAll(&digest);
    return buffer.toOwnedSlice();
}

/// Complete the file before publishing its name. A concurrent save with the
/// same destination wins or fails as a unit. Never replace the player's input.
pub fn create(dir: std.Io.Dir, io: std.Io, path: []const u8, bytes: []const u8) !void {
    if (path.len == 0) return error.InvalidArguments;
    var file = try dir.createFileAtomic(io, path, .{ .replace = false });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, bytes);
    try file.file.sync(io);
    try file.link(io);
}

test {
    _ = @import("save_test.zig");
}
