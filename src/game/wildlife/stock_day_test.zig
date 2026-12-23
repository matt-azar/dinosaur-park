//! Repeat HerdTest's six-goat lookout, wallow, weather and lost-bank
//! trials with the simulation's normal stock senses, movement and poses.
const std = @import("std");
const check = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const birth = @import("stock_birth.zig");
const clock = @import("../../integration/clock.zig");
const Hz = clock.HZ;

fn animal(p: *Scene, kind: usize, x: u16, z: u16) !*an.Stock {
    const b = &p.s.population.?.herd;
    _ = try birth.grown(b, kind, x, z);
    const row = b.kernel.stock.used - 1;
    const a = b.kernel.stockRow(row);
    a.hunger = 0.1;
    a.thirst = 0.1;
    a.band = 1;
    a.think = 0;
    a.put(SF.SF_MALE, row == 0);
    return a;
}

fn time(p: *Scene, fraction: f64) void {
    p.s.time.tick = @intFromFloat(p.s.population.?.herd.kernel.tune.Game_DAY_LENGTH * fraction * Hz);
}

fn step(p: *Scene) !void {
    const s = &p.s;
    const b = &s.population.?.herd;
    s.time.tick += 1;
    park.world.get().tick = s.time.tick;
    b.kernel.buildIndex();
    try @import("../dinosaurs/hunting.zig").move(b, s.time.tick, clock.TICK);
    try birth.advance(s);
}

fn pond(x: usize, water: bool) void {
    const m = &park.world.get().map;
    for (x..x + 4) |cx| for (48..54) |cz| {
        _ = m.setCell(@intCast(128 * cz + cx), if (water) park.map.WATER else 0, 0, 0, 0, false);
    };
    m.settle();
}

test "stock day: compare six goats grazing and keeping watch for two minutes before darkness" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    for (0..6) |i| _ = try animal(&p, sp.GOAT, @intCast(44 + i % 3 * 2), @intCast(44 + i / 3 * 2));
    time(&p, 0.30);
    var still: usize = 0;
    var grazing: usize = 0;
    var watched: usize = 0;
    const samples = 120 * Hz;
    for (0..samples) |_| {
        try step(&p);
        var lookout = false;
        for (0..6) |i| {
            const a = k.stockRow(i);
            still += @intFromBool(a.speed < 0.05);
            grazing += @intFromBool(a.state == ST.ST_GRAZE and a.has(SF.SF_HEAD_DOWN));
            if (a.state == ST.ST_WATCH) lookout = true;
        }
        watched += @intFromBool(lookout);
    }
    try check.expect(watched > 15 * samples / 100);
    try check.expect(still > 6 * samples / 2 and still < 6 * samples);
    try check.expect(grazing > 6 * samples / 10);
    // The clock jump may catch an intact grazing route. Finish it
    // instead of yanking the animals to bed in the middle of a step.
    time(&p, 0.95);
    var bedtime: usize = 0;
    for (1..50 * Hz) |tick| {
        try step(&p);
        var asleep: usize = 0;
        for (0..6) |i| asleep += @intFromBool(k.stockRow(i).state == ST.ST_REST);
        if (asleep == 6) {
            bedtime = tick;
            break;
        }
    }
    try check.expect(bedtime > 0);
}

test "stock day: a pig lies in fresh mud at noon, the wallow cools down and the mud dries" {
    var p = try Scene.init(true);
    defer p.deinit();
    pond(64, true);
    const b = &p.s.population.?.herd;
    const pig = try animal(&p, sp.PIG, 63, 50);
    time(&p, 0.45);
    var pose: [an.Animals.INSTANCE]f32 = undefined;
    var lying = false;
    var began: ?usize = null;
    var ended: ?usize = null;
    for (0..100 * Hz) |tick| {
        try step(&p);
        b.kernel.stockPose(pig, 1, clock.TICK, &pose);
        if (pig.state == ST.ST_WALLOW) {
            try check.expect(ended == null);
            if (began == null) began = tick;
            if (pig.lie > 0.9 and pig.mud > 0.99 and pose[19] > 15.90) lying = true;
        } else if (began != null and ended == null) ended = tick;
    }
    try check.expect(lying and began != null and ended != null);
    const duration = ended.? - began.?;
    try check.expect(duration >= 24 * Hz and duration <= 46 * Hz);
    try check.expect(pig.mud > 0 and pig.mud < 0.99 and b.stock.social[0].pastime_cool > 100);
}

test "stock day: midday shade and storm cover require walking to trees" {
    for ([_]bool{ true, false }) |storm| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = &park.world.get().map;
        b.ecology.storm = storm;
        for (49..52) |x| for (49..52) |z| {
            _ = m.setCell(@intCast(128 * z + x), 0, 0, park.map.TREE, 0, false);
        };
        for (0..3) |i| _ = try animal(&p, sp.GOAT, if (storm) 42 else 46, @intCast(49 + i));
        time(&p, if (storm) 0.3 else 0.45);
        var pose: [an.Animals.INSTANCE]f32 = undefined;
        var reached = false;
        for (0..60 * Hz) |_| {
            try step(&p);
            for (0..3) |i| {
                const a = b.kernel.stockRow(i);
                b.kernel.stockPose(a, 1, clock.TICK, &pose);
                if (a.speed > 0.05 or a.state != @as(f64, if (storm) ST.ST_SHELTER else ST.ST_SHADE)) continue;
                const c = m.cellOf(a.x, a.z);
                if (m.treeFraction(c.x, c.z, 1) > 0 and (storm or a.lie > 0.9)) reached = true;
            }
        }
        try check.expect(reached);
        if (storm) {
            const a = b.kernel.stockRow(0);
            const c = m.cellOf(a.anchor_x, a.anchor_z);
            try check.expect(m.treeFraction(c.x, c.z, 2) > 0);
        }
    }
}

test "stock day: filled pond and blocked bank are dropped immediately and another bank is reached" {
    var p = try Scene.init(true);
    defer p.deinit();
    pond(35, true);
    pond(64, true);
    const b = &p.s.population.?.herd;
    const g = an.Ground.now();
    time(&p, 0.3);
    const goat = try animal(&p, sp.GOAT, 45, 50);
    goat.thirst = 0.8;
    try step(&p);
    try check.expect(goat.state == ST.ST_WATER and g.cellOf(goat.goal_x) < 42);
    pond(35, false);
    for (0..Hz) |_| try step(&p);
    try check.expect(goat.state == ST.ST_WATER and g.cellOf(goat.goal_x) >= 63);
    const x = g.cellOf(goat.goal_x);
    const z = g.cellOf(goat.goal_z);
    var dx: i32 = -1;
    while (dx <= 1) : (dx += 1) {
        _ = g.m.setEdge(1, (z + dx) * 129 + 64, park.map.FENCE_HIGH);
    }
    for (0..Hz) |_| try step(&p);
    try check.expect(g.cellOf(goat.goal_x) != x or g.cellOf(goat.goal_z) != z);
    for (0..70 * Hz) |_| try step(&p);
    try check.expect(goat.thirst < 0.15);
    const eaten = b.kernel.grass();
    const cx = g.cellOf(goat.x);
    const cz = g.cellOf(goat.z);
    _ = eaten.graze(g, cx, cz, 1);
    goat.hunger = 0.65;
    goat.think = 0;
    b.kernel.giveUp(0, goat);
    try step(&p);
    try check.expect(goat.state == ST.ST_FORAGE and eaten.at(g, cx, cz) < 0.08);
}

test "stock day: grazing males challenge each other without a scripted contest" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try animal(&p, sp.GOAT, 46, 50);
    const rival = try animal(&p, sp.GOAT, 48, 50);
    rival.put(SF.SF_MALE, true);
    _ = try animal(&p, sp.GOAT, 47, 52);
    time(&p, 0.3);
    for (b.stock.social[0..3]) |*s| s.tussle_cool = 0;
    var engaged = false;
    for (0..90 * Hz) |_| {
        try step(&p);
        if (b.kernel.stockRow(0).state == ST.ST_BUTT and rival.state == ST.ST_BUTT) engaged = true;
    }
    const actors = b.stock.social[0..2];
    try check.expect(engaged);
    try check.expectEqual(@as(u32, 1), actors[0].wins + actors[1].wins);
    for (actors) |s| try check.expect(s.tussle_cool > 0 and s.opponent < 0);
}

test "stock day: a hungry pig eats one egg of an unwatched nest, spares a rare species and keeps off a watched one" {
    for ([_]enum { open, rare, watched, park, goat }{ .open, .rare, .watched, .park, .goat }) |why| {
        errdefer std.debug.print("{t}\n", .{why});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const hen = try p.founder("edmontosaurus", 90, 90, false);
        const a = try animal(&p, if (why == .goat) sp.GOAT else sp.PIG, 44, 44);
        const b = &s.population.?.herd;
        a.hunger = 0.9;
        const species = b.plans[hen.index].wild.species;
        const d = b.kernel.dinoRow(hen.index);
        b.ecology.next_nest = 2;
        try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .cell = 44 * 128 + 48, .species = species, .count = 2, .days = 1, .band = 1, .mother = @intFromFloat(d.number), .sire = 0, .genes = @splat(.{}) });
        if (why == .watched) {
            const at = park.world.get().map.cellCenter(53, 44);
            d.x, d.z = .{ at.x, at.z };
        }
        if (why == .park) b.kernel.env.reserve = false;
        b.ecology.totals[species] = if (why == .rare) 9 else 10;
        time(&p, 0.30);
        for (0..90 * Hz) |_| try step(&p);
        if (why == .watched) try check.expect(!a.has(SF.SF_GOAL) or a.state != ST.ST_SCAVENGE);
        try check.expectEqual(@as(u8, if (why == .open) 1 else 2), b.ecology.nests.items[0].count);
    }
}

test "stock day: a pig's egg meal goes on the same after a save" {
    var left: [2]f64 = undefined;
    for (&left, 0..) |*hunger, again| {
        var p = try Scene.init(true);
        defer p.deinit();
        const hen = try p.founder("edmontosaurus", 90, 90, false);
        _ = try p.founder("edmontosaurus", 94, 90, true);
        for (0..9) |i| _ = try p.founder("edmontosaurus", @intCast(84 + i), 96, true);
        try p.census();
        const a = try animal(&p, sp.PIG, 48, 44);
        a.hunger = 0.9;
        const b = &p.s.population.?.herd;
        b.ecology.next_nest = 2;
        try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .cell = 44 * 128 + 48, .species = b.plans[hen.index].wild.species, .count = 2, .days = 1.5, .band = 0, .mother = 0, .sire = 0, .genes = @splat(.{}) });
        for (0..2 * Hz) |_| try p.s.step();
        try check.expectEqual(ST.ST_SCAVENGE, a.state);
        try check.expectEqual(2, b.ecology.nests.items[0].count);
        if (again == 1) try p.reload();
        for (0..4 * Hz) |_| try p.s.step();
        const herd = &p.s.population.?.herd;
        try check.expectEqual(1, herd.ecology.nests.items[0].count);
        hunger.* = herd.kernel.stockRow(0).hunger;
    }
    try check.expectEqual(left[0], left[1]);
}

test "stock day: a hungry goat stays on grass past its bare grazing ground and grazes on into the night" {
    for ([_]bool{ true, false }) |bare| {
        var p = try Scene.init(true);
        defer p.deinit();
        const k = p.s.population.?.herd.kernel;
        const a = try animal(&p, sp.GOAT, 64, 64);
        time(&p, 0.2);
        try step(&p);
        const g = an.Ground.now();
        const grass = k.grass();
        a.anchor_x = a.x - 34;
        a.anchor_z = a.z;
        a.put(SF.SF_ANCHOR, true);
        a.hunger = 0.6;
        a.think = 0;
        if (bare) _ = grass.graze(g, g.cellOf(a.anchor_x), g.cellOf(a.anchor_z), 1) else _ = grass.graze(g, g.cellOf(a.x), g.cellOf(a.z), 1);
        var back = false;
        for (0..3 * Hz) |_| {
            try step(&p);
            if (a.has(SF.SF_GOAL) and an.hyp(a.goal_x - a.anchor_x, a.goal_z - a.anchor_z) < 10) back = true;
        }
        try check.expectEqual(!bare, back);
    }
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    for ([_]f64{ 0.1, 0.55 }, 0..) |hunger, i| {
        // One of each kind, or the two would set off to join each other.
        const a = try animal(&p, if (i == 0) sp.GOAT else sp.PIG, @intCast(40 + 40 * i), 64);
        a.band = @floatFromInt(i + 1);
        a.hunger = hunger;
    }
    time(&p, 0.97);
    k.env.dark = true;
    var risen: usize = 0;
    var resting = false;
    for (0..60 * Hz) |i| {
        try step(&p);
        if (i == 20 * Hz) {
            try check.expect(k.stockRow(0).state == ST.ST_REST);
            try check.expect(k.stockRow(1).state != ST.ST_REST);
            // Asleep again, it does not get up for each mouthful.
            k.stockRow(0).hunger = 0.399;
        }
        if (i <= 20 * Hz) continue;
        const now = k.stockRow(0).state == ST.ST_REST;
        if (resting and !now) risen += 1;
        resting = now;
    }
    try check.expect(risen <= 1);
}
