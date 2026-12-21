//! One seamless RGBA tile for the landscape, generated once at startup.
//! RG holds the slope of a rippled sheet, B holds overlapping brush strokes
//! and A holds the faces and joints of small stones. The renderer makes
//! filtered copies all the way down to a single texel.
const std = @import("std");

pub const side = 256;
pub const levels = std.math.log2_int(u32, side) + 1;

fn hash(x: u32, z: u32, salt: u32) u32 {
    var n = (x *% 0x8da6b343) ^ (z *% 0xd8163841) ^ salt;
    n = (n ^ (n >> 16)) *% 0x7feb352d;
    n = (n ^ (n >> 15)) *% 0x846ca68b;
    return n ^ (n >> 16);
}

fn value(n: u32) f32 {
    return @as(f32, @floatFromInt(n & 65535)) / 65535 - 0.5;
}

const Field = struct {
    height: f32,
    dx: f32,
    dz: f32,
};

// Sample a periodic height field and its analytic slope. Vary the two
// axes between layers so the troughs aren't aligned to the texel grid.
fn layer(x: u32, z: u32, comptime nx: u32, comptime nz: u32, comptime salt: u32) Field {
    const grid = comptime blk: {
        @setEvalBranchQuota(20_000);
        var heights: [nz][nx]f32 = undefined;
        for (&heights, 0..) |*row, gz| for (row, 0..) |*cell, gx| {
            cell.* = value(hash(gx, gz, salt));
        };
        break :blk heights;
    };
    const px = x * nx + (salt & 255);
    const pz = z * nz + ((salt >> 8) & 255);
    const u = px / side % nx;
    const v = pz / side % nz;
    const i = (u + 1) % nx;
    const j = (v + 1) % nz;
    const a = grid[v][u];
    const b = grid[v][i];
    const c = grid[j][u];
    const d = grid[j][i];
    const tx = @as(f32, @floatFromInt(px % side)) / side;
    const tz = @as(f32, @floatFromInt(pz % side)) / side;
    const sx = tx * tx * (3 - 2 * tx);
    const sz = tz * tz * (3 - 2 * tz);
    return .{
        .height = std.math.lerp(std.math.lerp(a, b, sx), std.math.lerp(c, d, sx), sz),
        .dx = std.math.lerp(b - a, d - c, sz) * (6 * tx * (1 - tx)),
        .dz = std.math.lerp(c - a, d - b, sx) * (6 * tz * (1 - tz)),
    };
}

// Neighboring texels sample the same scattered stone and brush centers.
const span = 32;
const Dab = struct {
    x: f32,
    z: f32,
    face: f32,
    ax: f32,
    az: f32,
    length: f32,
    tone: f32,
};
const dabs = blk: {
    @setEvalBranchQuota(20_000);
    var grid: [span][span]Dab = undefined;
    for (&grid, 0..) |*row, z| for (row, 0..) |*dab, x| {
        const key = hash(x, z, 15);
        const seed = key *% 0xd8163841;
        const ax = value(seed);
        const az = value(seed >> 16);
        dab.* = .{
            .x = 0.84 * value(key),
            .z = 0.84 * value(key >> 16),
            .face = value(key >> 8),
            .ax = ax,
            .az = az,
            .length = @sqrt(ax * ax + az * az + 0.0001),
            .tone = 0.80 * value(seed >> 8),
        };
    };
    break :blk grid;
};

fn details(x: u32, z: u32) [2]f32 {
    const scale = side / span;
    const u = @as(f32, @floatFromInt(x % scale)) / scale;
    const v = @as(f32, @floatFromInt(z % scale)) / scale;
    var first: f32 = 10;
    var second: f32 = 10;
    var face: f32 = 0;
    var brush: f32 = 0;
    for (0..3) |j| {
        const row = &dabs[(z / scale + span - 1 + j) % span];
        for (0..3) |i| {
            const dab = row[(x / scale + span - 1 + i) % span];
            const dx = @as(f32, @floatFromInt(i)) - 0.5 + dab.x - u;
            const dz = @as(f32, @floatFromInt(j)) - 0.5 + dab.z - v;
            const d = dx * dx + dz * dz;
            if (d < first) {
                second = first;
                first = d;
                face = dab.face;
            } else second = @min(second, d);
            // Rotate a tapered dab around each scattered center. Keep the
            // pale ends and dark roots irregular even on a broad flat lawn.
            if (d < 0.58) {
                const along = (dx * dab.ax + dz * dab.az) / dab.length;
                const across = (dz * dab.ax - dx * dab.az) / dab.length;
                const strength = @max(0, 1 - 1.8 * along * along - (18 + 9 * along) * across * across);
                brush += strength * (dab.tone + 0.90 * along);
            }
        }
    }
    const rim = @max(0, 1 - 8 * (second - first));
    return .{ brush, 0.53 + face * 0.43 - rim * 0.30 + @max(0, 1 - first * 8) * 0.18 };
}

fn channel(v: f32) u8 {
    return @intFromFloat(@round(255 * std.math.clamp(v, 0, 1)));
}

fn paint(x: u32, z: u32) [4]u8 {
    // Two oblique currents, plus shorter ripples where they meet. The
    // integer shears preserve both periods. Transform the slopes too.
    const a = layer(x, z + x, 7, 10, 0x6379);
    const b = layer(x + z, z, 17, 25, 0xd9c1);
    const c = layer(x, z, 43, 61, 0x1638);
    const dx = 0.18 * a.dx + 0.14 * a.dz + 0.19 * b.dx + 0.13 * c.dx;
    const dz = 0.25 * a.dz + 0.13 * b.dx + 0.24 * b.dz + 0.15 * c.dz;
    // Elongated dabs break up differently sized color masses. The dark
    // and light sides of each stroke survive filtering as a soft wash.
    const marks = details(x, z);
    const brush = 0.5 + 1.04 * marks[0] + 0.23 * b.height + 0.29 * c.height + 0.26 * value(hash(x % side, z % side, 4));
    return .{ channel(0.5 + dx), channel(0.5 + dz), channel(brush), channel(marks[1]) };
}

pub fn generate(allocator: std.mem.Allocator) ![]u8 {
    const pixels = try allocator.alloc(u8, side * side * 4);
    for (0..side) |z| {
        for (0..side) |x| {
            pixels[(z * side + x) * 4 ..][0..4].* = paint(@intCast(x), @intCast(z));
        }
    }
    return pixels;
}

test "landscape paint wraps on both axes and mip averages have neutral slopes" {
    const t = std.testing;
    const tile = try generate(t.allocator);
    defer t.allocator.free(tile);
    var sum: [4]usize = @splat(0);
    var deviation: [4]usize = @splat(0);
    for (tile, 0..) |v, i| {
        sum[i % 4] += v;
        deviation[i % 4] += @max(v, 128) - @min(v, 128);
    }
    for (0..side) |i| {
        const n: u32 = @intCast(i);
        try t.expectEqual(paint(n, 0), paint(n, side));
        try t.expectEqual(paint(0, n), paint(side, n));
    }
    for (sum, deviation, 0..) |total, spread, i| {
        const average = total / (side * side);
        if (i < 2) try t.expect(average >= 126 and average <= 129);
        try t.expect(spread / (side * side) > 20);
    }
}
