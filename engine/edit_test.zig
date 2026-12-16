const std = @import("std");
const t = std.testing;
const park = @import("park");
const edit = @import("edit.zig");
const island = @import("island.zig");
const Catalog = @import("catalog.zig").Catalog;
const sim = @import("simulation.zig");
const Capture = @import("format.zig").Capture;
const Search = @import("routes.zig").Search;

fn make() ![]u8 {
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    defer park.world.shutdown();
    return (try island.create(t.allocator, &game, 12345, 128)).bytes;
}

fn load(bytes: []const u8) !sim.Simulation {
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    return sim.Simulation.init(input, t.allocator);
}

fn checkEdit(bytes: []const u8) ![]u8 {
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const rev = m.rev;
    const old_version = s.input.graph_version;
    const rows = s.scenery.rows.len;
    try edit.apply(&s, &.{
        .{ .tool = .tree, .x = 62, .z = 10 },
        .{ .tool = .rock, .x = 66, .z = 10, .shape = 2, .size = 4 },
        .{ .tool = .path, .x = 64, .z = 7, .depth = 7 },
        .{ .tool = .raise, .x = 63, .z = 16, .amount = 0.25 },
    });
    try t.expectEqual(old_version + 1, s.input.graph_version);
    try t.expectEqual(@as(f64, @floatFromInt(old_version + 1)), s.visitors.version);
    try t.expect(m.rev > rev and !m.regions_dirty);
    try t.expectEqual(park.map.TREE, m.tree[10 * 128 + 62]);
    try t.expectEqual(rows + 2, s.scenery.rows.len);
    try t.expect(m.flags[7 * 128 + 64] & park.map.PATH != 0);
    var search: Search = .{};
    defer search.deinit();
    const inside = 12 * 128 + 61;
    const outside = 12 * 128 + 60;
    try t.expect((try search.find(m, .dinosaur, inside, outside, 1)).len == 2);
    try edit.apply(&s, &.{
        .{ .tool = .fence, .x = 61, .z = 12 },
        .{ .tool = .fence, .x = 61, .z = 13 },
        .{ .tool = .fence, .axis = .z, .x = 61, .z = 12 },
        .{ .tool = .high_fence, .axis = .z, .x = 62, .z = 12 },
    });
    try t.expect((try search.find(m, .dinosaur, inside, outside, 1)).len == 0);
    try t.expect(m.region[inside] != m.region[outside]);
    for (0..31) |_| try s.step();
    return s.checkpoint(t.allocator);
}

test "an edited park changes reachability, keeps placements and resumes from its new landscape" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    const saved = try checkEdit(bytes);
    defer t.allocator.free(saved);
    defer park.world.shutdown();
    var s = try load(saved);
    defer s.deinit();
    const map = &park.world.get().map;
    try t.expect(map.region[12 * 128 + 61] != map.region[12 * 128 + 60]);
    try t.expectEqual(31, s.time.tick);
    const copy = try s.checkpoint(t.allocator);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, saved, copy);
    try edit.apply(&s, &.{
        .{ .tool = .remove_fence, .axis = .z, .x = 61, .z = 12 },
        .{ .tool = .clear, .x = 62, .z = 10, .width = 5 },
    });
    try t.expectEqual(0, map.tree[10 * 128 + 62]);
    try t.expectEqual(map.region[12 * 128 + 61], map.region[12 * 128 + 60]);
}

test "a refused edit never replaces a plane, advances the graph or publishes a partial checkpoint" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    const m = &park.world.get().map;
    const rev = m.rev;
    try t.expectError(error.InvalidEditCount, edit.apply(&s, &.{}));
    try t.expectError(error.InvalidEditBounds, edit.apply(&s, &.{
        .{ .tool = .path, .x = 64, .z = 7 },
        .{ .tool = .smooth, .x = 128, .z = 10 },
    }));
    try t.expectError(error.NoChange, edit.apply(&s, &.{.{ .tool = .clear, .x = 64, .z = 7 }}));
    try t.expectEqual(rev, m.rev);
    try t.expect(s.landscape == null);
    const after = try s.checkpoint(t.allocator);
    defer t.allocator.free(after);
    try t.expectEqualSlices(u8, bytes, after);
    var stale = try edit.Draft.init(&s);
    defer stale.deinit();
    try edit.apply(&s, &.{.{ .tool = .path, .x = 64, .z = 7 }});
    try t.expectError(error.StaleEdit, stale.publish(&s));
}

test "cannot pave under a resident" {
    const bytes = try make();
    defer t.allocator.free(bytes);
    defer park.world.shutdown();
    var s = try load(bytes);
    defer s.deinit();
    _ = try s.population.?.registry.create(.staff, .{ .role = .cleaner, .x = 129, .z = 15 });
    try t.expectError(error.OccupiedByResident, edit.apply(&s, &.{.{ .tool = .path, .x = 64, .z = 7 }}));
    try t.expect(s.landscape == null);
}
