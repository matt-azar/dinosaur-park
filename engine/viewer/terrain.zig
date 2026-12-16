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
    // Reuse the opaque vertex's alpha. Six bits per corner weight leave room
    // for the surface code in an exactly representable integer. On a paved
    // cell the same bits carry the shared mesher's joined edges and markings.
    const code: u32 = switch (surface) {
        ground.SURFACE_PATH, ground.SURFACE_TRACK, ground.SURFACE_ROAD, ground.SURFACE_CROSSING => @intFromFloat(chunk.codes[i].y),
        else => weight(cover.x) | (weight(cover.y) << 6) | (weight(chunk.codes[i].x) << 12),
    };
    c[3] = @floatFromInt(2 + @as(u32, surface) + 8 * code);
    return c;
}

fn weight(value: f32) u32 {
    return @intFromFloat(@round(std.math.clamp(value, 0, 1) * 63));
}

fn cell(mesh: *Mesh, lakes: *Mesh, chunk: *const Chunk, first: usize, surface: u8, level: f32, counts: *Counts) !void {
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
        const water = try lakes.vertices.addManyAsArray(lakes.allocator, 6);
        for (water, first..) |*v, k| {
            const p = chunk.positions[k];
            // Keep the dry corners negative for a true intersection with
            // the bed. Clamping at corners paints foam up the bank.
            v.* = .{ .pos = .{ p.x, level, p.z }, .normal = .{ 0, 1, 0 }, .color = .{ level - p.y, 0, 0, -3 } };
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
    var a = point(m, x, z);
    var b = point(m, x + dx, z + dz);
    a[1] = @max(a[1], @as(f32, @floatCast(m.water_level)));
    b[1] = @max(b[1], @as(f32, @floatCast(m.water_level)));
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

// Follow ParkVisuals._bridge_cell. The perpendicular axis is the camera
// model's local X, which points toward -Z when the span runs along +X.
fn joined(m: *const Map, x: i64, z: i64, b: u8, road_below: bool) bool {
    return switch (b & 3) {
        cells.BRIDGE_ROAD => m.isRoad(x, z),
        cells.BRIDGE_TRACK => m.isTrack(x, z),
        else => m.bridgeAt(x, z) == b and m.isRoad(x, z) == road_below,
    };
}

fn bridge(mesh: *Mesh, m: *const Map, x: i64, z: i64, bits: u8) !void {
    const along_z = bits & cells.BRIDGE_ALONG_Z != 0;
    const road = bits & 3 == cells.BRIDGE_ROAD;
    const foot = bits & 3 == cells.BRIDGE_FOOT;
    const over = bits & cells.BRIDGE_OVER != 0;
    const stairs = over and !m.isRoad(x, z);
    const length: f32 = @floatCast(m.cellSize());
    const a = point(m, x, z);
    const mid: Vec = .{ a[0] + length * 0.5, m.deck[m.index(x, z)] + 0.025, a[2] + length * 0.5 };
    const yaw: f32 = if (along_z) 0 else std.math.pi * 0.5;
    const across: Vec = if (along_z) .{ 1, 0, 0 } else .{ 0, 0, -1 };
    const along: Vec = if (along_z) .{ 0, 0, 1 } else .{ 1, 0, 0 };
    const lift: Vec = .{ 0, 0.88, 0 };
    const drop: Vec = .{ 0, if (road) 0.45 else if (foot) 0.14 else 0.26, 0 };
    const deck: u32 = if (road) 0x68665f else if (foot) 0xb88a57 else 0x986d48;
    const frame: u32 = if (road) 0xa39e8d else 0x6e523f;
    var joins: [2]bool = undefined;
    var edges: [2]f32 = undefined;
    for ([_]i64{ -1, 1 }, 0..) |sign, j| {
        joins[j] = joined(m, if (along_z) x + sign else x, if (along_z) z else z - sign, bits, m.isRoad(x, z));
        edges[j] = @as(f32, @floatFromInt(sign)) * length * (if (foot and !joins[j]) @as(f32, 0.45) else 0.5);
    }

    // The movement surface is linear on each half cell. Include its center
    // so an arch or a landing never cuts through the walkers' feet.
    var centers = [_]Vec{ mid, mid, mid };
    for ([_]usize{ 0, 2 }, [_]f32{ -0.5, 0.5 }) |j, sign| {
        const step = geo.mul(along, length * sign);
        const sample = geo.add(mid, geo.mul(step, 0.9999));
        centers[j] = geo.add(mid, step);
        centers[j][1] = @as(f32, @floatCast(m.groundY(sample[0], sample[2]))) + 0.025;
    }

    if (stairs) {
        const tread = length / 8;
        const rise = @abs(centers[2][1] - centers[0][1]) / 8;
        const side = geo.mul(across, (edges[0] + edges[1]) * 0.5);
        for (0..8) |k| {
            const t = (@as(f32, @floatFromInt(k)) + 0.5) / 8;
            const p = geo.add(centers[0], geo.mul(geo.sub(centers[2], centers[0]), t));
            try mesh.box(geo.sub(geo.add(p, side), .{ 0, rise * 0.5 + 0.03, 0 }), .{ edges[1] - edges[0], rise + 0.06, tread }, yaw, deck);
        }
    }
    for (0..2) |k| {
        const p = centers[k];
        const q = centers[k + 1];
        const lo = geo.mul(across, edges[0]);
        const hi = geo.mul(across, edges[1]);
        if (!stairs) {
            try mesh.quad(geo.add(p, lo), geo.add(q, lo), geo.add(q, hi), geo.add(p, hi), deck);
            const u = geo.sub(p, drop);
            const v = geo.sub(q, drop);
            try mesh.quad(geo.add(u, hi), geo.add(v, hi), geo.add(v, lo), geo.add(u, lo), frame);
        }
        for (edges, 0..) |offset, j| {
            if (joins[j]) continue;
            const side = geo.mul(across, offset);
            const u = geo.add(if (j == 0) p else q, side);
            const v = geo.add(if (j == 0) q else p, side);
            try mesh.quad(u, geo.sub(u, drop), geo.sub(v, drop), v, frame);
            try mesh.tube(geo.add(u, lift), geo.add(v, lift), 0.058, 0.058, 5, if (road) 0xb9b6a8 else 0x604431);
            try mesh.tube(u, v, 0.095, 0.095, 4, frame);
        }
    }
    for (edges, 0..) |offset, j| {
        if (joins[j]) continue;
        const side = geo.mul(across, offset);
        const post = geo.add(centers[0], side);
        try mesh.tube(geo.sub(post, drop), geo.add(post, lift), 0.072, 0.072, 5, frame);
        if (!m.isBridge(if (along_z) x else x + 1, if (along_z) z + 1 else z)) {
            const end = geo.add(centers[2], side);
            try mesh.tube(geo.sub(end, drop), geo.add(end, lift), 0.072, 0.072, 5, frame);
        }
        if (!over and @mod(if (along_z) z else x, 3) == 0) {
            const bed = @as(f32, @floatCast(m.heightAt(post[0], post[2]))) - 0.18;
            if (bed < post[1]) try mesh.tube(.{ post[0], bed, post[2] }, post, if (road) 0.27 else 0.15, if (road) 0.23 else 0.12, 6, frame);
        }
    }
}

pub fn add(mesh: *Mesh, m: *const Map) !Counts {
    return addWithFences(mesh, m, true);
}

/// The model pass can supply the fence geometry. Keep reporting the same map
/// counts in either case, including gates formed by road or track crossings.
pub fn addWithFences(mesh: *Mesh, m: *const Map, draw_fences: bool) !Counts {
    return addLayers(mesh, mesh, m, draw_fences);
}

pub fn addLayers(mesh: *Mesh, lakes: *Mesh, m: *const Map, draw_fences: bool) !Counts {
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
                try cell(mesh, lakes, chunk, at * 6, surface, @floatCast(m.water_level), &counts);
                if (m.flags[i] & cells.PATH != 0) counts.paths += 1;
                if (m.flags[i] & cells.ROAD != 0) counts.roads += 1;
                if (m.flags[i] & cells.TRACK != 0) counts.tracks += 1;
                if (m.bridge[i] != 0) {
                    counts.bridges += 1;
                    try bridge(mesh, m, x, z, m.bridge[i]);
                }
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
    try t.expectEqual(@as(f32, -3), mesh.vertices.items[6].color[3]);
    try t.expectEqual(@as(f32, 1), mesh.vertices.items[6].color[0]);
    try t.expect(mesh.vertices.items[7].color[0] < 0);
    for (mesh.vertices.items) |v| for (v.pos) |c| try t.expect(std.math.isFinite(c));
}
