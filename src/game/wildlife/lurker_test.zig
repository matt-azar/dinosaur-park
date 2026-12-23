//! The ambush from the water, played and by the AI, on a small pond.
const std = @import("std");
const t = std.testing;
const expect = t.expect;
const equal = t.expectEqual;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const lurker = @import("lurker.zig");
const water = @import("wild_water.zig");
const stock = @import("stock_birth.zig");
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const ai = @import("../dinosaurs/behavior.zig");
const strike = @import("../dinosaurs/strike.zig");
const control = @import("../dinosaurs/animal_control.zig");
const clock = @import("../../integration/clock.zig");
const Handle = @import("../simulation/entities.zig").Handle;
const side = 128;

/// Water from x 30 to 44, dry ground from 45 on, in a reserve.
const Pond = struct {
    p: Scene,
    croc: Handle,

    fn init(self: *Pond) !void {
        self.p = try Scene.init(true);
        const m = &park.world.get().map;
        for (32..54) |z| for (30..45) |x| {
            _ = m.setCell(@intCast(z * side + x), park.map.WATER, 0, 0, 0, false);
        };
        // Four meters deep, with a bank a little above the water.
        var ground = park.storage.host.PackedFloat32Array.init();
        defer ground.deinit();
        ground.resize((side + 1) * (side + 1));
        @memset(ground.itemsMut(), 0);
        for (32..55) |z| for (30..45) |x| {
            ground.itemsMut()[z * (side + 1) + x] = -4.5;
        };
        if (!m.setHeights(&ground, side, 2)) return error.BadHeights;
        m.water_level = -0.4;
        self.croc = try self.p.founder("deinosuchus", 46, 43, false);
        try self.p.census();
    }
    fn row(self: *Pond) *an.Dino {
        return self.batch().kernel.dinoRow(self.croc.index);
    }
    fn batch(self: *Pond) *@import("../dinosaurs/dinos.zig").DinoBatch {
        return &self.p.s.population.?.herd;
    }
    fn action(self: *Pond) @TypeOf(self.batch().plans[0].wild.manual.action) {
        return self.batch().plans[self.croc.index].wild.manual.action;
    }
    /// Takes the croc over and puts it afloat, facing the bank.
    fn play(self: *Pond, x: i32) !void {
        const s = &self.p.s;
        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = self.croc } } });
        try s.step();
        const d = self.row();
        const at = park.world.get().map.cellCenter(x, 43);
        d.x, d.z = .{ at.x, at.z };
        d.px, d.pz = .{ at.x, at.z };
        d.y = park.world.get().map.water_level - 1.7;
        d.heading = std.math.pi / 2.0;
        d.hunger, d.thirst = .{ 0.5, 0.2 };
        try self.look(false, 0);
    }
    fn look(self: *Pond, down: bool, forward: f64) !void {
        try self.p.s.submit(.{ .animal = .{ .input = .{ .yaw = std.math.pi / 2.0, .forward = forward, .running = false, .stance = if (down) .crouch else .stand, .ticks = 900 } } });
    }
    fn steps(self: *Pond, n: usize) !void {
        for (0..n) |_| {
            try self.p.s.step();
            // Every moment of it can be saved.
            t.allocator.free(try self.p.s.checkpoint(t.allocator));
        }
    }
};

test "lurker: the sink key takes a played Deinosuchus under, a wake gives it away and the choice survives a save" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    try w.play(38);
    const b = w.batch();
    const i = w.croc.index;
    try w.steps(30);
    try equal(0, lurker.sunk(b, i));
    const high = lurker.exposure(b, i);
    try w.look(true, 0);
    try w.steps(5);
    // It settles, it does not drop.
    try expect(lurker.sunk(b, i) > 0 and lurker.sunk(b, i) < 1);
    try w.steps(25);
    try t.expectApproxEqAbs(1, lurker.sunk(b, i), 1e-6);
    try expect(lurker.hidden(b, i) and lurker.exposure(b, i) < high / 3);
    // The same body at speed raises a wake.
    w.row().speed = 4.5;
    try expect(!lurker.hidden(b, i));
    w.row().speed = 0;
    const copy = try w.p.s.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try w.steps(3);
    try t.expectApproxEqAbs(1, lurker.sunk(b, i), 1e-6);
    try w.look(false, 0);
    try w.steps(20);
    try equal(0, lurker.sunk(b, i));
}

test "lurker: a played Deinosuchus sprints in the water, and on land its slow run soon drops to a walk" {
    const rest = @import("../dinosaurs/rest.zig");
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    try w.play(32);
    const plan = &w.batch().plans[w.croc.index];
    const all_out = struct {
        fn go(pond: *Pond, yaw: f64) !void {
            try pond.p.s.submit(.{ .animal = .{ .input = .{ .yaw = yaw, .forward = 1, .running = true, .sprint = true, .ticks = 900 } } });
        }
    }.go;
    try all_out(&w, std.math.pi / 2.0);
    try w.steps(clock.HZ);
    try expect(lurker.inWater(w.row()) and rest.sprinting(w.row()) and plan.spent > 0);

    const d = w.row();
    const at = park.world.get().map.cellCenter(60, 43);
    d.x, d.z = .{ at.x, at.z };
    d.y = park.world.get().map.roadY(at.x, at.z);
    plan.spent = 0;
    try all_out(&w, 0);
    try w.steps(3 * clock.HZ);
    try expect(!lurker.inWater(d) and !rest.sprinting(d) and d.speed > 1.05 * d.walk);
    try w.steps(12 * clock.HZ);
    try expect(rest.isBlown(d));
    try w.steps(2 * clock.HZ);
    try expect(d.speed < 1.05 * d.walk);
}

test "lurker: a played lunge grips a goat on the bank, drags it in and drowns it, and the meal follows in the water" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    const b = w.batch();
    _ = try stock.grown(b, sp.GOAT, 46, 43);
    try w.play(41);
    const goat = b.kernel.stockRow(0);
    try w.look(true, 0);
    try w.steps(20);
    b.kernel.buildIndex();
    const hit = strike.marked(b, w.croc.index, false, .{}, std.math.pi / 2.0).?;
    try expect(hit.kind() != sp.DINO and hit.row() == 0);
    const kills = b.plans[w.croc.index].wild.kills;
    try w.p.s.submit(.{ .animal = .interact });
    var ticks: usize = 0;
    while (w.action() == .lunge or ticks == 0) : (ticks += 1) {
        try expect(ticks < 60);
        try w.steps(1);
    }
    try equal(.grip, w.action());
    try expect(!goat.has(an.SF.SF_DEAD) and goat.health < 1);
    try equal(.held, b.stock.social[0].manual.action);
    // Backing off it keeps its snout on the goat and both reach the water.
    try w.look(true, -1);
    while (w.action() == .grip) : (ticks += 1) {
        try expect(ticks < 400);
        try w.steps(1);
        try expect(an.hyp(goat.x - w.row().x, goat.z - w.row().z) < 14);
    }
    try expect(goat.has(an.SF.SF_DEAD) and lurker.wetAt(goat.x, goat.z) and lurker.inWater(w.row()));
    try equal(kills + 1, b.plans[w.croc.index].wild.kills);
    // Recovering, it cannot lunge again at once.
    try expect(!lurker.poised(b, w.croc.index));
    try w.look(true, 0);
    try w.steps(20);
    const hunger = w.row().hunger;
    try w.p.s.submit(.{ .animal = .feed });
    try w.steps(20);
    try expect(w.row().hunger < hunger);
}

test "lurker: prey heavier than itself is bitten, not held, and lighter prey tears loose on land in time" {
    try t.expectApproxEqAbs(8, lurker.holds(0.05), 1e-9);
    try expect(lurker.holds(0.5) < lurker.holds(0.2) and lurker.holds(1) >= 1.5 - 1e-9);
    for ([_]struct { name: []const u8, held: bool }{ .{ .name = "triceratops", .held = false }, .{ .name = "edmontosaurus", .held = true } }) |trial| {
        var w: Pond = undefined;
        try w.init();
        defer w.p.deinit();
        const b = w.batch();
        const prey = try w.p.founder(trial.name, 48, 43, false);
        try w.play(41);
        const o = b.kernel.dinoRow(prey.index);
        if (trial.held) o.growth = 0.9;
        // Caught on its way somewhere, which it forgets.
        o.route_n, o.wn = .{ 2, 2 };
        b.kernel.buildIndex();
        try w.p.s.submit(.{ .animal = .interact });
        var held = false;
        var bitten = false;
        var loose = false;
        for (0..400) |_| {
            try w.steps(1);
            if (o.has(sp.DEAD)) break;
            bitten = bitten or o.health < 1;
            if (w.action() == .grip) held = true else if (held) {
                loose = true;
                break;
            }
        }
        try expect(bitten);
        // All of it is a wound, the first bite too.
        try t.expectApproxEqAbs(1 - o.health, b.plans[prey.index].wound.depth, 0.02);
        try equal(trial.held, held);
        if (held) try expect(loose and !o.has(sp.DEAD) and b.plans[prey.index].wild.manual.action != .held);
    }
}

test "lurker: prey runs from a played Deinosuchus it can see and grazes on beside one it cannot" {
    for ([_]bool{ false, true }) |down| {
        var w: Pond = undefined;
        try w.init();
        defer w.p.deinit();
        const b = w.batch();
        const prey = try w.p.founder("thescelosaurus", 48, 43, false);
        try w.play(42);
        const o = b.kernel.dinoRow(prey.index);
        o.hunger, o.thirst = .{ 0.1, 0.1 };
        ai.pause(&b.plans[prey.index], o, .doze, 60);
        const x = o.x;
        try w.look(down, 0);
        // Not the moment it starts to sink.
        if (down) {
            for (0..30) |_| {
                o.x = x + 60;
                try w.steps(1);
            }
            o.x = x;
        }
        ai.pause(&b.plans[prey.index], o, .doze, 60);
        var fled = false;
        for (0..60) |_| {
            try w.steps(1);
            fled = fled or ai.state(o) == .flee;
        }
        try equal(!down, fled);
        // Nor does it see a lunge from under the water coming, however thirsty.
        if (down) for ([_]f64{ 0.1, 0.92 }) |thirst| {
            const d = b.kernel.dinoRow(w.croc.index);
            o.thirst = thirst;
            ai.pause(&b.plans[prey.index], o, .drink, 60);
            b.plans[w.croc.index].wild.manual.action = .lunge;
            d.speed = d.run;
            d.heading = std.math.atan2(o.x - d.x, o.z - d.z);
            try expect(an.rushesAt(d, o.x, o.z));
            b.kernel.buildIndex();
            var turn: ai.Turn = .{ .batch = b };
            var r = ai.Routine.init(&turn, prey.index, an.Ground.now().regionOf(o.x, o.z), 0);
            _ = try @import("../dinosaurs/herd.zig").live(&r, 1.0 / 15.0, true);
            try equal(.drink, ai.state(o));
        };
    }
}

test "lurker: fishing takes the edge off a played one's hunger and a sleeping hunter's prey comes loose" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    const b = w.batch();
    _ = try stock.grown(b, sp.GOAT, 46, 43);
    try w.play(38);
    const d = w.row();
    d.hunger = 0.55;
    try t.expectError(error.NoFoodOrWater, w.p.s.submit(.{ .animal = .feed }));
    d.hunger = 0.9;
    for (0..12) |_| {
        w.p.s.submit(.{ .animal = .feed }) catch break;
        try equal(.fish, w.action());
        try w.steps(36);
    }
    try expect(d.hunger < 0.9 and d.hunger >= lurker.fish_fills - 0.01);
    // Now a grip on the goat, broken off by a dart.
    const at = park.world.get().map.cellCenter(41, 43);
    d.x, d.z = .{ at.x, at.z };
    // The goat kept away from the one it saw fishing. It comes back.
    const goat = b.kernel.stockRow(0);
    const bank = park.world.get().map.cellCenter(46, 43);
    goat.x, goat.z = .{ bank.x, bank.z };
    b.plans[w.croc.index].wild.water.rest = 0;
    b.kernel.buildIndex();
    try w.p.s.submit(.{ .animal = .interact });
    for (0..60) |_| {
        try w.steps(1);
        if (w.action() == .grip) break;
    }
    try equal(.grip, w.action());
    d.state = an.DS.DS_SLEEP;
    try w.steps(12);
    try equal(.none, b.stock.social[0].manual.action);
}

test "lurker: the AI grips from its own ambush, takes the prey under and eats it in the water" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    const b = w.batch();
    const n = try stock.grown(b, sp.PIG, 46, 43);
    _ = n;
    const m = &park.world.get().map;
    const d = w.row();
    const p = &b.plans[w.croc.index];
    const at = m.cellCenter(40, 43);
    ai.pause(p, d, .swim, 0);
    d.x, d.z = .{ at.x, at.z };
    d.y = m.water_level - 1.7;
    d.heading = std.math.pi / 2.0;
    d.hunger = 0.6;
    p.think = 0;
    p.wild.water = .{ .version = b.ecology.survey.revision orelse 0, .bank = 43 * side + 45, .target = 43 * side + 38, .balance = 1 };
    b.kernel.buildIndex();
    var gripped = false;
    var ate = false;
    const pig = b.kernel.stockRow(0);
    for (0..900) |_| {
        try w.steps(1);
        gripped = gripped or p.wild.manual.action == .grip;
        if (pig.has(an.SF.SF_DEAD) and d.hunger < 0.55) {
            ate = true;
            break;
        }
    }
    try expect(gripped and ate and lurker.inWater(d));
}

test "lurker: prey in the shallows is caught, and one already in another's jaws is left alone" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    const b = w.batch();
    const m = &park.world.get().map;
    _ = try stock.grown(b, sp.PIG, 46, 43);
    try w.play(38);
    const pig = b.kernel.stockRow(0);
    const at = m.cellCenter(43, 43);
    pig.x, pig.z = .{ at.x, at.z };
    pig.px, pig.pz = .{ at.x, at.z };
    b.stock.social[0].manual = .{ .action = .held, .remaining = 0.5 };
    b.kernel.buildIndex();
    try expect(lurker.aimed(b, w.croc.index, 1, 0) == null);
    b.stock.social[0].manual = .{};
    try w.p.s.submit(.{ .animal = .interact });
    var ticks: usize = 0;
    while (w.action() == .lunge or ticks == 0) : (ticks += 1) {
        try expect(ticks < 60);
        try w.steps(1);
    }
    try equal(.grip, w.action());
    // Dying of thirst in the jaws it is a body like any other, and saves.
    pig.thirst, pig.health = .{ 1, 1e-6 };
    try w.steps(20);
    try expect(pig.has(an.SF.SF_DEAD) and pig.health >= 0);
}

test "lurker: a lunge aims at where the prey stands now, not where the last step left it" {
    var w: Pond = undefined;
    try w.init();
    defer w.p.deinit();
    const b = w.batch();
    _ = try stock.grown(b, sp.GOAT, 60, 60);
    try w.play(41);
    b.kernel.buildIndex();
    const goat = b.kernel.stockRow(0);
    const at = park.world.get().map.cellCenter(46, 43);
    goat.x, goat.z = .{ at.x, at.z };
    try w.p.s.submit(.{ .animal = .interact });
    try equal(0, w.row().target);
}
