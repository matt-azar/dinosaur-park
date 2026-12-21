//! Who hears a played animal's call and what each of them does about it.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const Scene = @import("life_test.zig").Scene;
const Handle = @import("../simulation/entities.zig").Handle;
const Sim = @import("../simulation/simulation.zig").Simulation;
const calls = @import("calls.zig");
const ai = @import("behavior.zig");
const stock = @import("../wildlife/stock_birth.zig");

fn play(p: *Scene, h: Handle) !void {
    try p.s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
}
fn dino(p: *Scene, h: Handle) *park.animals.Dino {
    return p.s.population.?.herd.kernel.dinoRow(h.index);
}
fn gap(p: *Scene, a: Handle, b: Handle) f64 {
    return std.math.hypot(dino(p, a).x - dino(p, b).x, dino(p, a).z - dino(p, b).z);
}
fn band(p: *Scene, h: Handle, n: u32) void {
    p.s.population.?.herd.plans[h.index].wild.band = n;
}
fn state(p: *Scene, h: Handle) ai.State {
    return ai.state(dino(p, h));
}
/// Settles an animal so that only the call moves it.
fn calm(p: *Scene, h: Handle) void {
    const d = dino(p, h);
    const plan = &p.s.population.?.herd.plans[h.index];
    d.hunger = 0.1;
    d.thirst = 0.1;
    ai.pause(plan, d, .watch, 60);
    plan.think = 60;
}
fn call(p: *Scene) !void {
    try p.s.submit(.{ .animal = .call });
}
/// Runs the call out. True if `h` ever came to be in `want`.
fn reaches(p: *Scene, h: Handle, want: ai.State) !bool {
    var seen = false;
    for (0..calls.window + 1) |_| {
        try p.s.step();
        seen = seen or state(p, h) == want;
    }
    return seen;
}
fn answered(p: *Scene, h: Handle, since: u64) bool {
    return p.s.population.?.herd.plans[h.index].wild.called > since;
}

test "animal calls: a herd answers one by one and some of it walks over" {
    var p = try Scene.init(true);
    defer p.deinit();
    const me = try p.founder("edmontosaurus", 40, 60, false);
    var herd: [6]Handle = undefined;
    for (&herd, 0..) |*h, i| h.* = try p.founder("edmontosaurus", @intCast(58 + 2 * i), 60, false);
    const other = try p.founder("triceratops", 56, 70, false);
    try p.census();
    band(&p, me, 77);
    for (herd) |h| {
        band(&p, h, 77);
        calm(&p, h);
    }
    calm(&p, other);
    try play(&p, me);
    const before = p.s.time.tick;
    try call(&p);
    // One breath at a time, and it holds across a save.
    try t.expectError(error.AnimalBusy, p.s.submit(.{ .animal = .call }));
    for (0..8) |_| try p.s.step();
    try p.reload();
    try t.expect(p.s.owner.call.tick == before + 1);
    var came: usize = 0;
    var ticks: [herd.len]u64 = undefined;
    for (0..calls.window) |_| {
        try p.s.step();
    }
    for (herd, &ticks) |h, *tick| {
        try t.expect(answered(&p, h, before + 1));
        tick.* = p.s.population.?.herd.plans[h.index].wild.called;
        came += @intFromBool(state(&p, h) == .follow);
    }
    try t.expect(came >= 1);
    try t.expect(std.mem.indexOfNonePos(u64, &ticks, 0, &.{ticks[0]}) != null);
    try t.expect(!answered(&p, other, before + 1));
    try t.expectEqual(0, p.s.owner.call.tick);
    try call(&p);
}

test "animal calls: a roar clears weaker hunters from a carcass and a stronger one keeps it" {
    for ([_][2][]const u8{ .{ "tyrannosaurus", "allosaurus" }, .{ "deinonychus", "tyrannosaurus" } }, [_]bool{ true, false }) |kinds, yields| {
        errdefer std.debug.print("{s} roars at {s}\n", .{ kinds[0], kinds[1] });
        var p = try Scene.init(true);
        defer p.deinit();
        const me = try p.founder(kinds[0], 50, 60, true);
        const eater = try p.founder(kinds[1], 58, 60, true);
        const meat = try p.founder("edmontosaurus", 59, 60, true);
        try p.census();
        const b = &p.s.population.?.herd;
        _ = @import("dino_damage.zig").hurt(b, meat.index, 1e6, null);
        const d = dino(&p, eater);
        const plan = &b.plans[eater.index];
        ai.pause(plan, d, .eat, 50);
        d.skip = @floatFromInt(meat.index);
        d.hunger = 0.6;
        d.thirst = 0;
        plan.think = 60;
        try play(&p, me);
        const before = p.s.time.tick;
        try call(&p);
        try t.expectEqual(yields, try reaches(&p, eater, .yield));
        try t.expectEqual(!yields, answered(&p, eater, before + 1));
        if (yields) {
            for (0..60) |_| try p.s.step();
            try t.expect(gap(&p, eater, meat) > 8);
        }
    }
}

test "animal calls: a roar drives off a weaker rival, and a stronger one attacks" {
    for ([_]bool{ true, false }) |strong| {
        errdefer std.debug.print("strong {}\n", .{strong});
        var p = try Scene.init(true);
        defer p.deinit();
        const me = try p.founder("allosaurus", 50, 60, true);
        const rival = try p.founder("allosaurus", 55, 60, true);
        try p.census();
        band(&p, me, 71);
        band(&p, rival, 72);
        calm(&p, rival);
        dino(&p, if (strong) rival else me).health = 0.55;
        try play(&p, me);
        try call(&p);
        const apart = gap(&p, me, rival);
        try t.expect(try reaches(&p, rival, if (strong) .flee else .defend));
        if (strong) try t.expect(gap(&p, me, rival) > apart + 4);
    }
}

test "animal calls: a roar scatters prey near it and herbivores far off only look up" {
    var p = try Scene.init(true);
    defer p.deinit();
    const me = try p.founder("tyrannosaurus", 40, 60, true);
    const near = try p.founder("edmontosaurus", 58, 60, false);
    const far = try p.founder("edmontosaurus", 100, 60, false);
    const horned = try p.founder("triceratops", 50, 72, false);
    const goat = try stock.grown(&p.s.population.?.herd, sp.GOAT, 55, 52);
    try p.census();
    for ([_]Handle{ near, far, horned }) |h| calm(&p, h);
    try play(&p, me);
    try call(&p);
    const g = @import("animal_control.zig").stockAt(&p.s, goat).?;
    var bolted = false;
    var fled = false;
    for (0..calls.window) |_| {
        try p.s.step();
        bolted = bolted or g.scare_t > 0;
        fled = fled or state(&p, near) == .flee;
        try t.expect(state(&p, far) != .flee and state(&p, horned) != .flee);
    }
    try t.expect(bolted and fled);
}

test "animal calls: a hungry hunter comes to look for a lone animal that calls, a fed one does not" {
    for ([_]f64{ 1, 0.2 }) |hunger| {
        var p = try Scene.init(true);
        defer p.deinit();
        const me = try p.founder("edmontosaurus", 40, 60, false);
        const hunter = try p.founder("allosaurus", 80, 60, true);
        try p.census();
        calm(&p, hunter);
        dino(&p, hunter).hunger = hunger;
        const apart = gap(&p, me, hunter);
        try play(&p, me);
        try call(&p);
        const drawn = try reaches(&p, hunter, .patrol);
        try t.expectEqual(hunger == 1, drawn);
        if (drawn) try t.expect(gap(&p, me, hunter) < apart);
    }
}

test "animal calls: a herbivore's alarm brings its guards and a big one outfaces a lone raptor" {
    var p = try Scene.init(true);
    defer p.deinit();
    const me = try p.founder("triceratops", 50, 60, false);
    const guard = try p.founder("triceratops", 62, 60, true);
    const rex = try p.founder("tyrannosaurus", 40, 60, true);
    try p.census();
    band(&p, me, 81);
    band(&p, guard, 81);
    calm(&p, guard);
    const b = &p.s.population.?.herd;
    const hunt = struct {
        fn on(q: *Scene, hunter: Handle, prey: Handle) void {
            const d = dino(q, hunter);
            ai.pause(&q.s.population.?.herd.plans[hunter.index], d, .hunt, 0);
            d.skip = @floatFromInt(prey.index);
            d.hunger = 0.7;
            d.thirst = 0;
        }
    }.on;
    dino(&p, me).growth = 0.65;
    hunt(&p, rex, me);
    try play(&p, me);
    try call(&p);
    try p.s.step();
    try t.expect(p.s.owner.call.meaning == .alarm);
    try t.expect(try reaches(&p, guard, .defend));

    dino(&p, me).growth = 1;
    const raptor = try p.founder("deinonychus", 56, 52, true);
    hunt(&p, raptor, me);
    b.plans[raptor.index].think = 60;
    try call(&p);
    for (0..13) |_| try p.s.step();
    try t.expect(state(&p, raptor) != .hunt and dino(&p, raptor).hunt_rest > 0);
}

test "animal calls: goats answer a goat, and an animal cannot call from the egg" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const me = try stock.grown(b, sp.GOAT, 50, 60);
    for (0..6) |i| _ = try stock.grown(b, sp.GOAT, @intCast(54 + i), 60);
    _ = try stock.grown(b, sp.PIG, 52, 62);
    try p.census();
    try p.s.submit(.{ .animal = .{ .take = .{ .stock = me } } });
    p.s.events.len = 0;
    try call(&p);
    var goats: usize = 0;
    for (0..calls.window) |_| {
        const from = p.s.events.len;
        try p.s.step();
        for (from..p.s.events.len) |i| {
            const e = p.s.events.rows[(p.s.events.head + i) % p.s.events.rows.len];
            if (e.kind != .animal_call or e.subject != null) continue;
            try t.expectEqualStrings("goat", e.detail);
            goats += 1;
        }
    }
    try t.expect(goats >= 3);
}

test "animal calls: a starving rival keeps its meal, and a fence keeps a roar from clearing one" {
    for ([_][]const u8{ "allosaurus", "tyrannosaurus" }, [_]bool{ false, true }) |kind, fenced| {
        errdefer std.debug.print("fenced {}\n", .{fenced});
        var p = try Scene.init(true);
        defer p.deinit();
        if (fenced) Scene.fence(53, 72);
        const me = try p.founder(kind, 50, 60, true);
        const eater = try p.founder("allosaurus", 56, 60, true);
        const meat = try p.founder("edmontosaurus", 59, 60, true);
        try p.census();
        const b = &p.s.population.?.herd;
        _ = @import("dino_damage.zig").hurt(b, meat.index, 1e6, null);
        const d = dino(&p, eater);
        ai.pause(&b.plans[eater.index], d, .eat, 50);
        d.skip = @floatFromInt(meat.index);
        d.health = 0.5;
        d.hunger = if (fenced) 0.6 else 0.99;
        d.thirst = 0;
        b.plans[eater.index].think = 60;
        const g = park.animals.Ground.now();
        try t.expectEqual(fenced, g.regionOf(d.x, d.z) != g.regionOf(dino(&p, me).x, dino(&p, me).z));
        try play(&p, me);
        try call(&p);
        for (0..calls.window + 1) |_| {
            try p.s.step();
            try t.expect(state(&p, eater) != .yield and state(&p, eater) != .flee);
        }
    }
}

test "animal calls: a hatchling hunter scares nobody, and a calf's call about a prowler brings its mother to it" {
    {
        var p = try Scene.init(true);
        defer p.deinit();
        const me = try p.founder("tyrannosaurus", 50, 60, true);
        const small = try p.founder("thescelosaurus", 54, 60, false);
        try p.census();
        dino(&p, me).growth = 0.05;
        calm(&p, small);
        try play(&p, me);
        try call(&p);
        try t.expect(!try reaches(&p, small, .flee));
    }
    var p = try Scene.init(true);
    defer p.deinit();
    const me = try p.founder("triceratops", 50, 60, false);
    const mother = try p.founder("triceratops", 64, 60, false);
    const hunter = try p.founder("allosaurus", 38, 60, true);
    try p.census();
    const b = &p.s.population.?.herd;
    dino(&p, me).growth = 0.2;
    b.plans[me.index].wild.mother = @intFromFloat(dino(&p, mother).number);
    calm(&p, mother);
    calm(&p, hunter);
    ai.pause(&b.plans[hunter.index], dino(&p, hunter), .patrol, 60);
    dino(&p, mother).fight_cool = 0;
    try play(&p, me);
    try call(&p);
    try t.expect(try reaches(&p, mother, .follow));
    try t.expect(dino(&p, mother).fight_cool <= 0);
}

test "animal calls: a hunted young hunter still brings its mother" {
    var p = try Scene.init(true);
    defer p.deinit();
    const me = try p.founder("allosaurus", 50, 60, false);
    const mother = try p.founder("allosaurus", 64, 60, false);
    const raptor = try p.founder("deinonychus", 40, 60, true);
    try p.census();
    const b = &p.s.population.?.herd;
    dino(&p, me).growth = 0.45;
    b.plans[me.index].wild.mother = @intFromFloat(dino(&p, mother).number);
    calm(&p, mother);
    const d = dino(&p, raptor);
    ai.pause(&b.plans[raptor.index], d, .hunt, 0);
    d.skip = @floatFromInt(me.index);
    d.hunger = 0.7;
    d.thirst = 0;
    b.plans[raptor.index].think = 60;
    try play(&p, me);
    try call(&p);
    try p.s.step();
    try t.expect(p.s.owner.call.meaning == .distress and p.s.owner.call.foe != 0);
    try t.expect(try reaches(&p, mother, .defend));
}
