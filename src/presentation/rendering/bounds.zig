//! Column-major model transforms and conservative culling in SDL clip space.
const std = @import("std");
const data = @import("../../core/assets/model_data.zig");
const geo = @import("mesh.zig");
const Camera = @import("types.zig").Camera;
const Vec = data.Vec;
const Mat = data.Mat4;

pub fn world(pos: Vec, yaw: f32, s: Vec) Mat {
    const c = @cos(yaw);
    const t = @sin(yaw);
    return .{
        c * s[0], 0,      -t * s[0], 0,
        0,        s[1],   0,         0,
        t * s[2], 0,      c * s[2],  0,
        pos[0],   pos[1], pos[2],    1,
    };
}

pub fn point(m: Mat, p: Vec) Vec {
    var out: Vec = undefined;
    for (0..3) |i| out[i] = m[i] * p[0] + m[i + 4] * p[1] + m[i + 8] * p[2] + m[i + 12];
    return out;
}

pub const Sphere = struct {
    center: Vec,
    radius: f32,

    pub fn transformed(model: data.Bounds, m: Mat) Sphere {
        const mid = geo.mul(geo.add(model.min, model.max), 0.5);
        const half = geo.mul(geo.sub(model.max, model.min), 0.5);
        var extent: Vec = undefined;
        for (0..3) |i| {
            extent[i] = @abs(m[i]) * half[0] + @abs(m[i + 4]) * half[1] + @abs(m[i + 8]) * half[2];
        }
        return .{ .center = point(m, mid), .radius = @sqrt(geo.dot(extent, extent)) };
    }
};

/// Eight spheres side by side: `x[k]`, `y[k]`, `z[k]` and `r[k]` are sphere
/// `k`. A scan of many rows (the fixed scenery, each frame) tests eight in
/// a step and reads four columns instead of every row.
pub const lanes = 8;
pub const Lane = @Vector(lanes, f32);
pub const Spheres = struct {
    x: [lanes]f32 = @splat(0),
    y: [lanes]f32 = @splat(0),
    z: [lanes]f32 = @splat(0),
    r: [lanes]f32 = @splat(0),

    pub fn set(self: *Spheres, k: usize, s: Sphere) void {
        self.x[k] = s.center[0];
        self.y[k] = s.center[1];
        self.z[k] = s.center[2];
        self.r[k] = s.radius;
    }

    pub fn get(self: Spheres, k: usize) Sphere {
        return .{ .center = .{ self.x[k], self.y[k], self.z[k] }, .radius = self.r[k] };
    }
};

pub fn each(v: f32) Lane {
    return @splat(v);
}

pub const View = struct {
    planes: [6]data.Vec4,
    eye: Vec,
    fog_end: f32,
    quality: f32,
    focal: f32,
    forward: Vec,

    /// Diameter as a fraction of screen height. Use camera depth rather
    /// than distance so wide windows keep peripheral animals detailed.
    pub fn coverage(self: *const View, s: Sphere) f32 {
        const depth = geo.dot(geo.sub(s.center, self.eye), self.forward);
        return s.radius * self.focal / @max(0.01, depth);
    }

    /// A distant skin has 48 cells across its longest axis. At Medium a
    /// cell covers about two pixels in a 1,000-pixel-tall view. Switch
    /// back a little later on approach so turning does not flicker.
    pub fn distant(self: *const View, diameter: f32, was_far: bool, herd: usize) bool {
        // A large reserve can put a thousand animated skins in one view.
        // Base the budget on live population, never on frame time or
        // visibility last frame. Panning cannot change an animal's budget.
        // At 1000 px, the High and Ultra clusters stay below about 2.5
        // and 2 pixels respectively at the switch to the lighter mesh.
        const normal: f32 = if (self.quality < 1) 0.14 else if (self.quality < 2) 0.10 else if (self.quality < 3) 0.05 else 0;
        const crowded: f32 = if (self.quality < 1) 0.14 else if (self.quality < 2) 0.13 else if (self.quality < 3) 0.12 else 0.10;
        const pressure = std.math.clamp((@as(f32, @floatFromInt(herd)) - 192) / 768, 0, 1);
        const limit = std.math.lerp(normal, crowded, pressure);
        return diameter < (if (was_far) 1.10 * limit else limit);
    }

    /// Baked skins use the original far threshold and add a finer
    /// intermediate mesh. Keep the single runtime reduction for local
    /// model packs that have no matching pair of baked lists.
    pub fn skinLevel(self: *const View, diameter: f32, previous: u2, herd: usize, baked: bool) u2 {
        if (!baked) return @intFromBool(self.distant(diameter, previous == 1, herd));
        if (self.distant(diameter, previous == 2, herd)) return 2;
        const limit: f32 = if (self.quality >= 3) 0.16 else 0.18;
        return @intFromBool(diameter < (if (previous != 0) limit * 1.08 else limit));
    }

    pub fn from(cam: Camera) View {
        var v: View = .{
            .eye = cam.eye,
            .fog_end = cam.fog_end,
            .planes = undefined,
            .quality = cam.details[1],
            .focal = @sqrt(cam.mvp[1] * cam.mvp[1] + cam.mvp[5] * cam.mvp[5] + cam.mvp[9] * cam.mvp[9]),
            .forward = .{ cam.mvp[3], cam.mvp[7], cam.mvp[11] },
        };
        // +/- x <= w, +/- y <= w, 0 <= z <= w
        for (&v.planes, 0..) |*plane, i| {
            for (plane, 0..) |*x, j| {
                const z = cam.mvp[j * 4 + i / 2];
                const w = cam.mvp[j * 4 + 3];
                x.* = if (i == 4) z else if (i % 2 == 0) w + z else w - z;
            }
            const n = plane[0..3].*;
            const len = @sqrt(geo.dot(n, n));
            if (len > 0) for (plane) |*c| {
                c.* /= len;
            };
        }
        return v;
    }

    pub fn distance2(self: *const View, p: Vec) f32 {
        const delta = geo.sub(p, self.eye);
        return geo.dot(delta, delta);
    }

    pub fn sees(self: *const View, s: Sphere) bool {
        const r = self.fog_end + s.radius;
        if (self.distance2(s.center) > r * r) return false;
        for (self.planes) |p| {
            if (geo.dot(p[0..3].*, s.center) + p[3] < -s.radius) return false;
        }
        return true;
    }

    /// `sees` for eight spheres, bit `k` for sphere `k`. Each lane does the
    /// same operations in the same order as `sees`, so it gives the same
    /// answer for every sphere.
    pub fn sees8(self: *const View, s: Spheres) u8 {
        const x: Lane = s.x;
        const y: Lane = s.y;
        const z: Lane = s.z;
        const r: Lane = s.r;
        const dx = x - each(self.eye[0]);
        const dy = y - each(self.eye[1]);
        const dz = z - each(self.eye[2]);
        const reach = each(self.fog_end) + r;
        var out: u8 = @bitCast(dx * dx + dy * dy + dz * dz > reach * reach);
        for (self.planes) |p| {
            out |= @bitCast(each(p[0]) * x + each(p[1]) * y + each(p[2]) * z + each(p[3]) < -r);
        }
        return ~out;
    }

    /// `coverage` for eight spheres.
    pub fn coverage8(self: *const View, s: Spheres) [lanes]f32 {
        const dx = @as(Lane, s.x) - each(self.eye[0]);
        const dy = @as(Lane, s.y) - each(self.eye[1]);
        const dz = @as(Lane, s.z) - each(self.eye[2]);
        const depth = dx * each(self.forward[0]) + dy * each(self.forward[1]) + dz * each(self.forward[2]);
        return @as(Lane, s.r) * each(self.focal) / @max(each(0.01), depth);
    }
};

test "positive yaw turns +Z toward +X and preserves the local pivot" {
    const pos: Vec = .{ 10, 3, -3 };
    const m = world(pos, std.math.pi / 2.0, .{ 2, 3, 4 });
    try std.testing.expectEqual(pos, point(m, @splat(0)));
    const head = point(m, .{ 0, 1, 1 });
    for (head, Vec{ 14, 6, -3 }) |a, b| try std.testing.expectApproxEqAbs(b, a, 1e-5);
}

test "the frustum preserves spheres crossing its edges and excludes objects behind the eye and fog" {
    const orbit = @import("camera.zig").Orbit{ .target = @splat(0), .extent = 600, .distance = 20, .yaw = 0, .pitch = 0 };
    const v = View.from(orbit.camera(1));
    try std.testing.expect(v.sees(.{ .center = @splat(0), .radius = 0 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 0, 0, 21 }, .radius = 0.5 }));
    try std.testing.expect(v.sees(.{ .center = .{ 0, 0, 21 }, .radius = 2 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 10, 0, 0 }, .radius = 0.1 }));
    try std.testing.expect(v.sees(.{ .center = .{ 10, 0, 0 }, .radius = 2 }));
    try std.testing.expect(!v.sees(.{ .center = .{ 0, 0, -350 }, .radius = 1 }));
}

test "eight spheres at a time are seen and measured exactly as one at a time" {
    var prng = std.Random.DefaultPrng.init(41);
    const r = prng.random();
    for ([_]f32{ 6, 40, 300 }, [_]f32{ 0.2, 0.9, -0.4 }) |distance, pitch| {
        const orbit = @import("camera.zig").Orbit{ .target = .{ 90, 4, 120 }, .extent = 600, .distance = distance, .yaw = pitch * 3, .pitch = pitch };
        const v = View.from(orbit.camera(1.6));
        var seen: usize = 0;
        for (0..4000) |_| {
            var block: Spheres = .{};
            for (0..lanes) |k| {
                // Around the target at every range, some past the fog.
                const reach = distance * 4 * r.float(f32) + 900 * r.float(f32) * r.float(f32) * r.float(f32);
                block.set(k, .{ .center = .{ 90 + reach * (r.float(f32) * 2 - 1), 30 * r.float(f32) - 5, 120 + reach * (r.float(f32) * 2 - 1) }, .radius = 9 * r.float(f32) });
            }
            const mask = v.sees8(block);
            const cover = v.coverage8(block);
            for (0..lanes) |k| {
                const one = v.sees(block.get(k));
                seen += @intFromBool(one);
                try std.testing.expectEqual(one, mask >> @intCast(k) & 1 != 0);
                try std.testing.expectEqual(@as(u32, @bitCast(v.coverage(block.get(k)))), @as(u32, @bitCast(cover[k])));
            }
        }
        // The draw covers both answers well.
        try std.testing.expect(seen > 2000 and seen < 30000);
    }
}

/// A close orbit can put the camera inside a tree. Fade only crowns and
/// trunks crossing the sightline to the subject. Retain the tree's shadow
/// so the light stays put as the camera turns.
pub const Foliage = struct {
    base: Vec,
    height: f32,
    radius: f32,
    stagger: f32 = 1,

    pub fn from(row: @import("../scenery.zig").Row) ?Foliage {
        return switch (row.kind) {
            .conifer, .broadleaf, .cycad, .giant => .sized(row),
            else => null,
        };
    }

    /// The same for any plant. Low plants borrow a tree's color and lean, but
    /// neither fade before the camera nor count as trees (`from`).
    pub fn sized(row: @import("../scenery.zig").Row) Foliage {
        return .{
            .base = .{ row.x, row.y, row.z },
            .height = row.height,
            .stagger = 0.9 + 0.2 / 255.0 * @as(f32, @floatFromInt(std.hash.int(@as(u32, @bitCast(row.yaw))) & 255)),
            .radius = @max(row.width, row.depth) * 0.5,
        };
    }

    /// Use the unrotated span so detail is independent of tree orientation.
    /// Spread changes over a band and keep the current mesh for small reversals.
    pub fn distant(self: Foliage, view: *const View, center: Vec, was_far: bool) bool {
        const limit: f32 = if (view.quality < 1) 0.16 else if (view.quality < 2) 0.11 else if (view.quality < 3) 0.075 else 0.05;
        return self.below(view, center, limit, was_far);
    }

    /// A generated tree swaps its full mesh for the lighter mid level below
    /// this share of the screen: about 25, 35, 50 and 70 m for a 10 m tree
    /// at a 50 degree field of view on Low, Medium, High and Ultra.
    pub fn middle(self: Foliage, view: *const View, center: Vec, was_far: bool) bool {
        const limit: f32 = if (view.quality < 1) 0.46 else if (view.quality < 2) 0.33 else if (view.quality < 3) 0.23 else 0.165;
        return self.below(view, center, limit, was_far);
    }

    // At the Low scene height the merged depth layers take over when
    // the entire tree spans roughly 70 pixels. Keep each switch stable.
    pub fn clustered(self: Foliage, view: *const View, center: Vec, was_far: bool) bool {
        return view.quality < 1 and self.below(view, center, 0.09, was_far);
    }

    pub fn flat(self: Foliage, view: *const View, center: Vec, was_far: bool) bool {
        return view.quality < 1 and self.below(view, center, 0.037, was_far);
    }

    fn below(self: Foliage, view: *const View, center: Vec, limit: f32, was_far: bool) bool {
        const size = view.coverage(.{ .center = center, .radius = @max(self.height * 0.5, self.radius) });
        const hysteresis: f32 = if (was_far) 1.08 else 0.92;
        return size < limit * self.stagger * hysteresis;
    }

    pub fn fade(self: Foliage, eye: Vec, target: Vec, distance: f32) f32 {
        return self.fadeTo(eye, target, distance, false);
    }

    // A followed animal may be across a whole exhibit. Let just the
    // obstructing trees yield, even beyond the normal walk camera range.
    pub fn fadeTo(self: Foliage, eye: Vec, target: Vec, distance: f32, tracking: bool) f32 {
        const limit: f32 = if (tracking) 76 else 36;
        // First-person cameras have no boom to clear. Only the leaves
        // touching the eye should yield, never an entire surrounding tree.
        if (distance <= 0) return 0;
        // Even on a long orbit the lens can back into the canopy at
        // the top of a hill. Clear the first few metres of that ray,
        // tapering off before a distant tree of interest.
        const near = @min(0.48, 11 / distance);
        const lens = if (distance > 18)
            @max(self.intersection(eye, target, 0.64, self.radius + 1.2, 0.46 * self.height + 1.2, near), self.intersection(eye, target, 0.36, 0.15 * self.radius + 1, 0.44 * self.height, near)) *
                smooth(18, 25, distance)
        else
            0;
        if (distance >= limit) return lens;
        const last: f32 = if (tracking) 0.985 else 0.84;
        const margin = std.math.clamp(0.15 * distance, 0.55, 1.9);
        const crown = self.intersection(eye, target, 0.64, self.radius + margin, 0.42 * self.height + margin, last);
        const trunk = self.intersection(eye, target, 0.36, 0.12 * self.radius + margin, 0.44 * self.height + 0.1, last);
        // In free orbit the tree itself can be the point of interest.
        // Do not erase the crown above the pivot and leave a lone shadow.
        const gap = std.math.hypot(target[0] - self.base[0], target[2] - self.base[2]);
        const foreground = if (tracking) 1 else smooth(0.25, 1.0, gap / @max(0.5, self.radius));
        return @max(lens, foreground * @max(crown, trunk) * (1 - smooth(limit - 12, limit, distance)));
    }

    // Transform the ellipsoid into a unit sphere. Only test the segment
    // before the subject, leaving the trees behind it in view.
    fn intersection(self: Foliage, eye: Vec, target: Vec, h: f32, w: f32, y: f32, last: f32) f32 {
        const center = geo.add(self.base, .{ 0, h * self.height, 0 });
        var origin = geo.sub(eye, center);
        var ray = geo.sub(target, eye);
        for (&origin, &ray, Vec{ w, y, w }) |*p, *d, k| {
            p.* /= k;
            d.* /= k;
        }
        const t = std.math.clamp(-geo.dot(ray, origin) / @max(1e-6, geo.dot(ray, ray)), 0, last);
        const delta = geo.add(origin, geo.mul(ray, t));
        return 1 - smooth(0.8, 1.15, @sqrt(geo.dot(delta, delta)));
    }

    fn smooth(lo: f32, hi: f32, value: f32) f32 {
        const k = std.math.clamp((value - lo) / (hi - lo), 0, 1);
        return k * k * (3 - 2 * k);
    }
};

test "a foreground tree yields at close range and returns for overviews and clear shots" {
    const t = std.testing;
    const oak: Foliage = .{ .base = @splat(0), .height = 8, .radius = 3 };
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 6, -9 }, .{ 0, 3, 0 }, 9.5));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 1, 0 }, .{ 0, 1, 0 }, 0));
    try t.expectEqual(@as(f32, 1), oak.fadeTo(.{ 0, 6, -9 }, .{ 0, 3, 0 }, 9.5, true));
    try t.expectEqual(@as(f32, 1), oak.fade(.{ 0, 6, -5 }, .{ 0, 3, 6 }, 11.4));
    try t.expectEqual(@as(f32, 1), oak.fade(.{ 0, 5, 0 }, .{ 0, 4, 5 }, 5.1));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 7, 6, -5 }, .{ 7, 3, 6 }, 11.4));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 6, -12 }, .{ 0, 3, -6 }, 6.7));
    try t.expectEqual(@as(f32, 1), oak.fade(.{ 0, 6, -2 }, .{ 0, 3, 43 }, 45));
    try t.expectEqual(@as(f32, 0), oak.fade(.{ 0, 24, -32 }, .{ 0, 3, 6 }, 43.4));
    try t.expectApproxEqAbs(@as(f32, 0.5), oak.fade(.{ 0, 6, -20 }, .{ 0, 4, 10 }, 30), 1e-5);
}

/// The coarse stream references the original skin, normals and UVs. A
/// cluster occupies at most one 48th of the longest rest-pose dimension
/// on each axis. Keep different joints and separate UV patches apart.
/// The caller owns the upload arena and frees all scratch in one go.
pub fn reducedIndices(arena: std.mem.Allocator, mesh: *const data.Model) ![]const u32 {
    const span = geo.sub(mesh.max, mesh.min);
    const width = @max(span[0], span[1], span[2]);
    if (width < 1e-5) return mesh.indices;
    const scale = 48 / width;
    const map = try arena.alloc(u32, mesh.vertices.len);
    var clusters: std.AutoHashMapUnmanaged([6]i32, u32) = .empty;
    try clusters.ensureTotalCapacity(arena, @intCast(mesh.vertices.len));
    for (mesh.vertices, 0..) |v, i| {
        var key: [6]i32 = undefined;
        for (0..3) |j| key[j] = @intFromFloat((v.position[j] - mesh.min[j]) * scale);
        for (0..2) |j| key[j + 3] = @intFromFloat(@floor(v.uv[j] * 12));
        var joint: usize = 0;
        for (1..4) |j| if (v.weights[j] > v.weights[joint]) {
            joint = j;
        };
        key[5] = v.joints[joint];
        const cluster = clusters.getOrPutAssumeCapacity(key);
        if (!cluster.found_existing) cluster.value_ptr.* = @intCast(i);
        map[i] = cluster.value_ptr.*;
    }
    try alignSeams(arena, mesh.vertices, map);
    return collapsed(arena, mesh, map);
}

fn alignSeams(arena: std.mem.Allocator, vertices: []const data.Vertex, map: []u32) !void {
    // A vertex duplicated for two UV islands can otherwise collapse to
    // different positions on either side of the seam. Keep a circular
    // list of all vertices sharing an exact position, including junctions.
    const next = try arena.alloc(u32, map.len);
    var at: std.AutoHashMapUnmanaged([3]u32, u32) = .empty;
    try at.ensureTotalCapacity(arena, @intCast(map.len));
    for (vertices, 0..) |v, i| {
        // Normalize signed zero before hashing float coordinates as bits.
        const pos = at.getOrPutAssumeCapacity(@bitCast(geo.add(v.position, @splat(0))));
        if (!pos.found_existing) {
            pos.value_ptr.* = @intCast(i);
            next[i] = @intCast(i);
        } else {
            const first = pos.value_ptr.*;
            next[i] = next[first];
            next[first] = @intCast(i);
        }
    }
    // Reduce both sides together only when their respective clusters
    // match. Each side keeps its own original UVs, normals and skin.
    const preferred = try arena.dupe(u32, map);
    var seams: std.AutoHashMapUnmanaged([2]u32, [2]u32) = .empty;
    try seams.ensureTotalCapacity(arena, @intCast(map.len - at.count()));
    for (next, 0..) |j, i| {
        if (i == j) continue;
        if (next[j] != i) {
            map[i] = @intCast(i); // Three or more charts meet here.
            continue;
        }
        if (i > j or map[i] == map[j]) continue;
        const l = if (map[i] < map[j]) i else j;
        const r = if (map[i] < map[j]) j else i;
        const pair = seams.getOrPutAssumeCapacity(.{ map[l], map[r] });
        if (!pair.found_existing) pair.value_ptr.* = .{ @intCast(l), @intCast(r) };
        preferred[map[l]] = pair.value_ptr.*[0];
        preferred[map[r]] = pair.value_ptr.*[1];
        map[l] = pair.value_ptr.*[0];
        map[r] = pair.value_ptr.*[1];
    }
    // Allow interior vertices to converge on the preserved edge.
    for (next, 0..) |j, i| if (i == j) {
        map[i] = preferred[map[i]];
    };
}

fn collapsed(arena: std.mem.Allocator, mesh: *const data.Model, map: []const u32) ![]const u32 {
    const indices = try arena.alloc(u32, mesh.indices.len);
    // Clustering can also fold two faces onto the same three vertices.
    // Both passes draw two-sided and accept equal depth, so keep the
    // last copy, including its winding. Never merge across a UV split.
    var seen: std.AutoHashMapUnmanaged([3]u32, void) = .empty;
    try seen.ensureTotalCapacity(arena, @intCast(mesh.indices.len / 3));
    var cursor = indices.len;
    var source = indices.len;
    while (source >= 3) {
        source -= 3;
        const tri = mesh.indices[source..][0..3];
        const a = map[tri[0]];
        const b = map[tri[1]];
        const c = map[tri[2]];
        if (a == b or a == c or b == c) continue;
        const lo = @min(a, b, c);
        const hi = @max(a, b, c);
        const mid = a ^ b ^ c ^ lo ^ hi;
        if (seen.getOrPutAssumeCapacity(.{ lo, mid, hi }).found_existing) continue;
        cursor -= 3;
        indices[cursor..][0..3].* = .{ a, b, c };
    }
    return indices[cursor..];
}

test "distant skin drops collapsed triangles while retaining joint and UV boundaries" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const vertex = data.Vertex{ .position = @splat(0), .normal = .{ 0, 1, 0 } };
    var verts: [5]data.Vertex = @splat(vertex);
    verts[1].position[0] = 0.001;
    verts[2].position[0] = 1;
    verts[3].joints[0] = 1;
    verts[4].uv[0] = 0.5;
    const mesh = data.Model{ .vertices = &verts, .indices = &.{ 0, 1, 2, 3, 2, 0, 2, 3, 1, 1, 2, 3, 0, 2, 4 }, .min = @splat(0), .max = @splat(1), .surfaces = &.{} };
    try t.expectEqualSlices(u32, &.{ 0, 2, 3, 0, 2, 4 }, try reducedIndices(arena.allocator(), &mesh));
}

test "distant skin keeps both sides of a texture seam at the same position" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    // The first two vertices lie inside different islands. The next two
    // pairs share an edge with reversed index order. The final pair
    // touches a third UV patch, so its two sides have to stay separate.
    const base = data.Vertex{ .position = @splat(0), .normal = .{ 0, 1, 0 } };
    var verts: [8]data.Vertex = @splat(base);
    for (&verts, [_]f32{ 0, 1, 2, 2, 3, 3, 4, 4 }) |*v, x| v.position[0] = x * 0.001;
    verts[3].position[1] = -0.0;
    var map = [_]u32{ 0, 1, 0, 1, 1, 0, 0, 7 };
    try alignSeams(arena.allocator(), &verts, &map);
    try std.testing.expectEqualSlices(u32, &.{ 2, 3, 3, 2, 6, 7 }, map[2..]);
}

test "distant skin uses projected size and leaves close animals fully detailed" {
    const orbit = @import("camera.zig").Orbit{ .target = @splat(0), .extent = 600, .distance = 80, .yaw = 0, .pitch = 0 };
    var view = View.from(orbit.camera(1));
    view.quality = 1;
    const size = view.coverage(.{ .center = @splat(0), .radius = 3 });
    try std.testing.expect(view.distant(size, false, 30));
    try std.testing.expect(!view.distant(0.105, false, 30));
    try std.testing.expect(view.distant(0.105, true, 30));
    try std.testing.expect(!view.distant(0.12, true, 30));
    view.quality = 0;
    try std.testing.expect(!view.distant(0.2, true, 30));
    view.quality = 2;
    try std.testing.expect(!view.distant(size, false, 30));
    view.quality = 3;
    try std.testing.expect(!view.distant(0.001, true, 30));
    try std.testing.expect(!view.distant(0.001, true, 174));
    try std.testing.expect(view.distant(0.086, false, 1104));
    try std.testing.expect(!view.distant(0.105, false, 1104));
    try std.testing.expect(view.distant(0.105, true, 1104));
    view.quality = 2;
    try std.testing.expect(view.distant(0.105, false, 1104));
    try std.testing.expect(!view.distant(0.105, false, 384));
    for (0..4) |quality| {
        view.quality = @floatFromInt(quality);
        try std.testing.expect(!view.distant(0.16, true, 4000));
    }
}

test "baked dinosaur detail keeps both transitions stable and custom packs on their original path" {
    const t = std.testing;
    var view = View.from((@import("camera.zig").Orbit{ .target = @splat(0), .extent = 600, .distance = 80, .yaw = 0, .pitch = 0 }).camera(1));
    view.quality = 2;
    try t.expectEqual(0, view.skinLevel(0.19, 0, 1104, true));
    try t.expectEqual(1, view.skinLevel(0.17, 0, 1104, true));
    try t.expectEqual(1, view.skinLevel(0.19, 1, 1104, true));
    try t.expectEqual(1, view.skinLevel(0.125, 1, 1104, true));
    try t.expectEqual(2, view.skinLevel(0.115, 1, 1104, true));
    try t.expectEqual(2, view.skinLevel(0.125, 2, 1104, true));
    try t.expectEqual(1, view.skinLevel(0.14, 2, 1104, true));
    try t.expectEqual(0, view.skinLevel(0.14, 0, 1104, false));
    try t.expectEqual(1, view.skinLevel(0.125, 1, 1104, false));
    view.quality = 3;
    try t.expectEqual(1, view.skinLevel(0.08, 0, 174, true));
    try t.expectEqual(0, view.skinLevel(0.08, 0, 174, false));
    for (0..4) |quality| {
        view.quality = @floatFromInt(quality);
        try t.expectEqual(0, view.skinLevel(0.20, 2, 4000, true));
    }
}

test "distant foliage holds its detail through small camera reversals" {
    const orbit = @import("camera.zig").Orbit{ .target = @splat(0), .extent = 600, .distance = 80, .yaw = 0, .pitch = 0 };
    const view = View.from(orbit.camera(1));
    const tree: Foliage = .{ .base = @splat(0), .height = 8, .radius = 3 };
    try std.testing.expect(!tree.distant(&view, @splat(0), false));
    try std.testing.expect(tree.distant(&view, @splat(0), true));
    try std.testing.expect(tree.distant(&view, .{ 0, 0, -30 }, false));
    try std.testing.expect(!tree.distant(&view, .{ 0, 0, 30 }, true));
}

test "Low crowns merge and flatten at separate stable projected sizes" {
    var view = View{ .planes = undefined, .eye = @splat(0), .focal = 1, .forward = .{ 0, 0, 1 }, .quality = 0, .fog_end = 500 };
    const tree: Foliage = .{ .base = @splat(0), .height = 8, .radius = 3 };
    try std.testing.expect(!tree.clustered(&view, .{ 0, 0, 36 }, true));
    try std.testing.expect(!tree.clustered(&view, .{ 0, 0, 44 }, false));
    try std.testing.expect(tree.clustered(&view, .{ 0, 0, 44 }, true));
    try std.testing.expect(tree.clustered(&view, .{ 0, 0, 60 }, false));
    try std.testing.expect(!tree.flat(&view, .{ 0, 0, 60 }, true));
    try std.testing.expect(!tree.flat(&view, .{ 0, 0, 108 }, false));
    try std.testing.expect(tree.flat(&view, .{ 0, 0, 108 }, true));
    try std.testing.expect(tree.flat(&view, .{ 0, 0, 145 }, false));
    view.quality = 1;
    try std.testing.expect(!tree.clustered(&view, .{ 0, 0, 145 }, true));
    try std.testing.expect(!tree.flat(&view, .{ 0, 0, 145 }, true));
}
