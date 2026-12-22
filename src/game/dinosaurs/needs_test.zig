//! Hunger and thirst as a pull that grows (`needs.zig`): what an animal
//! turns aside for on its way, and what it leaves until it is worse off.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const needs = @import("needs.zig");
const hunting = @import("hunting.zig");
const an = park.animals;
const sp = park.spatial;
const Scene = @import("life_test.zig").Scene;
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const side = 128;

fn at(turn: *ai.Turn, i: usize) ai.Routine {
    const d = turn.batch.kernel.dinoRow(i);
    return ai.Routine.init(turn, i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
}

test "needs: a hunter that is barely hungry eats the carcass it passes and leaves a distant one" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const h = try p.founder("tyrannosaurus", 30, 40, true);
    const body = try p.founder("edmontosaurus", 32, 40, true);
    try p.census();
    const dead = k.dinoRow(body.index);
    dead.flags = @floatFromInt(@as(u32, @intFromFloat(dead.flags)) | sp.DEAD);
    hunting.fallen(dead, &b.plans[body.index]);
    k.buildIndex();
    var turn = ai.Turn{ .batch = b };
    var r = at(&turn, h.index);
    const d = r.d;
    d.thirst = 0;
    // Full, and still full a while after the meal.
    for ([_]f64{ 0, 0.1, an.spare }) |full| {
        d.hunger = full;
        try expect(!try needs.passing(&r));
    }
    // Down to 96%, on patrol past it.
    d.hunger = 0.2;
    try expect(try r.routeTo(40 * side + 60, .patrol));
    try expect(try needs.passing(&r));
    try equal(.to_food, ai.state(d));
    try equal(@as(f64, @floatFromInt(body.index)), d.skip);
    // It does not drop that meal to choose it again.
    try expect(!try needs.passing(&r));
    // Creeping up on prey it takes the free meal. In a rush it does not.
    for ([_]bool{ true, false }) |creeping| {
        ai.pause(r.plan, d, .idle, 0);
        try expect(try r.routeTo(40 * side + 60, .hunt));
        if (creeping) d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.STALKING);
        try equal(creeping, try needs.passing(&r));
    }
    // Badly thirsty, it keeps on to the water with a carcass near, and does
    // not waver between the two.
    ai.pause(r.plan, d, .idle, 0);
    try expect(try r.routeTo(40 * side + 60, .to_water));
    d.x -= 12;
    k.buildIndex();
    d.hunger = 0.3;
    d.thirst = 0.9;
    try expect(!try needs.passing(&r));
    d.thirst = 0;
    try expect(try needs.passing(&r));
    d.x += 12;
    d.hunger = 0.2;
    k.buildIndex();
    // The same need does not send it a long way.
    ai.pause(r.plan, d, .idle, 0);
    d.x += 40;
    d.px = d.x;
    k.buildIndex();
    r = at(&turn, h.index);
    try expect(!try needs.passing(&r));
    const select = @import("hunting_select.zig");
    try expect(select.pick(b, d, r.plan, r.region) == null);
    d.hunger = 0.45;
    try equal(body.index, select.pick(b, d, r.plan, r.region).?.row);
}

test "needs: a barely thirsty animal drinks where it passes water, on foot or on an errand" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    for (30..34) |z| for (30..34) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const h = try p.founder("edmontosaurus", 36, 32, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var r = at(&turn, h.index);
    const d = r.d;
    d.hunger = 0;
    d.thirst = an.spare;
    for (0..20) |_| try expect(!try needs.passing(&r));
    d.thirst = 0.25;
    try expect(try r.routeTo(32 * side + 70, .to_food));
    // It looks for water on every other decision.
    for (0..60) |_| {
        turn.searches = 8;
        if (try needs.passing(&r)) break;
    }
    try equal(.to_water, ai.state(d));
    // The same thirst is not worth a long walk, a strong one is.
    ai.pause(r.plan, d, .idle, 0);

    d.x += 120;
    d.px = d.x;
    b.kernel.buildIndex();
    r = at(&turn, h.index);
    ai.pause(r.plan, d, .idle, 0);
    turn.searches = 8;
    try expect(!try r.goDrink(-1, needs.detour(needs.thirst(b, d, r.plan))));
    d.thirst = 0.75;
    try expect(try r.goDrink(-1, needs.detour(needs.thirst(b, d, r.plan))));
}

test "needs: rest and night take a stronger need to break" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const h = try p.founder("allosaurus", 36, 32, true);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const plan = &b.plans[h.index];
    d.thirst = 0.5;
    const awake = needs.thirst(b, d, plan);
    ai.pause(plan, d, .doze, 20);
    const lying = needs.thirst(b, d, plan);
    b.kernel.env.dark = true;
    const night = needs.thirst(b, d, plan);
    try expect(awake > lying and lying > night);
    d.thirst = 1;
    try equal(1, needs.thirst(b, d, plan));
}

test "needs: a long animal reaches the water spot beside it instead of circling it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const id = try p.founder("brachiosaurus", 60, 60, true);
    const d = b.kernel.dinoRow(id.index);
    const goal = an.Ground.now().center(60);
    const front = d.head_front;
    const back = d.tail_back;
    // A founder, and the largest a nest can breed.
    for ([_]f64{ 1, 1.25 }) |build| {
        d.head_front = front * build;
        d.tail_back = back * build;
        // Walking past, with the spot abeam.
        d.x = goal + 1.7;
        d.z = goal;
        d.heading = 0;
        d.speed = d.walk * 0.5;
        d.route_n = 1;
        d.wn = 1;
        d.w0x = goal;
        d.w0z = goal;
        d.go = 0;
        var ticks: usize = 0;
        var still: usize = 0;
        while (d.route_n > 0 and ticks < 15 * 40) : (ticks += 1) {
            _ = b.kernel.walkStep(d, id.index, 1.0 / 15.0, an.Ground.now(), 0);
            still = if (d.speed >= 0.05) 0 else still + 1;
            // It would give the spot up as out of reach.
            try expect(still < 15 * 8);
        }
        try equal(0, d.route_n);
        try expect(an.hyp(d.x - goal, d.z - goal) < 1);
    }
}
