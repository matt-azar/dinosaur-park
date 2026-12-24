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
const needs = @import("needs.zig");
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
    a.growth = 0.1;
    try expect(water.head(adult.plan, a) < 7);
    try equal(ordinary, plants.browse(b, a, adult.plan, r, 24).?.plant);
    a.growth = 1;
    try equal(ordinary, plants.browse(b, d, calf.plan, r, 24).?.plant);
    calf.plan.wild.food = .tree;
    calf.plan.wild.food_cell = ordinary;
    const bite = calf.plan.food_kg * d.meal / needs.plants_s;
    try expect(try plants.eat(b, d, calf.plan, 1));
    try t.expectApproxEqAbs(0.52 - 1.0 / needs.plants_s, d.hunger, 1e-6);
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
    try t.expectApproxEqAbs(0.52 - 1.8 / needs.plants_s, a.hunger, 1e-6);
    try t.expectApproxEqAbs(@as(f32, @floatCast(1.8 * adult.plan.food_kg * a.meal / needs.plants_s / 1750)), plants.damage(b, giant)[0], 1e-6);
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

test "herd habitat: in a reserve a swimmer enters a long lake where it stands and never sets off for one it would die of thirst before reaching" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    // The survey floods from the lake's west end.
    for (40..44) |z| for (60..121) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const h = try p.founder("deinosuchus", 118, 45, true);
    const far = try p.founder("deinosuchus", 20, 100, true);
    p.s.input.graph_version += 1;
    try p.census();
    var turn = ai.Turn{ .batch = b };
    const r = at(&turn, h.index);
    const pool = try fish.pool(b, r.region);
    for (pool.cells.items) |cell| {
        const bank = pool.bank(cell).?;
        try expect(@abs(@rem(bank, side) - @rem(cell, side)) + @abs(@divTrunc(bank, side) - @divTrunc(cell, side)) <= 2);
    }
    const thirsty = at(&turn, far.index);
    for ([_]ai.Routine{ r, thirsty }) |who| {
        who.d.hunger = 0.9;
        who.d.thirst = 0.75;
    }
    var near = r;
    try expect(try water.meal(&near));
    try equal(.to_swim, ai.state(near.d));
    try expect(@rem(near.plan.wild.water.bank, side) > 90);
    var away = thirsty;
    turn.searches = 8;
    try expect(!try water.meal(&away));
    away.d.thirst = 0;
    try expect(try water.meal(&away));
    // Already on its way, it gives up before it is parched.
    for (0..15) |_| try p.s.step();
    try equal(.to_swim, ai.state(away.d));
    away.d.thirst = 0.9;
    for (0..15) |_| try p.s.step();
    try expect(ai.state(away.d) != .to_swim);
}

/// The share of its decisions on which a grazer goes for a meal.
pub fn appetite(r: *ai.Routine) f64 {
    var yes: f64 = 0;
    for (0..400) |_| yes += @floatFromInt(@intFromBool(@import("habits.zig").wantsFood(r)));
    return yes / 400;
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
    try expect(appetite(&g) > 0.25 and !habits.timeToRest(&g));
    b.ecology.day_fraction = 0.50;
    try expect(appetite(&g) < 0.12 and habits.timeToRest(&g));
    b.ecology.day_fraction = 0.77;
    try expect(appetite(&g) > 0.25 and !habits.timeToRest(&g));
    b.ecology.storm = true;
    try expect(habits.timeToRest(&g));
    b.ecology.storm = false;
    b.ecology.day_fraction = 1;
    b.kernel.env.dark = true;
    try expect(habits.nightRest(&g) and appetite(&g) == 0);
    g.d.hunger = 0.76;
    try expect(appetite(&g) > 0.25);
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

test "herd habitat: thirsty grazers still flee a nearby patrol and a second-hand alarm" {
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
    try expect(try actor.goDrink(-1, std.math.inf(f64)));
    try equal(.to_water, ai.state(d));
    try expect(try herd.live(&actor, clock.TICK, true));
    try equal(.flee, ai.state(d));
    ai.pause(actor.plan, d, .idle, 0);
    try expect(try actor.goDrink(-1, std.math.inf(f64)));
    try equal(.to_water, ai.state(d));
    try signals.warnHerd(&turn, second.index, enemy.x, enemy.z, 28);
    try equal(.flee, ai.state(d));
    ai.pause(actor.plan, d, .idle, 0);
    try expect(try actor.goDrink(-1, std.math.inf(f64)));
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

test "herd habitat: a giant browse and carrying a kill are spectacles, passing a tree or setting out empty is not" {
    const shows = @import("../visitors/exhibits.zig");
    const viewing = @import("../visitors/visitor_viewing.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    const tall = (try p.founder("brachiosaurus", 53, 53, true)).index;
    const bird = (try p.founder("quetzalcoatlus", 60, 54, false)).index;
    const giant = 53 * side + 54;
    _ = m.setCell(giant, 0, 0, park.map.TREE_GIANT, 0, false);
    const w = &b.plans[tall].wild;
    w.comfort = 1;
    const d = b.kernel.dinoRow(tall);
    d.state = @backingInt(ai.State.eat);
    w.food = .grass;
    try expect(shows.spectacle(b, tall) == null);
    try equal(1.25, viewing.appearance(b, tall));
    w.food = .tree;
    w.food_cell = giant;
    try equal(.giant, shows.spectacle(b, tall).?);
    try equal(1.45, viewing.appearance(b, tall));
    _ = m.setCell(giant, 0, 0, 1, 0, false);
    try expect(shows.spectacle(b, tall) == null);
    d.state = @backingInt(ai.State.doze);
    try equal(0.6, viewing.appearance(b, tall));
    d.state = @backingInt(ai.State.spar);
    try equal(1.45, viewing.appearance(b, tall));
    d.state = @backingInt(ai.State.swim);
    try equal(.swim, shows.spectacle(b, tall).?);
    try equal(1.4, viewing.appearance(b, tall));
    w.comfort = 0.34;
    try t.expectApproxEqAbs(@as(f64, 0.98), viewing.appearance(b, tall), 1e-12);
    b.plans[bird].wild.foray = 53 * side + 56;
    b.plans[bird].wild.comfort = 1;
    b.kernel.dinoRow(bird).state = @backingInt(ai.State.patrol);
    try expect(shows.spectacle(b, bird) == null);
    try equal(1.05, viewing.appearance(b, bird));
    const kid = try @import("../wildlife/stock_birth.zig").grown(b, sp.GOAT, 60, 60);
    try expect(try @import("../wildlife/flyer_load.zig").take(b, bird, true, @import("animal_control.zig").stockRow(&p.s, kid).?));
    try equal(.hunt, shows.spectacle(b, bird).?);
}

/// Digs the pond at (80, 80) to so many meters under the water.
fn pondBed(depth: f64) void {
    const m = &park.world.get().map;
    for (80..89) |z| for (80..89) |x| {
        @constCast(m.field.heights)[z * (side + 1) + x] = @floatCast(m.water_level - depth);
    };
}

test "herd habitat: depleted fishing patches stop a fisher and refill from the protected stock in the inspector" {
    const card = @import("../../ui/management/animal_card.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    const bird = try p.founder("quetzalcoatlus", 79, 81, false);
    Scene.fence(55, 96);
    p.s.progress.mode = .park;
    for (80..88) |z| for (80..88) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    pondBed(4);
    try p.census();
    const cell = 81 * side + 80;
    try equal(640, fish.capacity(fish.patchOf(cell)));
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("Fish nearby, about 640 kg, plentiful.", try card.nearbyFish(&buf, &p.s, bird));
    var turn = ai.Turn{ .batch = b };
    var actor = at(&turn, bird.index);
    actor.d.hunger = 0.8;
    try expect(try water.meal(&actor));
    try equal(.fish, actor.plan.wild.food);
    try equal(1, fish.density(b, cell));
    const caught = try fish.take(b, cell, 640, &actor.rng);
    try t.expectApproxEqAbs(@as(f64, 614.4), caught, 0.0001);
    try t.expectApproxEqAbs(@as(f64, 0.04), fish.density(b, cell + 2), 0.0001);
    try t.expectEqualStrings("Fish nearby, about 26 kg, fished out.", try card.nearbyFish(&buf, &p.s, bird));
    actor.plan.route.clear();
    actor.plan.wild.airborne = false;
    actor.plan.wild.food_cell = cell;
    actor.d.state = @backingInt(ai.State.fish);
    actor.plan.timer = 0;
    for (0..4) |_| try expect(try water.live(&actor, 2.3));
    try equal(90, actor.plan.wild.water.poor);
    try expect(!try water.meal(&actor));
    try equal(.idle, ai.state(actor.d));
    b.kernel.pasture.clock += b.kernel.tune.Game_DAY_LENGTH * 10;
    const recovered = fish.density(b, cell);
    try expect(recovered > 0.5 and recovered < 0.6);
    try expect(std.mem.endsWith(u8, try card.nearbyFish(&buf, &p.s, bird), "thinning."));
}

test "herd habitat: a shallow pond holds fewer fish than deep water and a drought thins them" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    for (80..88) |z| for (80..88) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const patch = fish.patchOf(81 * side + 80);
    pondBed(6);
    try equal(640, fish.capacity(patch));
    pondBed(4);
    const deep = fish.prospect(b, patch);
    pondBed(0.05);
    try expect(fish.prospect(b, patch) < 0.6 * deep);
    pondBed(0.4);
    try t.expectApproxEqAbs(@as(f64, 64), fish.capacity(patch), 0.01);
    // Three Quetzalcoatlus (11 kg a day each) fish it down in four days.
    var rng = park.rng.at(1, 2, 3, 4);
    for (0..40) |_| {
        _ = try fish.take(b, patch, 3.3, &rng);
        b.kernel.pasture.clock += b.kernel.tune.Game_DAY_LENGTH / 10;
    }
    try expect(fish.density(b, patch) < 0.4);
    pondBed(0);
    try equal(0, fish.capacity(patch));
}

test "herd habitat: hot midday wading excludes a calf, relieves thirst and sends an adult back to the bank before another visit" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    const h = try p.founder("edmontosaurus", 47, 52, false);
    Scene.fence(26, 82);
    p.s.progress.mode = .park;
    for (48..55) |z| for (50..57) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var r = at(&turn, h.index);
    b.kernel.pasture.clock = 0.5 * b.kernel.tune.Game_DAY_LENGTH;
    r.d.thirst = 0.48;
    r.d.hunger = 0.1;
    r.d.growth = 0.3;
    for (0..80) |_| try expect(!try water.idle(&r));
    r.d.growth = 1;
    for (0..80) |_| if (try water.idle(&r)) break;
    try equal(.to_swim, ai.state(r.d));
    try expect(r.plan.wild.water.wading);
    var wet: usize = 0;
    var returned = false;
    for (0..900) |_| {
        _ = try run(b, 1);
        if (ai.state(r.d) == .wade) wet += 1;
        if (ai.state(r.d) == .return_bank) returned = true;
        if (r.plan.wild.water.cooldown > 0) break;
    }
    try expect(wet > 5 * clock.HZ and returned);
    // It takes in water at the pace of any drinker, for the few seconds it bathes.
    try expect(r.d.thirst < 0.48 - 4.0 / needs.drink_s);
    const bank = m.cellOf(r.d.x, r.d.z);
    try expect(!m.isWater(bank.x, bank.z));
    try expect(r.plan.wild.water.cooldown >= 44 and !try water.idle(&r));
    r.plan.wild.water.cooldown = 0;
    for (0..80) |_| if (try water.idle(&r)) break;
    try equal(.to_swim, ai.state(r.d));
}

test "herd habitat: diners change feeder sides when a new fence cuts through a meal and stop after removal" {
    const fixture = @import("behavior_test.zig");
    const dinos = @import("dinos.zig");
    const n = fixture.side;
    const inside = 8 * n + 4;
    const east = inside + 1;
    const south = inside + n;
    const entries = [_]dinos.Feeder{ .{ .access = east, .inside = inside }, .{ .access = south, .inside = inside } };
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var b = try dinos.DinoBatch.empty(&entries);
    defer b.deinit();
    var first = fixture.at(6, 8);
    var second = fixture.at(4, 11);
    first.hunger = 0.9;
    second.hunger = 0.9;
    second.number = 15;
    const i = try b.add(first, .{});
    const j = try b.add(second, .{});
    const d = b.kernel.dinoRow(i);
    for (0..120) |_| {
        _ = try run(&b, 1);
        if (ai.state(d) == .eat) break;
    }
    try equal(.eat, ai.state(d));
    try equal(east, b.plans[i].goal);
    try equal(south, b.plans[j].goal);
    try expect(m.setEdge(1, 8 * (n + 1) + 5, park.map.FENCE_HIGH));
    const before = d.hunger;
    _ = try run(&b, 1);
    try expect(d.hunger >= before);
    for (0..220) |_| {
        _ = try run(&b, 1);
        if (ai.state(d) == .eat) break;
    }
    try equal(.eat, ai.state(d));
    try equal(south, b.plans[i].goal);
    try expect(b.kernel.dinoRow(j).hunger < 0.9);
    _ = m.setCell(inside, 0, 0, 0, 0, false);
    const old = d.hunger;
    _ = try run(&b, 150);
    try expect(d.hunger >= old and ai.state(d) != .eat);
}

test "herd habitat: a hungry hunter takes the last goats or pigs like any others" {
    const select = @import("hunting_select.zig");
    const stock = @import("../wildlife/stock_birth.zig");
    for ([_]usize{ sp.GOAT, sp.PIG }) |few| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const hunter = try p.founder("deinonychus", 34, 37, false);
        const many: usize = if (few == sp.GOAT) sp.PIG else sp.GOAT;
        for (0..4) |i| _ = try stock.grown(b, few, @intCast(36 + i), 37);
        for (0..10) |i| _ = try stock.grown(b, many, @intCast(94 + i), 38);
        try p.census();
        var turn = ai.Turn{ .batch = b };
        const r = at(&turn, hunter.index);
        for ([_]f64{ 0.6, 0.93 }) |hunger| {
            r.d.hunger = hunger;
            try equal(0, select.pick(b, r.d, r.plan, r.region).?.row);
        }
    }
}

test "herd habitat: a flyer returns with a hog after a midair save, and comes down when the enclosure disappears" {
    const flight = @import("../wildlife/wild_flight.zig");
    const load = @import("../wildlife/flyer_load.zig");
    const stock = @import("../wildlife/stock_birth.zig");
    const control = @import("animal_control.zig");
    const fixture = @import("behavior_test.zig");
    const defs = @import("../wildlife/wildlife.zig");
    for ([_]bool{ false, true }) |removed| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const bird = try p.founder("quetzalcoatlus", 52, 52, false);
        Scene.fence(40, 64);
        p.s.progress.mode = .park;
        const pig = try stock.grown(b, sp.PIG, 92, 52);
        try p.census();
        var turn = ai.Turn{ .batch = b };
        var r = at(&turn, bird.index);
        const region = r.region;
        r.d.hunger = 0.91;
        try expect(flight.venture(&r));
        try expect(r.plan.wild.airborne and r.plan.wild.foray >= 0);
        const own = r.plan.wild.foray;
        const id = control.stockRow(&p.s, pig).?;
        var air: f64 = 0;
        for (0..1800) |_| {
            _ = try fixture.run(b, 1);
            if (load.aloft(b, true, id)) {
                air = @max(air, b.kernel.stockRow(id).y);
                if (air >= 5) break;
            }
        }
        try expect(air >= 5);
        try equal(pig, load.carried(b, bird.index).?.number);
        var checkpoint = std.Io.Writer.Allocating.init(t.allocator);
        defer checkpoint.deinit();
        try b.writeState(&checkpoint.writer);
        b.deinit();
        b.* = try @import("dinos.zig").DinoBatch.restore(checkpoint.written());
        defs.prepare(&p.s);
        try expect(load.aloft(b, true, id));
        try equal(own, b.plans[bird.index].wild.foray);
        const m = &park.world.get().map;
        if (removed) {
            _ = m.setEdge(0, 40 * side + 53, park.map.FENCE_NONE);
            m.settle();
        }
        for (0..3000) |_| {
            _ = try run(b, 1);
            if (!b.plans[bird.index].wild.airborne) break;
        }
        const w = &b.plans[bird.index].wild;
        const prey = b.kernel.stockRow(id);
        try expect(!load.aloft(b, true, id));
        try expect(!w.airborne and w.foray < 0);
        const ground = park.animals.Ground.now();
        const landing = ground.regionOf(prey.x, prey.z);
        try equal(!removed, m.isExhibit(landing));
        if (!removed) try equal(region, landing);
        try t.expectApproxEqAbs(m.roadY(prey.x, prey.z), prey.y, 0.02);
    }
}

test "herd habitat: hungry reserve animals leave a barren home patch, hold course and stop for fresh food" {
    inline for (.{ "triceratops", "allosaurus" }) |species| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const h = try p.founder(species, 64, 64, false);
        try p.census();
        var turn = ai.Turn{ .batch = b };
        var actor = at(&turn, h.index);
        const d = actor.d;
        const grass = b.kernel.grass();
        try expect(grass.left.len > 0);
        @memset(grass.left, 0.03);
        @memset(grass.then, grass.rain);
        d.hunger = 0.95;
        d.thirst = 0.1;
        actor.plan.fatigue = 0.96;
        actor.plan.think = 0;
        _ = try run(b, 15);
        try equal(.patrol, ai.state(d));
        const goal = actor.plan.goal;
        const target = actor.center(goal);
        const origin = actor.g.m.cellCenter(64, 64);
        const gap = park.animals.hyp(origin.x - target.x, origin.z - target.z) / actor.g.cell();
        try expect(gap > 24 and gap < 61);
        try equal(actor.region, actor.g.regionOf(target.x, target.z));
        try expect(d.prowl_t >= 19 and d.prowl_t <= 20);
        _ = try run(b, 30);
        try equal(goal, actor.plan.goal);
        try expect(d.prowl_t < 19);
        if (!d.has(sp.CARNIVORE)) {
            grass.wipe();
            _ = try run(b, 24);
            try equal(.eat, ai.state(d));
            try expect(d.hunger < 0.95);
        }
    }
}

test "herd habitat: the search for fresh ground stays on the same land and cannot graze scraps through a fence" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    Scene.fence(54, 74);
    const h = try p.founder("triceratops", 64, 64, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var actor = at(&turn, h.index);
    const d = actor.d;
    const grass = b.kernel.grass();
    for (54..74) |z| for (54..74) |x| {
        _ = grass.graze(actor.g, @intCast(x), @intCast(z), 0.91);
    };
    d.hunger = 0.99;
    d.thirst = 0.2;
    try expect(!try @import("territory.zig").rangeFar(&actor));
    for (0..20) |_| try expect(plants.pasture(b, d, actor.plan, actor.region, &actor.rng) == null);
    try expect(actor.plan.route.empty());
    d.thirst = 1;
    const before = d.health;
    const step = try run(b, 5 * clock.HZ);
    try equal(0, step.drinks);
    try expect(d.health < before and d.health > 0 and d.thirst == 1);
}

test "herd habitat: Triceratops grazes beside a tree and strips its leaves once the grass is gone, AI and played" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    Scene.fence(54, 74);
    for (55..73) |z| for (55..73) |x| {
        _ = m.setCell(@intCast(z * side + x), 0, 0, 0, 0, false);
    };
    const oak = 64 * side + 66;
    _ = m.setCell(oak, 0, 0, 1, 0, false);
    const h = try p.founder("triceratops", 64, 64, true);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const w = &b.plans[h.index].wild;
    const g = park.animals.Ground.now();
    const r = g.regionOf(d.x, d.z);
    d.thirst = 0;
    d.hunger = 0.6;
    for (0..30 * clock.HZ) |_| {
        _ = try run(b, 1);
        try expect(w.food != .tree);
    }
    try expect(d.hunger < 0.6 and !plants.grazedOff(b, d, r));
    const grass = b.kernel.grass();
    for (50..79) |z| for (50..79) |x| {
        _ = grass.graze(g, @intCast(x), @intCast(z), 1);
    };
    try expect(plants.grazedOff(b, d, r));
    d.hunger = 0.6;
    d.thirst = 0;
    for (0..60 * clock.HZ) |_| {
        _ = try run(b, 1);
        if (w.food == .tree and ai.state(d) == .eat) break;
    } else return error.NeverStrippedTheTree;
    try equal(oak, w.food_cell);
    _ = try run(b, 5 * clock.HZ);
    try expect(d.hunger < 0.6 and plants.damage(b, oak)[0] > 0);
}

test "herd habitat: a played Triceratops takes the grass under it before a tree, and leaves only when the grass is gone" {
    const control = @import("animal_control.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    Scene.fence(54, 74);
    for (55..73) |z| for (55..73) |x| {
        _ = m.setCell(@intCast(z * side + x), 0, 0, 0, 0, false);
    };
    const h = try p.founder("triceratops", 64, 64, true);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const w = &b.plans[h.index].wild;
    const g = park.animals.Ground.now();
    const cx = g.cellOf(d.x);
    const cz = g.cellOf(d.z);
    const oak = m.index(cx + 1, cz);
    _ = m.setCell(@intCast(oak), 0, 0, 1, 0, false);
    const grass = b.kernel.grass();
    const size: i32 = @intCast(grass.patch);
    for (50..79) |z| for (50..79) |x| {
        const at_x: i32 = @intCast(x);
        const at_z: i32 = @intCast(z);
        if (@divTrunc(at_x, size) != @divTrunc(cx, size) or @divTrunc(at_z, size) != @divTrunc(cz, size)) _ = grass.graze(g, at_x, at_z, 1);
    };
    d.hunger = 0.6;
    d.thirst = 0;
    try expect(try control.feed(&p.s, h));
    try equal(.grass, w.food);
    w.manual = .{};
    _ = grass.graze(g, cx, cz, 1);
    try expect(try control.feed(&p.s, h));
    try equal(.tree, w.food);
    try equal(@as(i32, @intCast(oak)), w.food_cell);
}

test "herd habitat: a fence closes the selected bank mid-walk, a bridge splits the pond and the next bank remains reachable after reload" {
    const Draft = @import("../../world/edit.zig").Draft;
    var p = try Scene.init(false);
    defer p.deinit();
    p.s.progress.mode = .sandbox;
    {
        var draft = try Draft.init(&p.s);
        defer draft.deinit();
        const g = &draft.grid;
        for (24..80) |z| for (24..80) |x| {
            g.heights[z * (side + 1) + x] = 5;
            const i = z * side + x;
            g.water[i] = @intFromBool(z >= 40 and z < 50 and x >= 45 and x <= 65 and !(x == 50 and z == 45));
            g.tree[i] = 0;
        };
        for ([_]u16{ 28, 75 }) |edge| {
            try draft.paint(.{ .tool = .high_fence, .axis = .x, .x = 28, .z = edge, .length = 47 });
            try draft.paint(.{ .tool = .high_fence, .axis = .z, .x = edge, .z = 28, .length = 47 });
        }
        try draft.publish(&p.s);
    }
    const b = &p.s.population.?.herd;
    const h = try p.founder("thescelosaurus", 33, 45, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    const drinker = at(&turn, h.index);
    const joined = try fish.pool(b, drinker.region);
    try equal(209, joined.cells.items.len);
    try equal(joined.bank(46 * side + 46), joined.bank(46 * side + 60));
    drinker.d.hunger = 0.11;
    drinker.d.thirst = 0.94;
    drinker.plan.think = 0;
    for (0..10) |_| try p.s.step();
    try equal(.to_water, ai.state(drinker.d));
    const first = drinker.plan.goal;
    try equal(44, @rem(first, side));
    try expect(drinker.plan.route.left() > 2);
    {
        var draft = try Draft.init(&p.s);
        defer draft.deinit();
        for (40..50) |z| {
            const i = z * side + 55;
            draft.grid.path[i] = 1;
            draft.grid.bridge[i] = park.map.BRIDGE_FOOT;
            draft.grid.deck[i] = 5;
        }
        try draft.paint(.{ .tool = .high_fence, .axis = .z, .x = 45, .z = 40, .length = 10 });
        try draft.publish(&p.s);
    }
    try expect(drinker.plan.route.empty() and drinker.plan.goal != first);
    try p.reload();
    try p.census();
    const restored = at(&turn, h.index);
    const divided = try fish.pool(b, restored.region);
    try equal(199, divided.cells.items.len);
    try expect(divided.bank(46 * side + 46) != divided.bank(46 * side + 60));
    try expect(divided.bank(46 * side + 55) == null and divided.bank(45 * side + 50) == null);
    for (0..700) |_| {
        const step = try run(b, 1);
        if (ai.state(restored.d) == .to_water) try expect(restored.plan.goal != first);
        if (step.drinks > 0) break;
        try expect(restored.d.thirst >= 0.94);
    }
    try equal(.drink, ai.state(restored.d));
    try expect(restored.plan.goal != first);
    _ = try run(b, needs.drink_s * clock.HZ);
    try expect(restored.d.thirst < 0.12);
}

test "herd habitat: prey scores separate injury and size and skip a blocked first approach" {
    const choose = @import("hunting_select.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const h = try p.founder("tyrannosaurus", 20, 30, null);
    const a = try p.founder("edmontosaurus", 25, 30, null);
    const c = try p.founder("edmontosaurus", 27, 30, null);
    try p.census();
    const d = k.dinoRow(h.index);
    const plan = &b.plans[h.index];
    const near = k.dinoRow(a.index);
    const far = k.dinoRow(c.index);
    d.hunger = 0.65;
    const r = park.animals.Ground.now().regionOf(d.x, d.z);
    const first = choose.pick(b, d, plan, r).?;
    try equal(a.index, first.row);
    plan.refused[0] = first.cell;
    try equal(c.index, choose.pick(b, d, plan, r).?.row);
    plan.refused[0] = -1;
    far.health = 0.59;
    try equal(c.index, choose.pick(b, d, plan, r).?.row);
    far.health = 1;
    far.growth = 0.65;
    try equal(c.index, choose.pick(b, d, plan, r).?.row);
    far.growth = 1;
    near.x = d.x + 46;
    far.x = d.x + 48;
    k.buildIndex();
    try equal(a.index, choose.pick(b, d, plan, r).?.row);
    near.health = 0.59;
    try equal(a.index, choose.pick(b, d, plan, r).?.row);
    near.x = d.x + 69.5;
    near.y = d.y + 10;
    far.x = d.x + 90;
    k.buildIndex();
    try expect(choose.pick(b, d, plan, r) == null);
    near.y = d.y;
    try equal(a.index, choose.pick(b, d, plan, r).?.row);
    near.x = d.x + 70;
    try expect(choose.pick(b, d, plan, r) == null);
}

test "herd habitat: only a young hunter near its own mother shares the catch through a save and a reused row" {
    const brood = @import("brood.zig");
    const hatch = @import("hatch.zig");
    const eco = @import("ecology.zig");
    var scene = try Scene.init(true);
    defer scene.deinit();
    const s = &scene.s;
    const pop = &s.population.?;
    const b = &pop.herd;
    const data = s.catalog.?.data();
    const mother = try scene.founder("deinonychus", 48, 50, false);
    const parent: u32 = @intFromFloat(b.kernel.dinoRow(mother.index).number);
    var brood_data = eco.Nest{ .id = 1, .cell = 48 * side + 50, .species = b.plans[mother.index].wild.species, .count = 1, .days = 1, .band = 0, .mother = parent, .sire = 0, .genes = .{ .{}, .{} } };
    const calf = try hatch.hatchNest(pop, data, .{ .x = 61, .z = 50, .species = "deinonychus" }, brood_data, 1);
    brood_data.mother = 0;
    const unrelated = try hatch.hatchNest(pop, data, .{ .x = 51, .z = 50, .species = "deinonychus" }, brood_data, 1);
    const before = s.economy.?.cash;
    b.kernel.dinoRow(mother.index).hunger = 0.2;
    b.kernel.dinoRow(calf.index).hunger = 0.90;
    b.kernel.dinoRow(unrelated.index).hunger = 0.90;
    for (0..clock.HZ) |_| try s.step();
    try expect(b.kernel.dinoRow(calf.index).hunger < 0.46);
    try expect(b.kernel.dinoRow(unrelated.index).hunger > 0.89);
    try expect(b.kernel.dinoRow(mother.index).hunger < 0.21);
    try equal(before, s.economy.?.cash);
    try scene.reload();
    try equal(parent, b.plans[calf.index].wild.mother);
    var turn = ai.Turn{ .batch = b };
    const mom = b.kernel.dinoRow(mother.index);
    const young = at(&turn, calf.index);
    const d = young.d;
    d.growth = 0.49;
    d.hunger = 0.90;
    mom.x = @round(mom.x); // Keep the exact 50 m subtraction representable.
    d.x = mom.x + 50;
    d.y = mom.y;
    d.z = mom.z;
    b.kernel.buildIndex();
    brood.shareMeal(&young);
    try equal(0.90, d.hunger);
    d.x -= 0.01;
    b.kernel.buildIndex();
    mom.hunger = 0.63;
    brood.shareMeal(&young);
    try equal(0.63, d.hunger);
    try equal(0.63, mom.hunger);
    mom.hunger = 0.2;
    brood.shareMeal(&young);
    try equal(0.45, d.hunger);
    d.hunger = 0.25;
    brood.shareMeal(&young);
    try equal(0.25, d.hunger);
    d.hunger = 0.9;
    d.growth = 0.5;
    brood.shareMeal(&young);
    try equal(0.9, d.hunger);
    d.growth = 0.49;
    b.kernel.env.reserve = false;
    brood.shareMeal(&young);
    try equal(0.9, d.hunger);
    b.kernel.env.reserve = true;
    try expect(try pop.remove(&s.visitors, mother));
    const replacement = try scene.founder("deinonychus", 54, 50, false);
    try equal(mother.index, replacement.index);
    try expect(mother.generation != replacement.generation);
    b.kernel.buildIndex();
    const orphan = at(&turn, calf.index);
    brood.shareMeal(&orphan);
    try equal(0.9, orphan.d.hunger);
    try equal(before, s.economy.?.cash);
}

// Fed, watered and content: nothing but the walk on its mind.
fn content(b: *@import("dinos.zig").DinoBatch, ids: []const usize) void {
    for (ids) |i| {
        const d = b.kernel.dinoRow(i);
        d.hunger = 0;
        d.thirst = 0;
        b.plans[i].wild.comfort = 1;
    }
}

// Matt (2026-12-19): an animal crosses water it can wade, and a swimmer any
// water, instead of squeezing along a strip of land beside a pond.
test "herd habitat: swimmers cross a deep pond, a wader goes round by the strip and only shallow water is waded" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    Scene.fence(26, 82);
    p.s.progress.mode = .park;
    // A pond fills the exhibit from west to east but for one cell of land
    // along its north fence. Flat ground at 0 m: the water level is its depth.
    for (27..82) |z| for (40..61) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const spino = try p.founder("spinosaurus", 34, 60, false);
    const croc = try p.founder("deinosuchus", 34, 66, false);
    // Far enough from the swimmers not to give way to them.
    const duck = try p.founder("edmontosaurus", 34, 78, false);
    m.water_level = 4;
    try p.census();
    const all = [_]usize{ spino.index, croc.index, duck.index };
    const goals = [_]i32{ 60 * side + 68, 66 * side + 68, 78 * side + 68 };
    var turn = ai.Turn{ .batch = b };
    for (all, goals) |i, goal| {
        const d = b.kernel.dinoRow(i);
        d.hunger = 0;
        d.thirst = 0;
        b.kernel.dino_wet.items[i] = water.crossing(b, i);
        var r = at(&turn, i);
        try expect(try r.routeTo(goal, .wander));
    }
    var wet: [3]usize = @splat(0);
    var north: [3]bool = @splat(false);
    var home: [3]bool = @splat(false);
    var blocked: u64 = 0;
    for (0..240 * clock.HZ) |_| {
        content(b, &all);
        blocked += (try run(b, 1)).blocked;
        for (all, goals, 0..) |i, goal, k| {
            if (home[k]) continue;
            const d = b.kernel.dinoRow(i);
            const c = m.cellOf(d.x, d.z);
            if (m.isWater(c.x, c.z)) wet[k] += 1;
            if (c.z <= 27) north[k] = true;
            if (c.x == @rem(goal, side) and c.z == @divTrunc(goal, side)) home[k] = true;
            // Never counted out of its exhibit while it crosses.
            try equal(m.regionOf(30, 30), b.kernel.dino_region.items[i]);
        }
        if (home[0] and home[1] and home[2]) break;
    }
    try expect(home[0] and home[1] and home[2] and blocked == 0);
    // Both swimmers went straight across, the wader (4 m is over its head)
    // round by the strip, dry.
    try expect(wet[0] > 0 and !north[0]);
    try expect(wet[1] > 0 and !north[1]);
    try expect(wet[2] == 0 and north[2]);
    // The tall swimmer lies low in any water (Matt, 2026-12-22): at its own
    // depth in a lake, legs folded below a pond's bed, on its feet at the edge.
    {
        const lurker = @import("../wildlife/lurker.zig");
        const s = b.kernel.dinoRow(spino.index);
        s.x, s.z = .{ 101, 121 };
        const ride = b.ecology.species[b.plans[spino.index].wild.species].float * water.size(&b.plans[spino.index], s);
        m.water_level = ride + 1;
        try t.expectApproxEqAbs(1, lurker.rest(b, spino.index), 1e-6);
        m.water_level = ride / 3;
        try t.expectApproxEqAbs(-ride / 2, lurker.rest(b, spino.index), 1e-6);
        m.water_level = 0.05 * ride;
        try equal(0, lurker.rest(b, spino.index));
    }
    // At 1 m the same wader walks through the water instead.
    m.water_level = 1;
    const d = b.kernel.dinoRow(duck.index);
    d.x = 2 * 34 + 1;
    d.z = 2 * 78 + 1;
    try p.census();
    b.kernel.dino_wet.items[duck.index] = water.crossing(b, duck.index);
    var r = at(&turn, duck.index);
    try expect(try r.routeTo(goals[2], .wander));
    var waded = false;
    for (0..240 * clock.HZ) |_| {
        content(b, &.{duck.index});
        _ = try run(b, 1);
        const c = m.cellOf(d.x, d.z);
        if (m.isWater(c.x, c.z)) waded = true;
        if (c.x == 68 and c.z == 78) break;
    } else return error.NeverArrived;
    try expect(waded);
}

test "herd habitat: a mother grazer returns to her clutch, feeds round it, and her herd watches it with her" {
    const brood = @import("brood.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const hen = try p.founder("edmontosaurus", 40, 50, false);
    const mate = try p.founder("edmontosaurus", 42, 50, true);
    try p.census();
    const w = &b.plans[hen.index].wild;
    b.plans[mate.index].wild.band = w.band;
    const cell = 50 * side + 60;
    b.ecology.next_nest = 2;
    try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .cell = cell, .species = w.species, .count = 3, .days = 1, .band = w.band, .mother = @intFromFloat(b.kernel.dinoRow(hen.index).number), .sire = 0, .genes = @splat(.{}) });
    const nest = &b.ecology.nests.items[0];
    var turn = ai.Turn{ .batch = b };
    var r = at(&turn, hen.index);
    r.d.hunger = 0.6;
    try expect(!brood.guarded(b, nest, null));
    try expect(try brood.tend(&r));
    try equal(cell, r.plan.goal);
    // Her pasture is the ground round the eggs until she is hungry.
    const home = .{ r.d.x, r.d.z };
    r.d.x, r.d.z = .{ r.center(cell).x + 8, r.center(cell).z };
    for (0..20) |_| {
        const patch = plants.pasture(b, r.d, r.plan, r.region, &r.rng) orelse continue;
        try expect(@abs(@rem(patch, side) - 60) <= 7 and @abs(@divTrunc(patch, side) - 50) <= 7);
    }
    r.d.x, r.d.z = home;
    r.d.hunger = 0.75;
    try expect(!try brood.tend(&r));
    r.d.hunger = 0.6;
    ai.pause(r.plan, r.d, .idle, 0);
    // A herd mate beside the eggs frees her. A stranger does not.
    const spot = park.world.get().map.cellCenter(61, 50);
    const d = b.kernel.dinoRow(mate.index);
    d.x, d.z = .{ spot.x, spot.z };
    b.kernel.buildIndex();
    try expect(brood.guarded(b, nest, hen.index));
    try expect(!try brood.tend(&r));
    b.plans[mate.index].wild.band = w.band + 50;
    try expect(!brood.guarded(b, nest, hen.index));
}

test "herd habitat: a rested grazer with no male near walks to one, and a lone herd joins its own kind far off" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const hen = try p.founder("thescelosaurus", 20, 60, false);
    const mate = try p.founder("thescelosaurus", 110, 60, true);
    try p.census();
    const w = &b.plans[hen.index].wild;
    const every = w.kind.profile().every;
    // Both have wandered off alone. Within a census or two they are one band.
    try equal(w.band, b.plans[mate.index].wild.band);
    try equal(.mate_far, w.breeding);
    // Her rest runs on to the end without him, but she does not lay.
    w.breed_days = every;
    try p.census();
    w.breed_days = every * 0.96;
    for (0..3) |_| try p.census();
    try expect(w.breed_days > every * 0.96 and w.breed_days < every);
    try equal(0, b.ecology.nests.items.len);
    const d = b.kernel.dinoRow(hen.index);
    d.hunger = 0;
    d.thirst = 0;
    var turn = ai.Turn{ .batch = b };
    var r = at(&turn, hen.index);
    try expect(try r.seekMate());
    const m = b.kernel.dinoRow(mate.index);
    m.hunger = 0;
    // She gets there, stopping to graze or drink on the way, and doesn't
    // set out again from beside him.
    var walked: usize = 0;
    for (0..8 * 60 * clock.HZ) |_| {
        _ = try run(b, 1);
        if (ai.state(d) == .follow) walked += 1;
        if (park.animals.hyp(d.x - m.x, d.z - m.z) < 25) break;
    }
    try expect(walked > 30 * clock.HZ and park.animals.hyp(d.x - m.x, d.z - m.z) < 25);
    r = at(&turn, hen.index);
    try expect(!try r.seekMate());
    m.beaten = 30;
    d.x -= 100;
    try expect(!try r.seekMate());
    m.beaten = 0;
    // A male of another herd beside her will do as the father.
    b.plans[mate.index].wild.band = w.band + 50;
    d.x, d.z = .{ m.x + 5, m.z };
    d.hunger = 0;
    d.thirst = 0;
    w.breed_days = every;
    try p.census();
    try equal(1, b.ecology.nests.items.len);
}
