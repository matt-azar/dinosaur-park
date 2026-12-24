//! Goats and pigs carry wounds, a limp and their condition for days, by the
//! same rules as the dinosaurs.
const std = @import("std");
const park = @import("park");
const t = std.testing;
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const stock_body = @import("stock_body.zig");
const birth = @import("stock_birth.zig");
const hunting = @import("../dinosaurs/hunting.zig");
const control = @import("../dinosaurs/animal_control.zig");
const condition = @import("../dinosaurs/condition.zig");
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;

/// Only the needs and the healing, a second at a time.
fn pass(b: *Batch, days: f64, hunger: f64) !void {
    const k = b.kernel;
    const day = k.tune.Game_DAY_LENGTH;
    for (0..@intFromFloat(days * day)) |_| {
        for (k.s_live, 0..) |live, i| if (live != 0) {
            const a = k.stockRow(i);
            a.hunger = hunger;
            a.thirst = 0.1;
            stock_body.step(b, i, 1);
            if (!a.has(SF.SF_CONTROLLED)) k.sustain(i, a, 1 / day);
        };
        try control.needs(b, 1);
    }
}

fn full(b: *const Batch, i: usize) f64 {
    const a = b.kernel.stockRow(i);
    return b.stock.kinds[@intFromFloat(a.kind)].hp * (0.4 + 0.6 * a.growth);
}

test "stock body: a deep wound takes days, hunger's harm one, the same for a played goat" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    for ([_]u16{ 40, 44, 48 }) |x| _ = try birth.grown(b, sp.GOAT, x, 60);
    const k = b.kernel;
    k.stockRow(1).put(SF.SF_CONTROLLED, true);
    k.stockRow(2).health = 0.2;
    for (0..2) |i| try t.expect(!hunting.harm(b, i, 0.8 * full(b, i), null));
    const target = hunting.lookup(b, 0, true, hunting.any).?;
    try t.expect(target.bleeds);
    try pass(b, 0.9, 0.1);
    try t.expect(k.stockRow(2).health == 1);
    try t.expectApproxEqAbs(0.38, k.stockRow(0).health, 0.01);
    try t.expectApproxEqAbs(k.stockRow(0).health, k.stockRow(1).health, 0.01);
    try t.expect(!hunting.lookup(b, 0, true, hunting.any).?.bleeds);
    try pass(b, 3.5, 0.1);
    for (0..2) |i| try t.expectEqual(1, k.stockRow(i).health);
    try t.expectEqual(0, b.stock.bodies[0].lame);
}

test "stock body: a hard blow lames some, and a limp and an illness slow a goat" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try birth.grown(b, sp.GOAT, 40, 60);
    const k = b.kernel;
    const a = k.stockRow(0);
    var lame: usize = 0;
    for (0..400) |_| {
        park.world.get().tick += 1;
        a.health = 1;
        b.stock.bodies[0] = .{};
        stock_body.hurt(b, 0, 0.1);
        lame += @intFromBool(b.stock.bodies[0].lame > 0);
    }
    try t.expect(lame > 80 and lame < 160);
    b.stock.bodies[0] = .{};
    a.health = 1;
    a.age = 1;
    stock_body.step(b, 0, 0.01);
    try t.expectEqual(1, k.stockVigor(0, a));
    b.stock.bodies[0].lame = 0.5;
    stock_body.step(b, 0, 0.01);
    try t.expectApproxEqAbs(1 - 0.5 * k.tune.Dinosaur_LAME_SLOW, k.stockVigor(0, a), 1e-3);
    b.stock.bodies[0].lame = 0;
    b.stock.illness[0].left = 1;
    stock_body.step(b, 0, 0.01);
    try t.expectApproxEqAbs(0.6, k.stockVigor(0, a), 1e-9);
    // Sick, it doesn't mend.
    a.health = 0.5;
    k.sustain(0, a, 0.1);
    try t.expectEqual(0.5, a.health);
}

test "stock body: hungry days make a goat thin, and a thin one bears less and is frail" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try birth.grown(b, sp.GOAT, 40, 60);
    _ = try birth.grown(b, sp.PIG, 60, 60);
    const bodies = b.stock.bodies;
    try pass(b, 2, 0.3);
    try t.expectEqual(1, bodies[0].flesh);
    try t.expectEqual(1, birth.vigor(b, 0));
    try pass(b, 1, 0.75);
    try t.expect(bodies[0].flesh < 0.7 and condition.word(&bodies[0]) != null);
    // The larger pig lives off its fat for longer.
    try t.expect(bodies[1].flesh > bodies[0].flesh);
    const ready = birth.vigor(b, 0);
    try t.expect(ready > 0 and ready < 1);
    try t.expect(condition.frailty(&bodies[0]) > 1);
    try pass(b, 4, 0.8);
    try t.expectEqual(0, birth.vigor(b, 0));
    try t.expect(!birth.receptive(b, 0));
    try pass(b, 5, 0.1);
    try t.expectEqual(1, birth.vigor(b, 0));
}

test "stock body: an empty stomach takes the fat first, and kills a thin goat sooner" {
    var lived: [2]f64 = undefined;
    for ([_]f64{ 1, 0.3 }, &lived) |flesh, *days| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        _ = try birth.grown(b, sp.GOAT, 40, 60);
        b.stock.bodies[0].flesh = flesh;
        const a = b.kernel.stockRow(0);
        days.* = 0;
        while (a.health > 0 and days.* < 10) : (days.* += 0.05) try pass(b, 0.05, 1);
    }
    try t.expect(lived[0] > 1.5 and lived[0] < 4);
    try t.expect(lived[1] < 0.75 * lived[0]);
}

test "stock body: a save keeps it, and a goat without a mark needs no space" {
    var p = try Scene.init(true);
    defer p.deinit();
    _ = try birth.grown(&p.s.population.?.herd, sp.GOAT, 40, 60);
    _ = try birth.grown(&p.s.population.?.herd, sp.PIG, 44, 60);
    const marked: stock_body.Body = .{ .wound = .{ .depth = 0.4, .bleed_s = 12 }, .lame = 0.3, .flesh = 0.37 };
    p.s.population.?.herd.stock.bodies[1] = marked;
    try p.reload();
    const bodies = p.s.population.?.herd.stock.bodies;
    try t.expectEqualDeep(marked, bodies[1]);
    try t.expectEqualDeep(stock_body.Body{}, bodies[0]);
}

test "stock body: a played goat, sick or starving, fares the same after a reload" {
    var ends: [2][2]f64 = undefined;
    for (&ends, 0..) |*end, again| {
        var p = try Scene.init(true);
        defer p.deinit();
        for ([_]u16{ 40, 60 }, 0..) |x, i| {
            _ = try birth.grown(&p.s.population.?.herd, sp.GOAT, x, 60);
            p.s.population.?.herd.kernel.stockRow(i).put(SF.SF_CONTROLLED, true);
            p.s.population.?.herd.kernel.stockRow(i).health = 0.5;
        }
        p.s.population.?.herd.stock.illness[0].left = 1;
        p.s.population.?.herd.kernel.stockRow(1).hunger = 1;
        for (0..5) |_| try p.s.step();
        if (again == 1) try p.reload();
        for (0..5) |_| try p.s.step();
        for (end, 0..) |*health, i| health.* = p.s.population.?.herd.kernel.stockRow(i).health;
    }
    try t.expectEqual(ends[0], ends[1]);
    try t.expectEqual([2]f64{ 0.5, 0.5 }, ends[0]);
}
