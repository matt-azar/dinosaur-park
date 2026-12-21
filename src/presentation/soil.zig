//! How dry the ground of a new island looks right now. The save says only how
//! damp the soil was made (`Climate`). The trees that stand on it decide the
//! rest (Matt, 2026-12-21: what counts as a biome depends on the terrain and
//! vegetation themselves): a wood planted on the savanna turns its grass
//! green, and one felled leaves a meadow or dry plain behind.
const std = @import("std");
const park = @import("park");
const climate = @import("../world/generation/climate.zig");
const land = @import("../world/land.zig");
const Map = park.map.Map;

/// Cells around a place whose trees and water decide its cover. Whoever keeps
/// drawn ground between edits must look this far for a change.
pub const reach = land.around;

pub const Soil = struct {
    /// 0 to 1: golden savanna grass, and deep green woodland grass.
    parched: f64,
    shaded: f64,
};

/// The soil at a place in cells, on an island whose climate is known.
pub fn at(m: *const Map, ground: climate.Climate, x: f64, z: f64) Soil {
    const cover = land.cover(m, @intFromFloat(@floor(x)), @intFromFloat(@floor(z)));
    return .{
        .parched = ground.savanna(x, z) * (1 - climate.smooth(0.055, 0.12, cover)),
        .shaded = climate.smooth(0.04, 0.14, cover),
    };
}

test "trees planted on dry soil green it and felling them dries it again" {
    const t = std.testing;
    const n = 64;
    var m: Map = undefined;
    m.init();
    defer m.deinit();
    const Packed = park.storage.host.PackedFloat32Array;
    var hs = Packed.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(4)));
    defer hs.deinit();
    try t.expect(m.setHeights(&hs, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    const dry: [17 * 17]u8 = @splat(0);
    const ground = try climate.Climate.read(&dry, n);
    try t.expectEqual(Soil{ .parched = 1, .shaded = 0 }, at(&m, ground, 32, 32));
    for (20..44) |z| for (20..44) |x| {
        if ((x + z) % 5 == 0) m.tree[z * n + x] = park.map.TREE;
    };
    try t.expectEqual(Soil{ .parched = 0, .shaded = 1 }, at(&m, ground, 32, 32));
    try t.expectEqual(1, at(&m, ground, 8, 8).parched);
    @memset(m.tree, 0);
    try t.expectEqual(1, at(&m, ground, 32, 32).parched);
}
