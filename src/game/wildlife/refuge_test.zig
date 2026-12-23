//! What keeps goats and pigs alive among hunters: a sprint on the same
//! stamina as a dinosaur's, rough ground a big hunter can't follow them
//! over, and trees to feed from once the grass is gone.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const birth = @import("stock_birth.zig");
const day = @import("stock_day.zig");
const plants = @import("wild_plants.zig");
const control = @import("../dinosaurs/animal_control.zig");
const herd = @import("../dinosaurs/herd.zig");
const dt = @import("../../integration/clock.zig").TICK;
const Hz = @import("../../integration/clock.zig").HZ;
const side = 128;

fn animal(p: *Scene, kind: usize, x: u16, z: u16) !*an.Stock {
    const b = &p.s.population.?.herd;
    _ = try birth.grown(b, kind, x, z);
    return b.kernel.stockRow(b.kernel.stock.used - 1);
}

/// It bolts from something 10 m west of it.
fn scare(a: *an.Stock) void {
    a.state = ST.ST_FLEE;
    a.threat_x = a.x - 10;
    a.threat_z = a.z;
    a.heading = std.math.pi / 2.0;
    a.pheading = a.heading;
    a.put(SF.SF_THREAT, true);
}

/// Ridges a cell wide, steep on both sides, from the cell `z0` on.
fn ridges(z0: usize) !void {
    const m = &park.world.get().map;
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((side + 1) * (side + 1));
    for (z0..side + 1) |z| for (0..side + 1) |x| {
        heights.itemsMut()[z * (side + 1) + x] = if (z % 2 == 0) 2 else 0;
    };
    try t.expect(m.setHeights(&heights, side, 2));
    m.water_level = -1;
}

fn wood(x0: usize, x1: usize, z0: usize, z1: usize) void {
    const m = &park.world.get().map;
    for (z0..z1) |z| for (x0..x1) |x| {
        if ((x + 2 * z) % 4 == 0) _ = m.setCell(@intCast(z * side + x), 0, 0, park.map.TREE, 0, false);
    };
}

test "refuge: goats and pigs sprint for their lives until they are out of breath, and a save keeps it" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        var k = p.s.population.?.herd.kernel;
        var a = try animal(&p, kind, 20, 60);
        try p.census();
        scare(a);
        const run = k.kindOf(a).run;
        var fastest: f64 = 0;
        for (0..5 * Hz) |_| {
            k.stockMove(dt);
            fastest = @max(fastest, a.speed);
        }
        try t.expect(fastest > 1.5 * run and !a.has(SF.SF_BLOWN));
        const spent = k.stock_spent.items[0];
        try t.expect(spent > 0.3);
        try p.reload();
        k = p.s.population.?.herd.kernel;
        a = k.stockRow(0);
        try t.expectEqual(spent, k.stock_spent.items[0]);
        for (0..11 * Hz) |_| {
            a.state = ST.ST_FLEE;
            k.stockMove(dt);
        }
        try t.expect(a.has(SF.SF_BLOWN) and a.speed <= run + 1e-6);
        // Standing brings it back in half a minute.
        a.state = ST.ST_WATCH;
        a.put(SF.SF_THREAT, false);
        for (0..32 * Hz) |_| k.stockMove(dt);
        try t.expect(!a.has(SF.SF_BLOWN) and k.stock_spent.items[0] < 0.1);
    }
}

test "refuge: a played goat sprints with the sprint key, and shows its stamina" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const a = try animal(&p, sp.GOAT, 20, 60);
    try p.census();
    a.put(SF.SF_CONTROLLED, true);
    const n: u32 = @intFromFloat(a.number);
    var top: [2]f64 = undefined;
    for ([_]bool{ false, true }, &top) |sprint, *fastest| {
        a.speed = 0;
        for (0..4 * Hz) |_| {
            b.kernel.stockTurned(0, dt);
            try control.steerStock(&p.s, n, 0, 1, true, sprint);
            control.moveStock(&p.s, dt);
        }
        fastest.* = a.speed;
        try t.expectEqual(!sprint, control.stockStamina(&p.s, n) == 1);
    }
    try t.expect(top[1] > 1.5 * top[0]);
}

test "refuge: a bolting goat makes for steep ground and a pig for the trees, never back at the hunter" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const k = p.s.population.?.herd.kernel;
        if (kind == sp.GOAT) try ridges(66) else wood(20, 80, 66, 100);
        const a = try animal(&p, kind, 30, 60);
        try p.census();
        const x = a.x;
        const z = a.z;
        scare(a);
        for (0..6 * Hz) |_| {
            a.state = ST.ST_FLEE;
            k.stockMove(dt);
            try t.expect(a.x >= x - 0.1);
        }
        const g = an.Ground.now();
        try t.expect(a.z > z + 6 and an.haven(a, g, g.cellOf(a.x), g.cellOf(a.z)) > 0.3);
    }
}

test "refuge: a big hunter would rather chase prey in the open than on a crag or in a thicket, a small one doesn't care" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    try ridges(66);
    wood(60, 80, 20, 40);
    const big = try p.founder("tyrannosaurus", 40, 50, true);
    const small = try p.founder("deinonychus", 44, 50, true);
    const g = an.Ground.now();
    for ([_]park.map.Point{ g.m.cellCenter(40, 90), g.m.cellCenter(70, 30) }) |at| {
        try t.expect(an.trouble(k.dinoRow(big.index), at.x, at.z) > 1);
        try t.expectEqual(1, an.trouble(k.dinoRow(small.index), at.x, at.z));
    }
    const meadow = g.m.cellCenter(40, 55);
    try t.expectEqual(1, an.trouble(k.dinoRow(big.index), meadow.x, meadow.z));
}

test "refuge: a pig runs through a wood without weaving, and one that has just jinked runs clear of the hunter" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    wood(8, 110, 20, 110);
    const a = try animal(&p, sp.PIG, 30, 60);
    try p.census();
    scare(a);
    var turns: usize = 0;
    var last: f64 = 0;
    for (0..10 * Hz) |_| {
        k.stockTurned(0, dt);
        const heading = a.heading;
        a.state = ST.ST_FLEE;
        k.stockMove(dt);
        const turn = park.map.wrapPi(a.heading - heading);
        if (turn * last < 0) turns += 1;
        if (turn != 0) last = turn;
    }
    try t.expect(turns < 12);
    const b = &p.s.population.?.herd;
    const big = try p.founder("tyrannosaurus", 30, 30, true);
    const d = b.kernel.dinoRow(big.index);
    d.x = a.x - 4;
    d.z = a.z;
    a.heading = std.math.pi / 2.0;
    a.put(SF.SF_BLOWN, false);
    const x = a.x;
    herd.sidestepStock(b, big.index, 0);
    for (0..Hz / 2) |_| {
        k.stockTurned(0, dt);
        k.stockMove(dt);
    }
    try t.expect(a.x > x);
}

test "refuge: grass under trees grows back faster, alike for every cell of a patch" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    wood(40, 46, 40, 44);
    const g = an.Ground.now();
    const grass = k.grass();
    for ([_]i32{ 41, 81 }) |x| _ = grass.graze(g, x, 41, 1);
    grass.clock += 0.2 * grass.regrow;
    const shaded = grass.at(g, 41, 41);
    try t.expectApproxEqAbs(0.2, grass.at(g, 81, 41), 1e-9);
    try t.expect(shaded > 0.3);
    for (40..44) |z| for (40..44) |x| try t.expectEqual(shaded, grass.at(g, @intCast(x), @intCast(z)));
}

test "refuge: on bare ground a goat strips leaves and a pig takes fruit, and both run out" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = &park.world.get().map;
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        const a = try animal(&p, kind, if (kind == sp.GOAT) 40 else 80, 60);
        const g = an.Ground.now();
        const x = g.cellOf(a.x);
        const z = g.cellOf(a.z);
        _ = b.kernel.grass().graze(g, x, z, 1);
        try t.expect(day.foodAt(b, a, x, z) < 0.01);
        // One tree in four bears fruit, on this island one of these six.
        for ([_]i32{ -1, 0, 1 }) |dz| for ([_]i32{ -1, 1 }) |dx| {
            _ = m.setCell(@intCast(m.index(x + dx, z + dz)), 0, 0, park.map.TREE, 0, false);
        };
        const tree = plants.fodder(b, a, x, z);
        try t.expect(day.foodAt(b, a, x, z) > 0.6);
        // Not through a fence.
        for (0..side) |line| _ = m.setEdge(1, @intCast(line * (side + 1) + @as(usize, @intCast(x))), park.map.FENCE_HIGH);
        for (0..side) |line| _ = m.setEdge(1, @intCast(line * (side + 1) + @as(usize, @intCast(x)) + 1), park.map.FENCE_HIGH);
        try t.expectEqual(-1, plants.fodder(b, a, x, z).cell);
        for (0..2) |edge| for (0..side) |line| {
            _ = m.setEdge(1, @intCast(line * (side + 1) + @as(usize, @intCast(x)) + edge), 0);
        };
        // Fenced off to the north and south, it still has the tree it stands by.
        const own = m.index(x - 1, z);
        for ([_]usize{ own, own + side }) |edge| _ = m.setEdge(0, @intCast(edge), park.map.FENCE_HIGH);
        if (kind == sp.GOAT) try t.expectEqual(@as(i32, @intCast(own)), plants.fodder(b, a, x - 1, z).cell);
        for ([_]usize{ own, own + side }) |edge| _ = m.setEdge(0, @intCast(edge), 0);
        a.hunger = 0.8;
        try t.expect(try day.crop(b, b.kernel.stock.used - 1, a, 4));
        try t.expect(a.hunger < 0.8);
        try t.expect(try plants.strip(b, a, tree.cell, 1e6) > 0);
        try t.expectEqual(0, try plants.strip(b, a, tree.cell, 1));
    }
}

test "refuge: a goat jinks as the jaws come unless it is out of breath, asleep or facing the other way" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const big = try p.founder("tyrannosaurus", 40, 60, true);
    const a = try animal(&p, sp.GOAT, 42, 60);
    const d = b.kernel.dinoRow(big.index);
    const toward = std.math.atan2(d.x - a.x, d.z - a.z);
    const Case = struct { state: u32, faces: bool, blown: bool, leaps: bool };
    for ([_]Case{
        .{ .state = ST.ST_FLEE, .faces = false, .blown = false, .leaps = true },
        .{ .state = ST.ST_GRAZE, .faces = true, .blown = false, .leaps = true },
        .{ .state = ST.ST_GRAZE, .faces = false, .blown = false, .leaps = false },
        .{ .state = ST.ST_REST, .faces = true, .blown = false, .leaps = false },
        .{ .state = ST.ST_FLEE, .faces = false, .blown = true, .leaps = false },
    }) |case| {
        a.state = @floatFromInt(case.state);
        a.heading = if (case.faces) toward else toward + std.math.pi;
        a.put(SF.SF_BLOWN, case.blown);
        a.put(SF.SF_THREAT, false);
        herd.sidestepStock(b, big.index, 0);
        try t.expectEqual(case.leaps, a.has(SF.SF_THREAT));
        if (!case.leaps) continue;
        // It runs well to one side of the straight way out.
        const out = std.math.atan2(a.x - a.threat_x, a.z - a.threat_z);
        try t.expect(a.state == ST.ST_FLEE);
        try t.expectApproxEqAbs(1.2, @abs(park.map.wrapPi(out - toward - std.math.pi)), 1e-9);
    }
}
