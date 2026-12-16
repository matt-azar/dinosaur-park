//! Meter-space primitives shared by the park and the moving residents.
//! Right handed. +Y is up, positive yaw turns +Z toward +X.
const std = @import("std");
const Vertex = @import("types.zig").Vertex;
pub const Vec = [3]f32;
const pi: f32 = std.math.pi;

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

pub const Mesh = struct {
    vertices: std.ArrayList(Vertex) = .empty,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Mesh {
        return .{ .allocator = allocator };
    }
    pub fn deinit(self: *Mesh) void {
        self.vertices.deinit(self.allocator);
    }
    pub fn clear(self: *Mesh) void {
        self.vertices.clearRetainingCapacity();
    }
    pub fn reserve(self: *Mesh, triangles: usize) !void {
        try self.vertices.ensureTotalCapacityPrecise(self.allocator, triangles * 3);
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
        const angle = 2 * pi / @as(f32, @floatFromInt(sides));
        for (1..sides + 1) |i| {
            const theta = angle * @as(f32, @floatFromInt(i));
            const radial = if (i == sides) u else add(mul(u, @cos(theta)), mul(w, @sin(theta)));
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
        const angle = 2 * pi / @as(f32, @floatFromInt(sides));
        const lat = pi / @as(f32, @floatFromInt(rings));
        var sx = local(.{ 0, 0, 0 }, yaw, .{ h[0], 0, 0 });
        for (1..sides + 1) |i| {
            const theta = if (i == sides) 0 else angle * @as(f32, @floatFromInt(i));
            const tx = local(.{ 0, 0, 0 }, yaw, .{ h[0] * @cos(theta), 0, h[2] * @sin(theta) });
            var a = add(center, .{ 0, -h[1], 0 });
            var b = a;
            for (1..rings + 1) |r| {
                const phi = lat * @as(f32, @floatFromInt(r)) - pi / 2;
                const y = add(center, .{ 0, h[1] * @sin(phi), 0 });
                const radius = if (r == rings) 0 else @cos(phi);
                const c = add(y, mul(sx, radius));
                const d = add(y, mul(tx, radius));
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

test "camera and model move continuously through fractional ticks and snap together on transport" {
    const t = std.testing;
    const a = [3]f64{ 10, 2, 12 };
    const b = [3]f64{ 12, 1, 13 };
    try t.expectEqual(Vec{ 10, 2, 12 }, between(a, b, 0));
    try t.expectEqual(Vec{ 10.5, 1.75, 12.25 }, between(a, b, 0.25));
    try t.expectEqual(between(a, b, 1), between(b, a, 0));
    try t.expectEqual(Vec{ 100, 2, 33 }, between(a, .{ 100, 2, 33 }, 0.05));
}
