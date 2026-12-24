//! Goats and pigs need sleep as the dinosaurs do (`dinosaurs/rest_test.zig`),
//! whether the AI or the player runs them.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const SF = an.SF;
const ST = an.ST;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const birth = @import("stock_birth.zig");
const played = @import("../player/played_animal.zig");
const clock = @import("../../integration/clock.zig");
const winded = park.tiredness.winded;
const Hz = clock.HZ;

fn animal(p: *Scene, kind: usize, x: u16, z: u16) !*an.Stock {
    const b = &p.s.population.?.herd;
    _ = try birth.grown(b, kind, x, z);
    const a = b.kernel.stockRow(b.kernel.stock.used - 1);
    a.hunger = 0.1;
    a.thirst = 0.1;
    a.band = 1;
    a.think = 0;
    return a;
}

fn morning(p: *Scene) void {
    p.s.time.tick = @intFromFloat(p.s.population.?.herd.kernel.tune.Game_DAY_LENGTH * 0.15 * Hz);
}

fn run(p: *Scene, ticks: usize) !void {
    const s = &p.s;
    const b = &s.population.?.herd;
    for (0..ticks) |_| {
        s.time.tick += 1;
        park.world.get().tick = s.time.tick;
        b.kernel.buildIndex();
        try @import("../dinosaurs/hunting.zig").move(b, s.time.tick, clock.TICK);
    }
}

test "stock rest: a tired one lies down before ordinary hunger but not before starving or parching" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| for ([_][2]f64{ .{ 0.85, 0.1 }, .{ 0.95, 0.1 }, .{ 0.1, 0.9 } }, 0..) |need, i| {
        var p = try Scene.init(true);
        defer p.deinit();
        const k = p.s.population.?.herd.kernel;
        const a = try animal(&p, kind, 60, 60);
        morning(&p);
        a.hunger, a.thirst = need;
        k.stock_tired.items[0] = 0.9;
        try run(&p, Hz);
        try t.expectEqual(i == 0, a.state == ST.ST_REST);
        try expect(a.has(SF.SF_WINDED));
    };
}

test "stock rest: a spent one drops, sleeps on and gets up rested" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const k = p.s.population.?.herd.kernel;
        const a = try animal(&p, kind, 60, 60);
        morning(&p);
        a.hunger = 0.95;
        k.stock_tired.items[0] = 1;
        try run(&p, 10 * Hz);
        // Hunger cannot rouse it until it is no longer winded.
        try expect(a.state == ST.ST_REST and a.speed == 0 and k.stock_tired.items[0] < 0.95);
        a.hunger = 0.1;
        var up: usize = 0;
        while (a.state == ST.ST_REST and up < 100 * Hz) : (up += 1) try run(&p, 1);
        try expect(k.stock_tired.items[0] < 0.35 and !a.has(SF.SF_WINDED));
        try expect(up < 80 * Hz);
    }
}

test "stock rest: a tired one still runs for its life, until it is spent" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    const a = try animal(&p, sp.GOAT, 30, 60);
    try p.census();
    for ([_]f64{ 0.9, 1 }) |tired| {
        k.stock_tired.items[0] = tired;
        a.speed = 0;
        a.threat_x = a.x - 6;
        a.threat_z = a.z;
        a.put(SF.SF_THREAT, true);
        for (0..2 * Hz) |_| {
            a.state = ST.ST_FLEE;
            k.stockMove(clock.TICK);
        }
        const own = k.kindOf(a);
        if (tired < 1) try expect(a.speed > own.walk * 1.5) else try expect(a.speed <= own.walk + 1e-6);
    }
}

test "stock rest: a herd naps at midday and has slept enough over whole days" {
    var p = try Scene.init(true);
    defer p.deinit();
    const k = p.s.population.?.herd.kernel;
    for (0..4) |i| _ = try animal(&p, if (i < 2) sp.GOAT else sp.PIG, @intCast(44 + i * 4), 50);
    for (2..4) |i| k.stockRow(i).band = 2;
    morning(&p);
    const day: usize = @intFromFloat(k.tune.Game_DAY_LENGTH);
    var slept: usize = 0;
    var spent: usize = 0;
    for (0..2 * day) |_| {
        try run(&p, Hz);
        for (0..4) |i| {
            const a = k.stockRow(i);
            a.hunger = @min(a.hunger, 0.3);
            a.thirst = @min(a.thirst, 0.3);
            slept += @intFromBool(an.Animals.stockLies(a));
            spent += @intFromBool(k.stock_tired.items[i] >= 1);
        }
    }
    const share = @as(f64, @floatFromInt(slept)) / @as(f64, @floatFromInt(8 * day));
    try expect(share > 0.15 and share < 0.5);
    try t.expectEqual(0, spent);
}

fn forward(s: *@import("../simulation/simulation.zig").Simulation, ticks: usize) !f64 {
    const before = played.body(s).?;
    for (0..ticks) |_| {
        try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = 0.4, .running = true, .ticks = 8 } } });
        try s.step();
    }
    const after = played.body(s).?;
    return std.math.hypot(after.x - before.x, after.z - before.z);
}

test "stock rest: a played one tires, slows to a walk, sleeps on the key, drops when spent and keeps its rest in a save" {
    for ([_]usize{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        var k = p.s.population.?.herd.kernel;
        var a = try animal(&p, kind, 60, 60);
        try p.census();
        const s = &p.s;
        const n: u32 = @intFromFloat(a.number);
        try s.submit(.{ .animal = .{ .take = .{ .stock = n } } });
        try t.expectError(error.NotTired, s.submit(.{ .animal = .rest }));
        const fresh = try forward(s, 30);
        try expect(k.stock_tired.items[0] > 0 and played.body(s).?.vigor.?.rest.? < 1);
        k.stock_tired.items[0] = 0.9;
        _ = try forward(s, 15);
        const slow = try forward(s, 30);
        try expect(slow > 0.5 and slow < 0.6 * fresh);

        // Too tired to be roused at first, then a step wakes it.
        try s.submit(.{ .animal = .rest });
        try expect(played.resting(s));
        try t.expectError(error.TooTiredToWake, s.submit(.{ .animal = .rest }));
        try expect(try forward(s, 15) < 1.5 and played.resting(s));
        const kept = k.stock_tired.items[0];
        try p.reload();
        k = p.s.population.?.herd.kernel;
        a = k.stockRow(0);
        try t.expectEqual(kept, k.stock_tired.items[0]);
        try expect(played.resting(&p.s));
        for (0..10 * Hz) |_| try p.s.step();
        try expect(k.stock_tired.items[0] < winded and played.resting(&p.s));
        // It gets to its feet before it walks.
        try expect(try forward(&p.s, Hz) < 0.01 and !played.resting(&p.s));
        try expect(try forward(&p.s, 2 * Hz) > 0.5);

        // Spent, it drops by itself and gets up fully rested by day.
        k.stock_tired.items[0] = 1;
        try p.s.step();
        try expect(played.resting(&p.s));
        for (0..100 * Hz) |_| {
            a.hunger = 0.1;
            a.thirst = 0.1;
            k.env.dark = false;
            try p.s.step();
            if (!played.resting(&p.s)) break;
        }
        try expect(!played.resting(&p.s) and k.stock_tired.items[0] < 0.02);

        // A wound wakes it at once.
        for (0..2 * Hz) |_| try p.s.step();
        k.stock_tired.items[0] = 0.5;
        try p.s.submit(.{ .animal = .rest });
        try expect(!@import("../dinosaurs/hunting.zig").harm(&p.s.population.?.herd, 0, 0.01, null));
        try expect(!played.resting(&p.s));
    }
}
