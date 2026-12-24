//! Real stock rows share a finite supply of food with hunting dinosaurs.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const dinos = @import("dinos.zig");
const Batch = dinos.DinoBatch;
const an = park.animals;
const sp = park.spatial;
const map = park.map;
const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;
const fixture = @import("behavior_test.zig");
const run = fixture.run;
const side = fixture.side;

fn paddock() !Batch {
    _ = try fixture.exhibit();
    const batch = try Batch.empty(&.{});
    const kernel = batch.kernel;
    kernel.tune.Stock_WATER_REACH = 240;
    kernel.tune.Stock_ROUTE_MOST = 64;
    kernel.tune.Stock_YOUNG_SIZE = 0.4;
    kernel.tune.Dinosaur_STALK_PACE = 0.85;
    kernel.tune.Dinosaur_STALK_SEEN = 0.55;
    kernel.kinds[sp.GOAT] = .{ .walk = 1, .run = 3.5, .mature = 3, .alarm = 14 };
    return batch;
}

fn hunter(batch: *Batch, x: i32, z: i32) !usize {
    var d = fixture.at(x, z);
    d.number = @floatFromInt(batch.slots + 1);
    d.flags = sp.CARNIVORE;
    d.hunger = 0.8;
    d.walk = 4;
    d.run = 8;
    d.thirst_rate = 0;
    return batch.add(d, .{ .attack = 80, .food_kg = 100 });
}

fn goat(x: i32, z: i32) an.Stock {
    const at = fixture.at(x, z);
    var a = an.defaultStock();
    a.number = 17;
    a.life = 30;
    a.x = at.x;
    a.z = at.z;
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
    return a;
}

test "stalk, run, catch and finish a small meal identically across a mid-chase checkpoint" {
    defer park.world.shutdown();
    var saved = std.Io.Writer.Allocating.init(testing.allocator);
    defer saved.deinit();
    var expected = std.Io.Writer.Allocating.init(testing.allocator);
    defer expected.deinit();
    const first = 18;
    const rest = 450;
    var total: ai.Stats = .{};
    {
        var batch = try paddock();
        defer batch.deinit();
        const id = try hunter(&batch, 1, 4);
        batch.stock.kinds[sp.GOAT] = .{ .meat_kg = 15, .hp = 40 };
        const target = try batch.stock.add(goat(13, 4), .{});
        const a = batch.kernel.stockRow(target);
        const d = batch.kernel.dinoRow(id);
        const start = try run(&batch, first);
        try equal(1, start.hunts);
        try expect(d.has(sp.STALKING) and d.target == 0 and d.go == an.GO.GO_STALK);
        try batch.writeState(&saved.writer);

        var ran = false;
        var fled = false;
        for (0..rest) |_| {
            total.add(try run(&batch, 1));
            ran = ran or d.go == an.GO.GO_RUN | an.GO.GO_SPRINT;
            if (batch.kernel.s_live[target] != 0 and a.state == an.ST.ST_FLEE and a.speed > 0) fled = true;
        }
        try expect(ran and fled);
        try equal(1, total.kills);
        try equal(1, total.meals);
        try equal(1, total.meat_meals);
        try equal(0, batch.kernel.stock.used);
        try expect(d.target == -1 and d.hunger > 0.65 and d.hunger < 0.75);
        try batch.writeState(&expected.writer);
    }

    park.world.get().tick = first;
    var batch = try Batch.restore(saved.written());
    defer batch.deinit();
    try equal(total, try run(&batch, rest));
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try batch.writeState(&actual.writer);
    try testing.expectEqualSlices(u8, expected.written(), actual.written());
}

test "two scavengers share the fallen dinosaur before touching stock and cannot double-spend meat" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    var dying = fixture.at(10, 8);
    dying.age = 10;
    dying.life = 10;
    const body = try batch.add(dying, .{ .mass_kg = 1 });
    const left = try hunter(&batch, 9, 8);
    const right = try hunter(&batch, 11, 8);
    var dead = goat(9, 8);
    dead.put(an.SF.SF_DEAD, true);
    const stock = try batch.stock.add(dead, .{ .meat_kg = 8 });
    _ = try batch.stock.add(goat(11, 8), .{});
    const first = try run(&batch, 1);
    try equal(1, first.deaths);
    try equal(0, first.hunts);
    try equal(0.5, batch.plans[body].meat_kg);
    const one = batch.kernel.dinoRow(left);
    const two = batch.kernel.dinoRow(right);
    one.heading = std.math.pi / 2.0;
    two.heading = -std.math.pi / 2.0;
    try expect(one.skip == 0 and two.skip == 0 and one.target == -1 and two.target == -1);
    const total = try run(&batch, 3);
    try equal(2, total.meat_meals);
    try equal(0, batch.plans[body].meat_kg);
    try equal(8, batch.stock.extra[stock].meat_kg);
    const hungry = 0.8 + 4 * @import("../../integration/clock.zig").TICK / batch.kernel.tune.Game_DAY_LENGTH;
    try testing.expectApproxEqAbs(0.5, 100 * (2 * hungry - one.hunger - two.hunger), 1e-8);
    const later = try run(&batch, 16);
    try equal(0, later.kills);
    try expect(later.meat_meals > 0 and batch.stock.extra[stock].meat_kg < 8);
}

test "a nearby goat behind a fence takes no damage and the hunter abandons an isolated target" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    const m = &park.world.get().map;
    try expect(m.setEdge(1, 8 * (side + 1) + 8, map.FENCE_HIGH));
    const id = try hunter(&batch, 7, 8);
    const target = try batch.stock.add(goat(8, 8), .{});
    const before = try run(&batch, 1);
    try equal(1, before.hunts);
    try equal(1, batch.kernel.stockRow(target).health);
    for (0..side) |z| {
        if (z != 8) try expect(m.setEdge(1, @intCast(z * (side + 1) + 8), map.FENCE_HIGH));
    }
    const after = try run(&batch, 450);
    try equal(0, after.meals + after.hunts + after.kills);
    const d = batch.kernel.dinoRow(id);
    try expect(d.target == -1 and d.hunger > 0.8 and d.x < 16);
    try expect(batch.kernel.stockRow(target).x >= 16 and batch.kernel.stockRow(target).health == 1);
}

test "a switched feeder pauses at capacity, waits after a loss, and cannot release onto closed ground" {
    defer park.world.shutdown();
    var saved = std.Io.Writer.Allocating.init(testing.allocator);
    defer saved.deinit();
    {
        var batch = try paddock();
        defer batch.deinit();
        const cell = 4 * side + 10;
        try batch.stock.setFeeders(&.{
            .{ .cell = cell, .low = 0, .high = 1, .lot = 67 },
            .{ .cell = cell + 1, .on = false },
            .{ .cell = 8 * side + 4 }, // built
            .{ .cell = -1 }, // no release side
        });
        batch.stock.acc = 0.95;
        try equal(1, (try run(&batch, 1)).releases);
        const f = &batch.stock.feeders[0];
        try equal(120, f.left_s);
        try equal(0, (try run(&batch, 17)).releases);
        try expect(f.paused and f.left_s == 8);
        try equal(1, batch.kernel.stock.used);
        try batch.stock.remove(0);
        f.on = false;
        try equal(0, (try run(&batch, 170)).releases);
        try expect(!f.paused and f.left_s == 8);
        f.on = true;
        try equal(0, (try run(&batch, 90)).releases);
        try equal(1, (try run(&batch, 60)).releases);
        try equal(2, batch.stock.counter);
        try equal(1, batch.kernel.stock.used);
        try equal(2, batch.kernel.stockRow(0).number);
        try equal(67, batch.stock.social[0].source_lot);
        try batch.writeState(&saved.writer);
    }
    var restored = try Batch.restore(saved.written());
    defer restored.deinit();
    try equal(67, restored.stock.social[0].source_lot);
}

test "a goat routes to water around a fence and spends real pasture once hydrated" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    const k = batch.kernel;
    k.tune.Stock_MEAL_DAYS = 0.03;
    const m = &park.world.get().map;
    for (7..10) |z| try expect(m.setEdge(1, @intCast(z * (side + 1) + 10), map.FENCE_HIGH));
    var row = goat(8, 8);
    row.hunger = 0.6;
    row.thirst = 0.8;
    const id = try batch.stock.add(row, .{});
    const a = k.stockRow(id);
    _ = try run(&batch, 1);
    try expect(a.state == an.ST.ST_WATER and !k.routes.items[id].empty());
    for (0..1000) |_| {
        const before = m.cellOf(a.x, a.z);
        _ = try run(&batch, 1);
        const after = m.cellOf(a.x, a.z);
        try expect(m.mayStep(before.x, before.z, after.x, after.z));
    }
    try expect(a.thirst < 0.1 and a.hunger < 0.4);
    try expect(std.mem.min(f32, k.grass().left) < 0.8);
}

test "starvation reduces available stock meat, and both kinds of carcass spoil" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    batch.stock.kinds[sp.GOAT].meat_kg = 45;
    var row = goat(5, 5);
    row.hunger = 1;
    row.health = 0.0001;
    const id = try batch.stock.add(row, .{});
    batch.stock.bodies[id].flesh = 0; // it has lived off its fat already
    const a = batch.kernel.stockRow(id);
    _ = try run(&batch, 1);
    try expect(a.has(an.SF.SF_DEAD));
    try equal(27, batch.stock.extra[id].meat_kg);
    batch.stock.extra[id].dead_s = 239.95;

    var carcass = fixture.at(7, 5);
    carcass.flags = sp.DEAD;
    carcass.state = 10;
    const body = try batch.add(carcass, .{ .meat_kg = 500, .dead_s = 359.95 });
    _ = try run(&batch, 16);
    try equal(0, batch.kernel.stock.used);
    try equal(0, batch.plans[body].meat_kg);
    _ = try hunter(&batch, 7, 6);
    try equal(0, (try run(&batch, 60)).meals);
}

test "severe thirst breaks off a chase only when thirst is also above hunger" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    const id = try hunter(&batch, 12, 8);
    _ = try batch.stock.add(goat(1, 3), .{});
    try equal(1, (try run(&batch, 1)).hunts);
    const d = batch.kernel.dinoRow(id);
    try expect(d.has(sp.AFTER_STOCK) and d.target == 0);
    d.hunger = 1;
    d.thirst = 0.9;
    batch.plans[id].think = 0;
    _ = try run(&batch, 1);
    try expect(d.has(sp.AFTER_STOCK) and d.target == 0);
    d.hunger = 0.8;
    d.thirst = 0.9;
    batch.plans[id].think = 0;
    _ = try run(&batch, 1);
    try expect(!d.has(sp.AFTER_STOCK | sp.STALKING) and d.target == -1 and d.go == 0);
    try equal(1, (try run(&batch, 700)).drinks);
    try expect(d.thirst < 0.3);
}

test "a spent chase leaves time to recover but a carcass can still feed the hunter" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    const id = try hunter(&batch, 1, 4);
    const stock = try batch.stock.add(goat(13, 4), .{});
    try equal(1, (try run(&batch, 1)).hunts);
    const d = batch.kernel.dinoRow(id);
    const p = &batch.plans[id];
    try expect(d.has(sp.STALKING));
    p.timer = 32.1;
    _ = try run(&batch, 1);
    try expect(d.has(sp.STALKING) and p.timer > 32.1 and d.hunt_rest == 0);
    batch.kernel.stockRow(stock).state = an.ST.ST_FLEE;
    _ = try run(&batch, 1);
    try expect(!d.has(sp.STALKING) and p.timer == 0 and d.target == 0);
    p.timer = 31.6;
    _ = try run(&batch, 1);
    try expect(!d.has(sp.STALKING) and p.timer > 31.6 and d.target == 0);
    p.timer = 32;
    p.spent = 1; // and out of breath
    _ = try run(&batch, 1);
    try expect(d.hunt_rest > 44.9 and d.target == -1 and p.route.empty());
    try equal(0, (try run(&batch, 50)).hunts);
    try expect(d.hunt_rest > 0 and d.hunt_rest < 45);

    var carrion = goat(1, 4);
    carrion.put(an.SF.SF_DEAD, true);
    _ = try batch.stock.add(carrion, .{ .meat_kg = 15 });
    p.think = 0;
    try equal(1, (try run(&batch, 60)).meat_meals);
    try expect(d.hunt_rest > 0);
}

test "a second hunter stops alarming the herd as soon as its quarry falls" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    const first = try hunter(&batch, 12, 4);
    const second = try hunter(&batch, 1, 4);
    batch.stock.kinds[sp.GOAT] = .{ .meat_kg = 45, .hp = 40 };
    _ = try batch.stock.add(goat(13, 4), .{});
    try equal(2, (try run(&batch, 1)).hunts);
    const follower = batch.kernel.dinoRow(second);
    // The first hunter was already running. A second hunter joins
    // the same rush rather than creeping up on warned prey.
    try expect(!follower.has(sp.STALKING) and follower.has(sp.AFTER_STOCK));
    try equal(0, follower.target);
    try equal(@backingInt(ai.State.hunt), follower.state);
    for (0..45) |_| {
        if ((try run(&batch, 1)).kills != 0) break;
    }
    try expect(batch.kernel.stockRow(0).has(an.SF.SF_DEAD));
    try expect(follower.state == @backingInt(ai.State.to_food) and follower.go == 0);
    // It stands at the carcass and starts on it once it has come round.
    const killer = batch.kernel.dinoRow(first);
    for (0..30) |_| {
        if (killer.state == @backingInt(ai.State.eat)) break;
        const before = killer.heading;
        _ = try run(&batch, 1);
        try expect(@abs(park.map.wrapPi(killer.heading - before)) < 0.25);
    }
    try expect(killer.state == @backingInt(ai.State.eat));
    try expect(follower.target == 0 and !follower.has(sp.STALKING));
}

test "the livestock ceiling counts living rows and is shared by all open feeders" {
    defer park.world.shutdown();
    var batch = try paddock();
    defer batch.deinit();
    try batch.stock.setFeeders(&.{ .{ .cell = 10 }, .{ .cell = 11 } });
    for (1..1000) |number| {
        var a = goat(9, 4);
        a.number = @floatFromInt(number);
        _ = try batch.stock.add(a, .{});
    }
    batch.stock.counter = 999;
    const supply = @import("hunting.zig").supply;
    try equal(1, try supply(&batch, 1, 1));
    try equal(1000, batch.kernel.stock.used);
    try equal(0, try supply(&batch, 2, 1));
    batch.kernel.stockRow(0).put(an.SF.SF_DEAD, true);
    batch.stock.extra[0].meat_kg = 45;
    try equal(1, try supply(&batch, 3, 1));
    try equal(1001, batch.kernel.stock.used);
    try equal(1001, batch.stock.counter);
}

test "reserve hunters go to a carcass before living prey and take whichever prey is nearest" {
    const select = @import("hunting_select.zig");
    const Species = @import("ecology.zig").SpeciesId;
    defer park.world.shutdown();
    var data = try @import("../../integration/catalog.zig").Catalog.defaults(testing.allocator);
    defer data.deinit();
    const width = 64;
    _ = try fixture.habitat(width);
    var b = try Batch.empty(&.{});
    b.kernel.kinds[sp.GOAT] = .{ .walk = 1, .run = 3.5, .mature = 3, .alarm = 14 };
    b.kernel.kinds[sp.PIG] = b.kernel.kinds[sp.GOAT];
    defer b.deinit();
    const k = b.kernel;
    k.env.reserve = true;
    b.ecology.species = data.data().species;
    const id = try hunter(&b, 2, 4);
    var quarry: u8 = undefined;
    for (b.ecology.species, 0..) |species, i| switch (Species.of(species.id)) {
        .deinonychus => b.plans[id].wild = .{ .kind = .deinonychus, .species = @intCast(i) },
        .thescelosaurus => quarry = @intCast(i),
        else => {},
    };
    b.plans[id].food_kg = 15;
    for (0..10) |i| {
        var d = fixture.at(52, @intCast(i + 2));
        d.number = @floatFromInt(i + 2);
        _ = try b.add(d, .{ .wild = .{ .species = quarry, .kind = .thescelosaurus } });
    }
    for (0..11) |i| {
        var stock = goat(4, 4);
        stock.kind = if (i == 0) sp.PIG else sp.GOAT;
        stock.number = @floatFromInt(100 + i);
        _ = try b.stock.add(stock, .{});
    }
    // A carcass 100 m away draws a hunter that is only peckish. Living
    // prey as far off does not, until it is properly hungry.
    b.begin(1, @import("../../integration/clock.zig").TICK);
    const region = k.dino_region.items[id];
    k.dinoRow(id).hunger = 0.35;
    try equal(null, select.scent(&b, id, region));
    k.dinoRow(5).health = 0;
    k.dinoRow(5).flags = sp.DEAD;
    b.plans[5].meat_kg = 100;
    k.buildIndex();
    try equal(6 * width + 52, select.scent(&b, id, region).?);
    k.dinoRow(id).hunger = 0.7;
    try equal(6 * width + 52, select.scent(&b, id, region).?);
    k.dinoRow(5).flags = 0;
    k.dinoRow(5).health = 1;
    for (1..11) |i| k.dinoRow(i).x = fixture.at(11, 4).x;
    b.begin(2, @import("../../integration/clock.zig").TICK);
    var turn = ai.Turn{ .batch = &b };
    var r = ai.Routine.init(&turn, id, k.dino_region.items[id], 1);
    r.d.hunger = 0.35;

    // The only pig stands nearest and is taken like any other prey.
    const nearest = select.pick(&b, r.d, r.plan, r.region).?;
    try equal(.alive, nearest.kind);
    try equal(0, nearest.row);
    k.stockRow(0).put(an.SF.SF_DEAD, true);
    b.stock.extra[0].meat_kg = 10;
    try equal(.livestock, select.pick(&b, r.d, r.plan, r.region).?.kind);
}
