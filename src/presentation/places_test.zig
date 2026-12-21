//! CPU checks of the correspondence between SCN1, MAP1 and model space.
const std = @import("std");
const t = std.testing;
const park = @import("park");
const cells = park.map;
const places = @import("places.zig");
const data = @import("../core/assets/model_data.zig");
const Row = @import("scenery.zig").Row;
const Text = []const u8;

const model = data.Bounds{
    .min = .{ -1, -1, -2 },
    .max = .{ 3, 5, 0 },
};

const sample = Row{
    .kind = .building,
    .variant = 208,
    .rgb = 0,
    .x = 30,
    .y = 1.5,
    .z = 20,
    .yaw = std.math.pi / 2.0,
    .width = 4,
    .height = 3.674504,
    .depth = 2,
};

test "a shared style byte needs the local footprint and the roof height, even after releasing the index file" {
    const input =
        \\[{"id":"billboard","variant":208,"width":4,"height":3.674504,"depth":2},
        \\ {"id":"fossil_museum","variant":208,"width":6,"height":5.073124,"depth":6},
        \\ {"id":"food_stand","variant":166,"width":4,"height":3.6,"depth":4},
        \\ {"id":"food_stand","theme":"orchard","variant":166,"width":4,"height":3.33711696,"depth":4},
        \\ {"id":"gt","variant":0,"width":4,"height":2.5,"depth":4}]
    ;
    var bytes = input.*;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const index = try places.Index.parse(arena.allocator(), &bytes);
    @memset(&bytes, 0);
    var row = sample;
    try t.expectEqual(null, places.key(&.{}, row));
    try t.expectEqualStrings("buildings/billboard", places.key(&index, row).?);
    const p = places.place(row, model);
    try t.expectEqual(places.Placement{ .position = .{ 30, 1.5, 20 }, .yaw = std.math.pi / 2.0 }, p);
    std.mem.swap(f32, &row.width, &row.depth);
    try t.expectEqual(null, places.key(&index, row));
    row.width = 6;
    row.depth = 6;
    row.height = 5.07312393;
    try t.expectEqualStrings("buildings/fossil_museum", places.key(&index, row).?);
    row.width = 4;
    row.depth = 4;
    row.variant = 166;
    try t.expectEqual(null, places.key(&index, row));
    row.height = 3.337117;
    try t.expectEqualStrings("buildings/food_stand_orchard", places.key(&index, row).?);
    row.height = 3.6;
    try t.expectEqualStrings("buildings/food_stand", places.key(&index, row).?);
    row.variant = 0;
    row.height = 2.5;
    try t.expectEqualStrings("buildings/gt", places.key(&index, row).?);
    row.kind = .pad;
    try t.expectEqual(null, places.key(&index, row));
}

test "the index rejects unsafe names, bad hashes, impossible lots and indistinguishable models" {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Text{
        \\[{"id":"../x","variant":0,"width":4,"height":3,"depth":2}]
        ,
        \\[{"id":"food_stand","theme":"../x","variant":166,"width":4,"height":3,"depth":2}]
        ,
        \\[{"id":"billboard","variant":209,"width":4,"height":3,"depth":2}]
        ,
        \\[{"id":"billboard","variant":208,"width":0,"height":3,"depth":2}]
        ,
        \\[{"id":"billboard","variant":208,"width":4,"height":3,"depth":257}]
    }) |json| try t.expectError(error.InvalidBuildingIndex, places.Index.parse(a, json));
    try t.expectError(error.AmbiguousBuildingIndex, places.Index.parse(a,
        \\[{"id":"billboard","variant":208,"width":4,"height":3,"depth":2},
        \\ {"id":"fossil_museum","variant":208,"width":4,"height":3.0001,"depth":2}]
    ));
}

test "local tree bounds preserve the trunk pivot and generated rocks recover their width in meters" {
    var row = sample;
    row.kind = .giant;
    row.variant = 1;
    row.height = 9;
    const name = places.key(&.{}, row).?;
    try t.expectEqualStrings("environment/giant_c", name);
    const tree = places.place(row, model);
    try t.expectEqual(data.Vec{ 30, 1.5, 20 }, tree.position);
    try t.expectEqual(data.Vec{ 1, 1.5, 1 }, tree.scale);
    try t.expectEqual(row.yaw, tree.yaw);
    row.kind = .cycad;
    row.variant = 2;
    try t.expectEqual(null, places.key(&.{}, row));
    for (0..5) |shape| {
        var width: f32 = 0.6;
        for (0..8) |size| {
            row = @import("../world/generation/forest.zig").rockRow(23, 1, 2, &.{ 1, 1, 1, 1 }, 0, @intCast(shape), @intCast(size));
            const rock = places.place(row, model);
            for (rock.scale) |v| try t.expectApproxEqAbs(width, v, 1e-6);
            try t.expectEqual(row.yaw, rock.yaw);
            try t.expectEqual(row.y, rock.position[1]);
            width *= 1.4;
        }
    }
}

test "the fleet uses eight fitted shells at the simulation heading and ground contact" {
    const Role = @import("../game/simulation/entities.zig").Role;
    var count: usize = 0;
    for (std.enums.values(Role)) |role| {
        if (places.vehicleKey(role) == null) continue;
        count += 1;
        const p = places.vehicle(.{ 7, 3, 2 }, -0.42);
        try t.expectEqual(places.Placement{ .position = .{ 7, 3, 2 }, .yaw = -0.42 }, p);
    }
    try t.expectEqual(8, count);
    try t.expectEqualStrings("environment/old_truck", places.vehicleKey(.old_truck).?);
    try t.expectEqualStrings("environment/security_cart", places.vehicleKey(.security).?);
    try t.expectEqualStrings("environment/medic_buggy", places.vehicleKey(.medic).?);
    try t.expectEqual(null, places.vehicleKey(.guard));
}

test "a rotated pad retains world-space docking offsets and a construction site stays empty" {
    var row = sample;
    row.kind = .pad;
    row.variant = @import("landmarks.zig").variantId("helipad");
    const helicopter = places.docked(row, "buildings/helipad").?;
    try t.expectEqualStrings("environment/helicopter", helicopter.name);
    try t.expectEqual(places.Placement{ .position = .{ 30, 1.8, 20 }, .yaw = std.math.pi }, helicopter.placement);
    row.variant = @import("landmarks.zig").variantId("balloon_field");
    const balloon = places.docked(row, "buildings/balloon_field").?;
    try t.expectEqualStrings("environment/balloon", balloon.name);
    try t.expectEqual(places.Placement{ .position = .{ 30, 1.7, 19.7 }, .yaw = 0 }, balloon.placement);
    row.variant = @import("landmarks.zig").construction;
    try t.expectEqual(null, places.docked(row, "buildings/helipad"));
}

const Pieces = struct {
    const List = struct { worlds: [8]data.Mat4 = undefined, len: usize = 0 };
    lists: [places.fence_keys.len]List = @splat(.{}),

    fn list(self: *Pieces, name: Text) *List {
        for (places.fence_keys, 0..) |path, i| if (std.mem.eql(u8, path, name)) return &self.lists[i];
        unreachable;
    }

    pub fn fence(self: *Pieces, name: Text, world: data.Mat4) !void {
        for (world) |v| try t.expect(std.math.isFinite(v));
        const entries = self.list(name);
        entries.worlds[entries.len] = world;
        entries.len += 1;
    }

    fn named(self: *Pieces, comptime name: Text) []const data.Mat4 {
        const entries = self.list("environment/" ++ name);
        return entries.worlds[0..entries.len];
    }
};

test "shared posts, sloped panels, open gate stacks, road crossings and bollards match the map" {
    const n = 5;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    var heights = park.storage.host.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((n + 1) * (n + 1));
    @memset(heights.itemsMut(), 1);
    heights.itemsMut()[n + 1] = -1;
    try t.expect(m.setHeights(&heights, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    m.fence_h[n] = cells.FENCE_BASIC;
    @memset(m.fence_h[n + 1 .. 2 * n], cells.FENCE_HIGH);
    @memset(m.gate_h[n + 1 .. n + 4], 1);
    @memset(m.open_h[n + 1 .. n + 4], 1);
    // Turn the last section along +Z, sharing the post at the map boundary.
    m.fence_v[n + 1 + n] = cells.FENCE_BASIC;
    m.fence_v[3 * (n + 1) + 1] = cells.FENCE_BASIC;
    m.flags[3 * n] |= cells.ROAD;
    m.flags[3 * n + 1] |= cells.ROAD;
    m.flags[3 * n + 3] |= cells.BOLLARD | cells.PATH;
    m.flags[2 * n + 3] |= cells.PATH;
    var pieces = Pieces{};
    var piers = @import("rendering/mesh.zig").Mesh.init(t.allocator);
    defer piers.deinit();
    try places.fences(m, &pieces, &piers);
    try t.expect(piers.vertices.items.len > 0);
    try t.expectEqual(4, pieces.named("basic_post").len);
    try t.expectEqual(3, pieces.named("tall_post").len);
    const rails = pieces.named("basic_panel");
    try t.expectEqual(2, rails.len);
    try t.expectEqual(0.5, rails[0][1]); // One meter of rise over two meters.
    try t.expectEqual(1.1, rails[0][13]); // First end stands at the waterline.
    try t.expectEqual(1, rails[1][2]); // Along +Z.
    try t.expectEqual(-1, rails[1][8]);
    try t.expectEqual(2, pieces.named("tall_gate_end").len);
    try t.expectEqual(3, pieces.named("tall_gate_frame").len);
    const leaves = pieces.named("gate_slide_high");
    try t.expectEqual(3, leaves.len);
    try t.expectEqual(1, leaves[0][12]);
    try t.expectEqual(1, leaves[1][12]);
    try t.expectEqual(9, leaves[2][12]);
    try t.expectApproxEqAbs(@as(f32, 0.17), leaves[1][14] - leaves[0][14], 1e-6);
    const closed = pieces.named("gate_slide")[0];
    try t.expectEqual(1.7, closed[12]);
    try t.expectEqual(7, closed[14]);
    const pair = pieces.named("bollard");
    try t.expectEqual(2, pair.len);
    try t.expectEqual(6.5, pair[0][12]);
    try t.expectEqual(7.5, pair[1][12]);

    const terrain = @import("terrain.zig");
    var mesh = @import("rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const counts = try terrain.addWithFences(&mesh, m, false);
    try t.expectEqual(7, counts.fences);
    try t.expectEqual(4, counts.gates);
    const base = mesh.vertices.items.len;
    mesh.clear();
    try t.expectEqual(counts, try terrain.add(&mesh, m));
    try t.expect(mesh.vertices.items.len > base);
}
