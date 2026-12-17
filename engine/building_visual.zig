//! Project a catalog lot into the same SCN1 space as park_scenery.gd.
//! Each lot turns around its center. Dimensions stay in local meters.
const std = @import("std");
const Building = @import("data/building.zig").Building;
const scenery = @import("viewer/scenery.zig");
const landmarks = @import("viewer/landmarks.zig");
const design = @import("venue_design.zig");

const Shape = struct { kind: scenery.Kind, height: f32 };

// Roof heights in meters from the demo and showcase SCN1 captures. For
// buildings outside both parks, use the environment mesh AABB's upper Y.
// An ID lookup also works with a reordered or extended catalog.
const shapes = std.StaticStringMap(Shape).initComptime([_]struct { []const u8, Shape }{
    .{ "entrance", .{ .kind = .gate, .height = 6.513721 } },
    .{ "entrance_small", .{ .kind = .gate, .height = 4.8 } },
    .{ "food_stand", .{ .kind = .building, .height = 3.6 } },
    .{ "restroom", .{ .kind = .building, .height = 3.1 } },
    .{ "first_aid", .{ .kind = .building, .height = 3.05884 } },
    .{ "helipad", .{ .kind = .pad, .height = 3.2904859 } },
    .{ "souvenir_shop", .{ .kind = .building, .height = 4.3 } },
    .{ "drinks_stand", .{ .kind = .building, .height = 3.32 } },
    .{ "restaurant", .{ .kind = .building, .height = 4.4 } },
    .{ "picnic_area", .{ .kind = .pad, .height = 2.416093 } },
    .{ "garden", .{ .kind = .garden, .height = 1.020003 } },
    .{ "grand_garden", .{ .kind = .garden, .height = 2.9000182 } },
    .{ "flower_garden", .{ .kind = .garden, .height = 1.158981 } },
    .{ "topiary", .{ .kind = .garden, .height = 2.902623 } },
    .{ "statue", .{ .kind = .building, .height = 3.135698 } },
    .{ "fossil_display", .{ .kind = .building, .height = 3.56375 } },
    .{ "egg_sculpture", .{ .kind = .building, .height = 0.875648 } },
    .{ "gazebo", .{ .kind = .platform, .height = 3.806683 } },
    .{ "dig_pit", .{ .kind = .pad, .height = 3.551109 } },
    .{ "playground", .{ .kind = .pad, .height = 4.372019 } },
    .{ "fossil_museum", .{ .kind = .building, .height = 5.073124 } },
    .{ "resort", .{ .kind = .building, .height = 11.730824 } },
    .{ "viewing_platform", .{ .kind = .platform, .height = 4.5 } },
    .{ "viewing_tower", .{ .kind = .tower, .height = 12.5 } },
    .{ "viewing_dome", .{ .kind = .dome, .height = 3.427383 } },
    .{ "dome_entrance", .{ .kind = .building, .height = 2.532962 } },
    .{ "shelter", .{ .kind = .building, .height = 4.15 } },
    .{ "tour_station", .{ .kind = .building, .height = 3.6 } },
    .{ "balloon_field", .{ .kind = .pad, .height = 4.0864186 } },
    .{ "herbivore_feeder", .{ .kind = .pad, .height = 1.35 } },
    .{ "carnivore_feeder", .{ .kind = .pad, .height = 2 } },
    .{ "fossil_lab", .{ .kind = .building, .height = 3.7 } },
    .{ "hatchery", .{ .kind = .building, .height = 3.2050002 } },
    .{ "rd_workshop", .{ .kind = .building, .height = 3.910964 } },
    .{ "ranger_station", .{ .kind = .building, .height = 9.699234 } },
    .{ "ranger_station_small", .{ .kind = .building, .height = 6.6 } },
    .{ "cleaning_hut", .{ .kind = .building, .height = 3.298246 } },
    .{ "bus_depot", .{ .kind = .building, .height = 4.044449 } },
    .{ "bus_stop", .{ .kind = .platform, .height = 2.660614 } },
    .{ "maintenance", .{ .kind = .building, .height = 6.346188 } },
    .{ "maintenance_small", .{ .kind = .building, .height = 2.932988 } },
    .{ "landscaping_shed", .{ .kind = .building, .height = 2.922342 } },
    .{ "guest_office", .{ .kind = .building, .height = 3.415725 } },
    .{ "security_post", .{ .kind = .building, .height = 5.067402 } },
    .{ "camp_cabin", .{ .kind = .building, .height = 3.66651 } },
    .{ "ruin_lab", .{ .kind = .building, .height = 4.295288 } },
    .{ "ruin_bunkhouse", .{ .kind = .building, .height = 4.44737 } },
    .{ "ruin_relay", .{ .kind = .building, .height = 9.321953 } },
    .{ "ruin_tank", .{ .kind = .tower, .height = 8.5571 } },
    .{ "ruin_truck", .{ .kind = .building, .height = 2.075625 } },
    .{ "ruin_shed", .{ .kind = .building, .height = 2.55977 } },
    .{ "ruin_garage", .{ .kind = .building, .height = 4.095017 } },
    .{ "camp_tower", .{ .kind = .tower, .height = 12.5 } },
    .{ "billboard", .{ .kind = .building, .height = 3.674504 } },
    .{ "staff_lodge", .{ .kind = .building, .height = 9.845318 } },
    .{ "park_hq", .{ .kind = .building, .height = 6.75 } },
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
    const shape = shapes.get(b.id) orelse Shape{ .kind = .building, .height = 3.6 };
    const width = @as(f64, @floatFromInt(b.size[0])) * cell;
    const depth = @as(f64, @floatFromInt(b.size[1])) * cell;
    const turned = rotation % 2 != 0;
    return .{
        .x = @floatCast(@as(f64, @floatFromInt(x)) * cell + 0.5 * (if (turned) depth else width)),
        .z = @floatCast(@as(f64, @floatFromInt(z)) * cell + 0.5 * (if (turned) width else depth)),
        .y = @floatCast(y),
        .width = @floatCast(width),
        .depth = @floatCast(depth),
        .height = if (special) style.height(b.id) else if (complete) shape.height else 2.5,
        .yaw = @floatCast(@as(f64, @floatFromInt(rotation)) * (std.math.pi / 2.0)),
        .kind = if (complete) shape.kind else .pad,
        .variant = if (complete) landmarks.variantId(b.id) else landmarks.construction,
        .rgb = if (special) style.accent() else plaster(b.color),
    };
}

test "the entrance turns at a fixed origin using its footprint and preserves SCN1 color and height" {
    const t = std.testing;
    var catalog = try @import("catalog.zig").Catalog.defaults(t.allocator);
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
    const geo = @import("viewer/mesh.zig");
    var catalog = try @import("catalog.zig").Catalog.defaults(t.allocator);
    defer catalog.deinit();
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    const data = catalog.data();
    for (data.buildings) |*b| {
        try t.expect(shapes.has(b.id));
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
