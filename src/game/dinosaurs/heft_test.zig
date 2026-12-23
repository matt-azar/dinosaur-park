//! What size does to a bite and to the blow that answers it.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const near = t.expectApproxEqAbs;
const park = @import("park");
const heft = @import("heft.zig");
const damage = @import("dino_damage.zig");
const strike = @import("strike.zig");
const control = @import("animal_control.zig");
const ai = @import("behavior.zig");
const clock = @import("../../integration/clock.zig");
const Scene = @import("life_test.zig").Scene;

test "heft: a blow counts by length, and only past eight times the weight" {
    try near(1, heft.between(100, 800), 1e-9);
    try near(1, heft.between(800, 100), 1e-9);
    try near(0.5, heft.between(100, 6400), 1e-9);
    try near(2, heft.between(6400, 100), 1e-9);
}

test "heft: a Deinonychus gets half as deep into a grown Edmontosaurus, as deep as ever into a hatchling, and an Allosaurus is unchanged" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const prey = (try p.founder("edmontosaurus", 40, 40, false)).index;
    const small = (try p.founder("deinonychus", 50, 40, false)).index;
    const large = (try p.founder("allosaurus", 40, 50, false)).index;
    try p.census();
    try expect(heft.hide(b, small, prey) < 0.55);
    try t.expectEqual(1, heft.hide(b, large, prey));
    try t.expectEqual(1, heft.of(b, prey, large));
    // Big jaws gain nothing on a small animal.
    try t.expectEqual(1, heft.hide(b, large, small));
    b.kernel.dinoRow(prey).growth = 0;
    try t.expectEqual(1, heft.hide(b, small, prey));
}

test "heft: the kick of a bitten Edmontosaurus throws a Deinonychus off, and a badly hurt one gives up" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const prey = (try p.founder("edmontosaurus", 40, 40, false)).index;
    const h = try p.founder("deinonychus", 42, 40, false);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const length = strike.period(b, prey);
    var turn = ai.Turn{ .batch = b, .searches = 4 };
    for ([_]f64{ 1, 0.2 }) |health| {
        ai.pause(&b.plans[h.index], d, .hunt, 0);
        d.skip = @floatFromInt(prey);
        d.health = health;
        d.stagger = 0;
        const hand = &b.plans[h.index].wild.manual;
        hand.* = .{};
        try expect(strike.start(hand, -1, 0, d.heading, strike.period(b, h.index)));
        b.plans[prey].wild.manual = .{};
        try expect(!damage.bite(b, h.index, prey, clock.TICK));
        b.kernel.buildIndex();
        try strike.dinoTick(&turn, prey, length * 0.67);
        try expect(d.health < health and d.stagger > 0.5);
        try expect(hand.action == .none and hand.remaining > 1);
        try t.expectEqual(health < 0.3, ai.state(d) == .flee);
    }
    // A played one can't bite again until it has caught itself either, even
    // if it is steered meanwhile.
    b.plans[h.index].wild.manual = .{};
    d.health = 1;
    try expect(try control.strike(s, h, 1, 0));
    try expect(heft.throw(b, h.index, prey));
    try control.steer(s, h, 1, 0, true, false);
    try expect(!try control.strike(s, h, 1, 0));
    b.plans[h.index].wild.manual.remaining = 0;
    try expect(try control.strike(s, h, 1, 0));
}

test "heft: a thrown played animal can't drink or eat until it has caught itself, and drops the drink it was at" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const big = (try p.founder("edmontosaurus", 40, 40, false)).index;
    const h = try p.founder("deinonychus", 44, 40, false);
    try p.census();
    const m = &park.world.get().map;
    const d = b.kernel.dinoRow(h.index);
    const at = m.cellOf(d.x, d.z);
    _ = m.setCell(@intCast(m.index(at.x + 1, at.z)), park.map.WATER, 0, 0, 0, false);
    // A carcass at its feet.
    const dead = (try p.founder("thescelosaurus", 44, 41, false)).index;
    b.kernel.dinoRow(dead).x = d.x;
    b.kernel.dinoRow(dead).z = d.z + 1;
    try expect(damage.hurt(b, dead, 1e6, null));
    d.hunger = 0.8;
    d.thirst = 0.8;
    const hand = &b.plans[h.index].wild.manual;
    hand.* = .{};
    try expect(try control.drink(s, h));
    try expect(heft.throw(b, h.index, big));
    try expect(hand.recovering());
    try expect(!try control.drink(s, h));
    try expect(!try control.feed(s, h));
    try expect(hand.recovering());
    hand.remaining = 0;
    try expect(try control.feed(s, h));
    try expect(try control.drink(s, h));
}
