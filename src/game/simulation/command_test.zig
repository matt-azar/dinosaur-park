const std = @import("std");
const t = std.testing;
const park = @import("park");
const command = @import("command.zig");
const sim = @import("simulation.zig");
const format = @import("../../saves/format.zig");
const catalog = @import("../../integration/catalog.zig");
const event = @import("events.zig");

fn make() ![]u8 {
    var data = try catalog.Catalog.defaults(t.allocator);
    defer data.deinit();
    defer park.world.shutdown();
    return (try @import("../../world/island.zig").create(t.allocator, &data, 12345, 128)).bytes;
}

fn open(bytes: []const u8) !sim.Simulation {
    const input = try format.Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    return sim.Simulation.init(input, t.allocator);
}

const plan =
    \\[
    \\  {"tick":15,"action":{"marker":42}},
    \\  {"tick": 3,"action":{"edit":[{"tool":"path","x":64,"z":7}]}},
    \\  {"tick": 3,"action":{"remove":{"kind":"guest","index":7,"generation":1}}},
    \\  {"tick": 3,"action":{"marker":-7}},
    \\  {"tick": 0,"action":{"marker":8}}
    \\]
;

fn execute(bytes: []const u8, script: ?[]const u8, steps: u32, out: *std.Io.Writer) ![]u8 {
    defer park.world.shutdown();
    var s = try open(bytes);
    defer s.deinit();
    if (script) |doc| try command.load(&s, doc);
    s.output = out;
    try s.flush();
    for (0..steps) |_| try s.step();
    return s.checkpoint(t.allocator);
}

test "replay joins event streams and reproduces every saved byte across a restart" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    var serial = std.Io.Writer.Allocating.init(t.allocator);
    defer serial.deinit();
    var split = std.Io.Writer.Allocating.init(t.allocator);
    defer split.deinit();
    const a = try execute(bytes, plan, 30, &serial.writer);
    defer t.allocator.free(a);
    const mid = try execute(bytes, plan, 2, &split.writer);
    defer t.allocator.free(mid);
    const b = try execute(mid, null, 28, &split.writer);
    defer t.allocator.free(b);
    try t.expectEqualSlices(u8, a, b);
    try t.expectEqualStrings(serial.written(), split.written());

    const c = try format.Capture.parse(a);
    try t.expectEqual(2, c.graph_version);
    try t.expect(c.commands.len != 0 and c.catalog.len != 0);
    var lines = std.mem.tokenizeScalar(u8, serial.written(), '\n');
    const kinds = [_]event.Kind{ .applied, .marker, .applied, .landscape, .transaction, .rejected, .applied, .marker, .applied, .marker };
    for (kinds, [_]u64{ 5, 5, 2, 2, 2, 3, 4, 4, 1, 1 }, [_]u64{ 0, 0, 3, 3, 3, 3, 3, 3, 15, 15 }) |kind, id, tick| {
        const row = try std.json.parseFromSlice(event.Event, t.allocator, lines.next().?, .{});
        defer row.deinit();
        try t.expectEqual(tick, row.value.tick);
        try t.expectEqual(kind, row.value.kind);
        try t.expectEqual(id, row.value.id);
        if (kind == .transaction) try t.expectEqual(-15, row.value.value);
        if (kind == .rejected) try t.expectEqualStrings("StaleHandle", row.value.detail);
    }
    try t.expect(lines.next() == null);
}

test "submission errors spend no IDs and failed actions have a result and no edit" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try open(bytes);
    defer s.deinit();
    try s.step();
    try t.expectError(error.InvalidCommandTick, command.load(&s, plan));
    try t.expectError(error.InvalidEditCount, s.submit(.{ .edit = &.{} }));
    try t.expectEqual(1, s.commands.next_id);
    try t.expectEqual(0, s.commands.count());
    try t.expectError(error.InvalidEditBounds, s.submit(.{ .edit = &.{
        .{ .tool = .path, .x = 64, .z = 7 },
        .{ .tool = .raise, .x = 129, .z = 7 },
    } }));
    try t.expectEqual(1, s.input.graph_version);
    const refused = s.events.pop().?;
    try t.expectEqual(event.Kind.rejected, refused.kind);
    // The console names the refused command (src/presentation/dev_console.zig).
    try t.expectEqualStrings("edit", s.events.refusal(refused.id).?.action);
    try s.submit(.{ .marker = 37 });
    try t.expectEqual(2, s.events.pop().?.id);
    try t.expectEqual(37, s.events.pop().?.value);
    try t.expect(s.events.pop() == null);
    try t.expectEqual(3, s.commands.next_id);
    // A nested request is named with its own kind.
    try t.expectError(error.PlayableAnimalRequired, s.submit(.{ .animal = .interact }));
    const note = s.events.refusal(s.events.pop().?.id).?;
    try t.expectEqualStrings("animal", note.action);
    try t.expectEqualStrings("interact", note.sub);
}

test "a slow or absent observer cannot affect scheduling or a checkpoint" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try open(bytes);
    defer s.deinit();
    var requests: [300]command.Request = undefined;
    for (&requests, 0..) |*r, i| r.* = .{ .tick = 2, .action = .{ .marker = @intCast(i) } };
    try s.commands.schedule(s.allocator, s.time.tick, &requests);
    try s.step();
    try t.expectEqual(300, s.commands.count());
    try s.step();
    try t.expectEqual(0, s.commands.count());
    try t.expectEqual(600 - event.capacity, s.events.dropped);
    const digest = try s.digest(t.allocator);
    s.events.clear();
    try t.expectEqual(digest, try s.digest(t.allocator));
}
