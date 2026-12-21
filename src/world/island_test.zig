const std = @import("std");
const park = @import("park");
const t = std.testing;
const island = @import("island.zig");
const catalog = @import("../integration/catalog.zig");
const Capture = @import("../saves/format.zig").Capture;
const sim = @import("../game/simulation/simulation.zig");
const Search = @import("routes.zig").Search;

fn make(game: *const catalog.Catalog, seed: u64, size: u32) !island.Island {
    defer park.world.shutdown();
    const new = try island.create(t.allocator, game, seed, size);
    errdefer t.allocator.free(new.bytes);
    try t.expectEqual(size * size, new.land + new.freshwater + new.ocean);
    try t.expect(new.land > new.ocean and new.freshwater > 0 and new.ocean > size * 4);
    try t.expect(new.trees > 100 and new.rocks > 0 and new.peak > 20);
    var search = Search{};
    defer search.deinit();
    const route = try search.find(&park.world.get().map, .dinosaur, new.landing, new.landing + size * 12, 1);
    try t.expect(route.len >= 13);
    return new;
}

fn run(bytes: []const u8, steps: u32) ![]u8 {
    defer park.world.shutdown();
    const input = try Capture.parse(bytes);
    try sim.loadMap(input, t.allocator);
    var s = try sim.Simulation.init(input, t.allocator);
    defer s.deinit();
    try t.expectEqualStrings(s.catalog.?.document, input.catalog);
    try t.expect(s.visitors.slots == 0 and s.scenery.rows.len != 0);
    for (0..steps) |_| try s.step();
    return s.checkpoint(t.allocator);
}

test "Zig-only island has water, dry routes, scenery, reproducible seed and full-state resume" {
    var game = try catalog.Catalog.defaults(t.allocator);
    defer game.deinit();
    const seed = std.math.maxInt(u64);
    const a = try make(&game, seed, 128);
    defer t.allocator.free(a.bytes);
    const b = try make(&game, seed, 128);
    defer t.allocator.free(b.bytes);
    try t.expectEqualSlices(u8, a.bytes, b.bytes);
    const c = try make(&game, seed - 1, 128);
    defer t.allocator.free(c.bytes);
    try t.expect(!std.mem.eql(u8, (try Capture.parse(a.bytes)).map, (try Capture.parse(c.bytes)).map));
    const first = try run(a.bytes, 0);
    defer t.allocator.free(first);
    try t.expectEqualSlices(u8, a.bytes, first);
    const half = try run(a.bytes, 41);
    defer t.allocator.free(half);
    const later = try run(half, 59);
    defer t.allocator.free(later);
    const uninterrupted = try run(a.bytes, 100);
    defer t.allocator.free(uninterrupted);
    try t.expectEqualSlices(u8, uninterrupted, later);
    // The soil it was made with stays with the save.
    const soil = (try Capture.parse(a.bytes)).climate;
    try t.expectEqual(33 * 33, soil.len);
    try t.expectEqualSlices(u8, soil, (try Capture.parse(later)).climate);
}

test "unsupported sizes fail without changing the world and custom settings follow a save" {
    const data = try std.mem.replaceOwned(u8, t.allocator, catalog.source, "\"day_length\": 480.0", "\"day_length\": 600.0");
    defer t.allocator.free(data);
    var game = try catalog.Catalog.parse(t.allocator, data);
    defer game.deinit();
    try t.expectError(error.UnsupportedIslandSize, island.create(t.allocator, &game, 1, 0));
    try t.expectError(error.UnsupportedIslandSize, island.create(t.allocator, &game, 1, 193));
    defer park.world.shutdown();
    const a = try make(&game, 0, 128);
    defer t.allocator.free(a.bytes);
    const input = try Capture.parse(a.bytes);
    try sim.loadMap(input, t.allocator);
    var s = try sim.Simulation.init(input, t.allocator);
    defer s.deinit();
    try t.expectEqual(600, s.catalog.?.data().settings.day_length);
    try t.expectEqual(600, s.population.?.herd.kernel.tune.Game_DAY_LENGTH);
    try t.expectError(error.MapNotEmpty, island.create(t.allocator, &game, 0, 128));
}

test "standalone islands reject incompatible or missing definitions even with a fresh checksum" {
    var game = try catalog.Catalog.defaults(t.allocator);
    defer game.deinit();
    const a = try make(&game, 37, 128);
    defer t.allocator.free(a.bytes);
    const end = a.bytes.len - 32;
    const climate = (try Capture.parse(a.bytes)).climate;
    const tag = end - (climate.len + 8) - game.document.len - 8;
    const sha = std.crypto.hash.sha2.Sha256;
    try t.expectEqualStrings("CAT1", a.bytes[tag..][0..4]);
    const at = std.mem.find(u8, a.bytes, "\"day_length\": 480.0").? + "\"day_length\": ".len;
    a.bytes[at] = '7';
    sha.hash(a.bytes[0..end], a.bytes[end..][0..32], .{});
    try t.expectError(error.InconsistentCatalog, run(a.bytes, 0));
    a.bytes[tag] = '?';
    sha.hash(a.bytes[0..end], a.bytes[end..][0..32], .{});
    try t.expectError(error.WrongParkSection, Capture.parse(a.bytes));
}
