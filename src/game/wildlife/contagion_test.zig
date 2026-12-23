//! Spreading illness in a reserve, stepped through the whole simulation.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const contagion = @import("contagion.zig");
const stock = @import("stock_birth.zig");
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const Batch = @import("../dinosaurs/dinos.zig").DinoBatch;
const hz = @import("../../integration/clock.zig").HZ;

fn sick(d: *const an.Dino) bool {
    return @as(u32, @intFromFloat(d.dflags)) & an.DF.DF_SICK != 0;
}

fn rounds(p: *Scene, count: usize) void {
    for (0..count) |_| {
        p.s.time.tick += 1;
        contagion.advance(&p.s);
    }
}

test "illness passes to neighbors of one kind within reach and to nobody else" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    const first = try p.founder("edmontosaurus", 40, 50, false);
    const mate = try p.founder("edmontosaurus", 46, 50, true);
    // 18 m off, in a square of the index that the 15 m circle touches.
    const far = try p.founder("edmontosaurus", 49, 50, true);
    const other = try p.founder("triceratops", 40, 53, true);
    _ = try stock.grown(b, sp.GOAT, 41, 52);
    _ = try stock.grown(b, sp.GOAT, 43, 52);
    _ = try stock.grown(b, sp.PIG, 42, 54);
    try p.census();
    contagion.spread(b, .{ .dinosaur = first.index }, 1, 1);
    try expect(b.plans[mate.index].illness.left > 0 and sick(k.dinoRow(mate.index)));
    for ([_]usize{ first.index, far.index, other.index }) |i| try expect(b.plans[i].illness.left == 0 and !sick(k.dinoRow(i)));
    for (b.stock.illness[0..3]) |c| try equal(0, c.left);
    contagion.spread(b, .{ .stock = 0 }, 1, 1);
    try expect(b.stock.illness[1].left > 0 and b.stock.illness[2].left == 0);
    // It is over in two days, and the survivor can't catch it again.
    const caught = &b.plans[mate.index].illness;
    caught.dying = 0;
    rounds(&p, @intFromFloat(contagion.course * k.tune.Game_DAY_LENGTH * hz + 2));
    try expect(caught.left == 0 and caught.immune > contagion.immunity - 1);
    try expect(!sick(k.dinoRow(mate.index)) and k.dinoRow(mate.index).health > 0);
    contagion.spread(b, .{ .dinosaur = first.index }, 1, 1);
    try equal(0, caught.left);
}

test "illness kills a dinosaur and a goat over two days, the same after a save, and never the played animal" {
    var ends: [2]u64 = undefined;
    for (&ends, 0..) |*end, again| {
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder("edmontosaurus", 40, 50, false);
        _ = try stock.grown(&p.s.population.?.herd, sp.GOAT, 80, 52);
        try p.census();
        var b = &p.s.population.?.herd;
        b.plans[h.index].illness = .{ .left = 0.01, .dying = 1 };
        const d = b.kernel.dinoRow(h.index);
        d.dflags = an.DF.DF_SICK;
        b.stock.illness[0] = .{ .left = 0.01, .dying = 1 };
        for (0..30) |_| try p.s.step();
        try expect(b.kernel.dinoRow(h.index).health < 0.01 and !b.kernel.dinoRow(h.index).has(sp.DEAD));
        if (again == 1) {
            try p.reload();
            b = &p.s.population.?.herd;
        }
        const causes = &b.ecology.records.today.causes;
        const before = causes[4];
        while (!b.kernel.dinoRow(h.index).has(sp.DEAD) or !b.kernel.stockRow(0).has(an.SF.SF_DEAD)) {
            try p.s.step();
            try expect(p.s.time.tick < 1000);
        }
        end.* = p.s.time.tick;
        try equal(before + 2, causes[4]);
        try expect(!sick(b.kernel.dinoRow(h.index)));
    }
    try equal(ends[0], ends[1]);

    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 40, 50, false);
    try p.census();
    const b: *Batch = &p.s.population.?.herd;
    const d = b.kernel.dinoRow(h.index);
    b.plans[h.index].illness = .{ .left = 0.01, .dying = 1 };
    d.dflags = an.DF.DF_SICK | an.DF.DF_CONTROLLED;
    rounds(&p, 200);
    try expect(d.health > 0 and !sick(d) and b.plans[h.index].illness.immune > 0);
}
