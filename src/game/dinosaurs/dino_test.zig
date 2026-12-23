//! Exercise herd scheduling, growth, movement and continuation on small
//! maps where every row and waypoint has a known owner.
const std = @import("std");
const testing = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const sim = @import("dinos.zig");
const dt = @import("../../integration/clock.zig").TICK;

pub fn plainMap() !void {
    const m = &park.world.get().map;
    const empty: [16 * 16]u8 = @splat(0);
    const deck: [16 * 16]f32 = @splat(0);
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(17 * 17);
    try testing.expect(m.setHeights(&heights, 16, 2));
    try testing.expect(m.setCells(16, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.settle();
}

fn animal(number: usize) an.Dino {
    var d = sim.defaultRow();
    d.number = @floatFromInt(number);
    d.x = 7;
    d.z = 9;
    d.thirst_rate = 0.01;
    return d;
}

test "growth and death are handled before due, holes and next ID survive restore" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    {
        var batch = try sim.DinoBatch.empty(&.{});
        defer batch.deinit();
        var young = animal(1);
        young.growth = 0.99999;
        young.shown = 0.99999;
        const dimensions: [9]f64 = .{ 2, 1, 1, 4, 0.5, 3, 0.8, 1, 1 };
        _ = try batch.add(young, .{ .growth = .{ .body = dimensions } });
        _ = try batch.add(animal(2), .{});
        var old = animal(3);
        old.age = old.life;
        old.speed = 3;
        old.dflags = an.DF.DF_SICK;
        _ = try batch.add(old, .{});
        _ = try batch.add(animal(4), .{});
        try batch.remove(1);
        try batch.remove(3);
        try testing.expectError(error.InvalidDinoId, batch.remove(1));
        batch.begin(1, dt);
        const k = batch.kernel;
        try testing.expectEqualSlices(i32, &.{ 0, an.DE.DE_GREW, 2, an.DE.DE_END }, k.d_events.slice());
        try testing.expectEqualSlices(f32, &.{ 0, @floatCast(dt) }, k.d_due.slice());
        const grown = k.dinoRow(0);
        try testing.expectEqual(1, grown.growth);
        try testing.expectEqual(0.75, grown.trunk_half);
        try testing.expectEqual(4, grown.head_front);
        try testing.expectEqual(dt / 480, grown.hunger);
        try testing.expectEqual(0.01 * dt, grown.thirst);
        try testing.expectEqual(dt / 480, grown.age);
        const carcass = k.dinoRow(2);
        try testing.expect(carcass.has(sp.DEAD));
        try testing.expectEqual(0, carcass.speed);
        try testing.expectEqual(0, carcass.health);
        try testing.expectEqual(0, carcass.dflags);
        _ = try batch.walkRoutes(dt);
        try batch.writeState(&out.writer);
    }
    var copy = try sim.DinoBatch.restore(out.written());
    defer copy.deinit();
    try testing.expectEqual(4, copy.slots);
    try testing.expectEqual(2, copy.kernel.dinos.used);
    try testing.expect(copy.kernel.dinoAt(1) == null);
    try testing.expectEqual(1, try copy.add(animal(5), .{}));
    try testing.expectEqual(3, try copy.add(animal(6), .{}));
    try testing.expect(copy.kernel.dinoRow(2).has(sp.DEAD));
    for (2..13) |tick| copy.begin(tick, dt);
    const due = copy.kernel.d_due.slice();
    try testing.expectEqual(8, due.len);
    try testing.expectEqual(2, due[4]);
    try testing.expectApproxEqAbs(12 * dt, @as(f64, due[5]), 1e-6);
}

test "steering sees its neighbors at the beginning of the tick and forgets a reused target" {
    defer park.world.shutdown();
    try plainMap();
    var batch = try sim.DinoBatch.empty(&.{});
    defer batch.deinit();
    var neighbor = animal(2);
    neighbor.x = 8.1;
    const target = try batch.add(neighbor, .{});
    var walker = animal(1);
    walker.skip = @floatFromInt(target);
    const id = try batch.add(walker, .{});
    const k = batch.kernel;
    batch.begin(1, dt);
    _ = try batch.walkRoutes(dt);
    try testing.expectEqual(0, k.dinoRow(id).shy_x);
    try testing.expectApproxEqAbs(0.5, k.dinoRow(target).shy_x, 1e-12);
    try batch.remove(target);
    try testing.expectEqual(-1, k.dinoRow(id).skip);
    try testing.expectError(error.InvalidDinoTarget, batch.add(walker, .{}));
    try testing.expectEqual(target, try batch.add(neighbor, .{}));
    k.dinoRow(id).shy_t = 0;
    batch.begin(2, dt);
    _ = try batch.walkRoutes(dt);
    try testing.expectApproxEqAbs(-0.5, k.dinoRow(id).shy_x, 1e-12);
    try testing.expectApproxEqAbs(0.5, k.dinoRow(target).shy_x, 1e-12);
}

test "the reserve's three-tick lease survives saving between decisions" {
    defer park.world.shutdown();
    try plainMap();
    var state = std.Io.Writer.Allocating.init(testing.allocator);
    defer state.deinit();
    {
        var batch = try sim.DinoBatch.empty(&.{});
        defer batch.deinit();
        batch.kernel.env.reserve = true;
        var points = [_]an.P2{.{ .x = 7, .z = 13 }};
        _ = try batch.add(animal(2), .{ .route = .{ .pts = .{ .items = &points, .len = 1 } } });
        batch.begin(1, dt);
        _ = try batch.walkRoutes(dt);
        try testing.expectEqual(2, batch.kernel.dinoRow(0).lease);
        try batch.writeState(&state.writer);
    }
    var copy = try sim.DinoBatch.restore(state.written());
    defer copy.deinit();
    const k = copy.kernel;
    for (2..4) |tick| {
        copy.begin(tick, dt);
        try testing.expectEqual(0, k.d_due.len);
        _ = try copy.walkRoutes(dt);
        try testing.expect(k.dinoRow(0).z > k.dinoRow(0).pz);
    }
    try testing.expectEqual(0, k.dinoRow(0).lease);
    copy.begin(4, dt);
    try testing.expectEqualSlices(f32, &.{ 0, @floatCast(3 * dt) }, k.d_due.slice());
}

// Begin a swept maneuver after a preceding waypoint has already been
// consumed. Keep all three poses so dropping any one changes the next tick.
fn turningBatch() !sim.DinoBatch {
    var batch = try sim.DinoBatch.empty(&.{.{ .access = 99, .inside = 100 }});
    errdefer batch.deinit();
    var points = [_]an.P2{ .{ .x = 7, .z = 7 }, .{ .x = 7, .z = 11 }, .{ .x = 7, .z = 13 } };
    var p: sim.Plan = .{
        .route = .{ .pts = .{ .items = &points, .len = points.len }, .at = 1 },
        .goal = 99,
        .feeder = 0,
        .home = 67,
        .think = 0.5,
        .timer = 4,
        .fatigue = 0.2,
    };
    p.refused[1] = 98;
    p.refuse_s[1] = 55;
    p.refuse_x[1] = 6.25;
    p.refuse_z[1] = 10;
    _ = try batch.add(animal(1), p);
    batch.go(0, 0);
    batch.kernel.footwork.items[0] = .{
        .to = .{ .p = .{ .x = 7, .z = 11 }, .h = 0 },
        .retreat = .{ .p = .{ .x = 7, .z = 8.8 }, .h = 0 },
        .turn = .{ .p = .{ .x = 7, .z = 8.8 }, .h = 0.5, .neck = 0.2, .tail = -0.2 },
        .expected = .{ .x = 7, .z = 9 },
        .waypoint = .{ .x = 7, .z = 11 },
        .next = .{ .x = 7, .z = 13 },
        .pops = 1,
    };
    return batch;
}

fn follow(batch: *sim.DinoBatch, out: *std.Io.Writer) !void {
    var advanced: usize = 0;
    for (1..121) |tick| {
        batch.begin(tick, dt);
        advanced += try batch.walkRoutes(dt);
        if (tick == 1) try testing.expect(batch.kernel.dinoRow(0).z < 9);
        if (tick == 15) try testing.expect(batch.kernel.footwork.items[0].active());
        if (tick % 15 == 0) try batch.writeState(out);
    }
    try testing.expectEqual(2, advanced);
    try testing.expect(batch.plans[0].route.empty());
}

test "retreat, turn, future steps and failed attempts resume bit for bit" {
    defer park.world.shutdown();
    try plainMap();
    var saved = std.Io.Writer.Allocating.init(testing.allocator);
    defer saved.deinit();
    var original = std.Io.Writer.Allocating.init(testing.allocator);
    defer original.deinit();
    {
        var batch = try turningBatch();
        defer batch.deinit();
        try batch.writeState(&saved.writer);
        try follow(&batch, &original.writer);
    }
    var resumed = try sim.DinoBatch.restore(saved.written());
    defer resumed.deinit();
    @memset(saved.written(), 0);
    const p = resumed.plans[0];
    try testing.expectEqual(0, p.route.at);
    try testing.expectEqual(2, p.route.left());
    try testing.expectEqual(98, p.refused[1]);
    try testing.expectEqual(55, p.refuse_s[1]);
    try testing.expectEqual(6.25, p.refuse_x[1]);
    try testing.expectEqual(10, p.refuse_z[1]);
    try testing.expectEqual(100, resumed.feeders[0].inside);
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try follow(&resumed, &actual.writer);
    try testing.expectEqualSlices(u8, original.written(), actual.written());
}

pub fn corrupt(bytes: []u8, offset: usize, comptime T: type, value: T, expected: anyerror) !void {
    const field = bytes[offset..][0..@sizeOf(T)];
    const saved = field.*;
    defer field.* = saved;
    std.mem.writeInt(T, field, value, .little);
    try testing.expectError(expected, sim.DinoBatch.restore(bytes));
    const k = &park.world.get().animals;
    try testing.expectEqual(0, k.dinos.slots);
    try testing.expectEqual(0, k.stock.slots);
    try testing.expectEqual(0, k.pasture.clock);
}

test "corrupt sizes, rates, poses, row ids and route fields leave no partial herd" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    {
        var batch = try turningBatch();
        defer batch.deinit();
        try batch.writeState(&out.writer);
        try testing.expectError(error.AnimalWorldInUse, sim.DinoBatch.restore(out.written()));
    }
    const bytes = out.written();
    for (0..bytes.len) |len| {
        if (sim.DinoBatch.restore(bytes[0..len])) |_| return error.AcceptedTruncation else |_| {}
    }
    const tune = 64;
    const feeder = tune + @sizeOf(an.Tune);
    const record = feeder + @sizeOf(sim.Feeder);
    const row = record + 312;
    const route = row + @sizeOf(an.Dino);
    const turn = route + 2 * 8;
    try corrupt(bytes, 16, u32, 0xffffffff, error.InvalidDinoHeader);
    try corrupt(bytes, tune + @offsetOf(an.Tune, "Dinosaur_STEER"), u64, 0, error.InvalidDinoTuning);
    try corrupt(bytes, tune + @offsetOf(an.Tune, "Dinosaur_STRIDE"), u64, 1, error.InvalidDinoTuning);
    try corrupt(bytes, feeder, i32, 15, error.InvalidFeeder);
    try corrupt(bytes, record, u32, 1, error.InvalidDinoId);
    try corrupt(bytes, record + 4, u32, 3, error.InvalidDinoRoute);
    try corrupt(bytes, record + 8, i32, 400, error.InvalidDinoPlan);
    try corrupt(bytes, record + 20, u32, 3, error.InvalidDinoTurn);
    try corrupt(bytes, row + @offsetOf(an.Dino, "state"), u64, @bitCast(@as(f64, 2.5)), error.InvalidDinoField);
    try corrupt(bytes, row + @offsetOf(an.Dino, "flags"), u64, @bitCast(@as(f64, sp.GONE)), error.InvalidDinoField);
    try corrupt(bytes, row + @offsetOf(an.Dino, "skip"), u64, @bitCast(@as(f64, 1)), error.InvalidDinoTarget);
    try corrupt(bytes, row + @offsetOf(an.Dino, "speed"), u64, @bitCast(std.math.inf(f64)), error.InvalidDinoField);
    try corrupt(bytes, route, u32, @bitCast(std.math.nan(f32)), error.InvalidDinoRoute);
    try corrupt(bytes, turn, u64, @bitCast(std.math.nan(f64)), error.InvalidDinoTurn);
    var good = try sim.DinoBatch.restore(bytes);
    defer good.deinit();
    try testing.expectEqual(1, good.kernel.dinos.used);
}

fn words(out: *std.Io.Writer, data: []const u32) !void {
    try out.writeInt(u32, @intCast(data.len), .little);
    try out.writeSliceEndian(u32, data, .little);
}

// A small reference stream with two ordered needs events and one due walker
// on the first tick. Keep a prey target to exercise older captures too.
fn capture(out: *std.Io.Writer.Allocating) !usize {
    var batch = try sim.DinoBatch.empty(&.{});
    defer batch.deinit();
    const k = batch.kernel;
    var goat = an.defaultStock();
    goat.life = 28;
    _ = try batch.stock.add(goat, .{});
    var young = animal(1);
    young.target = 0;
    young.flags = sp.CARNIVORE | sp.AFTER_STOCK;
    young.growth = 0.99999;
    young.shown = young.growth;
    var points = [_]an.P2{ .{ .x = 7, .z = 9 }, .{ .x = 7, .z = 11 } };
    _ = try batch.add(young, .{ .route = .{ .pts = .{ .items = &points, .len = points.len } } });
    var old = animal(2);
    old.age = old.life;
    _ = try batch.add(old, .{});
    try batch.writeState(&out.writer);
    const start = out.written().len;
    std.mem.writeInt(u32, out.written()[32..36], 60, .little);
    k.stock.remove(0);
    for (1..61) |tick| {
        batch.begin(tick, dt);
        try words(&out.writer, @ptrCast(k.d_events.slice()));
        try words(&out.writer, @ptrCast(k.d_due.slice()));
        _ = try batch.walkRoutes(dt);
        try words(&out.writer, @ptrCast(k.d_events.slice()));
        if (tick == 1 or tick % 15 == 0) {
            for (0..2) |id| {
                try out.writer.writeInt(u32, @intCast(batch.plans[id].route.left()), .little);
                try out.writer.writeInt(u32, @intFromBool(k.footwork.items[id].active()), .little);
                try out.writer.writeStruct(k.dinoRow(id).*, .little);
            }
        }
    }
    return start;
}

test "detached replay checks event order, due times, turns, cursors and every physical field" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    const start = try capture(&out);
    const bytes = out.written();
    const report = try sim.verify(bytes, 0);
    try testing.expectEqual(0, report.bit_differences);
    try testing.expectEqual(2, report.needs);
    try testing.expectEqual(64, report.due);
    try testing.expectEqual(2, report.advanced);
    const due = start + 4 + 4 * 4;
    const moved = due + 4 + 2 * 4;
    const cursor = moved + 4 + 2 * 4;
    std.mem.swap([8]u8, bytes[start + 4 ..][0..8], bytes[start + 12 ..][0..8]);
    try testing.expectError(error.DinoEventMismatch, sim.verify(bytes, 0));
    std.mem.swap([8]u8, bytes[start + 4 ..][0..8], bytes[start + 12 ..][0..8]);
    for ([_]usize{ due + 8, moved + 8 }) |i| {
        bytes[i] ^= 1;
        try testing.expectError(error.DinoEventMismatch, sim.verify(bytes, 0));
        bytes[i] ^= 1;
    }
    bytes[cursor] ^= 1;
    try testing.expectError(error.DinoCursorMismatch, sim.verify(bytes, 0));
    bytes[cursor] ^= 1;
    bytes[cursor + 4] ^= 1;
    try testing.expectError(error.DinoTurnMismatch, sim.verify(bytes, 0));
    bytes[cursor + 4] ^= 1;
    const field = cursor + 8 + @offsetOf(an.Dino, "z") + 7;
    bytes[field] ^= 1;
    try testing.expectError(error.DinoRowMismatch, sim.verify(bytes, 0));
    bytes[field] ^= 1;
    try testing.expectError(error.EndOfStream, sim.DinoBatch.init(bytes[0 .. bytes.len - 1]));
    try testing.expectError(error.InvalidDinoHeader, sim.DinoBatch.restore(bytes));
    // Older DIN1 files omit both the food fields and the livestock block.
    const legacy_end = std.mem.indexOf(u8, bytes, "LIV1").? - 2 * 5 * 8;
    const legacy = try std.mem.concat(testing.allocator, u8, &.{ bytes[0..legacy_end], bytes[start..] });
    defer testing.allocator.free(legacy);
    legacy[36] &= ~@as(u8, 8);
    try testing.expectEqual(report, try sim.verify(legacy, 0));
    var batch = try sim.DinoBatch.init(legacy);
    defer batch.deinit();
    try testing.expectEqual(-1, batch.kernel.dinoRow(0).target);
    try testing.expectEqual(2, batch.plans[0].route.left());
}

test "herd routine: long shoulders steer clear of a walking neighbor before hip circles touch" {
    defer park.world.shutdown();
    try plainMap();
    var batch = try sim.DinoBatch.empty(&.{});
    defer batch.deinit();
    var large = animal(19);
    large.x = 16;
    large.z = 9;
    large.girth = 1.68;
    large.trunk_front = 6.20;
    large.trunk_back = 2.43;
    large.trunk_half = 0.75;
    large.walk = 2;
    var slow = animal(20);
    slow.x = 16;
    slow.z = 13.85;
    slow.girth = 1.09;
    slow.trunk_front = 2.86;
    slow.trunk_back = 1.36;
    slow.trunk_half = 0.75;
    slow.walk = 1.8;
    slow.speed = 1.8;
    const behind = try batch.add(large, .{});
    const ahead = try batch.add(slow, .{});
    batch.begin(1, dt);
    const k = batch.kernel;
    const release = k.dinoShy(behind, large.x, large.z, large.girth, @intCast(ahead));
    try testing.expectEqualDeep([2]f64{ 0, 0 }, release);
    const p = k.dinoShy(behind, large.x, large.z, large.girth, -1);
    const q = k.dinoShy(ahead, slow.x, slow.z, slow.girth, -1);
    try testing.expect(p[1] < -0.5 and @abs(p[0]) < 0.2);
    try testing.expectEqualDeep(release, q);
    // An unrelated lane, a dead animal and one being carried must not
    // push the moving animal sideways.
    const neighbor = k.dinoRow(ahead);
    // A worker may have moved and turned its neighbor already. Its
    // frozen position and facing must give exactly the serial response.
    k.dinoMove(0);
    neighbor.x += 3;
    neighbor.heading += 0.75;
    k.walking = true;
    try testing.expectEqualDeep(p, k.dinoShy(behind, large.x, large.z, large.girth, -1));
    k.walking = false;
    neighbor.heading = slow.heading;
    batch.begin(2, dt);
    try testing.expectEqualDeep(release, k.dinoShy(behind, large.x, large.z, large.girth, -1));
    neighbor.x = slow.x;
    neighbor.flags = sp.CARRIED;
    batch.begin(3, dt);
    try testing.expectEqualDeep(release, k.dinoShy(behind, large.x, large.z, large.girth, -1));
    neighbor.flags = sp.DEAD;
    batch.begin(4, dt);
    try testing.expectEqualDeep(release, k.dinoShy(behind, large.x, large.z, large.girth, -1));
}
