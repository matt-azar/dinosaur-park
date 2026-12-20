//! A played Quetzalcoatlus flies with the helicopter's controls.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const Simulation = @import("../simulation/simulation.zig").Simulation;
const Input = @import("owner.zig").Input;
const played = @import("played_animal.zig");
const flight = @import("played_flight.zig");
const wild = @import("../wildlife/wildlife.zig");
const DS = park.animals.DS;

fn fly(s: *Simulation, i: Input, ticks: usize) !void {
    var input = i;
    // Resent every 8 ticks and held 9, so no tick goes without input.
    input.ticks = 9;
    input.yaw = played.input(s).yaw;
    for (0..ticks) |n| {
        if (n % 8 == 0) {
            input.yaw = played.input(s).yaw;
            try s.submit(.{ .animal = .{ .input = input } });
        }
        try s.step();
    }
}
fn height(s: *const Simulation) f64 {
    const d = played.body(s).?;
    return d.y - park.world.get().map.roadY(d.x, d.z);
}

test "played flight: a Quetzalcoatlus takes off, flies, turns, survives a save, lands and glides down when let go" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    const other = try p.founder("edmontosaurus", 70, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    var s = &p.s;
    const b = &s.population.?.herd;
    try t.expect(flight.canFly(s, h));
    try t.expect(!flight.canFly(s, other));

    // Climb leaps off and flaps up to flying speed, then climbs.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try t.expect(played.canFly(s) and !played.flying(s));
    try fly(s, .{ .lift = 1 }, 60);
    try t.expect(played.flying(s) and height(s) < 4);
    try fly(s, .{ .lift = 1 }, 240);
    try t.expect(played.flying(s) and b.plans[h.index].wild.airborne);
    try t.expect(height(s) > 15);
    // In the air it cannot eat or bite.
    try t.expectError(error.AnimalBusy, s.submit(.{ .animal = .interact }));

    // Forward flies on, a turn turns the view with it.
    const before = played.body(s).?;
    const yaw = played.input(s).yaw;
    try fly(s, .{ .forward = 1 }, 30);
    const after = played.body(s).?;
    try t.expect(std.math.hypot(after.x - before.x, after.z - before.z) > 15);
    // The test island is small for a glider: it is at the east edge by
    // now, so it turns away from it.
    try fly(s, .{ .side = -1 }, 45);
    try t.expect(@abs(park.map.wrapPi(played.input(s).yaw - yaw)) > 0.5);
    try t.expect(@abs(park.map.wrapPi(played.body(s).?.heading - after.heading)) > 0.5);

    // A save made in the air opens in the air.
    try p.reload();
    s = &p.s;
    try t.expect(played.isDinosaur(s, h) and played.flying(s));
    const up = played.body(s).?.y;
    try fly(s, .{ .forward = -1 }, 15);
    try t.expect(played.flying(s) and played.body(s).?.y >= up - 0.01);

    // Descend lands it where it can stand, and it walks again.
    try fly(s, .{ .forward = -1, .lift = -1 }, 300);
    try t.expect(!played.flying(s) and !p.s.population.?.herd.plans[h.index].wild.airborne);
    try t.expect(@abs(height(s)) < 0.05);
    const ground = played.body(s).?;
    try fly(s, .{ .forward = 1 }, 16);
    const walked = played.body(s).?;
    try t.expect(std.math.hypot(walked.x - ground.x, walked.z - ground.z) > 0.05);

    // Handed back in the air, it glides down and the herd has it again.
    try fly(s, .{ .lift = 1 }, 180);
    try t.expect(played.flying(s));
    try s.submit(.{ .animal = .release });
    try t.expect(!played.active(s));
    const plan = &p.s.population.?.herd.plans[h.index];
    try t.expect(plan.wild.airborne and plan.impact.fall == .dive);
    for (0..15 * 20) |_| {
        try s.step();
        if (!plan.wild.airborne) break;
    }
    try t.expect(!plan.wild.airborne);

    // A dart in the air brings it down limp and hands the player back.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, .{ .lift = 1 }, 180);
    try t.expect(played.flying(s));
    p.s.population.?.herd.kernel.dinoRow(h.index).state = DS.DS_SLEEP;
    try s.step();
    try s.step();
    try t.expect(!played.active(s));
    try t.expect(plan.impact.fall == .drop);
}

// Seen in a recording (2026-12-20): held low where it could not land, it
// lost its airspeed and hung in place. It cannot hover, so it glides on
// and still turns until it finds ground to land on.
test "played flight: low over water it cannot land on, it glides on and turns" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, .{ .lift = 1 }, 180);
    try t.expect(played.flying(s));
    const m = &park.world.get().map;
    for (0..128) |z| for (0..128) |x| {
        _ = m.setCell(@intCast(z * 128 + x), park.map.WATER, 0, 0, 0, false);
    };
    m.water_level = 0.6;
    // All the way down onto the water, and on.
    try fly(s, .{ .lift = -1 }, 150);
    try t.expect(played.flying(s));
    const low = played.body(s).?;
    // As low as it can go: the glide keeps 1 m above water, and it flaps
    // just over that.
    try t.expect(low.y < m.water_level + 1.6);
    try fly(s, .{ .lift = -1 }, 30);
    const on = played.body(s).?;
    try t.expect(std.math.hypot(on.x - low.x, on.z - low.z) > 0.8 * 15 * 2);
    try fly(s, .{ .lift = -1, .side = 1 }, 30);
    try t.expect(@abs(park.map.wrapPi(played.body(s).?.heading - on.heading)) > 0.5);
}
