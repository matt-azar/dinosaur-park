const std = @import("std");
const testing = std.testing;
const park = @import("park");
const host = park.storage.host;
const g = park.guests;
const sim = @import("guests.zig");
const dt = @import("../../integration/clock.zig").TICK;

fn populate(slots: usize) sim.GuestBatch {
    var batch: sim.GuestBatch = .{
        .kernel = undefined,
        .traffic = .init(),
        .version = 7,
        .slots = slots,
        .starts = 3,
        .budget = 8,
        .every = 1,
        .space = 0.6,
        .most = 0.36,
    };
    batch.kernel.init();
    for (0..slots) |_| {
        const id = batch.kernel.add();
        batch.kernel.setFlag(id, g.IN_PARK, 1);
        batch.kernel.setF(id, g.ROUTE_VER, batch.version);
    }
    return batch;
}

fn roadMap() !void {
    const m = &park.world.get().map;
    const empty: [16 * 16]u8 = @splat(0);
    var roads = empty;
    @memset(roads[8 * 16 .. 9 * 16], 1);
    const deck: [16 * 16]f32 = @splat(0);
    var heights = host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(17 * 17);
    try testing.expect(m.setHeights(&heights, 16, 2));
    try testing.expect(m.setCells(16, &empty, &empty, &roads, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
}

test "a guest waits at the curb across a save and hurries onto and across a busy road" {
    defer park.world.shutdown();
    try roadMap();
    var batch = populate(1);
    defer batch.deinit();
    const k = &batch.kernel;
    k.setF(0, g.STATE, g.S_WALK);
    k.setF(0, g.SX, 17);
    k.setF(0, g.SZ, 15.95);
    var pts = host.PackedVector3Array.fromSlice(&.{.{ .x = 17, .z = 17 }});
    defer pts.deinit();
    k.setRoute(0, &pts);
    batch.traffic = .fromSlice(&.{ 7, 17, 4, 0, 1 });
    for (0..10) |_| batch.step(dt);
    var bytes = std.Io.Writer.Allocating.init(testing.allocator);
    defer bytes.deinit();
    try batch.writeState(&bytes.writer);
    var copy = try sim.GuestBatch.restore(bytes.written());
    defer copy.deinit();
    for (10..52) |_| copy.step(dt);
    const c = &copy.kernel;
    try testing.expectApproxEqAbs(52 * dt, c.getF(0, g.CURB_WAIT), 1e-12);
    try testing.expectEqual(15.95, c.getF(0, g.SZ));
    const normal = 1.4 * dt;
    for (1..3) |i| {
        copy.step(dt);
        try testing.expectApproxEqAbs(15.95 + @as(f64, @floatFromInt(i)) * normal * 1.45, c.getF(0, g.SZ), 1e-12);
    }
    copy.traffic.resize(0);
    copy.step(dt);
    try testing.expectApproxEqAbs(15.95 + 2 * normal * 1.45 + normal, c.getF(0, g.SZ), 1e-12);
    try testing.expectEqual(0, c.getF(0, g.CURB_WAIT));
}

test "slot holes, opening and thought budgets, queued guests and cell order survive serialization" {
    defer park.world.shutdown();
    try roadMap();
    var batch = populate(5);
    defer batch.deinit();
    batch.starts = 1;
    batch.budget = 2;
    const k = &batch.kernel;
    k.remove(1);
    k.setOpening(0, 1);
    k.setOpening(2, 1);
    k.setOpening(3, 0);
    k.setOpening(4, 1);
    k.setF(4, g.STATE, g.S_QUEUE);
    var bytes = std.Io.Writer.Allocating.init(testing.allocator);
    defer bytes.deinit();
    try batch.writeState(&bytes.writer);
    var copy = try sim.GuestBatch.restore(bytes.written());
    defer copy.deinit();
    var events = copy.tickEvents(dt);
    defer events.deinit();
    try testing.expectEqualSlices(i32, &.{ 0, g.THINKS, 2, g.THINKS }, events.needs.items());
    try testing.expectEqualSlices(i32, &.{ 0, g.WAITED, 3, g.WAITED, 4, g.WAITED }, events.steps.items());
    var ids = copy.kernel.cellIds(0);
    defer ids.deinit();
    try testing.expectEqualSlices(i32, &.{ 0, 2, 3, 4 }, ids.items());
    try testing.expect(copy.kernel.getF(0, g.PTX) != 0 or copy.kernel.getF(0, g.PTZ) != 0);
    try testing.expectEqual(1, copy.kernel.add());
}

test "leader walks to a down guest before a hidden follower takes the leader's position" {
    defer park.world.shutdown();
    try roadMap();
    var batch = populate(3);
    defer batch.deinit();
    const k = &batch.kernel;
    k.setF(0, g.STATE, g.S_DOWN);
    k.setFlag(0, g.DOWN, 1);
    k.setF(0, g.SX, 9);
    k.setF(1, g.STANDBY, 0);
    k.setF(2, g.LEADER, 1);
    k.setFlag(2, g.HIDDEN, 1);
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try batch.writeState(&out.writer);
    var copy = try sim.GuestBatch.restore(out.written());
    defer copy.deinit();
    copy.step(dt);
    try testing.expectApproxEqAbs(1.4 * dt, copy.kernel.getF(1, g.SX), 1e-12);
    try testing.expectEqual(copy.kernel.getF(1, g.SX), copy.kernel.getF(2, g.SX));
    try testing.expectEqual(1, copy.kernel.cellCount(0));

    // A follower pointing at a follower creates a concurrent read/write
    // dependency. Reject the link before any worker sees this batch.
    const row = 80 + 12 + (12 + g.ROW * 8);
    const offset = row + 8 * g.LEADER;
    std.mem.writeInt(u64, out.written()[offset..][0..8], @bitCast(@as(f64, 2)), .little);
    try testing.expectError(error.InvalidGuestParty, sim.GuestBatch.restore(out.written()));
}

test "save discards the consumed prefix and restores an independent route" {
    defer park.world.shutdown();
    try roadMap();
    var batch = populate(1);
    defer batch.deinit();
    const k = &batch.kernel;
    k.setF(0, g.STATE, g.S_WALK);
    var pts = host.PackedVector3Array.fromSlice(&.{ .{}, .{ .x = 2 }, .{ .x = 2, .z = 1 } });
    defer pts.deinit();
    k.setRoute(0, &pts);
    batch.step(dt);
    try testing.expectEqual(1, k.routes[0].at);
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try batch.writeState(&out.writer);
    const bytes = out.written();
    var copy = try sim.GuestBatch.restore(bytes);
    defer copy.deinit();
    try testing.expectEqual(0, copy.kernel.routes[0].at);
    try testing.expectEqualSlices(f32, &.{ 2, 0, 2, 1 }, copy.kernel.routes[0].pts);
    try testing.expectError(error.InvalidGuestLength, sim.GuestBatch.restore(bytes[0 .. bytes.len - 1]));
    std.mem.writeInt(u32, bytes[bytes.len - 4 ..][0..4], @bitCast(std.math.inf(f32)), .little);
    try testing.expectError(error.InvalidGuestRoute, sim.GuestBatch.restore(bytes));
    std.mem.writeInt(u32, bytes[88..92], 3, .little);
    try testing.expectError(error.InvalidGuestRoute, sim.GuestBatch.restore(bytes));
    for (0..40) |_| {
        batch.step(dt);
        copy.step(dt);
    }
    try testing.expectEqual(0, copy.kernel.routes[0].left());
    try testing.expectEqual(1, copy.kernel.getF(0, g.SZ));
    try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(k.d[0..g.ROW]), std.mem.sliceAsBytes(copy.kernel.d[0..g.ROW]));
}

// Build an input and its reference bytes in memory so each corruption below
// exercises a single invariant without a dependency on the external capture.
fn capture(out: *std.Io.Writer.Allocating) !usize {
    var batch = populate(1);
    defer batch.deinit();
    try batch.writeState(&out.writer);
    const start = out.written().len;
    std.mem.writeInt(u32, out.written()[36..40], 60, .little);
    for (1..61) |tick| {
        var events = batch.tickEvents(dt);
        defer events.deinit();
        for ([_][]const i32{ events.needs.items(), events.steps.items() }) |words| {
            try out.writer.writeInt(u32, @intCast(words.len), .little);
            try out.writer.writeSliceEndian(i32, words, .little);
        }
        if (tick == 1 or tick % 15 == 0) {
            try out.writer.writeInt(u32, 0, .little);
            const row: []const f64 = batch.kernel.d[0..g.ROW];
            try out.writer.writeSliceEndian(u64, @ptrCast(row), .little);
        }
    }
    return start;
}

test "verify is detached and checks ordered events, every field, route cursors, version and bounds" {
    defer park.world.shutdown();
    try roadMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    const events = try capture(&out);
    const bytes = out.written();
    var batch = try sim.GuestBatch.init(bytes);
    defer batch.deinit();
    const report = try sim.verify(bytes, 7);
    try testing.expectEqual(0, report.bit_differences);
    try testing.expectEqual(60, report.events);
    try testing.expectEqual(0, batch.kernel.getF(0, g.TIME));
    try testing.expectError(error.GuestVersionMismatch, sim.verify(bytes, 6));
    try testing.expectError(error.EndOfStream, sim.GuestBatch.init(bytes[0 .. bytes.len - 1]));
    try testing.expectError(error.InvalidGuestHeader, sim.GuestBatch.restore(bytes));
    // Both streams on tick one contain a single pair.
    const cursor = events + 2 * (4 + 8);
    bytes[events + 4] ^= 1;
    try testing.expectError(error.GuestEventMismatch, sim.verify(bytes, 7));
    bytes[events + 4] ^= 1;
    bytes[events + 12] ^= 2;
    try testing.expectError(error.GuestEventCountMismatch, sim.verify(bytes, 7));
    bytes[events + 12] ^= 2;
    bytes[cursor] ^= 1;
    try testing.expectError(error.GuestCursorMismatch, sim.verify(bytes, 7));
    bytes[cursor] ^= 1;
    const position = cursor + 4 + 8 * g.SX;
    std.mem.writeInt(u64, bytes[position..][0..8], @bitCast(@as(f64, 8)), .little);
    try testing.expectError(error.GuestRowMismatch, sim.verify(bytes, 7));
    std.mem.writeInt(u32, bytes[events..][0..4], 0xffffffff, .little);
    try testing.expectError(error.InvalidGuestEvents, sim.GuestBatch.init(bytes));
    std.mem.writeInt(u32, bytes[12..16], 0xffffffff, .little);
    try testing.expectError(error.InvalidGuestHeader, sim.GuestBatch.init(bytes));
}

test "a valid leader cannot hide an invalid standby link in a checkpoint" {
    var batch = populate(3);
    defer batch.deinit();
    const k = &batch.kernel;
    k.setF(0, g.LEADER, 1);
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try batch.writeState(&out.writer);
    const offset = 80 + 12 + g.STANDBY * 8;
    std.mem.writeInt(u64, out.written()[offset..][0..8], @bitCast(@as(f64, 2)), .little);
    try testing.expectError(error.InvalidGuestParty, sim.GuestBatch.restore(out.written()));
    k.setF(0, g.STANDBY, 2);
    try testing.expectError(error.InvalidGuestParty, batch.writeState(&out.writer));
}
