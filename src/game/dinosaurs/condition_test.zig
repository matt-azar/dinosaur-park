//! Condition follows days of feeding, not one meal, and has its costs.
const std = @import("std");
const park = @import("park");
const t = std.testing;
const an = park.animals;
const condition = @import("condition.zig");
const control = @import("animal_control.zig");
const Scene = @import("life_test.zig").Scene;
const Batch = @import("dinos.zig").DinoBatch;

/// Only the needs and the condition, with the stomach held at `hunger`.
fn pass(b: *Batch, days: f64, hunger: f64) !void {
    const step = 1.0;
    for (0..@intFromFloat(days * b.kernel.tune.Game_DAY_LENGTH / step)) |_| {
        for (b.kernel.d_live, 0..) |live, i| if (live != 0) {
            const d = b.kernel.dinoRow(i);
            d.hunger = hunger;
            d.thirst = 0.1;
            b.kernel.dino_drain.items[i] = condition.drain(&b.plans[i]);
        };
        try control.needs(b, step);
        b.kernel.dinoNeeds(step);
        for (b.kernel.d_live, 0..) |live, i| if (live != 0) condition.step(b, i, step);
    }
}

test "condition: hungry days make an animal thin, and one meal does not mend it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const big = (try p.founder("edmontosaurus", 40, 60, false)).index;
    const played = (try p.founder("edmontosaurus", 46, 60, false)).index;
    const small = (try p.founder("deinonychus", 60, 60, false)).index;
    try p.census();
    const driven = b.kernel.dinoRow(played);
    driven.dflags = @floatFromInt(@as(u32, @intFromFloat(driven.dflags)) | an.DF.DF_CONTROLLED);
    try pass(b, 2, 0.3);
    for ([_]usize{ big, played, small }) |i| try t.expectEqual(1, b.plans[i].flesh);
    try pass(b, 6, 0.75);
    const thin = b.plans[big].flesh;
    try t.expect(thin > 0.2 and thin < 0.5);
    try t.expectApproxEqAbs(thin, b.plans[played].flesh, 0.02);
    // A small body has less to live off.
    try t.expect(b.plans[small].flesh < thin);
    try t.expect(condition.word(&b.plans[big]) != null);
    // One full stomach changes little, a week of them all of it.
    try pass(b, 0.25, 0);
    try t.expect(b.plans[big].flesh < thin + 0.08);
    try pass(b, 7, 0.1);
    try t.expect(b.plans[big].flesh > 0.8 and condition.word(&b.plans[big]) == null);
}

test "condition: an empty stomach kills only once the fat is gone, sooner when thin" {
    try starving(true);
    try starving(false);
}

fn starving(reserve: bool) !void {
    var days: [2]f64 = undefined;
    for ([_]f64{ 1, 0.3 }, &days) |start, *lived| {
        var p = try Scene.init(true);
        defer p.deinit();
        const b = &p.s.population.?.herd;
        const i = (try p.founder("edmontosaurus", 40, 60, false)).index;
        const played = (try p.founder("edmontosaurus", 46, 60, false)).index;
        try p.census();
        b.kernel.env.reserve = reserve;
        const d = b.kernel.dinoRow(i);
        const driven = b.kernel.dinoRow(played);
        driven.dflags = @floatFromInt(@as(u32, @intFromFloat(driven.dflags)) | an.DF.DF_CONTROLLED);
        b.plans[i].flesh = start;
        b.plans[played].flesh = start;
        lived.* = 0;
        while (d.health > 0 and lived.* < 10) : (lived.* += 0.05) try pass(b, 0.05, 1);
        try t.expectApproxEqAbs(d.health, driven.health, 0.02);
    }
    try t.expect(days[0] > 2 and days[0] < 4);
    try t.expect(days[1] > 0.3 and days[1] < 0.5 * days[0]);
}

test "condition: thin mothers lay smaller clutches, and thin animals are frail" {
    var plan: @import("dinos.zig").Plan = .{};
    try t.expectEqual(4, condition.clutch(&plan, 4));
    try t.expectEqual(1, condition.frailty(&plan));
    try t.expectEqual(0, condition.gaunt(&plan));
    plan.flesh = 0.475;
    try t.expectEqual(3, condition.clutch(&plan, 4));
    plan.flesh = 0.2;
    try t.expectEqual(2, condition.clutch(&plan, 4));
    try t.expectEqual(1, condition.clutch(&plan, 1));
    try t.expectEqual(0, condition.vigor(&plan));
    try t.expectEqual(2, condition.frailty(&plan));
}

test "condition: a thin female rests longer between clutches and a starved one waits" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const i = (try p.founder("edmontosaurus", 40, 60, false)).index;
    _ = try p.founder("edmontosaurus", 43, 60, true);
    try p.census();
    var gained: [2]f64 = undefined;
    for ([_]f64{ 1, 0.475 }, &gained) |flesh, *g| {
        b.plans[i].flesh = flesh;
        b.plans[i].wild.breed_days = 1;
        // The same day, because the season sets the pace too.
        p.s.time.tick = 0;
        try p.census();
        try t.expectEqual(.ready, b.plans[i].wild.breeding);
        g.* = b.plans[i].wild.breed_days - 1;
    }
    try t.expectApproxEqRel(0.5 * gained[0], gained[1], 1e-6);
    b.plans[i].flesh = 0.1;
    try p.census();
    try t.expectEqual(.thin, b.plans[i].wild.breeding);
}

test "condition: a save keeps it" {
    var p = try Scene.init(true);
    defer p.deinit();
    const id = (try p.founder("allosaurus", 40, 60, true)).index;
    const other = (try p.founder("allosaurus", 44, 60, false)).index;
    try p.census();
    p.s.population.?.herd.plans[id].flesh = 0.37;
    try p.reload();
    try t.expectEqual(0.37, p.s.population.?.herd.plans[id].flesh);
    try t.expectEqual(1, p.s.population.?.herd.plans[other].flesh);
}
