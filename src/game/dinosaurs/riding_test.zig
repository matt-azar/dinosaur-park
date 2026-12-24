//! A Deinonychus on the back of bigger prey.
const std = @import("std");
const park = @import("park");
const an = park.animals;
const sp = park.spatial;
const ai = @import("behavior.zig");
const riding = @import("riding.zig");
const control = @import("animal_control.zig");
const damage = @import("dino_damage.zig");
const Hunt = @import("bite_test.zig").Hunt;
const Scene = @import("life_test.zig").Scene;
const fixture = @import("behavior_test.zig");
const t = std.testing;
const expect = t.expect;

/// Runs until the hunter is on its prey's back, or `ticks` are over.
fn mounted(h: *Hunt, ticks: usize) !bool {
    for (0..ticks) |_| {
        _ = try fixture.run(&h.b, 1);
        if (riding.mount(&h.b, 0) != null and h.b.plans[0].timer > riding.leap_s) return true;
    }
    return false;
}

test "riding: a Deinonychus leaps onto bigger prey, bites from its back for seconds and jumps off one that can run" {
    for ([_][]const u8{ "thescelosaurus", "edmontosaurus", "triceratops" }) |name| {
        var h = try Hunt.init("deinonychus", name, 8);
        defer h.deinit();
        const d = h.b.kernel.dinoRow(0);
        const f = h.b.kernel.dinoRow(1);
        try expect(try mounted(&h, 900));
        const start = f.health;
        var ticks: usize = 0;
        while (riding.mount(&h.b, 0) != null) : (ticks += 1) {
            try expect(ticks < 15 * 60);
            // Fresh legs throughout, so it can run when the time is up.
            h.b.plans[1].spent = 0;
            f.health = @max(f.health, 0.6);
            try expect(d.y > f.y + 1);
            try expect(an.hyp(d.x - f.x, d.z - f.z) < 3);
            _ = try fixture.run(&h.b, 1);
        }
        try expect(ticks >= 15 * 3 and ticks <= 15 * 8);
        try expect(f.health < start);
        for (0..15) |_| _ = try fixture.run(&h.b, 1);
        try t.expectApproxEqAbs(an.Ground.now().standY(d.x, d.z), d.y, 0.01);
    }
}

test "riding: it stays on prey too worn out or hurt to run" {
    for ([_]bool{ true, false }) |worn| {
        var h = try Hunt.init("deinonychus", "edmontosaurus", 8);
        defer h.deinit();
        const f = h.b.kernel.dinoRow(1);
        try expect(try mounted(&h, 900));
        for (0..15 * 12) |_| {
            if (worn) {
                h.b.plans[1].spent = 1;
                f.health = 0.9;
            } else f.health = 0.25;
            _ = try fixture.run(&h.b, 1);
            try expect(riding.mount(&h.b, 0) == 1);
        }
        f.health = 0.01;
        for (0..60) |_| _ = try fixture.run(&h.b, 1);
        try expect(f.has(sp.DEAD) and h.b.plans[0].wild.manual.action != .ride);
        try t.expectApproxEqAbs(an.Ground.now().standY(h.b.kernel.dinoRow(0).x, h.b.kernel.dinoRow(0).z), h.b.kernel.dinoRow(0).y, 0.01);
    }
}

test "riding: only a Deinonychus rides, and only what is bigger and low enough" {
    var p = try Scene.init(true);
    defer p.deinit();
    const b = &p.s.population.?.herd;
    const raptor = (try p.founder("deinonychus", 40, 40, false)).index;
    const other = (try p.founder("deinonychus", 42, 40, false)).index;
    const allosaurus = (try p.founder("allosaurus", 50, 40, false)).index;
    const edmontosaurus = (try p.founder("edmontosaurus", 44, 44, false)).index;
    const brachiosaurus = (try p.founder("brachiosaurus", 50, 50, false)).index;
    try expect(riding.fits(b, raptor, edmontosaurus));
    try expect(riding.fits(b, raptor, allosaurus));
    try expect(!riding.fits(b, allosaurus, edmontosaurus));
    try expect(!riding.fits(b, raptor, brachiosaurus));
    b.kernel.dinoRow(brachiosaurus).growth = 0.1;
    try expect(riding.fits(b, raptor, brachiosaurus));
    b.kernel.dinoRow(other).growth = 0.6;
    try expect(!riding.fits(b, raptor, other));
}

test "riding: a played one leaps with its attack, a second press jumps off, and a save keeps the ride" {
    var p = try Scene.init(true);
    defer p.deinit();
    const raptor = try p.founder("deinonychus", 40, 40, false);
    const prey = (try p.founder("edmontosaurus", 41, 40, false)).index;
    try p.census();
    var b = &p.s.population.?.herd;
    var d = b.kernel.dinoRow(raptor.index);
    var f = b.kernel.dinoRow(prey);
    d.x = f.x - 2.5;
    d.z = f.z;
    try control.steer(&p.s, raptor, 0, 0, false, false);
    try expect(try control.strike(&p.s, raptor, 1, 0));
    try expect(riding.mount(b, raptor.index) == prey);
    for (0..20) |_| try p.s.step();
    try expect(riding.mount(b, raptor.index) == prey);
    try p.reload();
    b = &p.s.population.?.herd;
    d = b.kernel.dinoRow(raptor.index);
    f = b.kernel.dinoRow(prey);
    try expect(riding.mount(b, raptor.index) == prey and d.y > f.y + 2);
    try p.s.step();
    try expect(riding.mount(b, raptor.index) == prey);
    // Taking it over or handing it back leaves it where it is.
    control.releaseControl(&p.s, raptor);
    // Steering does not shake it loose. The attack does.
    try control.steer(&p.s, raptor, 1, 0, true, false);
    try expect(riding.mount(b, raptor.index) == prey);
    try expect(try control.strike(&p.s, raptor, 1, 0));
    try expect(riding.mount(b, raptor.index) == null);
    for (0..12) |_| try p.s.step();
    try t.expectEqual(.none, b.plans[raptor.index].wild.manual.action);
    try t.expectApproxEqAbs(an.Ground.now().standY(d.x, d.z), d.y, 0.01);
}

test "riding: a rider that is killed or sedated is on the ground, and prey the player is throws it off" {
    var h = try Hunt.init("deinonychus", "edmontosaurus", 8);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    try expect(try mounted(&h, 900));
    try expect(riding.shake(&h.b, 1));
    try expect(riding.mount(&h.b, 0) == null and h.b.plans[0].wild.manual.action == .ride);
    for (0..10) |_| _ = try fixture.run(&h.b, 1);
    try expect(h.b.plans[0].wild.manual.recovering());
    try expect(try mounted(&h, 900));
    try expect(damage.hurt(&h.b, 0, 1e6, null));
    try t.expectApproxEqAbs(an.Ground.now().standY(d.x, d.z), d.y, 0.01);
}

test "riding: a rider stays behind when its prey is airlifted, and jumps off when something else strikes it" {
    var h = try Hunt.init("deinonychus", "edmontosaurus", 8);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    const f = h.b.kernel.dinoRow(1);
    try expect(try mounted(&h, 900));
    const x = d.x;
    f.x += 12;
    f.px = f.x;
    _ = try fixture.run(&h.b, 1);
    try expect(riding.mount(&h.b, 0) == null and @abs(d.x - x) < 2);
    f.x -= 12;
    f.px = f.x;
    try expect(try mounted(&h, 900));
    try @import("strike.zig").answer(&h.b, 0, false, 1, false, d.x + 3, d.z);
    try expect(riding.mount(&h.b, 0) == null and h.b.plans[0].wild.manual.action == .ride);
}

test "riding: a rider comes ashore on its own side of a fence" {
    var h = try Hunt.init("deinonychus", "edmontosaurus", 8);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    try expect(try mounted(&h, 900));
    const m = &park.world.get().map;
    const c = m.cellOf(d.x, d.z);
    // Water all around it, with a fence north of it and dry ground beyond.
    var z = c.z;
    while (z <= c.z + 3) : (z += 1) {
        var x = c.x - 6;
        while (x <= c.x + 6) : (x += 1) _ = m.setCell(@intCast(m.index(x, z)), park.map.WATER, 0, 0, 0, false);
    }
    var x: i64 = 0;
    while (x < m.n) : (x += 1) try expect(m.setEdge(0, @intCast(c.z * m.n + x), park.map.FENCE_HIGH));
    riding.fall(&h.b, 0);
    const at = m.cellOf(d.x, d.z);
    try expect(m.isWalkable(at.x, at.z) and at.z > c.z);
}

test "riding: one that starves on the back of its prey falls to the ground" {
    var h = try Hunt.init("deinonychus", "edmontosaurus", 8);
    defer h.deinit();
    const d = h.b.kernel.dinoRow(0);
    try expect(try mounted(&h, 900));
    d.health = 0;
    _ = try fixture.run(&h.b, 2);
    try expect(d.has(sp.DEAD));
    try t.expectApproxEqAbs(an.Ground.now().standY(d.x, d.z), d.y, 0.01);
}
