//! The player on foot is hunted with the same foresight as an animal, on
//! land and in the water, and shots are remembered like any other attack.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const chase = @import("chase.zig");
const memory = @import("memory.zig");
const owner = @import("../player/owner.zig");
const target = @import("../wildlife/wild_target.zig");
const water = @import("../wildlife/wild_water.zig");
const stock = @import("../wildlife/stock_birth.zig");
const Event = @import("../simulation/events.zig").Event;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const t = std.testing;
const expect = t.expect;

/// A hungry hunter that is already after the player, who stands at cell
/// (x, z) and faces `yaw`.
fn hunt(p: *Scene, name: []const u8, x: i32, z: i32, yaw: f64) !usize {
    return huntFrom(p, name, .{ 40, 40 }, x, z, yaw);
}

fn huntFrom(p: *Scene, name: []const u8, from: [2]u16, x: i32, z: i32, yaw: f64) !usize {
    const i = (try p.founder(name, from[0], from[1], true)).index;
    try p.census();
    const at = park.world.get().map.cellCenter(x, z);
    try owner.place(&p.s, at.x, at.z, yaw);
    p.s.owner.spared_until = 0;
    const b = &p.s.population.?.herd;
    const d = b.kernel.dinoRow(i);
    d.hunger = 0.6;
    d.thirst = 0;
    d.heading = std.math.atan2(at.x - d.x, at.z - d.z);
    d.state = an.DS.DS_HUNT;
    b.plans[i].wild.pursuit = @intCast(z * @as(i32, @intCast(park.world.get().map.n)) + x);
    return i;
}

fn run(p: *Scene) !void {
    try owner.steer(&p.s, .{ .forward = 1, .running = true, .yaw = p.s.owner.yaw, .ticks = 2 });
    try p.s.step();
}

test "owner chase: a hunter cuts the corner to a player who runs across in front of it, and bites" {
    var p = try Scene.init(true);
    defer p.deinit();
    const i = try hunt(&p, "allosaurus", 54, 36, 0);
    const d = p.s.population.?.herd.kernel.dinoRow(i);
    const o = &p.s.owner;
    var led = false;
    for (0..12 * clock.HZ) |_| {
        try run(&p);
        const toward = std.math.atan2(o.x - d.x, o.z - d.z);
        // The player runs toward greater z, so the lead is at a smaller angle.
        if (an.hyp(o.x - d.x, o.z - d.z) > 12 and park.map.wrapPi(toward - d.heading) > 0.1) led = true;
        if (o.health < 1) break;
    }
    try expect(led and o.health < 1);
}

test "owner chase: a save halfway through a chase changes nothing" {
    var ends: [2][]u8 = undefined;
    for (&ends, [_]bool{ false, true }) |*end, restart| {
        // The flat field of the other tests is not part of a save.
        var p = try Scene.init(false);
        defer p.deinit();
        const i = try huntFrom(&p, "allosaurus", .{ 64, 8 }, 66, 16, 1);
        for (0..15) |_| try run(&p);
        try expect(ai.state(p.s.population.?.herd.kernel.dinoRow(i)) == .hunt and !p.s.owner.dead);
        if (restart) try p.reload();
        for (0..35) |_| if (!p.s.owner.dead) try run(&p);
        end.* = try p.s.checkpoint(t.allocator);
    }
    defer for (ends) |end| t.allocator.free(end);
    try t.expectEqualSlices(u8, ends[0], ends[1]);
}

test "owner chase: a hunter soon gives up on a player it can't catch, in a reserve and in a park" {
    for ([_]@import("../progression/progress.zig").Mode{ .reserve, .sandbox }) |mode| {
        var p = try Scene.init(true);
        defer p.deinit();
        p.s.progress.mode = mode;
        const i = try hunt(&p, "deinonychus", 50, 40, 0.5 * std.math.pi);
        const b = &p.s.population.?.herd;
        const d = b.kernel.dinoRow(i);
        // Slower than a running player.
        d.run = 4;
        var ticks: usize = 0;
        while (ticks < 20 * clock.HZ and d.hunt_rest == 0) : (ticks += 1) try run(&p);
        try expect(ticks > 5 * clock.HZ and ticks < 15 * clock.HZ);
        try expect(ai.state(d) == .watch and p.s.owner.health == 1);
        // It is not out of breath, so it is ready again before long.
        try expect(d.hunt_rest > 10 and d.hunt_rest < 40);
    }
}

test "owner chase: a swimmer heads for where the player is swimming to, but not through a bank" {
    var p = try Scene.init(true);
    defer p.deinit();
    const m = &park.world.get().map;
    for (30..60) |z| for (36..60) |x| {
        _ = m.setCell(@intCast(z * 128 + x), park.map.WATER, 0, 0, 0, false);
    };
    const i = (try p.founder("deinosuchus", 34, 45, false)).index;
    try p.census();
    const b = &p.s.population.?.herd;
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, i, -1, park.world.get().tick);
    for ([_]i32{ 45, 58 }, [_]bool{ true, false }) |row, open| {
        const at = m.cellCenter(38, 45);
        ai.pause(r.plan, r.d, .swim, 0);
        r.d.x, r.d.y, r.d.z = .{ at.x, at.y, at.z };
        r.plan.wild.water = .{ .version = b.ecology.survey.revision orelse 0, .bank = 45 * 128 + 35, .target = 45 * 128 + 38 };
        const prey = m.cellCenter(50, row);
        const swim = chase.Motion{ .z = 2, .speed = 2 };
        const straight = std.math.atan2(prey.x - at.x, prey.z - at.z);
        try expect(try water.pursue(&r, row * 128 + 50, prey.x, prey.z, swim, false, clock.TICK));
        const heading = std.math.atan2(r.d.x - at.x, r.d.z - at.z);
        // Greater z is at a smaller angle.
        if (open) try expect(heading < straight - 0.1) else try expect(heading > straight - 0.1);
    }
}

fn attacks(b: anytype, who: ?memory.Who) f64 {
    var most: f64 = 0;
    for (memory.of(b, who)) |q| if (q.kind == .attack) {
        most = @max(most, q.strength);
    };
    return most;
}

test "owner chase: a herd remembers where the player shot, killed or barely missed one of them" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const hit = (try p.founder("edmontosaurus", 40, 40, true)).index;
    const mate = (try p.founder("edmontosaurus", 43, 40, false)).index;
    const far = (try p.founder("triceratops", 40, 90, true)).index;
    for ([_]u8{ sp.GOAT, sp.PIG }) |kind| for (0..2) |k| {
        _ = try stock.grown(b, kind, @intCast(70 + k), if (kind == sp.GOAT) 40 else 70);
    };
    try p.census();
    for (0..4) |i| {
        const a = b.kernel.stockRow(i);
        a.herd = 2;
        a.band = if (i < 2) 1 else 2;
    }
    const herd = memory.dinosaur(b, mate);
    const goats = memory.livestock(b.kernel.stockRow(1));
    const pigs = memory.livestock(b.kernel.stockRow(3));
    const from = [3]f64{ 20, 0, 20 };
    var e = Event{ .kind = .survival_action, .tick = p.s.time.tick, .detail = "" };
    target.apply(&p.s, .{ .distance = 1, .row = hit, .zone = .limb }, .rifle, from, &e);
    try t.expectEqual(memory.bitten, attacks(b, herd));
    try t.expectEqual(0, attacks(b, memory.dinosaur(b, far)) + attacks(b, goats) + attacks(b, pigs));
    target.apply(&p.s, .{ .distance = 1, .row = hit, .zone = .head }, .rifle, from, &e);
    try expect(b.kernel.dinoRow(hit).has(sp.DEAD));
    try t.expectEqual(memory.killed, attacks(b, herd));
    // One goat falls to the axe and the other saw it.
    target.apply(&p.s, .{ .distance = 1, .row = 0, .zone = .stock }, .axe, from, &e);
    try t.expectEqual(memory.killed, attacks(b, goats));
    // A round passes a pig a few meters off and lands far behind it.
    const a = b.kernel.stockRow(2);
    memory.shotAt(b, .{ a.x - 40, a.y + 2, a.z + 5 }, .{ a.x + 60, a.y, a.z + 5 });
    try t.expectEqual(memory.chased, attacks(b, pigs));
    try t.expectEqual(0, attacks(b, memory.dinosaur(b, far)));
    // It is saved like any other memory.
    try p.reload();
    try t.expectEqual(memory.chased, attacks(&p.s.population.?.herd, pigs));
}

/// Steps until it has bitten the player or gives up. True if it bit.
fn bitten(p: *Scene, seconds: usize) !bool {
    for (0..seconds * clock.HZ) |_| {
        try p.s.step();
        if (p.s.owner.health < 1) return true;
    }
    return false;
}

test "owner chase: fences beside the player are no safe place from a hunter that has no room to turn" {
    // Layouts in which it once stood beside the player until it gave up.
    for ([_][]const u8{ "tyrannosaurus", "tyrannosaurus", "deinonychus", "deinonychus" }, [_]u64{ 7, 32, 1, 4 }) |name, layout| {
        var p = try Scene.init(true);
        defer p.deinit();
        var rng = park.rng.at(77, layout, 0, 1);
        for (0..10) |_| {
            const x: i64 = 43 + @as(i64, @intCast(rng.below(9)));
            const z: i64 = 36 + @as(i64, @intCast(rng.below(9)));
            _ = park.world.get().map.setEdge(@intCast(rng.below(2)), z * 129 + x, park.map.FENCE_HIGH);
        }
        _ = try hunt(&p, name, 47, 40, 0);
        try expect(try bitten(&p, 30));
    }
}

test "owner chase: the corner of a fence is no safe place" {
    for ([_][]const u8{ "deinonychus", "allosaurus" }) |name| for ([_]i32{ 44, 47 }) |start| for ([_]f64{ 0, 1.2 }) |off| {
        var p = try Scene.init(true);
        defer p.deinit();
        const m = &park.world.get().map;
        // Along x at the north side of row 50, and along z at column 50.
        for (36..50) |x| _ = m.setEdge(0, @intCast(50 * 128 + x), park.map.FENCE_HIGH);
        for (36..50) |z| _ = m.setEdge(1, @intCast(z * 129 + 50), park.map.FENCE_HIGH);
        _ = try hunt(&p, name, start, 49, 0.5 * std.math.pi);
        p.s.owner.z += off - 1.2;
        const o = &p.s.owner;
        for (0..25 * clock.HZ) |_| {
            try run(&p);
            if (o.health < 1) break;
        }
        try expect(o.health < 1);
    };
}

test "owner chase: a player who stands near the corner of a pen is bitten, by the longest hunters too" {
    for ([_][]const u8{ "tyrannosaurus", "spinosaurus", "allosaurus", "deinonychus" }) |name| for ([_]u16{ 45, 47 }, [_]f64{ 103.4, 102 }) |start, x| for ([_]f64{ 103.7, 103, 101.5 }) |z| {
        var p = try Scene.init(true);
        defer p.deinit();
        const m = &park.world.get().map;
        // The pen runs from 80 to 104 m both ways.
        for (40..52) |c| for ([_]usize{ 40, 52 }) |line| {
            _ = m.setEdge(0, @intCast(line * 128 + c), park.map.FENCE_HIGH);
            _ = m.setEdge(1, @intCast(c * 129 + line), park.map.FENCE_HIGH);
        };
        const d = p.s.population.?.herd.kernel.dinoRow(try huntFrom(&p, name, .{ start, 46 }, 51, 51, 0));
        d.heading = 0.77;
        p.s.owner.x = x;
        p.s.owner.z = z;
        try expect(try bitten(&p, 32));
    };
}

test "owner chase: running in circles round a Deinonychus does not keep the player safe" {
    var p = try Scene.init(true);
    defer p.deinit();
    const d = p.s.population.?.herd.kernel.dinoRow(try hunt(&p, "deinonychus", 45, 40, 0));
    const o = &p.s.owner;
    for (0..8 * clock.HZ) |_| {
        const away = an.hyp(o.x - d.x, o.z - d.z) - 2.6;
        const yaw = std.math.atan2(o.x - d.x, o.z - d.z) + 0.5 * std.math.pi + std.math.clamp(0.8 * away, -1, 1);
        try owner.steer(&p.s, .{ .forward = 1, .running = true, .yaw = yaw, .ticks = 2 });
        try p.s.step();
        if (o.health < 1) return;
    }
    return error.NeverBitten;
}

test "owner chase: a hunter that rests after a lost chase still turns on a player who shoots it or walks up to it" {
    for ([_]bool{ true, false }) |shot| {
        var p = try Scene.init(true);
        defer p.deinit();
        const i = try hunt(&p, "allosaurus", if (shot) 50 else 42, 40, 0);
        const b = &p.s.population.?.herd;
        const d = b.kernel.dinoRow(i);
        const o = &p.s.owner;
        ai.pause(&b.plans[i], d, .idle, 0);
        d.hunt_rest = 40;
        if (shot) @import("../wildlife/wild_impact.zig").hit(&p.s, i, 0.05, .{ o.x, o.y, o.z }, false);
        try expect(try bitten(&p, 10));
    }
}
