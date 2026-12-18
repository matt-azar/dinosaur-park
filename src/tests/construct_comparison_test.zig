//! Paired construction journeys. Coordinates of the inlet and the cut
//! match tools/comparison/basin.gd in a playable 128-cell park.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const Catalog = @import("../integration/catalog.zig").Catalog;
const sim = @import("../game/simulation/simulation.zig");
const Capture = @import("../saves/format.zig").Capture;
const island = @import("../world/island.zig");
const edit = @import("../world/edit.zig");

fn inlet(open: bool) !void {
    const map = &park.world.get().map;
    try t.expect(map.isSea(0, 0) and map.isWater(40, 24));
    try t.expectEqual(open, map.isSea(40, 24));
    try t.expectEqual(!open, map.isFresh(40, 24));
    const bank: i32 = @intCast(map.index(45, 25));
    const region = map.regionInfo(map.regionOf(45, 25)) orelse return error.MissingShore;
    try t.expect(std.mem.findScalar(i32, region.shore, bank) != null);
    try t.expectEqual(!open, std.mem.findScalar(i32, region.fresh, bank) != null);
}

fn tide(bytes: []const u8, stage: usize) ![]u8 {
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var s = try sim.Simulation.init(input, t.allocator);
    defer s.deinit();
    if (stage != 0) try inlet(stage == 2);
    switch (stage) {
        0 => try edit.apply(&s, &.{
            .{ .tool = .clear, .x = 26, .z = 0, .width = 27, .depth = 35 },
            .{ .tool = .level, .x = 26, .z = 8, .width = 27, .depth = 27, .amount = 2 },
            .{ .tool = .level, .x = 35, .z = 19, .width = 10, .depth = 10, .amount = -1 },
        }),
        1 => try edit.apply(&s, &.{.{ .tool = .level, .x = 39, .z = 0, .width = 3, .depth = 22, .amount = -1 }}),
        2 => try edit.apply(&s, &.{.{ .tool = .level, .x = 37, .z = 11, .width = 7, .depth = 4, .amount = 2 }}),
        else => return s.checkpoint(t.allocator),
    }
    try inlet(stage == 1);
    return s.checkpoint(t.allocator);
}

test "construct parity cut a pond through to the sea and restore the dam and the drinking shore after reload" {
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    var bytes = (try island.create(t.allocator, &game, 12345, 128)).bytes;
    defer t.allocator.free(bytes);
    park.world.shutdown();
    for (0..4) |stage| {
        const next = try tide(bytes, stage);
        t.allocator.free(bytes);
        bytes = next;
    }
}
