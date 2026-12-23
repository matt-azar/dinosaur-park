//! What bands know of the water round them, and how they find more
//! (`explore.zig`), on a flat field with one pond.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const ai = @import("behavior.zig");
const explore = @import("explore.zig");
const memory = @import("memory.zig");
const needs = @import("needs.zig");
const trek = @import("trek.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Band = @import("ecology.zig").Band;
const Scene = @import("life_test.zig").Scene;
const birth = @import("../wildlife/stock_birth.zig");
const clock = @import("../../integration/clock.zig");
const an = park.animals;
const side = 128;

/// One animal at cell (100, 100), 170 m from the only pond.
const Field = struct {
    p: Scene,
    i: usize,

    fn init(kind: []const u8) !Field {
        var p = try Scene.init(true);
        errdefer p.deinit();
        pond(10, 98, park.map.WATER);
        const i = (try p.founder(kind, 100, 100, true)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        b.kernel.env.dark = false;
        const d = b.kernel.dinoRow(i);
        d.hunger, d.thirst = .{ 0.1, 0.1 };
        return .{ .p = p, .i = i };
    }

    fn batch(self: *Field) *Batch {
        return &self.p.s.population.?.herd;
    }

    fn who(self: *Field) memory.Who {
        return memory.dinosaur(self.batch(), self.i).?;
    }

    /// Every animal has looked round once.
    fn look(self: *Field) !void {
        for (0..8 * clock.HZ) |_| {
            park.world.get().tick += 1;
            try explore.survey(self.batch(), park.world.get().tick);
        }
    }

    fn pond(x: usize, z: usize, kind: anytype) void {
        const m = &park.world.get().map;
        for (z..z + 4) |cz| for (x..x + 4) |cx| {
            _ = m.setCell(@intCast(cz * side + cx), kind, 0, 0, 0, false);
        };
    }

    fn count(self: *Field, kind: memory.Kind) usize {
        var n: usize = 0;
        for (memory.of(self.batch(), self.who())) |p| n += @intFromBool(p.kind == kind);
        return n;
    }

    /// All it remembers of water is gone.
    fn lose(self: *Field) void {
        const b = self.batch();
        while (for (memory.of(b, self.who())) |*p| {
            if (p.wet()) break p;
        } else null) |p| memory.drop(b, p);
    }

    fn actor(self: *Field, turn: *ai.Turn) ai.Routine {
        const b = self.batch();
        b.kernel.buildIndex();
        turn.* = .{ .batch = b };
        const d = b.kernel.dinoRow(self.i);
        const r = ai.Routine.init(turn, self.i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
        ai.pause(r.plan, d, .idle, 0);
        return r;
    }

    fn band(self: *Field) Band {
        const b = self.batch();
        const w = &b.plans[self.i].wild;
        return b.ecology.bands.get(@import("breeding.zig").key(w.band, w.species)).?;
    }
};

test "explore: a new band knows the nearest water, and no other until it comes near" {
    var w = try Field.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    try w.look();
    try equal(1, w.count(.sighted));
    try equal(1, w.count(.scouted));
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn);
    r.d.thirst = 0.95;
    try expect(try r.goDrink(-1, std.math.inf(f64)));
    try expect(r.center(r.plan.goal).x < 32);
    // A pond dug 100 m off is nearer, but nobody has told it.
    Field.pond(48, 98, park.map.WATER);
    r = w.actor(&turn);
    try expect(try r.goDrink(-1, std.math.inf(f64)));
    try expect(r.center(r.plan.goal).x < 32);
    // It passes by, and then the whole band knows.
    r.d.x = 150;
    try w.look();
    r.d.x = 201;
    r = w.actor(&turn);
    try expect(try r.goDrink(-1, std.math.inf(f64)));
    try expect(r.center(r.plan.goal).x > 90);
    // Filled in, it is forgotten by one that comes to look.
    Field.pond(48, 98, 0);
    r.d.x = 130;
    try w.look();
    for (memory.of(b, w.who())) |p| try expect(!p.wet() or p.x < 32);
}

test "explore: one that knows of no water goes looking while there is time, and drinks what it finds" {
    var w = try Field.init("edmontosaurus");
    defer w.p.deinit();
    try w.look();
    w.lose();
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn);
    r.d.thirst = 0.2;
    try expect(!try explore.forWater(&r, needs.thirst(w.batch(), r.d, r.plan)));
    r.d.thirst = 0.95;
    try expect(try r.seekWater(needs.thirst(w.batch(), r.d, r.plan)));
    try equal(ai.State.patrol, ai.state(r.d));
    const at = r.center(r.plan.goal);
    try expect(an.hyp(at.x - r.d.x, at.z - r.d.z) > 30);
    // It keeps to that way.
    const goal = r.plan.goal;
    try expect(try r.seekWater(needs.thirst(w.batch(), r.d, r.plan)));
    try equal(goal, r.plan.goal);
    r.d.x = 70;
    r = w.actor(&turn);
    try expect(try r.seekWater(needs.thirst(w.batch(), r.d, r.plan)));
    try equal(ai.State.to_water, ai.state(r.d));
}

test "explore: a shore the lake has risen over is still known water, and goats search once theirs has gone" {
    var w = try Field.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    const region = m.regionOf(100, 100);
    try w.look();
    const g = an.Ground.now();
    try expect(!explore.lost(b, g, w.who(), region));
    Field.pond(13, 98, park.map.WATER);
    try expect(!explore.lost(b, g, w.who(), region));

    _ = try birth.grown(b, park.spatial.GOAT, 100, 90);
    const a = b.kernel.stockRow(b.kernel.stock.used - 1);
    a.band = 5;
    a.region = @floatFromInt(region);
    try w.look();
    Field.pond(10, 98, 0);
    Field.pond(13, 98, 0);
    b.kernel.buildIndex();
    var herd = @import("hunting.zig").Herd{ .batch = b };
    a.thirst = 0.95;
    a.state = an.ST.ST_GRAZE;
    try expect(try @import("../wildlife/stock_day.zig").water(&herd, b.kernel.stock.used - 1, a, an.RF.RF_LEAD, 1, 1));
    try equal(@as(f64, an.ST.ST_MOVE), a.state);
}

test "explore: a search leads over ground the band has not seen" {
    var w = try Field.init("allosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const g = an.Ground.now();
    const d = b.kernel.dinoRow(w.i);
    // It has been over all that lies east and south.
    for ([_]f64{ 130, 170, 210, 245 }) |x| for ([_]f64{ 130, 170, 210, 245 }) |z| {
        if (x + z > 330) memory.sight(b, w.who(), .scouted, x, z, 30);
    };
    var rng = park.rng.at(1, 2, 3, 4);
    var found: usize = 0;
    var turned: usize = 0;
    for (0..20) |_| {
        const cell = explore.pick(b, g, w.who(), g.regionOf(d.x, d.z), 180, 180, .{ .least = 25, .most = 60 }, &rng) orelse continue;
        const at = g.m.cellCenter(@rem(cell, side), @divTrunc(cell, side));
        try expect(explore.novelty(b, w.who(), at.x, at.z) >= 55);
        found += 1;
        turned += @intFromBool(at.x + at.z < 330);
    }
    try expect(found >= 15 and turned + 2 >= found);
}

test "explore: hunters go out over new ground and come home, and do not leave a clutch" {
    var w = try Field.init("allosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const g = an.Ground.now();
    try w.look();
    const own = w.band();
    const home = 100 * side + 100;
    var rng = park.rng.at(1, 2, 3, 4);
    try expect(trek.outing(b, g, &own, home, true, &rng));
    // Left for want of prey, that ground is no home to come back to.
    try equal(null, memory.single(b, w.who(), .home));
    memory.forget(b, w.who(), .bound);
    while (!trek.outing(b, g, &own, home, false, &rng)) {}
    const bound = memory.single(b, w.who(), .bound).?.*;
    try expect(an.hyp(bound.x - 201, bound.z - 201) > 70);
    const c = g.m.cellOf(bound.x, bound.z);
    const goal: i32 = @intCast(g.m.index(c.x, c.z));
    memory.forget(b, w.who(), .bound);
    try expect(trek.homeward(b, g, &own, goal));
    const back = g.m.cellOf(memory.single(b, w.who(), .bound).?.x, memory.single(b, w.who(), .bound).?.z);
    try equal(home, @as(i32, @intCast(g.m.index(back.x, back.z))));
    memory.forget(b, w.who(), .bound);
    try expect(!trek.homeward(b, g, &own, home));

    const plan = &b.plans[w.i].wild;
    try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .species = plan.species, .mother = 0, .sire = 0, .genes = @splat(.{}), .band = plan.band, .cell = home, .count = 2, .days = 2 });
    try expect(!trek.outing(b, g, &own, home, true, &rng));
}

test "explore: a thirsty animal on its way to food turns aside to drink" {
    var w = try Field.init("edmontosaurus");
    defer w.p.deinit();
    Field.pond(106, 100, park.map.WATER);
    try w.look();
    var turn: ai.Turn = undefined;
    var r = w.actor(&turn);
    r.d.hunger, r.d.thirst = .{ 0.95, 0.78 };
    try expect(try r.routeTo(100 * side + 88, .to_food));
    try expect(try needs.passing(&r));
    try equal(ai.State.to_water, ai.state(r.d));
}

test "explore: a goat herd that knows no water goes looking, and a save keeps what bands know" {
    var w = try Field.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    _ = try birth.grown(b, park.spatial.GOAT, 100, 90);
    const a = b.kernel.stockRow(b.kernel.stock.used - 1);
    a.band = 5;
    a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
    try w.look();
    const goats = memory.livestock(a);
    try expect(!explore.lost(b, an.Ground.now(), goats, @intFromFloat(a.region)));
    while (for (memory.of(b, goats)) |*p| {
        if (p.wet()) break p;
    } else null) |p| memory.drop(b, p);
    const at = explore.stockForWater(b, a, park.world.get().tick).?;
    try expect(an.hyp(at.x - a.x, at.z - a.z) > 30);

    const before = try t.allocator.dupe(memory.Place, b.ecology.places.items);
    defer t.allocator.free(before);
    try expect(before.len >= 3);
    try w.p.reload();
    try t.expectEqualSlices(memory.Place, before, w.batch().ecology.places.items);
}
