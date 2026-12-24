//! The decision fixtures use authored species and real land movement.
//! Give a voluntary activity several deterministic decisions to start,
//! then let the normal 15 Hz loop drive both animals through the encounter.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const Catalog = @import("../../integration/catalog.zig").Catalog;
const clock = @import("../../integration/clock.zig");
const ai = @import("behavior.zig");
const Batch = @import("dinos.zig").DinoBatch;
const fixture = @import("behavior_test.zig");
const side = fixture.side;
const run = fixture.run;
const Kind = @import("ecology.zig").SpeciesId;
const leisure = @import("leisure.zig");
const herd = @import("herd.zig");

/// A guard in reach starts a strike. Its blow lands a third of the way
/// into the move, on the animal's own step (Strike.dinoTick).
fn land(turn: *ai.Turn, id: usize) !void {
    const strike = @import("strike.zig");
    try equal(.strike, turn.batch.plans[id].wild.manual.action);
    turn.batch.kernel.buildIndex();
    try strike.dinoTick(turn, id, strike.period(turn.batch, id) * (strike.impact + 0.01));
}

/// It has come round to the other already.
fn aimAt(d: *an.Dino, other: *const an.Dino) void {
    d.heading = std.math.atan2(other.x - d.x, other.z - d.z);
}

const Pen = struct {
    b: Batch,
    data: Catalog,

    fn init() !Pen {
        var catalog = try Catalog.defaults(t.allocator);
        errdefer catalog.deinit();
        var batch = try Batch.empty(&.{});
        batch.ecology.species = catalog.data().species;
        batch.kernel.tune.Dinosaur_STALK_SEEN = 0.55;
        batch.kernel.tune.Dinosaur_STALK_PACE = 0.85;
        batch.kernel.kinds[sp.GOAT] = .{ .walk = 1, .run = 3.5, .mature = 3, .alarm = 14 };
        park.world.get().tick = 90;
        return .{ .b = batch, .data = catalog };
    }

    fn deinit(self: *Pen) void {
        self.b.deinit();
        self.data.deinit();
    }

    fn add(self: *Pen, kind: Kind, x: i32, z: i32) !usize {
        const index = try @import("hatch.zig").speciesIndex(self.data.data(), @tagName(kind));
        const def = self.b.ecology.species[index];
        var d = fixture.at(x, z);
        d.number = @floatFromInt(self.b.slots + 1);
        d.flags = if (def.attack > 0) sp.CARNIVORE else 0;
        d.armed = if (def.defense >= 18) 1 else 0;
        d.girth = def.bulk;
        d.grow = 5;
        return self.b.add(d, .{ .attack = def.attack, .food_kg = def.food, .mass_kg = def.mass, .wild = .{
            .species = @intCast(index),
            .kind = kind,
        } });
    }

    fn actor(self: *Pen, turn: *ai.Turn, i: usize) ai.Routine {
        const tick = park.world.get().tick;
        self.b.begin(tick, clock.TICK);
        turn.* = .{ .batch = &self.b };
        return ai.Routine.init(turn, i, self.b.kernel.dino_region.items[i], tick);
    }

    fn restore(self: *Pen, saved: []const u8, now: u64) !void {
        self.b.deinit();
        park.world.get().tick = now;
        self.b = try Batch.restore(saved);
        self.b.ecology.species = self.data.data().species;
    }
};

test "herd routine: mild thirst follows a drinking companion to the same pond on a separate bank" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    try expect(m.setCell(8 * side + 1, park.map.WATER, 0, 0, 0, false));
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 6, 7);
    const j = try pen.add(.edmontosaurus, 9, 9);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    var friend = ai.Routine.init(&turn, j, a.region, 90);
    a.plan.wild.group_size = 2;
    a.d.thirst = 0.35;
    friend.d.thirst = 0.78;
    try expect(try friend.goDrink(-1, std.math.inf(f64)));
    for (0..32) |_| if (try herd.leisure(&a)) break;
    try equal(ai.State.to_water, ai.state(a.d));
    try expect(@rem(a.plan.goal, side) >= 12 and a.plan.goal != friend.plan.goal);
    try equal(2, (try run(&pen.b, 50 * 15)).drinks);
    try expect(a.d.thirst < 0.15 and friend.d.thirst < 0.15);
}

test "herd routine: one grazer keeps watch while others doze" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 7, 4);
    const j = try pen.add(.edmontosaurus, 9, 6);
    const k = try pen.add(.edmontosaurus, 10, 7);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    ai.pause(&pen.b.plans[j], pen.b.kernel.dinoRow(j), .doze, 20);
    try expect(try leisure.choose(&a));
    try equal(ai.State.watch, ai.state(a.d));
    try expect(a.plan.timer >= 8 and a.plan.timer <= 14);
    var other = ai.Routine.init(&turn, k, a.region, 90);
    _ = try leisure.choose(&other);
    try expect(ai.state(other.d) != .watch);
    _ = try run(&pen.b, 90);
    try equal(ai.State.watch, ai.state(a.d));
}

test "herd routine: wallow at a bank, take a dust bath inland and bask at dawn" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    for ([_]Kind{ .triceratops, .deinonychus, .deinosuchus }) |kind| {
        var pen = try Pen.init();
        defer pen.deinit();
        const i = try pen.add(kind, 9, 8);
        var turn: ai.Turn = undefined;
        var a = pen.actor(&turn, i);
        pen.b.ecology.day_fraction = 0.5;
        pen.b.ecology.storm = true;
        for (0..64) |_| try expect(!try leisure.choose(&a));
        pen.b.ecology.storm = false;
        pen.b.ecology.day_fraction = 0.12;
        for (0..256) |_| if (try leisure.choose(&a)) break;
        const action: ai.State = if (kind == .deinosuchus) .bask else .wallow;
        if (kind != .deinonychus) {
            try equal(ai.State.wander, ai.state(a.d));
            try expect(!a.plan.route.empty());
            var saved = std.Io.Writer.Allocating.init(t.allocator);
            defer saved.deinit();
            try pen.b.writeState(&saved.writer);
            try pen.restore(saved.written(), 90);
            pen.b.ecology.day_fraction = 0.12;
        }
        const p = &pen.b.plans[i];
        const d = pen.b.kernel.dinoRow(i);
        for (0..100) |_| {
            if (ai.state(d) == action) break;
            _ = try run(&pen.b, 1);
        }
        try equal(action, ai.state(d));
        switch (kind) {
            .deinonychus => {
                try equal(.dust, p.routine.errand);
                try expect(p.timer >= 6 and p.timer <= 10 and d.x == 19);
            },
            .triceratops => {
                try equal(.mud, p.routine.errand);
                try equal(8 * side + 13, p.routine.focus);
                try expect(p.timer >= 10 and p.timer <= 18);
            },
            .deinosuchus => {
                try equal(.bask, p.routine.errand);
                try expect(p.timer >= 25 and p.timer <= 45);
            },
            else => unreachable,
        }
        _ = try run(&pen.b, 60);
        try expect(p.wild.ease > 0.45);
    }
}

test "herd routine: a curious grazer comes to the guests but stays inside the fence" {
    defer park.world.shutdown();
    const m = try fixture.habitat(31);
    for (0..31) |z| try expect(m.setEdge(1, @intCast(z * 32 + 13), park.map.FENCE_HIGH));
    var reg = @import("../simulation/entities.zig").Registry.init(t.allocator);
    defer reg.deinit();
    _ = try reg.create(.guest, .{ .x = 9, .z = 13, .visible = false });
    for (0..1500) |_| _ = try reg.create(.guest, .{ .x = 27, .z = 11 });
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 3, 5);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    turn.guests = &reg;
    while (a.plan.wild.temperament(a.d.number) != .watchful) a.d.number += 1;
    for (0..64) |_| {
        _ = try leisure.choose(&a);
        try expect(a.plan.routine.errand != .crowd);
        ai.pause(a.plan, a.d, .idle, 0);
    }
    while (a.plan.wild.temperament(a.d.number) != .curious) a.d.number += 1;
    for (0..64) |_| {
        _ = try leisure.choose(&a);
        if (a.plan.routine.errand == .crowd) break;
        ai.pause(a.plan, a.d, .idle, 0);
    }
    try equal(.crowd, a.plan.routine.errand);
    try equal(5 * 31 + 12, a.plan.goal);
    _ = try run(&pen.b, 165);
    try equal(ai.State.watch, ai.state(a.d));
    try expect(a.d.x >= 23 and a.d.x < 26);
    try equal(.crowd, a.plan.routine.errand);
}

test "herd routine: a curious grazer takes a mild look at guests in a viewing dome" {
    defer park.world.shutdown();
    const m = try fixture.habitat(31);
    for (0..31) |z| try expect(m.setEdge(1, @intCast(z * 32 + 13), park.map.FENCE_HIGH));
    var reg = @import("../simulation/entities.zig").Registry.init(t.allocator);
    defer reg.deinit();
    // The dome hides its guests from the rows. Only the dome spot shows them.
    _ = try reg.create(.guest, .{ .x = 25, .z = 11, .visible = false });
    const domes = [_]@import("../buildings/dome_guests.zig").Spot{.{ .x = 25, .y = 1.8, .z = 11, .dome = 1 }};
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 1, 5);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    turn.guests = &reg;
    turn.domes = &domes;
    while (a.plan.wild.temperament(a.d.number) != .watchful) a.d.number += 1;
    for (0..64) |_| {
        _ = try leisure.choose(&a);
        try expect(a.plan.routine.errand != .crowd);
        ai.pause(a.plan, a.d, .idle, 0);
    }
    while (a.plan.wild.temperament(a.d.number) != .curious) a.d.number += 1;
    var tries: usize = 0;
    while (a.plan.routine.errand != .crowd and tries < 200) : (tries += 1) {
        _ = try leisure.choose(&a);
        if (a.plan.routine.errand != .crowd) ai.pause(a.plan, a.d, .idle, 0);
    }
    try equal(.crowd, a.plan.routine.errand);
    try equal(5 * 31 + 12, a.plan.routine.focus);
    _ = try run(&pen.b, 240);
    try equal(ai.State.watch, ai.state(a.d));
    // Partway over, well short of the glass.
    const gap = an.hyp(a.d.x - 25, a.d.z - 11);
    try expect(gap > 5 and gap < 10);
}

test "herd routine: a ranger patient steps back once and waits until released" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    for (0..side) |z| try expect(m.setEdge(1, @intCast(z * (side + 1) + 2), park.map.FENCE_HIGH));
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.triceratops, 2, 5);
    const p = &pen.b.plans[i];
    const d = pen.b.kernel.dinoRow(i);
    var routes: usize = 0;
    for (0..230) |_| {
        p.ranger_tick = park.world.get().tick + 1;
        routes += (try run(&pen.b, 1)).routes;
    }
    try equal(1, routes);
    try equal(.ranger, p.routine.errand);
    try equal(ai.State.watch, ai.state(d));
    try expect(d.x >= 17 and p.route.empty());
    _ = try run(&pen.b, 10);
    try expect(p.routine.errand != .ranger);
}

test "herd routine: paired play changes runners, rests after the game and skips rain" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 8, 6);
    const j = try pen.add(.edmontosaurus, 9, 6);
    const b = &pen.b;
    for ([_]usize{ i, j }) |id| {
        const d = b.kernel.dinoRow(id);
        d.growth = 0.45;
        d.shown = 0.45;
        d.girth = 0.68;
    }
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    const play = @import("play.zig");
    b.ecology.storm = true;
    for (0..64) |_| try expect(!play.start(&a));
    b.ecology.storm = false;
    for (0..64) |_| if (play.start(&a)) break;
    try expect(a.plan.routine.lead and !b.plans[j].routine.lead);
    try equal(ai.State.play, ai.state(b.kernel.dinoRow(j)));
    try expect(a.plan.timer >= 10 and a.plan.timer <= 16);
    var switched = false;
    var ran = false;
    for (0..245) |_| {
        _ = try run(b, 1);
        switched = switched or b.plans[j].routine.lead;
        ran = ran or a.d.speed > a.d.walk;
    }
    try expect(switched and ran);
    try expect(ai.state(a.d) != .play and ai.state(b.kernel.dinoRow(j)) != .play);
    try expect(a.plan.wild.ease > 0.35 and b.plans[j].wild.ease > 0.35);
    try expect(a.plan.routine.available > park.world.get().tick);
}

test "herd routine: a young hunter practices on a goat without biting" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.allosaurus, 5, 6);
    const b = &pen.b;
    var goat = an.defaultStock();
    goat.number = 17;
    goat.life = 30;
    goat.x = 19;
    goat.z = 13;
    goat.region = @floatFromInt(an.Ground.now().regionOf(goat.x, goat.z));
    const j = try b.stock.add(goat, .{});
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    a.d.growth = 0.5;
    a.d.shown = 0.5;
    for (0..64) |_| if (@import("play.zig").start(&a)) break;
    try equal(0, a.d.target);
    try equal(ai.State.play, ai.state(a.d));
    var chased = false;
    var scared = false;
    for (0..180) |_| {
        _ = try run(b, 1);
        chased = chased or a.d.speed > a.d.walk;
        scared = scared or b.kernel.stockRow(j).scare_t > 0;
        if (ai.state(a.d) != .play) break;
    }
    try expect(chased and scared);
    try equal(1, b.kernel.stockRow(j).health);
    try expect(a.d.target < 0);
    try equal(0, a.plan.wild.kills);
}

test "herd routine: dusk calls, one reply after a checkpoint and a fresh chorus the next day" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.allosaurus, 4, 4);
    const j = try pen.add(.allosaurus, 11, 10);
    const young = try pen.add(.allosaurus, 5, 13);
    const other = try pen.add(.tyrannosaurus, 14, 6);
    const b = &pen.b;
    b.kernel.dinoRow(young).growth = 0.5;
    for ([_]usize{ i, j, young, other }) |id| ai.pause(&b.plans[id], b.kernel.dinoRow(id), .watch, 300);
    const world = park.world.get();
    b.ecology.day_fraction = 0.85;
    _ = try run(b, 240);
    try equal(0, b.plans[i].wild.called);
    b.ecology.day_fraction = 0.9;
    b.plans[j].think = 100;
    for (0..900) |_| {
        _ = try run(b, 1);
        if (b.plans[i].wild.called != 0) break;
    }
    const now = world.tick;
    const answer = b.plans[j].routine.answer_at;
    try equal(now, b.plans[i].wild.called);
    try expect(answer >= now + 23 and answer <= now + 75);
    try equal(0, b.plans[young].routine.answer_at);
    try equal(0, b.plans[other].routine.answer_at);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try b.writeState(&saved.writer);
    try expect(std.mem.find(u8, saved.written(), "ECO5") != null);
    var expected = std.Io.Writer.Allocating.init(t.allocator);
    defer expected.deinit();
    _ = try run(b, 240);
    try equal(now, b.plans[i].wild.called);
    try equal(answer, b.plans[j].wild.called);
    try b.writeState(&expected.writer);
    try pen.restore(saved.written(), now);
    b.ecology.day_fraction = 0.9;
    _ = try run(b, 240);
    var actual = std.Io.Writer.Allocating.init(t.allocator);
    defer actual.deinit();
    try b.writeState(&actual.writer);
    try t.expectEqualSlices(u8, expected.written(), actual.written());
    b.ecology.day += 1;
    _ = try run(b, 900);
    try expect(b.plans[i].wild.called > now and b.plans[j].wild.called > answer);
}

test "herd routine: lightning startles some unarmed grazers but spares guards and sleepers" {
    defer park.world.shutdown();
    _ = try fixture.habitat(55);
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.edmontosaurus, 20, 22);
    const guard = try pen.add(.triceratops, 23, 23);
    const sleeping = try pen.add(.edmontosaurus, 22, 24);
    const hunter = try pen.add(.tyrannosaurus, 42, 42);
    const b = &pen.b;
    var ran: usize = 0;
    var roared: usize = 0;
    for (0..160) |_| {
        for ([_]usize{ i, guard, hunter }) |id| ai.pause(&b.plans[id], b.kernel.dinoRow(id), .watch, 20);
        ai.pause(&b.plans[sleeping], b.kernel.dinoRow(sleeping), .sleep, 30);
        b.ecology.lightning = true;
        _ = try run(b, 1);
        try expect(!b.ecology.lightning);
        try equal(ai.State.watch, ai.state(b.kernel.dinoRow(guard)));
        try equal(ai.State.sleep, ai.state(b.kernel.dinoRow(sleeping)));
        if (ai.state(b.kernel.dinoRow(i)) == .flee) ran += 1;
        if (b.plans[hunter].wild.called == park.world.get().tick) roared += 1;
    }
    try expect(ran > 20 and ran < 65 and roared > 20 and roared < 75);
}

test "herd routine: a pack wins a shared carcass, yields to a rex and returns after it leaves" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const body = try pen.add(.edmontosaurus, 8, 8);
    const b = &pen.b;
    b.kernel.dinoRow(body).flags = sp.DEAD;
    b.plans[body].meat_kg = 1400;
    for ([_]i32{ 6, 7, 8, 9 }) |x| _ = try pen.add(.deinonychus, x, 7);
    const allo = try pen.add(.allosaurus, 9, 9);
    const rex = try pen.add(.tyrannosaurus, 10, 8);
    for (1..rex) |id| {
        const d = b.kernel.dinoRow(id);
        ai.pause(&b.plans[id], d, .eat, 20);
        d.skip = @floatFromInt(body);
        d.hunger = 0.7;
    }
    ai.pause(&b.plans[rex], b.kernel.dinoRow(rex), .watch, 100);
    _ = try run(b, 1);
    try equal(ai.State.yield, ai.state(b.kernel.dinoRow(allo)));
    for (1..allo) |id| try equal(ai.State.eat, ai.state(b.kernel.dinoRow(id)));
    const tyrant = b.kernel.dinoRow(rex);
    ai.pause(&b.plans[rex], tyrant, .eat, 30);
    tyrant.skip = @floatFromInt(body);
    tyrant.hunger = 0.8;
    b.kernel.dinoRow(4).hunger = 0.98;
    for (1..allo) |id| b.plans[id].think = 0;
    _ = try run(b, 1);
    try equal(ai.State.yield, ai.state(b.kernel.dinoRow(1)));
    try equal(ai.State.eat, ai.state(b.kernel.dinoRow(4)));
    const before = b.kernel.dinoRow(1).hunger;
    _ = try run(b, 45);
    try expect(b.kernel.dinoRow(1).hunger >= before and b.kernel.dinoRow(1).shun_t > 0);
    try b.remove(rex);
    _ = try run(b, 240);
    try expect(b.kernel.dinoRow(1).hunger < before and b.kernel.dinoRow(1).shun_t == 0);
}

fn clutch(pen: *Pen, mom: usize, cell: u32) !void {
    try pen.b.ecology.nests.append(park.storage.host.allocator, .{
        .id = 1,
        .cell = cell,
        .species = pen.b.plans[mom].wild.species,
        .count = 3,
        .days = 1,
        .band = 1,
        .mother = 1,
        .sire = 2,
        .genes = @splat(.{}),
    });
    pen.b.ecology.next_nest = 2;
    pen.b.kernel.env.reserve = true;
}

test "herd routine: a hunter returns to an unattended nest, its mate stands guard and drives off a raider" {
    defer park.world.shutdown();
    _ = try fixture.habitat(51);
    var pen = try Pen.init();
    defer pen.deinit();
    const mom = try pen.add(.allosaurus, 12, 15);
    const dad = try pen.add(.allosaurus, 4, 15);
    const thief = try pen.add(.deinonychus, 28, 15);
    const b = &pen.b;
    const father = b.kernel.dinoRow(dad);
    const mother = b.kernel.dinoRow(mom);
    const raptor = b.kernel.dinoRow(thief);
    father.flags = sp.CARNIVORE | sp.MALE;
    raptor.hunger = 0.8;
    try clutch(&pen, mom, 15 * 51 + 27);
    var turn: ai.Turn = undefined;
    var raider = pen.actor(&turn, thief);
    try expect(!try herd.raid(&raider));
    var hen = pen.actor(&turn, mom);
    try expect(try @import("brood.zig").tend(&hen));
    try equal(.patrol, ai.state(mother));
    try equal(15 * 51 + 27, hen.plan.goal);
    ai.pause(hen.plan, mother, .idle, 0);
    father.x = 31;
    hen = pen.actor(&turn, mom);
    try expect(!try @import("brood.zig").tend(&hen));
    mother.x = 1;
    raider = pen.actor(&turn, thief);
    try expect(!try herd.raid(&raider));
    father.x = 5;
    raider = pen.actor(&turn, thief);
    raptor.growth = 0.49;
    try expect(!try herd.raid(&raider));
    raptor.growth = 1;
    try expect(try herd.raid(&raider));
    try equal(.eggs, raider.plan.wild.food);
    // A father arriving during a raid sees the thief at once, even
    // outside the ordinary 14 m charge radius.
    father.x = 31;
    var guard = pen.actor(&turn, dad);
    try expect(try herd.live(&guard, clock.TICK, true));
    try equal(.defend, ai.state(father));
    try expect(try herd.live(&guard, clock.TICK, true));
    try expect(!guard.plan.route.empty());
    father.x = raptor.x - 2;
    aimAt(father, raptor);
    try expect(try herd.live(&guard, clock.TICK, true));
    try land(&turn, dad);
    try expect(raptor.health < 1 and raptor.raid_rest == 480 and raptor.hunt_rest == 25);
    try expect(ai.state(raptor) == .flee);
    try equal(3, b.ecology.nests.items[0].count);
    try expect(!try herd.raid(&raider));
}

/// One deciding step of the herd routine for `id`.
fn decide(pen: *Pen, turn: *ai.Turn, id: usize) !bool {
    var r = pen.actor(turn, id);
    return herd.live(&r, clock.TICK, true);
}

/// Moves the clock to a spell in which animal `i` would, or would not,
/// charge a small carnivore that only passes.
fn temper(b: *Batch, i: usize, foe: usize, wanted: bool) !void {
    const world = park.world.get();
    for (0..64) |_| {
        if (herd.provoked(b, i, foe) == wanted) return;
        world.tick += herd.temper_s * clock.HZ;
    }
    return error.NoSuchSpell;
}

test "herd routine: an unarmed herbivore charges a hunter of its herd from farther off, whatever its temper" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const big = try pen.add(.edmontosaurus, 8, 15);
    const kin = try pen.add(.edmontosaurus, 8, 20);
    const small = try pen.add(.deinonychus, 12, 15);
    const b = &pen.b;
    const grazer = b.kernel.dinoRow(big);
    const raptor = b.kernel.dinoRow(small);
    var turn: ai.Turn = undefined;
    raptor.x = grazer.x + 8;
    try expect(herd.undersized(b, big, small));
    // Passing at 8 m, it is left alone in any temper.
    try temper(b, big, small, true);
    _ = try decide(&pen, &turn, big);
    try expect(ai.state(grazer) != .defend);
    // Hunting one of the herd 10 m away, it is charged in any temper.
    try temper(b, big, small, false);
    ai.pause(&b.plans[big], grazer, .idle, 0);
    raptor.state = an.DS.DS_HUNT;
    raptor.skip = @floatFromInt(kin);
    try expect(try decide(&pen, &turn, big));
    try equal(.defend, ai.state(grazer));
    // Not when its prey is far from this animal.
    b.kernel.dinoRow(kin).z = grazer.z + 40;
    ai.pause(&b.plans[big], grazer, .idle, 0);
    _ = try decide(&pen, &turn, big);
    try expect(ai.state(grazer) != .defend);
}

test "herd routine: a grown herbivore charges a small carnivore instead of fleeing, drives it off and rests" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const big = try pen.add(.triceratops, 8, 15);
    const grazer = try pen.add(.edmontosaurus, 8, 25);
    const small = try pen.add(.deinonychus, 12, 15);
    const b = &pen.b;
    const trike = b.kernel.dinoRow(big);
    const edmonto = b.kernel.dinoRow(grazer);
    const raptor = b.kernel.dinoRow(small);
    // One gore kills a half-grown one (`heft.zig`).
    raptor.growth = 0.9;
    try expect(herd.undersized(b, big, small) and herd.undersized(b, grazer, small));
    var turn: ai.Turn = undefined;
    // A raptor 8 m away, only passing: the Triceratops lets it be.
    try temper(b, big, small, true);
    _ = try decide(&pen, &turn, big);
    try expect(ai.state(trike) != .defend);
    // So it does up close, unless it is in the temper to charge.
    raptor.x = trike.x + 6;
    try temper(b, big, small, false);
    _ = try decide(&pen, &turn, big);
    try expect(ai.state(trike) != .defend);
    try temper(b, big, small, true);
    try expect(try decide(&pen, &turn, big));
    try equal(.defend, ai.state(trike));
    try equal(@as(f64, @floatFromInt(small)), trike.skip);
    // Taken from behind, it has no time to leap clear.
    raptor.x = trike.x + 3;
    raptor.heading = std.math.pi / 2.0;
    aimAt(trike, raptor);
    try expect(try decide(&pen, &turn, big));
    try land(&turn, big);
    try expect(raptor.health < 1 and raptor.hunt_rest == 90);
    try equal(.flee, ai.state(raptor));
    // Driven off: the Triceratops lets it go and rests before charging again.
    try expect(try decide(&pen, &turn, big));
    try equal(.watch, ai.state(trike));
    try equal(herd.cool, trike.fight_cool);
    ai.pause(&b.plans[small], raptor, .idle, 0);
    try expect(!try decide(&pen, &turn, big));
    try expect(ai.state(trike) != .defend);

    // An unarmed Edmontosaurus hunted by the raptor from 16 m stands and
    // watches instead of fleeing, then charges once it is close.
    raptor.x = edmonto.x + 16;
    raptor.z = edmonto.z;
    raptor.state = an.DS.DS_HUNT;
    raptor.skip = @floatFromInt(grazer);
    try expect(try decide(&pen, &turn, grazer));
    try equal(.watch, ai.state(edmonto));
    raptor.x = edmonto.x + 6;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.defend, ai.state(edmonto));
    // A herbivore that is not grown runs as before.
    ai.pause(&b.plans[grazer], edmonto, .idle, 0);
    edmonto.growth = 0.5;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.flee, ai.state(edmonto));
}

test "herd routine: a small carnivore dodges a charge it sees or hears, but not in its sleep or for a big one" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const big = try pen.add(.triceratops, 12, 15);
    const small = try pen.add(.deinonychus, 18, 15);
    const rival = try pen.add(.allosaurus, 18, 25);
    const b = &pen.b;
    const trike = b.kernel.dinoRow(big);
    const raptor = b.kernel.dinoRow(small);
    const contact = trike.girth + raptor.girth + 2;
    const Case = struct { ahead: f64, state: ai.State, turned: bool, runs: bool };
    for ([_]Case{
        // Seen, it waits until the charge is nearly on it.
        .{ .ahead = 3, .state = .idle, .turned = false, .runs = false },
        .{ .ahead = 1, .state = .idle, .turned = false, .runs = true },
        .{ .ahead = 1, .state = .eat, .turned = false, .runs = true },
        // From behind it notices only as the blow is about to fall.
        .{ .ahead = 1, .state = .idle, .turned = true, .runs = false },
        .{ .ahead = -0.2, .state = .idle, .turned = true, .runs = true },
        .{ .ahead = -0.2, .state = .sleep, .turned = false, .runs = false },
    }) |case| {
        raptor.x = trike.x + contact + case.ahead;
        raptor.z = trike.z;
        raptor.heading = if (case.turned) std.math.pi / 2.0 else -std.math.pi / 2.0;
        raptor.hunt_rest = 0;
        raptor.raid_rest = 0;
        raptor.lease = 3;
        ai.pause(&b.plans[small], raptor, case.state, 5);
        b.plans[small].wild.food = if (case.state == .eat) .eggs else .none;
        ai.pause(&b.plans[big], trike, .defend, 14);
        trike.skip = @floatFromInt(small);
        trike.fight_cool = 0;
        b.plans[big].wild.manual = .{};
        var turn: ai.Turn = undefined;
        _ = try decide(&pen, &turn, big);
        try equal(case.runs, ai.state(raptor) == .flee);
        try expect((raptor.hunt_rest > 0) == case.runs);
        try expect((raptor.raid_rest > 0) == (case.state == .eat));
        if (case.runs) try equal(0, raptor.lease);
    }
    // Over the whole charge it gets away unhurt, off to a side.
    raptor.x = trike.x + contact + 3;
    raptor.z = trike.z;
    raptor.heading = -std.math.pi / 2.0;
    raptor.health = 0.9;
    ai.pause(&b.plans[small], raptor, .watch, 20);
    ai.pause(&b.plans[big], trike, .defend, 14);
    trike.skip = @floatFromInt(small);
    trike.fight_cool = 0;
    b.plans[big].wild.manual = .{};
    try temper(b, big, small, true);
    var dodged = false;
    for (0..4 * clock.HZ) |_| {
        _ = try run(b, 1);
        dodged = dodged or ai.state(raptor) == .flee;
    }
    try expect(dodged and raptor.health >= 0.9);
    try expect(an.hyp(raptor.x - trike.x, raptor.z - trike.z) > contact + 2);
    try expect(@abs(raptor.z - trike.z) > 1);
    // An Allosaurus stands its ground.
    const allosaur = b.kernel.dinoRow(rival);
    allosaur.x = trike.x + trike.girth + allosaur.girth + 4;
    allosaur.z = trike.z;
    allosaur.heading = -std.math.pi / 2.0;
    allosaur.state = an.DS.DS_HUNT;
    allosaur.skip = @floatFromInt(big);
    ai.pause(&b.plans[big], trike, .defend, 14);
    trike.skip = @floatFromInt(rival);
    var turn: ai.Turn = undefined;
    _ = try decide(&pen, &turn, big);
    try expect(ai.state(allosaur) != .flee);
}

test "herd routine: a big carnivore is still fled or faced as before, never charged" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const big = try pen.add(.triceratops, 8, 15);
    const grazer = try pen.add(.edmontosaurus, 8, 25);
    const tyrant = try pen.add(.tyrannosaurus, 12, 15);
    const b = &pen.b;
    const trike = b.kernel.dinoRow(big);
    const edmonto = b.kernel.dinoRow(grazer);
    const rex = b.kernel.dinoRow(tyrant);
    try expect(!herd.undersized(b, big, tyrant) and !herd.undersized(b, grazer, tyrant));
    var turn: ai.Turn = undefined;
    // Passing by, 8 m away: no charge. It walks off to a distance.
    try expect(try decide(&pen, &turn, big));
    try equal(.wander, ai.state(trike));
    // Hunting the Triceratops: the guard stands and defends itself.
    rex.state = an.DS.DS_HUNT;
    rex.skip = @floatFromInt(big);
    try expect(try decide(&pen, &turn, big));
    try equal(.defend, ai.state(trike));
    // Hunting the Edmontosaurus: it flees.
    rex.skip = @floatFromInt(grazer);
    rex.x = edmonto.x + 10;
    rex.z = edmonto.z;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.flee, ai.state(edmonto));
}

test "herd routine: a herbivore hunted by a big carnivore flees it, never charging a small one nearby" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const grazer = try pen.add(.edmontosaurus, 8, 25);
    const small = try pen.add(.deinonychus, 8, 22);
    const tyrant = try pen.add(.tyrannosaurus, 14, 25);
    const b = &pen.b;
    const edmonto = b.kernel.dinoRow(grazer);
    const raptor = b.kernel.dinoRow(small);
    const rex = b.kernel.dinoRow(tyrant);
    raptor.growth = 0.5;
    raptor.x = edmonto.x;
    raptor.z = edmonto.z - 6;
    rex.x = edmonto.x + 10;
    rex.z = edmonto.z;
    rex.state = an.DS.DS_HUNT;
    rex.skip = @floatFromInt(grazer);
    try expect(herd.undersized(b, grazer, small) and !herd.undersized(b, grazer, tyrant));
    var turn: ai.Turn = undefined;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.flee, ai.state(edmonto));
    // With the tyrannosaur gone, the raptor alone is charged.
    rex.state = an.DS.DS_IDLE;
    rex.skip = -1;
    rex.x = edmonto.x + 60;
    ai.pause(&b.plans[grazer], edmonto, .idle, 0);
    edmonto.x = raptor.x;
    raptor.z = edmonto.z - 5;
    try temper(b, grazer, small, true);
    try expect(try decide(&pen, &turn, grazer));
    try equal(.defend, ai.state(edmonto));
}

test "herd routine: a hurt or resting herbivore flees a small hunter instead of standing" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const grazer = try pen.add(.edmontosaurus, 8, 25);
    const small = try pen.add(.deinonychus, 14, 25);
    const b = &pen.b;
    const edmonto = b.kernel.dinoRow(grazer);
    const raptor = b.kernel.dinoRow(small);
    raptor.x = edmonto.x + 11;
    raptor.z = edmonto.z;
    raptor.state = an.DS.DS_HUNT;
    raptor.skip = @floatFromInt(grazer);
    try expect(herd.undersized(b, grazer, small));
    var turn: ai.Turn = undefined;
    // Fit and rested: it stands and watches.
    try expect(try decide(&pen, &turn, grazer));
    try equal(.watch, ai.state(edmonto));
    // Crippled: it runs.
    ai.pause(&b.plans[grazer], edmonto, .idle, 0);
    raptor.state = an.DS.DS_HUNT;
    raptor.skip = @floatFromInt(grazer);
    edmonto.health = 0.3;
    raptor.x = edmonto.x + 7;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.flee, ai.state(edmonto));
    // Resting from a defense: it runs too.
    ai.pause(&b.plans[grazer], edmonto, .idle, 0);
    raptor.state = an.DS.DS_HUNT;
    raptor.skip = @floatFromInt(grazer);
    edmonto.health = 1;
    edmonto.fight_cool = herd.cool;
    try expect(try decide(&pen, &turn, grazer));
    try equal(.flee, ai.state(edmonto));
}

test "herd routine: a mother rushes a carnivore at her nest up to two and a half times her mass, and only threatens a bigger one" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const mom = try pen.add(.thescelosaurus, 10, 15);
    const thief = try pen.add(.deinonychus, 16, 15);
    const tyrant = try pen.add(.tyrannosaurus, 30, 30);
    const b = &pen.b;
    const mother = b.kernel.dinoRow(mom);
    const raptor = b.kernel.dinoRow(thief);
    const rex = b.kernel.dinoRow(tyrant);
    // Thescelosaurus is too small to take the initiative away from her nest.
    try expect(!herd.bold(b, mom));
    try clutch(&pen, mom, 15 * 41 + 12);
    var turn: ai.Turn = undefined;
    // A raptor walking 8 m from the clutch: she goes for it.
    try expect(try decide(&pen, &turn, mom));
    try equal(.defend, ai.state(mother));
    try equal(@as(f64, @floatFromInt(thief)), mother.skip);
    raptor.x = mother.x + 2;
    aimAt(mother, raptor);
    try expect(try decide(&pen, &turn, mom));
    try land(&turn, mom);
    try expect(raptor.health < 1);
    // It leaves the nest: she gives up and rests.
    raptor.x = 26 * 2 + 1;
    try expect(try decide(&pen, &turn, mom));
    try equal(.watch, ai.state(mother));
    try equal(herd.cool, mother.fight_cool);
    // Back at the nest within her rest: she only watches it.
    ai.pause(&b.plans[thief], raptor, .idle, 0);
    raptor.x = mother.x + 6;
    _ = try decide(&pen, &turn, mom);
    try expect(ai.state(mother) != .defend);
    mother.fight_cool = 0;
    // Wounded below 40 percent she does not charge.
    mother.health = 0.35;
    _ = try decide(&pen, &turn, mom);
    try expect(ai.state(mother) != .defend);
    mother.health = 1;
    // A tyrannosaur at the nest: far more than two and a half times her
    // mass, so she stands and threatens it instead.
    raptor.x = 2 * 38 + 1;
    raptor.z = 2 * 38 + 1;
    rex.x = mother.x + 6;
    rex.z = mother.z;
    ai.pause(&b.plans[mom], mother, .idle, 0);
    try expect(try decide(&pen, &turn, mom));
    try equal(.watch, ai.state(mother));
}

test "herd routine: an unattended nest loses a single egg after three seconds, including a checkpoint" {
    defer park.world.shutdown();
    _ = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    // Since 2026-12-20 every mother drives off a raptor at her nest, and
    // a grown Edmontosaurus charges one nearby. This clutch's mother is
    // gone and the herd member is far off: the nest is unattended.
    const mom = try pen.add(.edmontosaurus, 0, 16);
    const thief = try pen.add(.deinonychus, 9, 7);
    try clutch(&pen, mom, 7 * side + 9);
    pen.b.ecology.nests.items[0].mother = 99;
    var turn: ai.Turn = undefined;
    var r = pen.actor(&turn, thief);
    r.d.hunger = 0.8;
    r.d.meal = 4;
    try expect(try herd.raid(&r));
    _ = try run(&pen.b, 25);
    try equal(.eat, ai.state(r.d));
    try equal(3, pen.b.ecology.nests.items[0].count);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try pen.b.writeState(&saved.writer);
    try pen.restore(saved.written(), park.world.get().tick);
    const stats = try run(&pen.b, 25);
    try equal(1, stats.meat_meals);
    try equal(2, pen.b.ecology.nests.items[0].count);
    const d = pen.b.kernel.dinoRow(thief);
    try expect(d.hunger > 0.46 and d.hunger < 0.48);
    pen.b.ecology.nests.items[0].cell += 1;
    _ = try run(&pen.b, 1);
    try expect(ai.state(d) != .eat);
}

test "herd routine: a young grazer takes shelter, its guard intercepts the hunter and a raptor breaks off" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const adult = try pen.add(.triceratops, 8, 15);
    const young = try pen.add(.triceratops, 15, 15);
    const hunter = try pen.add(.deinonychus, 19, 15);
    const b = &pen.b;
    const mom = b.kernel.dinoRow(adult);
    const child = b.kernel.dinoRow(young);
    const enemy = b.kernel.dinoRow(hunter);
    child.growth = 0.45;
    enemy.state = an.DS.DS_HUNT;
    enemy.skip = @floatFromInt(young);
    var turn: ai.Turn = undefined;
    var calf = pen.actor(&turn, young);
    try expect(try herd.live(&calf, clock.TICK, true));
    try equal(.flee, ai.state(child));
    try expect(calf.center(calf.plan.goal).x < mom.x);
    var guard = pen.actor(&turn, adult);
    try expect(try herd.live(&guard, clock.TICK, true));
    try equal(.defend, ai.state(mom));
    try expect(try herd.live(&guard, clock.TICK, true));
    const between = guard.center(guard.plan.goal).x;
    try expect(between > child.x and between < enemy.x);
    enemy.x = mom.x + 3;
    aimAt(mom, enemy);
    try expect(try herd.live(&guard, clock.TICK, false));
    try land(&turn, adult);
    try equal(.flee, ai.state(enemy));
    try expect(enemy.health < 1 and enemy.hunt_rest == 90 and enemy.skip < 0);
    try expect(try herd.live(&guard, clock.TICK, false));
    try equal(.watch, ai.state(mom));
    _ = try run(b, 30);
    try expect(enemy.hunt_rest < 90 and enemy.hunt_rest > 87 and ai.state(enemy) != .hunt);
}

test "herd routine: one sentinel sets off mates within 28 meters, farther ones look up, with no echo and no alarm through a sealed fence" {
    defer park.world.shutdown();
    const m = try fixture.habitat(61);
    for (0..61) |x| try expect(m.setEdge(0, @intCast(61 * 20 + x), park.map.FENCE_HIGH));
    var pen = try Pen.init();
    defer pen.deinit();
    const watch = try pen.add(.edmontosaurus, 18, 18);
    const close = try pen.add(.edmontosaurus, 30, 18);
    const far = try pen.add(.edmontosaurus, 32, 18);
    const sealed = try pen.add(.edmontosaurus, 18, 21);
    const hunter = try pen.add(.allosaurus, 7, 18);
    const b = &pen.b;
    b.kernel.dinoRow(hunter).state = an.DS.DS_HUNT;
    b.kernel.dinoRow(hunter).skip = @floatFromInt(watch);
    ai.pause(&b.plans[watch], b.kernel.dinoRow(watch), .watch, 5);
    var turn: ai.Turn = undefined;
    var sentry = pen.actor(&turn, watch);
    try expect(try herd.live(&sentry, clock.TICK, true));
    try equal(.flee, ai.state(sentry.d));
    try equal(.flee, ai.state(b.kernel.dinoRow(close)));
    try equal(.watch, ai.state(b.kernel.dinoRow(far)));
    try equal(.idle, ai.state(b.kernel.dinoRow(sealed)));
    try equal(park.world.get().tick, b.plans[watch].wild.called);
}

test "herd routine: only mature armed grazers spar, alternating pressure without wounds" {
    defer park.world.shutdown();
    _ = try fixture.habitat(31);
    const rivalry = @import("rivalry.zig");
    for ([_]Kind{ .allosaurus, .edmontosaurus, .triceratops }) |kind| {
        var pen = try Pen.init();
        defer pen.deinit();
        const male = try pen.add(kind, 12, 12);
        const female = try pen.add(kind, 15, 12);
        var turn: ai.Turn = undefined;
        var r = pen.actor(&turn, male);
        const b = &pen.b;
        const other = b.kernel.dinoRow(female);
        r.d.flags = @floatFromInt(@as(u32, @intFromFloat(r.d.flags)) | sp.MALE);
        if (kind != .triceratops) {
            for (0..64) |_| try expect(!rivalry.spar(&r, female));
            continue;
        }
        b.kernel.env.reserve = true;
        for (0..64) |_| try expect(!rivalry.spar(&r, female));
        b.kernel.env.reserve = false;
        other.growth = 0.8;
        for (0..64) |_| try expect(!rivalry.spar(&r, female));
        other.growth = 1;
        r.plan.growth.build = 1.4;
        b.plans[female].growth.build = 0.7;
        for (0..64) |_| if (rivalry.spar(&r, female)) break;
        try equal(.spar, ai.state(other));
        try expect(r.plan.timer >= 11 and r.plan.timer <= 16);
        try expect(r.plan.routine.available >= 90 + 60 * clock.HZ and r.plan.routine.available <= 90 + 100 * clock.HZ);
        _ = try run(b, 60);
        const close = other.x - r.d.x;
        _ = try run(b, 24);
        const apart = other.x - r.d.x;
        try expect(close < 3.0 and apart > close + 1.0);
        for (0..170) |_| {
            if (ai.state(r.d) != .spar) break;
            _ = try run(b, 1);
        }
        try equal(1, r.plan.wild.wins);
        try expect(r.plan.wild.called == park.world.get().tick and r.plan.wild.ease > 0.99);
        try equal(.wander, ai.state(other));
        try expect(r.d.health == 1 and other.health == 1 and other.beaten == 0);
    }
}

test "herd routine: a territorial winner takes over the rival band and the loser retreats for two days" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const a = try pen.add(.allosaurus, 13, 15);
    const f = try pen.add(.allosaurus, 15, 15);
    const mate = try pen.add(.allosaurus, 17, 15);
    const b = &pen.b;
    b.kernel.env.reserve = true;
    const first = b.kernel.dinoRow(a);
    const second = b.kernel.dinoRow(f);
    first.flags = sp.CARNIVORE | sp.MALE;
    second.flags = sp.CARNIVORE | sp.MALE;
    second.health = 0.86;
    b.plans[a].wild.band = 1;
    b.plans[f].wild.band = 2;
    b.plans[mate].wild.band = 2;
    const species: u64 = b.plans[a].wild.species;
    try b.ecology.bands.put(park.storage.host.allocator, 1 << 8 | species, .{ .adults = 1, .males = 1, .size = 1 });
    try b.ecology.bands.put(park.storage.host.allocator, 2 << 8 | species, .{ .adults = 2, .males = 1, .size = 2 });
    var turn: ai.Turn = undefined;
    _ = pen.actor(&turn, a);
    @import("rivalry.zig").challenge(b, a);
    try equal(.fight, ai.state(first));
    try equal(.fight, ai.state(second));
    _ = try run(b, 60);
    try expect(first.health < 1 and second.health < 0.86);
    second.health = first.health - 0.23;
    _ = try run(b, 1);
    try equal(1, b.plans[a].wild.wins);
    try equal(2, b.plans[a].wild.band);
    try expect(b.plans[f].wild.band != 2);
    try equal(2, second.beaten);
    try equal(60, first.fight_cool);
    try equal(.flee, ai.state(second));
    try expect(!b.plans[f].route.empty() and second.health > 0);
}

test "herd routine: a hunter drives a rival female off its ground, unhurt and across a save, and leaves the young, a nesting pair and a duel alone" {
    defer park.world.shutdown();
    _ = try fixture.habitat(61);
    var pen = try Pen.init();
    defer pen.deinit();
    const owner = try pen.add(.allosaurus, 15, 30);
    const mate = try pen.add(.allosaurus, 13, 30);
    const rival = try pen.add(.allosaurus, 23, 30);
    const b = &pen.b;
    b.kernel.env.reserve = true;
    b.kernel.dinoRow(owner).flags = sp.CARNIVORE | sp.MALE;
    for ([_]usize{ owner, mate, rival }, [_]u32{ 1, 1, 2 }) |i, group| {
        const w = &b.plans[i].wild;
        w.band = group;
        w.center_x = b.kernel.dinoRow(if (group == 1) owner else rival).x;
        w.center_z = b.kernel.dinoRow(i).z;
        b.plans[i].patrol_post = 100;
    }
    for ([_]usize{ owner, mate }) |i| b.plans[i].wild.group_size = 2;
    const territory = @import("territory.zig");
    const rivalry = @import("rivalry.zig");
    var d = b.kernel.dinoRow(owner);
    var f = b.kernel.dinoRow(rival);
    var turn: ai.Turn = undefined;
    _ = pen.actor(&turn, owner);
    try expect(territory.contested(b, mate) and territory.contested(b, rival));
    // The bigger band owns the ground both live on.
    try expect(territory.trespasses(b, owner, rival) and !territory.trespasses(b, rival, owner));
    try expect(!territory.trespasses(b, owner, mate));
    rivalry.challenge(b, rival);
    try expect(ai.state(f) != .defend);
    f.growth = 0.7;
    rivalry.challenge(b, owner);
    try expect(ai.state(d) != .defend and !territory.contested(b, mate));
    f.growth = 1;
    b.kernel.env.reserve = false;
    try expect(!territory.trespasses(b, owner, rival));
    b.kernel.env.reserve = true;
    // Nor a rival that guards a clutch there, or one its mate is fighting.
    const alloc = park.storage.host.allocator;
    try b.ecology.nests.append(alloc, .{ .id = 1, .cell = 500, .species = b.plans[rival].wild.species, .count = 2, .days = 1, .band = 2, .mother = 3, .sire = 9, .genes = @splat(.{}) });
    try expect(!territory.trespasses(b, owner, rival));
    _ = b.ecology.nests.pop();
    ai.pause(&b.plans[rival], f, .fight, 30);
    rivalry.challenge(b, owner);
    try expect(ai.state(d) != .defend);
    ai.pause(&b.plans[rival], f, .idle, 0);
    rivalry.challenge(b, owner);
    try equal(.defend, ai.state(d));
    const before = an.hyp(f.x - d.x, f.z - d.z);
    var ran = false;
    for (0..12 * clock.HZ) |n| {
        _ = try run(b, 1);
        // A save in the middle of the chase does not call it off.
        if (n == 1) {
            var saved: std.Io.Writer.Allocating = .init(t.allocator);
            defer saved.deinit();
            try b.writeState(&saved.writer);
            try expect(!ran);
            try pen.restore(saved.written(), park.world.get().tick);
            b.kernel.env.reserve = true;
            d = b.kernel.dinoRow(owner);
            f = b.kernel.dinoRow(rival);
        }
        if (ai.state(f) == .flee) ran = true;
        if (ran and ai.state(d) == .watch) break;
    }
    try expect(ran and f.health == 1);
    // Its band has lost its ground, the owner's has not, and the owner stops.
    try equal(-1, b.plans[rival].patrol_post);
    try equal(100, b.plans[mate].patrol_post);
    try equal(.watch, ai.state(d));
    try expect(d.fight_cool > 0);
    _ = try run(b, 3 * clock.HZ);
    try expect(an.hyp(f.x - d.x, f.z - d.z) > before);
}

test "herd routine: the young follow their mother at a distance, even when she stops for food" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const mom = try pen.add(.edmontosaurus, 20, 15);
    _ = try pen.add(.edmontosaurus, 10, 15);
    const young = try pen.add(.edmontosaurus, 7, 15);
    const b = &pen.b;
    b.plans[young].wild.mother = 1;
    var turn: ai.Turn = undefined;
    var calf = pen.actor(&turn, young);
    calf.d.growth = 0.45;
    const mother = b.kernel.dinoRow(mom);
    mother.state = an.DS.DS_EAT;
    try expect(try @import("companions.zig").choose(&calf));
    try equal(.follow, ai.state(calf.d));
    try equal(@as(f64, @floatFromInt(mom)), calf.d.skip);
    try expect(calf.center(calf.plan.goal).x == mother.x - 4);
    try equal(.eat, ai.state(mother));
    // She moves, and the follower rechecks her destination 1.5 s later.
    mother.x += 4;
    try expect(try herd.live(&calf, 1.48, false));
    try expect(calf.center(calf.plan.goal).x == mother.x - 8);
    try expect(try herd.live(&calf, 0.05, false));
    try expect(calf.center(calf.plan.goal).x == mother.x - 4);
    calf.d.x = mother.x - 4;
    calf.plan.route.clear();
    try expect(try herd.live(&calf, clock.TICK, true));
    try equal(.watch, ai.state(calf.d));
    try equal(.eat, ai.state(mother));
}

test "herd routine: a familiar partner answers with eye contact after loading, never after removal" {
    defer park.world.shutdown();
    _ = try fixture.habitat(31);
    var pen = try Pen.init();
    defer pen.deinit();
    const first = try pen.add(.edmontosaurus, 16, 15);
    _ = try pen.add(.edmontosaurus, 16, 13);
    const friend = try pen.add(.edmontosaurus, 19, 15);
    var turn: ai.Turn = undefined;
    var r = pen.actor(&turn, first);
    r.plan.familiar = 3;
    try expect(try @import("companions.zig").choose(&r));
    try equal(.greet, ai.state(pen.b.kernel.dinoRow(friend)));
    try equal(116, pen.b.plans[friend].reply_at);
    _ = try run(&pen.b, 15);
    var saved = std.Io.Writer.Allocating.init(t.allocator);
    defer saved.deinit();
    try pen.b.writeState(&saved.writer);
    try pen.restore(saved.written(), 105);
    _ = try run(&pen.b, 10);
    try equal(0, pen.b.plans[friend].wild.called);
    _ = try run(&pen.b, 1);
    try equal(116, pen.b.plans[friend].wild.called);
    try expect(pen.b.plans[friend].routine.available > 90 + 17 * clock.HZ);
    // They come round to each other in the same greeting.
    _ = try run(&pen.b, 25);
    try equal(.greet, ai.state(pen.b.kernel.dinoRow(first)));
    try expect(ai.facing(pen.b.kernel.dinoRow(first).heading, std.math.pi / 2.0));
    try expect(ai.facing(pen.b.kernel.dinoRow(friend).heading, -std.math.pi / 2.0));
    try pen.restore(saved.written(), 105);
    try pen.b.remove(first);
    const reused = try pen.add(.edmontosaurus, 16, 15);
    try equal(first, reused);
    _ = try run(&pen.b, 15);
    try equal(0, pen.b.plans[friend].wild.called);
    try equal(0, pen.b.plans[friend].reply_at);
    try expect(ai.state(pen.b.kernel.dinoRow(friend)) != .greet);
}

test "herd routine: large animals leave room for both torsos while sparring" {
    defer park.world.shutdown();
    _ = try fixture.habitat(51);
    var pen = try Pen.init();
    defer pen.deinit();
    const a = try pen.add(.brachiosaurus, 15, 20);
    const f = try pen.add(.brachiosaurus, 22, 20);
    var turn: ai.Turn = undefined;
    var r = pen.actor(&turn, a);
    const peer = pen.b.kernel.dinoRow(f);
    const rivalry = @import("rivalry.zig");
    const def = pen.b.ecology.species[r.plan.wild.species];
    for (@import("content").rules.profiles) |pr| {
        if (!std.mem.eql(u8, pr.model, def.model)) continue;
        for ([_]usize{ a, f }) |i| {
            const g = &pen.b.plans[i].growth;
            g.body = pr.body;
            g.resize(pen.b.kernel.dinoRow(i));
        }
    }
    try expect(r.d.trunk_front > 5);
    for (0..64) |_| if (rivalry.spar(&r, f)) break;
    try equal(.spar, ai.state(r.d));
    var closest: f64 = 100;
    for (0..120) |_| {
        _ = try run(&pen.b, 1);
        const gap = an.hyp(r.d.x - peer.x, r.d.z - peer.z);
        closest = @min(closest, gap);
        try expect(gap >= r.d.trunk_front + peer.trunk_front);
    }
    try expect(closest < 13 and peer.health == 1 and r.d.health == 1);
}

test "herd routine: a stalker out of patience triggers a shared rush, and later hunters join at a run" {
    defer park.world.shutdown();
    _ = try fixture.habitat(48);
    var pen = try Pen.init();
    defer pen.deinit();
    const leader = try pen.add(.deinonychus, 3, 8);
    const second = try pen.add(.deinonychus, 5, 8);
    const quarry = try pen.add(.edmontosaurus, 19, 8);
    const other = try pen.add(.deinonychus, 4, 8);
    const b = &pen.b;
    const k = b.kernel;
    var turn: ai.Turn = undefined;
    const a = pen.actor(&turn, leader);
    const hunt = @import("hunting.zig");
    const prey = hunt.lookup(b, quarry, false, a.region).?;
    const d = k.dinoRow(leader);
    const backup = k.dinoRow(second);
    const extra = k.dinoRow(other);
    for ([_]usize{ leader, second }) |i| {
        const f = k.dinoRow(i);
        f.state = an.DS.DS_HUNT;
        prey.choose(f, &b.plans[i]);
        try expect(f.has(sp.STALKING));
    }
    const patience = @import("stalking.zig").of(.deinonychus).patience_s;
    prey.pursue(b, d, a.plan, patience - 0.1);
    try expect(d.has(sp.STALKING) and backup.has(sp.STALKING));
    prey.pursue(b, d, a.plan, 0.2);
    try expect(!d.has(sp.STALKING) and !backup.has(sp.STALKING));
    try equal(0, a.plan.timer);
    extra.state = an.DS.DS_HUNT;
    prey.choose(extra, &b.plans[other]);
    prey.rally(b, extra);
    try expect(!extra.has(sp.STALKING));
}

test "herd routine: a guard turns to watch a threat behind it without snapping, including across a save" {
    defer park.world.shutdown();
    _ = try fixture.habitat(41);
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.triceratops, 20, 20);
    const j = try pen.add(.deinonychus, 21, 12);
    const b = &pen.b;
    b.kernel.env.reserve = true;
    b.kernel.dinoRow(j).state = @backingInt(ai.State.patrol);
    var turn: ai.Turn = undefined;
    var guard = pen.actor(&turn, i);
    guard.d.heading = 0;
    try expect(try herd.live(&guard, clock.TICK, true));
    try equal(ai.State.watch, ai.state(guard.d));
    try equal(0, guard.d.heading);
    try equal(41 * 12 + 21, guard.plan.routine.focus);
    for (0..90) |frame| {
        if (frame == 10) {
            var saved = std.Io.Writer.Allocating.init(t.allocator);
            defer saved.deinit();
            try b.writeState(&saved.writer);
            try pen.restore(saved.written(), 90);
            guard = pen.actor(&turn, i);
            try equal(41 * 12 + 21, guard.plan.routine.focus);
        }
        const before = guard.d.heading;
        _ = try herd.live(&guard, clock.TICK, false);
        if (guard.look) |heading| _ = ai.turnTo(guard.g, guard.d, heading, clock.TICK);
        const turn_angle = park.map.wrapPi(guard.d.heading - before);
        try expect(turn_angle >= 0 and turn_angle <= an.Animals.turnCap(guard.d, true, 0) * clock.TICK + 1e-9);
        try equal(41, guard.d.x);
        try equal(41, guard.d.z);
    }
    try t.expectApproxEqAbs(std.math.atan2(@as(f64, 2), @as(f64, -16)), guard.d.heading, 0.02);
}

test "herd routine: a steep drinking edge is still usable for a sip but never for a mud bath" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.triceratops, 12, 8);
    var turn: ai.Turn = undefined;
    var grazer = pen.actor(&turn, i);
    try expect(grazer.drinkingEdge() >= 0);
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((side + 1) * (side + 1));
    heights.itemsMut()[8 * (side + 1) + 12] = 1.4;
    try expect(m.setHeights(&heights, side, 2));
    grazer.plan.routine.errand = .mud;
    try expect(!leisure.arrive(&grazer));
    try expect(grazer.drinkingEdge() >= 0);
    var goal = park.animals.Animals.BankAsk{ .x = grazer.d.x, .z = grazer.d.z, .region = grazer.region };
    const steep = grazer.turn.batch.kernel.bank(goal);
    try equal(8 * side + 12, steep);
    goal.rest_grade = 0.42;
    const stable = grazer.turn.batch.kernel.bank(goal);
    try expect(stable >= 0 and stable != steep);
    const at = grazer.center(@intCast(stable));
    grazer.d.x = at.x;
    grazer.d.z = at.z;
    try expect(leisure.arrive(&grazer));
    try equal(ai.State.wallow, ai.state(grazer.d));
}

test "herd routine: a dry lip above a pond permits drinking and basking but a wallow needs wet ground" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.triceratops, 12, 8);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    const edge = a.drinkingEdge();
    try expect(edge >= 0);
    var ask = park.animals.Animals.BankAsk{ .x = a.d.x, .z = a.d.z, .region = a.region, .rest_grade = 0.42 };
    m.water_level = -0.26;
    try expect(!a.g.mudBank(a.d.x, a.d.z, edge));
    try expect(a.turn.batch.kernel.bank(ask) >= 0);
    ask.mud = true;
    try equal(-1, a.turn.batch.kernel.bank(ask));
    a.plan.routine.errand = .mud;
    try expect(!leisure.arrive(&a));
    a.plan.routine.errand = .bask;
    try expect(leisure.arrive(&a));
    m.water_level = -0.09;
    try expect(a.turn.batch.kernel.bank(ask) >= 0);
    a.plan.routine.errand = .mud;
    try expect(leisure.arrive(&a));
}

test "herd routine: dust baths need a clearing for the shoulders, without making woodland impassable" {
    defer park.world.shutdown();
    const m = try fixture.exhibit();
    var pen = try Pen.init();
    defer pen.deinit();
    const i = try pen.add(.deinonychus, 9, 8);
    var turn: ai.Turn = undefined;
    var a = pen.actor(&turn, i);
    a.d.heading = 0;
    a.d.trunk_front = 2.1;
    a.d.trunk_back = 0.8;
    a.d.trunk_half = 0.55;
    for ([_]struct { cell: i32, kind: u8 }{
        .{ .cell = 8 * side + 9, .kind = park.map.TREE },
        .{ .cell = 9 * side + 9, .kind = park.map.TREE },
        .{ .cell = 8 * side + 10, .kind = park.map.TREE_GIANT },
    }) |sample| {
        _ = m.setCell(sample.cell, 0, 0, sample.kind, 0, false);
        for (0..256) |_| try expect(!try leisure.choose(&a));
        try expect(m.isWalkable(9, 8));
        _ = m.setCell(sample.cell, 0, 0, 0, 0, false);
    }
    _ = m.setCell(8 * side + 12, 0, 0, park.map.TREE_GIANT, 0, false);
    for (0..256) |_| if (try leisure.choose(&a)) break;
    try equal(.dust, a.plan.routine.errand);
    try equal(ai.State.wallow, ai.state(a.d));
}
