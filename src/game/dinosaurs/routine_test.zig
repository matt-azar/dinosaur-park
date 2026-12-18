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
    try expect(try friend.goDrink(-1));
    for (0..32) |_| if (try herd.leisure(&a)) break;
    try equal(ai.State.to_water, ai.state(a.d));
    try expect(@rem(a.plan.goal, side) >= 12 and a.plan.goal != friend.plan.goal);
    try equal(2, (try run(&pen.b, 180)).drinks);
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
