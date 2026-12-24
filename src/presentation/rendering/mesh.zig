//! Meter-space primitives shared by the park and the moving residents.
//! Right handed. +Y is up, positive yaw turns +Z toward +X.
const std = @import("std");
const Vertex = @import("types.zig").Vertex;
const marks = @import("marks.zig");
pub const Vec = [3]f32;
const pi: f32 = std.math.pi;

const Direction = struct { cos: f32, sin: f32 };
const Arc = enum {
    longitude,
    latitude,

    fn sample(comptime arc: Arc, count: usize, i: usize) Direction {
        // Close the seam exactly and keep the north pole at zero radius.
        if (arc == .longitude and i == count) return .{ .cos = 1, .sin = 0 };
        const span = if (arc == .longitude) 2 * pi else pi;
        const step = span / @as(f32, @floatFromInt(count));
        const angle = step * @as(f32, @floatFromInt(i)) - (if (arc == .latitude) pi / 2 else 0);
        return .{ .cos = if (arc == .latitude and i == count) 0 else @cos(angle), .sin = @sin(angle) };
    }

    // Cache the subdivisions used by the park and residents. Other counts
    // still work without generating a separate mesh builder for each one.
    fn table(comptime arc: Arc, count: usize) ?[]const Direction {
        const sizes = switch (arc) {
            .longitude => &[_]usize{ 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 16, 24 },
            .latitude => &[_]usize{ 2, 3, 4, 5, 6, 9 },
        };
        inline for (sizes) |n| if (count == n) {
            const directions = comptime blk: {
                var result: [n]Direction = undefined;
                for (&result, 1..) |*d, i| d.* = arc.sample(n, i);
                break :blk result;
            };
            return &directions;
        };
        return null;
    }
};

/// Draw and track a resident at the same fractional tick. A teleport, such
/// as leaving a bus or changing pens, has no intermediate path to render.
pub fn between(prev: [3]f64, now: [3]f64, alpha: f64) Vec {
    const t: f64 = if (@abs(now[0] - prev[0]) + @abs(now[2] - prev[2]) > 6) 1 else alpha;
    var pos: Vec = undefined;
    for (&pos, prev, now) |*v, a, b| v.* = @floatCast(if (t == 1) b else a + (b - a) * t);
    return pos;
}

pub fn add(a: Vec, b: Vec) Vec {
    return .{ a[0] + b[0], a[1] + b[1], a[2] + b[2] };
}
pub fn sub(a: Vec, b: Vec) Vec {
    return .{ a[0] - b[0], a[1] - b[1], a[2] - b[2] };
}
pub fn mul(a: Vec, s: f32) Vec {
    return .{ a[0] * s, a[1] * s, a[2] * s };
}
pub fn cross(a: Vec, b: Vec) Vec {
    return .{ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
}
pub fn dot(a: Vec, b: Vec) f32 {
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
}
pub fn unit(a: Vec) Vec {
    const len2 = dot(a, a);
    return if (len2 > 1e-20) mul(a, 1.0 / @sqrt(len2)) else .{ 0, 0, 0 };
}
pub fn local(origin: Vec, yaw: f32, offset: Vec) Vec {
    const c = @cos(yaw);
    const s = @sin(yaw);
    return add(origin, .{ offset[0] * c + offset[2] * s, offset[1], offset[2] * c - offset[0] * s });
}
pub fn color(rgb: u32) [4]f32 {
    var rgba: [4]f32 = undefined;
    inline for (0..3) |i| rgba[i] = @as(f32, @floatFromInt((rgb >> (16 - i * 8)) & 255)) / 255;
    rgba[3] = 1;
    return rgba;
}
pub fn tint(rgb: u32, factor: f32) u32 {
    var ret: u32 = 0;
    inline for (0..3) |i| {
        const ch: f32 = @floatFromInt((rgb >> (8 * i)) & 255);
        ret |= @as(u32, @intFromFloat(@min(255, @max(0, ch * factor + 0.5)))) << (8 * i);
    }
    return ret;
}

/// Small soft particles are expanded once the camera and opaque depth are final.
pub const Puff = struct {
    at: Vec,
    size: f32,
    phase: f32,
    drift: [2]f32,
};

pub const Mesh = struct {
    // Optional outdoor details on the dynamic mesh. Keep gameplay markers.
    effects: bool = true,
    terrain_cache: ?*@import("../terrain.zig").Cache = null,
    /// The island's dry and lush ground, for the terrain and meadow.
    climate: @import("../../world/generation/climate.zig").Climate = .{},
    /// Bridge posts, piles and piers are placed as models (`terrain.bridgeParts`):
    /// the terrain leaves them out.
    bridge_models: bool = false,
    vertices: std.ArrayList(Vertex) = .empty,
    dust: std.ArrayList(Puff) = .empty,
    /// Tool outlines, drawn by `marks.draw` once the camera is final.
    marks: std.ArrayList(marks.Mark) = .empty,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Mesh {
        return .{ .allocator = allocator };
    }
    pub fn deinit(self: *Mesh) void {
        self.vertices.deinit(self.allocator);
        self.dust.deinit(self.allocator);
        self.marks.deinit(self.allocator);
    }
    pub fn clear(self: *Mesh) void {
        self.vertices.clearRetainingCapacity();
        self.dust.clearRetainingCapacity();
        self.marks.clearRetainingCapacity();
    }
    pub fn reserve(self: *Mesh, triangles: usize) !void {
        try self.vertices.ensureTotalCapacityPrecise(self.allocator, triangles * 3);
    }

    /// Queue one straight piece of a tool's outline.
    pub fn mark(self: *Mesh, a: Vec, b: Vec, radius: f32, rgb: u32) !void {
        try self.marks.append(self.allocator, .{ .a = a, .b = b, .radius = radius, .rgb = rgb });
    }

    pub fn tri(self: *Mesh, a: Vec, b: Vec, c: Vec, rgb: u32) !void {
        const n = unit(cross(sub(b, a), sub(c, a)));
        const rgba = color(rgb);
        const verts = try self.vertices.addManyAsArray(self.allocator, 3);
        for (verts, [3]Vec{ a, b, c }) |*v, pt| v.* = .{ .pos = pt, .normal = n, .color = rgba };
    }
    pub fn quad(self: *Mesh, a: Vec, b: Vec, c: Vec, d: Vec, rgb: u32) !void {
        try self.tri(a, b, c, rgb);
        try self.tri(a, c, d, rgb);
    }
    pub fn box(self: *Mesh, center: Vec, size: Vec, yaw: f32, rgb: u32) !void {
        const h = mul(size, 0.5);
        const lift: Vec = .{ 0, size[1], 0 };
        var lower: [4]Vec = undefined;
        var upper: [4]Vec = undefined;
        for (0..4) |i| {
            lower[i] = local(center, yaw, .{ if (i == 0 or i == 3) -h[0] else h[0], -h[1], if (i < 2) -h[2] else h[2] });
            upper[i] = add(lower[i], lift);
        }
        try self.quad(upper[0], upper[3], upper[2], upper[1], rgb);
        try self.quad(lower[0], lower[1], lower[2], lower[3], rgb);
        for (0..4) |i| {
            const j = (i + 1) % 4;
            try self.quad(lower[i], upper[i], upper[j], lower[j], rgb);
        }
    }

    /// A cylinder, tapered branch, or cone. Build a perpendicular frame even
    /// when the endpoints are directly above each other.
    pub fn tube(self: *Mesh, a: Vec, b: Vec, ra: f32, rb: f32, sides: usize, rgb: u32) !void {
        if (sides < 3 or (ra <= 0 and rb <= 0)) return;
        const axis = unit(sub(b, a));
        if (dot(axis, axis) < 0.5) return;
        const u = unit(cross(axis, if (@abs(axis[2]) < 0.9) .{ 0, 0, 1 } else .{ 1, 0, 0 }));
        const w = cross(u, axis);
        var lower = add(a, mul(u, ra));
        var upper = add(b, mul(u, rb));
        const ring = Arc.longitude.table(sides);
        for (1..sides + 1) |i| {
            const dir = if (ring) |dirs| dirs[i - 1] else Arc.longitude.sample(sides, i);
            const radial = if (i == sides) u else add(mul(u, dir.cos), mul(w, dir.sin));
            const next_l = add(a, mul(radial, ra));
            const next_u = add(b, mul(radial, rb));
            if (ra > 0) {
                try self.tri(a, lower, next_l, rgb);
                try self.tri(lower, next_u, next_l, rgb);
            }
            if (rb > 0) {
                try self.tri(b, next_u, upper, rgb);
                try self.tri(lower, upper, next_u, rgb);
            }
            lower = next_l;
            upper = next_u;
        }
    }

    pub fn ellipsoid(self: *Mesh, center: Vec, size: Vec, yaw: f32, sides: usize, rings: usize, rgb: u32) !void {
        if (sides < 3 or rings < 2) return;
        const h = mul(size, 0.5);
        const ring = Arc.longitude.table(sides);
        const arc = Arc.latitude.table(rings);
        var sx = local(.{ 0, 0, 0 }, yaw, .{ h[0], 0, 0 });
        for (1..sides + 1) |i| {
            const dir = if (ring) |dirs| dirs[i - 1] else Arc.longitude.sample(sides, i);
            const tx = local(.{ 0, 0, 0 }, yaw, .{ h[0] * dir.cos, 0, h[2] * dir.sin });
            var a = add(center, .{ 0, -h[1], 0 });
            var b = a;
            for (1..rings + 1) |r| {
                const lat = if (arc) |dirs| dirs[r - 1] else Arc.latitude.sample(rings, r);
                const y = add(center, .{ 0, h[1] * lat.sin, 0 });
                const c = add(y, mul(sx, lat.cos));
                const d = add(y, mul(tx, lat.cos));
                if (r < rings) try self.tri(a, c, d, rgb);
                if (r > 1) try self.tri(a, d, b, rgb);
                a = c;
                b = d;
            }
            sx = tx;
        }
    }
};

test "closed solids have unit outward normals, no zero-area poles, and rotate around +Y" {
    const t = std.testing;
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const at: Vec = .{ 2, 3, -4 };
    try mesh.box(at, .{ 1, 3, 2 }, 0.72, 0xaaff55);
    try mesh.ellipsoid(at, .{ 1, 3, 2 }, -1.0, 6, 4, 0xffffff);
    try mesh.tube(add(at, .{ 0, -1, 0 }), add(at, .{ 0, 1, 0 }), 1, 0.5, 6, 0x668858);
    try t.expectEqual(3 * (12 + 36 + 24), mesh.vertices.items.len);
    for (mesh.vertices.items) |v| {
        try t.expectApproxEqAbs(@as(f32, 1), dot(v.normal, v.normal), 1e-4);
        try t.expect(dot(v.normal, sub(v.pos, at)) > 0);
    }
    try t.expectApproxEqAbs(@as(f32, 3), local(at, pi / 2, .{ 0, 0, 1 })[0], 1e-5);
    try t.expectEqual(@as(u32, 0xff8000), tint(0xf04000, 2));
}

test "cached directions close the seam and arbitrary subdivisions still build" {
    const t = std.testing;
    const ring = Arc.longitude.table(24).?;
    try t.expectEqual(Direction{ .cos = 1, .sin = 0 }, ring[23]);
    try t.expectApproxEqAbs(@as(f32, 1), ring[5].sin, 1e-6);
    try t.expectEqual(0, Arc.latitude.table(9).?[8].cos);
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    const at: Vec = .{ 0, 0, 0 };
    try mesh.ellipsoid(at, .{ 1, 1, 1 }, 0, 11, 7, 0xffffff);
    try mesh.tube(at, .{ 0, 1, 0 }, 1, 0, 11, 0xffffff);
    try t.expectEqual(3 * (11 * 12 + 11 * 2), mesh.vertices.items.len);
}

test "camera and model move continuously through fractional ticks and snap together on transport" {
    const t = std.testing;
    const a = [3]f64{ 10, 2, 12 };
    const b = [3]f64{ 12, 1, 13 };
    try t.expectEqual(Vec{ 10, 2, 12 }, between(a, b, 0));
    try t.expectEqual(Vec{ 10.5, 1.75, 12.25 }, between(a, b, 0.25));
    try t.expectEqual(between(a, b, 1), between(b, a, 0));
    try t.expectEqual(Vec{ 100, 2, 33 }, between(a, .{ 100, 2, 33 }, 0.05));
}
