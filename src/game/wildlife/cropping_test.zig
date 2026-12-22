//! Grazers keep moving, wherever they live and whoever moves them.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const an = park.animals;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const run = @import("../dinosaurs/behavior_test.zig").run;
const control = @import("../dinosaurs/animal_control.zig");
const stock = @import("stock_birth.zig");
const cropping = @import("cropping.zig");
const Hz = @import("../../integration/clock.zig").HZ;

/// The longest an animal keeps eating within `reach` of one place.
const Watch = struct {
    x: f64 = 0,
    z: f64 = 0,
    s: f64 = 0,
    longest: f64 = 0,
    spots: usize = 0,

    fn see(w: *Watch, x: f64, z: f64, reach: f64, eating: bool) void {
        if (!eating) return;
        if (w.spots == 0 or an.hyp(x - w.x, z - w.z) >= reach) {
            w.* = .{ .x = x, .z = z, .longest = w.longest, .spots = w.spots + 1 };
        }
        w.s += 1.0 / @as(f64, Hz);
        w.longest = @max(w.longest, w.s);
    }
};

test "grazing: hungry herbivores fill up over several spots, and never linger on one" {
    for ([_][]const u8{ "triceratops", "edmontosaurus", "ankylosaurus", "thescelosaurus" }) |name| {
        errdefer std.debug.print("{s}\n", .{name});
        var p = try Scene.init(true);
        defer p.deinit();
        const h = try p.founder(name, 64, 64, true);
        try p.census();
        const b = &p.s.population.?.herd;
        const d = b.kernel.dinoRow(h.index);
        d.hunger = 0.95;
        d.thirst = 0;
        var w = Watch{};
        for (0..90 * Hz) |_| {
            _ = try run(b, 1);
            w.see(d.x, d.z, cropping.dinosaurReach(d), d.state == an.DS.DS_EAT);
            if (d.hunger < 0.15) break;
        }
        try t.expect(d.hunger < 0.15);
        try t.expect(w.spots >= 4 and w.longest < cropping.dinosaur_s + 1.5);
    }
}

test "grazing: a small pen with grass still feeds a dinosaur, a goat and a pig" {
    var p = try Scene.init(true);
    defer p.deinit();
    const s = &p.s;
    Scene.fence(60, 66);
    const h = try p.founder("triceratops", 63, 63, true);
    const b = &s.population.?.herd;
    const goat = try stock.grown(b, sp.GOAT, 61, 61);
    const pig = try stock.grown(b, sp.PIG, 64, 64);
    try p.census();
    b.kernel.dinoRow(h.index).hunger = 0.9;
    for ([_]u32{ goat, pig }) |n| control.stockAt(s, n).?.hunger = 0.9;
    for (0..240 * Hz) |_| {
        b.kernel.dinoRow(h.index).thirst = 0;
        for ([_]u32{ goat, pig }) |n| control.stockAt(s, n).?.thirst = 0;
        try s.step();
    }
    try t.expect(b.kernel.dinoRow(h.index).hunger < 0.6);
    // Unfed it would be over 0.9. Where they happen to wander on worn ground
    // leaves them anywhere from 0.1 to 0.75 (24 starts).
    for ([_]u32{ goat, pig }) |n| try t.expect(control.stockAt(s, n).?.hunger < 0.8);
}

test "grazing: a played dinosaur and goat must step on, and a save remembers the spot" {
    for ([_]bool{ false, true }) |goat| {
        errdefer std.debug.print("goat {}\n", .{goat});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const h = try p.founder("triceratops", 64, 64, true);
        const n = try stock.grown(&s.population.?.herd, sp.GOAT, 70, 64);
        try p.census();
        try s.submit(.{ .animal = .{ .take = if (goat) .{ .stock = n } else .{ .dinosaur = h } } });
        const hunger = struct {
            fn at(q: *Scene, g: bool, i: usize, m: u32) *f64 {
                return if (g) &control.stockAt(&q.s, m).?.hunger else &q.s.population.?.herd.kernel.dinoRow(i).hunger;
            }
        }.at;
        hunger(&p, goat, h.index, n).* = 0.95;
        var bites: usize = 0;
        while (bites < 20) : (bites += 1) {
            s.submit(.{ .animal = .feed }) catch |err| {
                try t.expectEqual(error.NoFoodOrWater, err);
                break;
            };
            for (0..5 * Hz / 2) |_| try s.step();
        }
        try t.expect(bites >= 2 and bites <= 5);
        try p.reload();
        try t.expectError(error.NoFoodOrWater, s.submit(.{ .animal = .feed }));
        // A few steps on there is more.
        for (0..4) |_| {
            try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = 1, .ticks = Hz } } });
            for (0..Hz) |_| try s.step();
        }
        for (0..Hz) |_| try s.step();
        const before = hunger(&p, goat, h.index, n).*;
        try s.submit(.{ .animal = .feed });
        for (0..5 * Hz / 2) |_| try s.step();
        try t.expect(hunger(&p, goat, h.index, n).* < before);
    }
}
