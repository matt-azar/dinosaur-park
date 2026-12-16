//! Height in meters at each grid corner. A seed places a mountain range
//! and an inland basin on opposite sides of an island. Warped gradient
//! noise shapes their spurs and banks as well as smaller hills and bays.
//! No shared random stream, so visiting the corners in any order is safe.
const std = @import("std");

fn mix64(value: u64) u64 {
    var v = value;
    v = (v ^ (v >> 30)) *% 0xbf58476d1ce4e5b9;
    v = (v ^ (v >> 27)) *% 0x94d049bb133111eb;
    return v ^ (v >> 31);
}

fn sample(seed: u64, channel: u64) f64 {
    return @as(f64, @floatFromInt(mix64(seed +% channel *% 0x9e3779b97f4a7c15) >> 11)) * 0x1p-53;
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

const Island = struct {
    seed: u64,
    size: f64,
    peak_x: f64,
    peak_z: f64,
    strike: f64,
    lake_x: f64,
    lake_z: f64,
    breadth: f64,

    fn init(seed: u64, n: usize) Island {
        const side: f64 = if (sample(seed, 1) < 0.5) -1 else 1;
        // On unusually small maps the landing occupies much of the
        // south. Keep the bottom of the basin beyond its gentle approach.
        const size: f64 = @floatFromInt(n);
        const latitude = sample(seed, 6);
        return .{
            .seed = mix64(seed),
            .size = size,
            .peak_x = 0.5 + side * (0.07 + 0.14 * sample(seed, 2)),
            .peak_z = 0.55 + 0.18 * sample(seed, 3),
            .strike = 1.8 * sample(seed, 4) - 0.9,
            .lake_x = 0.5 - side * (0.135 + 0.093 * sample(seed, 5)),
            .lake_z = @max((42 + 3 * latitude) / size, 0.43 + 0.22 * latitude),
            .breadth = 0.061 + 0.041 * sample(seed, 7),
        };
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
        h += 8 * smooth(0.13, 0.54, relief) - 6 * smooth(0.19, 0.56, -relief);

        // Keep the landing and its approaches free of mountains. Steep
        // crests appear where a warped ridge crosses the heart of the range.
        const home = @sqrt(sq(x - n / 2) + sq(z - 22));
        const reach = @min(55, n * 0.3);
        const dx = u - self.peak_x;
        const dz = v - self.peak_z;
        const along = dx + self.strike * dz;
        const across = dz - self.strike * dx + 0.075 * wx;
        const range = 1 - smooth(0, 1, sq(along / 0.285) + sq(across / 0.202));
        const highland = @max(range, 0.63 * smooth(0.33, 0.62, relief)) * smooth(reach, reach * 1.7, home);
        if (highland > 0) {
            const ridge = noise(s ^ 37, u * 7.6 + wx, v * 7.6 + wz);
            const crest = sq(@max(0, 1 - @abs(ridge) * 1.8));
            h += highland * (35 + 14 * crest + 4 * detail);
        }

        // A submerged floor with a continuous low rim makes a freshwater
        // lake, even when the rest of the seed has no low-lying valleys.
        const radius = sq((u - self.lake_x + wx * 0.052) / self.breadth) +
            sq((v - self.lake_z + wz * 0.038) / 0.079);
        if (radius < 2.6) {
            const bed = -2.8 + 5.8 * smooth(0, 1.15, radius) + detail + 0.5 * ground;
            h = blend(bed, h, smooth(1.15, 2.6, radius));
        }

        // Round the map's corners, then carve bays on several scales.
        const round = 1 - @sqrt(@sqrt(sq(sq(2 * u - 1)) + sq(sq(2 * v - 1))));
        const bay = noise(s ^ 41, u * 4.7, v * 4.7);
        const edge = 0.5 * round - 0.044 + 0.155 * bay + 0.07 * wx + 0.038 * detail;
        h = blend(-4, h, smooth(0, 0.077, edge));

        // Approach the beach gradually. Slight undulations continue up
        // through the landing instead of leveling a rectangular plot.
        const safe = sq((x - n / 2) / @min(20, n * 0.17)) + sq((z - 16) / 20);
        const landing = 1.9 + 0.042 * (z - 7) + 0.75 * ground + 0.21 * detail;
        const beach = blend(-4, landing, smooth(0, 7, z + 0.7 * bay));
        h = blend(beach, h, smooth(1, 3.1, safe));
        const border = @min(x, z, n - x, n - z);
        return std.math.clamp(blend(-4, h, smooth(1, 6, border)), -6, 72);
    }
};

/// All heights are relative to the supplied water plane. Only one scratch
/// grid is needed, allocated before the first change to the caller's memory.
pub fn generate(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, corners: []f32) !void {
    if (n < 64 or n > 1024 or corners.len != (n + 1) * (n + 1)) return error.InvalidMapDimensions;
    if (!(@abs(level) <= 128)) return error.InvalidWaterLevel;
    const field = try allocator.alloc(f32, corners.len);
    defer allocator.free(field);
    const island = Island.init(seed, n);
    const w = n + 1;
    for (0..w) |z| {
        for (0..w) |x| field[z * w + x] = @floatCast(level + island.elevation(@floatFromInt(x), @floatFromInt(z)));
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
    const w = n + 1;
    const field = try testing.allocator.alloc(f32, w * w);
    defer testing.allocator.free(field);
    try generate(testing.allocator, seed, n, level, field);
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
        if (x >= n / 2 - 5 and x <= n / 2 + 5 and z >= 7 and z <= 24)
            try testing.expect(@min(h, b, c, d) > 0.3 and slope < 0.5);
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
    try testing.expect(near < 30 and beach_max - beach_min > 1.5);
    try testing.expect(land > n * n * 3 / 10 and land < n * n * 95 / 100);
    try testing.expect(gentle > land / 3);
    try testing.expect(fresh > n * n / 500);
    if (n >= 256) try testing.expect(peak > 35);
}

test "game islands have a dry landing, playable slopes, freshwater, peaks and a water border" {
    try survey(64, 0, 128);
    try survey(127, 101, -128);
    for ([_]usize{ 64, 128, 192, 256, 384 }) |n| {
        try survey(n, 7, 0);
        try survey(n, 1234, 0);
        try survey(n, std.math.maxInt(u64), -2);
    }
}
