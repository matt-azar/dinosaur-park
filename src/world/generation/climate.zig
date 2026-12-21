//! How dry or lush each part of a new island is: the ground its forests,
//! meadows and savannas grow on (Matt, 2026-12-21: "I want there to be
//! forests and savannas"). Beaches and mountains follow the height alone.
//!
//! A save keeps the result as its CLM1 section, one byte every `step` cells,
//! so a later change to this file never repaints an existing island. An
//! island from before 2026-12-21 has no section and keeps its look. The
//! climate colors the ground and picks the trees of a new island. Animals
//! read the land itself, never this.
const std = @import("std");
const park = @import("park");

pub const step = 4;

/// Shares of an island's vegetated ground, driest first.
pub const savanna_to = 0.30;
pub const forest_from = 0.55;
/// Half the width of the blend at each of those edges, in the same shares.
const blend = 0.06;

pub fn smooth(a: f64, b: f64, x: f64) f64 {
    const v = std.math.clamp((x - a) / (b - a), 0, 1);
    return v * v * (3 - 2 * v);
}

/// Samples along one side of an island of `n` cells.
pub fn sideOf(n: usize) usize {
    return (n + step - 1) / step + 1;
}

pub const Climate = struct {
    side: usize = 0,
    samples: []const u8 = &.{},

    /// Borrows a save's section. Empty for an island without one.
    pub fn read(section: []const u8, n: usize) !Climate {
        if (section.len == 0) return .{};
        const side = sideOf(n);
        if (section.len != side * side) return error.InvalidClimate;
        return .{ .side = side, .samples = section };
    }

    /// Tells one island's climate from another's, 0 for none.
    pub fn id(self: Climate) u64 {
        return if (self.known()) std.hash.Wyhash.hash(0x636c6d, self.samples) else 0;
    }

    pub fn known(self: Climate) bool {
        return self.side != 0;
    }

    /// 0 driest to 1 lushest at a place in cells: the share of the island's
    /// vegetated ground that was drier when it was made.
    pub fn at(self: Climate, x: f64, z: f64) f64 {
        std.debug.assert(self.known());
        const last: f64 = @floatFromInt(self.side - 1);
        const u = std.math.clamp(x / step, 0, last);
        const v = std.math.clamp(z / step, 0, last);
        const i: usize = @intFromFloat(@min(@floor(u), last - 1));
        const j: usize = @intFromFloat(@min(@floor(v), last - 1));
        const fx = u - @as(f64, @floatFromInt(i));
        const row = self.samples[j * self.side ..];
        const next = self.samples[(j + 1) * self.side ..];
        const a = std.math.lerp(@as(f64, @floatFromInt(row[i])), @as(f64, @floatFromInt(row[i + 1])), fx);
        const b = std.math.lerp(@as(f64, @floatFromInt(next[i])), @as(f64, @floatFromInt(next[i + 1])), fx);
        return std.math.lerp(a, b, v - @as(f64, @floatFromInt(j))) / 255;
    }

    pub fn savanna(self: Climate, x: f64, z: f64) f64 {
        return 1 - smooth(savanna_to - blend, savanna_to + blend, self.at(x, z));
    }

    pub fn forest(self: Climate, x: f64, z: f64) f64 {
        return smooth(forest_from - blend, forest_from + blend, self.at(x, z));
    }
};

fn lattice(seed: u64, x: usize, z: usize, stream: u64) f64 {
    var rng = park.rng.at(seed, x, z, stream);
    return rng.float();
}

/// Smoothed seeded noise with features `span` cells across, 0 to 1.
fn noise(seed: u64, x: f64, z: f64, span: f64, stream: u64) f64 {
    // Warped sample points can step a little off the map.
    const u = @max(0, x / span + 1);
    const v = @max(0, z / span + 1);
    const i: usize = @intFromFloat(@floor(u));
    const j: usize = @intFromFloat(@floor(v));
    const fx = smooth(0, 1, u - @floor(u));
    const top = std.math.lerp(lattice(seed, i, j, stream), lattice(seed, i + 1, j, stream), fx);
    const bottom = std.math.lerp(lattice(seed, i, j + 1, stream), lattice(seed, i + 1, j + 1, stream), fx);
    return std.math.lerp(top, bottom, smooth(0, 1, v - @floor(v)));
}

/// Cells to the nearest nonzero cell of `mask` (`w` to a row), within a few
/// percent of the straight line. `far` where there is none.
pub const far: f32 = 1e6;
pub fn distances(mask: []const u8, w: usize, out: []f32) void {
    std.debug.assert(mask.len == out.len and mask.len % w == 0);
    const rows = mask.len / w;
    const diagonal = 1.36;
    for (out, mask) |*d, on| d.* = if (on != 0) 0 else far;
    for (0..rows) |z| for (0..w) |x| {
        const d = &out[z * w + x];
        if (x > 0) d.* = @min(d.*, out[z * w + x - 1] + 1);
        if (z > 0) {
            const up = out[(z - 1) * w ..];
            d.* = @min(d.*, up[x] + 1);
            if (x > 0) d.* = @min(d.*, up[x - 1] + diagonal);
            if (x + 1 < w) d.* = @min(d.*, up[x + 1] + diagonal);
        }
    };
    var z = rows;
    while (z > 0) {
        z -= 1;
        var x = w;
        while (x > 0) {
            x -= 1;
            const d = &out[z * w + x];
            if (x + 1 < w) d.* = @min(d.*, out[z * w + x + 1] + 1);
            if (z + 1 < rows) {
                const down = out[(z + 1) * w ..];
                d.* = @min(d.*, down[x] + 1);
                if (x > 0) d.* = @min(d.*, down[x - 1] + diagonal);
                if (x + 1 < w) d.* = @min(d.*, down[x + 1] + diagonal);
            }
        }
    }
}

/// Keep only the wet places joined to the map's border: the sea. Lakes and
/// ponds become zero.
pub fn seaOnly(allocator: std.mem.Allocator, wet: []u8, w: usize) !void {
    const rows = wet.len / w;
    const queue = try allocator.alloc(u32, wet.len);
    defer allocator.free(queue);
    var tail: usize = 0;
    const sea = 2;
    for (wet, 0..) |*on, i| {
        const x = i % w;
        const z = i / w;
        if (on.* == 0 or (x != 0 and z != 0 and x + 1 != w and z + 1 != rows)) continue;
        on.* = sea;
        queue[tail] = @intCast(i);
        tail += 1;
    }
    var head: usize = 0;
    while (head < tail) : (head += 1) {
        const i: usize = queue[head];
        const near = [4]usize{ if (i % w > 0) i - 1 else i, if (i % w + 1 < w) i + 1 else i, i -| w, i + w };
        for (near) |j| {
            if (j >= wet.len or wet[j] == 0 or wet[j] == sea) continue;
            // `i -| w` on the first row lands on another border place.
            wet[j] = sea;
            queue[tail] = @intCast(j);
            tail += 1;
        }
    }
    for (wet) |*on| on.* = @intFromBool(on.* == sea);
}

/// Work out a new island's climate from its finished ground. Broad seeded
/// noise decides, fresh water makes the land around it lusher, and each
/// place then takes its rank among the island's vegetated ground, so every
/// island has forest, meadow and savanna in the same shares. The caller
/// owns the samples.
pub fn survey(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, corners: []const f32, water: []const u8) ![]u8 {
    std.debug.assert(corners.len == (n + 1) * (n + 1) and water.len == n * n);
    const fresh = try allocator.dupe(u8, water);
    defer allocator.free(fresh);
    try seaOnly(allocator, fresh, n);
    for (fresh, water) |*f, wet| f.* = @intFromBool(wet != 0 and f.* == 0);
    const reach = try allocator.alloc(f32, n * n);
    defer allocator.free(reach);
    distances(fresh, n, reach);

    const side = sideOf(n);
    const raw = try allocator.alloc(f32, side * side);
    defer allocator.free(raw);
    const ranked = try allocator.alloc(f32, side * side);
    defer allocator.free(ranked);
    var count: usize = 0;
    // A biome is about 100 m across on a Medium island, smaller on a small
    // one so it still holds several.
    const span = std.math.clamp(@as(f64, @floatFromInt(n)) / 5.2, 20, 62);
    for (raw, 0..) |*value, k| {
        const cx = @min(n - 1, k % side * step);
        const cz = @min(n - 1, k / side * step);
        const x: f64 = @floatFromInt(cx);
        const z: f64 = @floatFromInt(cz);
        const wx = x + 0.9 * span * (noise(seed, x, z, span * 0.55, 0x776172707831) - 0.5);
        const wz = z + 0.9 * span * (noise(seed, x, z, span * 0.55, 0x776172707a31) - 0.5);
        const broad = noise(seed, wx, wz, span, 0x636c696d617465);
        const fine = noise(seed, wx, wz, span * 0.36, 0x636c696d617466);
        const damp = 1 - smooth(1, 13, reach[cz * n + cx]);
        value.* = @floatCast(0.74 * broad + 0.26 * fine + 0.24 * damp);
        const h = corners[cz * (n + 1) + cx] - level;
        if (h < 1 or h > 24) continue;
        ranked[count] = value.*;
        count += 1;
    }
    const samples = try allocator.alloc(u8, side * side);
    if (count == 0) {
        @memset(samples, 128);
        return samples;
    }
    std.mem.sort(f32, ranked[0..count], {}, std.sort.asc(f32));
    for (samples, raw) |*s, value| {
        const below = std.sort.lowerBound(f32, ranked[0..count], value, struct {
            fn order(key: f32, item: f32) std.math.Order {
                return std.math.order(key, item);
            }
        }.order);
        s.* = @intCast(below * 255 / count);
    }
    return samples;
}

const t = std.testing;

test "distances measure cells from the nearest mark" {
    const w = 21;
    var mask: [w * w]u8 = @splat(0);
    var out: [w * w]f32 = undefined;
    distances(&mask, w, &out);
    try t.expect(out[0] >= far);
    mask[10 * w + 10] = 1;
    distances(&mask, w, &out);
    for (out, 0..) |d, i| {
        const dx = @as(f32, @floatFromInt(i % w)) - 10;
        const dz = @as(f32, @floatFromInt(i / w)) - 10;
        const straight = @sqrt(dx * dx + dz * dz);
        try t.expect(d >= straight * 0.95 and d <= straight * 1.09);
    }
}

test "only water joined to the border is the sea" {
    const w = 6;
    var wet = [w * w]u8{
        1, 1, 1, 1, 1, 1,
        1, 0, 0, 0, 0, 1,
        1, 0, 1, 0, 1, 1,
        1, 0, 0, 0, 0, 1,
        1, 0, 0, 0, 0, 0,
        1, 1, 1, 1, 1, 1,
    };
    try seaOnly(t.allocator, &wet, w);
    try t.expectEqual(0, wet[2 * w + 2]);
    try t.expectEqual(1, wet[2 * w + 4]);
    try t.expectEqual(1, wet[0]);
    try t.expectEqual(0, wet[4 * w + 5]);
}

test "every island has forest, meadow and savanna in steady shares, repeatably" {
    const n = 128;
    var corners: [(n + 1) * (n + 1)]f32 = @splat(4);
    var water: [n * n]u8 = @splat(0);
    // A pond in dry land.
    for (60..64) |z| @memset(water[z * n + 60 ..][0..4], 1);
    for ([_]u64{ 1, 7, 987 }) |seed| {
        const samples = try survey(t.allocator, seed, n, 0, &corners, &water);
        defer t.allocator.free(samples);
        const again = try survey(t.allocator, seed, n, 0, &corners, &water);
        defer t.allocator.free(again);
        try t.expectEqualSlices(u8, samples, again);
        const c = try Climate.read(samples, n);
        var forest: f64 = 0;
        var savanna: f64 = 0;
        for (0..n * n) |i| {
            forest += c.forest(@floatFromInt(i % n), @floatFromInt(i / n));
            savanna += c.savanna(@floatFromInt(i % n), @floatFromInt(i / n));
        }
        try t.expect(forest > 0.38 * n * n and forest < 0.52 * n * n);
        try t.expect(savanna > 0.23 * n * n and savanna < 0.37 * n * n);
    }
    @memset(&corners, -3);
    @memset(&water, 1);
    const drowned = try survey(t.allocator, 1, n, 0, &corners, &water);
    defer t.allocator.free(drowned);
    try t.expectError(error.InvalidClimate, Climate.read(drowned[1..], n));
    try t.expect(!(try Climate.read(&.{}, n)).known());
}
