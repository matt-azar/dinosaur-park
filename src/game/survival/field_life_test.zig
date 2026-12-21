//! Measure the reserve's longer clocks directly, advancing the same 15 Hz
//! health and camp functions that run on each ordinary simulation step.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const survival = @import("survival.zig");
const camp = @import("camp.zig");
const reserve = @import("reserve.zig");
const health = @import("survival_health.zig");
const owner = @import("../player/owner.zig");
const forage = @import("../wildlife/forage.zig");
const wildlife = @import("../wildlife/wildlife.zig");
const hunting = @import("../dinosaurs/hunting_owner.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn duration(s: *Sim, n: usize) void {
    for (0..n * HZ) |_| {
        if (s.owner.dead) return;
        s.time.tick += 1;
        health.tick(s);
    }
}

fn eq(expected: f64, got: f64) !void {
    try t.expectApproxEqAbs(expected, got, 1e-8);
}

test "field parity needs reach their limits at 480, 900 and 960 seconds" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const p = &s.owner;
    p.hunger = 0;
    p.thirst = 0;
    p.energy = 1;
    duration(&s, 480);
    try eq(0.5, p.hunger);
    try eq(1, p.thirst);
    try eq(1.0 - 480.0 / 900.0, p.energy);
    // Refill between measurements, so death cannot mask exhaustion.
    p.thirst = 0;
    duration(&s, 419);
    try t.expect(!survival.canRun(&s) and !s.survival.life.asleep);
    duration(&s, 1);
    try t.expect(s.survival.life.asleep);
    try eq(0.9375, p.hunger);
    try s.submit(.{ .survival = .wake });
    p.energy = 1;
    p.thirst = 0;
    duration(&s, 60);
    try eq(1, p.hunger);
    p.health = 1;
    p.thirst = 1;
    duration(&s, 10);
    try eq(0.9, p.health);
    p.thirst = 0;
    duration(&s, 30);
    try eq(0.8, p.health);
    p.hunger = 0.81;
    duration(&s, 7);
    try eq(0.8, p.health);
    p.hunger = 0.1;
    p.thirst = 0.81;
    duration(&s, 7);
    try eq(0.8, p.health);
    p.thirst = 0.1;
    duration(&s, 9);
    try eq(0.9, p.health);
}

test "field parity refilling a canteen at fresh water gives four sips and the sea gives none" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    for ([_]forage.Water{ .sea, .fresh }) |kind| {
        var found = false;
        search: for (1..@intCast(m.n - 1)) |i| {
            for (1..@intCast(m.n - 1)) |j| {
                const x: i64 = @intCast(i);
                const z: i64 = @intCast(j);
                const at = m.cellCenter(x, z);
                if (m.isWater(x, z) or m.isBuilt(x, z) or forage.water(at.x, at.z) != kind) continue;
                field.place(&s, x, z, 0) catch continue;
                if (forage.water(s.owner.x, s.owner.z) != kind) continue;
                found = true;
                break :search;
            }
        }
        try t.expect(found);
        s.owner.hunger = 0;
        s.owner.thirst = 0.8;
        s.survival.life.water = 0;
        if (kind == .sea) {
            try t.expect(forage.target(&s) == .sea);
            try t.expectError(error.FindFreshWater, s.submit(.{ .survival = .use }));
            try eq(0.8, s.owner.thirst);
            try t.expectEqual(0, s.survival.life.water);
        } else {
            try t.expect(forage.target(&s) == .drink);
            try s.submit(.{ .survival = .use });
            try eq(0, s.owner.thirst);
            try t.expectEqual(4, s.survival.life.water);
            try t.expectError(error.NotThirsty, s.submit(.{ .survival = .sip }));
            for (0..4) |_| {
                s.owner.thirst = 1;
                try s.submit(.{ .survival = .sip });
                try eq(0.7, s.owner.thirst);
            }
            try t.expectError(error.CanteenEmpty, s.submit(.{ .survival = .sip }));
        }
    }
}

test "field parity five wet handfuls, dry half ration, giant and shared browsing" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    try s.submit(.{ .edit = &.{.{ .tool = .tree, .x = 61, .z = 9, .width = 8, .depth = 6 }} });
    var cells: [2]i32 = undefined;
    var have: usize = 0;
    for (9..15) |z| {
        for (61..69) |x| {
            const cell: i32 = @intCast(m.index(@intCast(x), @intCast(z)));
            if (have < 2 and wildlife.forageLeft(&s, cell) == 1) {
                cells[have] = cell;
                have += 1;
            }
        }
    }
    try t.expectEqual(2, have);
    const cycle = reserve.dayTicks(&s);
    for ([_]bool{ true, false }, cells) |wet, cell| {
        for (0..90) |_| {
            if (reserve.season(&s).wet == wet) break;
            s.time.tick += cycle;
        }
        try t.expectEqual(wet, reserve.season(&s).wet);
        if (!wet) try eq(0.4, try wildlife.takeForage(&s, cell, 0.4));
        for (0..@as(usize, if (wet) 5 else 3)) |_| try eq(if (wet) 0.07 else 0.035, try forage.handful(&s, cell));
        try eq(0, try forage.handful(&s, cell));
    }
    try s.submit(.{ .edit = &.{.{ .tool = .giant_tree, .x = 64, .z = 8 }} });
    try eq(0, try forage.handful(&s, @intCast(m.index(64, 8))));
}

test "field parity the last meat slot and a small carcass, then cooked food before raw" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const bag = &s.survival.life.pack;
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 8 } } });
    const target = @import("../wildlife/wild_target.zig");
    var e = @import("../simulation/events.zig").Event{ .tick = 0, .kind = .survival_action };
    target.apply(&s, .{ .distance = 1, .zone = .stock, .row = 0 }, .axe, .{ s.owner.x, s.owner.y, s.owner.z }, &e);
    const meat = &s.population.?.herd.stock.extra[0].meat_kg;
    meat.* = 4.9;
    bag.cooked = 7;
    try s.submit(.{ .survival = .use });
    try eq(1.9, meat.*);
    try t.expectEqual(2, bag.raw);
    try s.submit(.{ .survival = .use });
    try eq(0.4, meat.*);
    try t.expectEqual(10, bag.meat());
    try t.expect(forage.target(&s) != .cut);
    s.owner.hunger = 1;
    try s.submit(.{ .survival = .eat });
    try eq(0.55, s.owner.hunger);
    try t.expectEqual(6, bag.cooked);
    try s.submit(.{ .survival = .use });
    try eq(0, meat.*);
    try t.expectEqual(4, bag.raw);
    try s.submit(.{ .survival = .eat_raw });
    try eq(0.30, s.owner.hunger);
    try t.expectEqual(3, bag.raw);
    try t.expect(forage.target(&s) != .cut);
}

test "field parity spoiled supplies share weighted age in packs, drops and lockers" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const st = &s.survival;
    st.life.pack.wood = 30;
    try field.place(&s, 64, 9, 0);
    try s.submit(.{ .survival = .{ .build = .cabin } });
    s.owner.mode = .room;
    s.owner.lot = st.life.home;
    st.life.pack.add(.raw, 3, 80);
    st.life.pack.add(.raw, 1, 0);
    try eq(60, st.life.pack.raw_age);
    st.life.pack.cooked = 2;
    for ([_]survival.Item{ .raw, .cooked }) |kind| try s.submit(.{ .survival = .{ .stash = .{ .item = kind } } });
    st.drop = .{ .x = s.owner.x, .z = s.owner.z, .bag = .{ .raw = 1, .raw_age = 60, .cooked = 1 } };
    for (0..1440 * HZ) |i| {
        s.time.tick += 1;
        try camp.tick(&s);
        if (i + 1 == 420 * HZ) {
            try t.expectEqual(5, st.records.spoiled);
            try t.expectEqual(0, st.life.pack.raw);
            try t.expectEqual(0, camp.contents(&s, st.life.home).raw);
            try t.expectEqual(0, st.drop.?.bag.raw);
        }
    }
    try t.expectEqual(8, st.records.spoiled);
    try t.expect(st.drop == null);
    try t.expectEqual(0, camp.contents(&s, st.life.home).cooked);
    try t.expectEqual(0, st.life.pack.meat());
}

test "field parity illness lasts 240 seconds and does not heal through the damage" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const p = &s.owner;
    s.survival.life.sick = 240;
    p.health = 1;
    p.hunger = 0;
    p.thirst = 0;
    duration(&s, 120);
    try eq(0.1875, p.hunger);
    try eq(0.625, p.thirst);
    try eq(0.9, p.health);
    try t.expect(!survival.canRun(&s));
    // A drink makes the second half measurable without added thirst damage.
    p.thirst = 0;
    duration(&s, 120);
    try eq(0.375, p.hunger);
    try eq(0.625, p.thirst);
    try eq(0.8, p.health);
    try t.expect(survival.canRun(&s));
    duration(&s, 6);
    try eq(0.8, p.health);
    duration(&s, 9);
    try eq(0.9, p.health);
}

test "field parity wet nights chill, roofs and fires warm, morning wakes a rested owner" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const life = &s.survival.life;
    s.forecast = reserve.season(&s);
    s.forecast.?.rain = 0.5;
    duration(&s, 25);
    try eq(1, life.wet);
    s.forecast.?.rain = 0;
    duration(&s, 150);
    try eq(0, life.wet);
    s.time.tick = 480 * HZ;
    try t.expect(wildlife.dark(&s));
    s.owner.swimming = true;
    duration(&s, 2);
    try eq(1, life.wet);
    s.owner.swimming = false;
    duration(&s, 74);
    try eq(1, life.cold);
    const hp = s.owner.health;
    const energy = s.owner.energy;
    duration(&s, 21);
    try eq(hp - 0.05, s.owner.health);
    try eq(energy - 1.6 * 21.0 / 900.0, s.owner.energy);
    life.pack.wood = 33;
    try s.submit(.{ .survival = .{ .build = .fire } });
    duration(&s, 30);
    try eq(0, life.cold);
    try eq(0, life.wet);
    try field.place(&s, 64, 13, 0);
    try s.submit(.{ .survival = .{ .build = .cabin } });
    s.owner.mode = .room;
    s.owner.lot = life.home;
    life.wet = 1;
    life.cold = 1;
    s.owner.energy = 0.75;
    s.owner.thirst = 0;
    try s.submit(.{ .survival = .rest });
    duration(&s, 60);
    try eq(1, s.owner.energy);
    try eq(0, life.wet);
    try eq(0, life.cold);
    try t.expect(life.asleep);
    s.time.tick = reserve.dayTicks(&s) - 1;
    duration(&s, 1);
    try t.expect(!life.asleep and s.owner.mode == .room);
}

fn hunter(s: *Sim) !usize {
    const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
    return h.index;
}

test "field parity bite clusters wake a sleeper, bind bleeding before a sprain and craft a third dressing" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const i = try hunter(&s);
    const life = &s.survival.life;
    s.owner.energy = 0.4;
    try s.submit(.{ .survival = .rest });
    // Pick a successful deterministic sprain roll without assuming a seed.
    while (true) {
        var trial = life.*;
        if (trial.random(s.time.tick) < 0.4) break;
        life.rolls += 1;
    }
    for (0..3) |_| health.bite(&s, i, 0.04);
    try eq(0.072, life.bleed);
    try eq(360, life.sprain);
    try t.expect(!life.asleep and !survival.canRun(&s));
    try t.expectEqual(1, s.owner.maulings);
    try eq(0.55, survival.pace(&s));
    duration(&s, 12);
    try eq(0.83, s.owner.health);
    try s.submit(.{ .survival = .bandage });
    try eq(0, life.bleed);
    try t.expect(!life.bound);
    try s.submit(.{ .survival = .bandage });
    try t.expect(life.bound and life.pack.bandage == 0);
    try eq(0.8, survival.pace(&s));
    health.bite(&s, i, 0.02);
    try t.expectError(error.NeedTwoFiber, s.submit(.{ .survival = .bandage }));
    life.pack.fiber = 2;
    try s.submit(.{ .survival = .bandage });
    try t.expect(life.pack.fiber == 0 and life.pack.bandage == 0);
    try eq(0, life.bleed);
    duration(&s, 174);
    try t.expect(!life.bound and survival.canRun(&s));
    try eq(1, survival.pace(&s));
}

test "field parity scent and torch use the same sight ranges as the owner display" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    for ([_]owner.Stance{ .stand, .crouch, .prone }, [_]f64{ 0.85, 0.4675, 0.255 }) |pose, seen| {
        s.owner.stance = pose;
        try eq(45 * seen, hunting.seenFrom(&s));
    }
    s.owner.stance = .stand;
    s.owner.running = true;
    s.owner.speed = 5.5;
    try eq(45 * 1.4, hunting.seenFrom(&s));
    s.time.tick = 480 * HZ;
    wildlife.prepare(&s);
    try eq(45 * 0.91, hunting.seenFrom(&s));
    try s.submit(.{ .survival = .light });
    try eq(45 * 1.82, hunting.seenFrom(&s));
    hunting.prepare(&s);
    const traveler = s.population.?.herd.ecology.traveler;
    try t.expect(traveler.active);
    try eq(1.82, traveler.seen);
    try eq(1, std.math.hypot(traveler.breeze.x, traveler.breeze.z));
}

test "field parity cold death drops a full pack, reclaim what fits, take the rest, replace it on a second loss" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        const st = &s.survival;
        st.life.pack = .{ .wood = 40, .raw = 6, .raw_age = 100, .cooked = 4, .cooked_age = 300, .bandage = 2, .fiber = 20 };
        st.life.elapsed = 30 * HZ;
        s.time.tick = 480 * HZ;
        st.life.cold = 1;
        st.life.wet = 1;
        s.owner.health = 0.00001;
        health.tick(&s);
        try t.expect(s.owner.dead and st.records.last_cause == .cold);
        try t.expectEqual(30 * HZ + 1, st.records.longest);
        try t.expectEqual(40, st.drop.?.bag.wood);
        try t.expectEqual(20, st.life.pack.fiber);
        try t.expectEqual(0, st.life.pack.meat());
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try field.load(saved);
    defer s.deinit();
    const st = &s.survival;
    try s.submit(.{ .survival = .respawn });
    try t.expect(!s.owner.active());
    const x = st.drop.?.x;
    const z = st.drop.?.z;
    try owner.place(&s, x, z, 0);
    const bag = &st.life.pack;
    bag.wood = 39;
    bag.add(.raw, 8, 0);
    try s.submit(.{ .survival = .use });
    try t.expectEqual(40, bag.wood);
    try t.expectEqual(2, bag.cooked);
    try t.expectEqual(300, bag.cooked_age);
    try t.expectEqual(39, st.drop.?.bag.wood);
    try t.expectEqual(2, st.drop.?.bag.cooked);
    try t.expectEqual(6, st.drop.?.bag.raw);
    try t.expectEqual(100, st.drop.?.bag.raw_age);
    bag.remove(.wood, 39);
    bag.remove(.raw, 8);
    try s.submit(.{ .survival = .use });
    try t.expect(st.drop == null);
    try t.expectEqual(40, bag.wood);
    try t.expectEqual(10, bag.meat());
    const i = try hunter(&s);
    health.bite(&s, i, 1);
    try t.expect(s.owner.dead and st.records.last_cause == .wildlife);
    try t.expectEqual(30 * HZ + 1, st.records.longest);
    try t.expectEqual(2, st.records.deaths);
    try s.submit(.{ .survival = .respawn });
    try field.place(&s, 64, 16, 0);
    bag.wood = 3;
    health.bite(&s, i, 1);
    try t.expectEqual(3, st.drop.?.bag.wood);
    try t.expect(@abs(st.drop.?.z - z) > 8);
    try t.expectEqual(0, st.drop.?.bag.meat());
}

test "field parity mission death leaves no supplies or free revive" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const i = try hunter(&s);
    s.progress.mode = .mission;
    s.survival.life.pack.wood = 40;
    health.bite(&s, i, 1);
    try t.expect(s.owner.dead and s.survival.drop == null);
    var e = @import("../simulation/events.zig").Event{ .kind = .survival_action, .tick = 0 };
    try t.expectError(error.MissionOver, health.revive(&s, &e));
}
