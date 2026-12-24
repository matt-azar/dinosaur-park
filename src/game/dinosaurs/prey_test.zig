//! Each prey species notices a hunter with its own best sense and answers
//! in its own way, on a flat known field.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const senses = park.senses;
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const signals = @import("signals.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const birth = @import("../wildlife/stock_birth.zig");
const clock = @import("../../integration/clock.zig");

/// A calm animal at rest where the scene put it.
fn calm(b: *Batch, i: usize) *an.Dino {
    const d = b.kernel.dinoRow(i);
    d.hunger = 0.2;
    d.thirst = 0.2;
    ai.pause(&b.plans[i], d, .idle, 0);
    return d;
}

fn actor(turn: *ai.Turn, i: usize) ai.Routine {
    return ai.Routine.init(turn, i, turn.batch.kernel.dino_region.items[i], park.world.get().tick);
}

fn between(a: f64, b: f64) f64 {
    return @abs(park.map.wrapPi(a - b));
}

test "prey senses: a sharp ear or nose warns early but only an ordinary range alarms" {
    defer park.world.shutdown();
    const m = try @import("behavior_test.zig").habitat(48);
    const plain = senses.Observer{ .x = 49, .eye = 3, .z = 49, .heading = 0 };
    var keen = plain;
    keen.ears = 1.4;
    // Straight behind it and out of sight, a runner heard at 30 m.
    const near = senses.Hunter{ .x = 49, .y = 2, .z = 20, .seen = 0, .sound = 30 };
    const far = senses.Hunter{ .x = 49, .y = 2, .z = 14, .seen = 0, .sound = 25 };
    try expect(senses.exposure(m, .{}, keen, near, 30, 40) >= 1);
    try expect(senses.exposure(m, .{}, plain, far, 30, 40) < senses.uneasy);
    const level = senses.exposure(m, .{}, keen, far, 30, 40);
    try expect(level >= senses.uneasy and level < 1);
}

test "prey senses: Stegosaurus notices a hunter later than Thescelosaurus, and holds its tail toward it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const plated = (try p.founder("stegosaurus", 40, 40, true)).index;
    const quick = (try p.founder("thescelosaurus", 43, 40, true)).index;
    const foe = (try p.founder("allosaurus", 41, 57, true)).index;
    try p.census();
    b.kernel.env.wind = .{};
    var turn = ai.Turn{ .batch = b };
    const f = b.kernel.dinoRow(foe);
    f.state = an.DS.DS_HUNT;
    f.speed = 0;
    for ([_]usize{ plated, quick }) |i| calm(b, i).heading = 0;
    var steg = actor(&turn, plated);
    var small = actor(&turn, quick);
    // 34 m off in the open, ahead of both.
    try expect(try herd.live(&small, clock.TICK, true));
    try equal(.flee, ai.state(small.d));
    _ = try herd.live(&steg, clock.TICK, true);
    try expect(ai.state(steg.d) != .flee);

    // Close by, it stands with its tail to the hunter and looks back.
    f.z = steg.d.z + 12;
    f.x = steg.d.x;
    b.kernel.buildIndex();
    _ = calm(b, plated);
    for (0..120) |i| {
        turn.searches = 8;
        _ = try herd.live(&steg, clock.TICK, i % 8 == 0);
        if (steg.look) |heading| _ = @import("behavior.zig").turnTo(steg.g, steg.d, heading, clock.TICK);
    }
    try equal(.watch, ai.state(steg.d));
    try expect(between(steg.d.heading, 0) > 2.2);
    try expect(between(herd.eyes(b, plated), 0) < 0.3);
    // Without a carnivore there it only looks.
    f.z += 60;
    b.kernel.buildIndex();
    try equal(steg.d.heading, herd.eyes(b, plated));
}

test "prey senses: a Triceratops that hears a hunter come rouses the other guards and calls the young in" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const guard = (try p.founder("triceratops", 40, 40, true)).index;
    const other = (try p.founder("triceratops", 47, 36, false)).index;
    const young = (try p.founder("triceratops", 40, 34, false)).index;
    const foe = (try p.founder("allosaurus", 40, 60, true)).index;
    try p.census();
    b.kernel.env.wind = .{};
    var turn = ai.Turn{ .batch = b };
    for ([_]usize{ other, young, guard }) |i| calm(b, i).heading = 0;
    b.kernel.dinoRow(young).growth = 0.4;
    const f = b.kernel.dinoRow(foe);
    f.state = an.DS.DS_HUNT;
    f.speed = 0;
    var r = actor(&turn, guard);
    // First a hint at 42 m, then alarm at 25 m.
    f.z = r.d.z + 42;
    b.kernel.buildIndex();
    try expect(try herd.live(&r, clock.TICK, true));
    try equal(.watch, ai.state(r.d));
    try equal(.idle, ai.state(b.kernel.dinoRow(other)));
    f.z = r.d.z + 25;
    b.kernel.buildIndex();
    turn.searches = 8;
    try expect(try herd.live(&r, clock.TICK, true));
    try equal(.watch, ai.state(b.kernel.dinoRow(other)));
    try expect(ai.state(b.kernel.dinoRow(young)) != .idle);
}

test "prey senses: Edmontosaurus herds run one way, call, and a thirsty mate far from the hunter drinks on" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const caller = (try p.founder("edmontosaurus", 40, 40, true)).index;
    const close = (try p.founder("edmontosaurus", 44, 40, false)).index;
    const dry = (try p.founder("edmontosaurus", 40, 48, false)).index;
    const far = (try p.founder("edmontosaurus", 40, 62, false)).index;
    try p.census();
    var turn = ai.Turn{ .batch = b };
    for ([_]usize{ caller, close, dry, far }) |i| _ = calm(b, i);
    b.kernel.dinoRow(dry).thirst = 0.7;
    const d = b.kernel.dinoRow(caller);
    try signals.warnHerd(&turn, caller, d.x - 6, d.z - 6, 28);
    try equal(.flee, ai.state(b.kernel.dinoRow(close)));
    try equal(.watch, ai.state(b.kernel.dinoRow(dry)));
    try equal(.watch, ai.state(b.kernel.dinoRow(far)));

    // Two on either side of the middle of the herd run closer to parallel
    // than straight away from the hunter.
    var ways: [2]f64 = undefined;
    var away: [2]f64 = undefined;
    for ([_]usize{ caller, close }, 0..) |i, n| {
        const w = &b.plans[i].wild;
        w.group_size = 4;
        w.center_x = d.x + 4;
        w.center_z = d.z;
        const r = actor(&turn, i);
        ways[n] = herd.flightHeading(&r, d.x + 4, d.z - 15);
        away[n] = std.math.atan2(r.d.x - d.x - 4, r.d.z - d.z + 15);
    }
    try expect(between(ways[0], ways[1]) < 0.01 and between(away[0], away[1]) > 0.4);
}

test "prey senses: a grown Brachiosaurus carries on and its call lifts the heads around it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const giant = (try p.founder("brachiosaurus", 40, 40, true)).index;
    const small = (try p.founder("triceratops", 40, 30, true)).index;
    const foe = (try p.founder("allosaurus", 40, 50, true)).index;
    _ = try birth.grown(b, sp.GOAT, 44, 40);
    const goat = b.kernel.stockRow(b.kernel.stock.used - 1);
    try p.census();
    b.kernel.env.wind = .{};
    p.s.time.tick = 100 * clock.HZ;
    park.world.get().tick = p.s.time.tick;
    const f = b.kernel.dinoRow(foe);
    f.state = an.DS.DS_HUNT;
    calm(b, giant).heading = 0;
    _ = calm(b, small);
    var turn = ai.Turn{ .batch = b };
    var r = actor(&turn, giant);
    try expect(!try herd.live(&r, clock.TICK, true));
    try equal(.idle, ai.state(r.d));
    try equal(p.s.time.tick, r.plan.wild.called);
    try equal(.watch, ai.state(b.kernel.dinoRow(small)));
    try equal(an.ST.ST_WATCH, goat.state);
}

fn stockStep(p: *Scene) !void {
    const b = &p.s.population.?.herd;
    p.s.time.tick += 1;
    park.world.get().tick = p.s.time.tick;
    b.kernel.buildIndex();
    try @import("hunting.zig").move(b, p.s.time.tick, clock.TICK);
}

test "prey senses: an uneasy goat lifts its head toward a hunter, and a scared herd of goats scatters" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const first = k.stock.used;
    for ([_][2]u16{ .{ 38, 40 }, .{ 40, 40 }, .{ 42, 40 } }) |at| {
        _ = try birth.grown(b, sp.GOAT, at[0], at[1]);
        const a = k.stockRow(k.stock.used - 1);
        a.hunger = 0.3;
        a.thirst = 0.1;
        a.band = 1;
        a.heading = std.math.pi / 2.0;
    }
    const foe = (try p.founder("allosaurus", 40, 60, true)).index;
    try p.census();
    k.env.wind = .{};
    const f = k.dinoRow(foe);
    const a = k.stockRow(first + 1);
    f.state = an.DS.DS_HUNT;
    f.flags = @floatFromInt(sp.CARNIVORE | sp.AFTER_STOCK);
    f.target = @floatFromInt(first + 1);
    f.speed = 0;
    f.x = a.x;
    // Past the edge of alarm for a raised head (18 m x 1.2 x 1.3) and well
    // inside the range of a hint.
    f.z = a.z + 35;
    var looked = false;
    for (0..20 * clock.HZ) |_| {
        try stockStep(&p);
        try expect(a.state != an.ST.ST_FLEE);
        if (a.state == an.ST.ST_WATCH and a.has(an.SF.SF_THREAT) and between(a.heading, 0) < 0.2) looked = true;
    }
    try expect(looked);

    const width = k.stockRow(first + 2).x - k.stockRow(first).x;
    f.z = a.z + 8;
    for (0..3 * clock.HZ) |_| try stockStep(&p);
    for (first..first + 3) |i| try equal(an.ST.ST_FLEE, k.stockRow(i).state);
    try expect(k.stockRow(first + 2).x - k.stockRow(first).x > width + 2);
}
