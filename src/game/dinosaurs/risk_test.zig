//! Need against danger (`risk.zig`), on a flat field with two ponds: which
//! water an animal goes to, and whether a hunter keeps it from drinking.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const ai = @import("behavior.zig");
const herd = @import("herd.zig");
const memory = @import("memory.zig");
const needs = @import("needs.zig");
const risk = @import("risk.zig");
const rest = @import("rest.zig");
const territory = @import("territory.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const birth = @import("../wildlife/stock_birth.zig");
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const sp = park.spatial;
const side = 128;

/// An animal at (80, 80) m, a pond 20 m to its east and one 50 m to its west.
const Ponds = struct {
    p: Scene,
    i: usize,
    foe: usize,

    const near_x = 101.0;

    fn init(kind: []const u8) !Ponds {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const m = &park.world.get().map;
        for (38..43) |z| for ([_]usize{ 10, 11, 12, 13, 50, 51, 52, 53 }) |x| {
            _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
        };
        const i = (try p.founder(kind, 40, 40, true)).index;
        const foe = (try p.founder("tyrannosaurus", 100, 100, true)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        b.kernel.env.wind = .{};
        b.kernel.env.dark = false;
        const d = b.kernel.dinoRow(i);
        d.hunger = 0.1;
        return .{ .p = p, .i = i, .foe = foe };
    }

    fn batch(self: *Ponds) *Batch {
        return &self.p.s.population.?.herd;
    }

    fn actor(self: *Ponds, turn: *ai.Turn) ai.Routine {
        const b = self.batch();
        b.kernel.buildIndex();
        turn.* = .{ .batch = b };
        const d = b.kernel.dinoRow(self.i);
        return ai.Routine.init(turn, self.i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
    }

    /// Which water it sets out for at this thirst.
    fn goes(self: *Ponds, thirst: f64) !enum { nowhere, near, far } {
        const b = self.batch();
        var turn: ai.Turn = undefined;
        var r = self.actor(&turn);
        r.d.thirst = thirst;
        r.plan.refused = @splat(-1);
        ai.pause(r.plan, r.d, .idle, 0);
        const reach = if (risk.late(b, self.i)) std.math.inf(f64) else needs.detour(needs.thirst(b, r.d, r.plan));
        if (!try r.goDrink(-1, reach)) return .nowhere;
        return if (r.center(r.plan.goal).x > r.d.x) .near else .far;
    }

    /// One look round with the Tyrannosaurus `gap` m to its south.
    fn meet(self: *Ponds, gap: f64, doing: ai.State, state: ai.State) !ai.State {
        const b = self.batch();
        const d = b.kernel.dinoRow(self.i);
        const f = b.kernel.dinoRow(self.foe);
        ai.pause(&b.plans[self.foe], f, doing, 60);
        f.x = d.x;
        f.z = d.z + gap;
        d.heading = 0;
        if (doing == .hunt) f.skip = @floatFromInt(self.i);
        var turn: ai.Turn = undefined;
        var r = self.actor(&turn);
        r.plan.refused = @splat(-1);
        ai.pause(r.plan, d, state, 30);
        _ = try herd.live(&r, clock.TICK, true);
        return ai.state(d);
    }
};

test "risk: a slightly thirsty herd walks to a safer lake, and a desperate one drinks where it was attacked" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    try equal(.near, try w.goes(0.5));
    const who = memory.dinosaur(b, w.i);
    memory.note(b, who, .attack, Ponds.near_x, 81, memory.killed);
    // Barely thirsty, neither is worth it: before the attack it was.
    try equal(.nowhere, try w.goes(0.28));
    try equal(.far, try w.goes(0.5));
    try equal(.far, try w.goes(0.6));
    try equal(.near, try w.goes(0.9));
    // Its calf knows the place as well as it does.
    b.kernel.dinoRow(w.i).growth = 0.3;
    try equal(.far, try w.goes(0.5));
    // With no other water it goes there well before it is parched.
    b.kernel.dinoRow(w.i).growth = 1;
    const m = &park.world.get().map;
    for (38..43) |z| for (10..14) |x| {
        _ = m.setCell(@intCast(z * side + x), 0, 0, 0, 0, false);
    };
    try equal(.nowhere, try w.goes(0.35));
    try equal(.near, try w.goes(0.7));
    // The memory fades, and it comes back.
    park.world.get().tick += 4 * 720 * clock.HZ;
    try equal(.near, try w.goes(0.35));
}

test "risk: a carnivore in sight at the near pond sends it to the other one, unless it is desperate" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const f = b.kernel.dinoRow(w.foe);
    f.x = 104;
    f.z = 88;
    b.kernel.dinoRow(w.i).heading = std.math.pi / 2.0;
    ai.pause(&b.plans[w.foe], f, .idle, 60);
    try equal(.far, try w.goes(0.5));
    try equal(.near, try w.goes(0.9));
}

test "risk: a parched animal drinks on beside a hunter, runs only from one coming at it, and stays in its last moments" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.i);
    d.thirst = 0.3;
    try equal(.flee, try w.meet(14, .patrol, .drink));
    for ([_]ai.State{ .drink, .to_water }) |doing| {
        d.thirst = 0.92;
        try equal(doing, try w.meet(14, .patrol, doing));
        try equal(doing, try w.meet(9, .idle, doing));
        // Another one's hunt is not its business either.
        try equal(doing, try w.meet(30, .hunt, doing));
        try equal(.flee, try w.meet(14, .hunt, doing));
        d.thirst = 1;
        d.health = 0.3;
        try equal(doing, try w.meet(14, .hunt, doing));
        d.health = 1;
    }
    // Having run, it goes straight back to the water.
    d.thirst = 0.92;
    try equal(.near, try w.goes(0.92));
    // Hunger does not make it careless while there is nothing to eat there.
    d.thirst = 0.2;
    d.hunger = 1;
    try equal(.flee, try w.meet(9, .patrol, .idle));
}

test "risk: badly thirsty, it leaves its herd, and sleep waits until it has drunk" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const mate = (try w.p.founder("edmontosaurus", 44, 40, false)).index;
    const s = &w.p.s;
    try w.p.census();
    const d = b.kernel.dinoRow(w.i);
    const f = b.kernel.dinoRow(mate);
    f.thirst = 0;
    d.thirst = 0.7;
    // On its way back to the others.
    ai.pause(&b.plans[w.i], d, .follow, 15);
    var ticks: usize = 0;
    while (ai.state(d) != .to_water and ticks < 5 * clock.HZ) : (ticks += 1) try s.step();
    try equal(.to_water, ai.state(d));
    // Spent, it sleeps where it stands, but not when it would die of it.
    const plan = &b.plans[w.i];
    for ([_]f64{ 0.5, 0.92 }) |thirst| {
        var turn: ai.Turn = undefined;
        var r = w.actor(&turn);
        d.thirst = thirst;
        plan.fatigue = 1;
        try equal(thirst < risk.parched, rest.collapse(&r));
        ai.pause(plan, d, .doze, 60);
        try equal(thirst < risk.parched, try rest.first(&r));
        ai.pause(plan, d, .to_water, 0);
    }
    plan.fatigue = 1;
    d.thirst = 0.92;
    ticks = 0;
    while (d.thirst > 0.5 and ticks < 90 * clock.HZ) : (ticks += 1) try s.step();
    try expect(d.thirst <= 0.5 and !d.has(sp.DEAD));
}

test "risk: it sets out in time for water it knows to be far off" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.i);
    d.thirst = 0.5;
    try expect(!risk.late(b, w.i));
    memory.note(b, memory.dinosaur(b, w.i), .water, 240, 80, memory.drank);
    try expect(!risk.late(b, w.i));
    d.walk *= 0.3;
    try expect(risk.late(b, w.i));
}

test "risk: a goat herd drinks elsewhere after an attack, and a parched goat does not mind" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const k = b.kernel;
    _ = try birth.grown(b, sp.GOAT, 40, 44);
    const a = k.stockRow(k.stock.used - 1);
    a.band = 5;
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
    k.buildIndex();
    const who = memory.livestock(a);
    memory.note(b, who, .attack, Ponds.near_x, 81, memory.killed);
    for ([_]f64{ 0.5, 0.92 }) |thirst| {
        var dangers: risk.Dangers = .{};
        dangers.recall(b, who, an.care(thirst, 0));
        const bank = k.findWater(a, -1000, -1000, std.math.inf(f64), dangers.slice(), &.{});
        const x = an.Ground.now().center(@intCast(@rem(bank, side)));
        try equal(thirst > 0.9, x > a.x);
    }
}

test "risk: a starving hunter with nothing on the wind returns to where it made a kill" {
    var w = try Ponds.init("allosaurus");
    defer w.p.deinit();
    const b = w.batch();
    memory.note(b, memory.dinosaur(b, w.i), .prey, 171, 91, memory.caught);
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn);
    ai.pause(r.plan, r.d, .idle, 0);
    try expect(try territory.rangeFar(&r));
    const at = r.center(r.plan.goal);
    try expect(an.hyp(at.x - 171, at.z - 91) < 3);
    // Nothing there: that place fades, and it looks elsewhere.
    r.d.x, r.d.z = .{ 171, 91 };
    const place = &memory.of(b, memory.dinosaur(b, w.i))[0];
    r = w.actor(&turn);
    ai.pause(r.plan, r.d, .idle, 0);
    r.d.prowl_t = 0;
    try expect(try territory.rangeFar(&r));
    try expect(place.strength <= 0.31);
}
