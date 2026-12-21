//! How dry the ground of a new island looks right now. The save says only how
//! damp the soil was made (`Climate`). The trees that stand on it decide the
//! rest (Matt, 2026-12-21: what counts as a biome depends on the terrain and
//! vegetation themselves): a wood planted on the savanna turns its grass
//! green, and one felled leaves a meadow or dry plain behind.
const std = @import("std");
const park = @import("park");
const climate = @import("../world/generation/climate.zig");
const Map = park.map.Map;

/// Cells around a place whose trees shade its ground. Whoever keeps drawn
/// ground between edits must look this far for a change.
pub const reach = 6;

pub const Soil = struct {
    /// 0 to 1: golden savanna grass, and deep green woodland grass.
    parched: f64,
    shaded: f64,
};

/// The soil at a place in cells, on an island whose climate is known.
pub fn at(m: *const Map, ground: climate.Climate, x: f64, z: f64) Soil {
    const cover = trees(m, x, z);
    return .{
        .parched = ground.savanna(x, z) * (1 - climate.smooth(0.055, 0.12, cover)),
        .shaded = climate.smooth(0.04, 0.14, cover),
    };
}

/// The share of cells within `reach` that hold a tree.
fn trees(m: *const Map, x: f64, z: f64) f64 {
    const cx: i64 = @intFromFloat(@floor(x));
    const cz: i64 = @intFromFloat(@floor(z));
    var count: u32 = 0;
    var cells: u32 = 0;
    var dz: i64 = -reach;
    while (dz <= reach) : (dz += 1) {
        var dx: i64 = -reach;
        while (dx <= reach) : (dx += 1) {
            if (dx * dx + dz * dz > reach * reach) continue;
            cells += 1;
            const i = cx + dx;
            const j = cz + dz;
            if (i < 0 or j < 0 or i >= m.n or j >= m.n) continue;
            count += @intFromBool(m.tree[m.index(i, j)] != 0);
        }
    }
    return @as(f64, @floatFromInt(count)) / @as(f64, @floatFromInt(cells));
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
