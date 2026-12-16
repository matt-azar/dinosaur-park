const std = @import("std");
const t = std.testing;
const cat = @import("catalog.zig");
const Catalog = cat.Catalog;
const Store = @import("resources.zig").Store;

test "canonical game tables retain research order, services, rules and timing" {
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    const d = game.data();
    try t.expectEqual(12, d.species.len);
    try t.expectEqual(56, d.buildings.len);
    try t.expectEqual(7, d.dig_sites.len);
    try t.expectEqual(18, d.paleo.len);
    try t.expectEqual(13, d.tech.len);
    try t.expectEqual(12, d.objectives.len);
    try t.expectEqual(21, d.rules.len);
    try t.expectEqualStrings("edmontosaurus", d.species[0].id);
    try t.expectEqualStrings("tyrannosaurus", d.species[d.species.len - 1].id);
    try t.expectEqualStrings("raptor", d.speciesById("deinonychus").?.model);
    try t.expect(d.speciesById("quetzalcoatlus").?.flies);
    try t.expect(d.speciesById("deinosuchus").?.aquatic);
    try t.expect(d.buildingById("restaurant").?.supports(.bladder));
    try t.expectEqual(24, d.buildingById("food_stand").?.price);
    try t.expect(d.buildingById("absent") == null);
    try t.expect(d.has(.park, "guests") and !d.has(.reserve, "guests"));
    try t.expect(d.has(.reserve, "survival") and !d.has(.exercise, "survival"));
    try t.expect(!d.has(.park, "absent"));
    try t.expect(d.settings.supportsSize(192) and !d.settings.supportsSize(193));
    try t.expectEqual(480, d.settings.day_length);
    try t.expectEqual(250000, d.settings.start_money);
}

test "all records can be inspected by ID and missing records fail" {
    var game = try Catalog.defaults(t.allocator);
    defer game.deinit();
    const d = game.data();
    var bytes = std.Io.Writer.Allocating.init(t.allocator);
    defer bytes.deinit();
    inline for (.{ d.species, d.buildings, d.dig_sites, d.paleo, d.tech, d.objectives, d.rules }, std.meta.tags(cat.Table)) |rows, table| {
        for (rows) |row| try d.describe(table, row.id, &bytes.writer);
        try t.expectError(error.UnknownCatalogId, d.describe(table, "missing", &bytes.writer));
    }
    try t.expectEqual(139, std.mem.countScalar(u8, bytes.written(), '\n'));
}

fn invalid(needle: []const u8, replacement: []const u8, expected: anyerror) !void {
    const bytes = try std.mem.replaceOwned(u8, t.allocator, cat.source, needle, replacement);
    defer t.allocator.free(bytes);
    try t.expect(!std.mem.eql(u8, bytes, cat.source));
    try t.expectError(expected, Catalog.parse(t.allocator, bytes));
}

test "invalid data, duplicate keys and unsafe model paths are rejected" {
    try invalid("\"version\": 1", "\"version\": 2", error.UnknownCatalogVersion);
    try invalid("\"version\": 1", "\"version\": 1, \"version\": 1", error.DuplicateField);
    try invalid("\"version\": 1", "\"version\": 1, \"extra\": 0", error.UnknownField);
    try invalid("\"model\": \"raptor\"", "\"model\": \"../raptor\"", error.InvalidSpecies);
    try invalid("\"thirst_rate\": 0.0038461538461538464", "\"thirst_rate\": 0", error.InvalidSpecies);
    try invalid("\"id\": \"drinks_stand\"", "\"id\": \"food_stand\"", error.DuplicateCatalogId);
    try invalid("\"id\": \"food_stand\"", "\"id\": \"food-stand\"", error.InvalidCatalogId);
    try invalid("\"day_length\": 480.0", "\"day_length\": 0.0", error.InvalidDayLength);
    try invalid("\"child_ticket\": 0.5", "\"child_ticket\": 1.2", error.InvalidFraction);
    try invalid("\"fee_anchor\": 300.0", "\"fee_anchor\": 1e999", error.InvalidTicketSettings);
    try invalid("\"cost_path\": 15", "\"cost_path\": 100000001", error.InvalidParkCost);
    try t.expectError(error.InvalidCatalogSize, Catalog.parse(t.allocator, ""));
}

test "a loaded catalog owns its strings and accepts an explicit balance change" {
    const bytes = try std.mem.replaceOwned(u8, t.allocator, cat.source, "\"start_money\": 250000", "\"start_money\": 42000");
    var game = blk: {
        defer t.allocator.free(bytes);
        const parsed = try Catalog.parse(t.allocator, bytes);
        @memset(bytes, 0);
        break :blk parsed;
    };
    defer game.deinit();
    try t.expectEqual(42000, game.data().settings.start_money);
    try t.expectEqualStrings("Food Stand", game.data().buildingById("food_stand").?.name);
}

test "a catalog in a pack requires all referenced models and textures" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(t.io, "engine/data");
    try tmp.dir.writeFile(t.io, .{ .sub_path = cat.asset_name, .data = cat.source });
    const bytes = try @import("pack.zig").build(t.allocator, t.io, tmp.dir, &.{cat.asset_name});
    var store = try Store.initOwned(t.allocator, bytes);
    defer store.deinit();
    try t.expectError(error.AssetNotFound, Catalog.fromPack(t.allocator, &store));
}
