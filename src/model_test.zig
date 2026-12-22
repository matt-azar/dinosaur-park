//! Source-art integration tests. Run from the repository root via models.sh.
test {
    // Keep these checks reachable without pulling in unrelated world tests.
    _ = @import("integration/pack.zig");
    _ = @import("presentation/wild_skin.zig");
    _ = @import("presentation/wild_wings.zig");
    _ = @import("presentation/animation/dino_rig_test.zig");
    _ = @import("presentation/animation/dino_bite_test.zig");
}

const std = @import("std");
const t = std.testing;
const resources = @import("integration/resources.zig");
const places = @import("presentation/places.zig");
const design = @import("game/buildings/venue_design.zig");
const Catalog = @import("integration/catalog.zig").Catalog;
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
            const row = @import("presentation/building_visual.zig").styled(b, 1, 1, 0, tables.settings.cell, 0, true, style);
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
            var image = try @import("core/assets/png.zig").decode(a, e.data);
            image.deinit(a);
            textures += 1;
            continue;
        }
        if (e.kind != .model) continue;
        var storage = std.heap.ArenaAllocator.init(a);
        defer storage.deinit();
        const arena = storage.allocator();
        const model = try @import("core/assets/glb.zig").parse(arena, e.data);
        const dino = std.mem.startsWith(u8, e.name, "assets/models/");
        const key = std.fs.path.stem(e.name);
        if (dino) {
            _ = try @import("presentation/animation/dino_rig.zig").Rig.init(arena, &model, key);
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
        const bytes = @import("content").file(set ++ ".dpz");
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

fn checkFixtures(store: *const resources.Store, lots: []const @import("content").building.Building) !void {
    var buf: [resources.max_name]u8 = undefined;
    for (lots) |b| {
        const layout = @import("content").rooms.find(b.id) orelse continue;
        _ = try store.get(try std.fmt.bufPrint(&buf, "art/room_{s}.glb", .{layout.key}), .model);
        for (layout.fixtures) |piece| {
            _ = try store.get(try std.fmt.bufPrint(&buf, "art/{s}.glb", .{piece.key}), .model);
        }
    }
    for (std.enums.values(design.Style)) |style| {
        if (style == .juniper) continue;
        _ = try store.get(try std.fmt.bufPrint(&buf, "art/room_restaurant_{s}.glb", .{@tagName(style)}), .model);
    }
    // The packed rooms have three sample trays, one egg, its lamp and
    // indicator, and a blank journal. Compare every other index, including later
    // surfaces, to guard the surrounding cabinets, frames and glass.
    try checkRoomContents(store, "art/room_lab", &.{.{ 6414, 6612 }});
    try checkRoomContents(store, "art/room_hatchery", &.{ .{ 5292, 5328 }, .{ 6228, 6456 } });
    try checkRoomContents(store, "art/room_hq", &.{.{ 9762, 9852 }});
    try checkRoomContents(store, "art/room_depot", &.{});
}

fn checkRoomContents(store: *const resources.Store, key: Text, removed: []const [2]usize) !void {
    var storage = std.heap.ArenaAllocator.init(t.allocator);
    defer storage.deinit();
    const a = storage.allocator();
    var path: [resources.max_name]u8 = undefined;
    const bytes = try store.get(try std.fmt.bufPrint(&path, "{s}.glb", .{key}), .model);
    var model = try @import("core/assets/glb.zig").parseForUpload(a, a, bytes);
    const before = model;
    try @import("presentation/room_displays.zig").prepare(a, key, &model);
    try t.expect(before.vertices.ptr == model.vertices.ptr);
    var i: usize = 0;
    var j: usize = 0;
    for (removed) |span| {
        try t.expectEqualSlices(u32, before.indices[i..span[0]], model.indices[j..][0 .. span[0] - i]);
        j += span[0] - i;
        i = span[1];
    }
    try t.expectEqualSlices(u32, before.indices[i..], model.indices[j..]);
    for (before.surfaces, model.surfaces, 0..) |old, new, slot| {
        const dropped: u32 = @intCast(i - j);
        try t.expectEqual(if (slot == 0) old.first else old.first - dropped, new.first);
        try t.expectEqual(if (slot == 0) old.count - dropped else old.count, new.count);
    }
}

test "both owner outfits have articulated walking, crouching, crawling, sitting and swimming poses" {
    const a = t.allocator;
    const path = t.environ.getAlloc(a, "PARK_TEST_MODELS") catch |err| switch (err) {
        error.EnvironmentVariableMissing => return error.SkipZigTest,
        else => return err,
    };
    defer a.free(path);
    var store = try resources.Store.open(a, t.io, path);
    defer store.deinit();

    // An ordinary bank on the reserve island rises 55 cm per metre.
    // Exercise it from both sides and across the slope with the real skin.
    var grid = try @import("world/world_grid.zig").Grid.init(a, 8, 2, 0);
    defer grid.deinit();
    for (grid.heights, 0..) |*h, i| h.* = 1 + 1.1 * @as(f32, @floatFromInt(i % 9));
    var bank: @import("park").map.Map = undefined;
    bank.init();
    defer bank.deinit();
    const bytes = try grid.bake(a, &bank);
    defer a.free(bytes);

    const owner = @import("presentation/animation/owner_rig.zig");
    const data = @import("core/assets/model_data.zig");
    const geo = @import("presentation/rendering/mesh.zig");
    for ([_]Text{ "assets/people/owner_park.glb", "assets/people/owner.glb" }) |model_name| {
        var storage = std.heap.ArenaAllocator.init(a);
        defer storage.deinit();
        const model = try @import("core/assets/glb.zig").parse(storage.allocator(), try store.get(model_name, .model));
        const rig = try owner.Rig.init(&model);
        const surface = model.surfaces[0];
        try t.expect(surface.albedo != null and surface.orm != null and surface.normal != null);
        var palette: [data.max_bones]data.Mat4 = undefined;
        const skin = palette[0..model.bones.len];
        // Idle free look turns the head while retaining the feet and sling.
        const idle = @import("game/player/owner.zig").State{ .mode = .foot };
        var resting = owner.State{};
        _ = rig.sample(&resting, &idle, @splat(0), 0, 0, .{}, null, skin);
        var looking = resting;
        const front = rig.sample(&resting, &idle, @splat(0), 0, 0.25, .{}, null, skin);
        const head = skin[rig.index.get(.Head)];
        const foot = skin[rig.index.get(.foot_l)];
        const side = rig.sample(&looking, &idle, @splat(0), 0.8, 0.25, .{}, null, skin);
        try t.expect(looking.glance > 0.4 and looking.heading == 0);
        try t.expect(!std.meta.eql(head, skin[rig.index.get(.Head)]));
        try t.expectEqual(foot, skin[rig.index.get(.foot_l)]);
        try t.expectEqualDeep(front.back, side.back);

        for ([_]@import("game/player/owner.zig").State{
            .{ .mode = .foot },
            .{ .mode = .foot, .speed = 1.6 },
            .{ .mode = .foot, .speed = 3.01 },
            .{ .mode = .foot, .speed = 4.42 },
            .{ .mode = .foot, .stance = .crouch },
            .{ .mode = .foot, .stance = .prone },
            .{ .mode = .foot, .stance = .prone, .speed = 0.45 },
            .{ .mode = .sitting },
            .{ .mode = .foot, .swimming = true },
            .{ .mode = .foot, .swimming = true, .speed = 1.3 },
        }) |p| {
            var state = owner.State{};
            const start = rig.sample(&state, &p, @splat(0), 0, 0, .{}, null, skin);
            const step = rig.sample(&state, &p, @splat(0), 0, 0.13, .{}, null, skin);
            if (p.speed > 0) try t.expect(state.stride > 0 and !std.meta.eql(start.back, step.back));

            // Exercise the same four-weight skinning as the vertex shader.
            var floor: f32 = 10;
            var height: f32 = -10;
            for (model.vertices) |vertex| {
                var pos: data.Vec = @splat(0);
                for (vertex.joints, vertex.weights) |i, weight| {
                    if (weight == 0) continue;
                    pos = geo.add(pos, geo.mul(@import("presentation/rendering/bounds.zig").point(skin[i], vertex.position), weight));
                }
                for (pos) |v| try t.expect(@abs(v) < 3);
                floor = @min(floor, pos[1]);
                height = @max(height, pos[1]);
            }
            if (p.swimming) {
                try t.expect(floor < 1.12 and height > 1.12);
            } else {
                try t.expect(floor > -0.04 and floor < 0.10);
                switch (p.stance) {
                    .stand => try t.expect(height > 1.45 and height < 1.90),
                    .crouch => try t.expect(height > 0.90 and height < 1.20),
                    .prone => try t.expect(height > 0.40 and height < 0.70),
                }
            }
            if (p.stance != .prone) continue;
            const base: data.Vec = .{ 8, @floatCast(bank.groundY(8, 8)), 8 };
            for (0..8) |direction| {
                const yaw = @as(f32, @floatFromInt(direction)) * (std.math.pi / 4.0);
                state = .{};
                _ = rig.sample(&state, &p, base, yaw, 0, .{}, &bank, skin);
                _ = rig.sample(&state, &p, base, yaw, 0.13, .{}, &bank, skin);
                var low: f64 = 10;
                var high: f64 = -10;
                for (model.vertices) |vertex| {
                    var local: data.Vec = @splat(0);
                    for (vertex.joints, vertex.weights) |i, weight| {
                        if (weight != 0) local = geo.add(local, geo.mul(@import("presentation/rendering/bounds.zig").point(skin[i], vertex.position), weight));
                    }
                    const pos = geo.local(base, yaw, local);
                    const dy = pos[1] - bank.groundY(pos[0], pos[2]);
                    low = @min(low, dy);
                    high = @max(high, dy);
                }
                try t.expect(low > -0.05 and low < 0.12);
                try t.expect(high > 0.40 and high < 0.80);
            }
        }
    }
}
