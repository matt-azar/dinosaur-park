//! What crowds do to small ponds: `drinking.zig` and `waterside.zig`.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const ai = @import("behavior.zig");
const drinking = @import("drinking.zig");
const memory = @import("memory.zig");
const needs = @import("needs.zig");
const waterside = @import("waterside.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;
const side = 128;

/// A flat field with a pond of 2 by 2 cells and one of 10 by 10, each with
/// a meter of water.
const Field = struct {
    p: Scene,

    const small: f64 = 100;
    const big: f64 = 200;

    fn init() !Field {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const m = &park.world.get().map;
        const a = park.storage.host.allocator;
        a.free(m.lake);
        a.free(m.lakes);
        m.lake = try a.alloc(u16, side * side);
        @memset(m.lake, 0);
        m.lakes = try a.alloc(park.map.Lake, 2);
        for ([_]usize{ 50, 100 }, [_]usize{ 2, 10 }, 0..) |x0, w, id| {
            m.lakes[id] = .{ .first = @intCast(40 * side + x0), .area = @floatFromInt(4 * w * w), .volume = @floatFromInt(4 * w * w) };
            for (38..42 + w) |z| for (x0 - 2..x0 + w + 2) |x| {
                m.lake[z * side + x] = @intCast(id + 1);
                if (z >= 40 and z < 40 + w and x >= x0 and x < x0 + w) _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
            };
        }
        return .{ .p = p };
    }

    fn batch(self: *Field) *Batch {
        return &self.p.s.population.?.herd;
    }

    fn add(self: *Field, kind: []const u8, x: f64, z: f64, thirst: f64) !usize {
        const i = (try self.p.founder(kind, @intFromFloat(x / 2), @intFromFloat(z / 2), true)).index;
        const d = self.batch().kernel.dinoRow(i);
        d.x, d.z = .{ x, z };
        d.hunger = 0.1;
        d.thirst = thirst;
        return i;
    }

    fn actor(self: *Field, turn: *ai.Turn, i: usize) ai.Routine {
        const b = self.batch();
        b.kernel.buildIndex();
        turn.* = .{ .batch = b };
        turn.searches = 8;
        const d = b.kernel.dinoRow(i);
        return ai.Routine.init(turn, i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
    }

    fn drinks(self: *Field, i: usize) void {
        const b = self.batch();
        ai.pause(&b.plans[i], b.kernel.dinoRow(i), .drink, needs.drink_s);
    }
};

test "waterside: a crowd fouls a small pond and hardly touches a big one" {
    var w = try Field.init();
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    const at_small = try w.add("triceratops", Field.small - 1, 81, 1);
    const at_big = try w.add("triceratops", Field.big - 1, 81, 1);
    // Thirty of them, one after another.
    for (0..30) |_| for ([_]usize{ at_small, at_big }) |i| {
        const d = b.kernel.dinoRow(i);
        d.thirst = 1;
        for (0..@intFromFloat(needs.drink_s)) |_| drinking.dinosaur(b, i, 1);
        b.plans[i].illness = .{};
    };
    try expect(m.lakes[0].foul() > 0.9 and m.lakes[1].foul() < 0.1 * m.lakes[0].foul() + 0.1);
    try expect(m.lakes[0].taken > 20 * m.lakes[1].taken);
    // The mud quenches half as well.
    for ([_]usize{ at_small, at_big }) |i| {
        b.kernel.dinoRow(i).thirst = 1;
        drinking.dinosaur(b, i, 9);
    }
    const slow = 1 - b.kernel.dinoRow(at_small).thirst;
    const fast = 1 - b.kernel.dinoRow(at_big).thirst;
    try expect(slow < 0.65 * fast and slow > 0.4 * fast);
}

test "waterside: foul water makes animals ill, clean water never does" {
    var w = try Field.init();
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    const i = try w.add("edmontosaurus", Field.small - 1, 81, 1);
    for ([_]bool{ false, true }) |foul| {
        var ill: usize = 0;
        for (0..2000) |n| {
            park.world.get().tick = 1 + n * 7;
            m.lakes[0].fouling = if (foul) 1e6 else 0;
            b.kernel.dinoRow(i).thirst = 1;
            drinking.dinosaur(b, i, needs.drink_s);
            ill += @intFromBool(b.plans[i].illness.left > 0);
            b.plans[i].illness = .{};
        }
        if (foul) try expect(ill > 60 and ill < 150) else try equal(0, ill);
    }
}

test "waterside: an animal that can wait walks past a fouled pond, a desperate one does not" {
    var w = try Field.init();
    defer w.p.deinit();
    const m = &park.world.get().map;
    const i = try w.add("edmontosaurus", 140, 81, 0.5);
    m.lakes[0].fouling = 1e6;
    for ([_]f64{ 0.5, 0.92 }) |thirst| {
        var turn: ai.Turn = undefined;
        var r = w.actor(&turn, i);
        r.d.thirst = thirst;
        ai.pause(r.plan, r.d, .idle, 0);
        try expect(try r.goDrink(-1, std.math.inf(f64)));
        try equal(thirst < 0.9, r.center(r.plan.goal).x > 150);
    }
}

test "waterside: with every place taken the weaker waits, the desperate squeezes in and the stronger clears one" {
    var w = try Field.init();
    defer w.p.deinit();
    const b = w.batch();
    // Four big ones shut off the small pond on every side.
    var ring: [4]usize = undefined;
    for (&ring, [_][2]f64{ .{ 99, 82 }, .{ 105, 82 }, .{ 102, 79 }, .{ 102, 85 } }) |*id, at| {
        id.* = try w.add("triceratops", at[0], at[1], 0.6);
        w.drinks(id.*);
    }
    const small = try w.add("thescelosaurus", 94, 82, 0.6);
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn, small);
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(try r.goDrink(-1, 40));
    try equal(ai.State.watch, ai.state(r.d));
    try expect(!try waterside.arrive(&r) or an.hyp(94 - 99, 0) > 3);
    // On an errand it doesn't stop for a full pond.
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(!try r.drinkInPassing(40));
    // From farther off it walks up first, although the whole pond is taken.
    r.d.x = 78;
    r = w.actor(&turn, small);
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(try r.goDrink(-1, 40));
    try equal(ai.State.to_water, ai.state(r.d));
    try expect(r.center(r.plan.goal).x < 110);
    r.d.x = 94;
    r = w.actor(&turn, small);
    // Near death it takes the risk.
    r.d.thirst = 0.95;
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(try r.goDrink(-1, 40));
    try equal(ai.State.to_water, ai.state(r.d));

    // The other way round, a Triceratops sends a small one off.
    ai.pause(&b.plans[ring[0]], b.kernel.dinoRow(ring[0]), .idle, 0);
    const d = b.kernel.dinoRow(small);
    d.x, d.z = .{ 99, 84 };
    d.thirst = 0.6;
    w.drinks(small);
    var big = w.actor(&turn, ring[0]);
    try expect(try waterside.arrive(&big));
    try expect(ai.state(d) != .drink);
    // One dying of thirst holds on, and there is no fight over it.
    d.thirst = 0.95;
    w.drinks(small);
    _ = try waterside.arrive(&big);
    try equal(ai.State.drink, ai.state(d));
}

test "waterside: a free lake close by is better than a wait, also just out of reach" {
    var w = try Field.init();
    defer w.p.deinit();
    // The big lake begins 34 m from this ring, 24 m from the one that waits.
    for ([_][2]f64{ .{ 99, 82 }, .{ 105, 82 }, .{ 102, 79 }, .{ 102, 85 } }) |at| w.drinks(try w.add("triceratops", at[0], at[1], 0.6));
    const m = &park.world.get().map;
    for (40..44) |z| for (66..70) |x| {
        m.lake[z * side + x] = 2;
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const small = try w.add("thescelosaurus", 110, 82, 0.6);
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn, small);
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(try r.goDrink(-1, 12));
    try equal(ai.State.to_water, ai.state(r.d));
    try expect(r.center(r.plan.goal).x > 120);
}

test "waterside: fouled water is not remembered as a good place" {
    var w = try Field.init();
    defer w.p.deinit();
    const b = w.batch();
    const i = try w.add("edmontosaurus", Field.small - 1, 81, 0.3);
    b.plans[i].wild.band = 7;
    for ([_]f64{ 1e6, 0 }) |mud| {
        park.world.get().map.lakes[0].fouling = mud;
        const d = b.kernel.dinoRow(i);
        d.x, d.z = .{ Field.small - 1, 81 };
        d.thirst = 0.03;
        w.drinks(i);
        for (0..3 * clock.HZ) |_| {
            b.kernel.buildIndex();
            park.world.get().tick += 1;
            _ = try ai.step(b, park.world.get().tick, clock.TICK);
        }
        try equal(mud == 0, memory.of(b, memory.dinosaur(b, i)).len > 0);
    }
}

test "waterside: goats wait for a dinosaur at a full pond, give way to it, and hold off one no stronger" {
    var w = try Field.init();
    defer w.p.deinit();
    const b = w.batch();
    const birth = @import("../wildlife/stock_birth.zig");
    var ring: [4]usize = undefined;
    for (&ring, [_][2]f64{ .{ 99, 82 }, .{ 105, 82 }, .{ 102, 79 }, .{ 102, 85 } }) |*id, at| {
        id.* = try w.add("triceratops", at[0], at[1], 0.6);
        w.drinks(id.*);
    }
    _ = try birth.grown(b, sp.GOAT, 48, 41);
    const id = b.kernel.stock.used - 1;
    const a = b.kernel.stockRow(id);
    a.x, a.z = .{ 97, 82 };
    a.band = 3;
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
    a.hunger, a.thirst = .{ 0.1, 0.6 };
    a.state = an.ST.ST_GRAZE;
    b.kernel.buildIndex();
    var herd = @import("hunting.zig").Herd{ .batch = b };
    const daily = @import("../wildlife/stock_day.zig");
    try expect(!try waterside.arriveStock(&herd, id));
    try expect(try daily.water(&herd, id, a, an.RF.RF_LEAD, 0.5, 0.4));
    try equal(@as(f64, an.ST.ST_WATCH), a.state);
    // Near death it squeezes in.
    a.thirst = 0.95;
    try expect(try waterside.arriveStock(&herd, id));

    // It drinks, and a Triceratops that comes sends it off.
    a.thirst = 0.6;
    a.state = an.ST.ST_DRINK;
    var turn: ai.Turn = undefined;
    ai.pause(&b.plans[ring[0]], b.kernel.dinoRow(ring[0]), .idle, 0);
    var big = w.actor(&turn, ring[0]);
    try expect(try waterside.arrive(&big));
    try expect(a.state != an.ST.ST_DRINK);

    // One dying of thirst holds its place, and the Triceratops sees it there.
    a.thirst = 0.95;
    a.state = an.ST.ST_DRINK;
    b.kernel.giveUp(id, a);
    try expect(waterside.held(b, .{ .dinosaur = ring[0] }).n > 0);
    try expect(!try waterside.arrive(&big));
    // Two of one herd take turns.
    _ = try birth.grown(b, sp.GOAT, 48, 41);
    const mate = b.kernel.stockRow(id + 1);
    mate.x, mate.z, mate.band, mate.thirst = .{ 97.5, 82, 3, 0.6 };
    for (ring) |i| ai.pause(&b.plans[i], b.kernel.dinoRow(i), .idle, 0);
    a.thirst = 0.5;
    b.kernel.buildIndex();
    try expect(!try waterside.arriveStock(&herd, id + 1));
    mate.x = 96;
    mate.z = 84;
    b.kernel.buildIndex();
    try expect(try waterside.arriveStock(&herd, id + 1));
}
