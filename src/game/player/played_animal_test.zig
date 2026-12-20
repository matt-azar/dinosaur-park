//! Taking over a park or reserve animal uses the mission's role.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const sp = park.spatial;
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const played = @import("played_animal.zig");
const control = @import("../dinosaurs/animal_control.zig");
const stock = @import("../wildlife/stock_birth.zig");
const wild = @import("../wildlife/wildlife.zig");

// Founders are placed as in a reserve, then the island becomes a park.
fn settle(p: *Scene, reserve: bool) !void {
    try p.census();
    if (reserve) return;
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
}

fn walked(s: *@import("../simulation/simulation.zig").Simulation, yaw: f64) !f64 {
    const before = played.body(s).?;
    try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .yaw = yaw, .ticks = 8 } } });
    for (0..8) |_| try s.step();
    const after = played.body(s).?;
    try t.expectEqual(0, played.input(s).ticks);
    return std.math.hypot(after.x - before.x, after.z - before.z);
}

test "played animal: take over a dinosaur and a goat in a park and a reserve, walk, eat and hand them back" {
    for ([_]bool{ false, true }) |reserve| {
        errdefer std.debug.print("reserve {}\n", .{reserve});
        var p = try Scene.init(true);
        defer p.deinit();
        const s = &p.s;
        const b = &s.population.?.herd;
        const h = try p.founder("edmontosaurus", 60, 60, false);
        const goat = try stock.grown(b, sp.GOAT, 70, 60);
        try settle(&p, reserve);
        try t.expectEqual(reserve, s.isReserve() and b.kernel.env.reserve);
        try t.expect(!played.active(s));
        try t.expectError(error.PlayableAnimalRequired, s.submit(.{ .animal = .feed }));

        try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
        try t.expect(played.isDinosaur(s, h));
        try t.expect(try walked(s, 0.4) > 0.05);
        const d = b.kernel.dinoRow(h.index);
        try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0);
        // The owner stays off the map while the player is the animal.
        try t.expectError(error.LeaveTheAnimalFirst, s.submit(.{ .owner = .{ .place = .{ .x = d.x + 4, .z = d.z } } }));
        // Hunger grows for a played animal in every mode.
        d.hunger = 0.5;
        for (0..30) |_| try s.step();
        try t.expect(d.hunger > 0.5);
        try s.submit(.{ .animal = .view });
        try t.expect(played.first(s));

        // Taking another animal hands the first back to its herd.
        try s.submit(.{ .animal = .{ .take = .{ .stock = goat } } });
        try t.expect(played.isStock(s, goat) and !played.first(s));
        try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0);
        try t.expect(try walked(s, 1.2) > 0.05);
        try s.submit(.{ .animal = .release });
        try t.expect(!played.active(s));
        try t.expect(!control.stockAt(s, goat).?.has(park.animals.SF.SF_CONTROLLED));
    }
}

test "played animal: a takeover survives a save and ends when the animal dies" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    try settle(&p, false);
    const s = &p.s;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    try s.submit(.{ .animal = .view });
    try p.reload();
    try t.expect(played.isDinosaur(&p.s, h) and played.first(&p.s));
    try t.expect(try walked(&p.s, 2.0) > 0.05);
    const b = &p.s.population.?.herd;
    try t.expect(@import("../dinosaurs/dino_damage.zig").hurt(b, h.index, 1e9, null));
    for (0..3) |_| try p.s.step();
    try t.expect(!played.active(&p.s));
}

test "played animal: a dart or a sale hands the animal back, even while paused before a save" {
    var p = try Scene.init(true);
    defer p.deinit();
    const h = try p.founder("allosaurus", 60, 60, false);
    const other = try p.founder("allosaurus", 70, 60, false);
    try settle(&p, false);
    const s = &p.s;
    // A take that fails keeps the animal already played.
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    const b = &s.population.?.herd;
    b.kernel.dinoRow(other.index).state = park.animals.DS.DS_SLEEP;
    try t.expectError(error.AnimalUnavailable, s.submit(.{ .animal = .{ .take = .{ .dinosaur = other } } }));
    try t.expect(played.isDinosaur(s, h));
    // Asleep from a dart: it stays asleep and the player is handed back.
    const d = b.kernel.dinoRow(h.index);
    d.state = park.animals.DS.DS_SLEEP;
    try s.step();
    try t.expect(!played.active(s));
    try t.expectEqual(park.animals.DS.DS_SLEEP, d.state);
    try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED == 0);
    // Lost without a step in between, the save still opens, in the park view.
    d.state = park.animals.DS.DS_IDLE;
    try s.submit(.{ .animal = .{ .take = .{ .dinosaur = h } } });
    d.state = park.animals.DS.DS_SLEEP;
    try p.reload();
    try t.expect(!played.active(&p.s));
}
