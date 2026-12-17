//! A goat and a pig can occupy the same slot at different times. Neither
//! their family nor an interested hunter should mistake one for the other.
const std = @import("std");
const testing = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const plainMap = @import("../dinosaurs/dino_test.zig").plainMap;
const bad = @import("../dinosaurs/dino_test.zig").corrupt;
const dt = @import("../../integration/clock.zig").TICK;

fn goat(number: f64) an.Stock {
    var row = an.defaultStock();
    row.number = number;
    row.life = 25;
    row.x = 7;
    row.z = 9;
    return row;
}

fn hunter(id: f64) an.Dino {
    var row = an.defaultDino();
    row.number = 1;
    row.target = id;
    row.flags = sp.CARNIVORE | sp.AFTER_STOCK;
    row.x = 21;
    row.z = 23;
    return row;
}

test "livestock holes, family links, hunter targets and carcasses survive until removal" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    {
        var batch = try Batch.empty(&.{});
        defer batch.deinit();
        const stock = &batch.stock;
        _ = try stock.add(goat(1), .{ .meat_kg = 45 });
        _ = try stock.add(goat(2), .{});
        var kid = goat(3);
        kid.mother = 0;
        kid.growth = 0.25;
        _ = try stock.add(kid, .{});
        var pig = goat(4);
        pig.kind = sp.PIG;
        pig.health = 0;
        pig.put(an.SF.SF_DEAD, true);
        _ = try stock.add(pig, .{ .meat_kg = 16.75, .dead_s = 21.125 });
        _ = try stock.add(goat(5), .{});
        _ = try batch.add(hunter(0), .{ .mass_kg = 1700, .food_kg = 55.5, .attack = 42 });
        try stock.remove(4);
        try stock.remove(1);
        try testing.expectError(error.InvalidStockId, stock.remove(4));
        try testing.expectError(error.InvalidDinoTarget, batch.add(hunter(1), .{}));
        try batch.writeState(&out.writer);
    }
    var batch = try Batch.restore(out.written());
    defer batch.deinit();
    const k = batch.kernel;
    try testing.expectEqual(5, batch.stock.slots);
    try testing.expectEqual(3, k.stock.used);
    try testing.expectEqual(0, k.dinoRow(0).target);
    try testing.expectEqual(1700, batch.plans[0].mass_kg);
    try testing.expectEqual(55.5, batch.plans[0].food_kg);
    try testing.expectEqual(42, batch.plans[0].attack);
    try testing.expectEqual(0, k.stockRow(2).mother);
    try testing.expect(k.stockRow(3).has(an.SF.SF_DEAD));
    try testing.expectEqual(sp.PIG, @as(u32, @intFromFloat(k.stockRow(3).kind)));
    try testing.expectEqual(16.75, batch.stock.extra[3].meat_kg);
    try testing.expectEqual(21.125, batch.stock.extra[3].dead_s);
    try batch.stock.remove(0);
    var invalid = goat(6);
    invalid.mother = 0;
    try testing.expectError(error.InvalidStockMother, batch.stock.add(invalid, .{}));
    for ([_]usize{ 0, 1, 4, 5 }) |id| try testing.expectEqual(id, try batch.stock.add(goat(6), .{}));
    try testing.expectEqual(0, batch.stock.extra[0].meat_kg);
    try testing.expectEqual(-1, k.stockRow(2).mother);
    try testing.expectEqual(-1, k.dinoRow(0).target);
    try testing.expect(!k.dinoRow(0).has(sp.AFTER_STOCK));
    try testing.expect(k.dinoRow(0).has(sp.CARNIVORE));
}

fn pastureBatch() !Batch {
    var batch = try Batch.empty(&.{});
    errdefer batch.deinit();
    const s = &batch.stock;
    const k = batch.kernel;
    k.steps = 320;
    k.tune.Stock_ROUTE_MOST = 160;
    k.kinds[sp.GOAT] = .{ .mature = 3, .walk = 1, .run = 5, .eat = 0.75, .alarm = 18 };
    s.kinds[sp.GOAT] = .{ .meat_kg = 45, .hp = 40, .life_min = 24, .life_max = 36 };
    s.acc = 0.375;
    s.counter = 174;
    try s.setFeeders(&.{
        .{ .cell = 17, .low = 2, .high = 6, .paused = true, .left_s = 4.75 },
        .{ .cell = -1, .on = false },
    });
    var row = goat(149);
    row.hunger = 0.8;
    _ = try s.add(row, .{ .meat_kg = 45 });
    const a = k.stockRow(0);
    k.grass().clock = 25;
    _ = k.eat(a, 0.125);
    k.grass().clock = 42.25;
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
    try testing.expectEqual(1, k.headFor(0, a, 27, 9, false));
    try testing.expect(k.setRoute(0, a, &.{ 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77 }));
    try testing.expect(k.routes.items[0].at > 0);
    return batch;
}

fn advance(batch: *Batch, out: *std.Io.Writer) !void {
    const k = batch.kernel;
    for (1..61) |tick| {
        batch.begin(tick, dt);
        k.grass().clock += dt;
        k.stockSense(dt);
        _ = k.eat(k.stockRow(0), dt / k.tune.Game_DAY_LENGTH);
        k.stockMove(dt);
        if (tick % 15 == 0) try batch.writeState(out);
    }
    try testing.expectEqual(380, k.steps);
    try testing.expect(k.stockRow(0).x > 7);
    try testing.expect(k.stockRow(0).px < k.stockRow(0).x);
}

test "native goal, route suffix, patch times and feeder controls resume exactly" {
    defer park.world.shutdown();
    try plainMap();
    var saved = std.Io.Writer.Allocating.init(testing.allocator);
    defer saved.deinit();
    var original = std.Io.Writer.Allocating.init(testing.allocator);
    defer original.deinit();
    var remaining: usize = 0;
    {
        var batch = try pastureBatch();
        defer batch.deinit();
        remaining = batch.kernel.routes.items[0].left();
        try batch.writeState(&saved.writer);
        try advance(&batch, &original.writer);
    }
    var restored = try Batch.restore(saved.written());
    defer restored.deinit();
    @memset(saved.written(), 0);
    const k = restored.kernel;
    const stock = &restored.stock;
    try testing.expectEqual(remaining, k.routes.items[0].left());
    try testing.expectEqual(0, k.routes.items[0].at);
    try testing.expectEqual(174, stock.counter);
    try testing.expectEqual(0.375, stock.acc);
    try testing.expectEqual(320, k.steps);
    try testing.expectEqual(42.25, k.grass().clock);
    try testing.expectEqual(25, k.grass().then[4]);
    try testing.expectEqual(1 - 0.125 * 0.75, k.grass().left[4]);
    try testing.expectEqual(0.75, k.kinds[sp.GOAT].eat);
    try testing.expectEqual(40, stock.kinds[sp.GOAT].hp);
    try testing.expect(stock.feeders[0].on and stock.feeders[0].paused and !stock.feeders[1].on);
    try testing.expectEqual(4.75, stock.feeders[0].left_s);
    try testing.expectEqual(6, stock.feeders[0].high);
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try advance(&restored, &actual.writer);
    try testing.expectEqualSlices(u8, original.written(), actual.written());
}

test "invalid livestock, diet and pasture records cannot leave a partial park" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    {
        var batch = try pastureBatch();
        defer batch.deinit();
        _ = try batch.add(hunter(0), .{});
        try batch.writeState(&out.writer);
    }
    const bytes = out.written();
    const header = std.mem.indexOf(u8, bytes, "LIV1").?;
    const kind = header + 56;
    const feeder = kind + 2 * (@sizeOf(an.StockKind) + 32);
    const patch = feeder + 2 * 24;
    const record = patch + 16;
    const row = record + 24;
    const route = row + @sizeOf(an.Stock);
    try bad(bytes, header - 40, u64, 0, error.InvalidDinoFood);
    try bad(bytes, header + 8, u32, 0xffffffff, error.InvalidStockHeader);
    try bad(bytes, header + 32, u64, 0xffffffffffffffff, error.InvalidStockHeader);
    try bad(bytes, kind + @offsetOf(an.StockKind, "mature"), u64, 0, error.InvalidStockKind);
    try bad(bytes, feeder + 12, u32, 8, error.InvalidStockFeeder);
    try bad(bytes, patch, u32, 0xffffffff, error.InvalidPasture);
    try bad(bytes, patch + 8, u64, @bitCast(@as(f64, 500)), error.InvalidPasture);
    try bad(bytes, record, u32, 1, error.InvalidStockId);
    try bad(bytes, record + 4, u32, 0xffffffff, error.InvalidStockRoute);
    try bad(bytes, row + @offsetOf(an.Stock, "kind"), u64, 0, error.InvalidStockField);
    try bad(bytes, row + @offsetOf(an.Stock, "mother"), u64, 0, error.InvalidStockMother);
    try bad(bytes, row + @offsetOf(an.Stock, "x"), u64, @bitCast(std.math.nan(f64)), error.InvalidStockField);
    try bad(bytes, route, u32, @bitCast(std.math.inf(f32)), error.InvalidStockRoute);
    var restored = try Batch.restore(bytes);
    defer restored.deinit();
    try testing.expectEqual(1, restored.kernel.stock.used);
}
