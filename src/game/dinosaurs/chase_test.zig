//! Hunters run to where their prey is going, and know a lost chase.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const chase = @import("chase.zig");
const rules = @import("content").rules;
const Hunt = @import("bite_test.zig").Hunt;
const fixture = @import("behavior_test.zig");
const t = std.testing;
const expect = t.expect;
const dt = @import("../../integration/clock.zig").TICK;

/// Holds the prey to a straight run, whatever it would rather do.
const Runner = struct {
    x: f64,
    z: f64,
    heading: f64,
    speed: f64,

    fn step(r: *Runner, h: *Hunt) !void {
        r.x += r.speed * @sin(r.heading) * dt;
        r.z += r.speed * @cos(r.heading) * dt;
        const f = h.b.kernel.dinoRow(1);
        f.x = r.x;
        f.z = r.z;
        f.px = f.x;
        f.pz = f.z;
        f.heading = r.heading;
        f.speed = r.speed;
        h.b.kernel.buildIndex();
        _ = try fixture.run(&h.b, 1);
    }
};

test "chase: the aim leads running prey over open ground, less near the jaws and never through a fence" {
    var h = try Hunt.init("allosaurus", "edmontosaurus", 20);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    const region = an.Ground.now().regionOf(d.x, d.z);
    const x = d.x + 20;
    const z = d.z;
    const across = chase.Motion{ .z = 6, .speed = 6 };
    const to = chase.aim(d, region, x, z, 18, across).?;
    // Ahead of it, but short of where a perfect lead would meet it.
    try expect(to[0] == x and to[1] > z + 5 and to[1] < z + 6 * chase.ahead_s);
    const close = chase.aim(d, region, d.x + 8, z, 5, across).?;
    try expect(close[1] - z < 0.5 * (to[1] - z));
    try t.expectEqual(null, chase.aim(d, region, x, z, 2, across));
    try t.expectEqual(null, chase.aim(d, region, x, z, 18, .{}));
    try t.expectEqual(null, chase.aim(d, region, x, z, 60, across));

    const m = &park.world.get().map;
    const row = m.cellOf(x, z).z + 1;
    for (0..@intCast(m.n)) |cx| try expect(m.setEdge(0, row * (m.n + 1) + @as(i64, @intCast(cx)), park.map.FENCE_HIGH));
    if (chase.aim(d, region, x, z, 18, across)) |short| try expect(short[1] < z + 2);
}

test "chase: a hunter cuts the corner to prey that crosses in front of it" {
    var h = try Hunt.init("allosaurus", "edmontosaurus", 26);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    const f = h.b.kernel.dinoRow(1);
    var prey = Runner{ .x = f.x, .z = f.z - 14, .heading = 0, .speed = 5 };
    var led = false;
    var caught = false;
    for (0..150) |_| {
        try prey.step(&h);
        const toward = std.math.atan2(f.x - d.x, f.z - d.z);
        // The prey runs toward greater z, so its lead is at a smaller angle.
        if (an.hyp(f.x - d.x, f.z - d.z) > 12 and park.map.wrapPi(toward - d.heading) > 0.15) led = true;
        if (f.health < 1) caught = true;
        if (caught) break;
    }
    try expect(led and caught);
}

test "chase: a hunter soon gives up on prey that outruns it, and keeps on while it is about to catch up" {
    for ([_]f64{ 14, 5 }) |pace| {
        var h = try Hunt.init("allosaurus", "edmontosaurus", 14);
        defer h.deinit();
        const d = h.b.kernel.dinoRow(0);
        const f = h.b.kernel.dinoRow(1);
        const p = &h.b.plans[0];
        const winning = pace < d.run;
        var prey = Runner{ .x = f.x, .z = f.z, .heading = 0.5 * std.math.pi, .speed = 0 };
        d.speed = d.run;
        // Nearly out of patience, but with the prey nearly in its jaws.
        if (winning) p.timer = rules.chase - 1;
        prey.speed = pace;
        var ticks: usize = 0;
        while (ticks < 75) : (ticks += 1) { // 5 s, still on the map
            if (!winning and ticks == 0) p.timer = rules.chase - 4 * 4;
            try prey.step(&h);
            if (f.health < 1 or ai.state(d) != .hunt) break;
        }
        if (winning) {
            try expect(f.health < 1 and d.hunt_rest == 0);
        } else {
            try expect(ai.state(d) == .watch and ticks < 66 and d.skip == -1);
            // Its breath is not spent, so it is ready again before long.
            try expect(d.hunt_rest > 15 and d.hunt_rest < 0.7 * rules.hunt_rest);
        }
    }
}

test "chase: a fence beside its line does not stop a hunter" {
    var h = try Hunt.init("allosaurus", "edmontosaurus", 26);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    const f = h.b.kernel.dinoRow(1);
    const m = &park.world.get().map;
    for (28..34) |z| try expect(m.setEdge(1, @as(i64, @intCast(z)) * (m.n + 1) + 19, park.map.FENCE_HIGH));
    var prey = Runner{ .x = 59, .z = 63, .heading = 0.5 * std.math.pi, .speed = 2 };
    try expect(an.Ground.now().clear(d.x, d.z, prey.x, prey.z) and !chase.open(d, prey.x, prey.z));
    for (0..150) |_| {
        try prey.step(&h);
        try expect(ai.state(d) == .hunt);
        if (f.health < 1) break;
    }
    try expect(f.health < 1);
}
