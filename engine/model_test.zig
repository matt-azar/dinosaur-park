//! Source-art integration tests. Run from the repository root via models.sh.
test {
    // Keep these checks reachable without pulling in unrelated world tests.
    _ = @import("pack.zig");
    _ = @import("wild_skin.zig");
    _ = @import("viewer/wild_wings.zig");
    _ = @import("viewer/dino_rig_test.zig");
}

const std = @import("std");
const t = std.testing;
const resources = @import("resources.zig");
const places = @import("viewer/places.zig");
const design = @import("venue_design.zig");
const Catalog = @import("catalog.zig").Catalog;
const Text = []const u8;

test "every exported material and rig is complete, even when the current park never spawns it" {
    const a = t.allocator;
    const path = t.environ.getAlloc(a, "PARK_TEST_MODELS") catch |err| switch (err) {
        error.EnvironmentVariableMissing => return error.SkipZigTest,
        else => return err,
    };
    defer a.free(path);
    var store = try resources.Store.open(a, t.io, path);
    defer store.deinit();

    var buildings = std.heap.ArenaAllocator.init(a);
    defer buildings.deinit();
    const index = try places.Index.parse(buildings.allocator(), try store.get("buildings/index.json", .data));
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    const tables = catalog.data();
    for (tables.buildings) |*b| {
        for (std.enums.values(design.Style)) |style| {
            if (style != .juniper and !design.themed(b.id)) continue;
            const row = @import("building_visual.zig").styled(b, 1, 1, 0, tables.settings.cell, 0, true, style);
            var buf: [resources.max_name]u8 = undefined;
            const suffix = if (style == .juniper) "" else "_";
            const theme = if (style == .juniper) "" else @tagName(style);
            const expected = try std.fmt.bufPrint(&buf, "buildings/{s}{s}{s}", .{ b.id, suffix, theme });
            try t.expectEqualStrings(expected, places.key(&index, row) orelse "<missing>");
        }
    }
    for (index.by_variant) |head| {
        var row = head;
        while (row) |entry| : (row = entry.next) {
            var name: [resources.max_name]u8 = undefined;
            _ = try store.get(try std.fmt.bufPrint(&name, "{s}.glb", .{entry.name}), .model);
        }
    }
    for (places.fence_keys) |key| {
        var name: [resources.max_name]u8 = undefined;
        _ = try store.get(try std.fmt.bufPrint(&name, "{s}.glb", .{key}), .model);
    }
    for ([_][]const u8{ "assets/models/CREDITS.md", "assets/people/CREDITS.md", "assets/licenses/credits.txt" }) |credit|
        _ = try store.get(credit, .data);

    try verify(&store, true);
}

fn verify(store: *const resources.Store, main: bool) !void {
    const a = t.allocator;
    var models: usize = 0;
    var skins: usize = 0;
    var people: usize = 0;
    var textures: usize = 0;
    for (store.entries) |e| {
        if (e.kind == .image) {
            var image = try @import("viewer/png.zig").decode(a, e.data);
            image.deinit(a);
            textures += 1;
            continue;
        }
        if (e.kind != .model) continue;
        var storage = std.heap.ArenaAllocator.init(a);
        defer storage.deinit();
        const arena = storage.allocator();
        const model = try @import("viewer/glb.zig").parse(arena, e.data);
        const dino = std.mem.startsWith(u8, e.name, "assets/models/");
        const key = std.fs.path.stem(e.name);
        if (dino) {
            _ = try @import("viewer/dino_rig.zig").Rig.init(arena, &model, key);
            skins += 1;
        }
        const person = std.mem.startsWith(u8, e.name, "people/");
        if (person) {
            _ = try store.get(try std.fmt.allocPrint(arena, "people/{s}_mask.png", .{key}), .image);
            people += 1;
        }
        const dir = std.fs.path.dirname(e.name) orelse return error.MissingModelDirectory;
        for (model.surfaces) |surface| {
            if (person or dino) try t.expect(surface.albedo != null);
            if (dino) try t.expect(surface.normal != null and surface.orm != null);
            for ([_]?[]const u8{ surface.albedo, surface.normal, surface.orm }) |texture| {
                if (texture) |file| _ = try store.get(try std.fmt.allocPrint(arena, "{s}/{s}", .{ dir, file }), .image);
            }
        }
        models += 1;
    }
    try t.expect(models > 0 and textures > 0);
    if (main) {
        try t.expect(skins >= 12 and people >= 18 and models >= 134);
        std.debug.print("MODEL PACK {d} GLBs, {d} images, {d} dinosaurs and {d} people\n", .{ models, textures, skins, people });
    }
}

test "all embedded meshes and images decode and every furnished room can be assembled" {
    const a = t.allocator;
    var catalog = try Catalog.defaults(a);
    defer catalog.deinit();
    inline for (.{ "rooms", "camp", "outpost", "wildlife" }) |set| {
        const bytes = @embedFile("data/" ++ set ++ ".dpz");
        const len = std.mem.readInt(u32, bytes[0..4], .little);
        var stream = std.Io.Reader.fixed(bytes[4..]);
        var window: [std.compress.flate.max_window_len]u8 = undefined;
        var deflate = std.compress.flate.Decompress.init(&stream, .zlib, &window);
        const raw = try a.alloc(u8, len);
        deflate.reader.readSliceAll(raw) catch |err| {
            a.free(raw);
            return err;
        };
        var store = try resources.Store.initOwned(a, raw);
        defer store.deinit();
        try verify(&store, false);
        if (comptime std.mem.eql(u8, set, "rooms")) try checkFixtures(&store, catalog.data().buildings);
        std.debug.print("EMBEDDED {s} {d} assets\n", .{ set, store.entries.len });
    }
}

fn checkFixtures(store: *const resources.Store, lots: []const @import("data/building.zig").Building) !void {
    var buf: [resources.max_name]u8 = undefined;
    for (lots) |b| {
        const layout = @import("data/rooms.zig").find(b.id) orelse continue;
        _ = try store.get(try std.fmt.bufPrint(&buf, "art/room_{s}.glb", .{layout.key}), .model);
        for (layout.fixtures) |piece| {
            _ = try store.get(try std.fmt.bufPrint(&buf, "art/{s}.glb", .{piece.key}), .model);
        }
    }
    for (std.enums.values(design.Style)) |style| {
        if (style == .juniper) continue;
        _ = try store.get(try std.fmt.bufPrint(&buf, "art/room_restaurant_{s}.glb", .{@tagName(style)}), .model);
    }
}
