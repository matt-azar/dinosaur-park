//! Create a pond between a viewing dome and its entrance, then follow
//! the player down, under the water, up to the deck and back. Build with
//! tools/comparison/probe.py and pass an empty output directory.
const std = @import("std");
const park = @import("park");
const sim = @import("src/game/simulation/simulation.zig");
const island = @import("src/world/island.zig");
const decks = @import("src/game/buildings/decks.zig");
const owner = @import("src/game/player/owner.zig");
const Capture = @import("src/saves/format.zig").Capture;
const Catalog = @import("src/integration/catalog.zig").Catalog;

fn photo(s: *sim.Simulation, io: std.Io, dir: []const u8, name: []const u8) !void {
    const p = &s.owner;
    var buf: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}.save", .{ dir, name });
    try s.saveTo(s.allocator, io, path);
    std.debug.print("TUNNEL {s} d={d:.3} xyz={d:.3},{d:.3},{d:.3} yaw={d:.3} first={}\n", .{ name, p.deck_dist, p.x, p.y, p.z, p.yaw, p.first });
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.ExpectedDirectory;
    var catalog = try Catalog.defaults(init.gpa);
    defer catalog.deinit();
    defer park.world.shutdown();
    try park.jobs.start(init.io, 1);
    const game = try island.create(init.gpa, &catalog, 12345, 128);
    defer init.gpa.free(game.bytes);
    var s = try sim.Simulation.init(try Capture.parse(game.bytes), init.gpa);
    defer s.deinit();
    try @import("src/game/simulation/command.zig").load(&s, @import("content").file("examples/open.json"));
    try s.flush();
    while (s.time.tick < 615) try s.step();
    try s.submit(.{ .edit = &.{.{ .tool = .path, .x = 52, .z = 25 }} });
    const lot = s.buildings.next_id;
    try s.submit(.{ .build = .{ .type = "viewing_dome", .x = 51, .z = 47, .door = .{ .x = 52, .z = 26, .rotation = 2 } } });
    for (0..8) |_| try s.submit(.{ .sculpt = .{ .mode = .pond, .x = 52.5, .z = 38, .size = 3 } });
    try s.flush();
    while (s.time.tick < s.buildings.get(lot).?.ready or s.time.tick < s.buildings.get(lot + 1).?.ready) try s.step();
    const way = decks.route(&s, lot + 1) orelse return error.NoTunnel;
    const m = &park.world.get().map;
    var water: usize = 0;
    var grade: f64 = 0;
    for (way.points[0..way.size], 0..) |p, i| {
        const cell = m.cellOf(p[0], p[2]);
        if (m.isWater(cell.x, cell.z)) water += 1;
        if (i > 3 and i + 2 < way.size) {
            const d = p - way.points[i - 1];
            grade = @max(grade, @abs(d[1]) / std.math.hypot(d[0], d[2]));
        }
    }
    std.debug.print("TUNNEL wet={d} max_grade={d:.5} total={d:.3} stations={d}\n", .{ water, grade, way.total, way.size });
    if (water == 0) return error.MissedPond;
    const p = &s.owner;
    const start = way.sample(0, false);
    try owner.place(&s, start.pos[0], start.pos[2], start.yaw);
    try owner.enterDeck(&s, lot + 1);
    p.first = false;
    try photo(&s, init.io, args[1], "enter");
    for ([_]bool{ false, true }) |back| {
        var done: usize = 0;
        const names = if (back) [4][]const u8{ "return", "below", "exit", "outside" } else [4][]const u8{ "stairs", "corridor", "climb", "deck" };
        while (p.mode == .deck and (back or p.deck_dist < way.total)) {
            if (s.time.tick > 6000) return error.Stuck;
            try owner.steer(&s, .{ .yaw = way.sample(p.deck_dist, back).yaw, .ticks = 1, .forward = if (back) -1 else 1 });
            try s.step();
            const dist = if (back) way.total - p.deck_dist else p.deck_dist;
            const next = [_]f64{ 3.0, way.total * 0.5, way.total - 3, way.total };
            if (done < 4 and (dist >= next[done] or p.mode == .foot)) {
                p.first = done == 1;
                try photo(&s, init.io, args[1], names[done]);
                done += 1;
            }
        }
        if (done != 4) return error.MissingStop;
    }
    if (p.mode != .foot) return error.StillOnDeck;
    if (grade > 0.30001) return error.SteepRamp;
    std.debug.print("TUNNEL PASS\n", .{});
}
