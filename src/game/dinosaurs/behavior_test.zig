//! Advance real animal rows on a small exhibit. These checks supply no
//! commands or reference routes, including after a mid-walk checkpoint.
const std = @import("std");
const park = @import("park");
const ai = @import("behavior.zig");
const dinos = @import("dinos.zig");
const Batch = dinos.DinoBatch;
const map = park.map;
const Dino = park.animals.Dino;
const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;
pub const side = 17;
const inside = 8 * side + 4;
const east = inside + 1;
const south = inside + side;
const pond = 8 * side + 13;
const entrances = [_]dinos.Feeder{
    .{ .access = east, .inside = inside },
    .{ .access = south, .inside = inside },
};

pub fn exhibit() !*map.Map {
    const m = try habitat(side);
    try expect(m.setCell(inside, map.BUILT, 0, 0, 0, false));
    try expect(m.setCell(pond, map.WATER, 0, 0, 0, false));
    return m;
}

pub fn habitat(comptime width: usize) !*map.Map {
    const world = park.world.get();
    world.seed = 876;
    const m = &world.map;
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((width + 1) * (width + 1));
    try expect(m.setHeights(&heights, width, 2));
    const empty: [width * width]u8 = @splat(0);
    const deck: [width * width]f32 = @splat(0);
    try expect(m.setCells(width, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    return m;
}

pub fn at(x: i32, z: i32) Dino {
    var d = park.animals.defaultDino();
    d.x = @floatFromInt(2 * x + 1);
    d.z = @floatFromInt(2 * z + 1);
    d.number = 13;
    d.walk = 2;
    d.run = 6;
    d.thirst_rate = 1.0 / 180.0;
    return d;
}

pub fn run(batch: *Batch, ticks: usize) !ai.Stats {
    var total: ai.Stats = .{};
    const world = park.world.get();
    for (0..ticks) |_| {
        world.tick += 1;
        total.add(try ai.step(batch, world.tick, @import("../../integration/clock.zig").TICK));
    }
    return total;
}

fn doing(d: *const Dino, action: ai.State) bool {
    return d.state == @as(f64, @floatFromInt(@backingInt(action)));
}

test "severe thirst interrupts hunger, the walker goes around a fence and feeds after drinking" {
    defer park.world.shutdown();
    const m = try exhibit();
    for (5..12) |z| try expect(m.setEdge(1, @intCast(z * (side + 1) + 9), map.FENCE_HIGH));
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var row = at(5, 8);
    row.hunger = 0.91;
    row.thirst = 0.85;
    // Include the trunk, nose and tail in this route's fence checks.
    row.trunk_front = 0.6;
    row.trunk_back = 0.6;
    row.trunk_half = 0.25;
    row.head_front = 1.3;
    row.head_half = 0.1;
    row.tail_back = 1.3;
    row.tail_half = 0.1;
    row.neck_at = 0.5;
    row.tail_at = 0.5;
    const id = try batch.add(row, .{});
    const d = batch.kernel.dinoRow(id);
    var total = try run(&batch, 1);
    try expect(doing(d, .to_water));
    try equal(pond - 1, batch.plans[id].goal);
    try expect(batch.plans[id].route.left() > 7);
    for (0..2500) |_| {
        const before = m.cellOf(d.x, d.z);
        total.add(try run(&batch, 1));
        const after = m.cellOf(d.x, d.z);
        try expect(m.mayStep(before.x, before.z, after.x, after.z));
        var shapes: [3]map.Shape = undefined;
        const body = park.animals.Animals.bodyOf(d, &shapes);
        try expect(m.bodyFence(d.x, d.z, d.heading, body, map.BODY_ALL) <= 0.00001);
        if (total.drinks == 0) try equal(0, total.meals);
        if (d.hunger <= 0.1) break;
    }
    try equal(1, total.drinks);
    try equal(1, total.meals);
    try expect(total.routes >= 2 and d.thirst < 0.4 and d.hunger <= 0.1);
}

test "closing the side in use stops the meal without cutting off the other side" {
    defer park.world.shutdown();
    const m = try exhibit();
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var row = at(5, 8);
    row.hunger = 0.8;
    row.heading = -std.math.pi / 2.0;
    const id = try batch.add(row, .{});
    const d = batch.kernel.dinoRow(id);
    try equal(1, (try run(&batch, 4)).meals);
    try expect(doing(d, .eat));
    try equal(east, batch.plans[id].goal);
    const hunger = d.hunger;
    try expect(m.setEdge(1, 8 * (side + 1) + 5, map.FENCE_BASIC));
    _ = try run(&batch, 1);
    try expect(doing(d, .idle) and d.hunger > hunger);
    _ = try run(&batch, 15);
    try equal(south, batch.plans[id].goal);
    try equal(1, (try run(&batch, 500)).meals);
    try expect(d.hunger < 0.1);
}

test "a roof over the water and a fence across the exhibit prevent remote relief" {
    defer park.world.shutdown();
    const m = try exhibit();
    try expect(m.setCell(pond, map.WATER | map.PATH, map.BRIDGE_FOOT, 0, 1, false));
    for (0..side) |z| try expect(m.setEdge(1, @intCast(z * (side + 1) + 8), map.FENCE_BASIC));
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var row = at(12, 8);
    row.hunger = 0.7;
    row.thirst = 0.7;
    const id = try batch.add(row, .{});
    const d = batch.kernel.dinoRow(id);
    const total = try run(&batch, 600);
    try equal(0, total.meals + total.drinks);
    try expect(total.routes > 0 and d.x > 16 and d.hunger > row.hunger and d.thirst > row.thirst);
    try expect(m.setCell(pond, map.WATER, 0, 0, 0, false));
    try equal(1, (try run(&batch, 820)).drinks);
    try expect(d.thirst < 0.25 and d.hunger > row.hunger);
}

test "an animal in water returns to a bank in its home region" {
    defer park.world.shutdown();
    const m = try exhibit();
    const home = pond - 1;
    // A narrow pond separates two disjoint regions.
    for (0..side) |z| {
        if (z != 8) try expect(m.setCell(@intCast(z * side + 13), map.WATER, 0, 0, 0, false));
    }
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    var row = at(13, 8);
    row.x += 0.8;
    row.state = park.animals.DS.DS_SWIM;
    const id = try batch.add(row, .{ .home = home });
    const d = batch.kernel.dinoRow(id);
    _ = try run(&batch, 30);
    try expect(d.x < 26);
    try equal(m.regionOf(12, 8), park.animals.Ground.now().regionOf(d.x, d.z));
}

test "sleep ends on its timer, a hungry carnivore ignores plants and a dead row stays still" {
    defer park.world.shutdown();
    _ = try exhibit();
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var row = at(5, 8);
    row.hunger = 0.8;
    row.flags = park.spatial.CARNIVORE;
    row.state = park.animals.DS.DS_SLEEP;
    const id = try batch.add(row, .{ .timer = 1 });
    const d = batch.kernel.dinoRow(id);
    try equal(0, (try run(&batch, 12)).decisions);
    try expect(doing(d, .sleep));
    const total = try run(&batch, 600);
    try equal(0, total.meals);
    try expect(!doing(d, .sleep) and d.hunger > row.hunger and total.routes > 0);
    d.life = d.age;
    const x = d.x;
    const z = d.z;
    try equal(1, (try run(&batch, 60)).deaths);
    try expect(d.has(park.spatial.DEAD) and batch.plans[id].route.empty());
    try equal(x, d.x);
    try equal(z, d.z);
}

test "a mid-route checkpoint reproduces long autonomous runs including rest, drinks and meals" {
    defer park.world.shutdown();
    _ = try exhibit();
    var checkpoint = std.Io.Writer.Allocating.init(testing.allocator);
    defer checkpoint.deinit();
    var expected = std.Io.Writer.Allocating.init(testing.allocator);
    defer expected.deinit();
    var counts: ai.Stats = undefined;
    const first_ticks = 44;
    const more = 9000;
    {
        var batch = try Batch.empty(&entrances);
        defer batch.deinit();
        var row = at(15, 5);
        row.hunger = 0.75;
        const id = try batch.add(row, .{ .fatigue = 0.8 });
        _ = try run(&batch, first_ticks);
        const p = &batch.plans[id];
        try expect(p.route.at > 0 and !p.route.empty() and p.feeder >= 0);
        try batch.writeState(&checkpoint.writer);
        counts = try run(&batch, more);
        try expect(counts.meals > 1 and counts.drinks > 1 and counts.rests > 0 and counts.deaths == 0);
        try batch.writeState(&expected.writer);
    }
    park.world.get().tick = first_ticks;
    var resumed = try Batch.restore(checkpoint.written());
    defer resumed.deinit();
    try equal(counts, try run(&resumed, more));
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try resumed.writeState(&actual.writer);
    try testing.expectEqualSlices(u8, expected.written(), actual.written());
}

test "blocking the first approach mid-walk makes the animal try another side" {
    defer park.world.shutdown();
    const m = try exhibit();
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var row = at(7, 8);
    row.heading = -std.math.pi / 2.0;
    row.hunger = 0.8;
    const id = try batch.add(row, .{});
    _ = try run(&batch, 1);
    try equal(east, batch.plans[id].goal);
    try expect(m.setEdge(1, 8 * (side + 1) + 7, map.FENCE_HIGH));
    const total = try run(&batch, 60);
    try equal(1, total.blocked);
    try equal(east, batch.plans[id].refused[0]);
    try equal(south, batch.plans[id].goal);
    try equal(1, (try run(&batch, 200)).meals);
}

test "a simultaneous release spreads searches over several ticks and every walker gets a turn" {
    defer park.world.shutdown();
    _ = try exhibit();
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    for (0..32) |i| {
        var row = at(@intCast(10 + i % 6), @intCast(1 + i / 6));
        row.number = @floatFromInt(i + 1);
        row.hunger = 0.8;
        _ = try batch.add(row, .{});
    }
    try equal(16, (try run(&batch, 1)).routes);
    _ = try run(&batch, 16);
    for (0..32) |id| try expect(batch.plans[id].feeder >= 0);
}

test "a sustained route backlog cannot deny the last arrivals water" {
    defer park.world.shutdown();
    _ = try exhibit();
    var batch = try Batch.empty(&entrances);
    defer batch.deinit();
    var served: [48]bool = @splat(false);
    for (0..served.len) |i| {
        var row = at(@intCast(2 + i % 12), @intCast(2 + i / 12));
        row.number = @floatFromInt(i + 1);
        row.thirst = 0.9;
        _ = try batch.add(row, .{});
    }
    // All 48 request fresh routes each tick, including those that already
    // had a turn. With a fixed starting row the last 32 never get one.
    for (0..8) |_| {
        for (0..served.len) |i| {
            const p = &batch.plans[i];
            ai.pause(p, batch.kernel.dinoRow(i), .idle, 0);
            p.think = 0;
        }
        try equal(dinos.route_budget, (try run(&batch, 1)).routes);
        for (&served, 0..) |*done, id| done.* = done.* or ai.state(batch.kernel.dinoRow(id)) == .to_water;
    }
    try expect(std.mem.allEqual(bool, &served, true));
}

test "a long animal can back out of a fenced pond when it cannot pivot" {
    defer park.world.shutdown();
    const m = try exhibit();
    for (0..12) |z| {
        if (z < 8) try expect(m.setCell(@intCast(z * side + 13), map.WATER, 0, 0, 0, false));
        for (13..15) |x| try expect(m.setEdge(1, @intCast(z * (side + 1) + x), map.FENCE_HIGH));
    }
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    var row = at(13, 8);
    row.state = park.animals.DS.DS_RETURN_BANK;
    row.heading = std.math.pi;
    row.trunk_front = 1.6;
    row.trunk_back = 1.6;
    row.trunk_half = 0.35;
    row.head_front = 2.2;
    row.head_half = 0.1;
    row.tail_back = 2.2;
    row.tail_half = 0.1;
    row.neck_at = 1.3;
    row.tail_at = 1.3;
    const id = try batch.add(row, .{ .home = pond + side });
    const d = batch.kernel.dinoRow(id);
    _ = try run(&batch, 12);
    try expect(d.z >= 18 and d.x > 26 and d.x < 28);
    try equal(m.regionOf(13, 9), park.animals.Ground.now().regionOf(d.x, d.z));
}

test "returning swimmers give each other room without sealing a narrow exit" {
    defer park.world.shutdown();
    const m = try habitat(side);
    for (5..12) |x| try expect(m.setCell(@intCast(8 * side + x), map.WATER, 0, 0, 0, false));
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    var row = at(8, 8);
    row.state = park.animals.DS.DS_RETURN_BANK;
    const id = try batch.add(row, .{ .home = 7 * side + 8 });
    var other = at(8, 8);
    other.z += 0.9;
    other.girth = 0.8;
    other.number += 1;
    other.state = park.animals.DS.DS_SWIM;
    _ = try batch.add(other, .{});
    var turn = ai.Turn{ .batch = &batch };
    var routine = ai.Routine.init(&turn, id, -1, 1);
    const home = m.regionOf(8, 7);
    const water = @import("../wildlife/wild_water.zig");
    try expect(try water.findExit(&routine, home));
    // The first open bank is south, beside the other swimmer. Prefer north.
    try equal(7 * side + 8, batch.plans[id].goal);
    // Close all other edges of this cell. A neighbor is never a fence.
    for ([_]usize{ 8, 9 }) |edge| try expect(m.setEdge(1, @intCast(8 * (side + 1) + edge), map.FENCE_HIGH));
    try expect(m.setEdge(0, 8 * side + 8, map.FENCE_HIGH));
    try expect(try water.findExit(&routine, m.regionOf(8, 7)));
    try equal(9 * side + 8, batch.plans[id].goal);
}

test "a swimmer pinned nose first above a long narrow bank finds a side exit and resumes mid-turn" {
    defer park.world.shutdown();
    const width = 32;
    const m = try habitat(width);
    // The north edge of Showcase Park's pool has only two cells of land
    // before the fence. There are more dead-end approaches than refusals.
    for (0..width) |x| try expect(m.setEdge(0, @intCast(4 * width + x), map.FENCE_HIGH));
    for (6..20) |z| for (6..25) |x| {
        try expect(m.setCell(@intCast(z * width + x), map.WATER, 0, 0, 0, false));
    };
    var checkpoint = std.Io.Writer.Allocating.init(testing.allocator);
    defer checkpoint.deinit();
    var expected = std.Io.Writer.Allocating.init(testing.allocator);
    defer expected.deinit();
    const start = 10;
    var ticks: usize = 0;
    {
        var batch = try Batch.empty(&.{});
        defer batch.deinit();
        var row = at(15, 7);
        row.z = 14.68;
        row.state = park.animals.DS.DS_RETURN_BANK;
        row.heading = std.math.pi;
        row.trunk_front = 2;
        row.trunk_back = 2;
        row.trunk_half = 0.75;
        row.neck_at = 1.5;
        row.head_front = 6.46;
        row.head_half = 0.35;
        row.tail_at = 1.5;
        row.tail_back = 6.8;
        row.tail_half = 0.32;
        const id = try batch.add(row, .{ .home = 5 * width + 15 });
        const d = batch.kernel.dinoRow(id);
        _ = try run(&batch, start);
        try expect(batch.plans[id].route.left() > 1);
        try batch.writeState(&checkpoint.writer);
        while (doing(d, .return_bank) and ticks < 220) : (ticks += 1) {
            const x = d.x;
            const z = d.z;
            _ = try run(&batch, 1);
            try expect(park.animals.hyp(d.x - x, d.z - z) <= row.walk / 15 + 1e-6);
            var parts: [3]map.Shape = undefined;
            try expect(m.bodyFits(d.x, d.z, d.heading, park.animals.Animals.bodyOf(d, &parts), map.BODY_ALL));
        }
        try expect(d.x < 12 or d.x >= 50);
        try equal(m.regionOf(15, 5), park.animals.Ground.now().regionOf(d.x, d.z));
        try expect(batch.plans[id].route.empty());
        try batch.writeState(&expected.writer);
    }
    park.world.get().tick = start;
    var resumed = try Batch.restore(checkpoint.written());
    defer resumed.deinit();
    _ = try run(&resumed, ticks);
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try resumed.writeState(&actual.writer);
    try testing.expectEqualSlices(u8, expected.written(), actual.written());
}

test "a fenced off swimmer waits and retries when its own bank reopens" {
    defer park.world.shutdown();
    const m = try exhibit();
    for ([_]usize{ pond, pond + side }) |edge| try expect(m.setEdge(0, @intCast(edge), map.FENCE_HIGH));
    const west = 8 * (side + 1) + 13;
    for ([_]usize{ west, west + 1 }) |edge| try expect(m.setEdge(1, @intCast(edge), map.FENCE_HIGH));
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    const row = at(13, 8);
    const id = try batch.add(row, .{ .home = pond - 1 });
    const d = batch.kernel.dinoRow(id);
    _ = try run(&batch, 66);
    try expect(d.x == row.x and d.z == row.z and d.speed == 0);
    try expect(batch.plans[id].timer > 0 and batch.plans[id].route.empty());
    try expect(m.setEdge(1, west, map.FENCE_NONE));
    _ = try run(&batch, 44);
    try expect(d.x < 26);
}

test "a full grown sauropod follows through on turns and avoids dead ends in a tight pen" {
    defer park.world.shutdown();
    const m = try habitat(28);
    for (3..14) |i| {
        for ([_]usize{ 3, 14 }) |edge| {
            try expect(m.setEdge(1, @intCast(i * 29 + edge), map.FENCE_HIGH));
            try expect(m.setEdge(0, @intCast(edge * 28 + i), map.FENCE_HIGH));
        }
    }
    try expect(m.setCell(7 + 7 * 28, map.WATER, 0, 0, 0, false));
    var batch = try Batch.empty(&.{});
    defer batch.deinit();
    var row = at(8, 8);
    row.heading = 0.5;
    row.thirst_rate = 0;
    row.growth = 1;
    const adult = dinos.Growth{ .girth = 2.2, .body = @import("content").rules.profiles[9].body };
    adult.resize(&row);
    park.world.get().seed = 877;
    const id = try batch.add(row, .{ .growth = adult });
    const d = batch.kernel.dinoRow(id);
    const plan = &batch.plans[id];
    var x = d.x;
    var z = d.z;
    var waiting: u32 = 0;
    var turned = false;
    var walks: u64 = 0;
    for (0..2000) |_| {
        const stats = try run(&batch, 1);
        walks += stats.routes;
        try equal(0, stats.blocked);
        var shapes: [3]map.Shape = undefined;
        try equal(0, m.bodyFence(d.x, d.z, d.heading, park.animals.Animals.bodyOf(d, &shapes), map.BODY_ALL));
        if (park.animals.hyp(d.x - x, d.z - z) > 2) {
            x = d.x;
            z = d.z;
            waiting = 0;
        } else if (!plan.route.empty()) {
            waiting += 1;
            try expect(waiting < 15 * @import("../../integration/clock.zig").HZ);
        }
        if (!turned and batch.kernel.footwork.items[id].active() and !plan.route.empty()) {
            var turn: ai.Turn = .{ .batch = &batch, .searches = 0 };
            var routine = ai.Routine.init(&turn, id, batch.kernel.dino_region.items[id], park.world.get().tick);
            const waypoint = plan.route.get(0);
            try expect(try routine.routeTo(plan.goal, ai.state(d)));
            try equal(waypoint, plan.route.get(0));
            turned = true;
        }
    }
    try expect(turned and walks >= 5);
}
