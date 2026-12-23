//! Journeys across the island (`trek.zig`): when a herd leaves, that it goes
//! together, when it returns, and that a save keeps it on its way.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const ai = @import("behavior.zig");
const memory = @import("memory.zig");
const territory = @import("territory.zig");
const trek = @import("trek.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Band = @import("ecology.zig").Band;
const Scene = @import("life_test.zig").Scene;
const an = park.animals;
const side = 128;

const Herd = struct {
    p: Scene,
    i: usize,
    mate: usize,

    const home = 100 * side + 100;

    /// Two at (100, 100) with a lake at (20, 60), 90 cells off.
    fn init(kind: []const u8) !Herd {
        var p = try Scene.init(true);
        errdefer p.deinit();
        const m = &park.world.get().map;
        for (54..67) |z| for (14..27) |x| {
            _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
        };
        // A lake that lasts (`lakes.lasting`), known on its shore too.
        const alloc = park.storage.host.allocator;
        alloc.free(m.lake);
        alloc.free(m.lakes);
        m.lake = try alloc.alloc(u16, side * side);
        @memset(m.lake, 0);
        for (53..68) |z| @memset(m.lake[z * side + 13 ..][0..15], 1);
        m.lakes = try alloc.alloc(park.map.Lake, 1);
        m.lakes[0] = .{ .first = 54 * side + 14, .cells = 13 * 13, .lasting = 0.9 };
        const i = (try p.founder(kind, 100, 100, true)).index;
        const mate = (try p.founder(kind, 102, 100, false)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        b.kernel.env.dark = false;
        for ([_]usize{ i, mate }) |k| {
            const d = b.kernel.dinoRow(k);
            d.hunger, d.thirst = .{ 0.1, 0.1 };
            b.plans[k].patrol_post = home;
        }
        // Its band has seen the lake.
        const bank = m.cellCenter(27, 60);
        memory.sight(b, memory.dinosaur(b, i).?, .sighted, bank.x, bank.z, 45);
        return .{ .p = p, .i = i, .mate = mate };
    }

    fn batch(self: *Herd) *Batch {
        return &self.p.s.population.?.herd;
    }

    fn who(self: *Herd) memory.Who {
        return memory.dinosaur(self.batch(), self.i).?;
    }

    fn band(self: *Herd) Band {
        const b = self.batch();
        const w = &b.plans[self.i].wild;
        return b.ecology.bands.get(@import("breeding.zig").key(w.band, w.species)).?;
    }

    fn migrates(self: *Herd, anchor: i32) bool {
        const own = self.band();
        var rng = park.rng.at(1, 2, 3, 4);
        return trek.migrate(self.batch(), an.Ground.now(), &own, anchor, &rng);
    }

    fn put(self: *Herd, cell: i32) void {
        const b = self.batch();
        const at = park.world.get().map.cellCenter(@rem(cell, side), @divTrunc(cell, side));
        for ([_]usize{ self.i, self.mate }) |k| {
            const d = b.kernel.dinoRow(k);
            d.x, d.z = .{ at.x, at.z };
        }
        b.kernel.buildIndex();
    }

    fn cellOf(place: *const memory.Place) i32 {
        const m = &park.world.get().map;
        const c = m.cellOf(place.x, place.z);
        return @intCast(m.index(c.x, c.z));
    }
};

test "trek: a herd stays on dry ground while the lakes are full, leaves in a drought and returns with the rain" {
    var w = try Herd.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    m.lake_drop = 0;
    try expect(!w.migrates(Herd.home));
    m.lake_drop = 1;
    try expect(w.migrates(Herd.home));
    const goal = Herd.cellOf(memory.single(b, w.who(), .bound).?);
    try equal(@as(i32, Herd.home), Herd.cellOf(memory.single(b, w.who(), .home).?));
    try expect(@rem(goal, side) < 65);

    // Leg by leg, and never on without the others.
    const g = an.Ground.now();
    const own = w.band();
    var anchor: i32 = Herd.home;
    var legs: usize = 0;
    while (memory.single(b, w.who(), .bound) != null) {
        const next = (try trek.follow(b, g, &own, anchor)).?;
        if (next != anchor) {
            legs += 1;
            try expect(legs < 12);
            anchor = next;
            try equal(anchor, (try trek.follow(b, g, &own, anchor)).?);
        }
        w.put(anchor);
    }
    try equal(goal, anchor);
    try expect(legs >= 2);

    // The lake is no reason to stay once the rains are back.
    const x = @rem(goal, side);
    const z = @divTrunc(goal, side);
    for (0..41) |dz| for (0..41) |dx| {
        const cx = x + @as(i32, @intCast(dx)) - 20;
        const cz = z + @as(i32, @intCast(dz)) - 20;
        _ = b.kernel.grass().graze(g, cx, cz, 1);
    };
    try expect(memory.single(b, w.who(), .home) != null);
    m.lake_drop = 0;
    try expect(w.migrates(anchor));
    try equal(@as(i32, Herd.home), Herd.cellOf(memory.single(b, w.who(), .bound).?));
}

test "trek: a clutch ends a journey, and members walk on and graze ahead" {
    var w = try Herd.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const at = park.world.get().map.cellCenter(40, 100);
    memory.set(b, w.who(), .bound, at.x, at.z);
    const post = 100 * side + 75;
    b.plans[w.i].patrol_post = post;
    const d = b.kernel.dinoRow(w.i);
    const spot = trek.ahead(b, d, &b.plans[w.i]).?;
    try expect(spot[0] < an.Ground.now().cellOf(d.x) - 8);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, w.i, an.Ground.now().regionOf(d.x, d.z), park.world.get().tick);
    ai.pause(r.plan, d, .idle, 0);
    d.dflags = an.DF.DF_CONTROLLED;
    try equal(null, trek.ahead(b, d, &b.plans[w.i]));
    d.dflags = 0;
    d.hunger = 0.9;
    try expect(!try trek.walk(&r, true));
    d.hunger = 0.1;
    try expect(try trek.walk(&r, true));
    try expect(@abs(@rem(r.plan.goal, side) - 75) <= 8);

    const plan = &b.plans[w.i].wild;
    try b.ecology.nests.append(park.storage.host.allocator, .{ .id = 1, .species = plan.species, .mother = 0, .sire = 0, .genes = @splat(.{}), .band = plan.band, .cell = post, .count = 2, .days = 2 });
    const own = w.band();
    try equal(null, try trek.follow(b, an.Ground.now(), &own, post));
    try equal(null, memory.single(b, w.who(), .bound));
}

test "trek: hunters without prey make for the water, and those with prey stay" {
    var w = try Herd.init("allosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const g = an.Ground.now();
    try expect(!trek.game(b, g, Herd.home));
    park.world.get().map.lake_drop = 1;
    const own = w.band();
    var rng = park.rng.at(1, 2, 3, 4);
    try expect(trek.ambush(b, g, &own, Herd.home, &rng));
    try expect(@rem(Herd.cellOf(memory.single(b, w.who(), .bound).?), side) < 40);
    // At the lake they wait.
    const own_ground = Herd.cellOf(memory.single(b, w.who(), .bound).?);
    try expect(!trek.ambush(b, g, &own, own_ground, &rng));
    _ = try w.p.founder("edmontosaurus", 90, 100, true);
    b.kernel.buildIndex();
    try expect(trek.game(b, g, Herd.home));
}

test "trek: a save keeps the journey and the home, and a band that joins another leaves its journey behind" {
    var w = try Herd.init("edmontosaurus");
    defer w.p.deinit();
    const who = w.who();
    memory.set(w.batch(), who, .home, 200, 200);
    memory.set(w.batch(), who, .bound, 40, 120);
    memory.set(w.batch(), who, .bound, 50, 120);
    try w.p.reload();
    const b = w.batch();
    try equal(50, memory.single(b, who, .bound).?.x);
    try equal(200, memory.single(b, who, .home).?.x);
    const other = memory.Who{ .species = who.species, .band = who.band + 9 };
    memory.share(b, who, other);
    try equal(null, memory.single(b, other, .bound));
    // It has just parted, so the old home is its own.
    try equal(200, memory.single(b, other, .home).?.x);
    // A band that lives here already keeps to its own.
    memory.set(b, other, .home, 60, 60);
    memory.forget(b, who, .home);
    memory.share(b, other, who);
    try equal(null, memory.single(b, who, .home));
}

test "trek: a herd leaves its clutch once the pond beside it is all but gone, and not before" {
    var w = try Herd.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    m.lake_drop = 0;
    // A pond by the nest that will not last, lowered by those that drink.
    for (98..102) |z| for (106..110) |x| {
        _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
    };
    const alloc = park.storage.host.allocator;
    alloc.free(m.lakes);
    m.lakes = try alloc.alloc(park.map.Lake, 2);
    m.lakes[0] = .{ .first = 54 * side + 14, .cells = 13 * 13, .lasting = 0.9 };
    m.lakes[1] = .{ .first = 98 * side + 106, .cells = 16, .lasting = 0.02 };
    for (97..103) |z| @memset(m.lake[z * side + 105 ..][0..6], 2);
    const plan = &b.plans[w.i].wild;
    try b.ecology.nests.append(alloc, .{ .id = 1, .species = plan.species, .mother = 0, .sire = 0, .genes = @splat(.{}), .band = plan.band, .cell = Herd.home, .count = 2, .days = 2 });
    try expect(!w.migrates(Herd.home));
    m.lakes[1].taken = 0.4;
    try expect(!w.migrates(Herd.home));
    m.lakes[1].taken = 0.5;
    try expect(w.migrates(Herd.home));
    try expect(@rem(Herd.cellOf(memory.single(b, w.who(), .bound).?), side) < 65);
}

test "trek: good grazing is no reason to stay where the only water known is failing" {
    var w = try Herd.init("edmontosaurus");
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    m.lake_drop = 0;
    const at = m.cellCenter(100, 100);
    memory.sight(b, w.who(), .scouted, at.x, at.z, 40);
    try expect(!w.migrates(Herd.home));
    m.lakes[0].lasting = 0.02;
    m.lakes[0].taken = 0.45;
    try expect(trek.supply(b, w.who()) < 0.2);
    try expect(w.migrates(Herd.home));
    // To ground it has not seen.
    const bound = memory.single(b, w.who(), .bound).?;
    try expect(an.hyp(bound.x - at.x, bound.z - at.z) >= 45);
}
