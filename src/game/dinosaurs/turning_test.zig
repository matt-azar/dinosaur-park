//! An animal the game controls comes round at the walker's own pace before
//! it drinks or eats (Matt, 2026-12-21, of the played one: the body snapped
//! round to drink).
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const Batch = @import("dinos.zig").DinoBatch;
const fixture = @import("behavior_test.zig");
const clock = @import("../../integration/clock.zig");
const Animals = park.animals.Animals;
const map = park.map;
const side = fixture.side;
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;

/// At the bank west of the pond, thirsty, with its back to the water.
fn drinker(front: f64) park.animals.Dino {
    var d = fixture.at(12, 8);
    d.heading = -std.math.pi / 2.0;
    d.thirst = 0.8;
    d.trunk_front = 1.2;
    d.trunk_back = 1.2;
    d.trunk_half = 0.4;
    d.neck_at = 1.2;
    d.head_front = front;
    d.head_half = 0.2;
    d.tail_at = 1.2;
    d.tail_back = front;
    d.tail_half = 0.1;
    return d;
}

/// Ticks until it does `action`, each turn checked against its own cap.
fn until(batch: *Batch, id: usize, action: ai.State) !usize {
    const d = batch.kernel.dinoRow(id);
    var rate: f64 = 0;
    for (0..20 * clock.HZ) |tick| {
        const before = d.heading;
        const cap = Animals.turnCap(d, true, d.speed);
        _ = try fixture.run(batch, 1);
        const now = park.map.wrapPi(d.heading - before) / clock.TICK;
        try expect(@abs(now) <= cap + 1e-6);
        // It gathers pace instead of starting at full speed.
        try expect(@abs(now) <= @abs(rate) + 3 * cap * clock.TICK + 1e-6);
        rate = now;
        if (ai.state(d) == action) return tick + 1;
    }
    return error.NeverBegan;
}

test "turning: a dinosaur comes round to its water before it drinks, a long one slower, in a park and a reserve" {
    for ([_]bool{ false, true }) |reserve| {
        var took: [2]usize = undefined;
        for ([_]f64{ 2, 9 }, &took) |front, *ticks| {
            defer park.world.shutdown();
            _ = try fixture.exhibit();
            var batch = try Batch.empty(&.{});
            defer batch.deinit();
            batch.kernel.env.reserve = reserve;
            const id = try batch.add(drinker(front), .{});
            const d = batch.kernel.dinoRow(id);
            ticks.* = try until(&batch, id, .drink);
            try expect(ai.facing(d.heading, std.math.pi / 2.0));
            // It eases through the rest with its head down.
            _ = try fixture.run(&batch, 2 * clock.HZ);
            try equal(.drink, ai.state(d));
            try expect(@abs(park.map.wrapPi(d.heading - std.math.pi / 2.0)) < 0.05);
        }
        try expect(took[0] >= clock.HZ and took[1] > 2 * took[0]);
    }
}

test "turning: a half made turn goes on the same after loading" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    batch.kernel.env.reserve = true;
    const id = try batch.add(drinker(5), .{});
    while (@abs(batch.kernel.dinoRow(id).turn) < 0.3) _ = try fixture.run(&batch, 1);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try batch.writeState(&saved.writer);
    const tick = park.world.get().tick;
    _ = try fixture.run(&batch, 40);
    const d = batch.kernel.dinoRow(id).*;
    batch.deinit();
    park.world.get().tick = tick;
    batch = try Batch.restore(saved.written());
    batch.kernel.env.reserve = true;
    _ = try fixture.run(&batch, 40);
    const again = batch.kernel.dinoRow(id);
    try equal(d.heading, again.heading);
    try equal(d.turn, again.turn);
    try equal(d.state, again.state);
}

test "turning: one that a fence keeps from coming round drinks from where it stands" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    // A lane two meters wide along the way to the pond.
    for (8..13) |x| {
        try expect(m.setEdge(0, @intCast(8 * side + x), map.FENCE_BASIC));
        try expect(m.setEdge(0, @intCast(9 * side + x), map.FENCE_BASIC));
    }
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    const id = try batch.add(drinker(4), .{});
    const d = batch.kernel.dinoRow(id);
    _ = try until(&batch, id, .drink);
    try expect(!ai.facing(d.heading, std.math.pi / 2.0));
    try expect(ai.jammed(park.animals.Ground.now(), d, std.math.pi / 2.0));
}
