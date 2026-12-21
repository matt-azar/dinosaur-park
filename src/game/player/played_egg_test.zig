//! Playing an egg: it waits for the player, hatches on input and the
//! player carries on as the first hatchling.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const eco = @import("../dinosaurs/ecology.zig");
const Scene = @import("../dinosaurs/life_test.zig").Scene;
const played = @import("played_animal.zig");
const wild = @import("../wildlife/wildlife.zig");

fn clutch(p: *Scene, species: []const u8, days: f64) !u32 {
    const s = &p.s;
    const b = &s.population.?.herd;
    const data = s.catalog.?.data();
    var index: u8 = 0;
    for (data.species, 0..) |def, i| if (std.mem.eql(u8, def.id, species)) {
        index = @intCast(i);
    };
    const m = &park.world.get().map;
    const id = b.ecology.next_nest;
    b.ecology.next_nest += 1;
    try b.ecology.nests.append(s.allocator, .{ .id = id, .cell = @intCast(m.index(62, 60)), .species = index, .count = 3, .days = days, .band = 0, .mother = 0, .sire = 0, .genes = .{ .{}, .{} } });
    return id;
}

fn steps(s: anytype, n: usize) !void {
    for (0..n) |_| try s.step();
}

test "played egg: rocks until due, waits for the player, then hatches the clutch and the player is the first hatchling" {
    var p = try Scene.init(true);
    defer p.deinit();
    _ = try p.founder("edmontosaurus", 60, 60, false);
    try p.census();
    const s = &p.s;
    const b = &s.population.?.herd;
    const id = try clutch(&p, "edmontosaurus", 2.0 / 480.0);
    try s.submit(.{ .animal = .{ .take = .{ .egg = id } } });
    try t.expectEqual(id, s.owner.animal.egg().?);
    try t.expect(played.body(s) != null);
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("Edmontosaurus egg", played.title(s, &buf));
    // Before it is due, input and clicks only rock the egg.
    try s.submit(.{ .animal = .{ .input = .{ .forward = 1, .ticks = 8 } } });
    try s.submit(.{ .animal = .interact });
    try t.expectError(error.AnimalBusy, s.submit(.{ .animal = .feed }));
    try t.expect(b.ecology.index(id) != null);
    const before = b.kernel.dinos.used;
    // Past its time the clutch waits for the player.
    try steps(s, 15 * 10);
    try t.expectEqual(0, b.ecology.nests.items[b.ecology.index(id).?].days);
    try t.expectEqual(before, b.kernel.dinos.used);
    try s.submit(.{ .animal = .view });
    try s.submit(.{ .animal = .{ .input = .{ .side = 1, .yaw = 1.0, .ticks = 8 } } });
    try t.expect(b.ecology.index(id) == null);
    try t.expectEqual(before + 3, b.kernel.dinos.used);
    const now = played.target(s).?;
    try t.expect(now == .dinosaur);
    const d = b.kernel.dinoRow(now.dinosaur.index);
    try t.expectEqual(0, d.growth);
    try t.expect(@as(u32, @intFromFloat(d.dflags)) & park.animals.DF.DF_CONTROLLED != 0);
    // The view carries over from the egg.
    try t.expect(played.first(s));
    // The egg's push is not handed on as the hatchling's movement.
    try t.expect(s.owner.animal.valid());
    try t.expectEqual(0, played.input(s).ticks);
    try steps(s, 8);
}

test "played egg: survives a save, and an eaten or sold clutch hands the player back" {
    var p = try Scene.init(true);
    defer p.deinit();
    _ = try p.founder("allosaurus", 60, 60, false);
    try p.census();
    p.s.progress.mode = .sandbox;
    wild.prepare(&p.s);
    const id = try clutch(&p, "allosaurus", 1.5);
    try p.s.submit(.{ .animal = .{ .take = .{ .egg = id } } });
    try p.reload();
    try t.expectEqual(id, p.s.owner.animal.egg().?);
    // Taking the owner's place is refused while the player is the egg.
    try t.expectError(error.LeaveTheAnimalFirst, p.s.submit(.{ .owner = .{ .place = .{ .x = 70, .z = 70 } } }));
    const b = &p.s.population.?.herd;
    _ = b.ecology.nests.orderedRemove(b.ecology.index(id).?);
    try p.s.step();
    try t.expect(!played.active(&p.s));
    try t.expectError(error.MissingNest, p.s.submit(.{ .animal = .{ .take = .{ .egg = id } } }));
}
