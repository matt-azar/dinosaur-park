//! What kind of land a place is, read from the map as it stands. Nothing is
//! stored or set by the island generator, so a mountain the player raises, a
//! forest they plant or a pond they dig counts from that moment. Animals'
//! niches and any name for a biome are built on these readings.
const std = @import("std");
const Map = @import("park").map.Map;

/// How far around a place counts as its surroundings, in cells.
pub const around = 6;

/// The share of land cells around a cell with trees. On a new island open
/// country has under 0.04 and a forest over 0.12.
pub fn cover(m: *const Map, x: i64, z: i64) f64 {
    return m.treeFraction(x, z, around);
}

/// Meters above the sea.
pub fn height(m: *const Map, x: i64, z: i64) f64 {
    return m.cellHeight(x, z) - m.water_level;
}

/// The mean grade around a cell, 1 for a slope of one in two or more.
pub fn steepness(m: *const Map, x: i64, z: i64) f64 {
    var sum: f64 = 0;
    var count: f64 = 0;
    for ([_]i64{ -3, 0, 3 }) |dz| for ([_]i64{ -3, 0, 3 }) |dx| {
        if (!m.inBounds(x + dx, z + dz)) continue;
        sum += m.cellSlope(x + dx, z + dz);
        count += 1;
    };
    return @min(1, 2 * sum / (@max(1, count) * m.cellSize()));
}

/// Cells to water, or `reach` with none that near. Looks along lines
/// outward, nearest first, so by a shore it is done in a few steps. A pond
/// a few cells wide can slip between two lines at the far end. Fresh water
/// is known once the regions are: call `Map.settle` before asking on workers.
pub fn waterWithin(m: *Map, x: i64, z: i64, reach: i64, coast: bool) f64 {
    var r: i64 = 0;
    while (r < reach) : (r += if (r < 8) 1 else 2) {
        const far: f64 = @floatFromInt(r);
        var i: usize = 0;
        while (i < rays.len) : (i += if (r < 8) 2 else 1) {
            const ax = x + @as(i64, @intFromFloat(@round(rays[i][0] * far)));
            const az = z + @as(i64, @intFromFloat(@round(rays[i][1] * far)));
            if (if (coast) m.isWater(ax, az) else m.isFresh(ax, az)) return far;
        }
    }
    return @floatFromInt(reach);
}

const rays = blk: {
    var out: [32][2]f64 = undefined;
    for (&out, 0..) |*ray, i| {
        const angle = std.math.tau * @as(f64, i) / 32.0;
        ray.* = .{ @cos(angle), @sin(angle) };
    }
    break :blk out;
};
