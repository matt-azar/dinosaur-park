//! Senses on real ground, and each hunter's own way of stalking real prey rows.
const std = @import("std");
const park = @import("park");
const dinos = @import("dinos.zig");
const stalking = @import("stalking.zig");
const hunting = @import("hunting.zig");
const SpeciesId = @import("ecology.zig").SpeciesId;
const Batch = dinos.DinoBatch;
const an = park.animals;
const sp = park.spatial;
const map = park.map;
const senses = park.senses;
const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;
const fixture = @import("behavior_test.zig");
const run = fixture.run;
const side = 48;
const line = 24;

const eye = senses.Observer{ .x = 49, .eye = 3, .z = 49, .heading = 0 };
const none = senses.Wind{};

fn level(m: *const map.Map, wind: senses.Wind, h: senses.Hunter) f64 {
    return senses.exposure(m, wind, eye, h, 30, 40);
}

test "an animal notices a hunter less behind it, behind trees and behind a hill" {
    defer park.world.shutdown();
    const m = try fixture.habitat(side);
    const ahead = senses.Hunter{ .x = 49, .y = 2, .z = 79 };
    const behind = senses.Hunter{ .x = 49, .y = 2, .z = 31 };
    try testing.expectApproxEqAbs(1, level(m, none, ahead), 1e-9);
    try testing.expectApproxEqAbs(0.5 * 30.0 / 18.0, level(m, none, behind), 1e-9);
    try expect(level(m, none, .{ .x = 49, .y = 2, .z = 79, .seen = 0.5 }) < senses.uneasy);

    const wood = line + 5;
    _ = m.setCell(@intCast(wood * side + line), 0, 0, map.TREE, 0, false);
    const among = level(m, none, ahead);
    try expect(among > 0 and among < 1);

    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((side + 1) * (side + 1));
    for (0..side + 1) |x| {
        heights.itemsMut()[(line + 8) * (side + 1) + x] = 12;
        heights.itemsMut()[(line + 9) * (side + 1) + x] = 12;
    }
    try expect(m.setHeights(&heights, side, 2));
    try equal(0, level(m, none, ahead));
    // Sound and scent still cross the hill.
    try expect(level(m, none, .{ .x = 49, .y = 2, .z = 79, .sound = 30 }) >= 1);
    try expect(level(m, .{ .z = -1, .strength = 1 }, ahead) >= 1);
}

test "scent carries only downwind and a soft tread stays quiet" {
    try equal(0, senses.scentRange(.{ .x = 1, .strength = 1 }, -20, 0, 20, 40));
    try equal(0, senses.scentRange(.{ .x = 1, .strength = 1 }, 0, 20, 20, 40));
    try testing.expectApproxEqAbs(40 * senses.scent_share, senses.scentRange(.{ .x = 1, .strength = 1 }, 20, 0, 20, 40), 1e-9);
    try equal(0, senses.soundRange(0, 2));
    try expect(senses.soundRange(0.2, 1) < 5);
    try expect(senses.soundRange(1, 1) > 30);
}

const Stage = struct {
    b: Batch,
    hunter: usize,
    prey: usize,

    /// A hungry Allosaurus `cells` behind a grazing goat.
    fn init(cells: i32) !Stage {
        return with(.allosaurus, cells);
    }

    fn with(kind: SpeciesId, cells: i32) !Stage {
        _ = try fixture.habitat(side);
        var b = try Batch.empty(&.{});
        errdefer b.deinit();
        tune(&b);
        var d = fixture.at(line, line - cells);
        d.flags = sp.CARNIVORE;
        d.hunger = 0.8;
        d.walk = 2;
        d.run = 8;
        d.thirst_rate = 0;
        const hunter = try b.add(d, .{ .attack = 80, .food_kg = 100, .wild = .{ .kind = kind } });
        const at = fixture.at(line, line);
        var a = an.defaultStock();
        a.number = 17;
        a.life = 30;
        a.x = at.x;
        a.z = at.z;
        a.region = @floatFromInt(an.Ground.now().regionOf(a.x, a.z));
        const prey = try b.stock.add(a, .{});
        return .{ .b = b, .hunter = hunter, .prey = prey };
    }

    fn tune(b: *Batch) void {
        const t = &b.kernel.tune;
        t.Stock_WATER_REACH = 240;
        t.Stock_ROUTE_MOST = 64;
        t.Stock_YOUNG_SIZE = 0.4;
        t.Dinosaur_STALK_PACE = 0.85;
        t.Dinosaur_STALK_SEEN = 0.55;
        b.kernel.kinds[sp.GOAT] = .{ .walk = 1, .run = 3.5, .mature = 3, .alarm = 14 };
    }

    /// Advance with the goat held grazing with its back turned, or
    /// watching the hunter.
    fn hold(s: *Stage, watching: bool, ticks: usize) !void {
        const d = s.b.kernel.dinoRow(s.hunter);
        const a = s.b.kernel.stockRow(s.prey);
        for (0..ticks) |_| {
            const toward = std.math.atan2(d.x - a.x, d.z - a.z);
            a.heading = if (watching) toward else toward + std.math.pi;
            a.state = if (watching) an.ST.ST_WATCH else an.ST.ST_GRAZE;
            _ = try run(&s.b, 1);
        }
    }

    fn gap(s: *Stage) f64 {
        const d = s.b.kernel.dinoRow(s.hunter);
        const a = s.b.kernel.stockRow(s.prey);
        return an.hyp(d.x - a.x, d.z - a.z);
    }
};

test "an Allosaurus freezes while its prey watches it and creeps on when the prey looks away" {
    defer park.world.shutdown();
    var s = try Stage.init(17);
    defer s.b.deinit();
    const d = s.b.kernel.dinoRow(s.hunter);
    try s.hold(false, 40);
    try expect(d.has(sp.STALKING));
    try expect(s.gap() < 33);

    try s.hold(true, 8);
    const x = d.x;
    const z = d.z;
    try s.hold(true, 45);
    try expect(d.has(sp.STALKING));
    try testing.expectApproxEqAbs(0, an.hyp(d.x - x, d.z - z), 0.05);

    const still = s.gap();
    try s.hold(false, 60);
    try expect(s.gap() < still - 1);
}

test "a pack that is spotted from far off gives up together" {
    defer park.world.shutdown();
    var s = try Stage.init(17);
    defer s.b.deinit();
    const lead = s.b.kernel.dinoRow(s.hunter);
    var second = lead.*;
    second.number = 15;
    second.x += 6;
    const mate = s.b.kernel.dinoRow(try s.b.add(second, s.b.plans[s.hunter]));
    const d = s.b.kernel.dinoRow(s.hunter);
    try s.hold(false, 10);
    try expect(d.has(sp.STALKING) and mate.has(sp.STALKING) and s.gap() > 30);
    const a = s.b.kernel.stockRow(s.prey);
    a.state = an.ST.ST_FLEE;
    // Both think within a second, and neither ever runs.
    for (0..15) |_| {
        a.state = an.ST.ST_FLEE;
        _ = try run(&s.b, 1);
        try expect(@as(u32, @intFromFloat(d.go)) & an.GO.GO_RUN == 0 and @as(u32, @intFromFloat(mate.go)) & an.GO.GO_RUN == 0);
    }
    try expect(!d.has(sp.STALKING) and !mate.has(sp.STALKING));
    try expect(d.hunt_rest > 0 and d.hunt_rest <= 15 and mate.hunt_rest > 0 and mate.hunt_rest <= 15);
}

test "a nearer animal turning up late in a stalk gets a full rush" {
    defer park.world.shutdown();
    var s = try Stage.init(17);
    defer s.b.deinit();
    const d = s.b.kernel.dinoRow(s.hunter);
    try s.hold(false, 10);
    try expect(d.has(sp.STALKING));
    s.b.plans[s.hunter].timer = 60;
    var close = s.b.kernel.stockRow(s.prey).*;
    close.number = 18;
    close.x = d.x;
    close.z = d.z + 9;
    close.heading = 0;
    const other = try s.b.stock.add(close, .{});
    for (0..20) |_| {
        _ = try run(&s.b, 1);
        if (!d.has(sp.STALKING)) break;
    }
    try equal(@as(f64, @floatFromInt(other)), d.target);
    try expect(d.state == an.DS.DS_HUNT and s.b.plans[s.hunter].timer < 2 and d.hunt_rest == 0);
}

test "every hunter's stalk resumes identically from a checkpoint" {
    for ([_]SpeciesId{ .allosaurus, .tyrannosaurus, .deinonychus, .spinosaurus, .quetzalcoatlus }) |kind| try resumes(kind);
}

fn resumes(kind: SpeciesId) !void {
    defer park.world.shutdown();
    var saved = std.Io.Writer.Allocating.init(testing.allocator);
    defer saved.deinit();
    var expected = std.Io.Writer.Allocating.init(testing.allocator);
    defer expected.deinit();
    const first = 40;
    const rest = 300;
    {
        var s = try Stage.with(kind, 14);
        defer s.b.deinit();
        // A mate beside it, for the pack.
        var second = s.b.kernel.dinoRow(s.hunter).*;
        second.number = 15;
        second.x += 6;
        _ = try s.b.add(second, s.b.plans[s.hunter]);
        _ = try run(&s.b, first);
        try expect(s.b.kernel.dinoRow(s.hunter).has(sp.STALKING));
        try s.b.writeState(&saved.writer);
        _ = try run(&s.b, rest);
        try s.b.writeState(&expected.writer);
    }
    park.world.get().tick = first;
    var b = try Batch.restore(saved.written());
    defer b.deinit();
    _ = try run(&b, rest);
    var actual = std.Io.Writer.Allocating.init(testing.allocator);
    defer actual.deinit();
    try b.writeState(&actual.writer);
    try testing.expectEqualSlices(u8, expected.written(), actual.written());
}

fn sideOf(s: *Stage, i: usize) f64 {
    const d = s.b.kernel.dinoRow(i);
    const a = s.b.kernel.stockRow(s.prey);
    return std.math.atan2(d.x - a.x, d.z - a.z);
}

test "a Tyrannosaurus smells prey upwind and trails only what it has wounded" {
    defer park.world.shutdown();
    var s = try Stage.with(.tyrannosaurus, 20);
    defer s.b.deinit();
    const d = s.b.kernel.dinoRow(s.hunter);
    const p = &s.b.plans[s.hunter];
    s.b.kernel.env.wind = .{ .z = -1, .strength = 1 };
    // The prey is on the +z side, so its smell blows to the hunter.
    try expect(stalking.smells(&s.b, d, p, d.x, d.z + 110, 110));
    try expect(!stalking.smells(&s.b, d, p, d.x, d.z - 110, 110));
    try expect(!stalking.smells(&s.b, d, p, d.x, d.z + 130, 130));
    p.wild.kind = .allosaurus;
    try expect(!stalking.smells(&s.b, d, p, d.x, d.z + 110, 110));
    p.wild.kind = .tyrannosaurus;
    s.b.kernel.env.wind = .{};

    try s.hold(false, 10);
    try expect(d.has(sp.STALKING));
    const a = s.b.kernel.stockRow(s.prey);
    // Wounded and running far ahead, it is followed at a walk.
    a.health = 0.5;
    s.b.stock.bodies[s.prey].wound.bleed_s = 200;
    for (0..30) |_| {
        a.state = an.ST.ST_FLEE;
        _ = try run(&s.b, 1);
        try expect(d.state == an.DS.DS_HUNT and d.has(sp.STALKING) and d.go != an.GO.GO_RUN);
    }
    // After a chase that did not catch it, it walks on the trail for a while.
    s.b.kernel.env.reserve = true;
    for ([_]f64{ 0.5, 1 }) |health| {
        d.hunt_rest = 0;
        d.state = an.DS.DS_HUNT;
        d.target = @floatFromInt(s.prey);
        d.flags = sp.CARNIVORE | sp.AFTER_STOCK;
        d.x = a.x;
        d.z = a.z - 20;
        a.health = health;
        a.state = an.ST.ST_FLEE;
        p.timer = 33;
        p.spent = 1;
        s.b.kernel.buildIndex();
        _ = try run(&s.b, 1);
        try equal(health < 1, d.has(sp.STALKING));
        try expect(d.hunt_rest > if (health == 1) 25 else @as(f64, 0));
        // Out of breath, it does not run at once even if the prey calms down.
        if (health == 1) continue;
        a.state = an.ST.ST_GRAZE;
        _ = try run(&s.b, 15);
        try expect(d.has(sp.STALKING));
        // Nor when it looks at the hunter.
        d.z = a.z - 28;
        try s.hold(true, 15);
        try expect(d.has(sp.STALKING) and d.hunt_rest > 0);
    }
    // Unhurt, prey that spots it from far off is let go.
    d.hunt_rest = 0;
    d.state = an.DS.DS_HUNT;
    d.target = @floatFromInt(s.prey);
    d.flags = sp.CARNIVORE | sp.AFTER_STOCK | sp.STALKING;
    d.z = a.z - 40;
    p.timer = 5;
    a.health = 1;
    for (0..15) |_| {
        a.state = an.ST.ST_FLEE;
        _ = try run(&s.b, 1);
    }
    try expect(!d.has(sp.STALKING) and d.hunt_rest > 0);
}

test "a pack of Deinonychus spreads round its prey and goes in together" {
    defer park.world.shutdown();
    var s = try Stage.with(.deinonychus, 17);
    defer s.b.deinit();
    var second = s.b.kernel.dinoRow(s.hunter).*;
    second.number = 15;
    second.x += 2;
    second.z -= 6;
    const mate = try s.b.add(second, s.b.plans[s.hunter]);
    const one = s.b.kernel.dinoRow(s.hunter);
    const two = s.b.kernel.dinoRow(mate);
    var together = false;
    for (0..900) |_| {
        try s.hold(false, 1);
        if (one.has(sp.STALKING) and two.has(sp.STALKING)) continue;
        if (one.state != an.DS.DS_HUNT) continue;
        // Both start running in the same instant, from different sides.
        together = !one.has(sp.STALKING) and !two.has(sp.STALKING) and two.state == an.DS.DS_HUNT;
        break;
    }
    try expect(together);
    const apart = @abs(map.wrapPi(sideOf(&s, s.hunter) - sideOf(&s, mate)));
    // They began almost in line. The spread less the slack is 0.6, and the
    // grazing goat walks on between that check and the rush.
    try expect(apart > 0.45);
}

test "raptors join a rush at a run, and one that is resting, held or guarding a nest stays out" {
    defer park.world.shutdown();
    var s = try Stage.with(.deinonychus, 8);
    defer s.b.deinit();
    const region = an.Ground.now().regionOf(s.b.kernel.dinoRow(s.hunter).x, s.b.kernel.dinoRow(s.hunter).z);
    var rows: [4]usize = undefined;
    for (&rows, 0..) |*row, i| {
        var mate = s.b.kernel.dinoRow(s.hunter).*;
        mate.number = @floatFromInt(20 + i);
        mate.x += 3 * @as(f64, @floatFromInt(i + 1));
        mate.z -= 20;
        row.* = try s.b.add(mate, s.b.plans[s.hunter]);
    }
    s.b.kernel.dinoRow(rows[1]).hunt_rest = 80;
    s.b.plans[rows[2]].wild.manual.action = .held;
    // The only parent at its nest.
    const mother = s.b.kernel.dinoRow(rows[3]);
    mother.growth = 1;
    mother.hunger = 0.4;
    const m = an.Ground.now().m;
    const at = m.cellOf(mother.x, mother.z);
    try s.b.ecology.nests.append(park.storage.host.allocator, .{
        .id = 1,
        .cell = @intCast(m.index(at.x, at.z)),
        .species = s.b.plans[s.hunter].wild.species,
        .count = 1,
        .days = 1,
        .band = 0,
        .mother = @intFromFloat(mother.number),
        .sire = 0,
        .genes = .{ .{}, .{} },
    });
    s.b.kernel.env.reserve = true;
    s.b.kernel.buildIndex();
    for ([_]usize{ s.hunter, rows[0], rows[1], rows[2], rows[3] }) |i| s.b.kernel.dino_region.items[i] = region;
    var turn = @import("behavior.zig").Turn{ .batch = &s.b };
    var lead = @import("behavior.zig").Routine.init(&turn, s.hunter, region, 1);
    const prey = hunting.lookup(&s.b, s.prey, true, region).?;
    lead.d.state = an.DS.DS_HUNT;
    prey.choose(lead.d, lead.plan);
    // The leader is already running.
    prey.spring(&s.b, lead.d, lead.plan);
    try stalking.muster(&lead, prey);
    const joined = s.b.kernel.dinoRow(rows[0]);
    try expect(joined.state == an.DS.DS_HUNT and !joined.has(sp.STALKING) and joined.target == lead.d.target);
    try expect(s.b.kernel.dinoRow(rows[1]).state != an.DS.DS_HUNT);
    try expect(s.b.kernel.dinoRow(rows[2]).state != an.DS.DS_HUNT);
    try expect(mother.state != an.DS.DS_HUNT);
}

test "a raptor whose pack turns to an animal beside it gets a full rush" {
    defer park.world.shutdown();
    var s = try Stage.with(.deinonychus, 17);
    defer s.b.deinit();
    var second = s.b.kernel.dinoRow(s.hunter).*;
    second.number = 15;
    second.x += 8;
    const mate = try s.b.add(second, s.b.plans[s.hunter]);
    try s.hold(false, 10);
    const one = s.b.kernel.dinoRow(s.hunter);
    const two = s.b.kernel.dinoRow(mate);
    try expect(one.has(sp.STALKING) and two.has(sp.STALKING));
    s.b.plans[s.hunter].timer = 40;
    s.b.plans[mate].timer = 40;
    var close = s.b.kernel.stockRow(s.prey).*;
    close.number = 18;
    close.x = two.x;
    close.z = two.z + 6;
    close.heading = 0;
    const other = try s.b.stock.add(close, .{});
    for (0..20) |_| {
        _ = try run(&s.b, 1);
        if (!two.has(sp.STALKING)) break;
    }
    try equal(@as(f64, @floatFromInt(other)), two.target);
    try equal(one.target, two.target);
    try expect(two.state == an.DS.DS_HUNT and s.b.plans[mate].timer < 2 and two.hunt_rest == 0);
    // The one that picked it runs too.
    try expect(!one.has(sp.STALKING));
}

test "a Quetzalcoatlus strolls past prey that watches it, where others freeze" {
    defer park.world.shutdown();
    var s = try Stage.with(.quetzalcoatlus, 13);
    defer s.b.deinit();
    const d = s.b.kernel.dinoRow(s.hunter);
    try s.hold(false, 10);
    try expect(d.has(sp.STALKING));
    const x = d.x;
    const z = d.z;
    const was = s.gap();
    try s.hold(true, 60);
    try expect(d.has(sp.STALKING));
    try expect(an.hyp(d.x - x, d.z - z) > 3);
    try expect(s.gap() > was - 5);
}

test "a Spinosaurus leaves prey far from water alone until it is starving" {
    defer park.world.shutdown();
    var s = try Stage.with(.spinosaurus, 10);
    defer s.b.deinit();
    const d = s.b.kernel.dinoRow(s.hunter);
    const way = stalking.of(.spinosaurus);
    const region = an.Ground.now().regionOf(d.x, d.z);
    const prey = hunting.lookup(&s.b, s.prey, true, region).?;
    d.hunger = 0.6;
    try expect(!stalking.fromHere(d, way, prey, 20));
    try expect(stalking.fromHere(d, stalking.of(.tyrannosaurus), prey, 20));
    d.hunger = 0.8;
    try expect(stalking.fromHere(d, way, prey, 20));
}

/// Four Deinonychus on the near side of one herbivore that stands and grazes.
const Crew = struct {
    p: @import("life_test.zig").Scene,
    rows: [4]usize,
    prey: usize,

    fn init() !Crew {
        var p = try @import("life_test.zig").Scene.init(true);
        errdefer p.deinit();
        var rows: [4]usize = undefined;
        for (&rows, 0..) |*r, i| r.* = (try p.founder("deinonychus", @intCast(41 + 2 * i), 46, i == 0)).index;
        const prey = (try p.founder("edmontosaurus", 45, 66, true)).index;
        try p.census();
        const b = &p.s.population.?.herd;
        for (rows) |i| {
            const d = b.kernel.dinoRow(i);
            d.hunger = 0.7;
            d.growth = 1;
            b.plans[i].wild.band = 1;
        }
        b.kernel.buildIndex();
        return .{ .p = p, .rows = rows, .prey = prey };
    }

    fn herd(c: *Crew) *Batch {
        return &c.p.s.population.?.herd;
    }

    /// Radians round the prey between hunters `i` and `j`.
    fn apart(c: *Crew, i: usize, j: usize) f64 {
        const k = c.herd().kernel;
        const f = k.dinoRow(c.prey);
        const a = k.dinoRow(c.rows[i]);
        const o = k.dinoRow(c.rows[j]);
        return @abs(map.wrapPi(std.math.atan2(a.x - f.x, a.z - f.z) - std.math.atan2(o.x - f.x, o.z - f.z)));
    }

    /// Runs until the first of them goes for the prey, and says which.
    fn drive(c: *Crew) !?usize {
        for (0..1200) |_| {
            _ = try run(c.herd(), 1);
            for (c.rows, 0..) |row, i| {
                const d = c.herd().kernel.dinoRow(row);
                if (d.state == an.DS.DS_HUNT and !d.has(sp.STALKING)) return i;
            }
        }
        return null;
    }

    fn lying(c: *Crew) usize {
        var n: usize = 0;
        for (c.rows) |row| n += @intFromBool(c.herd().kernel.dinoRow(row).has(sp.STALKING));
        return n;
    }
};

test "crew: one of a pack drives the prey while the others lie in wait on its far side, then join in" {
    var c = try Crew.init();
    defer c.p.deinit();
    // The oldest drives. They all came from one side.
    try equal(0, (try c.drive()).?);
    try expect(c.lying() == 3);
    for (1..4) |i| try expect(c.apart(0, i) > 1.5);
    var joined: usize = 0;
    for (0..450) |_| {
        _ = try run(c.herd(), 1);
        joined = 0;
        for (c.rows[1..]) |row| {
            const d = c.herd().kernel.dinoRow(row);
            joined += @intFromBool(d.state == an.DS.DS_HUNT and !d.has(sp.STALKING));
        }
        if (joined == 3) break;
    }
    try equal(3, joined);
}

test "crew: those that lie in wait don't stay down when they lose the driver" {
    var c = try Crew.init();
    defer c.p.deinit();
    _ = (try c.drive()).?;
    const b = c.herd();
    const target = hunting.lookup(b, c.prey, false, hunting.any).?;
    const lone = b.kernel.dinoRow(c.rows[1]);
    try expect(stalking.waits(b, lone, target));
    try expect(@import("dino_damage.zig").hurt(b, c.rows[0], 1e6, null));
    try expect(!stalking.waits(b, lone, target));
    // The next one takes over the drive.
    var going = false;
    for (0..1200) |_| {
        _ = try run(b, 1);
        for (c.rows[1..]) |row| {
            const d = b.kernel.dinoRow(row);
            going = going or (d.state == an.DS.DS_HUNT and !d.has(sp.STALKING));
        }
        if (going) break;
    }
    try expect(going);
}

test "crew: nobody lies and watches while the driver fights prey that stands or is cornered" {
    var c = try Crew.init();
    defer c.p.deinit();
    _ = (try c.drive()).?;
    const b = c.herd();
    const f = b.kernel.dinoRow(c.prey);
    const lead = b.kernel.dinoRow(c.rows[0]);
    lead.x = f.x;
    lead.z = f.z - 3.5;
    lead.heading = 0;
    f.heading = 0;
    f.speed = 0;
    b.kernel.buildIndex();
    for ([_]f64{ an.DS.DS_DEFEND, an.DS.DS_FLEE, an.DS.DS_WATCH }) |doing| {
        f.state = doing;
        const target = hunting.lookup(b, c.prey, false, hunting.any).?;
        for (c.rows[1..]) |row| try expect(!stalking.waits(b, b.kernel.dinoRow(row), target));
    }
    // Behind a big animal the driver has it in its jaws from farther off.
    f.heading = 0;
    lead.z = f.z - 5;
    lead.heading = 0;
    b.kernel.buildIndex();
    try expect(@import("bite.zig").inReach(b, lead, &b.plans[c.rows[0]], c.prey, false));
    f.state = an.DS.DS_FLEE;
    const cornered = hunting.lookup(b, c.prey, false, hunting.any).?;
    for (c.rows[1..]) |row| try expect(!stalking.waits(b, b.kernel.dinoRow(row), cornered));
    // Before it gets that near they stay down.
    lead.z = f.z - 14;
    b.kernel.buildIndex();
    const target = hunting.lookup(b, c.prey, false, hunting.any).?;
    try expect(stalking.waits(b, b.kernel.dinoRow(c.rows[1]), target));
}

test "crew: a drive goes on the same after a save in the middle of it" {
    defer park.world.shutdown();
    var bytes: [3]std.Io.Writer.Allocating = undefined;
    for (&bytes) |*out| out.* = .init(testing.allocator);
    defer for (&bytes) |*out| out.deinit();
    var tick: u64 = 0;
    const seed = 876;
    {
        var c = try Crew.init();
        defer c.p.deinit();
        _ = (try c.drive()).?;
        try expect(c.lying() == 3);
        try c.herd().writeState(&bytes[0].writer);
        tick = park.world.get().tick;
        park.world.get().seed = seed;
        c.herd().ecology.species = c.p.s.catalog.?.data().species;
        _ = try run(c.herd(), 200);
        try c.herd().writeState(&bytes[1].writer);
    }
    var catalog = try @import("../../integration/catalog.zig").Catalog.defaults(testing.allocator);
    defer catalog.deinit();
    const m = try fixture.habitat(128);
    m.water_level = -1;
    for (0..128) |z| _ = m.setCell(@intCast(z * 128 + 6), map.WATER, 0, 0, 0, false);
    park.world.get().tick = tick;
    var b = try Batch.restore(bytes[0].written());
    defer b.deinit();
    b.ecology.species = catalog.data().species;
    _ = try run(&b, 200);
    try b.writeState(&bytes[2].writer);
    try testing.expectEqualSlices(u8, bytes[1].written(), bytes[2].written());
}
