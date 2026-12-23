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
    k.grass().rain = 25;
    _ = k.eat(a, 0.125);
    k.grass().clock = 42.25;
    k.grass().rain = 30.5;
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
        k.grass().rain += dt;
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
    try testing.expectEqual(30.5, k.grass().rain);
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
    const header = std.mem.indexOf(u8, bytes, "LIV2").?;
    const kind = header + 56 + 8;
    const feeder = kind + 2 * (@sizeOf(an.StockKind) + 32);
    const patch = feeder + 2 * 24;
    const record = patch + 16;
    const row = record + 24;
    const route = row + @sizeOf(an.Stock);
    try bad(bytes, header - 40, u64, 0, error.InvalidDinoFood);
    try bad(bytes, header + 8, u32, 0xffffffff, error.InvalidStockHeader);
    try bad(bytes, header + 32, u64, 0xffffffffffffffff, error.InvalidStockHeader);
    try bad(bytes, header + 56, u64, @bitCast(@as(f64, -1)), error.InvalidStockHeader);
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

const Scene = @import("../dinosaurs/life_test.zig").Scene;
const birth = @import("stock_birth.zig");
const Hz = @import("../../integration/clock.zig").HZ;
const SF = an.SF;

fn advanceBands(b: *Batch, start: u64, seconds: u64) !void {
    const k = b.kernel;
    for (start * Hz..(start + seconds) * Hz) |tick| {
        park.world.get().tick = tick;
        k.buildIndex();
        if (tick % Hz == 0) try b.stock.bands.gather(b, &b.stock.next_band);
        try @import("../dinosaurs/hunting.zig").move(b, tick, dt);
    }
}

test "stock family: full goat and pig herds part, keep grazing apart and admit an isolated neighbor" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const k = b.kernel;
        const n: usize = if (kind == sp.GOAT) 16 else 10;
        for (0..n - 1) |i| _ = try birth.grown(b, kind, @intCast(56 + i % 4), @intCast(56 + i / 4));
        try advanceBands(b, 0, 4);
        const first = k.stockRow(0).band;
        try testing.expect(first > 0);
        for (0..n - 1) |i| try testing.expectEqual(first, k.stockRow(i).band);
        _ = try birth.grown(b, kind, 57, 57);
        try advanceBands(b, 4, 4);
        var second: f64 = 0;
        for (0..n) |i| {
            const a = k.stockRow(i);
            if (a.band != first) second = a.band;
        }
        try testing.expect(second > 0);
        try advanceBands(b, 8, 150);
        var same: usize = 0;
        var dx: f64 = 0;
        var dz: f64 = 0;
        for (0..n) |i| {
            const a = k.stockRow(i);
            try testing.expect(!a.has(SF.SF_DEAD) and (a.band == first or a.band == second));
            const sign: f64 = if (a.band == first) 1 else -1;
            same += @intFromBool(a.band == first);
            dx += sign * a.x;
            dz += sign * a.z;
        }
        try testing.expectEqual(n / 2, same);
        const gap = an.hyp(dx, dz) / @as(f64, @floatFromInt(n / 2));
        const spread = @import("stock_bands.zig").spread(k.stockRow(0));
        try testing.expect(gap > spread * 1.5);
        const at = park.world.get().map.cellOf(k.stockRow(0).x, k.stockRow(0).z);
        _ = try birth.grown(b, kind, @intCast(at.x), @intCast(at.z));
        k.stockRow(n).band = 9999;
        try advanceBands(b, 158, 3);
        try testing.expect(k.stockRow(n).band == k.stockRow(0).band);
    }
}

test "stock family: preserve a litter through a split and do not merge across a fence" {
    var p = try Scene.init(true);
    defer p.deinit();
    Scene.fence(40, 68);
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    for (0..11) |i| {
        _ = try birth.grown(b, sp.PIG, @intCast(42 + i), 53);
        k.stockRow(i).band = 15;
    }
    for (8..11) |i| {
        const young = k.stockRow(i);
        young.mother = 0;
        young.age = 0;
        young.growth = 0;
    }
    _ = try birth.grown(b, sp.PIG, 39, 53);
    k.stockRow(11).band = 27;
    try advanceBands(b, 0, 8);
    try testing.expect(k.stockRow(11).band == 27);
    try testing.expect(k.stockRow(0).band != k.stockRow(7).band);
    for (8..11) |i| {
        const young = k.stockRow(i);
        try testing.expect(young.band == k.stockRow(0).band and young.mother == 0);
        try testing.expect(an.hyp(young.x - k.stockRow(0).x, young.z - k.stockRow(0).z) < 5);
    }
}

test "stock family: a crowded feeder parts a thousand newcomers without mixing their living bands" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const n = 1000;
    for (0..n) |i| {
        var row = goat(@floatFromInt(i + 1));
        row.x = 101;
        row.z = 107;
        _ = try b.stock.add(row, .{});
    }
    k.buildIndex();
    try b.stock.bands.gather(b, &b.stock.next_band);
    var counts: [n + 1]usize = @splat(0);
    var total: usize = 0;
    for (0..n) |i| {
        const band: usize = @intFromFloat(k.stockRow(i).band);
        try testing.expect(band > 0 and band <= n);
        total += @intFromBool(counts[band] == 0);
        counts[band] += 1;
        try testing.expect(counts[band] <= 16);
    }
    try testing.expect(total >= 15);
}

test "stock family: both litters need food, nurse, resume after reload and wean or lose their mother" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(false);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        _ = try birth.grown(b, kind, 64, 7);
        _ = try birth.grown(b, kind, 64, 9);
        for (0..Hz) |_| try s.step();
        const band = b.kernel.stockRow(0).band;
        try testing.expect(band > 0 and b.kernel.stockRow(1).band == band);
        b.stock.social[0].breed_days = @import("stock_birth.zig").litter_days - 1e-5;
        for (0..Hz * 2) |_| {
            b.kernel.stockRow(0).hunger = 0.81;
            try s.step();
        }
        try testing.expectEqual(2, b.kernel.stock.used);
        b.kernel.stockRow(0).hunger = 0;
        for (0..Hz * 2) |_| try s.step();
        const young = b.kernel.stock.used - 2;
        if (kind == sp.GOAT) try testing.expect(young >= 1 and young <= 3) else try testing.expect(young >= 2 and young <= 5);
        try p.reload();
        const k = b.kernel;
        for (2..2 + young) |i| {
            const baby = k.stockRow(i);
            try testing.expect(baby.band == band and baby.mother == 0 and baby.growth < 1);
            try testing.expect(baby.hunger == 0 and baby.thirst == 0);
        }
        const kid = k.stockRow(2);
        kid.age = k.kinds[kind].mature;
        kid.growth = 0.999999;
        for (0..Hz * 2) |_| try s.step();
        try testing.expect(kid.growth == 1 and kid.mother == -1 and kid.thirst > 0);
        if (young > 1) {
            k.stockRow(0).age = k.stockRow(0).life;
            for (0..Hz * 2) |_| try s.step();
            try testing.expect(k.stockRow(0).has(SF.SF_DEAD));
            const orphan = k.stockRow(3);
            try testing.expect(orphan.growth < 1 and orphan.mother == -1 and orphan.thirst > 0);
        }
    }
}

const bout = @import("stock_bout.zig");
fn challenge(b: *Batch, hill: bool) !void {
    const k = b.kernel;
    for (0..2) |i| {
        _ = try birth.grown(b, sp.GOAT, 64, @intCast(@as(usize, if (hill) 7 else 48) + i));
        const billy = k.stockRow(i);
        billy.put(SF.SF_MALE, true);
        billy.state = an.ST.ST_GRAZE;
        billy.band = 1;
        billy.heading = if (i == 0) 0 else std.math.pi;
        billy.pheading = billy.heading;
    }
    k.buildIndex();
    var rng = park.rng.at(9999, 1, 3, 2);
    try testing.expect(bout.offer(b, 0, &rng));
    try testing.expectEqual(1, b.stock.social[0].opponent);
    try testing.expectEqual(0, b.stock.social[1].opponent);
    try testing.expectEqual(0, b.stock.social[0].wins + b.stock.social[1].wins);
    try testing.expect(b.stock.social[0].rest >= 6 and b.stock.social[0].rest <= 12);
}

test "stock bout: a pair backs away, charges and stops at horn contact, settles once and cools off" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    try challenge(b, false);
    const k = b.kernel;
    const a = k.stockRow(0);
    const rival = k.stockRow(1);
    var largest: f64 = 0;
    var closest: f64 = std.math.inf(f64);
    var charges: usize = 0;
    var clashes: usize = 0;
    var running = false;
    const rounds: usize = @intFromFloat(b.stock.social[0].rest / 3);
    while (s.time.tick < 15 * Hz and a.state == an.ST.ST_BUTT) {
        try s.step();
        const dist = an.hyp(a.x - rival.x, a.z - rival.z);
        largest = @max(largest, dist);
        closest = @min(closest, dist);
        if (a.has(SF.SF_RUSHING)) {
            try testing.expect(a.has(SF.SF_HEAD_DOWN) and rival.has(SF.SF_HEAD_DOWN));
            charges += @intFromBool(!running);
            running = true;
        } else if (running) {
            running = false;
            if (dist < 1.45 and a.speed == 0 and rival.speed == 0) clashes += 1;
        }
    }
    // Both walkers stop within half a metre of the 3.8 m stance.
    try testing.expect(largest > 2.7 and closest < 1.45 and closest > 0.25);
    try testing.expectEqual(rounds, charges);
    try testing.expectEqual(rounds, clashes);
    try testing.expectEqual(1, b.stock.social[0].wins + b.stock.social[1].wins);
    try testing.expect(b.stock.social[0].tussle_cool > 160 and b.stock.social[1].tussle_cool > 160);
    try testing.expect(b.stock.social[0].opponent == -1 and b.stock.social[1].opponent == -1);
    var rng = park.rng.at(100, 1, 2, 3);
    try testing.expect(!bout.offer(b, 0, &rng));
}

test "stock bout: a mid-charge save resumes with the same partner, an alarm cancels and old solo poses clear" {
    var p = try Scene.init(false);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    try challenge(b, true);
    for (0..3 * Hz) |_| {
        try s.step();
        if (b.kernel.stockRow(0).has(SF.SF_RUSHING)) break;
    } else return error.MissedCharge;
    const remaining = b.stock.social[1].rest;
    try p.reload();
    const k = b.kernel;
    try testing.expect(k.stockRow(0).has(SF.SF_RUSHING));
    try testing.expectEqual(remaining, b.stock.social[1].rest);
    try testing.expectEqual(1, b.stock.social[0].opponent);
    try testing.expectEqual(0, b.stock.social[1].opponent);
    k.stockRow(0).scare_t = 2;
    try s.step();
    for (0..2) |i| {
        try testing.expect(k.stockRow(i).state != an.ST.ST_BUTT and !k.stockRow(i).has(SF.SF_RUSHING));
        try testing.expectEqual(0, b.stock.social[i].wins);
        try testing.expectEqual(-1, b.stock.social[i].opponent);
    }
    // Earlier saves could store an unpaired three-second pose.
    k.stockRow(1).state = an.ST.ST_BUTT;
    b.stock.social[1].rest = 3;
    try p.reload();
    try s.step();
    try testing.expect(b.kernel.stockRow(1).state != an.ST.ST_BUTT);
    try testing.expectEqual(0, b.stock.social[1].rest);
}

test "stock bout: removal distinguishes a goat rival from a pig's attacker with the same row" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    try challenge(b, false);
    const hunter_id = try p.founder("deinonychus", 52, 54, null);
    try testing.expectEqual(0, hunter_id.index);
    _ = try birth.grown(b, sp.PIG, 53, 54);
    b.stock.social[2].opponent = 0;
    try b.remove(0);
    try testing.expectEqual(-1, b.stock.social[2].opponent);
    try testing.expectEqual(0, b.stock.social[1].opponent);
    b.stock.social[2].opponent = 0;
    try b.stock.remove(0);
    _ = try birth.grown(b, sp.GOAT, 54, 54);
    try testing.expectEqual(0, b.stock.social[2].opponent);
    try testing.expectEqual(-1, b.stock.social[1].opponent);
    try testing.expectEqual(-1, b.stock.social[0].opponent);
    bout.step(b, 1, 4);
    try testing.expect(b.kernel.stockRow(1).state == an.ST.ST_GRAZE and b.stock.social[1].wins == 0);
}

test "stock bout: a defending pig preserves its dinosaur target through reload and ignores a reused stock slot" {
    var p = try Scene.init(false);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const foe = try p.founder("deinonychus", 64, 7, null);
    _ = try birth.grown(b, sp.PIG, 64, 9);
    _ = try birth.grown(b, sp.PIG, 64, 9);
    b.stock.social[1].opponent = @intCast(foe.index);
    b.kernel.stockRow(1).state = an.ST.ST_DEFEND;
    try p.reload();
    try testing.expectEqual(@as(i32, @intCast(foe.index)), b.stock.social[1].opponent);
    try b.stock.remove(0);
    _ = try birth.grown(b, sp.GOAT, 64, 9);
    try testing.expectEqual(@as(i32, @intCast(foe.index)), b.stock.social[1].opponent);
    try b.remove(foe.index);
    try testing.expectEqual(-1, b.stock.social[1].opponent);
}

test {
    _ = @import("stock_traffic_test.zig");
}

test {
    _ = @import("stock_day_test.zig");
    _ = @import("refuge_test.zig");
}

test "a herd saved before grass had its own clock keeps what has grown" {
    defer park.world.shutdown();
    try plainMap();
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    var left: f64 = 0;
    {
        var batch = try pastureBatch();
        defer batch.deinit();
        const grass = batch.kernel.grass();
        grass.rain = grass.clock;
        left = grass.grown(&park.world.get().map, 4);
        try batch.writeState(&out.writer);
    }
    const bytes = out.written();
    const header = std.mem.indexOf(u8, bytes, "LIV2").?;
    const old = try std.mem.concat(testing.allocator, u8, &.{ bytes[0 .. header + 3], "1", bytes[header + 4 .. header + 56], bytes[header + 64 ..] });
    defer testing.allocator.free(old);
    var restored = try Batch.restore(old);
    defer restored.deinit();
    const grass = restored.kernel.grass();
    try testing.expectEqual(grass.clock, grass.rain);
    try testing.expectEqual(left, grass.grown(&park.world.get().map, 4));
}

test "grass grows back over the rainy season's days and not in the dry season" {
    defer park.world.shutdown();
    try plainMap();
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    const k = batch.kernel;
    const g = an.Ground.now();
    const weather = @import("../../world/weather.zig");
    const hz = @import("../../integration/clock.zig").HZ;
    k.tune.Game_DAY_LENGTH = 480;
    for ([_]bool{ false, true }) |reserve| {
        k.env.reserve = reserve;
        const day: u64 = if (reserve) 720 * hz else 480 * hz;
        k.pasture.wipe();
        k.pasture.rain = 0;
        k.pasture.regrow = 12 * 480;
        try testing.expectEqual(1, k.grass().graze(g, 8, 8, 1));
        // Ten steps a day, each worth a tenth of it.
        for (0..240) |i| {
            try @import("../dinosaurs/hunting.zig").move(&batch, i * day / 10, @as(f64, @floatFromInt(day)) / 10 / hz);
            if (i == 59) try testing.expectApproxEqAbs(0.5, k.grass().at(g, 8, 8), 1e-6);
            if (i == 119) {
                try testing.expectApproxEqAbs(1, k.grass().at(g, 8, 8), 1e-6);
                _ = k.grass().graze(g, 8, 8, 0.75);
            }
        }
        try testing.expectApproxEqAbs(0.25, k.grass().at(g, 8, 8), 1e-6);
        try testing.expect(!weather.rainy(12 * 480 * hz, 480 * hz) and weather.rainy(24 * 480 * hz, 480 * hz));
    }
}
