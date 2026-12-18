//! Replayed aiming, bolt, thrown weapon and impact probes on a seeded reserve.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Sim = @import("../simulation/simulation.zig").Simulation;
const field = @import("field_test.zig");
const target = @import("../wildlife/wild_target.zig");

fn make(s: *Sim) !void {
    const bag = &s.survival.life.pack;
    bag.wood = 4;
    bag.fiber = 2;
    try s.submit(.{ .survival = .make_spear });
    try t.expectEqual(2, bag.wood);
    try t.expectEqual(1, bag.fiber);
    try t.expectError(error.SpearAlreadyMade, s.submit(.{ .survival = .make_spear }));
}

test "field parity spear contact at 140 ms samples the animal and recovers at 280 ms" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try make(&s);
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 9 } } });
    const goat = s.population.?.herd.kernel.stockRow(0);
    s.owner.pitch = -0.43;
    try s.submit(.{ .survival = .thrust });
    try s.playerFrame(139_000_000);
    goat.x = s.owner.x;
    goat.y = s.owner.y;
    goat.z = s.owner.z + 2.15;
    try t.expect(!goat.has(park.animals.SF.SF_DEAD));
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .throw_spear }));
    try s.playerFrame(1_000_000);
    try t.expect(goat.has(park.animals.SF.SF_DEAD));
    try s.playerFrame(139_000_000);
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .thrust }));
    try s.playerFrame(1_000_000);
    try s.submit(.{ .survival = .thrust });
    try t.expectEqual(1, s.survival.gear.current.stock);
}

test "field parity spear release, 400 ms arc, fresh craft on a miss and water landing" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try make(&s);
    const origin = target.Line.from(&s.owner, 0, 0).origin;
    try s.submit(.{ .survival = .throw_spear });
    const g = &s.survival.gear;
    try t.expectApproxEqAbs(0.6, g.shaft.z - origin[2], 0.0001);
    try t.expectApproxEqAbs(0.1, g.shaft.y - origin[1], 0.0001);
    for (0..6) |_| try s.step();
    try t.expectApproxEqAbs(8.993248, g.shaft.z - origin[2], 0.0001);
    try t.expectApproxEqAbs(-0.348269, g.shaft.y - origin[1], 0.0001);
    for (0..20) |_| try s.step();
    try t.expect(g.spear == .down);
    try s.submit(.{ .survival = .make_spear });
    try t.expect(g.spear == .carried);
    try t.expectEqual(0, s.survival.life.pack.wood);

    const m = &park.world.get().map;
    const water = m.cellCenter(4, 4);
    try t.expect(m.isWater(4, 4));
    g.shaft = target.Flight.start(.{ .origin = .{ water.x, m.water_level + 1.4, water.z }, .dir = .{ 0, -1, 0 } });
    g.spear = .flying;
    for (0..2) |_| try s.step();
    try t.expect(g.spear == .down and g.shaft.valid(false));
    try t.expectApproxEqAbs(m.water_level, g.shaft.y, 0.15);
    try t.expect(g.nearby(water.x, water.z));
}

const gear = @import("survival_gear.zig");
const events = @import("../simulation/events.zig");
const damage = @import("../dinosaurs/dino_damage.zig");

test "field parity six damage zones for a heavy raptor, a hatchling and an adult" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const Case = struct { species: []const u8, mass: f64, growth: f64 = 1, kg: f64, hit: [6]f64 };
    const trials = [_]Case{
        .{ .species = "deinonychus", .mass = 129.6, .kg = 129.6, .hit = .{ 1, 1, 1, 1, 0.22537098772217, 0.13522259263330 } },
        .{ .species = "thescelosaurus", .mass = 300, .growth = 0, .kg = 19.2, .hit = .{ 1, 1, 1, 1, 0.25, 0.15 } },
        .{ .species = "allosaurus", .mass = 1800, .kg = 1800, .hit = .{ 1, 0.31469583709830, 0.15734791854915, 0.12587833483932, 0.07867395927458, 0.04720437556475 } },
    };
    const herd = &s.population.?.herd;
    for (trials, 0..) |trial, species| {
        for ([_]target.Zone{ .head, .chest, .neck, .body, .limb, .tail }, trial.hit, 0..) |zone, expected, part| {
            const h = try @import("../dinosaurs/hatch.zig").founder(&s.population.?, s.catalog.?.data(), .{ .species = trial.species, .x = @intCast(63 + species), .z = @intCast(11 + part) }, true);
            herd.plans[h.index].mass_kg = trial.mass;
            const d = herd.kernel.dinoRow(h.index);
            d.growth = trial.growth;
            d.health = 1;
            try t.expectApproxEqAbs(trial.kg, damage.bodyMass(herd, h.index), 1e-7);
            var e: events.Event = .{ .tick = 0, .kind = .survival_action };
            target.apply(&s, .{ .distance = 8, .zone = zone, .row = h.index }, .rifle, .{ s.owner.x, s.owner.y, s.owner.z }, &e);
            try t.expectApproxEqAbs(expected, 1 - d.health, 1e-7);
            try t.expectEqualStrings(if (zone == .head) "game_head" else if (expected == 1) "game_down" else "game_hit", e.detail);
        }
    }
    try t.expectEqual(9, s.survival.gear.current.quarry);
}

fn sightDrift(s: *Sim, yaw: f64, pitch: f64) !void {
    const drift = gear.sway(s);
    try t.expectApproxEqAbs(yaw, drift.yaw, 0.000001);
    try t.expectApproxEqAbs(pitch, drift.pitch, 0.000001);
}

test "field parity sight pulse follows a real second standing, crouched, prone, moving, steady and gasping" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    for ([_]u8{ 0, 1, 4 }) |speed| {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        try s.time.setSpeed(speed);
        for (0..100) |_| try s.playerFrame(10_000_000);
        try sightDrift(&s, 0.002297, 0.002575);
        s.owner.stance = .crouch;
        try sightDrift(&s, 0.001313, 0.001472);
        s.owner.stance = .prone;
        try sightDrift(&s, 0.000459, 0.000515);
        s.owner.stance = .stand;
        s.owner.speed = 1;
        try sightDrift(&s, 0.006892, 0.007725);
        s.owner.speed = 0;
        try s.submit(.{ .survival = .{ .steady = true } });
        try sightDrift(&s, 0.000276, 0.000309);
        const g = &s.survival.gear;
        g.gasp = 23;
        try sightDrift(&s, 0.005744, 0.006438);
        g.gasp = 0;
        for (0..499) |_| try s.playerFrame(10_000_000);
        try t.expect(gear.holding(g));
        try s.playerFrame(10_000_000);
        try t.expect(!gear.holding(g) and g.gasp > 0 and g.lungs == 0);
        try s.submit(.{ .survival = .{ .steady = false } });
        for (0..149) |_| try s.playerFrame(10_000_000);
        try t.expect(g.gasp > 0);
        try s.playerFrame(10_000_000);
        try t.expect(g.gasp == 0);
        for (0..150) |_| try s.playerFrame(10_000_000);
        try t.expectEqual(225, g.lungs);
    }
}

test "field parity immediate reload, last spares and an empty magazine" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    s.time.pause();
    const g = &s.survival.gear;
    try t.expectEqual(5, g.loaded);
    try t.expectEqual(10, g.spare);
    try s.submit(.{ .survival = .{ .fire = .eye } });
    try s.submit(.{ .survival = .reload });
    try s.playerFrame(3_000_000_000);
    try t.expectEqual(5, g.loaded);
    try t.expectEqual(9, g.spare);
    g.loaded = 1;
    g.spare = 2;
    try s.submit(.{ .survival = .reload });
    try s.playerFrame(3_000_000_000);
    try t.expectEqual(3, g.loaded);
    try t.expectEqual(0, g.spare);
    for (0..3) |_| {
        try s.submit(.{ .survival = .{ .fire = .eye } });
        try s.playerFrame(1_150_000_000);
    }
    try t.expectError(error.NoSpareRounds, s.submit(.{ .survival = .{ .fire = .eye } }));
    try t.expectError(error.NoSpareRounds, s.submit(.{ .survival = .reload }));
    try t.expectEqual(0, g.loaded);
    try t.expectEqual(0, g.spare);
}

test "field parity a saved thrust can still miss or be stowed without advancing the paused world" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    const saved = blk: {
        defer park.world.shutdown();
        var s = try field.load(bytes);
        defer s.deinit();
        s.time.pause();
        try make(&s);
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 9 } } });
        s.owner.pitch = -0.28;
        try s.playerFrame(861_000_000);
        try s.submit(.{ .survival = .thrust });
        try s.playerFrame(139_000_000);
        break :blk try s.checkpoint(t.allocator);
    };
    defer t.allocator.free(saved);
    for ([_]bool{ false, true }) |stow| {
        defer park.world.shutdown();
        var s = try field.load(saved);
        defer s.deinit();
        try sightDrift(&s, 0.002297, 0.002575);
        const goat = s.population.?.herd.kernel.stockRow(0);
        goat.x = s.owner.x;
        goat.y = s.owner.y;
        goat.z = s.owner.z + (if (stow) @as(f64, 2.1) else 3.9);
        if (stow) try s.submit(.{ .survival = .stow_axe });
        try s.playerFrame(1_000_000);
        const g = &s.survival.gear;
        try t.expectEqual(@as(f32, if (stow) 0 else 1), s.survival.controls.jab(g.jab));
        try t.expect(!goat.has(park.animals.SF.SF_DEAD));
        try t.expectEqual(0, s.time.tick);
    }
}
