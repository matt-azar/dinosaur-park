//! What hunters learn about their prey (`lessons.zig`).
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const lessons = @import("lessons.zig");
const select = @import("hunting_select.zig");
const hunting = @import("hunting.zig");
const damage = @import("dino_damage.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;

fn wait(seconds: u64) void {
    park.world.get().tick += seconds * clock.HZ;
}

/// Both on the same hunt.
fn after(b: *Batch, hunters: []const usize, prey: usize) void {
    for (hunters) |i| {
        const d = b.kernel.dinoRow(i);
        d.state = an.DS.DS_HUNT;
        d.skip = @floatFromInt(prey);
    }
}

test "lessons: a gored hunter leaves that kind alone until it is starving or days have passed, and its packmates mind it less" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const rex = (try p.founder("tyrannosaurus", 40, 40, true)).index;
    const mate = (try p.founder("tyrannosaurus", 43, 40, false)).index;
    const far = (try p.founder("tyrannosaurus", 90, 90, false)).index;
    const horned = (try p.founder("triceratops", 48, 40, true)).index;
    try p.census();
    const k = b.kernel;
    const d = k.dinoRow(rex);
    d.hunger = 0.6;
    const region = k.dino_region.items[rex];
    try equal(horned, select.pick(b, d, &b.plans[rex], region).?.row);
    after(b, &.{ rex, mate, far }, horned);
    _ = damage.hurt(b, rex, 0.24 * damage.health(b, rex), horned);
    const kind = b.plans[horned].wild.species;
    try t.expectApproxEqAbs(0.6, lessons.wariness(b, d, kind), 1e-9);
    try t.expectApproxEqAbs(0.3, lessons.wariness(b, k.dinoRow(mate), kind), 1e-9);
    try equal(0, lessons.wariness(b, k.dinoRow(far), kind));
    d.health = 1;
    try equal(null, select.pick(b, d, &b.plans[rex], region));
    // Hunger wins.
    d.hunger = 0.96;
    try equal(horned, select.pick(b, d, &b.plans[rex], region).?.row);
    // So does time.
    d.hunger = 0.6;
    wait(2 * 720);
    try t.expectApproxEqAbs(0.3, lessons.wariness(b, d, kind), 1e-9);
    try equal(horned, select.pick(b, d, &b.plans[rex], region).?.row);
    // A kill gives both heart.
    lessons.won(b, d, kind);
    try t.expectApproxEqAbs(0.15, lessons.wariness(b, d, kind), 1e-9);
    try t.expectApproxEqAbs(0.075, lessons.wariness(b, k.dinoRow(mate), kind), 1e-9);
}

test "lessons: herbivores and rivals of one kind teach none, a pack that loses one learns, and chases in vain add up" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const a = (try p.founder("allosaurus", 40, 40, true)).index;
    const rival = (try p.founder("allosaurus", 43, 40, true)).index;
    const prey = (try p.founder("edmontosaurus", 48, 40, true)).index;
    try p.census();
    _ = damage.hurt(b, a, 5, rival);
    _ = damage.hurt(b, prey, 5, a);
    try equal(0, b.ecology.lessons.items.len);
    const kind = b.plans[prey].wild.species;
    for (0..5) |_| lessons.failed(b, b.kernel.dinoRow(a), kind);
    const wary = lessons.wariness(b, b.kernel.dinoRow(a), kind);
    try expect(wary > 0.4 and wary < 0.5);
    after(b, &.{ a, rival }, prey);
    try expect(damage.hurt(b, a, 1e6, prey));
    try equal(0.5, lessons.wariness(b, b.kernel.dinoRow(rival), kind));
}

test "lessons: a hatchling starts with half of its mother's, and those of the dead and faded ones go" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const she = (try p.founder("allosaurus", 40, 40, false)).index;
    const young = (try p.founder("allosaurus", 43, 40, false)).index;
    const prey = (try p.founder("triceratops", 48, 40, true)).index;
    try p.census();
    const kind = b.plans[prey].wild.species;
    lessons.hurt(b, she, kind, 0.4);
    lessons.hurt(b, she, lessons.goat, 0.02);
    const d = b.kernel.dinoRow(young);
    lessons.inherit(b, @intFromFloat(d.number), @intFromFloat(b.kernel.dinoRow(she).number));
    try equal(0.5, lessons.wariness(b, d, kind));
    try equal(0, lessons.wariness(b, d, lessons.goat));
    b.kernel.dinoRow(she).flags += sp.DEAD;
    park.world.get().tick += 60 * clock.HZ - park.world.get().tick % (60 * clock.HZ);
    try lessons.tidy(b);
    try equal(1, b.ecology.lessons.items.len);
    wait(5 * 1440);
    try lessons.tidy(b);
    try equal(0, b.ecology.lessons.items.len);
}

test "lessons: a save keeps them, and a damaged one is refused" {
    var p = try Scene.init(true);
    var open = true;
    defer if (open) p.deinit();
    const b = &p.s.population.?.herd;
    const one = (try p.founder("allosaurus", 40, 60, true)).index;
    const two = (try p.founder("allosaurus", 44, 60, false)).index;
    try p.census();
    lessons.hurt(b, two, 3, 0.1);
    lessons.hurt(b, one, lessons.pig, 0.1);
    lessons.hurt(b, one, 2, 0.2);
    const before = try t.allocator.dupe(lessons.Lesson, b.ecology.lessons.items);
    defer t.allocator.free(before);
    try equal(3, before.len);
    var bytes: [4]std.Io.Writer.Allocating = undefined;
    for (&bytes) |*out| out.* = .init(t.allocator);
    defer for (&bytes) |*out| out.deinit();
    const all = b.ecology.lessons.items;
    try b.writeState(&bytes[0].writer);
    std.mem.swap(lessons.Lesson, &all[0], &all[1]);
    try b.writeState(&bytes[1].writer);
    std.mem.swap(lessons.Lesson, &all[0], &all[1]);
    all[2].wary = 1.5;
    try b.writeState(&bytes[2].writer);
    all[2] = all[1];
    try b.writeState(&bytes[3].writer);
    all[2] = before[2];
    try p.reload();
    try t.expectEqualDeep(before, p.s.population.?.herd.ecology.lessons.items);
    // Cut short, out of order, more than there is to learn, and twice the same.
    p.deinit();
    open = false;
    defer park.world.shutdown();
    _ = try @import("behavior_test.zig").habitat(128);
    const good = bytes[0].written();
    for ([_][]const u8{ good[0 .. good.len - 1], bytes[1].written(), bytes[2].written(), bytes[3].written() }) |bad|
        try t.expectError(error.InvalidLesson, Batch.restore(bad));
}

test "lessons: a pack learns from the pig that kills one of them" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const one = (try p.founder("deinonychus", 40, 40, true)).index;
    const mate = (try p.founder("deinonychus", 43, 40, false)).index;
    try p.census();
    after(b, &.{ one, mate }, one);
    b.kernel.dinoRow(one).health = 1e-6;
    var pig = an.defaultStock();
    pig.kind = sp.PIG;
    pig.growth = 1;
    var herd = hunting.Herd{ .batch = b };
    try @import("../wildlife/stock_routine.zig").gore(&herd, &pig, one, 1);
    try expect(b.kernel.dinoRow(one).has(sp.DEAD));
    try equal(0.5, lessons.wariness(b, b.kernel.dinoRow(mate), lessons.pig));
}
