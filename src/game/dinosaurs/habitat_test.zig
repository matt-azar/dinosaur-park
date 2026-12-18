//! Controlled animal choices on a known island. Tick the same movement,
//! vegetation and pool code that runs in the playable simulation.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const ai = @import("behavior.zig");
const run = @import("behavior_test.zig").run;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const plants = @import("../wildlife/wild_plants.zig");
const fish = @import("../wildlife/fishery.zig");
const water = @import("../wildlife/wild_water.zig");
const side = 128;

fn at(turn: *ai.Turn, i: usize) ai.Routine {
    const d = turn.batch.kernel.dinoRow(i);
    const region = park.animals.Ground.now().regionOf(d.x, d.z);
    return ai.Routine.init(turn, i, region, park.world.get().tick);
}

test "herd habitat: browsers choose leafy giant crowns by mouth height and leave thin trees alone until hungry" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    const tall = try p.founder("brachiosaurus", 40, 42, false);
    const short = try p.founder("edmontosaurus", 41, 42, true);
    const ordinary = 42 * side + 43;
    const giant = 42 * side + 58;
    _ = m.setCell(ordinary, 0, 0, 1, 0, false);
    _ = m.setCell(giant, 0, 0, park.map.TREE_GIANT, 0, false);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    const adult = at(&turn, tall.index);
    const calf = at(&turn, short.index);
    const a = adult.d;
    const d = calf.d;
    a.hunger = 0.52;
    d.hunger = 0.52;
    const r = adult.region;
    try expect(water.head(adult.plan, a) >= 7);
    try equal(giant, plants.browse(b, a, adult.plan, r, 24).?.plant);
    a.growth = 0.35;
    try expect(water.head(adult.plan, a) < 7);
    try equal(ordinary, plants.browse(b, a, adult.plan, r, 24).?.plant);
    a.growth = 1;
    try equal(ordinary, plants.browse(b, d, calf.plan, r, 24).?.plant);
    calf.plan.wild.food = .tree;
    calf.plan.wild.food_cell = ordinary;
    const bite = calf.plan.food_kg * d.meal / 20;
    try expect(try plants.eat(b, d, calf.plan, 1));
    try t.expectApproxEqAbs(@as(f64, 0.47), d.hunger, 1e-6);
    try t.expectApproxEqAbs(@as(f32, @floatCast(bite / 350)), plants.damage(b, ordinary)[0], 1e-6);
    b.ecology.plants.items[0].leaves = 0.3;
    try expect(plants.browse(b, d, calf.plan, r, 24) == null);
    d.hunger = 0.62;
    try equal(ordinary, plants.browse(b, d, calf.plan, r, 24).?.plant);
    _ = m.setCell(ordinary, 0, 0, park.map.TREE_GIANT, 0, false);
    try expect(!try plants.eat(b, d, calf.plan, 1));
    try equal(0.62, d.hunger);
    a.x = m.cellCenter(57, 42).x;
    adult.plan.wild.food = .tree;
    adult.plan.wild.food_cell = giant;
    try expect(try plants.eat(b, a, adult.plan, 1));
    try t.expectApproxEqAbs(@as(f64, 0.43), a.hunger, 1e-6);
    try t.expectApproxEqAbs(@as(f32, @floatCast(1.8 * adult.plan.food_kg * a.meal / 20 / 1750)), plants.damage(b, giant)[0], 1e-6);
    calf.plan.wild.food = .grass;
    calf.plan.wild.food_cell = 42 * side + 41;
    const grass = b.kernel.grass();
    const before = grass.at(calf.g, 41, 42);
    _ = try plants.eat(b, d, calf.plan, 1);
    try expect(grass.at(calf.g, 41, 42) < before and d.hunger < 0.62);
}

test "herd habitat: a pond survey reunites split banks, accepts a tiny island, rejects bridges and rebuilds after losing the first shore" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    _ = try p.founder("spinosaurus", 42, 35, true);
    Scene.fence(26, 76);
    p.s.progress.mode = .park;
    for (40..50) |z| for (40..61) |x| {
        if (x == 50 or (x == 45 and z == 45)) continue;
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    try p.census();
    const region = m.regionOf(42, 35);
    const cell = 46 * side + 42;
    const west = try fish.pool(b, region);
    try equal(199, west.cells.items.len);
    const initial = west.bank(cell).?;
    try expect(m.regionOf(45, 45) != region and west.bank(45 * side + 45) == null);
    for (40..50) |z| _ = m.setCell(@intCast(z * side + 50), park.map.WATER, 0, 0, 0, false);
    _ = m.setCell(initial, park.map.BUILT, 0, 0, 0, false);
    p.s.input.graph_version += 1;
    try p.census();
    const joined = try fish.pool(b, m.regionOf(42, 35));
    try equal(209, joined.cells.items.len);
    const replacement = joined.bank(cell).?;
    try expect(replacement != initial);
    try equal(replacement, joined.bank(46 * side + 56));
    for (40..50) |z| _ = m.setCell(@intCast(z * side + 50), park.map.WATER, 1, 0, 0, false);
    p.s.input.graph_version += 1;
    try p.census();
    const divided = try fish.pool(b, m.regionOf(42, 35));
    try expect(divided.bank(46 * side + 50) == null);
    try expect(divided.bank(cell) != divided.bank(46 * side + 56));
}

test "herd habitat: day species and the two night hunters have different resting and feeding windows" {
    const habits = @import("habits.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const grazer = try p.founder("edmontosaurus", 36, 46, false);
    const raptor = try p.founder("deinonychus", 52, 42, false);
    const croc = try p.founder("deinosuchus", 73, 72, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var g = at(&turn, grazer.index);
    g.d.hunger = 0.4;
    g.plan.fatigue = 0.5;
    b.ecology.day_fraction = 0.15;
    try expect(habits.wantsFood(&g) and !habits.timeToRest(&g));
    b.ecology.day_fraction = 0.50;
    try expect(!habits.wantsFood(&g) and habits.timeToRest(&g));
    b.ecology.day_fraction = 0.77;
    try expect(habits.wantsFood(&g) and !habits.timeToRest(&g));
    b.ecology.storm = true;
    try expect(habits.timeToRest(&g));
    b.ecology.storm = false;
    b.ecology.day_fraction = 1;
    b.kernel.env.dark = true;
    try expect(habits.nightRest(&g) and !habits.wantsFood(&g));
    g.d.hunger = 0.76;
    try expect(habits.wantsFood(&g));
    for ([_]usize{ raptor.index, croc.index }) |i| {
        var hunter = at(&turn, i);
        hunter.d.hunger = 0.4;
        hunter.plan.fatigue = 0.51;
        b.ecology.day_fraction = 1;
        b.kernel.env.dark = true;
        try expect(!habits.nightRest(&hunter) and habits.wantsFood(&hunter) and !habits.timeToRest(&hunter));
        b.ecology.day_fraction = 0.51;
        b.kernel.env.dark = false;
        try expect(habits.timeToRest(&hunter));
    }
}

test "herd habitat: shared reserve ground migrates inside a fence, attends a calf's mother and returns after a save" {
    const territory = @import("territory.zig");
    {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = &park.world.get().map;
        Scene.fence(31, 84);
        const mom = try p.founder("edmontosaurus", 54, 53, false);
        const aunt = try p.founder("edmontosaurus", 52, 53, false);
        const calf = try p.founder("edmontosaurus", 57, 52, true);
        b.kernel.dinoRow(calf.index).growth = 0.4;
        b.plans[calf.index].wild.mother = @intFromFloat(b.kernel.dinoRow(mom.index).number);
        try p.census();
        const old = b.plans[mom.index].patrol_post;
        var moved = false;
        var turn = ai.Turn{ .batch = b };
        for (0..180) |_| {
            try p.census();
            const post = b.plans[mom.index].patrol_post;
            moved = moved or post != old;
            try equal(post, b.plans[aunt.index].patrol_post);
            try equal(post, b.plans[calf.index].patrol_post);
            try equal(m.regionOf(54, 53), m.regionOf(@rem(post, side), @divTrunc(post, side)));
        }
        try expect(moved);
        var child = at(&turn, calf.index);
        const ground = territory.around(&child);
        try equal(3, ground.reach);
        try equal(54, ground.x);
        try equal(53, ground.z);
        const blocked = b.plans[mom.index].patrol_post;
        _ = m.setCell(blocked, park.map.WATER, 0, 0, 0, false);
        try p.census();
        try expect(b.plans[mom.index].patrol_post != blocked);
        try equal(b.plans[mom.index].patrol_post, b.plans[aunt.index].patrol_post);
    }
    {
        var p = try Scene.init(false);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const mom = try p.founder("edmontosaurus", 64, 7, false);
        const dad = try p.founder("edmontosaurus", 64, 9, true);
        for (0..clock.HZ + 4) |_| try p.s.step();
        const old = b.plans[mom.index].patrol_post;
        try expect(old >= 0);
        try equal(old, b.plans[dad.index].patrol_post);
        try p.reload();
        try equal(old, b.plans[mom.index].patrol_post);
        try equal(old, b.plans[dad.index].patrol_post);
    }
}

test "herd habitat: critical grazers reach water past a patrol and second-hand alarm but still evade an active chase" {
    const herd = @import("herd.zig");
    const signals = @import("signals.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    for (25..35) |z| for (9..13) |x| {
        _ = park.world.get().map.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const first = try p.founder("edmontosaurus", 17, 30, false);
    const second = try p.founder("edmontosaurus", 17, 34, false);
    const foe = try p.founder("allosaurus", 20, 30, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var actor = at(&turn, first.index);
    const d = actor.d;
    const enemy = b.kernel.dinoRow(foe.index);
    enemy.state = @backingInt(ai.State.patrol);
    d.hunger = 0.3;
    d.thirst = 0.81;
    try expect(try actor.goDrink(-1));
    try equal(.to_water, ai.state(d));
    try expect(!try herd.live(&actor, clock.TICK, true));
    try signals.warnHerd(&turn, second.index, enemy.x, enemy.z, 28);
    try equal(.to_water, ai.state(d));
    enemy.state = park.animals.DS.DS_HUNT;
    enemy.skip = @floatFromInt(first.index);
    try expect(try herd.live(&actor, clock.TICK, true));
    try equal(.flee, ai.state(d));
    ai.pause(actor.plan, d, .idle, 0);
    enemy.state = @backingInt(ai.State.patrol);
    d.thirst = 0.74;
    try expect(try herd.live(&actor, clock.TICK, true));
    try equal(.flee, ai.state(d));
}
