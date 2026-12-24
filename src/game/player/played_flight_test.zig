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

    // Climb leaps off and flaps up to flying speed, then climbs. Matt
    // (2026-12-20): it fell back after the leap and could not take off;
    // now it never touches down again and clears treetops within 4 s.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try t.expect(played.canFly(s) and !played.flying(s));
    var lowest: f64 = 1e9;
    for (0..4) |_| {
        try fly(s, .{ .lift = 1 }, 15);
        if (played.flying(s)) lowest = @min(lowest, height(s));
    }
    try t.expect(played.flying(s) and lowest > 3 and height(s) > 10);
    try fly(s, .{ .lift = 1 }, 240);
    try t.expect(played.flying(s) and b.plans[h.index].wild.airborne);
    try t.expect(height(s) > 15);
    // In the air it cannot eat, and high up it cannot swoop.
    try t.expectError(error.AnimalBusy, s.submit(.{ .animal = .feed }));
    if (height(s) > @import("played_swoop.zig").low) try t.expectError(error.TooHighToSwoop, s.submit(.{ .animal = .interact }));

    // Forward flies on, a turn turns the view with it.
    const before = played.body(s).?;
    const yaw = played.input(s).yaw;
    try fly(s, .{ .forward = 1 }, 30);
    const after = played.body(s).?;
    try t.expect(std.math.hypot(after.x - before.x, after.z - before.z) > 15);
    // The test island is small for a glider: it is at the east edge by
    // now, so it turns away from it.
    try fly(s, .{ .side = -1 }, 44);
    const was = played.input(s).yaw;
    try fly(s, .{ .side = -1 }, 1);
    try t.expect(@abs(park.map.wrapPi(played.input(s).yaw - yaw)) > 0.5);
    try t.expect(@abs(park.map.wrapPi(played.body(s).?.heading - after.heading)) > 0.5);
    // Matt (2026-12-21): the third-person view panned in steps on turns.
    // Drawn between ticks, the view eases from the last tick's look to
    // this one's, as the body does, instead of jumping once a tick.
    {
        const now = played.input(s).yaw;
        const turned = park.map.wrapPi(now - was);
        try t.expect(@abs(turned) > 0.01);
        try t.expectApproxEqAbs(0, park.map.wrapPi(now - played.turnAhead(s, 0) - was), 1e-9);
        try t.expectApproxEqAbs(turned * 0.5, played.turnAhead(s, 0.5), 1e-9);
        try t.expectEqual(@as(f64, 0), played.turnAhead(s, 1));
    }

    // A save made in the air opens in the air.
    try p.reload();
    s = &p.s;
    try t.expect(played.isDinosaur(s, h) and played.flying(s));
    const up = played.body(s).?.y;
    try fly(s, .{ .forward = -1 }, 15);
    try t.expect(played.flying(s) and played.body(s).?.y >= up - 0.01);

    // Descend lands it where it can stand, and it walks again.
    // It climbs well now, so it spirals down to stay over the small island.
    try fly(s, .{ .forward = -1, .lift = -1, .side = 0.7 }, 600);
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
    // Rested first, for the last flight used up its stamina.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    plan.spent = 0;
    try s.step();
    try fly(s, .{ .lift = 1 }, 180);
    try t.expect(played.flying(s));
    p.s.population.?.herd.kernel.dinoRow(h.index).state = DS.DS_SLEEP;
    try s.step();
    try s.step();
    try t.expect(!played.active(s));
    try t.expect(plan.impact.fall == .drop);
}

test "played flight: flapping tires it, a glide costs nothing and the ground restores it quickly" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    var s = &p.s;
    var plan = &s.population.?.herd.plans[h.index];
    plan.fatigue = 0;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });

    // The climb-out costs about a third. Held on, Climb wears it out in
    // about half a minute, and tired wings cannot hold it up.
    try fly(s, .{ .lift = 1, .side = 0.4 }, 6 * 15);
    try t.expect(plan.spent > 0.2 and plan.spent < 0.5);
    var seconds: usize = 6;
    while (played.body(s).?.vigor.?.stamina > 0.1 and seconds < 200) : (seconds += 1) try fly(s, .{ .lift = 1, .side = 0.4 }, 15);
    try t.expect(seconds > 20 and seconds < 50);
    const top = played.body(s).?.y;
    try fly(s, .{ .lift = 1, .side = 0.4 }, 40 * 15);
    try t.expect(played.flying(s) and played.body(s).?.y < top - 5);

    // A glide gives a little back. The save keeps it.
    var before = plan.spent;
    try fly(s, .{ .side = 0.4 }, 15);
    try t.expect(plan.spent < before);
    before = plan.spent;
    try p.reload();
    s = &p.s;
    plan = &s.population.?.herd.plans[h.index];
    try t.expectEqual(before, plan.spent);

    // Down, it cannot take off until it has its breath back.
    for (0..60) |_| if (played.flying(s)) try fly(s, .{ .forward = -1, .lift = -1, .side = 0.7 }, 15);
    try t.expect(!played.flying(s) and !played.canFly(s));
    before = plan.spent;
    try fly(s, .{}, 10 * 15);
    try t.expect(plan.spent < before - 0.3 and played.canFly(s));
    try fly(s, .{}, 25 * 15);
    try t.expectEqual(0, plan.spent);
}

// Matt (2026-12-22): "It's currently too easy to fly indefinitely as a
// quetzalcoatlus". Holding Climb with no stamina it skimmed the ground
// forever, and flapping in turn with gliding kept it up for 8 minutes.
test "played flight: neither holding Climb nor flapping in turn keeps it up in still air" {
    // Climb always, then below 8 m until 16, then every other second.
    for ([_]enum { always, low, pulse }{ .always, .low, .pulse }) |way| {
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder("quetzalcoatlus", 60, 60, false);
        try p.census();
        p.s.progress.mode = .sandbox;
        wild.prepare(&p.s);
        const s = &p.s;
        const b = &s.population.?.herd;
        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        // The first minutes of the day, before the sun makes thermals.
        try t.expect(b.ecology.day_fraction < 0.05);
        var up = true;
        var seconds: usize = 0;
        while (seconds < 180) : (seconds += 1) {
            up = switch (way) {
                .always => true,
                .low => if (seconds < 12 or height(s) < 8) true else if (height(s) > 16) false else up,
                .pulse => seconds < 12 or seconds % 2 == 0,
            };
            try fly(s, .{ .lift = if (up) 1 else 0, .forward = -0.4, .side = 0.4 }, 15);
            if (!played.flying(s)) break;
        }
        errdefer std.debug.print("{s}: {d} s, day {d}\n", .{ @tagName(way), seconds, b.ecology.day_fraction });
        try t.expect(seconds > 60 and seconds < 150);
        // Down and out of stamina, Climb does nothing until some is back.
        try t.expect(!played.canFly(s));
        const plan = &b.plans[h.index];
        const worn = @import("../dinosaurs/rest.zig").isBlown(b.kernel.dinoRow(h.index));
        try t.expect(worn or way != .always);
        while (worn and plan.spent > 0.72) {
            try fly(s, .{ .lift = 1 }, 1);
            try t.expect(!played.flying(s));
        }
        if (!worn) continue;
        try fly(s, .{ .lift = 1 }, 15);
        try t.expect(played.flying(s));
    }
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
    try fly(s, .{ .lift = 1 }, 60);
    try t.expect(played.flying(s));
    const m = &park.world.get().map;
    for (0..128) |z| for (0..128) |x| {
        _ = m.setCell(@intCast(z * 128 + x), park.map.WATER, 0, 0, 0, false);
    };
    m.water_level = 0.6;
    // All the way down onto the water, and on.
    // It spirals down, to keep clear of the small map's edges.
    for (0..40) |_| {
        try fly(s, .{ .lift = -1, .side = 0.7 }, 15);
        if (played.body(s).?.y < m.water_level + 1.6) break;
    }
    try fly(s, .{ .lift = -1, .side = 0.7 }, 15);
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

// Matt (2026-12-20): thermals, so it can soar as a real glider does.
test "played flight: circling slowly in a midday thermal it climbs without flapping" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const s = &p.s;
    const b = &s.population.?.herd;
    const thermals = @import("../../world/thermals.zig");
    const motor = @import("owner_motor.zig");
    const m = &park.world.get().map;
    // Early afternoon, and a good thermal on the small test island once it
    // has taken off (300 ticks later).
    while (b.ecology.day_fraction < 0.45) try s.step();
    const later = struct {
        fn find(sim: *Simulation, map: *const park.map.Map, ahead: f64) f64 {
            var sky = motor.sky(sim);
            sky.seconds += ahead;
            return if (thermals.at(map, sky, 0, 0)) |th| th.core else 0;
        }
    }.find;
    // A strong thermal ahead, and the animal on the ground and awake.
    const control = @import("../dinosaurs/animal_control.zig");
    while (later(s, m, 20) < 3 or later(s, m, 80) < 3 or !control.controllable(s, h)) {
        // The wait can take days, and this island's water is too shallow to feed it.
        const waiting = b.kernel.dinoRow(h.index);
        try t.expect(!waiting.has(park.spatial.DEAD));
        waiting.hunger = 0;
        b.plans[h.index].fatigue = 0;
        if (b.kernel.dinoRow(h.index).state == DS.DS_SLEEP) b.kernel.dinoRow(h.index).state = DS.DS_IDLE;
        try s.step();
    }
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, .{ .lift = 1 }, 300);
    try t.expect(played.flying(s));
    // Into it, 40 m up, circling.
    const th = thermals.at(m, motor.sky(s), 0, 0) orelse return error.NoThermal;
    const d = b.kernel.dinoRow(h.index);
    // Turning left at this bank it circles about 65 m out, around the core.
    d.x = th.x + 65;
    d.z = th.z;
    d.y = m.groundY(d.x, d.z) + 40;
    const a = &b.plans[h.index].wild.air;
    a.x = 0;
    a.z = -17;
    a.top = 0;
    d.heading = std.math.pi;
    const start = d.y;
    try t.expect(flight.risingAir(s, h) > 0.5);
    // Two and a half turns. Later its fixed bank drifts it out of the lift.
    try fly(s, .{ .side = -0.6, .forward = -0.6 }, 300);
    try t.expect(played.flying(s));
    try t.expect(played.body(s).?.y > start + 3);
}

// Matt (2026-12-20): near a tree its forward momentum stopped dead. A wing
// flies through tree crowns: low over a wood it keeps its speed.
test "played flight: low over a wood it flies on through the trees" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try fly(s, .{ .lift = 1 }, 30);
    try t.expect(played.flying(s) and height(s) < 9);
    // A wood everywhere but the patch it took off from.
    const m = &park.world.get().map;
    const at = played.body(s).?;
    const here = m.cellOf(at.x, at.z);
    for (0..128) |z| for (0..128) |x| {
        if (@abs(@as(i64, @intCast(x)) - here.x) + @abs(@as(i64, @intCast(z)) - here.z) > 3) m.tree[m.index(@intCast(x), @intCast(z))] = 1;
    };
    try fly(s, .{ .lift = 1 }, 45);
    const on = played.body(s).?;
    try t.expect(played.flying(s));
    try t.expect(std.math.hypot(on.x - at.x, on.z - at.z) > 3 * 12);
    try t.expect(on.speed > 12);
}

// Matt (2026-12-20): C should bring it down fast, not just nose it down.
// It drops steeply, then beats its wings near the ground and lands softly.
test "played flight: Descend drops it fast and it lands softly" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("quetzalcoatlus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    // Up in circles, to stay over the small island.
    try fly(s, .{ .lift = 1, .side = 0.6 }, 300);
    const top = height(s);
    try t.expect(played.flying(s) and top > 40);
    try fly(s, .{ .lift = -1, .side = 0.3 }, 45);
    // It used to sink 4 to 7 m/s: about 12 m in these 3 s.
    try t.expect(top - height(s) > 20);
    var hardest: f64 = 0;
    for (0..300) |_| {
        if (!played.flying(s)) break;
        const sink = -p.s.population.?.herd.plans[h.index].wild.air.top;
        if (height(s) < 1.5) hardest = @max(hardest, sink);
        try fly(s, .{ .lift = -1, .side = 0.3 }, 1);
    }
    try t.expect(!played.flying(s));
    try t.expect(hardest < 5);
}
