//! Luring prey to a known bank. Stand the victim still while exercising
//! live target selection, the swept body, movement and bite code.
const std = @import("std");
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const ai = @import("behavior.zig");
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const water = @import("../wildlife/wild_water.zig");
const stock = @import("../wildlife/stock_birth.zig");
const select = @import("hunting_select.zig");
const side = 128;

fn pond() *park.map.Map {
    const m = &park.world.get().map;
    for (36..50) |z| for (36..45) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    return m;
}

fn floatAt(r: *ai.Routine, x: i32, z: i32) void {
    const at = r.g.m.cellCenter(x, z);
    ai.pause(r.plan, r.d, .swim, 0);
    r.d.x, r.d.y, r.d.z = .{ at.x, at.y, at.z };
    r.d.heading = std.math.pi / 2.0;
    r.d.hunger, r.d.thirst = .{ 0.5, 0.13 };
    r.plan.think = 0;
    r.plan.wild.water = .{
        .version = r.turn.batch.ecology.survey.revision orelse 0,
        .bank = z * side + 45,
        .target = z * side + x,
        .balance = 1,
    };
    r.turn.batch.kernel.buildIndex();
}

test "herd habitat: ambush ignores carrion, respects the 18 m cut-off, hits once on landing and never through a fence" {
    for ([_]bool{ true, false }) |blocked| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = pond();
        const croc = try p.founder("deinosuchus", 46, 43, false);
        _ = try stock.grown(b, sp.GOAT, 45, 43);
        _ = try stock.grown(b, sp.PIG, 50, 43);
        const meat = b.kernel.stockRow(0);
        const pig = b.kernel.stockRow(1);
        meat.put(an.SF.SF_DEAD, true);
        b.stock.extra[0].meat_kg = 12;
        if (blocked) for (36..50) |z| {
            _ = m.setEdge(1, @intCast(z * (side + 1) + 45), park.map.FENCE_HIGH);
        };
        try p.census();
        const home = m.regionOf(46, 43);
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, croc.index, home, park.world.get().tick);
        floatAt(&r, 41, 43);
        try expect(select.ambush(b, r.d, r.plan, home) == null);
        pig.x = m.cellCenter(47, 43).x;
        b.kernel.buildIndex();
        try equal(1, select.ambush(b, r.d, r.plan, home).?.row);
        try expect(try water.live(&r, clock.TICK));
        try equal(.ambush, ai.state(r.d));
        try equal(1, r.d.target);
        var ticks: usize = 0;
        while (ticks < 64 and ai.state(r.d) == .ambush) : (ticks += 1) {
            try expect(try water.live(&r, clock.TICK));
        }
        try expect(ticks > 0 and ticks <= 53);
        if (blocked) {
            try expect(r.d.x < 90 and !water.clearStrike(r.d, pig.x, pig.z));
            try equal(1, pig.health);
            try equal(.swim, ai.state(r.d));
            try equal(25, r.plan.wild.water.rest);
            try expect(r.plan.timer >= 6 and r.plan.timer <= 12);
        } else {
            // It bites once as it lands and keeps hold (`lurker.zig`).
            try expect(pig.x - r.d.x <= @import("../wildlife/lurker.zig").grasp(b, croc.index) + 1 and pig.health < 1);
            try equal(.grip, r.plan.wild.manual.action);
            try equal(.held, b.stock.social[1].manual.action);
        }
        try equal(12, b.stock.extra[0].meat_kg);
    }
}

test "herd habitat: Deinosuchus seeks its pool, waits after leaving and ranges on land when desperate" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = pond();
    const croc = try p.founder("deinosuchus", 50, 43, false);
    try p.census();
    const home = m.regionOf(50, 43);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, croc.index, home, park.world.get().tick);
    r.d.hunger = 0.4;
    try expect((try water.lurk(&r)).?);
    try equal(.to_swim, ai.state(r.d));
    ai.pause(r.plan, r.d, .idle, 0);
    r.plan.wild.water.cooldown = 12;
    try expect(!(try water.lurk(&r)).?);
    r.d.hunger = 0.81;
    try expect(try water.lurk(&r) == null);
    floatAt(&r, 41, 43);
    r.plan.timer = 0.03;
    try expect(try water.live(&r, clock.TICK));
    try equal(.swim, ai.state(r.d));
    try expect(r.plan.timer >= 20 and r.plan.timer <= 40);
}

test "herd habitat: owner on the shore gets one surge bite, a fence prevents contact and diving starts an ordinary swim chase" {
    const owner = @import("hunting_owner.zig");
    const Case = enum { land, fence, dive };
    for ([_]Case{ .land, .fence, .dive }) |trial| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const m = pond();
        const croc = try p.founder("deinosuchus", 46, 43, false);
        if (trial == .fence) for (36..50) |z| {
            _ = m.setEdge(1, @intCast(z * (side + 1) + 45), park.map.FENCE_HIGH);
        };
        try p.census();
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, croc.index, -1, park.world.get().tick);
        floatAt(&r, 41, 43);
        r.plan.attack = 6;
        const target = &b.ecology.traveler;
        target.* = .{ .active = true, .x = 95, .z = 87, .eye = 1.7, .region = m.regionOf(47, 43), .cell = 43 * side + 47 };
        try expect(try owner.live(&r, clock.TICK));
        try equal(.ambush, ai.state(r.d));
        if (trial == .dive) {
            target.swimming = true;
            target.x = 83;
            target.z = 75;
            target.cell = 37 * side + 41;
            target.region = -1;
            try expect(try owner.live(&r, clock.TICK));
            try equal(.swim, ai.state(r.d));
            try expect(r.d.z < 87 and r.d.speed <= r.d.run * 0.751);
            owner.contact(&p.s);
            try equal(1, p.s.owner.health);
            target.swimming = false;
            target.region = m.regionOf(47, 43);
            target.x = 95;
            target.z = 87;
            target.cell = 43 * side + 47;
            // Out of the water within its reach, the player is surged at again.
            try expect(try owner.live(&r, clock.TICK));
            try equal(.ambush, ai.state(r.d));
            try expect(!target.strikes.isSet(croc.index));
            continue;
        }
        for (0..54) |_| {
            try expect(try owner.live(&r, clock.TICK));
            owner.contact(&p.s);
            if (ai.state(r.d) != .ambush) break;
            try equal(1, p.s.owner.health);
        }
        try expect(!target.strikes.isSet(croc.index));
        if (trial == .fence) {
            try equal(1, p.s.owner.health);
            try equal(.swim, ai.state(r.d));
            try equal(25, r.plan.wild.water.rest);
        } else {
            try equal(.hunt, ai.state(r.d));
            try t.expectApproxEqAbs(@as(f64, 0.75), p.s.owner.health, 1e-8);
            owner.contact(&p.s);
            try expect(p.s.owner.health > 0.74);
        }
    }
}

test "herd habitat: an unreachable swimmer cannot hold an ordinary hunter on the bank forever" {
    const owner = @import("hunting_owner.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = pond();
    const raptor = try p.founder("deinonychus", 45, 43, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, raptor.index, m.regionOf(45, 43), park.world.get().tick);
    r.d.hunger = 0.5;
    r.d.thirst = 0.15;
    b.ecology.traveler = .{ .active = true, .swimming = true, .x = 79, .z = 87, .eye = 0.3, .region = -1, .cell = 43 * side + 39 };
    for (0..34 * clock.HZ) |i| {
        turn = .{ .batch = b };
        park.world.get().tick += 1;
        _ = try owner.live(&r, clock.TICK);
        owner.contact(&p.s);
        if (r.d.hunt_rest > 0) {
            try expect(i >= 32 * clock.HZ);
            break;
        }
    }
    try equal(1, p.s.owner.health);
    // It stood on the bank and has its breath left.
    try equal(@import("chase.zig").recovery(r.plan), r.d.hunt_rest);
    try equal(60, r.plan.wild.water.rest);
    try expect(r.plan.route.empty());
    r.d.hunt_rest = 0;
    _ = try water.live(&r, 46);
    try expect(!try owner.live(&r, clock.TICK));
    _ = try water.live(&r, 14);
    try expect(try owner.live(&r, clock.TICK));
}

test "herd habitat: a played pig diving mid-lunge stays the same quarry until the shore" {
    const owner = @import("hunting_owner.zig");
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const m = pond();
    const croc = try p.founder("deinosuchus", 46, 43, false);
    _ = try stock.grown(b, sp.PIG, 47, 43);
    const pig = b.kernel.stockRow(0);
    pig.put(an.SF.SF_CONTROLLED, true);
    try p.census();
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, croc.index, -1, park.world.get().tick);
    floatAt(&r, 41, 43);
    try expect(try water.live(&r, clock.TICK));
    try equal(.ambush, ai.state(r.d));
    try equal(0, r.d.target);
    const spot = m.cellCenter(44, 39);
    pig.x, pig.z = .{ spot.x, spot.z };
    b.ecology.traveler = .{ .active = true, .stock = 0, .swimming = true, .x = pig.x, .z = pig.z, .eye = 0.3, .cell = 39 * side + 44 };
    try expect(try owner.live(&r, clock.TICK));
    try equal(.swim, ai.state(r.d));
    try equal(0, r.plan.wild.water.rest);
    try equal(39 * side + 44, r.plan.wild.pursuit);
    for (0..4 * clock.HZ) |_| {
        try @import("strike.zig").dinoTick(&turn, croc.index, clock.TICK);
        try expect(try owner.live(&r, clock.TICK));
        owner.contact(&p.s);
        if (pig.health < 1) break;
    }
    try expect(pig.health < 1 and p.s.owner.health == 1);
    b.ecology.traveler = .{};
    pig.x = m.cellCenter(46, 39).x;
    try expect(!try owner.live(&r, clock.TICK));
    try equal(-1, r.plan.wild.pursuit);
}
