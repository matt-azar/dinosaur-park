//! Static, two-sided foliage. The same seed and cell yield the same
//! arrangement after an edit. Only the vertex shader moves the tips.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Vertex = @import("rendering/types.zig").Vertex;
const Vec = geo.Vec;
const cells = park.map;
const Rng = park.rng.Rng;
const tau = 2 * std.math.pi;
const flowers = [_]u32{ 0xa8432f, 0xd2a03c, 0x7a6aa0, 0xefe2c4, 0xc27f7a };

fn vertex(pos: Vec, rgb: u32, tip: bool) Vertex {
    var c = geo.color(rgb);
    c[3] = if (tip) -4 else -5;
    // Both sides receive the same sky fill as the ground beneath them.
    return .{ .pos = pos, .normal = .{ 0, 1, 0 }, .color = c };
}

fn root(m: *const cells.Map, x: f32, z: f32, rgb: u32) Vertex {
    // Sample both ends of the base on the terrain's actual diagonal.
    const y: f32 = @floatCast(m.heightAt(x, z));
    return vertex(.{ x, y - 0.021, z }, rgb, false);
}

fn bloom(out: []Vertex, center: Vec, yaw: f32, rgb: u32) void {
    // Four broad petals tilt upward around a warm center. Mark the entire
    // head as a tip so it stays attached to the flowering stem in wind.
    const eye = vertex(center, 0xd2a03c, true);
    for (0..4) |i| {
        const angle = yaw + @as(f32, @floatFromInt(i)) * (tau / 4.0);
        const side = geo.local(center, angle, .{ -0.043, 0.022, 0.056 });
        const end = geo.local(center, angle, .{ 0.039, 0.045, 0.061 });
        out[i * 3 ..][0..3].* = .{ eye, vertex(side, rgb, true), vertex(end, rgb, true) };
    }
}

fn clump(out: []Vertex, m: *const cells.Map, rng: *Rng, pos: Vec, reed: bool, flower: ?u32, dry: bool) void {
    // On open grass, trade the second arch for two more blades. Group
    // three of the seven into a shorter offset shoot. Each site still
    // costs nine triangles, with no extra draws or per-frame simulation.
    const pair = !reed and flower == null and rng.float() < 0.68;
    const blades: usize = if (pair) 7 else if (reed) 6 else 5;
    const yaw: f32 = @floatCast(rng.float() * tau);
    const height: f32 = @floatCast(if (reed) rng.range(0.52, 0.90) else rng.range(0.19, 0.38));
    const cell: f32 = @floatCast(m.cellSize());
    const size = @min(1, cell * 0.69);
    var origin = pos;
    const low: u32 = if (reed) 0x315f4c else if (dry) 0x685f35 else 0x3e5d3a;
    const high: u32 = if (reed) 0x8ba966 else if (dry) 0xc9a559 else 0x93ac58;
    for (0..blades) |i| {
        // Splay the shorter blades around a tall central spear. Each faces
        // a different direction so the tuft still reads from a low camera.
        const shoot = pair and i >= 4;
        const stem = i == 0 and flower != null;
        const turn = yaw + @as(f32, @floatFromInt(i)) * 2.39996;
        const dx = @cos(turn);
        const dz = @sin(turn);
        if (pair and i == 4) {
            const inset = size * 0.33;
            const gap = @min(cell * 0.5 - inset, size * @as(f32, @floatCast(rng.range(0.29, 0.56))));
            // Keep the new shoot in the vetted grass cell and follow
            // its actual slope rather than floating on the first root.
            inline for (.{ 0, 2 }, .{ dx, dz }) |k, dir| {
                const lo = @floor(pos[k] / cell) * cell;
                const step = dir * gap;
                const next = pos[k] + step;
                origin[k] = if (next < lo + inset or next > lo + cell - inset) pos[k] - step else next;
            }
            origin[1] = @floatCast(m.heightAt(origin[0], origin[2]));
        }
        const center = i == 0 or (pair and i == 4);
        const lean: f32 = @floatCast(if (center) rng.range(0.036, 0.12) else if (reed) rng.range(0.08, 0.21) else rng.range(0.15, 0.29));
        const lift: f32 = if (stem) 1.12 else if (center) 1.0 else @floatCast(rng.range(0.52, 0.94));
        const radius: f32 = if (center) 0 else @floatCast(rng.range(0.035, 0.085));
        const width = size * @as(f32, @floatCast(if (stem) 0.012 else if (reed) 0.029 else rng.range(0.026, 0.046)));
        const x = origin[0] + dx * radius * size;
        const z = origin[2] + dz * radius * size;
        const tip = geo.add(origin, .{ dx * lean * size, height * lift * @as(f32, if (shoot) 0.63 else 1), dz * lean * size });
        const hue: u32 = if (center or i == 3) high else if (reed) 0x60905c else if (dry) 0xa99a5b else 0x6d8f45;
        const a = root(m, x - dz * width, z + dx * width, low);
        const b = root(m, x + dz * width, z - dx * width, if (dry) 0x776637 else 0x4b6a37);
        const end = vertex(tip, hue, true);
        const base = out[3 * i ..][0..3];
        if (i == 1 or (i == 2 and !pair)) {
            // Curving blades break up the straight silhouettes in
            // walk mode. Keep the lower half rooted as the tips blow.
            const reach = (lean - radius) * 0.24 * size;
            const waist = Vec{ x + dx * reach, pos[1] + height * lift * 0.71, z + dz * reach };
            const edge = Vec{ -dz * width * 0.80, 0, dx * width * 0.80 };
            const left = vertex(geo.add(waist, edge), if (dry) 0x94793e else 0x4c783d, false);
            const right = vertex(geo.sub(waist, edge), if (dry) 0xbfa661 else 0x77964e, false);
            base.* = .{ a, b, left };
            out[blades * 3 + (i - 1) * 6 ..][0..6].* = .{ left, b, right, left, right, end };
        } else base.* = .{ a, b, end };
        if (stem) bloom(out[blades * 3 + 12 ..], tip, yaw, flower.?);
    }
}

// Read alternate bits of a Morton index. The largest map has 128
// patches per side. Keep nearby patches together in the GPU's batches.
fn axis(index: usize) usize {
    var value = index & 0x5555;
    value = (value | (value >> 1)) & 0x3333;
    value = (value | (value >> 2)) & 0x0f0f;
    return (value | (value >> 4)) & 0xff;
}

pub fn build(mesh: *geo.Mesh, m: *const cells.Map, seed: u64) !void {
    if (m.n <= 0 or m.n > 1024) return error.InvalidMapSize;
    const n: usize = @intCast(m.n);
    const cell = m.cellSize();
    const margin = @min(0.33, cell * 0.25);
    // Limit each 8x8 patch independently, so a dense meadow near the
    // landing cannot exhaust the island's allowance. Step by an odd
    // number to examine each of its 64 sites once in a shuffled order.
    const side = (n + 7) / 8;
    const budget = @min(684, 1_000_000 / (side * side));
    try mesh.vertices.ensureUnusedCapacity(mesh.allocator, side * side * budget);
    const span = std.math.ceilPowerOfTwoAssert(usize, side);
    for (0..span * span) |code| {
        const bx = axis(code);
        const bz = axis(code >> 1);
        if (bx >= side or bz >= side) continue;
        var patch = park.rng.at(seed, bx, bz, 0x6d6561646f77);
        const start: usize = @intCast(patch.below(64));
        const step: usize = @intCast(patch.below(64) | 1);
        const color = flowers[@intCast(patch.below(flowers.len))];
        const density = patch.range(0.46, 0.96);
        const limit = mesh.vertices.items.len + budget;
        for (0..64) |j| {
            if (limit - mesh.vertices.items.len < 27) break;
            const k = (start + j * step) % 64;
            const x = bx * 8 + k % 8;
            const z = bz * 8 + k / 8;
            if (x >= n or z >= n) continue;
            const at = z * n + x;
            if (m.flags[at] & (cells.PATH | cells.ROAD | cells.TRACK | cells.BUILT | cells.BOLLARD) != 0 or
                m.bridge[at] != 0 or m.tree[at] != 0 or m.hole[at] != 0) continue;
            var rng = park.rng.at(seed, x, z, 0x626c616465);
            const wx: f32 = @floatCast(@as(f64, @floatFromInt(x)) * cell + rng.range(margin, cell - margin));
            const wz: f32 = @floatCast(@as(f64, @floatFromInt(z)) * cell + rng.range(margin, cell - margin));
            const ground = m.heightAt(wx, wz);
            const shore = ground - m.water_level;
            if (shore < -0.12 or shore > 35) continue;
            const reed = shore < 0.40;
            if (m.cellSlope(@intCast(x), @intCast(z)) > cell * @as(f64, if (reed) 0.32 else 0.52)) continue;
            if (rng.float() > density and !reed) continue;
            const dry = rng.float() < std.math.clamp((shore - 4.0) * 0.049, 0.05, 0.8);
            const flower: ?u32 = if (!reed and !dry and rng.float() < 0.12) color else null;
            const need: usize = if (reed) 30 else if (flower != null) 39 else 27;
            if (need > limit - mesh.vertices.items.len) continue;
            const out = try mesh.vertices.addManyAsSlice(mesh.allocator, need);
            clump(out, m, &rng, .{ wx, @floatCast(ground), wz }, reed, flower, dry);
        }
    }
}

test "meadow repeats at a fixed seed and leaves the paved half of an island bare" {
    const t = std.testing;
    const n = 24;
    var m: cells.Map = undefined;
    m.init();
    defer m.deinit();
    const Packed = park.storage.host.PackedFloat32Array;
    var hs = Packed.fromSlice(&@as([(n + 1) * (n + 1)]f32, @splat(2)));
    defer hs.deinit();
    try t.expect(m.setHeights(&hs, n, 2));
    const empty: [n * n]u8 = @splat(0);
    var path = empty;
    @memset(path[0 .. n * n / 2], 1);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &path, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    try build(&mesh, &m, 123);
    const count = mesh.vertices.items.len;
    try t.expect(count > 684 and count <= 9 * 684);
    for (mesh.vertices.items) |v| {
        try t.expect(v.pos[2] > n);
        try t.expect(v.color[3] == -4 or v.color[3] == -5);
    }
    try build(&mesh, &m, 123);
    try t.expectEqualSlices(Vertex, mesh.vertices.items[0..count], mesh.vertices.items[count..]);
}
