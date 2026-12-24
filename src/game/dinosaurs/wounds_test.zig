//! Wounds outlast the recovery from hunger, close over days and survive a save.
const std = @import("std");
const park = @import("park");
const t = std.testing;
const an = park.animals;
const damage = @import("dino_damage.zig");
const control = @import("animal_control.zig");
const wounds = @import("wounds.zig");
const Scene = @import("life_test.zig").Scene;
const Batch = @import("dinos.zig").DinoBatch;

/// Only the needs and the healing, a second at a time.
fn pass(b: *Batch, days: f64, keep: fn (*an.Dino) void) !void {
    const day = b.kernel.tune.Game_DAY_LENGTH;
    const step = 1.0;
    for (0..@intFromFloat(days * day / step)) |_| {
        for (b.kernel.d_live, 0..) |live, i| if (live != 0) keep(b.kernel.dinoRow(i));
        try control.needs(b, step);
        b.kernel.dinoNeeds(step);
        for (b.kernel.d_live, 0..) |live, i| if (live != 0) wounds.heal(b, i, step);
    }
}

fn fed(d: *an.Dino) void {
    d.hunger = 0.1;
    d.thirst = 0.1;
}

fn hungry(d: *an.Dino) void {
    d.hunger = 0.8;
    d.thirst = 0.1;
}

test "wounds: hunger's harm mends in minutes, a deep wound in days, the same for a played animal" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    var rows: [4]usize = undefined;
    for (&rows, 0..) |*r, n| r.* = (try p.founder("edmontosaurus", @intCast(40 + 4 * n), 60, false)).index;
    try p.census();
    const starved = b.kernel.dinoRow(rows[0]);
    const bitten = b.kernel.dinoRow(rows[1]);
    const driven = b.kernel.dinoRow(rows[2]);
    const asleep = b.kernel.dinoRow(rows[3]);
    driven.dflags = @floatFromInt(@as(u32, @intFromFloat(driven.dflags)) | an.DF.DF_CONTROLLED);
    asleep.state = an.DS.DS_SLEEP;
    starved.health = 0.2;
    for (rows[1..]) |i| try t.expect(!damage.hurt(b, i, 0.8 * damage.health(b, i), null));
    try pass(b, 0.5, fed);
    try t.expectEqual(1, starved.health);
    try t.expectApproxEqAbs(0.3, bitten.health, 0.01);
    try t.expectApproxEqAbs(bitten.health, driven.health, 1e-3);
    try t.expectApproxEqAbs(0.4, asleep.health, 0.01);
    try t.expectEqual(0, b.plans[rows[1]].wound.bleed_s);
    // Hungry it closes half as fast.
    try pass(b, 1, hungry);
    try pass(b, 0.1, fed);
    try t.expectApproxEqAbs(0.42, bitten.health, 0.01);
    try pass(b, 3, fed);
    try t.expectEqual(1, bitten.health);
    try t.expectEqual(1, driven.health);
}

test "wounds: a hard blow lames some, a light one none, and a ranger closes half" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const rex = (try p.founder("tyrannosaurus", 40, 60, true)).index;
    const stego = (try p.founder("stegosaurus", 44, 60, true)).index;
    try p.census();
    const d = b.kernel.dinoRow(rex);
    var lame: usize = 0;
    const tries = 400;
    for ([_]f64{ 0.05, 0.1 }) |share| {
        lame = 0;
        for (0..tries) |_| {
            park.world.get().tick += 1;
            d.health = 1;
            d.lame = 0;
            b.plans[rex].wound = .{};
            try t.expect(!damage.hurt(b, rex, share * damage.health(b, rex), stego));
            lame += @intFromBool(d.lame > 0);
        }
        if (share < 0.06) try t.expectEqual(0, lame);
    }
    try t.expect(lame > tries * 4 / 10 and lame < tries * 6 / 10);
    d.health = 0.2;
    d.lame = 0.8;
    b.plans[rex].wound = .{ .depth = 0.8, .bleed_s = 10 };
    wounds.dress(&d.health, &b.plans[rex].wound, &d.lame);
    try t.expectEqual(0.4, b.plans[rex].wound.depth);
    try t.expectEqual(0.4, d.lame);
    // A rival's blows are mostly for show.
    b.plans[rex].wound = .{};
    d.health = 1;
    b.kernel.dinoRow(stego).state = an.DS.DS_FIGHT;
    _ = damage.hurt(b, rex, 0.4 * damage.health(b, rex), stego);
    try t.expectApproxEqAbs(0.6, d.health, 1e-9);
    try t.expectApproxEqAbs(0.1, b.plans[rex].wound.depth, 1e-9);
    wounds.dress(&d.health, &b.plans[rex].wound, &d.lame);
    d.health = 0.2;
    // One visit settles the care card, until the animal is hurt again.
    const ranger = @import("../staff/dispatch_ranger.zig");
    const h = p.s.population.?.registry.handle(.dinosaur, rex).?;
    try t.expect(!ranger.recommendCare(&p.s, h, d));
    _ = damage.hurt(b, rex, 0.01 * damage.health(b, rex), null);
    try t.expect(ranger.recommendCare(&p.s, h, d));
}

test "wounds: a save keeps them" {
    var p = try Scene.init(true);
    defer p.deinit();
    const id = (try p.founder("allosaurus", 40, 60, true)).index;
    _ = try p.founder("allosaurus", 44, 60, false);
    try p.census();
    {
        const b = &p.s.population.?.herd;
        try t.expect(!damage.hurt(b, id, 0.5 * damage.health(b, id), null));
    }
    const before = p.s.population.?.herd.plans[id].wound;
    try p.reload();
    try t.expectEqualDeep(before, p.s.population.?.herd.plans[id].wound);
    try t.expectEqual(0.5, p.s.population.?.herd.kernel.dinoRow(id).health);
}
