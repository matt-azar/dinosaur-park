//! Reuse the terrain builder's corner positions, smooth normals, forest
//! cover, beach and rock weights. Add water, bridge decks and fence rails.
const std = @import("std");
const park = @import("park");
const ground = park.ground;
const cells = park.map;
const Map = cells.Map;
const gd = park.storage.host;
const geo = @import("mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const limit = ground.CHUNK * ground.CHUNK * 6;

pub const Counts = struct {
    cells: usize = 0,
    water: usize = 0,
    paths: usize = 0,
    roads: usize = 0,
    tracks: usize = 0,
    bridges: usize = 0,
    fences: usize = 0,
    gates: usize = 0,
};

const Chunk = struct {
    scratch: ground.Scratch = .{},
    positions: [limit]gd.Vector3 = undefined,
    normals: [limit]gd.Vector3 = undefined,
    colors: [limit]gd.Color = undefined,
    weights: [limit]gd.Vector2 = undefined,
    codes: [limit]gd.Vector2 = undefined,

    fn slice(self: *Chunk, len: usize) ground.Out {
        return .{
            .verts = self.positions[0..len],
            .normals = self.normals[0..len],
            .colors = self.colors[0..len],
            .uv = self.weights[0..len],
            .uv2 = self.codes[0..len],
        };
    }
};

fn mix(a: [4]f32, b: [4]f32, amount: f32) [4]f32 {
    const t = std.math.clamp(amount, 0, 1);
    var out: [4]f32 = undefined;
    for (&out, a, b) |*v, lo, hi| v.* = lo + (hi - lo) * t;
    return out;
}

fn paint(chunk: *const Chunk, i: usize, surface: u8) [4]f32 {
    const t = chunk.colors[i];
    const cover = chunk.weights[i];
    var grass = mix(geo.color(0x6d8f45), geo.color(0xa99a5b), (t.r - 0.43) * 3.4);
    grass = mix(grass, geo.color(0x3e5d3a), cover.x);
    grass = mix(grass, geo.color(0xd8c49a), cover.y);
    grass = mix(grass, geo.color(0xa39a88), chunk.codes[i].x);
    var c = switch (surface) {
        ground.SURFACE_ROAD, ground.SURFACE_CROSSING => geo.color(0x817c72),
        ground.SURFACE_PATH => geo.color(0xd8c49a),
        ground.SURFACE_TRACK => geo.color(0xa28766),
        ground.SURFACE_WORN => geo.color(0x8f6e4e),
        else => grass,
    };
    for (0..3) |ch| c[ch] = @min(1, c[ch] * (0.8 + t.g * 0.36));
    return c;
}

fn cell(mesh: *Mesh, chunk: *const Chunk, first: usize, surface: u8, level: f32, counts: *Counts) !void {
    counts.cells += 1;
    if (surface == ground.SURFACE_HOLE) return;
    const land = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
    var wet = false;
    for (land, first..) |*v, k| {
        const p = chunk.positions[k];
        const n = chunk.normals[k];
        wet = wet or p.y < level;
        v.* = .{ .pos = .{ p.x, p.y, p.z }, .normal = .{ n.x, n.y, n.z }, .color = paint(chunk, k, surface) };
    }
    if (wet) {
        counts.water += 1;
        const water = try mesh.vertices.addManyAsArray(mesh.allocator, 6);
        for (water, first..) |*v, k| {
            const p = chunk.positions[k];
            const depth = @max(0, level - p.y);
            const c = mix(geo.color(0x5f9e8f), geo.color(0x1e4a48), depth / 4);
            v.* = .{ .pos = .{ p.x, level, p.z }, .normal = .{ 0, 1, 0 }, .color = c };
        }
    }
}

fn point(m: *const Map, x: i64, z: i64) Vec {
    return .{ @floatCast(@as(f64, @floatFromInt(x)) * m.cellSize()), @floatCast(m.cornerHeight(x, z)), @floatCast(@as(f64, @floatFromInt(z)) * m.cellSize()) };
}

fn fence(mesh: ?*Mesh, m: *const Map, i: usize, vertical: bool, kind: u8, open: bool, counts: *Counts) !void {
    const stride: usize = @intCast(m.n + @as(i64, @intFromBool(vertical)));
    const x: i64 = @intCast(i % stride);
    const z: i64 = @intCast(i / stride);
    const dx: i64 = @intFromBool(!vertical);
    const dz: i64 = @intFromBool(vertical);
    const gate = m.gateBetween(x - dz, z - dx, x, z);
    counts.fences += 1;
    if (gate) counts.gates += 1;
    const out = mesh orelse return;
    const a = point(m, x, z);
    const b = point(m, x + dx, z + dz);
    const high = kind == cells.FENCE_HIGH;
    const height: f32 = if (high) 4.2 else 2.3;
    const post_color: u32 = if (gate) 0xc68a2e else if (high) 0x465b59 else 0x65503b;
    for ([_]Vec{ a, b }) |p| try out.box(geo.add(p, .{ 0, height * 0.5, 0 }), .{ 0.14, height, 0.14 }, 0, post_color);
    if (open) return;
    const rails: usize = if (high) 5 else 3;
    for (0..rails) |j| {
        const y = height * @as(f32, @floatFromInt(j + 1)) / @as(f32, @floatFromInt(rails)) - 0.14;
        const offset: Vec = .{ 0, y, 0 };
        const rail: u32 = if (gate and j + 1 == rails) 0xc68a2e else if (high) 0x738786 else 0x907052;
        try out.tube(geo.add(a, offset), geo.add(b, offset), 0.052, 0.052, 4, rail);
    }
}

fn bridge(mesh: *Mesh, m: *const Map, x: i64, z: i64, bits: u8) !void {
    const along_z = bits & cells.BRIDGE_ALONG_Z != 0;
    const foot = bits & 3 == cells.BRIDGE_FOOT;
    const length: f32 = @floatCast(m.cellSize());
    const width = length * @as(f32, if (foot) 0.42 else 0.5);
    const a = point(m, x, z);
    const mid: Vec = .{ a[0] + length * 0.5, 0, a[2] + length * 0.5 };
    const yaw: f32 = if (along_z) 0 else std.math.pi * 0.5;
    // Approach each joint from inside the deck cell to pick the right level
    // for bridges over land. Keep the seam exactly on the cell edge.
    var ends: [2]Vec = undefined;
    for (&ends, [_]f32{ -0.5, 0.5 }) |*end, f| {
        const inside = geo.local(mid, yaw, .{ 0, 0, f * length * 0.999 });
        end.* = geo.local(mid, yaw, .{ 0, @as(f32, @floatCast(m.groundY(inside[0], inside[2]))) + 0.025, f * length });
    }
    const side = geo.local(.{ 0, 0, 0 }, yaw, .{ width, 0, 0 });
    const p = geo.sub(ends[0], side);
    const q = geo.sub(ends[1], side);
    const r = geo.add(ends[1], side);
    const s = geo.add(ends[0], side);
    try mesh.quad(p, q, r, s, if (foot) 0xba8a57 else 0x8c8577);
    for ([_]Vec{ p, r }, [_]Vec{ q, s }) |u, v| {
        const lift: Vec = .{ 0, 0.86, 0 };
        try mesh.tube(geo.add(u, lift), geo.add(v, lift), 0.057, 0.057, 4, 0x5c4735);
        try mesh.tube(geo.sub(u, .{ 0, 0.32, 0 }), geo.add(u, lift), 0.069, 0.069, 4, 0x70543f);
        try mesh.tube(u, v, 0.105, 0.105, 5, 0x6e523f);
    }
}

fn detail(mesh: *Mesh, m: *const Map, x: i64, z: i64, surface: u8) !void {
    const track = surface == ground.SURFACE_TRACK;
    const flag = if (track) cells.TRACK else cells.ROAD;
    const across = m.inBounds(x + 1, z) and m.flags[m.index(x + 1, z)] & flag != 0;
    const along = m.inBounds(x, z + 1) and m.flags[m.index(x, z + 1)] & flag != 0;
    const yaw: f32 = if (across and !along) std.math.pi * 0.5 else 0;
    const length: f32 = @floatCast(m.cellSize());
    const corner = point(m, x, z);
    const origin: Vec = .{ corner[0] + length * 0.5, 0, corner[2] + length * 0.5 };
    const lines: usize = if (track) 2 else if (surface == ground.SURFACE_CROSSING) 5 else 1;
    const half = length * @as(f32, if (track) 0.5 else if (lines == 5) 0.40 else 0.24);
    for (0..lines) |i| {
        const lateral = (@as(f32, @floatFromInt(i)) - (@as(f32, @floatFromInt(lines)) - 1) * 0.5) * length * @as(f32, if (track) 0.4 else 0.165);
        var a = geo.local(origin, yaw, .{ lateral, 0, -half });
        var b = geo.local(origin, yaw, .{ lateral, 0, half });
        a[1] = @as(f32, @floatCast(m.heightAt(a[0], a[2]))) + 0.028;
        b[1] = @as(f32, @floatCast(m.heightAt(b[0], b[2]))) + 0.028;
        const side = geo.local(.{ 0, 0, 0 }, yaw, .{ if (lines == 5) length * 0.043 else 0.048, 0, 0 });
        try mesh.quad(geo.sub(a, side), geo.sub(b, side), geo.add(b, side), geo.add(a, side), if (track) 0x4a4948 else 0xeee2bd);
    }
}

pub fn add(mesh: *Mesh, m: *const Map) !Counts {
    return addWithFences(mesh, m, true);
}

/// The model pass can supply the fence geometry. Keep reporting the same map
/// counts in either case, including gates formed by road or track crossings.
pub fn addWithFences(mesh: *Mesh, m: *const Map, draw_fences: bool) !Counts {
    const n = m.n;
    if (n <= 0 or n > 1024) return error.InvalidMapSize;
    const chunk = try mesh.allocator.create(Chunk);
    defer mesh.allocator.destroy(chunk);
    chunk.* = .{};
    const tint = try mesh.allocator.alloc(f32, @intCast((n + 1) * (n + 1)));
    defer mesh.allocator.free(tint);
    // A gentle broad variation replaces the game's optional FastNoiseLite tint.
    for (tint, 0..) |*t, i| {
        const stride: usize = @intCast(n + 1);
        const x: f32 = @floatFromInt(i % stride);
        const z: f32 = @floatFromInt(i / stride);
        t.* = 0.27 * @sin(x * 0.124 + z * 0.07) + 0.19 * @cos(z * 0.17 - x * 0.054);
    }
    var counts: Counts = .{};
    var z0: i64 = 0;
    while (z0 < n) : (z0 += ground.CHUNK) {
        var x0: i64 = 0;
        while (x0 < n) : (x0 += ground.CHUNK) {
            const width = @min(n - x0, ground.CHUNK);
            const depth = @min(n - z0, ground.CHUNK);
            const out = chunk.slice(@intCast(width * depth * 6));
            if (!ground.build(m, &chunk.scratch, n, m.cellSize(), x0, z0, width, depth, tint, m.water_level, ground.USE_SURFACE, out))
                return error.TerrainBuild;
            for (0..@intCast(width * depth)) |at| {
                const w: usize = @intCast(width);
                const x = x0 + @as(i64, @intCast(at % w));
                const z = z0 + @as(i64, @intCast(at / w));
                const i = m.index(x, z);
                const surface = ground.surface(m, x, z);
                try cell(mesh, chunk, at * 6, surface, @floatCast(m.water_level), &counts);
                if (m.flags[i] & cells.PATH != 0) counts.paths += 1;
                if (m.flags[i] & cells.ROAD != 0) counts.roads += 1;
                if (m.flags[i] & cells.TRACK != 0) counts.tracks += 1;
                if (m.bridge[i] != 0) {
                    counts.bridges += 1;
                    try bridge(mesh, m, x, z, m.bridge[i]);
                }
                if (surface == ground.SURFACE_ROAD or surface == ground.SURFACE_TRACK or surface == ground.SURFACE_CROSSING)
                    try detail(mesh, m, x, z, surface);
            }
        }
    }
    const rails = if (draw_fences) mesh else null;
    for (m.fence_h, 0..) |kind, i| if (kind != cells.FENCE_NONE) try fence(rails, m, i, false, kind, m.open_h[i] != 0, &counts);
    for (m.fence_v, 0..) |kind, i| if (kind != cells.FENCE_NONE) try fence(rails, m, i, true, kind, m.open_v[i] != 0, &counts);
    return counts;
}

test "a partial chunk uses the shared terrain corners and a sloped bridge over water" {
    const t = std.testing;
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const n = 33;
    var heights = gd.PackedFloat32Array.init();
    defer heights.deinit();
    heights.resize((n + 1) * (n + 1));
    @memset(heights.itemsMut(), 1);
    heights.itemsMut()[0] = -1;
    try t.expect(m.setHeights(&heights, n, 2));
    const empty: [n * n]u8 = @splat(0);
    var path = empty;
    path[0] = 1;
    var deck: [n * n]f32 = @splat(0);
    deck[0] = 1.4;
    var decks = empty;
    decks[0] = cells.BRIDGE_FOOT;
    try t.expect(m.setCells(n, &empty, &path, &empty, &empty, &empty, &decks, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const counts = try add(&mesh, m);
    try t.expectEqual(n * n, counts.cells);
    try t.expectEqual(1, counts.water);
    try t.expectEqual(1, counts.bridges);
    try t.expectEqual(@as(f32, -1), mesh.vertices.items[0].pos[1]);
    try t.expectEqual(@as(f32, 0), mesh.vertices.items[6].pos[1]);
    for (mesh.vertices.items) |v| for (v.pos) |c| try t.expect(std.math.isFinite(c));
}
