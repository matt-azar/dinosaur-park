//! Height in meters at each grid corner. A seed places a mountain range
//! and an inland basin on opposite sides of an island. Warped gradient
//! noise shapes their spurs and banks as well as smaller hills and bays.
//! No shared random stream, so visiting the corners in any order is safe.
//! Rain erosion (`erode`) then wears the whole island, its drops drawn
//! from the seed alone.
const std = @import("std");
const park = @import("park");
const erosion = park.erosion;
const climate = @import("climate.zig");
const rng = park.rng;

fn mix64(value: u64) u64 {
    var v = value;
    v = (v ^ (v >> 30)) *% 0xbf58476d1ce4e5b9;
    v = (v ^ (v >> 27)) *% 0x94d049bb133111eb;
    return v ^ (v >> 31);
}

fn sample(seed: u64, channel: u64) f64 {
    return @as(f64, @floatFromInt(mix64(seed +% channel *% 0x9e3779b97f4a7c15) >> 11)) * 0x1p-53;
}

/// The map's border ring sinks into the sea, and heights stay in range.
fn seaward(n: f64, x: f64, z: f64, h: f64) f64 {
    const border = @min(x, z, n - x, n - z);
    return std.math.clamp(blend(-4, h, smooth(1, 6, border)), -6, 72);
}

fn sq(x: f64) f64 {
    return x * x;
}

fn blend(a: f64, b: f64, t: f64) f64 {
    return a + (b - a) * t;
}

fn smooth(a: f64, b: f64, x: f64) f64 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

fn gradient(seed: u64, i: i64, j: i64, x: f64, z: f64) f64 {
    const hx = @as(u64, @bitCast(i)) *% 0x9e3779b97f4a7c15;
    const hz = @as(u64, @bitCast(j)) *% 0xd1b54a32d192ed03;
    const diagonal = 0.7071067811865476;
    return switch (@as(u3, @truncate(mix64(seed +% hx +% hz)))) {
        0 => x,
        1 => -x,
        2 => z,
        3 => -z,
        4 => (x + z) * diagonal,
        5 => (x - z) * diagonal,
        6 => (z - x) * diagonal,
        7 => (-x - z) * diagonal,
    };
}

fn noise(seed: u64, x: f64, z: f64) f64 {
    const i: i64 = @intFromFloat(@floor(x));
    const j: i64 = @intFromFloat(@floor(z));
    const dx = x - @floor(x);
    const dz = z - @floor(z);
    const u = smooth(0, 1, dx);
    const south = blend(gradient(seed, i, j, dx, dz), gradient(seed, i + 1, j, dx - 1, dz), u);
    const north = blend(gradient(seed, i, j + 1, dx, dz - 1), gradient(seed, i + 1, j + 1, dx - 1, dz - 1), u);
    return blend(south, north, smooth(0, 1, dz));
}

// There is one island generator (Matt, 2026-12-13). A new island
// (`generated`) keeps its own ground at the landing, with no flat square.
// Tests and scripts that build at the nominal landing ask for `leveled`:
// the same island with a calm plain, a beach and a clearing there.
// The built-in parks keep the ground they were made on, stored in
// data/islands, so this generator can change without moving them.
pub const Layout = enum {
    generated,
    leveled,

    /// The calm, dry plain at the landing and the clearing behind it.
    pub fn levels(self: Layout) bool {
        return self == .leveled;
    }
};

const Island = struct {
    seed: u64,
    size: f64,
    peak_x: f64,
    peak_z: f64,
    strike: f64,
    lake_x: f64,
    lake_z: f64,
    breadth: f64,
    layout: Layout,
    uplift: f64,
    span: f64,
    fold: f64,
    lake_depth: f64,

    fn init(seed: u64, n: usize, layout: Layout) Island {
        const side: f64 = if (sample(seed, 1) < 0.5) -1 else 1;
        // On unusually small maps the landing occupies much of the
        // south. Keep the bottom of the basin beyond its gentle approach.
        const size: f64 = @floatFromInt(n);
        const latitude = sample(seed, 6);
        const scale = smooth(96, 310, size);
        const height = sample(seed, 8);
        return .{
            .seed = mix64(seed),
            .size = size,
            .peak_x = 0.5 + side * (0.07 + 0.14 * sample(seed, 2)),
            .peak_z = 0.55 + 0.18 * sample(seed, 3),
            .strike = 1.8 * sample(seed, 4) - 0.9,
            .lake_x = 0.5 - side * (0.135 + 0.093 * sample(seed, 5)),
            .lake_z = @max((42 + 3 * latitude) / size, 0.43 + 0.22 * latitude),
            .breadth = 0.061 + 0.041 * sample(seed, 7),
            .layout = layout,
            .uplift = blend(21, 39, scale) + (29 - 6 * scale) * height,
            .span = 0.195 + 0.112 * sample(seed, 9),
            .fold = 0.115 + 0.055 * sample(seed, 10),
            .lake_depth = 0.092 + 0.065 * sample(seed, 11),
        };
    }

    // Bend the long axis around a spur and vary the banks independently.
    // The outer rim stays continuous even when a cove opens into a valley.
    fn basin(self: Island, u: f64, v: f64, wx: f64, wz: f64, detail: f64) f64 {
        const a = (u - self.lake_x + 0.08 * wx) / (self.breadth * 1.24);
        const b = (v - self.lake_z + 0.054 * wz) / self.lake_depth;
        // Cull beyond the blended rim, in the *bent* coordinate frame.
        // Culling straight across the island can leave a hard cut on a spur.
        if (@abs(b) > 2.8) return 3;
        const bend = self.strike * 0.61 * b + 0.56 * (b * b - 0.24);
        if (@abs(a + bend) > 4.5) return 3;
        const inlet = noise(self.seed ^ 47, 2.4 * a + 0.6 * b, 1.9 * b);
        const x = a + bend + 0.25 * inlet;
        const y = b + 0.14 * detail - 0.16 * inlet;
        const waist = 1 + 0.42 * noise(self.seed ^ 59, b * 2, 0.33);
        return sq(x * waist) + sq(y * 0.88);
    }

    fn elevation(self: Island, x: f64, z: f64) f64 {
        const s = self.seed;
        const n = self.size;
        const u = x / n;
        const v = z / n;
        const wx = noise(s ^ 11, u * 6.4, v * 6.4);
        const wz = noise(s ^ 17, u * 5.8 + 1, v * 5.8);
        const ground = noise(s ^ 23, x / 33, z / 33);
        const detail = noise(s ^ 29, (x + z * 0.5) / 11, (z - x * 0.5) / 11);
        const relief = noise(s ^ 31, u * 4.5 + wx * 0.6, v * 4.5 + wz * 0.6);
        var h = 3.5 + 5.0 * ground + 1.1 * detail + 3.6 * relief;
        // Erode the broad saddles between hills before raising the main
        // range. Neighboring depressions form coves and smaller ponds.
        const wash = 7.8 * smooth(0.154, 0.56, -relief);
        h += 8 * smooth(0.13, 0.54, relief) - wash;

        // Keep the landing and its approaches free of mountains. Steep
        // crests appear where a warped ridge crosses the heart of the range.
        const home = @sqrt(sq(x - n / 2) + sq(z - 22));
        const reach = @min(55, n * 0.3);
        const dx = u - self.peak_x;
        const dz = v - self.peak_z;
        const along = dx + self.strike * dz;
        const across = dz - self.strike * dx + 0.075 * wx;
        const range = 1 - smooth(0, 1, sq((along + 0.052 * wz) / self.span) + sq((across + 0.036 * relief) / self.fold));
        const highland = @max(range, 0.63 * smooth(0.33, 0.62, relief)) * smooth(reach, reach * 1.7, home);
        if (highland > 0) {
            const ridge = noise(s ^ 37, u * 7.6 + wx, v * 7.6 + wz);
            // A narrower range leaves room for valley floors. Fold
            // the flanks into spurs and soften their foot on the plain.
            const strata = noise(s ^ 53, (u + wx * 0.06) * 17, (v + 0.08 * wz) * 18);
            const ribs = sq(@max(0, 1 - @abs(ridge + 0.23 * strata) * 2.1));
            const cliff = highland * (0.55 + 0.45 * highland);
            h += cliff * (self.uplift * (0.51 + 0.49 * ribs) + 7 * detail);
        }

        // A submerged floor with a continuous low rim makes a freshwater
        // lake, even when the rest of the seed has no low-lying valleys.
        const radius = self.basin(u, v, wx, wz, detail);
        if (radius < 2.6) {
            const bed = -2.8 + 5.8 * smooth(0, 1.15, radius) + detail + 0.5 * ground;
            h = blend(bed, h, smooth(1.15, 2.6, radius));
        }

        // Round the map's corners, then carve bays on several scales.
        const round = 1 - @sqrt(@sqrt(sq(sq(2 * u - 1)) + sq(sq(2 * v - 1))));
        const bay = noise(s ^ 41, u * 4.7, v * 4.7);
        const edge = 0.5 * round - 0.044 + 0.155 * bay + 0.07 * wx + 0.038 * detail;
        // Keep the fresh side of the shallow divide dry where a bay
        // would otherwise cut through it. Taper into the open sea near
        // the map border, even on a tightly curved outer headland.
        const rim = if (radius >= 2.4) edge else @max(edge, 0.09 * (1 - smooth(1.1, 2.4, radius)) * smooth(0.04, 0.19, round));
        h = blend(-4, h, smooth(0, 0.077, rim));
        return seaward(n, x, z, h);
    }

    /// Only layouts scripted at the landing lower a calm plain and a
    /// beach there, because their roads and buildings stand on it. A
    /// new island keeps its own ground (Matt, 2026-12-13: no flat
    /// square, the player has the terrain tools). island.landing finds
    /// where the island's shore meets it. Laid over the eroded ground,
    /// so a leveled island differs from its generated one only here and in
    /// where a pond or two fits (`ponds`).
    fn level(self: Island, x: f64, z: f64, h: f64) f64 {
        const s = self.seed;
        const n = self.size;
        const safe = sq((x - n / 2) / @min(20, n * 0.17)) + sq((z - 16) / 20);
        if (safe >= 3.1) return h;
        const ground = noise(s ^ 23, x / 33, z / 33);
        const detail = noise(s ^ 29, (x + z * 0.5) / 11, (z - x * 0.5) / 11);
        const bay = noise(s ^ 41, x / n * 4.7, z / n * 4.7);
        const landing = 1.9 + 0.042 * (z - 7) + 0.75 * ground + 0.21 * detail;
        const beach = blend(-4, landing, smooth(0, 7, z + 0.7 * bay));
        return seaward(n, x, z, blend(beach, h, smooth(1, 3.1, safe)));
    }
};

/// All heights are relative to the supplied water plane. Every scratch
/// buffer is allocated before the first change to the caller's memory.
pub fn generate(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, corners: []f32) !void {
    return generateLayout(allocator, seed, n, level, corners, .generated);
}

pub fn generateLayout(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, corners: []f32, layout: Layout) !void {
    if (n < 64 or n > 1024 or corners.len != (n + 1) * (n + 1)) return error.InvalidMapDimensions;
    if (!(@abs(level) <= 128)) return error.InvalidWaterLevel;
    const island = Island.init(seed, n, layout);
    try coast(allocator, seed, level, corners, island);
    try ponds(allocator, island, level, corners);
}

/// The whole island but its last few ponds.
fn coast(allocator: std.mem.Allocator, seed: u64, level: f64, corners: []f32, island: Island) !void {
    const n: usize = @intFromFloat(island.size);
    const layout = island.layout;
    const field = try allocator.alloc(f32, corners.len);
    defer allocator.free(field);
    const w = n + 1;
    for (0..w) |z| {
        for (0..w) |x| field[z * w + x] = @floatCast(level + island.elevation(@floatFromInt(x), @floatFromInt(z)));
    }
    // The island as it stands without beaches. Its waterline is the one kept.
    const plain = try allocator.alloc(f32, corners.len);
    defer allocator.free(plain);
    const top = summit(field, level);
    try erode(allocator, seed, n, level, field, plain);
    const sandy = try allocator.dupe(f32, field);
    defer allocator.free(sandy);
    try beaches(allocator, island, level, sandy);
    finish(island, layout, level, top, field, plain);
    finish(island, layout, level, top, sandy, corners);
    keepWaterline(n, level, plain, corners);
}

/// The steps after the rain and the sand, from `field` into `corners`.
fn finish(island: Island, layout: Layout, level: f64, top: f64, field: []f32, corners: []f32) void {
    const n: usize = @intFromFloat(island.size);
    const w = n + 1;
    if (layout.levels()) {
        for (0..w) |z| {
            for (0..w) |x| {
                const at = z * w + x;
                const h = island.level(@floatFromInt(x), @floatFromInt(z), field[at] - level);
                field[at] = @floatCast(level + h);
            }
        }
    }

    // Take the needles off the crests using unmodified neighbors. Leave
    // the outer ring submerged even next to a headland.
    @memcpy(corners, field);
    for (1..n) |z| {
        for (1..n) |x| {
            const at = z * w + x;
            corners[at] = (field[at] * 4 + field[at - w] + field[at - 1] + field[at + 1] + field[at + w]) * 0.125;
        }
    }

    // Rain wears the crests down most. Lift the high ground back to the
    // summit it had, so the mountains keep their height and the valleys
    // cut into them stay.
    const worn = summit(corners, level);
    const foot = @min(16, worn / 2);
    const regain = @min(top - worn, worn * 0.3);
    if (worn > 4 and regain > 0) {
        for (corners) |*height| {
            if (height.* > level + foot) height.* += @floatCast(regain * smooth(foot, worn, height.* - level));
        }
    }

    // On large islands a basin can overlap the high ridge. Restore a
    // distinct alpine zone above 35 m, leaving the valleys, beaches and
    // waterways alone. Blend the correction into the existing shoulders.
    if (n >= 256) {
        const peak = summit(corners, level);
        if (peak < 40) {
            const lift = if (peak < 32) 36 - peak else sq(40 - peak) / 16;
            for (corners) |*height| {
                if (height.* > level + 16) height.* += @floatCast(lift * smooth(16, peak, height.* - level));
            }
        }
    }
}

/// Give way wherever sand drained or flooded a cell, so the coast, the
/// lakes and the narrow necks between them stay exactly where they were.
fn keepWaterline(n: usize, level: f64, plain: []const f32, corners: []f32) void {
    const w = n + 1;
    var pass: usize = 0;
    var moved = true;
    while (moved) : (pass += 1) {
        moved = false;
        for (0..n) |z| {
            for (0..n) |x| {
                const i = z * w + x;
                if (cellWet(plain, i, w, level) == cellWet(corners, i, w, level)) continue;
                moved = true;
                for ([_]usize{ i, i + 1, i + w, i + w + 1 }) |at| {
                    corners[at] = if (pass < 6) (plain[at] + corners[at]) * 0.5 else plain[at];
                }
            }
        }
    }
}

/// The park's own water test (`Grid.height`) for the cell with first corner `i`.
fn cellWet(hs: []const f32, i: usize, w: usize, level: f64) bool {
    return (@as(f64, hs[i]) + hs[i + 1] + hs[i + w] + hs[i + w + 1]) * 0.25 < level;
}

/// The highest corner, in meters above the sea.
fn summit(heights: []const f32, level: f64) f64 {
    var top: f64 = level;
    for (heights) |h| top = @max(top, h);
    return top - level;
}

/// One drop of rain for this many cells of map.
const ERODE_CELLS = 6;
/// Drops start only on ground this many meters above the sea.
const ERODE_ABOVE = 8;

/// Rain wears the high ground into valleys and fans (Matt, 2026-12-11:
/// more realistic islands; 2026-12-20: back after the Zig rewrite had
/// dropped it). Every corner may change, the landing too, since a new
/// island has no flat landing. The drops come from the seed alone, so an
/// island repeats. `scratch` is the caller's grid, overwritten.
fn erode(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, field: []f32, scratch: []f32) !void {
    const drops = n * n / ERODE_CELLS;
    const picks = try allocator.alloc(i32, drops);
    defer allocator.free(picks);
    const jitter = try allocator.alloc(f32, drops * 2);
    defer allocator.free(jitter);
    const weight = try allocator.alloc(f32, field.len);
    defer allocator.free(weight);
    const starts = try allocator.alloc(u32, field.len);
    defer allocator.free(starts);
    @memset(weight, 1);
    var rain = rng.at(seed, 0, 0, 0xE705);
    for (picks) |*pick| pick.* = @bitCast(@as(u32, @truncate(rain.next())));
    for (jitter) |*j| j.* = @floatCast(rain.float());
    if (!erosion.run(field, n, weight, picks, jitter, level + ERODE_ABOVE, level, scratch, starts))
        return error.InvalidMapDimensions;
}

/// The widest beach, in cells from the sea to the last sand.
const beach_cells = 7.5;
/// Where the sand meets the grass, in meters (`ground.build` paints sand
/// below 0.75 m).
const beach_top = 0.78;

/// Lay broad, gentle beaches along parts of the coast, with shallows in
/// front and a rise behind (Matt, 2026-12-21: "I want the beaches to look
/// more like beaches"). The coast between them keeps the banks and cliffs
/// it had. `keepWaterline` then settles the cells at the water's edge.
fn beaches(allocator: std.mem.Allocator, island: Island, level: f64, field: []f32) !void {
    const n: usize = @intFromFloat(island.size);
    const w = n + 1;
    const sea = try allocator.alloc(u8, field.len);
    defer allocator.free(sea);
    const off = try allocator.alloc(f32, field.len);
    defer allocator.free(off);
    const land = try allocator.alloc(f32, field.len);
    defer allocator.free(land);
    for (sea, field) |*wet, h| wet.* = @intFromBool(h < level);
    // Shallows reach out from any dry corner, islets too.
    for (sea) |*wet| wet.* ^= 1;
    climate.distances(sea, w, land);
    for (sea) |*wet| wet.* ^= 1;
    try climate.seaOnly(allocator, sea, w);
    climate.distances(sea, w, off);
    for (field, 0..) |*corner, i| {
        const near = if (sea[i] != 0) land[i] else off[i];
        if (near > beach_cells * 3.2) continue;
        const x: f64 = @floatFromInt(i % w);
        const z: f64 = @floatFromInt(i / w);
        const h = corner.* - level;
        // Bays and spits hold sand over some 60 m of shore at a time.
        const drift = noise(island.seed ^ 61, x / 27, z / 27) + 0.35 * noise(island.seed ^ 67, x / 9, z / 9);
        const sandy = smooth(-0.06, 0.24, drift);
        if (sandy == 0) continue;
        // High ground right behind the water stays a rocky shore.
        const width = beach_cells * sandy;
        if (sea[i] != 0) {
            const shelf = -(0.1 + 0.16 * near);
            const lifted = @max(h, shelf);
            const kept = blend(lifted, h, smooth(width * 0.7, width * 1.6 + 1, near));
            corner.* = @floatCast(level + @min(-0.02, seaward(island.size, x, z, kept)));
        } else if (h > 0) {
            const t = near / @max(1, width);
            const sand = beach_top * @sqrt(@min(1, t)) * (0.94 + 0.06 * noise(island.seed ^ 71, x / 5, z / 5));
            const behind = smooth(1, 3.2, t);
            corner.* = @floatCast(level + blend(@min(h, sand), h, behind));
        }
    }
}

/// One more pond or small lake for this many cells of map.
const pond_cells = 32768;
/// Cells between a new pond and any other water, the least. Farther from
/// fresh water is better. A bank cut back between them stays dry.
const pond_apart = 6;

/// Hollow a few more ponds and small lakes out of low ground, where the
/// walk to fresh water is longest (Matt, 2026-12-22: water in a reserve
/// only ever falls below this level, so start with slightly more of it).
/// The coast, the other lakes and high ground stay as they are.
fn ponds(allocator: std.mem.Allocator, island: Island, level: f64, corners: []f32) !void {
    const n: usize = @intFromFloat(island.size);
    const w = n + 1;
    const seed = island.seed;
    const sea = try allocator.alloc(u8, corners.len);
    defer allocator.free(sea);
    const fresh = try allocator.alloc(u8, corners.len);
    defer allocator.free(fresh);
    const shore = try allocator.alloc(f32, corners.len);
    defer allocator.free(shore);
    const walk = try allocator.alloc(f32, corners.len);
    defer allocator.free(walk);
    // One pond's surroundings: its wet corners and the distances to them.
    const near_side: usize = @min(w, 2 * pond_window + 1);
    const wet = try allocator.alloc(u8, near_side * near_side);
    defer allocator.free(wet);
    const off = try allocator.alloc(f32, near_side * near_side);
    defer allocator.free(off);
    for (fresh, corners) |*on, h| on.* = @intFromBool(h < level);
    @memcpy(sea, fresh);
    climate.distances(fresh, w, shore);
    try climate.seaOnly(allocator, sea, w);
    for (fresh, sea) |*on, salt| on.* &= salt ^ 1;
    climate.distances(fresh, w, walk);

    const area = island.size * island.size;
    const count: usize = @max(1, @as(usize, @intFromFloat(area / pond_cells + sample(seed, 20))));
    for (0..count) |k| {
        const at = 30 + 4 * k;
        // Every third is a small lake. Even a pond keeps a little water
        // through most dry seasons.
        const lake = k % 3 == 1;
        const radius = (if (lake) @as(f64, pond_radius - 3) else 4.5) + (if (lake) @as(f64, 3) else 2) * sample(seed, at);
        const depth = (if (lake) @as(f64, 2.8) else 2.0) + 0.7 * sample(seed, at + 1);
        const reach = radius * pond_long + bank_cells;
        const spot = pondSite(island, level, corners, shore, walk, reach) orelse continue;
        const angle = std.math.pi * sample(seed, at + 2);
        const long = 1.1 + 0.25 * sample(seed, at + 3);
        const x0: f64 = @floatFromInt(spot % w);
        const z0: f64 = @floatFromInt(spot / w);
        const left = (spot % w) -| pond_window;
        const top = (spot / w) -| pond_window;
        const wide = @min(w, spot % w + pond_window + 1) - left;
        const high = @min(w, spot / w + pond_window + 1) - top;
        for (top..top + high) |z| for (left..left + wide) |x| {
            const i = z * w + x;
            const j = (z - top) * wide + x - left;
            wet[j] = 0;
            const dx = @as(f64, @floatFromInt(x)) - x0;
            const dz = @as(f64, @floatFromInt(z)) - z0;
            const away = std.math.hypot(dx, dz);
            if (away >= radius * pond_long) continue;
            const a = (dx * @cos(angle) + dz * @sin(angle)) / long;
            const b = (dz * @cos(angle) - dx * @sin(angle)) * long;
            const ragged = 1 + 0.45 * noise(seed ^ 73, @as(f64, @floatFromInt(x)) / 6, @as(f64, @floatFromInt(z)) / 6);
            const r = std.math.hypot(a, b) / (radius * ragged);
            if (r >= 1) continue;
            wet[j] = 1;
            corners[i] = @floatCast(level - depth * (1 - smooth(0.2, 1.05, r)));
        };
        // Cut the banks back to a walkable slope, whatever stood there.
        climate.distances(wet[0 .. wide * high], wide, off[0 .. wide * high]);
        for (0..high) |z| {
            const row = (top + z) * w + left;
            for (corners[row..][0..wide], off[z * wide ..][0..wide], shore[row..][0..wide], walk[row..][0..wide]) |*corner, d, *near, *far| {
                near.* = @min(near.*, d);
                far.* = @min(far.*, d);
                // Nothing beyond stands higher than the bank does there.
                if (d > 0 and d <= bank_cells) corner.* = @min(corner.*, @as(f32, @floatCast(level + bank(d))));
            }
        }
    }
}

/// Cells round the landing no pond or bank reaches, fewer on small islands.
const pond_home = 36;
/// The longest a pond gets from its middle, of its radius.
const pond_long = 1.4;
/// How far a bank is cut back at most, in cells.
const bank_cells = 8;
/// The widest a pond's radius gets, in cells.
const pond_radius = 11;
/// `pondSite` tells no two distances apart beyond these, in cells.
const walk_most = 75;
const shore_most = 28;
/// How far around its middle a pond can change anything, in cells: past
/// the longest pond and the greatest distance that still counts. Looking no
/// further gives the same island as measuring all of it.
const pond_window: usize = @intFromFloat(@ceil(pond_radius * pond_long) + walk_most + 1);

/// The highest a bank stands this many cells from the water, in meters: a
/// strip of sand, then a slope an animal walks up.
fn bank(cells: f64) f64 {
    return 0.3 * cells + 0.55 * @max(0, cells - 2);
}

/// The low, open corner farthest from fresh water with room for a pond.
fn pondSite(island: Island, level: f64, corners: []const f32, shore: []const f32, walk: []const f32, reach: f64) ?usize {
    const n: usize = @intFromFloat(island.size);
    const w = n + 1;
    // A park starts at the south shore and needs its room there.
    const home = pond_home * @min(1, island.size / 200) + reach;
    const r: i64 = @intFromFloat(@ceil(reach));
    var best: f64 = 0;
    var found: ?usize = null;
    var z: usize = @intCast(r + 6);
    while (z + @as(usize, @intCast(r)) + 6 < w) : (z += 2) {
        var x: usize = @intCast(r + 6);
        while (x + @as(usize, @intCast(r)) + 6 < w) : (x += 2) {
            const i = z * w + x;
            const h = corners[i] - level;
            if (h > 5 or shore[i] < reach - bank_cells + pond_apart) continue;
            const from = std.math.hypot(@as(f64, @floatFromInt(x)) - island.size / 2, @as(f64, @floatFromInt(z)) - 22);
            if (from < home) continue;
            // Beyond 150 m the lower ground decides.
            // Inland is better than behind a beach.
            const score = @min(walk_most, walk[i]) + 1.2 * @min(shore_most, shore[i]) - 5 * h + 8 * noise(island.seed ^ 79, @as(f64, @floatFromInt(x)) / 19, @as(f64, @floatFromInt(z)) / 19) + 40;
            if (score <= best or !lowAround(corners, w, x, z, r, level)) continue;
            best = score;
            found = i;
        }
    }
    return found;
}

/// Whether no ground around stands higher than a pond's bank can reach.
fn lowAround(corners: []const f32, w: usize, x: usize, z: usize, r: i64, level: f64) bool {
    var dz = -r;
    while (dz <= r) : (dz += 2) {
        var dx = -r;
        while (dx <= r) : (dx += 2) {
            if (dx * dx + dz * dz > r * r) continue;
            const at: usize = @intCast((@as(i64, @intCast(z)) + dz) * @as(i64, @intCast(w)) + @as(i64, @intCast(x)) + dx);
            if (corners[at] > level + bank(bank_cells)) return false;
        }
    }
    return true;
}

const testing = std.testing;

test "terrain rejects invalid dimensions and water levels before writing" {
    var field: [65 * 65]f32 = @splat(1);
    for ([_]usize{ 0, 63, 1025, std.math.maxInt(usize) }) |n|
        try testing.expectError(error.InvalidMapDimensions, generate(testing.allocator, 0, n, 0, &field));
    try testing.expectError(error.InvalidMapDimensions, generate(testing.allocator, 0, 64, 0, field[1..]));
    for ([_]f64{ -129, 129, std.math.inf(f64), std.math.nan(f64) }) |level|
        try testing.expectError(error.InvalidWaterLevel, generate(testing.allocator, 0, 64, level, &field));
    try testing.expectError(error.OutOfMemory, generate(std.testing.failing_allocator, 0, 64, 0, &field));
    try testing.expect(std.mem.allEqual(f32, &field, 1));
}

test "beaches move no waterline" {
    // Seeds 14 and 130 at 192 once opened lakes into the sea.
    for ([_][2]usize{ .{ 14, 192 }, .{ 130, 192 }, .{ 25, 64 }, .{ 7, 256 } }) |case| {
        const n = case[1];
        const w = n + 1;
        const plain = try testing.allocator.alloc(f32, w * w);
        defer testing.allocator.free(plain);
        const scratch = try testing.allocator.alloc(f32, w * w);
        defer testing.allocator.free(scratch);
        const sandy = try testing.allocator.alloc(f32, w * w);
        defer testing.allocator.free(sandy);
        const island = Island.init(case[0], n, .generated);
        for (0..w) |z| {
            for (0..w) |x| scratch[z * w + x] = @floatCast(island.elevation(@floatFromInt(x), @floatFromInt(z)));
        }
        const top = summit(scratch, 0);
        try erode(testing.allocator, case[0], n, 0, scratch, plain);
        finish(island, .generated, 0, top, scratch, plain);
        try coast(testing.allocator, case[0], 0, sandy, island);
        var sand: usize = 0;
        for (0..n) |z| {
            for (0..n) |x| {
                const i = z * w + x;
                try testing.expectEqual(cellWet(plain, i, w, 0), cellWet(sandy, i, w, 0));
                sand += @intFromBool(sandy[i] > 0 and sandy[i] < 0.75 and plain[i] >= 0.75);
            }
        }
        try testing.expect(sand > n / 2);
    }
}

test "more ponds leave the sea, the landing and every other lake alone" {
    const a = testing.allocator;
    for ([_][2]usize{ .{ 5, 128 }, .{ 101, 192 }, .{ 7, 256 }, .{ 911, 256 }, .{ 507, 384 } }) |case| {
        const n = case[1];
        const w = n + 1;
        const before = try a.alloc(f32, w * w);
        defer a.free(before);
        const after = try a.alloc(f32, w * w);
        defer a.free(after);
        const island = Island.init(case[0], n, .generated);
        try coast(a, case[0], 0, before, island);
        try generate(a, case[0], n, 0, after);
        const sea = try a.alloc(u8, w * w);
        defer a.free(sea);
        for (sea, after) |*wet, h| wet.* = @intFromBool(h < 0);
        try climate.seaOnly(a, sea, w);
        var dug: usize = 0;
        for (before, after, sea, 0..) |was, now, salt, i| {
            if (was == now) continue;
            // Low, dry ground, and no part of the sea now.
            try testing.expect(was >= 0 and was <= bank(bank_cells) and salt == 0);
            try testing.expect(std.math.hypot(@as(f64, @floatFromInt(i % w)) - island.size / 2, @as(f64, @floatFromInt(i / w)) - 22) > pond_home * @min(1, island.size / 200));
            dug += @intFromBool(now < 0);
        }
        // A bank is a slope, no cliff: at most 1.3 m up a 2 m cell.
        for (0..n) |z| for (0..n) |x| {
            const i = z * w + x;
            for ([_]usize{ i + 1, i + w }) |j| {
                if (before[i] == after[i] and before[j] == after[j]) continue;
                try testing.expect(@abs(after[i] - after[j]) < @max(1.3, @abs(before[i] - before[j]) + 0.01));
            }
        };
        // Slightly more water, about 1 cell of 100.
        try testing.expect(dug >= 40 and dug < n * n / 50);
    }
}

test "terrain uses all seed bits and repeats independently of previous output" {
    const n = 128;
    var first: [(n + 1) * (n + 1)]f32 = undefined;
    var next: [first.len]f32 = undefined;
    try generate(testing.allocator, 7, n, 0, &first);
    for ([_]u64{ 8, (1 << 63) + 7 }) |seed| {
        try generate(testing.allocator, seed, n, 0, &next);
        try testing.expect(!std.mem.eql(f32, &first, &next));
    }
    try generate(testing.allocator, 7, n, 0, &next);
    try testing.expectEqualSlices(f32, &first, &next);
}

// Use cell centers, like the park's water mask. Flood from the submerged
// border to distinguish the ocean from inland fresh water.
fn survey(n: usize, seed: u64, level: f32) !void {
    return surveyLayout(n, seed, level, .generated);
}

fn surveyLayout(n: usize, seed: u64, level: f32, layout: Layout) !void {
    const w = n + 1;
    const field = try testing.allocator.alloc(f32, w * w);
    defer testing.allocator.free(field);
    try generateLayout(testing.allocator, seed, n, level, field, layout);
    const wet = try testing.allocator.alloc(bool, n * n);
    defer testing.allocator.free(wet);
    const queue = try testing.allocator.alloc(usize, n * n);
    defer testing.allocator.free(queue);
    var peak: f32 = -6;
    var near: f32 = -6;
    var land: usize = 0;
    var gentle: usize = 0;
    var beach_min: f32 = 72;
    var beach_max: f32 = -6;
    var leveled = true;
    const reach = @min(55, @as(f64, @floatFromInt(n)) * 0.30);
    for (field, 0..) |value, i| {
        const h = value - level;
        try testing.expect(h >= -6 and h <= 72);
        const x = i % w;
        const z = i / w;
        if (x == 0 or z == 0 or x == n or z == n) try testing.expect(h < 0);
        peak = @max(peak, h);
        if (sq(@as(f64, @floatFromInt(x)) - @as(f64, @floatFromInt(n)) / 2) + sq(@as(f64, @floatFromInt(z)) - 22) < sq(reach))
            near = @max(near, h);
        if (x >= n / 2 - 8 and x <= n / 2 + 8 and z >= 3 and z <= 19) {
            beach_min = @min(beach_min, h);
            beach_max = @max(beach_max, h);
        }
        if (x == n or z == n) continue;
        const b = field[i + 1] - level;
        const c = field[i + w] - level;
        const d = field[i + w + 1] - level;
        const slope = @max(h, b, c, d) - @min(h, b, c, d);
        const water = (h + b + c + d) < 0;
        wet[z * n + x] = water;
        if (x == 0 or z == 0 or x + 1 == n or z + 1 == n) try testing.expect(water);
        if (x >= n / 2 - 5 and x <= n / 2 + 5 and z >= 7 and z <= 24 and (@min(h, b, c, d) <= 0.3 or slope >= 0.5))
            leveled = false;
        if (!water) {
            land += 1;
            if (slope < 0.75) gentle += 1;
        }
    }
    queue[0] = 0;
    wet[0] = false;
    var sea: usize = 1;
    var next: usize = 0;
    while (next < sea) : (next += 1) {
        const i = queue[next];
        const left = if (i % n == 0) i else i - 1;
        const right = if (i % n == n - 1) i else i + 1;
        for ([_]usize{ i -| n, left, right, i + n }) |neighbor| {
            if (neighbor >= wet.len or !wet[neighbor]) continue;
            wet[neighbor] = false;
            queue[sea] = neighbor;
            sea += 1;
        }
    }
    const fresh = n * n - land - sea;
    // Scripted layouts stand on a dry, level landing. A new island keeps
    // its own ground there, with no flat square (Matt, 2026-12-13).
    try testing.expectEqual(layout.levels(), leveled);
    try testing.expect(near < 30);
    if (layout.levels()) try testing.expect(beach_max - beach_min > 1.5);
    try testing.expect(land > n * n * 3 / 10 and land < n * n * 95 / 100);
    if (!(gentle > land / 3)) std.debug.print("GENTLE n={d} seed={d} level={d} gentle={d} land={d}\n", .{ n, seed, level, gentle, land });
    try testing.expect(gentle > land / 3);
    try testing.expect(fresh > n * n / 500);
    if (n >= 256) try testing.expect(peak > 35);
}

test "new islands keep their own ground at the landing, playable slopes, freshwater, peaks and a water border" {
    try survey(64, 0, 128);
    try survey(127, 101, -128);
    for ([_]usize{ 64, 128, 192, 256, 384 }) |n| {
        try survey(n, 7, 0);
        try survey(n, 1234, 0);
        try survey(n, std.math.maxInt(u64), -2);
    }
    try survey(768, 7, 0);
}

test "a leveled layout keeps a level landing" {
    for ([_]usize{ 128, 192, 256, 384, 768 }) |n| {
        try surveyLayout(n, 3, 0, .leveled);
        try surveyLayout(n, 987, 0, .leveled);
        try surveyLayout(n, 12345, 0, .leveled);
    }
}

test "a leveled layout is a new island with the landing leveled and nothing else" {
    const n = 128;
    var natural: [(n + 1) * (n + 1)]f32 = undefined;
    var level: [natural.len]f32 = undefined;
    try generateLayout(testing.allocator, 987, n, 0, &natural, .generated);
    try generateLayout(testing.allocator, 987, n, 0, &level, .leveled);
    var changed: usize = 0;
    for (natural, level, 0..) |a, b, i| {
        if (a == b) continue;
        changed += 1;
        // The plain and its blend, and the smoothing pass beside them.
        const x: f64 = @floatFromInt(i % (n + 1));
        const z: f64 = @floatFromInt(i / (n + 1));
        try testing.expect(sq((x - n / 2) / 20) + sq((z - 16) / 20) < sq(@sqrt(3.1) + 0.1));
    }
    try testing.expect(changed > 1000);
}

test "the sea does not breach a curving lake and a folded ridge keeps its summit" {
    try survey(128, 272, 0);
    try survey(192, 272, 0);
    try survey(256, 911, 0);
    try survey(384, 507, 0);
}

test "natural relief leaves low valleys and distinct peaks from seed to seed" {
    const n = 128;
    var field: [(n + 1) * (n + 1)]f32 = undefined;
    var high: f32 = 0;
    var low: f32 = 72;
    for ([_]u64{ 7, 1234, 1235 }) |seed| {
        try generate(testing.allocator, seed, n, 0, &field);
        var peak: f32 = 0;
        var dry: usize = 0;
        var valley: usize = 0;
        for (field) |h| {
            peak = @max(peak, h);
            if (h <= 0) continue;
            dry += 1;
            if (h < 18) valley += 1;
        }
        try testing.expect(valley * 10 >= 8 * dry);
        high = @max(peak, high);
        low = @min(peak, low);
    }
    try testing.expect(high - low > 10);
}
