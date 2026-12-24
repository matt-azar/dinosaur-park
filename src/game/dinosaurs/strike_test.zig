//! Every animal's strike: the played animal's moves and the AI's defense
//! land once, at impact, through the same code.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const Scene = @import("life_test.zig").Scene;
const clock = @import("../../integration/clock.zig");
const control = @import("animal_control.zig");
const strike = @import("strike.zig");
const damage = @import("dino_damage.zig");
const heft = @import("heft.zig");
const hunting = @import("hunting.zig");
const herd = @import("herd.zig");
const ai = @import("behavior.zig");
const stock = @import("../wildlife/stock_birth.zig");
const StockWeapon = @import("ecology.zig").StockWeapon;

fn near(expected: f64, actual: f64) !void {
    try t.expectApproxEqAbs(expected, actual, 1e-9);
}

/// A played dinosaur strikes toward +x. The blow lands once, at impact.
fn played(name: []const u8, move: @import("ecology.zig").Weapon, ahead: f64) !void {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const h = try p.founder(name, 40, 40, false);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const raptor = b.kernel.dinoRow(r.index);
    d.heading = std.math.pi / 2.0;
    raptor.x = d.x + ahead;
    raptor.z = d.z;
    b.kernel.buildIndex();
    try equal(move, strike.weapon(b, h.index));
    try expect(try control.strike(s, h, 1, 0));
    try expect(!try control.strike(s, h, 1, 0));
    const length = strike.period(b, h.index);
    try control.dinoTick(b, h.index, length * (strike.impact - 0.001));
    try equal(1, raptor.health);
    try control.dinoTick(b, h.index, length * 0.002);
    const blow = strike.strength(b, h.index) * (0.4 + 0.6 * d.growth) * length * 0.6 * (if (d.has(sp.CARNIVORE)) 1 else heft.of(b, h.index, r.index));
    try near(1 - blow / damage.health(b, r.index), raptor.health);
    try expect(raptor.health < 1);
    const after = raptor.health;
    try control.dinoTick(b, h.index, length);
    try equal(after, raptor.health);
    try equal(.none, b.plans[h.index].wild.manual.action);
}

test "strike: a played Triceratops gores a raptor once, at impact" {
    try played("triceratops", .gore, 3);
}

test "strike: a played Brachiosaurus kicks a raptor beside its chest" {
    try played("brachiosaurus", .kick, 4);
}

test "strike: a played Ankylosaurus swings its tail at a raptor behind it, not ahead, and does not turn" {
    for ([_]bool{ true, false }) |behind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const h = try p.founder("ankylosaurus", 40, 40, false);
        const r = try p.founder("deinonychus", 50, 40, false);
        try p.census();
        const d = b.kernel.dinoRow(h.index);
        const raptor = b.kernel.dinoRow(r.index);
        d.heading = std.math.pi / 2.0;
        raptor.x = if (behind) d.x - 3 else d.x + 3;
        raptor.z = d.z;
        b.kernel.buildIndex();
        try equal(.tail, strike.weapon(b, h.index));
        // Aimed straight back: the body keeps its heading.
        try expect(try control.strike(s, h, -1, 0));
        try control.dinoTick(b, h.index, strike.period(b, h.index) * 0.7);
        try equal(behind, raptor.health < 1);
        try equal(std.math.pi / 2.0, d.heading);
    }
}

test "strike: a played goat rears and hurts a raptor with its front hooves" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const n = try stock.grown(b, sp.GOAT, 41, 40);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const goat = b.kernel.stockRow(0);
    const raptor = b.kernel.dinoRow(r.index);
    raptor.x = goat.x + 1.4;
    raptor.z = goat.z;
    b.kernel.buildIndex();
    try expect(try control.strikeStock(s, n, 1, 0));
    try equal(.rear, strike.stockWeapon(goat));
    try control.needs(b, StockWeapon.goat_period * 0.33);
    try equal(1, raptor.health);
    try control.needs(b, StockWeapon.goat_period * 0.02);
    try near(1 - StockWeapon.goat_damage * StockWeapon.goat_period / damage.health(b, r.index), raptor.health);
}

test "strike: a guard gores a hunter on the move's cadence and drives it off" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const h = try p.founder("triceratops", 40, 40, false);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const g = h.index;
    const d = b.kernel.dinoRow(g);
    const raptor = b.kernel.dinoRow(r.index);
    raptor.x = d.x + 3;
    raptor.z = d.z;
    d.heading = std.math.pi / 2.0;
    b.kernel.buildIndex();
    const length = strike.period(b, g);
    const blow = 0.6 * @import("brood.zig").power(b, g) * length * heft.of(b, g, r.index) / damage.health(b, r.index);
    var hits: [2]usize = undefined;
    var landed: usize = 0;
    var tick: usize = 0;
    while (landed < 2 and tick < 60) : (tick += 1) {
        if (ai.state(d) != .defend or raptor.state != an.DS.DS_HUNT) {
            // The hunter comes back for more.
            ai.pause(&b.plans[g], d, .defend, 14);
            d.skip = @floatFromInt(r.index);
            raptor.state = an.DS.DS_HUNT;
            raptor.skip = @floatFromInt(g);
            raptor.hunt_rest = 0;
            raptor.x = d.x + 3;
            raptor.z = d.z;
            b.kernel.buildIndex();
        }
        const now = park.world.get().tick;
        b.begin(now, clock.TICK);
        var turn = ai.Turn{ .batch = b };
        const before = raptor.health;
        if (b.plans[g].wild.manual.action == .strike) try strike.dinoTick(&turn, g, clock.TICK);
        if (raptor.health < before) {
            try near(before - blow, raptor.health);
            // Outmatched: it breaks off for a minute and a half.
            try equal(90, raptor.hunt_rest);
            try equal(.flee, ai.state(raptor));
            hits[landed] = tick;
            landed += 1;
            continue;
        }
        var guard = ai.Routine.init(&turn, g, b.kernel.dino_region.items[g], now);
        try expect(try herd.live(&guard, clock.TICK, false));
    }
    try equal(2, landed);
    // The first blow comes a third of the way into the first goring. The
    // next goring starts when that one ends.
    try equal(@as(usize, @intFromFloat(@ceil(length * strike.impact * 15))), hits[0]);
    try expect(hits[1] - hits[0] >= @as(usize, @intFromFloat(@floor(length * 15))));
}

test "strike: a guard comes round to a foe before it strikes, and one with a tail swings at what is behind it" {
    // How far off its heading the foe stands, and whether it strikes at once.
    const Case = struct { species: []const u8, off: f64, now: bool };
    for ([_]Case{
        .{ .species = "triceratops", .off = 1, .now = true },
        .{ .species = "triceratops", .off = 3, .now = false },
        .{ .species = "edmontosaurus", .off = 3, .now = false },
        .{ .species = "stegosaurus", .off = 3, .now = true },
        .{ .species = "stegosaurus", .off = 0.1, .now = false },
        .{ .species = "ankylosaurus", .off = 0.1, .now = false },
    }) |case| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const g = (try p.founder(case.species, 40, 40, false)).index;
        const r = try p.founder("deinonychus", 50, 40, false);
        try p.census();
        const d = b.kernel.dinoRow(g);
        const raptor = b.kernel.dinoRow(r.index);
        raptor.x = d.x + 3;
        raptor.z = d.z;
        d.heading = std.math.pi / 2.0 - case.off;
        var ticks: usize = 0;
        while (b.plans[g].wild.manual.action != .strike) : (ticks += 1) {
            try expect(ticks < 10 * clock.HZ);
            // The hunter stays where it is and keeps at it.
            raptor.x = d.x + 3;
            raptor.z = d.z;
            raptor.state = an.DS.DS_HUNT;
            raptor.skip = @floatFromInt(g);
            ai.pause(&b.plans[g], d, .defend, 14);
            d.skip = @floatFromInt(r.index);
            b.kernel.buildIndex();
            const now = park.world.get().tick;
            b.begin(now, clock.TICK);
            var turn = ai.Turn{ .batch = b };
            var guard = ai.Routine.init(&turn, g, b.kernel.dino_region.items[g], now);
            try expect(try herd.live(&guard, clock.TICK, false));
            if (guard.look) |heading| _ = ai.turnTo(guard.g, d, heading, clock.TICK);
        }
        try equal(case.now, ticks == 1);
    }
}

test "strike: a bitten Triceratops strikes back, across a save" {
    var p = try Scene.init(true);
    defer p.deinit();
    var b = &p.s.population.?.herd;
    // Beside it from the start: the registry keeps the founders' places.
    const h = try p.founder("triceratops", 40, 40, false);
    const r = try p.founder("deinonychus", 42, 40, false);
    try p.census();
    try expect(!damage.bite(b, r.index, h.index, clock.TICK));
    try equal(1, b.kernel.dinoRow(r.index).health);
    try equal(.strike, b.plans[h.index].wild.manual.action);
    try p.reload();
    b = &p.s.population.?.herd;
    b.kernel.buildIndex();
    const manual = b.plans[h.index].wild.manual;
    try equal(.strike, manual.action);
    try equal(strike.period(b, h.index), manual.remaining);
    var turn = ai.Turn{ .batch = b };
    const raptor = b.kernel.dinoRow(r.index);
    const blow = strike.retaliation(b, h.index, raptor.growth) * strike.period(b, h.index) * heft.of(b, h.index, r.index);
    try strike.dinoTick(&turn, h.index, strike.period(b, h.index) * 0.67);
    try near(1 - blow / damage.health(b, r.index), raptor.health);
    try strike.dinoTick(&turn, h.index, strike.period(b, h.index));
    try near(1 - blow / damage.health(b, r.index), raptor.health);
    try equal(.none, b.plans[h.index].wild.manual.action);
}

test "strike: a bitten goat rears and kicks the hunter" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try stock.grown(b, sp.GOAT, 41, 40);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const goat = b.kernel.stockRow(0);
    const raptor = b.kernel.dinoRow(r.index);
    raptor.x = goat.x + 1.4;
    raptor.z = goat.z;
    b.kernel.buildIndex();
    const prey = hunting.Target{ .row = 0, .x = goat.x, .z = goat.z, .cell = 0, .kind = .alive, .fleeing = false };
    try expect(!prey.bite(b, raptor, &b.plans[r.index], clock.TICK));
    try expect(goat.health < 1);
    try equal(.strike, b.stock.social[0].manual.action);
    try control.needs(b, StockWeapon.goat_period * 0.67);
    try near(1 - StockWeapon.goat_damage * StockWeapon.goat_period / damage.health(b, r.index), raptor.health);
    // A kid does not fight back.
    goat.growth = 0.5;
    b.stock.social[0].manual = .{};
    _ = prey.bite(b, raptor, &b.plans[r.index], clock.TICK);
    try equal(.none, b.stock.social[0].manual.action);
}

test "strike: a played Triceratops gores the raptor it aims at, not a goat beside it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    _ = try stock.grown(b, sp.GOAT, 45, 40);
    const h = try p.founder("triceratops", 40, 40, false);
    const r = try p.founder("deinonychus", 50, 40, false);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const raptor = b.kernel.dinoRow(r.index);
    const goat = b.kernel.stockRow(0);
    d.heading = std.math.pi / 2.0;
    raptor.x = d.x + 3;
    raptor.z = d.z;
    goat.x = d.x + 3.4;
    goat.z = d.z + 0.6;
    b.kernel.buildIndex();
    try expect(an.hyp(goat.x - d.x, goat.z - d.z) < strike.reach(b, h.index) + 1.2);
    try expect(try control.strike(s, h, 1, 0));
    try control.dinoTick(b, h.index, strike.period(b, h.index) * 0.7);
    try expect(raptor.health < 1);
    try equal(1, goat.health);
}

test "strike: livestock standing up to a hunter strikes that hunter before a nearer carnivore" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    _ = try stock.grown(b, sp.GOAT, 41, 40);
    const first = try p.founder("deinonychus", 50, 40, false);
    const second = try p.founder("deinonychus", 50, 44, false);
    try p.census();
    const goat = b.kernel.stockRow(0);
    const near_one = b.kernel.dinoRow(first.index);
    const named = b.kernel.dinoRow(second.index);
    near_one.x = goat.x + 1.0;
    near_one.z = goat.z;
    named.x = goat.x - 1.3;
    named.z = goat.z;
    goat.state = an.ST.ST_DEFEND;
    b.stock.social[0].opponent = @intCast(second.index);
    b.kernel.buildIndex();
    strike.provokeStock(b, 0, named.x, named.z);
    try equal(.strike, b.stock.social[0].manual.action);
    try control.needs(b, StockWeapon.goat_period * 0.67);
    try expect(named.health < 1);
    try equal(1, near_one.health);
}

test "strike: a played goat or pig strikes other livestock, not only dinosaurs" {
    for ([_]u32{ sp.GOAT, sp.PIG }) |kind| {
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const n = try stock.grown(b, kind, 40, 40);
        _ = try stock.grown(b, sp.GOAT, 42, 40);
        try p.census();
        const me = b.kernel.stockRow(0);
        const other = b.kernel.stockRow(1);
        other.x = me.x + 1.8;
        other.z = me.z;
        b.kernel.buildIndex();
        try expect(try control.strikeStock(s, n, 1, 0));
        try control.needs(b, strike.stockPeriod(me) * 0.7);
        try expect(other.health < 1);
    }
}

test "strike: a played raptor's bite lands within a lunge and off its aim, and the mark names the animal it hits" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const h = try p.founder("deinonychus", 40, 40, false);
    _ = try stock.grown(b, sp.GOAT, 46, 40);
    _ = try stock.grown(b, sp.GOAT, 30, 40);
    try p.census();
    const d = b.kernel.dinoRow(h.index);
    const goat = b.kernel.stockRow(0);
    const behind = b.kernel.stockRow(1);
    d.heading = std.math.pi / 2.0;
    // Two body lengths off, 50 degrees off the aim: the old reach missed both.
    goat.x = d.x + 3.2 * @cos(0.87);
    goat.z = d.z + 3.2 * @sin(0.87);
    behind.x = d.x - 3;
    behind.z = d.z;
    b.kernel.buildIndex();
    const marked = strike.marked(b, h.index, false, .{}, std.math.pi / 2.0) orelse return error.NothingMarked;
    try equal(sp.GOAT, marked.kind());
    try equal(@as(usize, 0), marked.row());
    try expect(try control.strike(s, h, 1, 0));
    try control.dinoTick(b, h.index, strike.period(b, h.index) * 0.7);
    try expect(goat.health < 1);
    try equal(1, behind.health);
    // Out of the vicinity nothing is marked or hit.
    goat.x = d.x + strike.vicinity(b, h.index, false) + 1.3;
    goat.z = d.z;
    b.kernel.buildIndex();
    try expect(strike.marked(b, h.index, false, .{}, std.math.pi / 2.0) == null);
}

test "strike: a raptor bitten by a played T. rex runs, a Triceratops bitten by a played Allosaurus fights back" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const rex = try p.founder("tyrannosaurus", 40, 40, false);
    const r = try p.founder("deinonychus", 60, 40, false);
    const allo = try p.founder("allosaurus", 60, 60, false);
    const tri = try p.founder("triceratops", 80, 40, false);
    try p.census();
    const d = b.kernel.dinoRow(rex.index);
    const raptor = b.kernel.dinoRow(r.index);
    const horns = b.kernel.dinoRow(tri.index);
    d.heading = std.math.pi / 2.0;
    raptor.x = d.x + 4;
    raptor.z = d.z;
    horns.x = d.x - 30;
    b.kernel.buildIndex();
    try expect(try control.strike(s, rex, 1, 0));
    try control.dinoTick(b, rex.index, strike.period(b, rex.index) * 0.7);
    try expect(raptor.health < 1 and !raptor.has(sp.DEAD));
    try equal(.flee, ai.state(raptor));
    // An Allosaurus, played now, bites the Triceratops: it turns on it.
    control.releaseControl(s, rex);
    const hunter = b.kernel.dinoRow(allo.index);
    horns.x = hunter.x + 4;
    horns.z = hunter.z;
    hunter.heading = std.math.pi / 2.0;
    b.kernel.buildIndex();
    try expect(try control.strike(s, allo, 1, 0));
    try control.dinoTick(b, allo.index, strike.period(b, allo.index) * 0.7);
    try expect(horns.health < 1);
    try equal(.defend, ai.state(horns));
    try equal(@as(f64, @floatFromInt(allo.index)), horns.skip);
    // Its own blow finds the played hunter, a carnivore or not.
    const before = hunter.health;
    var turn = ai.Turn{ .batch = b };
    _ = strike.start(&b.plans[tri.index].wild.manual, -1, 0, horns.heading, strike.period(b, tri.index));
    try strike.dinoTick(&turn, tri.index, strike.period(b, tri.index) * 0.7);
    try expect(hunter.health < before);
}

test "strike: a pig a played goat butts runs from it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    const b = &s.population.?.herd;
    const n = try stock.grown(b, sp.GOAT, 40, 40);
    _ = try stock.grown(b, sp.PIG, 42, 40);
    try p.census();
    const goat = b.kernel.stockRow(0);
    const pig = b.kernel.stockRow(1);
    pig.x = goat.x + 1.5;
    pig.z = goat.z;
    pig.scare_t = 0;
    b.kernel.buildIndex();
    try expect(try control.strikeStock(s, n, 1, 0));
    try control.needs(b, strike.stockPeriod(goat) * 0.7);
    try expect(pig.health < 1);
    try expect(pig.scare_t > 0);
}
