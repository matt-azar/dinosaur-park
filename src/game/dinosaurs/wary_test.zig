//! Herbivores give a calm carnivore room, step by step, on a flat known
//! field.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const wary = @import("wary.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const birth = @import("../wildlife/stock_birth.zig");
const clock = @import("../../integration/clock.zig");

const Field = struct {
    p: Scene,
    prey: usize,
    foe: usize,

    fn init(prey: []const u8, foe: []const u8) !Field {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const a = (try p.founder(prey, 40, 40, true)).index;
        const f = (try p.founder(foe, 40, 60, true)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        b.kernel.env.wind = .{};
        b.kernel.env.dark = false;
        return .{ .p = p, .prey = a, .foe = f };
    }

    fn batch(self: *Field) *Batch {
        return &self.p.s.population.?.herd;
    }

    /// Puts the carnivore `gap` m ahead of a fed herbivore at rest, and lets
    /// that one decide once.
    fn meet(self: *Field, gap: f64, doing: ai.State) !ai.State {
        const b = self.batch();
        const d = b.kernel.dinoRow(self.prey);
        const f = b.kernel.dinoRow(self.foe);
        d.hunger = 0.2;
        d.thirst = 0.2;
        d.heading = 0;
        b.plans[self.prey].refused = @splat(-1);
        ai.pause(&b.plans[self.prey], d, .idle, 0);
        ai.pause(&b.plans[self.foe], f, doing, 60);
        f.x = d.x;
        f.z = d.z + gap;
        return self.look();
    }

    fn look(self: *Field) !ai.State {
        const b = self.batch();
        b.kernel.buildIndex();
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, self.prey, b.kernel.dino_region.items[self.prey], park.world.get().tick);
        _ = try herd.live(&r, clock.TICK, true);
        return ai.state(r.d);
    }

    /// How far from the carnivore its way leads.
    fn goal(self: *Field) f64 {
        const m = &park.world.get().map;
        const b = self.batch();
        const f = b.kernel.dinoRow(self.foe);
        const cell = b.plans[self.prey].goal;
        const at = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
        return an.hyp(at.x - f.x, at.z - f.z);
    }
};

test "wary: an Edmontosaurus lets a resting carnivore be far off, walks away nearer and runs close up" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    try equal(.idle, try w.meet(45, .idle));
    try equal(.wander, try w.meet(22, .idle));
    try expect(w.goal() > 30);
    // On its way there, it keeps going.
    const at = w.batch().plans[w.prey].goal;
    try equal(.wander, try w.look());
    try equal(at, w.batch().plans[w.prey].goal);
    // One it half notices on patrol does not stop it either.
    try equal(.wander, try w.meet(26, .patrol));
    try equal(.wander, try w.look());
    // A way that leads past the carnivore is no way out.
    const b = w.batch();
    _ = try w.meet(45, .idle);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, w.prey, b.kernel.dino_region.items[w.prey], park.world.get().tick);
    const past: i32 = 65 * 128 + 40;
    try expect(try r.routeTo(past, .to_food));
    b.kernel.dinoRow(w.foe).z = r.d.z + 20;
    try equal(.wander, try w.look());
    try expect(b.plans[w.prey].goal != past);
    try equal(.flee, try w.meet(6, .idle));
    // One asleep or at its meal is let nearer, and a parched animal takes
    // more of a risk.
    try equal(.idle, try w.meet(24, .doze));
    _ = try w.meet(45, .idle);
    const d = w.batch().kernel.dinoRow(w.prey);
    d.thirst = 0.7;
    w.batch().kernel.dinoRow(w.foe).z = d.z + 20;
    try equal(.idle, try w.look());
}

test "wary: a Triceratops gives way later and at a walk, and nobody minds a raptor it could trample" {
    {
        var w = try Field.init("triceratops", "tyrannosaurus");
        defer w.p.deinit();
        try equal(.idle, try w.meet(25, .idle));
        try equal(.wander, try w.meet(15, .idle));
        try equal(.wander, try w.meet(6, .idle));
        // One that passes on patrol is given way to as well.
        try equal(.wander, try w.meet(12, .patrol));
        for (0..3) |_| try equal(.wander, try w.look());
    }
    var w = try Field.init("triceratops", "deinonychus");
    defer w.p.deinit();
    try equal(.idle, try w.meet(15, .idle));
}

test "wary: a small carnivore keeps out of reach of a giant and never walks past under its feet" {
    for ([_][]const u8{ "deinonychus", "quetzalcoatlus" }) |kind| {
        var w = try Field.init(kind, "brachiosaurus");
        defer w.p.deinit();
        const b = w.batch();
        const reach = herd.confrontRange(b, w.foe, w.prey);
        try equal(.idle, try w.meet(reach + 6, .idle));
        // It walks off before it would be charged, and does not run.
        try equal(.wander, try w.meet(reach + 2, .idle));
        try expect(w.goal() > reach + 4);
        // A way that leads under the giant is no way on.
        _ = try w.meet(reach + 6, .idle);
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, w.prey, b.kernel.dino_region.items[w.prey], park.world.get().tick);
        const past: i32 = 65 * 128 + 40;
        try expect(try r.routeTo(past, .patrol));
        b.kernel.dinoRow(w.foe).z = r.d.z + reach + 3;
        _ = try w.look();
        try expect(b.plans[w.prey].goal != past);
        // It minds none that sleeps, and little while it is parched.
        try equal(.idle, try w.meet(reach + 2, .sleep));
        _ = try w.meet(45, .idle);
        const d = b.kernel.dinoRow(w.prey);
        d.thirst = 0.95;
        b.kernel.dinoRow(w.foe).z = d.z + reach + 2;
        try equal(.idle, try w.look());
    }
    // A hunter close up is run from, whatever giants stand nearer or round it.
    {
        var w = try Field.init("deinonychus", "tyrannosaurus");
        defer w.p.deinit();
        const b = w.batch();
        var herd_of: [18]usize = undefined;
        for (&herd_of, 0..) |*g, i| g.* = (try w.p.founder("triceratops", @intCast(20 + 6 * (i % 9)), @intCast(80 + 6 * (i / 9)), true)).index;
        try w.p.census();
        const d = b.kernel.dinoRow(w.prey);
        for (herd_of, 0..) |g, i| {
            const a = std.math.tau * @as(f64, @floatFromInt(i)) / 18.0;
            const trike = b.kernel.dinoRow(g);
            trike.x = d.x + 16 * @sin(a);
            trike.z = d.z + 16 * @cos(a);
        }
        try equal(.flee, try w.meet(6, .idle));
        b.kernel.dinoRow(herd_of[0]).x = d.x - 3;
        b.kernel.dinoRow(herd_of[0]).z = d.z;
        try equal(.flee, try w.meet(6, .idle));
    }
    // A big one has nothing to fear from it.
    var w = try Field.init("tyrannosaurus", "brachiosaurus");
    defer w.p.deinit();
    try equal(.idle, try w.meet(9, .idle));
}

test "wary: a small carnivore that saw a charge begin beside it gets clear before the blow" {
    var w = try Field.init("deinonychus", "brachiosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const giant = b.kernel.dinoRow(w.foe);
    for ([_]bool{ true, false }) |sees| {
        _ = try w.meet(45, .idle);
        const d = b.kernel.dinoRow(w.prey);
        d.heading = if (sees) 0 else std.math.pi;
        giant.x = d.x;
        giant.z = d.z + 4;
        giant.heading = std.math.pi;
        ai.pause(&b.plans[w.foe], giant, .defend, 14);
        giant.skip = @floatFromInt(w.prey);
        b.plans[w.foe].wild.manual = .{};
        b.kernel.buildIndex();
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, w.foe, b.kernel.dino_region.items[w.foe], park.world.get().tick);
        _ = try herd.live(&r, clock.TICK, false);
        try equal(.flee, ai.state(d));
        // One taken from behind may still be hit.
        try equal(!sees, b.plans[w.foe].wild.manual.action == .strike);
    }
}

test "wary: a played carnivore is given way to as it walks up, fled from at a run, and hides by standing still" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const f = b.kernel.dinoRow(w.foe);
    f.dflags = an.DF.DF_CONTROLLED;
    f.speed = f.walk;
    try equal(.wander, try w.meet(22, .idle));
    f.speed = f.run;
    try equal(.flee, try w.meet(28, .idle));
    // Behind it, standing still. An AI one at the same place is noticed.
    f.speed = 0;
    try equal(.idle, try w.meet(-12, .idle));
    f.dflags = 0;
    try equal(.wander, try w.meet(-12, .idle));
}

test "wary: a Spinosaurus waiting at the water is not given away" {
    var w = try Field.init("edmontosaurus", "spinosaurus");
    defer w.p.deinit();
    try equal(.idle, try w.meet(16, .watch));
    try equal(.wander, try w.meet(16, .idle));
}

test "wary: a herbivore on its way to grass takes what it takes at a meal" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    const b = w.batch();
    _ = try w.meet(45, .idle);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, w.prey, b.kernel.dino_region.items[w.prey], park.world.get().tick);
    try expect(try r.routeTo(41 * 128 + 42, .to_food));
    b.kernel.dinoRow(w.foe).z = r.d.z + 24;
    try equal(.to_food, try w.look());
    // The same gap is too near for one with nothing to do.
    try equal(.wander, try w.meet(24, .idle));
}

test "wary: a way out never leads up to a second carnivore" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    const other = (try w.p.founder("tyrannosaurus", 40, 20, true)).index;
    try w.p.census();
    const b = w.batch();
    b.kernel.env.wind = .{};
    b.kernel.env.dark = false;
    const d = b.kernel.dinoRow(w.prey);
    const o = b.kernel.dinoRow(other);
    ai.pause(&b.plans[other], o, .idle, 60);
    var left: usize = 0;
    for (0..20) |_| {
        o.x = d.x;
        o.z = d.z - 13;
        if (try w.meet(12, .idle) != .wander) continue;
        left += 1;
        const m = &park.world.get().map;
        const cell = b.plans[w.prey].goal;
        const at = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
        try expect(an.hyp(at.x - o.x, at.z - o.z) >= 13);
        try expect(w.goal() > 12);
    }
    try expect(left > 0);
}

test "wary: a mother stays at her clutch as a carnivore comes near" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    w.prey = (try w.p.founder("edmontosaurus", 44, 40, false)).index;
    try w.p.census();
    const b = w.batch();
    b.kernel.env.wind = .{};
    b.kernel.env.dark = false;
    const d = b.kernel.dinoRow(w.prey);
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    try equal(.flee, try w.meet(7, .idle));
    try b.ecology.nests.append(park.storage.host.allocator, .{
        .id = b.ecology.next_nest,
        .cell = @intCast(m.index(c.x, c.z - 9)),
        .species = b.plans[w.prey].wild.species,
        .count = 2,
        .days = 0,
        .band = 1,
        .mother = @intFromFloat(d.number),
        .sire = 0,
        .genes = @splat(.{}),
    });
    const now = try w.meet(7, .idle);
    try expect(now != .flee and now != .wander);
}

test "wary: animals sharing an exhibit with a fed carnivore keep off without panic, and still drink" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    const s = &w.p.s;
    s.progress.mode = .park;
    const b = w.batch();
    b.kernel.env.reserve = false;
    try expect(try w.meet(30, .idle) == .idle);
    try expect(try w.meet(5, .idle) == .wander);
    Scene.fence(32, 48);
    var fled: usize = 0;
    var close: usize = 0;
    var drank = false;
    const d = b.kernel.dinoRow(w.prey);
    const f = b.kernel.dinoRow(w.foe);
    f.z = d.z + 10;
    _ = park.world.get().map.setCell(34 * 128 + 34, park.map.WATER, 0, 0, 0, false);
    d.thirst = 0.6;
    var ticks: usize = 0;
    // Its remains frighten nobody and move out of nobody's way.
    while (ticks < 720 * clock.HZ and !d.has(sp.DEAD)) : (ticks += 1) {
        f.hunger = 0.1;
        try s.step();
        if (ai.state(d) == .flee) fled += 1;
        if (ai.state(d) == .drink) drank = true;
        // The only water is one cell, so they may meet when either comes to
        // drink there. A drink takes long enough that they often do, and the
        // walk away from each other afterward counts below.
        const drinking = for ([_]ai.State{ ai.state(d), ai.state(f) }) |now| {
            switch (now) {
                .to_water, .to_swim, .wade, .drink => break true,
                else => {},
            }
        } else false;
        if (!drinking and an.hyp(d.x - f.x, d.z - f.z) < 6) close += 1;
    }
    try equal(0, fled);
    try expect(drank and close * 10 < ticks);
}

test "wary: a cornered animal sleeps on beside a carnivore it cannot get away from" {
    var w = try Field.init("edmontosaurus", "tyrannosaurus");
    defer w.p.deinit();
    const b = w.batch();
    b.kernel.env.reserve = false;
    _ = try w.meet(10, .idle);
    const d = b.kernel.dinoRow(w.prey);
    // Cells of a pen too small to give room.
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    Scene.fence(@intCast(c.x - 2), @intCast(c.x + 5));
    const f = b.kernel.dinoRow(w.foe);
    f.x = d.x + 5;
    f.z = d.z + 5;
    try w.p.census();
    b.kernel.env.reserve = false;
    ai.pause(&b.plans[w.prey], d, .doze, 60);
    for (0..10) |_| try equal(.doze, try w.look());
}

test "wary: a goat walks off from a carnivore that comes near and runs from one the player charges with" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    _ = try birth.grown(b, sp.GOAT, 40, 40);
    const a = k.stockRow(k.stock.used - 1);
    a.hunger = 0.3;
    a.thirst = 0.1;
    const foe = (try p.founder("allosaurus", 40, 60, true)).index;
    try p.census();
    k.env.wind = .{};
    const f = k.dinoRow(foe);
    f.speed = 0;
    for ([_]bool{ false, true }) |charged| {
        a.x, a.z = .{ 81, 81 };
        a.heading = 0;
        f.x = a.x;
        f.z = a.z + @as(f64, if (charged) 14 else 10);
        if (charged) {
            f.dflags = an.DF.DF_CONTROLLED;
            f.speed = f.run;
        }
        var fled = false;
        for (0..6 * clock.HZ) |_| {
            p.s.time.tick += 1;
            park.world.get().tick = p.s.time.tick;
            k.buildIndex();
            try @import("hunting.zig").move(b, p.s.time.tick, clock.TICK);
            fled = fled or a.state == an.ST.ST_FLEE;
        }
        try equal(charged, fled);
        try expect(an.hyp(a.x - f.x, a.z - f.z) > 13);
    }
}

test "wary: a cornered goat grazes on, and one at the water drinks its fill" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const k = b.kernel;
    _ = try birth.grown(b, sp.GOAT, 40, 40);
    const a = k.stockRow(k.stock.used - 1);
    const foe = (try p.founder("allosaurus", 40, 60, true)).index;
    Scene.fence(39, 42);
    try p.census();
    k.env.wind = .{};
    k.env.reserve = false;
    const f = k.dinoRow(foe);
    f.speed = 0;
    const daily = @import("../wildlife/stock_day.zig");
    var herd_of = @import("hunting.zig").Herd{ .batch = b };
    a.state = an.ST.ST_DRINK;
    try expect(!try daily.giveWay(&herd_of, k.stock.used - 1, a, a.x + 3, a.z));
    a.state = an.ST.ST_GRAZE;
    a.hunger = 0.5;
    a.thirst = 0.1;
    var watched: usize = 0;
    for (0..10 * clock.HZ) |_| {
        a.x, a.z = .{ 79, 79 };
        f.x, f.z = .{ 82.5, 82.5 };
        p.s.time.tick += 1;
        park.world.get().tick = p.s.time.tick;
        k.buildIndex();
        try @import("hunting.zig").move(b, p.s.time.tick, clock.TICK);
        if (a.state == an.ST.ST_WATCH) watched += 1;
    }
    try expect(watched * 2 < 10 * clock.HZ);
}
