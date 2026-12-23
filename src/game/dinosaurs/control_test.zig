//! Controlled animal actions, including the point of contact mid-animation.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const Scene = @import("life_test.zig").Scene;
const control = @import("animal_control.zig");
const stock = @import("../wildlife/stock_birth.zig");
const Bite = @import("ecology.zig").Bite;
const ai = @import("behavior.zig");
const needs = @import("needs.zig");
const clock = @import("../../integration/clock.zig");
const side = 128;

test "herd control: a moving animal cannot drink or feed, the other action interrupts and meat stops when a carcass disappears" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const m = &park.world.get().map;
    _ = m.setCell(40 * side + 39, park.map.WATER, 0, 0, 0, false);
    const h = try p.founder("allosaurus", 40, 40, false);
    const grazer = try p.founder("edmontosaurus", 48, 48, false);
    const goat = try stock.grown(b, sp.GOAT, 41, 40);
    try p.census();
    // Every animal has an attack: a grazer kicks and a goat rears.
    try expect(try control.strike(s, grazer, 1, 0));
    try expect(try control.strikeStock(s, goat, 1, 0));
    control.releaseControl(s, grazer);
    control.releaseStock(s, goat);
    const d = b.kernel.dinoRow(h.index);
    const meal = b.kernel.stockRow(0);
    meal.put(an.SF.SF_DEAD, true);
    b.stock.extra[0].meat_kg = 40;
    d.hunger = 0.75;
    d.thirst = 0.6;
    d.heading = -std.math.pi / 2.0; // the water lies west, the carcass east
    try control.steer(s, h, 0, 1, false, false);
    try expect(!try control.drink(s, h) and !try control.feed(s, h));
    try control.steer(s, h, 0, 0, false, false);
    try expect(try control.drink(s, h));
    // It takes the water in as it drinks, and walking off ends that.
    try control.dinoTick(b, h.index, control.drink_time - 0.05);
    const left = d.thirst;
    try std.testing.expectApproxEqAbs(0.6 - (control.drink_time - 0.05) / needs.drink_s, left, 1e-9);
    try control.steer(s, h, 0, 1, false, false);
    try control.dinoTick(b, h.index, 0.1);
    try equal(left, d.thirst);
    try control.steer(s, h, 0, 0, false, false);
    try expect(try control.drink(s, h));
    try expect(try control.feed(s, h));
    try equal(.idle, ai.state(d));
    for (0..150) |_| {
        try control.dinoTick(b, h.index, clock.TICK);
        if (ai.state(d) == .eat) break;
        try equal(0.75, d.hunger);
    }
    try control.dinoTick(b, h.index, 0.2);
    try expect(d.hunger < 0.75 and b.stock.extra[0].meat_kg < 40);
    try control.steer(s, h, 0, 1, false, false);
    try control.steer(s, h, 0, 0, false, false);
    d.heading = -std.math.pi / 2.0;
    try expect(try control.drink(s, h));
    try equal(-1, d.target);
    // One press lasts until it is full, one dip after another.
    const dry = d.thirst;
    var ticks: usize = 0;
    while (ai.state(d) == .drink) : (ticks += 1) {
        try expect(ticks < 700);
        try control.dinoTick(b, h.index, clock.TICK);
    }
    try expect(@as(f64, @floatFromInt(ticks)) > 0.9 * dry * needs.drink_s * clock.HZ);
    try equal(0, d.thirst);
    try equal(.idle, ai.state(d));
    try expect(try control.feed(s, h));
    d.heading = std.math.pi / 2.0;
    const hunger = d.hunger;
    b.stock.extra[0].meat_kg = 0;
    try control.dinoTick(b, h.index, 0.1);
    try equal(hunger, d.hunger);
    try equal(.idle, ai.state(d));
    control.releaseControl(s, h);
    try expect(@as(u32, @intFromFloat(d.dflags)) & an.DF.DF_CONTROLLED == 0);
}

test "herd control: a played animal turns round to the water at its own pace before it drinks" {
    // West is behind it, so it turns all the way round. North-west and west
    // are both water in the second round, and it takes the shorter turn.
    for ([_][]const u8{ "tyrannosaurus", "deinonychus", "brachiosaurus" }) |name| {
        for ([_]f64{ std.math.pi / 2.0, -0.6 }) |start| {
            var p = try Scene.init(true);
            defer p.deinit();
            const s = &p.s;
            const m = &park.world.get().map;
            for (39..42) |z| _ = m.setCell(@intCast(z * side + 39), park.map.WATER, 0, 0, 0, false);
            const h = try p.founder(name, 40, 40, false);
            try p.census();
            try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
            const d = s.population.?.herd.kernel.dinoRow(h.index);
            d.heading = start;
            d.pheading = start;
            d.thirst = 0.6;
            const cap = an.Animals.turnCap(d, true, 0) * clock.TICK;
            try s.submit(.{ .animal = .drink });
            var last = d.heading;
            var turned: f64 = 0;
            var rate: f64 = 0;
            var ticks: usize = 0;
            while (d.thirst > 0.1) : (ticks += 1) {
                try expect(ticks < 560);
                try s.step();
                const by = park.map.wrapPi(d.heading - last);
                last = d.heading;
                // Never faster than its cap, gathering pace over several ticks.
                try expect(@abs(by) <= cap + 1e-9);
                try expect(@abs(by - rate) <= cap * 0.35 or @abs(by) < 1e-9);
                rate = by;
                turned += @abs(by);
                const left = @abs(park.map.wrapPi(@import("../wildlife/forage.zig").waterHeading(d.x, d.z, d.heading).? - d.heading));
                if (ai.state(d) == .drink) try expect(left < 0.36);
            }
            try expect(turned < std.math.pi);
            if (start < 0) try expect(turned < 0.6);
            if (start > 0) try expect(turned > 1);
        }
    }
}

test "herd control: a goat turns to the water over several ticks" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = park.world.get().map.setCell(40 * side + 39, park.map.WATER, 0, 0, 0, false);
    const n = try stock.grown(b, sp.GOAT, 40, 40);
    try p.census();
    const goat = b.kernel.stockRow(0);
    goat.heading = std.math.pi / 2.0;
    goat.thirst = 0.6;
    try expect(try control.drinkStock(&p.s, n));
    var ticks: usize = 0;
    while (goat.thirst > 0.1) : (ticks += 1) {
        try expect(ticks < 420);
        const before = goat.heading;
        try control.needs(b, clock.TICK);
        b.kernel.stockTurned(0, clock.TICK);
        control.moveStock(&p.s, clock.TICK);
        try expect(@abs(park.map.wrapPi(goat.heading - before)) <= 3.2 * clock.TICK + 1e-9);
    }
    try expect(@abs(park.map.wrapPi(goat.heading + std.math.pi / 2.0)) < 0.35);
}

// Matt, 2026-12-22: "pigs and goats are exempt from the inertia rules that
// prevent instantaneous pivoting."
test "herd control: a goat and a pig, played or bolting, come round in a curve, quicker than a raptor" {
    for ([_]usize{ park.spatial.GOAT, park.spatial.PIG }) |kind| for ([_]bool{ true, false }) |played| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const k = b.kernel;
        const n = try stock.grown(b, kind, 40, 40);
        try p.census();
        const a = k.stockRow(0);
        a.heading = 0;
        a.pheading = 0;
        a.speed = k.kinds[kind].run;
        if (!played) {
            // What scares it stands right in front of it.
            a.state = an.ST.ST_FLEE;
            a.scare_t = 100;
            a.threat_x = a.x + 0.1;
            a.threat_z = a.z + 30;
            a.put(an.SF.SF_THREAT, true);
        }
        var ticks: usize = 0;
        var most: f64 = 0;
        var last: f64 = 0;
        while (@abs(park.map.wrapPi(a.heading - std.math.pi)) > 0.2) : (ticks += 1) {
            try expect(ticks < 3 * clock.HZ);
            k.stockTurned(0, clock.TICK);
            const x = a.x;
            const z = a.z;
            if (played) {
                try control.steerStock(&p.s, n, 0, -1, true, false);
                control.moveStock(&p.s, clock.TICK);
            } else k.stockMove(clock.TICK);
            const turn = park.map.wrapPi(a.heading - a.pheading) / clock.TICK;
            // It gathers its turn, and goes only the way it faces.
            if (ticks == 0) try expect(@abs(turn) < 1.7);
            try expect(turn * last >= 0);
            const dx = a.x - x;
            const dz = a.z - z;
            try expect(an.hyp(dx, dz) > 0.001);
            try expect(@sin(a.heading) * dx + @cos(a.heading) * dz > 0.99 * an.hyp(dx, dz));
            last = turn;
            most = @max(most, @abs(turn));
        }
        try expect(ticks > clock.HZ / 2);
        // More than any dinosaur's agility at a run (`Animals.turnCap`).
        try expect(most > 2.56 and most <= 6.4 + 1e-9);
    };
}

test "herd control: a played goat runs along a fence at an angle without slowing to a crawl" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    for (20..60) |z| _ = m.setEdge(1, @intCast(z * (side + 1) + 41), park.map.FENCE_HIGH);
    const n = try stock.grown(b, park.spatial.GOAT, 40, 30);
    try p.census();
    const a = b.kernel.stockRow(0);
    a.heading = std.math.pi / 4.0;
    a.pheading = a.heading;
    const z = a.z;
    for (0..3 * clock.HZ) |_| {
        b.kernel.stockTurned(0, clock.TICK);
        try control.steerStock(&p.s, n, 1, 1, true, false);
        control.moveStock(&p.s, clock.TICK);
    }
    try expect(a.x < 82 and a.z - z > 8);
}

test "herd control: jaws resolve a fresh target at 34 percent, miss behind a fence and do not double hit" {
    for ([_]bool{ false, true }) |wall| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const h = try p.founder("deinonychus", 40, 40, false);
        _ = try stock.grown(b, sp.PIG, 41, 40);
        _ = try stock.grown(b, sp.GOAT, 46, 40);
        try p.census();
        const pig = b.kernel.stockRow(0);
        const goat = b.kernel.stockRow(1);
        try expect(try control.strike(&p.s, h, 1, 0));
        try expect(!try control.strike(&p.s, h, 1, 0));
        try control.dinoTick(b, h.index, Bite.raptor * (control.impact - 0.001));
        try equal(1, pig.health);
        try equal(1, goat.health);
        const d = b.kernel.dinoRow(h.index);
        pig.x, goat.x = .{ goat.x, d.x + 1.1 };
        goat.z = d.z;
        if (wall) _ = park.world.get().map.setEdge(1, 40 * (side + 1) + 41, park.map.FENCE_HIGH);
        b.kernel.buildIndex();
        try control.dinoTick(b, h.index, Bite.raptor * 0.002);
        try equal(1, pig.health);
        try equal(!wall, goat.health < 1);
        const after = goat.health;
        try control.dinoTick(b, h.index, Bite.raptor);
        try equal(after, goat.health);
    }
}

test "herd control: rooting breaks on movement and pig tusks rise through one directional strike within the animal's reach" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const h = try p.founder("deinonychus", 40, 40, false);
    const n = try stock.grown(b, sp.PIG, 41, 40);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const pig = b.kernel.stockRow(0);
    pig.hunger = 0.8;
    try expect(try control.feedStock(&p.s, n));
    try equal(an.ST.ST_GRAZE, pig.state);
    try control.needs(b, 0.4);
    try expect(pig.hunger < 0.8);
    try control.steerStock(&p.s, n, 1, 0, false, false);
    try equal(.none, b.stock.social[0].manual.action);
    try expect(!pig.has(an.SF.SF_HEAD_DOWN));
    try control.steerStock(&p.s, n, 0, 0, false, false);
    // Between where a piglet's tusks carry and where a grown boar's do.
    pig.growth = 0;
    const young = @import("strike.zig").vicinity(b, 0, true);
    pig.growth = 1;
    const grown = @import("strike.zig").vicinity(b, 0, true);
    b.kernel.buildIndex();
    var raptor: ?park.spatial.Entry = null;
    var it = b.kernel.index.near(d.x, d.z, 1);
    while (it.next()) |e| if (e.kind() == park.spatial.DINO) {
        raptor = e;
    };
    pig.x = d.x + @import("strike.zig").targetRadius(b, raptor.?) + (young + grown) / 2;
    b.kernel.buildIndex();
    for (0..3) |sample| {
        pig.growth = if (sample == 1) 0 else 1;
        const before = d.health;
        try expect(try control.strikeStock(&p.s, n, if (sample == 0) 1 else -1, 0));
        try control.needs(b, Bite.pig * 0.33);
        try equal(before, d.health);
        try control.needs(b, Bite.pig * 0.02);
        try equal(sample == 2, d.health < before);
        try control.needs(b, Bite.pig);
    }
    try t.expectApproxEqAbs(@as(f64, 0.78), control.goreHead(Bite.pig * 0.78), 1e-8);
    try t.expectApproxEqAbs(@as(f64, -0.58), control.goreHead(Bite.pig * 0.54), 1e-8);
    try t.expectApproxEqAbs(@as(f64, 0), control.goreHead(0), 1e-8);
    try expect(pig.head >= 0 and pig.head <= 1);
}

test "herd control: hold a long body along a pond, turn at each fence corner and release at the wall" {
    for ([_]bool{ false, true }) |reverse| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = &park.world.get().map;
        Scene.fence(26, 76);
        // 10 m lane between the pond and north fence, wider at each end.
        for (31..57) |z| for (37..65) |x| {
            _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
        };
        const h = try p.founder("brachiosaurus", 51, 28, false);
        try p.census();
        const d = b.kernel.dinoRow(h.index);
        const sign: f64 = if (reverse) -1 else 1;
        d.heading = sign * std.math.pi / 2.0;
        const start = d.x;
        var travel: f64 = 0;
        var turns: f64 = 0;
        var round = false;
        const fixture = @import("behavior_test.zig");
        for (0..675) |tick| {
            if (!round and (d.x - start) * sign > 31) round = true;
            const halted = tick >= 555;
            try control.steer(&p.s, h, if (round or halted) 0 else sign, if (round and !halted) 1 else 0, !halted, false);
            const x = d.x;
            const z = d.z;
            const heading = d.heading;
            _ = try fixture.run(b, 1);
            travel += an.hyp(x - d.x, z - d.z);
            turns += @abs(@mod(d.heading - heading + std.math.pi, std.math.tau) - std.math.pi);
            var parts: [3]park.map.Shape = undefined;
            try expect(m.bodyFence(d.x, d.z, d.heading, an.Animals.bodyOf(d, &parts), park.map.BODY_ALL) <= 0.0001);
        }
        try expect(travel > 80);
        try expect(round and d.z > 100 and d.speed < 0.1);
        try expect(turns < std.math.tau);
        control.releaseControl(&p.s, h);
        const x = d.x;
        const z = d.z;
        _ = try fixture.run(b, 900);
        try expect(an.hyp(d.x - x, d.z - z) > 2);
    }
}

test "herd control: one edge predator, a nearby fence, stale quarry handles and a recycled row" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const m = &park.world.get().map;
    const h = try p.founder("deinonychus", 123, 30, false);
    const neighbor = try p.founder("thescelosaurus", 124, 31, false);
    _ = try stock.grown(b, sp.GOAT, 124, 30);
    _ = try stock.grown(b, sp.GOAT, 126, 30);
    try p.census();
    const d = k.dinoRow(h.index);
    const goat = k.stockRow(0);
    const g = an.Ground.now();
    const region = g.regionOf(d.x, d.z);
    goat.region = @floatFromInt(region);
    try equal(0, k.stockNearest(d.x, d.y, d.z, region));
    d.speed = 2 * d.walk;
    const act = k.keepClear(0, goat);
    try equal(an.ACT.ACT_BOLT, act & an.ACT.ACT_MASK);
    try equal(h.index, act >> an.ACT.ACT_SHIFT);
    try equal(1, k.countNear(255, 61, 12, 1 << sp.DINO, sp.CARNIVORE, sp.DEAD));
    try expect(m.setEdge(1, 30 * (side + 1) + 124, park.map.FENCE_HIGH));
    try expect(!g.clear(d.x, d.z, goat.x, goat.z));
    const hunted = k.dinoRow(neighbor.index);
    hunted.skip = @floatFromInt(h.index);
    try expect(@import("dino_damage.zig").hurt(b, h.index, 1_000_000, null));
    k.buildIndex();
    try equal(0, k.keepClear(0, goat));
    try equal(0, k.countNear(255, 61, 12, 1 << sp.DINO, sp.CARNIVORE, sp.DEAD));
    try equal(1, k.countNear(255, 61, 12, 1 << sp.DINO, sp.DEAD, 0));
    try expect(try p.s.population.?.remove(&p.s.visitors, h));
    try equal(-1, hunted.skip);
    const fresh = try p.founder("thescelosaurus", 123, 30, false);
    try equal(h.index, fresh.index);
    try expect(!fresh.eql(h));
    try expect(!control.controllable(&p.s, h) and control.controllable(&p.s, fresh));
    k.buildIndex();
    try equal(2, k.countNear(255, 61, 12, 1 << sp.DINO, 0, sp.CARNIVORE | sp.DEAD));
    try equal(0, k.countNear(255, 61, 12, 1 << sp.DINO, sp.DEAD, 0));
    try equal(0, k.keepClear(0, goat));
    @import("hunting.zig").perish(b, 0, goat, false);
    k.buildIndex();
    const point = k.dinoRow(fresh.index);
    try equal(1, k.stockNearest(point.x, point.y, point.z, g.regionOf(point.x, point.z)));
}

test "herd control: release a swimming pig far from the bank and restore its own movement" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    const n = try stock.grown(b, sp.PIG, 64, 64);
    for (32..97) |z| for (32..97) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    try p.census();
    const pig = b.kernel.stockRow(0);
    try control.steerStock(&p.s, n, 1, 0, true, false);
    try expect(control.swimming(pig));
    control.moveStock(&p.s, 0.2);
    const x = pig.x;
    const z = pig.z;
    control.releaseStock(&p.s, n);
    try expect(!control.swimming(pig) and !pig.has(an.SF.SF_CONTROLLED));
    try expect(an.hyp(pig.x - x, pig.z - z) > 60);
    try equal(pig.px, pig.x);
    try equal(pig.pz, pig.z);
    const bank = m.cellOf(pig.x, pig.z);
    try expect(an.Ground.now().walkable(@intCast(bank.x), @intCast(bank.z)));
    try equal(an.ST.ST_GRAZE, pig.state);
    try equal(0, pig.think);
}

test "herd control: a sow defends her own young, a boar covers the herd and a beaten hunter gives up" {
    const hunting = @import("hunting.zig");
    const routines = @import("../wildlife/stock_routine.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const h = try p.founder("deinonychus", 40, 40, false);
    _ = try stock.grown(b, sp.PIG, 41, 40);
    _ = try stock.grown(b, sp.PIG, 42, 40);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const parent = b.kernel.stockRow(0);
    const child = b.kernel.stockRow(1);
    parent.put(an.SF.SF_MALE, false);
    parent.growth = 1;
    parent.health = 1;
    parent.x = d.x + 1;
    parent.z = d.z;
    parent.band = 1;
    child.growth = 0.1;
    child.mother = -1;
    child.band = 1;
    var turn = hunting.Herd{ .batch = b };
    var rec: [an.REC_W]f64 = @splat(0);
    rec[@backingInt(an.Rec.R_FLAGS)] = an.RF.RF_HUNTER;
    rec[@backingInt(an.Rec.R_HUNTER)] = @floatFromInt(h.index);
    d.state = an.DS.DS_HUNT;
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.AFTER_STOCK);
    d.target = 1;
    d.hunger = 0.4;
    d.health = 1;
    d.growth = 0.1;
    try expect(!try routines.defend(&turn, 0, parent, &rec, 0.1));
    try expect(!try routines.defend(&turn, 1, child, &rec, 0.1));
    child.mother = 0;
    try expect(try routines.defend(&turn, 0, parent, &rec, 0.1));
    // The tusks land a third of the way into the strike (Strike.stockTick).
    try equal(.strike, b.stock.social[0].manual.action);
    try equal(1, d.health);
    try control.needs(b, Bite.pig * 0.35);
    try expect(d.health < 1);
    try equal(90, d.hunt_rest);
    try equal(-1, d.target);
    try expect(ai.state(d) == .flee or ai.state(d) == .watch);
    try expect(!try routines.defend(&turn, 0, parent, &rec, 0.1));
    try equal(-1, b.stock.social[0].opponent);
    try control.needs(b, Bite.pig);
    try equal(.none, b.stock.social[0].manual.action);

    b.stock.social[0].tussle_cool = 0;
    parent.put(an.SF.SF_MALE, true);
    child.mother = -1;
    d.growth = 1;
    d.state = an.DS.DS_HUNT;
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) | sp.AFTER_STOCK);
    d.target = 1;
    d.hunt_rest = 0;
    d.health = 0.5;
    d.hunger = 0.96;
    child.band = 2;
    try expect(!try routines.defend(&turn, 0, parent, &rec, 0.1));
    child.band = 1;
    try expect(try routines.defend(&turn, 0, parent, &rec, 0.1));
    try control.needs(b, Bite.pig * 0.35);
    try expect(d.health < 0.5);
    try equal(an.DS.DS_HUNT, d.state);
    try equal(0, d.hunt_rest);
    try control.needs(b, Bite.pig);
    d.hunger = 0.4;
    try expect(try routines.defend(&turn, 0, parent, &rec, 0.1));
    try control.needs(b, Bite.pig * 0.35);
    try equal(25, d.hunt_rest);
    try equal(-1, d.target);
}

test "herd control: a pig reverting to flight raises the alarm if the attacker persists" {
    const hunting = @import("hunting.zig");
    const routines = @import("../wildlife/stock_routine.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const h = try p.founder("deinonychus", 40, 40, false);
    _ = try stock.grown(b, sp.PIG, 41, 40);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const pig = b.kernel.stockRow(0);
    pig.health = 1;
    pig.growth = 1;
    b.stock.social[0].opponent = @intCast(h.index);
    b.stock.social[0].rest = 0.05;
    var turn = hunting.Herd{ .batch = b };
    const rec: [an.REC_W]f64 = @splat(0);
    d.state = an.DS.DS_HUNT;
    try expect(!try routines.defend(&turn, 0, pig, &rec, 0.1));
    try equal(-1, b.stock.social[0].opponent);
    try equal(2, pig.scare_t);
    try expect(pig.has(an.SF.SF_THREAT));
    try equal(d.x, pig.threat_x);
    try equal(d.z, pig.threat_z);
}
