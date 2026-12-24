//! Quetzalcoatlus choose food that can't hurt them and nest where walkers
//! hardly get (Matt, 2026-12-23), on a flat known field with one hill.
const std = @import("std");
const t = std.testing;
const equal = t.expectEqual;
const expect = t.expect;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const ai = @import("behavior.zig");
const safe = @import("safe_prey.zig");
const site = @import("nest_site.zig");
const select = @import("hunting_select.zig");
const birth = @import("../wildlife/stock_birth.zig");
const flight = @import("../wildlife/wild_flight.zig");
const land = @import("../../world/land.zig");
const Batch = @import("dinos.zig").DinoBatch;
const Scene = @import("life_test.zig").Scene;
const side = 128;

fn field(p: *Scene) *Batch {
    const b = &p.s.population.?.herd;
    b.kernel.env.wind = .{};
    b.kernel.env.dark = false;
    return b;
}

fn place(p: *Scene, name: []const u8, x: u16, z: u16, growth: f64, male: bool) !usize {
    const i = (try p.founder(name, x, z, male)).index;
    const b = &p.s.population.?.herd;
    b.kernel.dinoRow(i).growth = growth;
    b.plans[i].growth.build = 1;
    return i;
}

fn meal(b: *Batch, i: usize, hunger: f64) ?@import("hunting.zig").Target {
    const d = b.kernel.dinoRow(i);
    d.hunger = hunger;
    d.thirst = 0;
    b.kernel.buildIndex();
    return select.pick(b, d, &b.plans[i], b.kernel.dino_region.items[i]);
}

/// A cone of the given height and radius, in cells, on the flat field.
pub fn hill(x: i64, z: i64, radius: i64, rise: f64) !void {
    const m = &park.world.get().map;
    const w: usize = side + 1;
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize(@intCast(w * w));
    const corners = heights.itemsMut();
    @memcpy(corners, m.field.heights);
    for (0..w) |cz| for (0..w) |cx| {
        const off: f64 = @floatFromInt(@max(@abs(@as(i64, @intCast(cx)) - x), @abs(@as(i64, @intCast(cz)) - z)));
        const r: f64 = @floatFromInt(radius);
        // A level top wide enough for a nest.
        if (off < r) corners[cz * w + cx] += @floatCast(rise * @min(1, (r - off) / (r - 2)));
    };
    try expect(m.setHeights(&heights, side, m.cellSize()));
    m.settle();
}

test "safe prey: a flyer passes up a kid beside a tyrannosaur for one farther off, until it starves" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "quetzalcoatlus", 40, 40, 1, true);
    const rex = try place(&p, "tyrannosaurus", 40, 54, 1, true);
    _ = try birth.grown(b, sp.GOAT, 40, 50);
    _ = try birth.grown(b, sp.GOAT, 60, 40);
    b.kernel.stockRow(0).growth = 0;
    b.kernel.stockRow(1).growth = 0;
    try p.census();
    try equal(1, meal(b, h, 0.7).?.row);
    // With no other meal it goes hungry a while longer, then takes the risk.
    b.kernel.stockRow(1).put(an.SF.SF_GONE, true);
    try equal(null, meal(b, h, 0.7));
    try equal(0, meal(b, h, 0.98).?.row);
    // A sleeping one is no danger, and other hunters never minded.
    b.kernel.dinoRow(rex).state = an.DS.DS_SLEEP;
    try equal(0, meal(b, h, 0.7).?.row);
}

test "safe prey: a hatchling in its herd is left alone and a stray one taken" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "quetzalcoatlus", 40, 40, 1, true);
    const baby = try place(&p, "edmontosaurus", 40, 50, 0, true);
    const mother = try place(&p, "triceratops", 40, 53, 1, false);
    b.plans[mother].wild.species = b.plans[baby].wild.species;
    b.plans[mother].wild.kind = b.plans[baby].wild.kind;
    try p.census();
    const prey = b.kernel.dinoRow(baby);
    const kin = safe.around(b, h, prey.x, prey.z, baby);
    b.kernel.dinoRow(mother).x += 60;
    b.kernel.buildIndex();
    const alone = safe.around(b, h, prey.x, prey.z, baby);
    try expect(kin > alone);
    try equal(baby, meal(b, h, 0.7).?.row);
}

test "safe prey: a flyer sees a meal much farther off than a hunter on foot and flies to it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "quetzalcoatlus", 20, 60, 1, true);
    _ = try birth.grown(b, sp.GOAT, 110, 60);
    b.kernel.stockRow(0).growth = 0;
    try p.census();
    const prey = meal(b, h, 0.75).?;
    const gap = prey.distance(b.kernel.dinoRow(h));
    try expect(gap > 140);
    // Out of breath it can't fly there, so it is not worth the walk.
    b.plans[h].spent = 1;
    try equal(null, meal(b, h, 0.75));
    b.plans[h].spent = 0;
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, h, b.kernel.dino_region.items[h], 1);
    try expect(flight.swoop(&r, prey));
    const a = &b.plans[h].wild.air;
    try expect(b.plans[h].wild.airborne);
    try equal(.stoop, a.stray);
    // Under a tree it can't be taken from the air, so she lands short of it.
    b.plans[h].wild.airborne = false;
    a.* = .{};
    const at = r.g.m.cellOf(prey.x, prey.z);
    _ = park.world.get().map.setCell(@intCast(r.g.m.index(at.x, at.z)), 0, 0, park.map.TREE, 0, false);
    try expect(flight.swoop(&r, prey));
    try equal(.none, a.stray);
    const to = r.center(a.goal);
    const short = an.hyp(to.x - prey.x, to.z - prey.z);
    try expect(short > 4 and short < 20);
}

test "safe prey: a flyer ready to lay goes to the crag and lays there, on flat ground where she is" {
    for ([_]bool{ false, true }) |mountain| {
        var p = try Scene.init(true);
        defer p.deinit();
        if (mountain) try hill(80, 40, 16, 40);
        const b = field(&p);
        const hen = try place(&p, "quetzalcoatlus", 40, 40, 1, false);
        _ = try place(&p, "quetzalcoatlus", 44, 40, 1, true);
        const w = &b.plans[hen].wild;
        w.breed_days = w.kind.profile().every;
        try p.census();
        const nests = &b.ecology.nests;
        if (!mountain) {
            try equal(1, nests.items.len);
            continue;
        }
        try equal(0, nests.items.len);
        // What a load leaves out: the lists of the last census.
        b.ecology.bands.clearRetainingCapacity();
        try equal(1, @import("breeding.zig").mate(b, hen).?);
        try equal(.scouting, w.breeding);
        const d = b.kernel.dinoRow(hen);
        d.state = an.DS.DS_IDLE;
        var turn = ai.Turn{ .batch = b };
        var r = ai.Routine.init(&turn, hen, b.kernel.dino_region.items[hen], 1);
        try expect(try site.seek(&r));
        try expect(w.airborne);
        for (0..2000) |_| {
            _ = try flight.step(&r, 1.0 / 15.0);
            if (!w.airborne) break;
        }
        try expect(!w.airborne);
        try p.census();
        try equal(1, nests.items.len);
        const m = &park.world.get().map;
        const cell = nests.items[0].cell;
        try expect(land.height(m, cell % side, cell / side) > 15);
        // A raider on foot finds it only from much nearer.
        try expect(site.climb(cell) > 2);
    }
}

test "safe prey: a drinking flyer takes wing from a plant eater that charges it and remembers the bank" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = field(&p);
    const h = try place(&p, "quetzalcoatlus", 40, 40, 1, true);
    const foe = try place(&p, "thescelosaurus", 40, 43, 1, false);
    try p.census();
    const d = b.kernel.dinoRow(h);
    d.state = @floatFromInt(@backingInt(ai.State.drink));
    const f = b.kernel.dinoRow(foe);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, h, b.kernel.dino_region.items[h], 1);
    // It minds its drink until the other one comes for it.
    try expect(!try flight.step(&r, 1.0 / 15.0));
    f.state = @floatFromInt(@backingInt(ai.State.defend));
    f.skip = @floatFromInt(h);
    const x = d.x;
    const z = d.z;
    try expect(try flight.step(&r, 1.0 / 15.0));
    try expect(b.plans[h].wild.airborne);
    try expect(@import("risk.zig").dread(b, @import("memory.zig").dinosaur(b, h), x, z) > 0.3);
}

test "safe prey: courted by a played male of another band, a flyer lays beside him" {
    var p = try Scene.init(true);
    defer p.deinit();
    try hill(80, 40, 16, 40);
    const b = field(&p);
    const hen = try place(&p, "quetzalcoatlus", 40, 40, 1, false);
    const own = try place(&p, "quetzalcoatlus", 44, 40, 1, true);
    const him = try place(&p, "quetzalcoatlus", 40, 42, 1, true);
    b.plans[hen].wild.band = 1;
    b.plans[own].wild.band = 1;
    b.plans[him].wild.band = 2;
    b.ecology.next_band = 3;
    b.kernel.dinoRow(own).beaten = 100;
    try @import("../player/played_animal.zig").apply(&p.s, .{ .take = .{ .dinosaur = p.s.population.?.registry.handle(.dinosaur, him).? } });
    const w = &b.plans[hen].wild;
    w.breed_days = w.kind.profile().every;
    try p.census();
    try equal(1, b.ecology.nests.items.len);
}
