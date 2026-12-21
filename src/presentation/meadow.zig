//! Static, two-sided foliage. The same seed and cell yield the same
//! arrangement after an edit. Wind, grazing and mowing run on the GPU.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Vertex = @import("rendering/types.zig").Vertex;
const Vec = geo.Vec;
const cells = park.map;
const soil = @import("soil.zig");
const Rng = park.rng.Rng;
const tau = 2 * std.math.pi;
const patch_budget = 1152;
const flowers = [_]u32{ 0xa8432f, 0xd2a03c, 0x7a6aa0, 0xefe2c4, 0xc27f7a };

fn vertex(pos: Vec, rgb: u32, tip: bool) Vertex {
    var c = geo.color(rgb);
    c[3] = if (tip) -4 else -5;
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

fn clump(out: []Vertex, m: *const cells.Map, rng: *Rng, pos: Vec, reed: bool, flower: ?u32, dry: bool, tall: f32) void {
    // On open grass, trade the second arch for two more blades. Group
    // three of the seven into a shorter offset shoot. Each site still
    // costs nine triangles, with no extra draws or per-frame simulation.
    const pair = !reed and flower == null and rng.float() < 0.86;
    const blades: usize = if (pair) 7 else if (reed) 6 else 5;
    const yaw: f32 = @floatCast(rng.float() * tau);
    const height = tall * @as(f32, @floatCast(if (reed) rng.range(0.52, 0.90) else rng.range(0.30, 0.54)));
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
            const gap = @min(cell * 0.5 - inset, size * @as(f32, @floatCast(rng.range(0.35, 0.65))));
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
        const width = size * @as(f32, @floatCast(if (stem) 0.012 else if (reed) 0.029 else rng.range(0.029, 0.053)));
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
    // The shader supplies upright lighting for grass. Use these attributes
    // for one pasture lookup point per shoot and each vertex's lift above
    // its root. Reeds on the bank are above the reach of the lawn mower.
    for (out, 0..) |*v, i| {
        const anchor = if (pair and i >= 4 * 3 and i < blades * 3) origin else pos;
        v.normal = .{ anchor[0], if (reed) -1 else @max(0, v.pos[1] - anchor[1]), anchor[2] };
    }
}

// Low, chipped stones. Bury every rim point in the actual ground so the
// downhill edge sits flush even at a change in slope.
fn stone(out: []Vertex, m: *const cells.Map, rng: *Rng, pos: Vec, max_radius: f32) void {
    const radius = max_radius * @as(f32, @floatCast(rng.range(0.47, 1.0)));
    const lift = radius * @as(f32, @floatCast(rng.range(0.34, 0.63)));
    const top = geo.add(pos, .{ radius * 0.12, lift, radius * 0.15 });
    const turn: f32 = @floatCast(rng.float() * tau);
    const shade: u32 = if (rng.float() < 0.5) 0xa69c86 else 0x8f8a8b;
    var face = geo.color(shade);
    var edge = geo.color(geo.tint(shade, 0.55));
    face[3] = -13;
    edge[3] = -13;
    var rim: [6]Vec = undefined;
    const arc = comptime @import("rendering/directions.zig").circle(6, .fixed_step);
    for (&rim, arc[0..rim.len]) |*v, dir| {
        const span = radius * @as(f32, @floatCast(rng.range(0.72, 1.0)));
        v.* = geo.local(pos, turn, .{ dir.cos * span, 0, dir.sin * span * 0.72 });
        v[1] = @as(f32, @floatCast(m.heightAt(v[0], v[2]))) - 0.028;
    }
    for (rim, 0..) |a, i| {
        const b = rim[(i + 1) % rim.len];
        const n = geo.unit(geo.cross(geo.sub(b, top), geo.sub(a, top)));
        out[i * 3 ..][0..3].* = .{
            .{ .pos = top, .normal = n, .color = face },
            .{ .pos = b, .normal = n, .color = edge },
            .{ .pos = a, .normal = n, .color = edge },
        };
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
    return buildCached(null, null, mesh, m, seed);
}

/// The last meadow of each 8 x 8 patch with the key of everything it read,
/// so a map edit rebuilds only the patches around the cells it changed.
pub const Cache = struct {
    allocator: std.mem.Allocator,
    keys: []?u64 = &.{},
    patches: [][]Vertex = &.{},
    /// Patches stay here instead of being copied into the mesh (terrain
    /// Cache `segmented`).
    segmented: bool = false,

    pub fn deinit(self: *Cache) void {
        for (self.patches) |p| self.allocator.free(p);
        self.allocator.free(self.patches);
        self.allocator.free(self.keys);
        self.* = .{ .allocator = self.allocator };
    }

    fn fit(self: *Cache, count: usize) !void {
        if (self.keys.len == count) return;
        const segmented = self.segmented;
        self.deinit();
        self.segmented = segmented;
        self.keys = try self.allocator.alloc(?u64, count);
        @memset(self.keys, null);
        self.patches = try self.allocator.alloc([]Vertex, count);
        @memset(self.patches, &.{});
    }
};

/// Everything one patch reads: its cells and a cell beyond them, the
/// corner heights around them and the island-wide inputs.
fn patchKey(m: *const cells.Map, seed: u64, budget: usize, bx: usize, bz: usize, soiled: bool) u64 {
    const n: usize = @intCast(m.n);
    var h = std.hash.Wyhash.init(seed);
    const cell = m.cellSize();
    inline for (.{ n, bx, bz, budget, cell, m.water_level }) |v| h.update(std.mem.asBytes(&v));
    const x0 = (bx * 8) -| 1;
    const z0 = (bz * 8) -| 1;
    for (z0..@min(n + 1, bz * 8 + 10)) |row| {
        const heights = m.field.heights[row * (n + 1) ..][0 .. n + 1];
        h.update(std.mem.sliceAsBytes(heights[x0..@min(n + 1, bx * 8 + 10)]));
    }
    for (z0..@min(n, bz * 8 + 9)) |row| {
        const a = row * n + x0;
        const b = row * n + @min(n, bx * 8 + 9);
        inline for (.{ m.flags, m.tree, m.hole, m.bridge, m.deck }) |field|
            h.update(std.mem.sliceAsBytes(field[a..b]));
    }
    // The trees and water that decide how dry its soil is (soil.zig).
    if (soiled) for ((bz * 8) -| soil.reach..@min(n, bz * 8 + 8 + soil.reach)) |row| {
        const a = row * n + ((bx * 8) -| soil.reach);
        const b = row * n + @min(n, bx * 8 + 8 + soil.reach);
        h.update(m.tree[a..b]);
        var wet: u32 = 0;
        for (m.flags[a..b]) |flags| wet = wet << 1 | @intFromBool(flags & cells.WATER != 0);
        h.update(std.mem.asBytes(&wet));
    };
    return h.final();
}

/// `changes` (terrain.Cache, or null) says which patches may have changed
/// since the last build, and is told the box of each patch rebuilt.
pub fn buildCached(cache: ?*Cache, changes: anytype, mesh: *geo.Mesh, m: *const cells.Map, seed: u64) !void {
    if (m.n <= 0 or m.n > 1024) return error.InvalidMapSize;
    const n: usize = @intCast(m.n);
    // Limit each 8x8 patch independently, so a dense meadow near the
    // landing cannot exhaust the island's allowance. Step by an odd
    // number to examine each of its 64 sites once in a shuffled order.
    const side = (n + 7) / 8;
    const budget = @min(patch_budget, 1_000_000 / (side * side));
    try mesh.vertices.ensureUnusedCapacity(mesh.allocator, side * side * budget);
    if (cache) |c| try c.fit(side * side);
    const climate = mesh.climate.id();
    const span = std.math.ceilPowerOfTwoAssert(usize, side);
    for (0..span * span) |code| {
        const bx = axis(code);
        const bz = axis(code >> 1);
        if (bx >= side or bz >= side) continue;
        const c = cache orelse {
            try patch(mesh, m, seed, budget, bx, bz);
            continue;
        };
        const at = bz * side + bx;
        // patchKey reads one cell around the patch and the corners past it,
        // and trees further out on an island with a climate.
        const far = c.keys[at] != null and @TypeOf(changes) != @TypeOf(null) and !changes.near(bx * 8, bz * 8, 8, if (climate != 0) soil.reach + 1 else 2);
        const key = if (far) c.keys[at].? else patchKey(m, seed ^ climate, budget, bx, bz, climate != 0);
        if (c.keys[at] == key) {
            if (!c.segmented) mesh.vertices.appendSliceAssumeCapacity(c.patches[at]);
            continue;
        }
        const start = mesh.vertices.items.len;
        try patch(mesh, m, seed, budget, bx, bz);
        const copy = try c.allocator.dupe(Vertex, mesh.vertices.items[start..]);
        if (@TypeOf(changes) != @TypeOf(null)) {
            const Box = @import("rendering/terrain_chunks.zig").Box;
            if (c.patches[at].len != 0) changes.touch(Box.scan(c.patches[at]));
            if (copy.len != 0) changes.touch(Box.scan(copy));
        }
        c.allocator.free(c.patches[at]);
        c.patches[at] = copy;
        c.keys[at] = key;
        if (c.segmented) mesh.vertices.shrinkRetainingCapacity(start);
    }
}

/// The middle of a cell, in cells.
fn middle(at: usize) f64 {
    return @as(f64, @floatFromInt(at)) + 0.5;
}

fn patch(mesh: *geo.Mesh, m: *const cells.Map, seed: u64, budget: usize, bx: usize, bz: usize) !void {
    const n: usize = @intCast(m.n);
    const cell = m.cellSize();
    const margin = @min(0.33, cell * 0.25);
    var rand = park.rng.at(seed, bx, bz, 0x6d6561646f77);
    const start: usize = @intCast(rand.below(64));
    const step: usize = @intCast(rand.below(64) | 1);
    const color = flowers[@intCast(rand.below(flowers.len))];
    const density = rand.range(0.58, 1.0);
    const limit = mesh.vertices.items.len + budget;
    for (0..64) |j| {
        if (limit - mesh.vertices.items.len < 27) break;
        const k = (start + j * step) % 64;
        const x = bx * 8 + k % 8;
        const z = bz * 8 + k / 8;
        if (x >= n or z >= n) continue;
        const at = z * n + x;
        if (m.flags[at] & (cells.PATH | cells.ROAD | cells.TRACK | cells.BUILT | cells.BOLLARD) != 0 or
            m.bridge[at] != 0 or m.hole[at] != 0) continue;
        var rng = park.rng.at(seed, x, z, 0x626c616465);
        const wx: f32 = @floatCast(@as(f64, @floatFromInt(x)) * cell + rng.range(margin, cell - margin));
        const wz: f32 = @floatCast(@as(f64, @floatFromInt(z)) * cell + rng.range(margin, cell - margin));
        const ground = m.heightAt(wx, wz);
        const shore = ground - m.water_level;
        if (shore < -0.12 or shore > 35) continue;
        const reed = shore < 0.40;
        const climate = mesh.climate;
        const slope = m.cellSlope(@intCast(x), @intCast(z)) / cell;
        if (slope > 0.97) continue;
        // A beach is open sand, with a rare tuft.
        if (climate.known() and shore < 0.8 and slope < 0.16 and rng.float() < 0.985) continue;
        const steep = slope > @as(f64, if (reed) 0.32 else 0.52);
        const wood = m.tree[at] != 0;
        if (wood and rng.float() > 0.49) continue;
        if (rng.float() < @as(f64, if (steep) 0.30 else if (reed or wood) 0.13 else 0.045)) {
            const out = try mesh.vertices.addManyAsSlice(mesh.allocator, 18);
            stone(out, m, &rng, .{ wx, @floatCast(ground), wz }, @floatCast(margin));
            continue;
        }
        if (steep or (rng.float() > density and !reed)) continue;
        const here = if (climate.known()) soil.at(m, climate, middle(x), middle(z)) else soil.Soil{ .parched = 0, .shaded = 0 };
        var parched = std.math.clamp((shore - 4.0) * 0.049, 0.05, 0.8);
        if (climate.known()) parched = std.math.lerp(parched * (1 - 0.85 * here.shaded), 0.96, here.parched);
        const dry = rng.float() < parched;
        const flower: ?u32 = if (!reed and !wood and !dry and rng.float() < 0.12) color else null;
        const need: usize = if (reed) 30 else if (flower != null) 39 else 27;
        if (need > limit - mesh.vertices.items.len) continue;
        const out = try mesh.vertices.addManyAsSlice(mesh.allocator, need);
        clump(out, m, &rng, .{ wx, @floatCast(ground), wz }, reed, flower, dry, @floatCast(1 + 0.7 * here.parched));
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
    try t.expect(count > patch_budget and count <= 9 * patch_budget);
    var stones: usize = 0;
    for (mesh.vertices.items) |v| {
        try t.expect(v.pos[2] > n);
        if (v.color[3] == -13) {
            try t.expect(v.normal[1] > 0);
            stones += 1;
        } else {
            try t.expect(v.color[3] == -4 or v.color[3] == -5);
            try t.expect(v.normal[2] > n);
            try t.expectEqual(@max(0, v.pos[1] - 2), v.normal[1]);
        }
    }
    try t.expect(stones > 0 and stones % 18 == 0);
    try build(&mesh, &m, 123);
    try t.expectEqualSlices(Vertex, mesh.vertices.items[0..count], mesh.vertices.items[count..]);
}

test "a cached meadow matches a fresh one after an edit and rebuilds only nearby patches" {
    const t = std.testing;
    const n = 40;
    var m: cells.Map = undefined;
    m.init();
    defer m.deinit();
    const Packed = park.storage.host.PackedFloat32Array;
    var heights: [(n + 1) * (n + 1)]f32 = undefined;
    for (&heights, 0..) |*h, i| h.* = 2 + @as(f32, @floatFromInt(i % 7)) * 0.05;
    var hs = Packed.fromSlice(&heights);
    defer hs.deinit();
    try t.expect(m.setHeights(&hs, n, 2));
    const empty: [n * n]u8 = @splat(0);
    const deck: [n * n]f32 = @splat(0);
    try t.expect(m.setCells(n, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &empty, &deck));
    m.water_level = 0;
    var cache = Cache{ .allocator = t.allocator };
    defer cache.deinit();
    var a = geo.Mesh.init(t.allocator);
    defer a.deinit();
    var b = geo.Mesh.init(t.allocator);
    defer b.deinit();
    try buildCached(&cache, null, &a, &m, 9);
    try build(&b, &m, 9);
    try t.expectEqualSlices(Vertex, b.vertices.items, a.vertices.items);
    var old_keys: [25]?u64 = undefined;
    @memcpy(&old_keys, cache.keys);
    // A tree in one cell changes its own patch and none far away.
    m.tree[12 * n + 12] = cells.TREE;
    a.vertices.clearRetainingCapacity();
    b.vertices.clearRetainingCapacity();
    try buildCached(&cache, null, &a, &m, 9);
    try build(&b, &m, 9);
    try t.expectEqualSlices(Vertex, b.vertices.items, a.vertices.items);
    var changed: usize = 0;
    for (old_keys, cache.keys) |was, now| changed += @intFromBool(was != now);
    try t.expectEqual(@as(usize, 1), changed);
}
