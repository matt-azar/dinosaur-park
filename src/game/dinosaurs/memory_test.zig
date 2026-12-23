//! What a band remembers of places (`memory.zig`): who learns of an attack,
//! how it fades, what goes along when bands part or join, and saves.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const memory = @import("memory.zig");
const damage = @import("dino_damage.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;

fn wait(seconds: u64) void {
    park.world.get().tick += seconds * clock.HZ;
}

fn attacks(b: *const Batch, who: ?memory.Who) usize {
    var n: usize = 0;
    for (memory.of(b, who)) |p| n += @intFromBool(p.kind == .attack);
    return n;
}

test "memory: a bite teaches the whole band the place, the bites of one attack count once, and it fades over days" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const a = (try p.founder("edmontosaurus", 40, 40, true)).index;
    const calf = (try p.founder("edmontosaurus", 43, 40, false)).index;
    const other = (try p.founder("thescelosaurus", 40, 44, false)).index;
    const rex = (try p.founder("tyrannosaurus", 40, 46, true)).index;
    try p.census();
    b.kernel.dinoRow(calf).growth = 0.3;
    try equal(memory.dinosaur(b, a), memory.dinosaur(b, calf));
    for (0..5) |_| _ = damage.hurt(b, a, 0.01 * damage.health(b, a), rex);
    const seen = memory.of(b, memory.dinosaur(b, calf));
    try equal(1, seen.len);
    try equal(memory.Kind.attack, seen[0].kind);
    try equal(memory.bitten, seen[0].strength);
    try equal(0, memory.of(b, memory.dinosaur(b, other)).len);
    // A second attack there makes it worse.
    wait(120);
    _ = damage.hurt(b, a, 0.01 * damage.health(b, a), rex);
    const worse = seen[0].now(park.world.get().tick);
    try expect(seen.len == 1 and worse > 0.6 and worse < 0.65);
    // Half is left after a day, and nothing after a few.
    wait(720);
    try t.expectApproxEqAbs(worse / 2, seen[0].now(park.world.get().tick), 1e-9);
    // A kick from its own prey teaches a hunter nothing about the place.
    _ = damage.hurt(b, rex, 1, a);
    try equal(0, memory.of(b, memory.dinosaur(b, rex)).len);
    wait(2160);
    park.world.get().tick -= park.world.get().tick % (60 * clock.HZ);
    try memory.tidy(b);
    try equal(0, b.ecology.places.items.len);
}

test "memory: a herd learns of a kill only if one of them was near, and the hunter remembers where it ate" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const a = (try p.founder("edmontosaurus", 40, 40, true)).index;
    const mate = (try p.founder("edmontosaurus", 43, 40, false)).index;
    const alone = (try p.founder("edmontosaurus", 40, 44, false)).index;
    const rex = (try p.founder("tyrannosaurus", 40, 46, true)).index;
    try p.census();
    const herd = memory.dinosaur(b, mate);
    // Far off, nobody saw what became of it.
    b.kernel.dinoRow(alone).x += 90;
    b.kernel.buildIndex();
    try expect(damage.hurt(b, alone, 1e6, rex));
    try equal(0, memory.of(b, herd).len);
    try equal(memory.Kind.prey, memory.of(b, memory.dinosaur(b, rex))[0].kind);
    try expect(damage.hurt(b, a, 1e6, rex));
    try equal(1, attacks(b, herd));
    try equal(memory.killed, memory.of(b, herd)[0].strength);
}

test "memory: bands that part each keep it and one that joins brings its own, for dinosaurs and goats" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const one = memory.Who{ .species = 0, .band = 7 };
    const two = memory.Who{ .species = 0, .band = 3 };
    memory.note(b, one, .attack, 50, 50, 0.8);
    memory.note(b, one, .water, 90, 50, 0.5);
    memory.note(b, two, .attack, 120, 120, 0.8);
    memory.note(b, .{ .species = memory.goat, .band = 7 }, .attack, 20, 20, 0.4);
    memory.share(b, one, two);
    try equal(2, attacks(b, two));
    try equal(3, memory.of(b, two).len);
    try equal(2, memory.of(b, one).len);
    // Every member that moves over shares again, which changes nothing.
    memory.share(b, one, two);
    try equal(3, memory.of(b, two).len);
    // Sorted, so a save and a lookup agree.
    const all = b.ecology.places.items;
    for (all[1..], all[0 .. all.len - 1]) |q, last| try expect(q.species > last.species or q.band >= last.band);
    // It keeps the strongest few.
    for (0..20) |i| {
        wait(31);
        memory.note(b, one, .attack, 60 + 9 * @as(f64, @floatFromInt(i)), if (i % 2 == 0) 200 else 100, 0.3 + 0.02 * @as(f64, @floatFromInt(i)));
    }
    try expect(attacks(b, one) <= 8);
    try expect(for (memory.of(b, one)) |q| {
        if (q.kind == .attack and q.x == 50) break true;
    } else false);
    // Not even one attack the two remember a little apart.
    memory.note(b, .{ .species = 0, .band = 20 }, .attack, 135, 120, 0.4);
    for (0..4) |_| {
        memory.share(b, .{ .species = 0, .band = 20 }, two);
        wait(60);
    }
    try expect(for (memory.of(b, two)) |*q| {
        if (q.x == 120 and q.now(park.world.get().tick) < 0.8) break true;
    } else false);
}

test "memory: a quiet drink makes an old scare count for less, and not at once after the attack" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const who = memory.Who{ .species = 0, .band = 7 };
    memory.note(b, who, .attack, 50, 50, 0.8);
    memory.drankAt(b, who, 52, 50);
    try equal(0.8, memory.of(b, who)[0].strength);
    wait(60);
    const before = memory.of(b, who)[0].now(park.world.get().tick);
    // Two of the herd drink side by side: one visit.
    memory.drankAt(b, who, 52, 50);
    memory.drankAt(b, who, 53, 50);
    try t.expectApproxEqAbs(0.7 * before, memory.of(b, who)[0].now(park.world.get().tick), 1e-9);
}

test "memory: a save keeps it, and a damaged one is refused" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try p.founder("allosaurus", 40, 60, true);
    try p.census();
    {
        memory.note(b, memory.dinosaur(b, 0), .prey, 50, 60, 0.6);
        memory.note(b, .{ .species = memory.pig, .band = 2 }, .water, 30, 40, 0.5);
        wait(40);
        memory.note(b, memory.dinosaur(b, 0), .attack, 70.25, 60, 0.4);
    }
    const before = try t.allocator.dupe(memory.Place, b.ecology.places.items);
    defer t.allocator.free(before);
    try equal(3, before.len);
    try p.reload();
    try t.expectEqualDeep(before, p.s.population.?.herd.ecology.places.items);
}

test "memory: a bite right after a drink is a new attack, and a place from the future is dropped" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const who = memory.Who{ .species = 0, .band = 7 };
    memory.note(b, who, .attack, 50, 50, 0.4);
    wait(60);
    memory.drankAt(b, who, 50, 50);
    wait(5);
    memory.note(b, who, .attack, 50, 50, 0.2);
    const now = park.world.get().tick;
    try expect(memory.of(b, who)[0].kind == .attack and memory.of(b, who)[0].now(now) > 0.4);
    const id = (try p.founder("edmontosaurus", 40, 40, true)).index;
    try p.census();
    const own = memory.dinosaur(b, id);
    memory.note(b, own, .attack, 50, 50, 0.4);
    memory.note(b, own, .water, 90, 50, 0.4);
    memory.of(b, own)[0].tick += 100000;
    park.world.get().tick += 60 * clock.HZ - park.world.get().tick % (60 * clock.HZ);
    try memory.tidy(b);
    try equal(1, memory.of(b, own).len);
}

test "memory: a damaged save is refused" {
    defer park.world.shutdown();
    _ = try @import("behavior_test.zig").habitat(41);
    var bytes: [3]std.Io.Writer.Allocating = undefined;
    for (&bytes) |*out| out.* = .init(t.allocator);
    defer for (&bytes) |*out| out.deinit();
    {
        var b = try Batch.empty(&.{});
        defer b.deinit();
        memory.note(&b, .{ .species = 2, .band = 1 }, .attack, 30, 30, 0.4);
        memory.note(&b, .{ .species = 3, .band = 1 }, .water, 40, 30, 0.5);
        try b.writeState(&bytes[0].writer);
        const places = b.ecology.places.items;
        std.mem.swap(memory.Place, &places[0], &places[1]);
        try b.writeState(&bytes[1].writer);
        std.mem.swap(memory.Place, &places[0], &places[1]);
        places[1].strength = 1.5;
        try b.writeState(&bytes[2].writer);
    }
    const good = bytes[0].written();
    var b = try Batch.restore(good);
    try equal(2, b.ecology.places.items.len);
    b.deinit();
    // Cut short, out of order, and stronger than any memory is.
    for ([_][]const u8{ good[0 .. good.len - 1], bytes[1].written(), bytes[2].written() }) |bad|
        try t.expectError(error.InvalidPlace, Batch.restore(bad));
}
