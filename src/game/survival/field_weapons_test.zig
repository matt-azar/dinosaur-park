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

const Shot = @import("../wildlife/wild_shot.zig").Shot;

test "field parity bullet zero at 100 m, air limit, first moving stock and land and water impacts" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    s.time.tick = 11;
    const p = &s.owner;
    const line = target.Line{ .origin = .{ p.x, 100, p.z }, .dir = .{ 0, 0, 1 } };
    var rifle = Shot.launch(line, false);
    const fly = (100.0 - 0.6) / rifle.velocity[2];
    try t.expectApproxEqAbs(100, rifle.position[1] + fly * rifle.velocity[1] - 4.9 * fly * fly, 0.002);
    try t.expect(!rifle.step(&s, false));
    try t.expectApproxEqAbs(55.26665, rifle.position[2] - p.z, 0.0001);
    try t.expect(!rifle.step(&s, false));
    try t.expect(rifle.position[2] - p.z > 100 and rifle.position[1] < 100);
    const up = target.Line{ .origin = line.origin, .dir = .{ 0, 1, 0 } };
    var sky = Shot.launch(up, false);
    for (0..12) |_| try t.expect(!sky.step(&s, false));
    try t.expectApproxEqAbs(700 - 0.6 - 820 * 0.8 + 4.9 * 0.8 * 0.8, sky.remaining, 0.001);
    try t.expect(sky.step(&s, false));
    try t.expectEqual(0, s.survival.gear.impact.tick);
    var dart = Shot.launch(up, true);
    for (0..23) |_| try t.expect(!dart.step(&s, true));
    try t.expect(dart.step(&s, true));
    const m = &park.world.get().map;
    for ([_]i64{ 64, 4 }, [_]i64{ 7, 4 }, [_]bool{ false, true }) |x, z, water| {
        const ground = m.cellCenter(x, z);
        var shot = Shot.launch(.{ .origin = .{ ground.x, @max(m.water_level, m.heightAt(ground.x, ground.z)) + 2.5, ground.z }, .dir = .{ 0, -1, 0 } }, false);
        s.time.tick += 1;
        try t.expect(shot.step(&s, false));
        const at = s.survival.gear.impact;
        try t.expectEqual(s.time.tick, at.tick);
        try t.expectEqual(water, at.water);
        try t.expect(@abs(at.x - ground.x) < 0.01);
    }
    for (0..2) |i| {
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = @intCast(9 + i) } } });
        const goat = s.population.?.herd.kernel.stockRow(i);
        goat.x = p.x + 2;
        goat.z = p.z + (if (i == 0) @as(f64, 86) else 68);
        goat.y = 99.5;
    }
    var moving = Shot.launch(line, false);
    try t.expect(!moving.step(&s, false));
    const kernel = s.population.?.herd.kernel;
    kernel.stockRow(0).x = p.x;
    kernel.stockRow(1).x = p.x;
    try t.expect(moving.step(&s, false));
    try t.expect(!kernel.stockRow(0).has(park.animals.SF.SF_DEAD));
    try t.expect(kernel.stockRow(1).has(park.animals.SF.SF_DEAD));
    try t.expectEqual(1, s.survival.gear.current.stock);
}

test "field parity live recoil, muzzle flash and hit versus kill durations" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    var fx = @import("../../presentation/aim_fx.zig").State{};
    var e: events.Event = .{ .kind = .survival_action, .tick = 1, .detail = "rifle" };
    fx.onEvent(&s, e);
    try t.expectEqual(@as(f32, 0.035), fx.recoil);
    try t.expect(fx.flash > 0);
    fx.step(0.11, true);
    try t.expectEqual(0, fx.flash);
    try t.expect(fx.recoil > 0);
    fx.step(0.3, true);
    try t.expectEqual(0, fx.recoil);
    fx.onEvent(&s, e);
    try t.expectEqual(@as(f32, 0.02), fx.recoil);
    e.detail = "dart";
    fx.onEvent(&s, e);
    try t.expectEqual(@as(f32, 0.01), fx.recoil);
    for ([_][]const u8{ "game_hit", "game_down", "game_head" }, 0..) |detail, i| {
        e.detail = detail;
        fx.onEvent(&s, e);
        try t.expectEqual(i > 0, fx.contact.kill);
        try t.expectEqual(i == 2, fx.contact.head);
        const duration: f32 = if (i == 0) 0.35 else 0.7;
        fx.step(duration - 0.01, false);
        try t.expect(fx.contact.left > 0);
        fx.step(0.011, false);
        try t.expectEqual(0, fx.contact.left);
    }
}

test "field parity dart chamber keeps ordinary rounds, spares stock and accumulates a heavy dose" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = 9 } } });
    const hatch = @import("../dinosaurs/hatch.zig");
    const ai = @import("../dinosaurs/behavior.zig");
    const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = 11 }, true);
    const jessica = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "thescelosaurus", .x = 64, .z = 13 }, false);
    const b = &s.population.?.herd;
    const animal = b.kernel.dinoRow(h.index);
    b.plans[h.index].mass_kg = 1800;
    animal.growth = 1;
    s.scenario.id = .stray;
    s.scenario.status = .running;
    s.scenario.phase = .find;
    s.scenario.subject = jessica;
    s.scenario.attempts = s.scenario.darts();
    s.time.pause();
    const g = &s.survival.gear;
    try s.submit(.{ .survival = .{ .chamber = true } });
    try t.expectEqual(4, s.scenario.attempts);
    try t.expectError(error.GearBusy, s.submit(.{ .survival = .{ .dart = .sights } }));
    try s.playerFrame(2_500_000_000);
    try s.submit(.{ .survival = .{ .dart = .sights } });
    const goat = b.kernel.stockRow(0);
    const shot = g.air[1].?;
    goat.x = shot.position[0] + shot.velocity[0] * 0.03;
    goat.y = shot.position[1] + shot.velocity[1] * 0.03 - 0.4;
    goat.z = shot.position[2] + shot.velocity[2] * 0.03;
    gear.advance(&s);
    try t.expect(g.air[1] == null and !goat.has(park.animals.SF.SF_DEAD) and goat.scare_t > 0);
    try s.submit(.{ .survival = .{ .chamber = false } });
    try t.expectEqual(3, s.scenario.attempts);
    try t.expect(!g.dart_mode and g.dart_cycle == 0 and g.cycle > 0);
    try s.submit(.{ .survival = .{ .chamber = true } });
    try s.playerFrame(2_500_000_000);
    try t.expect(g.dart_mode and g.dart_cycle == 0 and g.cycle == 0);
    try t.expectEqual(5, g.loaded);
    try t.expectEqual(10, g.spare);
    var e: events.Event = .{ .kind = .survival_action, .tick = 1 };
    const at = [3]f64{ s.owner.x, s.owner.y, s.owner.z };
    gear.dartHit(&s, h, at, &e);
    try t.expect(g.darts[0].wait == 0 and g.darts[0].dose < 1);
    gear.dartHit(&s, h, at, &e);
    try t.expectEqual(90, g.darts[0].wait);
    for (0..89) |_| gear.advance(&s);
    try t.expect(ai.state(animal) != .sleep);
    gear.advance(&s);
    try t.expect(ai.state(animal) == .sleep);
    try t.expectEqual(240, b.plans[h.index].timer);
    s.scenario = .{};
    g.dart_mode = false;
    b.plans[h.index].timer = 1.0 / 15.0;
    for (0..3) |_| try s.step();
    try t.expect(ai.state(animal) != .sleep);
}

test "field parity a missed rifle shot alarms only the nearby stock and interested hunter" {
    const bytes = try field.island();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try field.load(bytes);
    defer s.deinit();
    const b = &s.population.?.herd;
    const p = &s.owner;
    const hatch = @import("../dinosaurs/hatch.zig");
    var hunters: [2]usize = undefined;
    for (0..2) |i| {
        try s.submit(.{ .wildlife = .{ .livestock = .{ .kind = .goat, .x = 64, .z = @intCast(9 + i) } } });
        const goat = b.kernel.stockRow(i);
        goat.z = p.z + (if (i == 0) @as(f64, 97) else 99);
        goat.y = p.y;
        goat.scare_t = 0;
        const h = try hatch.founder(&s.population.?, s.catalog.?.data(), .{ .species = "allosaurus", .x = 64, .z = @intCast(12 + i) }, true);
        hunters[i] = h.index;
        const d = b.kernel.dinoRow(h.index);
        d.hunger = 0.6;
        d.growth = 1;
        if (i == 1) d.z = p.z + 156;
    }
    p.pitch = 1.5;
    try s.submit(.{ .survival = .{ .fire = .eye } });
    try t.expectEqual(6, b.kernel.stockRow(0).scare_t);
    try t.expectEqual(0, b.kernel.stockRow(1).scare_t);
    try t.expect(b.plans[hunters[0]].wild.pursuit >= 0);
    try t.expect(b.plans[hunters[1]].wild.pursuit < 0);
}
