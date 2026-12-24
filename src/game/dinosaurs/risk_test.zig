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

    /// A grown goat of band 5.
    fn goat(self: *Ponds, x: f64, z: f64) !*an.Stock {
        const b = self.batch();
        _ = try birth.grown(b, sp.GOAT, @intFromFloat(x / 2), @intFromFloat(z / 2));
        const a = b.kernel.stockRow(b.kernel.stock.used - 1);
        a.x, a.z = .{ x, z };
        a.band = 5;
        a.region = @floatFromInt(an.Ground.now().regionOf(x, z));
        a.hunger = 0.1;
        self.calm(a);
        b.kernel.buildIndex();
        return a;
    }

    fn calm(_: *Ponds, a: *an.Stock) void {
        a.state = an.ST.ST_GRAZE;
        a.scare_t = 0;
        a.think = 0;
        a.put(an.SF.SF_GOAL, false);
    }

    /// One look round for the goats and pigs.
    fn live(self: *Ponds, a: *an.Stock) !void {
        const b = self.batch();
        for (0..2 * clock.HZ) |_| {
            b.kernel.buildIndex();
            park.world.get().tick += 1;
            const x, const z = .{ a.x, a.z };
            try @import("hunting.zig").move(b, park.world.get().tick, clock.TICK);
            a.x, a.z = .{ x, z };
            if (a.state != an.ST.ST_GRAZE and a.state != an.ST.ST_WATCH) return;
        }
    }

    /// Which water it sets out for at this thirst.
    fn goes(self: *Ponds, thirst: f64) !enum { nowhere, near, far } {
        const b = self.batch();
        var turn: ai.Turn = undefined;
        var r = self.actor(&turn);
        r.d.thirst = thirst;
        r.plan.refused = @splat(-1);
        ai.pause(r.plan, r.d, .idle, 0);
        // It does not look at every chance while it is hardly thirsty.
        for (0..200) |_| {
            r.turn.searches = 8;
            if (try r.seekWater(needs.thirst(b, r.d, r.plan))) break;
        } else return .nowhere;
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
        // Nor is hearing one walk by.
        const walker = b.kernel.dinoRow(w.foe);
        walker.speed = walker.walk;
        try equal(doing, try w.meet(9, .patrol, doing));
        walker.speed = 0;
        // Another one's hunt is not its business either.
        try equal(doing, try w.meet(30, .hunt, doing));
        try equal(.flee, try w.meet(14, .hunt, doing));
        d.thirst = 1;
        d.health = 0.3;
        try equal(doing, try w.meet(14, .hunt, doing));
        d.health = 1;
    }
    // Nor does it mind the player's hunter running by, only one running at it.
    d.thirst = 0.92;
    const f = b.kernel.dinoRow(w.foe);
    f.dflags = an.DF.DF_CONTROLLED;
    f.speed = f.run;
    for ([_]f64{ 0, std.math.pi }) |heading| {
        f.heading = heading;
        try equal(if (heading == 0) ai.State.drink else .flee, try w.meet(14, .idle, .drink));
    }
    f.dflags = 0;
    f.speed = 0;
    // Having run, it goes straight back to the water.
    d.thirst = 0.92;
    try equal(.near, try w.goes(0.92));
    // Hunger does not make it careless while there is nothing to eat there.
    d.thirst = 0.2;
    d.hunger = 1;
    try equal(.flee, try w.meet(9, .patrol, .idle));
}

test "risk: a parched small carnivore drinks away from a big herbivore, and turns back soon after it dodged one" {
    var w = try Ponds.init("deinonychus");
    defer w.p.deinit();
    const b = w.batch();
    const guard = (try w.p.founder("stegosaurus", 49, 42, true)).index;
    try w.p.census();
    // Nothing else is near.
    const rex = b.kernel.dinoRow(w.foe);
    rex.x, rex.z = .{ 20, 230 };
    const g = b.kernel.dinoRow(guard);
    const d = b.kernel.dinoRow(w.i);
    // The near pond is 30 m closer, so it goes round the guard, not to the
    // other pond.
    g.x, g.z = .{ 99, 81 };
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn);
    d.thirst = 0.92;
    ai.pause(r.plan, d, .idle, 0);
    try expect(try r.goDrink(-1, std.math.inf(f64)));
    const at = r.center(r.plan.goal);
    try expect(an.hyp(at.x - g.x, at.z - g.z) > herd.confrontRange(b, guard, w.i));
    // Charged, it leaps aside, and runs far only if it can wait.
    for ([_]f64{ 0.2, 0.92 }) |thirst| {
        ai.pause(&b.plans[guard], g, .defend, 14);
        g.skip = @floatFromInt(w.i);
        g.x, g.z = .{ d.x + 4, d.z };
        g.heading = -std.math.pi / 2.0;
        ai.pause(r.plan, d, .idle, 0);
        d.thirst = thirst;
        var other = w.actor(&turn);
        other = ai.Routine.init(&turn, guard, other.region, park.world.get().tick);
        _ = try herd.live(&other, clock.TICK, true);
        try equal(.flee, ai.state(d));
        var x = d.x;
        var z = d.z;
        var way: f64 = 0;
        for (0..r.plan.route.left()) |k| {
            const p = r.plan.route.get(k);
            way += an.hyp(p.x - x, p.z - z);
            x, z = .{ p.x, p.z };
        }
        try expect(if (thirst < 0.5) way > 20 else way > 14 and way < 16);
    }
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
    const goer = &b.plans[w.i];
    for ([_]f64{ 0.5, 0.65 }) |thirst| {
        var turn: ai.Turn = undefined;
        var r = w.actor(&turn);
        d.thirst = thirst;
        ai.pause(goer, d, .idle, 0);
        try expect(try r.routeTo(44 * side + 40, .follow));
        goer.timer = 15;
        goer.routine.focus = -1;
        try @import("companions.zig").step(&r, clock.TICK);
        try equal(thirst < 0.6, ai.state(d) == .follow);
    }
    d.thirst = 0.7;
    ai.pause(goer, d, .follow, 15);
    var ticks: usize = 0;
    while (ai.state(d) != .to_water and ticks < clock.HZ) : (ticks += 1) try s.step();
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
    // Knowing water far away does not make it careless about a hunter here.
    try equal(an.care(0.5, 0), risk.care(b, w.i));
    // With only the pond 54 m away, it goes there sooner once it is so slow
    // that it would be late.
    b.ecology.places.clearRetainingCapacity();
    const m = &park.world.get().map;
    for (38..43) |z| for (50..54) |x| {
        _ = m.setCell(@intCast(z * side + x), 0, 0, 0, 0, false);
    };
    d.walk = 0.02;
    try equal(.nowhere, try w.goes(0.32));
    memory.note(b, memory.dinosaur(b, w.i), .water, 26, 80, memory.drank);
    try equal(.far, try w.goes(0.32));
}

test "risk: a parched mother leaves her nest to drink though a hunter she cannot take on sleeps by it" {
    var w = try Ponds.init("thescelosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.i);
    const bio = &b.plans[w.i].wild;
    try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .cell = 40 * side + 40, .species = bio.species, .count = 3, .days = 1, .band = bio.band, .mother = @intFromFloat(d.number), .sire = 0, .genes = @splat(.{}) });
    d.flags = @floatFromInt(@as(u32, @intFromFloat(d.flags)) & ~sp.MALE);
    d.thirst = 0.1;
    try equal(.watch, try w.meet(9, .doze, .idle));
    d.thirst = 0.95;
    try equal(.idle, try w.meet(9, .doze, .idle));
}

/// How often one of many choices of ground is within `near` meters of the
/// middle of the map, before and after a kill there.
fn shunned(w: *Ponds, who: ?memory.Who, near: f64, pick: *const fn (*Ponds, *park.rng.Rng) anyerror!?park.map.Point) !void {
    var beside: [2]usize = @splat(0);
    for (&beside) |*n| {
        var rng = park.rng.at(1, 2, 3, 4);
        for (0..400) |_| {
            const at = try pick(w, &rng) orelse continue;
            n.* += @intFromBool(an.hyp(at.x - 128, at.z - 128) < near);
        }
        memory.note(w.batch(), who, .attack, 128, 128, memory.killed);
    }
    try expect(beside[0] > 40);
    try expect(beside[1] * 3 < beside[0] * 2);
}

test "risk: a herd grazes and settles less where it lost one, dinosaurs and goats alike" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const d = b.kernel.dinoRow(w.i);
    d.x, d.z = .{ 128, 128 };
    b.plans[w.i].home = 64 * side + 64;
    b.plans[w.i].patrol_post = 64 * side + 64;
    b.kernel.buildIndex();
    const who = memory.dinosaur(b, w.i);
    // It has cropped the spot it stands on.
    b.plans[w.i].crop = .{ .x = 128, .z = 128, .used = @import("../wildlife/cropping.zig").dinosaur_s, .tick = park.world.get().tick };
    try shunned(&w, who, 10, struct {
        fn graze(p: *Ponds, rng: *park.rng.Rng) !?park.map.Point {
            const own = p.batch();
            const row = own.kernel.dinoRow(p.i);
            const cell = @import("../wildlife/wild_plants.zig").pasture(own, row, &own.plans[p.i], an.Ground.now().regionOf(row.x, row.z), rng) orelse return null;
            return park.world.get().map.cellCenter(@rem(cell, side), @divTrunc(cell, side));
        }
    }.graze);
    b.ecology.places.clearRetainingCapacity();
    try shunned(&w, who, 30, struct {
        fn settle(p: *Ponds, rng: *park.rng.Rng) !?park.map.Point {
            const own = p.batch();
            const g = an.Ground.now();
            const band: @import("ecology.zig").Band = .{ .region = g.regionOf(128, 128), .lead = p.i, .first = p.i, .size = 1 };
            const cell = territory.choose(own, g, &band, 64 * side + 64, false, 30, rng);
            return g.m.cellCenter(@rem(cell, side), @divTrunc(cell, side));
        }
    }.settle);
    const a = try w.goat(64, 64);
    try shunned(&w, memory.livestock(a), 30, struct {
        fn stock(p: *Ponds, rng: *park.rng.Rng) !?park.map.Point {
            const own = p.batch();
            return @import("../wildlife/stock_day.zig").fresh(own, own.kernel.stockRow(own.kernel.stock.used - 1), 128, 128, 30, rng, false);
        }
    }.stock);
}

test "risk: a parched goat runs from a hunter coming at it and goes as far as the water it knows" {
    var w = try Ponds.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const k = b.kernel;
    const a = try w.goat(80, 80);
    const f = k.dinoRow(w.foe);
    f.x, f.z = .{ a.x, a.z + 14 };
    f.heading = std.math.pi;
    const hunting = @import("hunting.zig");
    const row = k.stock.used - 1;
    // Not thirsty, it runs from a hunt it sees coming from farther off.
    f.z = a.z + 20;
    ai.pause(&b.plans[w.foe], f, .hunt, 60);
    f.flags = @floatFromInt(@as(u32, @intFromFloat(f.flags)) | sp.AFTER_STOCK);
    for ([_]f64{ 0.1, 0.92 }) |thirst| {
        w.calm(a);
        a.thirst = thirst;
        try w.live(a);
        try equal(thirst < 0.5, a.state == an.ST.ST_FLEE);
    }
    f.z = a.z + 14;
    // One that passes is let be, one after it is not.
    for ([_]ai.State{ .patrol, .hunt }) |doing| {
        ai.pause(&b.plans[w.foe], f, doing, 60);
        hunting.forget(f);
        if (doing == .hunt) hunting.lookup(b, row, true, hunting.any).?.choose(f, &b.plans[w.foe]);
        f.flags = @floatFromInt(@as(u32, @intFromFloat(f.flags)) & ~sp.STALKING);
        w.calm(a);
        a.thirst = 0.92;
        try w.live(a);
        try equal(doing == .hunt, a.state == an.ST.ST_FLEE);
    }
    // Nor does it leave its drink when a neighbor is chased, but it does when
    // the player runs at it.
    f.target = 99;
    for ([_]f64{ 0.92, 0.92 }, 0..) |thirst, turn| {
        w.calm(a);
        a.thirst = thirst;
        a.heading = std.math.pi;
        if (turn == 1) {
            ai.pause(&b.plans[w.foe], f, .idle, 60);
            f.dflags = an.DF.DF_CONTROLLED;
            f.speed = f.run;
        }
        try w.live(a);
        try equal(turn == 1, a.state == an.ST.ST_FLEE);
    }
    f.dflags = 0;
    f.speed = 0;
    // One that needs nothing can be surprised from behind in the dark.
    k.env.dark = true;
    ai.pause(&b.plans[w.foe], f, .hunt, 60);
    hunting.lookup(b, row, true, hunting.any).?.choose(f, &b.plans[w.foe]);
    f.flags = @floatFromInt(@as(u32, @intFromFloat(f.flags)) & ~sp.STALKING);
    f.z = a.z + 17;
    w.calm(a);
    a.thirst = 0.1;
    a.heading = std.math.pi;
    try w.live(a);
    try expect(a.state != an.ST.ST_FLEE);
    k.env.dark = false;
    hunting.forget(f);
    a.thirst = 0.92;
    // Water beyond its usual range, which its herd remembers.
    f.x, f.z = .{ 20, 20 };
    ai.pause(&b.plans[w.foe], f, .idle, 60);
    k.tune.Stock_WATER_REACH = 15;
    for ([_]bool{ false, true }) |knows| {
        if (knows) memory.note(b, memory.livestock(a), .water, Ponds.near_x, 80, memory.drank);
        w.calm(a);
        try w.live(a);
        try equal(knows, a.state == an.ST.ST_WATER);
    }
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
        const bank = k.bank(.{ .danger = dangers.slice(), .x = a.x, .z = a.z, .region = @intFromFloat(a.region), .spread = @intFromFloat(a.number) });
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
