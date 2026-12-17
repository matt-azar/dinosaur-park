//! Project a catalog lot into the same SCN1 space as park_scenery.gd.
//! Each lot turns around its center. Dimensions stay in local meters.
const std = @import("std");
const Building = @import("../../data/building.zig").Building;
const scenery = @import("scenery.zig");
const landmarks = @import("landmarks.zig");
const design = @import("../game/buildings/venue_design.zig");

const roofs = @import("../../data/roof_heights.zig").juniper;

// The fallback renderer needs the shape family as well as the measured roof.
// Keep construction frames and landmarks independent of model availability.
const kinds = std.StaticStringMap(scenery.Kind).initComptime([_]struct { []const u8, scenery.Kind }{
    .{ "entrance", .gate },
    .{ "entrance_small", .gate },
    .{ "helipad", .pad },
    .{ "picnic_area", .pad },
    .{ "garden", .garden },
    .{ "grand_garden", .garden },
    .{ "flower_garden", .garden },
    .{ "topiary", .garden },
    .{ "gazebo", .platform },
    .{ "dig_pit", .pad },
    .{ "playground", .pad },
    .{ "viewing_platform", .platform },
    .{ "viewing_tower", .tower },
    .{ "viewing_dome", .dome },
    .{ "balloon_field", .pad },
    .{ "herbivore_feeder", .pad },
    .{ "carnivore_feeder", .pad },
    .{ "bus_stop", .platform },
    .{ "ruin_tank", .tower },
    .{ "camp_tower", .tower },
});

// Palette.CREAM_PLASTER.lerp(accent, 0.45), packed as 0xRRGGBB.
fn plaster(accent: [3]f32) u32 {
    var rgb: u32 = 0;
    inline for ([_]f32{ 233, 220, 192 }, 0..) |channel, i| {
        rgb = (rgb << 8) | @as(u32, @intFromFloat(@round(std.math.lerp(channel / 255, accent[i], 0.45) * 255)));
    }
    return rgb;
}

pub fn row(b: *const Building, x: u16, z: u16, rotation: u8, cell: f64, y: f64, complete: bool) scenery.Row {
    return styled(b, x, z, rotation, cell, y, complete, .juniper);
}

pub fn styled(b: *const Building, x: u16, z: u16, rotation: u8, cell: f64, y: f64, complete: bool, style: design.Style) scenery.Row {
    std.debug.assert(rotation < 4);
    const special = complete and style != .juniper and design.themed(b.id);
    const width = @as(f64, @floatFromInt(b.size[0])) * cell;
    const depth = @as(f64, @floatFromInt(b.size[1])) * cell;
    const turned = rotation % 2 != 0;
    return .{
        .x = @floatCast(@as(f64, @floatFromInt(x)) * cell + 0.5 * (if (turned) depth else width)),
        .z = @floatCast(@as(f64, @floatFromInt(z)) * cell + 0.5 * (if (turned) width else depth)),
        .y = @floatCast(y),
        .width = @floatCast(width),
        .depth = @floatCast(depth),
        .height = if (special) style.height(b.id) else if (complete) roofs.get(b.id) orelse 3.6 else 2.5,
        .yaw = @floatCast(@as(f64, @floatFromInt(rotation)) * (std.math.pi / 2.0)),
        .kind = if (complete) kinds.get(b.id) orelse .building else .pad,
        .variant = if (complete) landmarks.variantId(b.id) else landmarks.construction,
        .rgb = if (special) style.accent() else plaster(b.color),
    };
}

test "the entrance turns at a fixed origin using its footprint and preserves SCN1 color and height" {
    const t = std.testing;
    var catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    const gate = catalog.data().buildingById("entrance").?;
    for (0..4) |turn| {
        const r = row(gate, 2, 7, @intCast(turn), 2, 1.25, true);
        try t.expectEqual(scenery.Kind.gate, r.kind);
        try t.expectEqual(245, r.variant);
        try t.expectEqual(0xbfa98c, r.rgb);
        try t.expectEqual(10, r.width);
        try t.expectEqual(12, r.depth);
        try t.expectEqual(6.513721, r.height);
        try t.expectEqual(@as(f32, if (turn % 2 == 0) 9 else 10), r.x);
        try t.expectEqual(@as(f32, if (turn % 2 == 0) 20 else 19), r.z);
        try t.expectEqual(1.25, r.y);
        try t.expectApproxEqAbs(@as(f32, @floatFromInt(turn)) * (std.math.pi / 2.0), r.yaw, 1e-6);
    }
}

test "all catalog lots and construction frames survive SCN1 and produce bounded static meshes" {
    const t = std.testing;
    const geo = @import("rendering/mesh.zig");
    var catalog = try @import("../integration/catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const data = catalog.data();
    for (data.buildings) |*b| {
        try t.expect(roofs.has(b.id));
        const site = row(b, 9, 11, 1, data.settings.cell, 2, false);
        const venue = row(b, 9, 11, 1, data.settings.cell, 2, true);
        try t.expectEqual(site.x, venue.x);
        try t.expectEqual(site.z, venue.z);
        try t.expectEqual(site.width, venue.width);
        try t.expectEqual(site.depth, venue.depth);
        try t.expect(site.kind != venue.kind or site.variant != venue.variant);
        const bytes = try scenery.Scenery.encode(t.allocator, &.{ site, venue });
        defer t.allocator.free(bytes);
        var scene = try scenery.Scenery.init(t.allocator, bytes);
        defer scene.deinit();
        try t.expectEqualDeep(site, scene.rows[0]);
        try t.expectEqualDeep(venue, scene.rows[1]);
        for (scene.rows) |r| {
            mesh.clear();
            try landmarks.addPark(&mesh, &.{r});
            const triangles = mesh.vertices.items.len / 3;
            try t.expect(triangles > 0 and triangles < 300);
            var height: f32 = 0;
            for (mesh.vertices.items) |vertex| {
                const q = geo.local(.{ 0, 0, 0 }, -r.yaw, geo.sub(vertex.pos, .{ r.x, r.y, r.z }));
                try t.expect(@abs(q[0]) <= 0.6 * r.width and @abs(q[2]) <= 0.6 * r.depth);
                try t.expect(q[1] >= -0.27 * r.height and q[1] <= 1.01 * r.height);
                try t.expectApproxEqAbs(@as(f32, 1), geo.dot(vertex.normal, vertex.normal), 1e-4);
                height = @max(height, q[1]);
            }
            try t.expect(height >= 0.99 * r.height);
        }
    }
}
