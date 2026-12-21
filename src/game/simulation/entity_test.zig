const std = @import("std");
const t = std.testing;
const entities = @import("entities.zig");
const Registry = entities.Registry;
const expect = t.expect;
const expectEqual = t.expectEqual;
const expectError = t.expectError;

test "typed handles survive growth and an orphan stays detached on reuse" {
    var r = Registry.init(t.allocator);
    defer r.deinit();
    const bus = try r.create(.vehicle, .{ .role = .bus, .half_width = 1.4 });
    const leader = try r.create(.guest, .{ .number = 9, .vehicle = bus });
    const dino = try r.create(.dinosaur, .{ .number = 10, .target = leader });
    const worker = try r.create(.staff, .{ .role = .guard, .target = leader });
    const child = try r.create(.guest, .{ .leader = leader, .target = dino, .vehicle = bus });
    const patient = try r.create(.guest, .{ .standby = leader });
    for (0..600) |_| _ = try r.create(.guest, .{});
    try expect(!leader.eql(dino) and !bus.eql(worker));
    try expectEqual(9, r.get(leader).?.number);
    try expect(r.remove(leader));
    const replacement = try r.create(.guest, .{ .number = 42 });
    try expectEqual(leader.index, replacement.index);
    try expect(!r.remove(leader) and r.get(leader) == null and r.get(replacement).?.vehicle == null);
    try expect(r.get(child).?.leader == null and r.get(patient).?.standby == null);
    try expect(r.get(worker).?.target == null and r.get(dino).?.target == null);
    try expect(r.remove(bus));
    try expect(r.get(child).?.vehicle == null and r.get(child).?.target.?.eql(dino));
    try expectEqual(603, r.count(.guest));
    try expectEqual(0, r.count(.vehicle));
    try expectError(error.InvalidEntityLink, r.create(.guest, .{ .leader = leader }));
    try expectError(error.InvalidEntityLink, r.create(.guest, .{ .vehicle = worker }));
    try expectError(error.InvalidEntityRole, r.create(.guest, .{ .role = .guard }));
}

test "kernel slots, holes and generations survive a round trip" {
    var r = Registry.init(t.allocator);
    defer r.deinit();
    const high = try r.createAt(.dinosaur, 6, .{ .number = 25 });
    const old = try r.createAt(.dinosaur, 2, .{});
    const low = try r.create(.dinosaur, .{});
    try expectEqual(0, low.index);
    try expect(r.remove(low) and r.remove(old));
    const first = try r.create(.dinosaur, .{ .target = high });
    const lead = try r.create(.guest, .{ .target = high });
    _ = try r.createAt(.guest, 3, .{ .leader = lead });
    try expectError(error.EntitySlotInUse, r.createAt(.guest, 3, .{}));
    try expectError(error.EntityLimit, r.createAt(.dinosaur, 8192, .{}));
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try r.writeState(&out.writer);
    var restored = try Registry.restore(out.written(), t.allocator);
    defer restored.deinit();
    try expectEqual(7, restored.slots(.dinosaur));
    try expectEqual(2, restored.count(.dinosaur));
    try expect(restored.handle(.dinosaur, 2) == null and restored.handle(.dinosaur, 99) == null);
    try expect(restored.get(first).?.target.?.eql(high));
    try expect(restored.get(low) == null);
    for (1..6) |index| {
        const next = try restored.create(.dinosaur, .{});
        try expectEqual(index, next.index);
        try expect(next.eql(try r.create(.dinosaur, .{})));
    }
    try expect(!restored.remove(old));
}

test "traffic uses occupied visible vehicle slots in order including reverse motion" {
    var r = Registry.init(t.allocator);
    defer r.deinit();
    const last = try r.createAt(.vehicle, 7, .{ .role = .medic, .z = 11, .vz = -3, .half_width = 0.75 });
    const first = try r.create(.vehicle, .{ .role = .bus, .x = 14, .z = 20, .vx = 3, .vz = -4, .half_width = 1.5 });
    const hidden = try r.create(.vehicle, .{ .visible = false });
    _ = try r.create(.vehicle, .{ .role = .helicopter });
    var traffic: [10]f64 = undefined;
    try expectEqual(2, r.trafficCount());
    try expectError(error.InvalidTrafficLength, r.writeTraffic(traffic[0..5]));
    try r.writeTraffic(&traffic);
    try t.expectEqualSlices(f64, &.{ 14, 20, 3, -4, 1.5, 0, 11, 0, -3, 0.75 }, &traffic);
    try expect(r.remove(first));
    r.get(hidden).?.visible = true;
    r.get(last).?.z = 8;
    try r.writeTraffic(&traffic);
    try expectEqual(8, traffic[6]);
    r.get(last).?.vz = std.math.nan(f64);
    try expectError(error.InvalidEntityMotion, r.writeTraffic(&traffic));
}

fn put(bytes: []u8, at: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[at..][0..4], value, .little);
}

// A guest at index 1 with index 0 free, then three empty pools. Construct
// the bytes independently to catch changes to the Godot capture layout.
fn sample() [160]u8 {
    var bytes: [160]u8 = @splat(0);
    bytes[0..8].* = "DPENTITY".*;
    put(&bytes, 8, 2);
    put(&bytes, 12, 1);
    put(&bytes, 20, 7);
    put(&bytes, 24, 0xffffffff);
    put(&bytes, 28, 5);
    put(&bytes, 32, 0xfffffffe);
    put(&bytes, 36, 100);
    put(&bytes, 40, 0x10000);
    for ([_]usize{ 132, 144, 156 }) |at| put(&bytes, at, 0xffffffff);
    return bytes;
}

test "invalid counts, links, free list, positions, roles and truncation do not yield partial populations" {
    const bytes = sample();
    var r = try Registry.restore(&bytes, t.allocator);
    defer r.deinit();
    try expectEqual(100, r.get(r.handle(.guest, 1).?).?.number);
    var copy: [160]u8 = undefined;
    var out = std.Io.Writer.fixed(&copy);
    try r.writeState(&out);
    try t.expectEqualSlices(u8, &bytes, out.buffered());
    for (0..bytes.len) |n| {
        if (Registry.restore(bytes[0..n], t.allocator)) |ok| {
            var partial = ok;
            partial.deinit();
            return error.TruncatedAccepted;
        } else |_| {}
    }
    try expectError(error.TrailingEntityData, Registry.restore(&(bytes ++ [_]u8{0}), t.allocator));
    const Case = struct { offset: usize, value: u32, err: anyerror };
    for ([_]Case{
        .{ .offset = 0, .value = 0, .err = error.UnknownEntityFormat },
        .{ .offset = 8, .value = 32769, .err = error.EntityLimit },
        .{ .offset = 12, .value = 3, .err = error.EntityLimit },
        .{ .offset = 16, .value = 1, .err = error.InvalidFreeList },
        .{ .offset = 20, .value = 0, .err = error.InvalidGeneration },
        .{ .offset = 24, .value = 0, .err = error.InvalidFreeList },
        .{ .offset = 24, .value = 44, .err = error.InvalidFreeList },
        .{ .offset = 32, .value = 0xfffffffd, .err = error.InvalidGeneration },
        .{ .offset = 40, .value = 1, .err = error.InvalidEntityRole },
        .{ .offset = 40, .value = 0x20000, .err = error.InvalidVisibility },
        .{ .offset = 48, .value = 0x7ff00000, .err = error.InvalidEntityMotion },
        .{ .offset = 96, .value = 7, .err = error.InvalidEntityLink }, // free guest slot
        .{ .offset = 108, .value = 0xff000000, .err = error.InvalidEntityLink }, // unknown kind
        .{ .offset = 120, .value = 3, .err = error.InvalidEntityLink }, // expired target
    }) |case| {
        var bad = bytes;
        put(&bad, case.offset, case.value);
        try expectError(case.err, Registry.restore(&bad, t.allocator));
    }
}

test "a final generation is retired on removal even across a restart" {
    var bytes = sample();
    put(&bytes, 28, 0xffffffff);
    var r = try Registry.restore(&bytes, t.allocator);
    defer r.deinit();
    const last = r.handle(.guest, 1).?;
    try expect(r.remove(last));
    var out = std.Io.Writer.Allocating.init(t.allocator);
    defer out.deinit();
    try r.writeState(&out.writer);
    var restored = try Registry.restore(out.written(), t.allocator);
    defer restored.deinit();
    try expectError(error.EntitySlotRetired, restored.createAt(.guest, 1, .{}));
    try expectEqual(7, (try restored.create(.guest, .{})).generation);
    try expectEqual(2, (try restored.create(.guest, .{})).index);
    try expect(!restored.contains(last));
}

test "each pool admits its last slot and rejects the next" {
    for ([_]entities.Kind{ .guest, .dinosaur, .staff, .vehicle }, [_]usize{ 32768, 8192, 32768, 8192 }) |kind, limit| {
        var r = Registry.init(t.allocator);
        defer r.deinit();
        try expectError(error.EntityLimit, r.createAt(kind, limit, .{}));
        const h = try r.createAt(kind, limit - 1, .{});
        try expectEqual(limit - 1, h.index);
        try expect(r.remove(h));
        try expect(!r.contains(h));
    }
}
