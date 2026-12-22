//! The need for rest: an animal tires, cannot run when winded, drops when
//! spent and sleeps until rested, whether the AI or the player runs it.
const std = @import("std");
const park = @import("park");
const t = std.testing;
const expect = t.expect;
const ai = @import("behavior.zig");
const rest = @import("rest.zig");
const an = park.animals;
const Scene = @import("life_test.zig").Scene;
const run = @import("behavior_test.zig").run;
const played = @import("../player/played_animal.zig");
const HZ = @import("../../integration/clock.zig").HZ;

fn fed(d: *an.Dino) void {
    d.hunger = 0.1;
    d.thirst = 0.1;
}

test "rest: a tired animal beds down before ordinary hunger but not before starving" {
    for ([_]f64{ 0.65, 0.95 }) |hunger| {
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder("edmontosaurus", 60, 60, false);
        try p.census();
        const b = &p.s.population.?.herd;
        b.ecology.day_fraction = 0.15;
        const plan = &b.plans[h.index];
        const d = b.kernel.dinoRow(h.index);
        d.hunger = hunger;
        d.thirst = 0.1;
        plan.fatigue = 0.9;
        plan.think = 0;
        _ = try run(b, 2);
        const lying = ai.state(d) == .doze or ai.state(d) == .to_rest;
        try t.expectEqual(hunger < 0.9, lying);
        try expect(rest.isWinded(d));
    }
}

test "rest: a hungry sleeper gets to its feet before it walks off" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const b = &p.s.population.?.herd;
    b.ecology.day_fraction = 0.15;
    const plan = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    d.hunger = 0.8;
    d.thirst = 0.1;
    plan.fatigue = 0.3;
    ai.pause(plan, d, .doze, 60);
    plan.think = 0;
    _ = try run(b, 3);
    try t.expectEqual(ai.State.idle, ai.state(d));
    const x = d.x;
    const z = d.z;
    _ = try run(b, HZ);
    try t.expectEqual(x, d.x);
    try t.expectEqual(z, d.z);
    _ = try run(b, 2 * HZ);
    try expect(ai.state(d) != .doze and ai.state(d) != .idle);
}

test "rest: a spent animal drops where it stands, sleeps on and gets up rested" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    try p.census();
    const b = &p.s.population.?.herd;
    b.ecology.day_fraction = 0.15;
    const plan = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    d.hunger = 0.95;
    d.thirst = 0.1;
    ai.pause(plan, d, .wander, 0);
    plan.fatigue = 1;
    // A reserve steps an idle animal every third tick.
    _ = try run(b, 3);
    try t.expectEqual(ai.State.doze, ai.state(d));
    // Starving cannot rouse it until it is no longer winded.
    _ = try run(b, 10 * HZ);
    try t.expectEqual(ai.State.doze, ai.state(d));
    fed(d);
    _ = try run(b, 50 * HZ);
    try expect(plan.fatigue < 0.35 and !rest.isWinded(d));
}

test "rest: fleeing and fighting put off the collapse, and water rules it out" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const b = &p.s.population.?.herd;
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, h.index, b.kernel.dino_region.items[h.index], 1);
    r.plan.fatigue = 1;
    for ([_]ai.State{ .flee, .fight, .defend, .eat, .drink }) |state| {
        r.d.state = @floatFromInt(@backingInt(state));
        try expect(!rest.collapse(&r));
    }
    r.d.state = @floatFromInt(@backingInt(ai.State.wander));
    const m = &park.world.get().map;
    const c = m.cellOf(r.d.x, r.d.z);
    try expect(m.setCell(@intCast(m.index(c.x, c.z)), park.map.WATER, 0, 0, 0, false));
    try expect(!rest.collapse(&r));
    try expect(m.setCell(@intCast(m.index(c.x, c.z)), 0, 0, 0, 0, false));
    try expect(rest.collapse(&r));
}

fn forward(s: *@import("../simulation/simulation.zig").Simulation, ticks: usize) !f64 {
    const before = played.body(s).?;
    for (0..ticks) |_| {
        try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = 0.4, .running = true, .ticks = 8 } } });
        try s.step();
    }
    const after = played.body(s).?;
    return std.math.hypot(after.x - before.x, after.z - before.z);
}

test "rest: a played dinosaur tires, slows to a walk, sleeps on B, drops when spent and keeps its rest in a save" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try t.expectError(error.NotTired, s.submit(.{ .animal = .rest }));
    var b = &s.population.?.herd;
    var plan = &b.plans[h.index];
    var d = b.kernel.dinoRow(h.index);
    fed(d);
    const start = plan.fatigue;
    const fresh = try forward(s, 30);
    try expect(plan.fatigue > start and played.body(s).?.vigor.?.rest.? < 1 - start);
    plan.fatigue = 0.9;
    _ = try forward(s, 15);
    const slow = try forward(s, 30);
    try expect(slow > 0.5 and slow < 0.8 * fresh);

    // It lies down on the key. Too tired to be roused at first, then a
    // step wakes it.
    try s.submit(.{ .animal = .rest });
    try expect(played.resting(s));
    try t.expectError(error.TooTiredToWake, s.submit(.{ .animal = .rest }));
    try expect(try forward(s, 15) < 1.5);
    try expect(played.resting(s));
    try p.reload();
    b = &p.s.population.?.herd;
    plan = &b.plans[h.index];
    d = b.kernel.dinoRow(h.index);
    try expect(played.resting(&p.s) and ai.state(d) == .doze);
    for (0..10 * HZ) |_| try p.s.step();
    try expect(plan.fatigue < rest.winded and played.resting(&p.s));
    try expect(try forward(&p.s, HZ) < 0.01);
    try expect(!played.resting(&p.s));
    try expect(try forward(&p.s, 2 * HZ) > 0.5);

    // Spent, it drops by itself and gets up once fully rested by day.
    plan.fatigue = 1;
    try p.s.step();
    try expect(played.resting(&p.s));
    b.kernel.env.dark = false;
    for (0..100 * HZ) |_| {
        fed(d);
        try p.s.step();
        if (!played.resting(&p.s)) break;
    }
    try expect(!played.resting(&p.s) and plan.fatigue < 0.02);

    // A wound wakes it at once.
    plan.fatigue = 0.5;
    try p.s.submit(.{ .animal = .rest });
    try expect(!@import("dino_damage.zig").hurt(b, h.index, 1, null));
    try expect(!played.resting(&p.s));
}

test "rest: a winded hunter sleeps before it hunts, and a parched sleeper wakes" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    _ = try p.founder("thescelosaurus", 72, 60, false);
    try p.census();
    const s = &p.s;
    const b = &s.population.?.herd;
    b.ecology.day_fraction = 0.15;
    const plan = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    d.hunger = 0.75;
    d.thirst = 0.1;
    plan.fatigue = 0.9;
    plan.think = 0;
    _ = try run(b, 2);
    try expect(ai.state(d) == .doze or ai.state(d) == .to_rest);

    s.progress.mode = .sandbox;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    plan.fatigue = 0.8;
    try s.submit(.{ .animal = .rest });
    try s.step();
    try expect(played.resting(s));
    d.thirst = 1;
    for (0..3 * HZ) |_| try s.step();
    try expect(!played.resting(s) and plan.wild.manual.action == .none);
}

test "rest: a sprint is faster than the run and uses up stamina, apart from the need for sleep" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    var b = &s.population.?.herd;
    var plan = &b.plans[h.index];
    var d = b.kernel.dinoRow(h.index);
    fed(d);
    plan.fatigue = 0.5;
    const go = struct {
        fn go(q: *Scene, id: anytype, ticks: usize, sprint: bool) !f64 {
            _ = id;
            for (0..ticks) |_| {
                try q.s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = 0.4, .running = true, .sprint = sprint, .ticks = 8 } } });
                try q.s.step();
            }
            return played.body(&q.s).?.speed;
        }
    }.go;
    const run_speed = try go(&p, h, 5 * HZ, false);
    try t.expectEqual(0, plan.spent);
    const sprint_speed = try go(&p, h, 2 * HZ, true);
    try t.expectApproxEqRel(an.SPRINT, sprint_speed / run_speed, 0.02);
    try t.expectApproxEqAbs(2.0 / rest.sprint_s, plan.spent, 0.02);
    try t.expectEqual(1 - plan.spent, played.body(s).?.vigor.?.stamina);
    try t.expectEqual(1 - plan.fatigue, played.body(s).?.vigor.?.rest.?);

    // A save in the middle of it goes on alike.
    try p.reload();
    b = &p.s.population.?.herd;
    plan = &b.plans[h.index];
    d = b.kernel.dinoRow(h.index);
    try p.s.step();
    try expect(rest.sprinting(d));

    // Out of stamina it still runs. The key does nothing until some is back.
    plan.spent = 1;
    plan.fatigue = 0.5;
    const spent_speed = try go(&p, h, 2 * HZ, true);
    try t.expectApproxEqRel(run_speed, spent_speed, 0.02);
    try expect(rest.isBlown(d) and !rest.isWinded(d) and plan.spent < 1);
    const need = plan.fatigue;
    for (0..12 * HZ) |_| try p.s.step();
    try expect(!rest.isBlown(d) and plan.fatigue >= need);
}

test "rest: every build of dinosaur reaches its full sprint" {
    for ([_][]const u8{ "thescelosaurus", "deinonychus", "allosaurus", "tyrannosaurus", "triceratops", "stegosaurus", "ankylosaurus", "brachiosaurus", "spinosaurus" }) |name| {
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder(name, 60, 60, false);
        try p.census();
        try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        const d = p.s.population.?.herd.kernel.dinoRow(h.index);
        fed(d);
        errdefer std.debug.print("{s}: {d} of {d}\n", .{ name, d.speed, d.run * an.PLAYED_RUN * an.SPRINT });
        var top: f64 = 0;
        for (0..5 * HZ) |_| {
            try p.s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = 0.4, .running = true, .sprint = true, .ticks = 8 } } });
            try p.s.step();
            top = @max(top, d.speed);
        }
        try t.expectApproxEqRel(d.run * an.PLAYED_RUN * an.SPRINT, top, 0.02);
    }
}

test "rest: a dinosaur sprints for its life" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const b = &p.s.population.?.herd;
    const plan = &b.plans[h.index];
    const d = b.kernel.dinoRow(h.index);
    fed(d);
    var turn = ai.Turn{ .batch = b };
    var r = ai.Routine.init(&turn, h.index, b.kernel.dino_region.items[h.index], 1);
    try expect(try @import("herd.zig").fleeFrom(&r, d.x - 6, d.z));
    for (0..HZ) |_| {
        _ = try run(b, 1);
        if (plan.spent > 0) break;
    }
    try expect(rest.sprinting(d) and plan.spent > 0);
}
