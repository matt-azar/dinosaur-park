//! Map marks are clipped to the map itself, even at high zoom. The park
//! shader reads coverage from these HUD vertices before premultiplication.
const std = @import("std");
const Canvas = @import("hud.zig").Canvas;
const Orbit = @import("../../presentation/rendering/camera.zig").Orbit;
pub const Point = @Vector(2, f32);
const ink = 0x2b231d;
pub const white = 0xfff9e9;

pub fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
pub fn both(n: f32) Point {
    return @splat(n);
}

fn unitCircle(comptime count: usize) [count]Point {
    var points: [count]Point = undefined;
    for (&points, 0..) |*pt, i| {
        const angle = std.math.tau * f(i) / f(count);
        pt.* = .{ @cos(angle), @sin(angle) };
    }
    return points;
}

const small_circle = unitCircle(12);
const medium_circle = unitCircle(20);
const large_circle = unitCircle(40);

fn circleDirections(radius: f32) []const Point {
    return if (radius < 8) &small_circle else if (radius < 32) &medium_circle else &large_circle;
}

pub const Sheet = struct {
    c: Canvas,
    lo: Point,
    hi: Point,
    base: Point,
    width: f32,
    px: f32,
    unit: f32,

    pub fn init(c: Canvas, x: f32, y: f32, side: f32, extent: f32) Sheet {
        return viewport(c, x, y, side, extent, c.ui.map.origin, c.ui.map.span);
    }

    pub fn viewport(c: Canvas, x: f32, y: f32, side: f32, extent: f32, origin: Point, span: f32) Sheet {
        const scale = side / span;
        const lo = Point{ x, y };
        return .{
            .c = c,
            .lo = lo,
            .hi = lo + both(side),
            .width = side,
            .base = lo + (both(1) - origin) * both(scale),
            .px = scale / f(c.ui.map.cells),
            .unit = scale / extent,
        };
    }

    pub fn at(self: Sheet, x: f32, z: f32) Point {
        return self.base - Point{ x, z } * both(self.unit);
    }

    fn visible(self: Sheet, p: Point, r: f32) bool {
        return @reduce(.And, p + both(r) > self.lo) and @reduce(.And, p - both(r) < self.hi);
    }

    fn fill(self: Sheet, p: []const Point, rgb: u32, alpha: f32) !void {
        if (p.len < 3) return;
        const mesh = self.c.mesh;
        const begin = mesh.vertices.items.len;
        for (2..p.len) |i| try self.c.tri(p[0], p[i - 1], p[i], rgb);
        for (mesh.vertices.items[begin..]) |*v| v.normal = .{ alpha, 0, -1 };
    }

    fn polygon(self: Sheet, points: []const Point, rgb: u32, alpha: f32) !void {
        var outer: [2][48]Point = undefined;
        var p = points;
        // A convex polygon gains at most one vertex at each cut.
        std.debug.assert(points.len <= 40);
        inline for (0..4) |i| {
            const axis = i % 2;
            const upper = i >= 2;
            const cut = (if (upper) self.hi else self.lo)[axis];
            var len: usize = 0;
            var start = p[p.len - 1];
            var inside = if (upper) start[axis] <= cut else start[axis] >= cut;
            const out = &outer[i % 2];
            for (p) |end| {
                const stays = if (upper) end[axis] <= cut else end[axis] >= cut;
                if (inside != stays) {
                    const t = (cut - start[axis]) / (end[axis] - start[axis]);
                    out[len] = start + (end - start) * both(t);
                    out[len][axis] = cut;
                    len += 1;
                }
                if (stays) {
                    out[len] = end;
                    len += 1;
                }
                inside = stays;
                start = end;
            }
            if (len < 3) return;
            p = out[0..len];
        }
        try self.fill(p, rgb, alpha);
    }

    pub fn square(self: Sheet, corner: Point, side: f32, rgb: u32, alpha: f32) !void {
        const a = @max(self.lo, corner);
        const b = @min(self.hi, corner + both(side));
        if (@reduce(.Or, a >= b)) return;
        try self.fill(&.{ a, .{ b[0], a[1] }, b, .{ a[0], b[1] } }, rgb, alpha);
    }

    fn stroke(self: Sheet, a: Point, b: Point, weight: f32, rgb: u32, alpha: f32) !void {
        const d = b - a;
        const length = @sqrt(@reduce(.Add, d * d));
        if (length < 0.001) return;
        const side = Point{ -d[1], d[0] } * both(0.5 * weight / length);
        try self.polygon(&.{ a - side, b - side, b + side, a + side }, rgb, alpha);
    }

    pub fn circle(self: Sheet, center: Point, r: f32, fill_alpha: f32, width: f32, rgb: u32, stroke_alpha: f32) !void {
        if (!self.visible(center, r + width)) return;
        const directions = circleDirections(r);
        var buffer: [large_circle.len]Point = undefined;
        const points = buffer[0..directions.len];
        for (points, directions) |*pt, direction| pt.* = center + direction * both(r);
        if (fill_alpha > 0) try self.polygon(points, rgb, fill_alpha);
        if (width > 0) for (points, 0..) |pt, i| try self.stroke(pt, points[(i + 1) % points.len], width, rgb, stroke_alpha);
    }

    pub fn insetPoint(self: Sheet, at_pt: Point, r: f32) Point {
        return @max(self.lo + both(r), @min(self.hi - both(r), at_pt));
    }

    // Mission pennants and collar areas use the last known location.
    // Only the precise marker is pinned to the edge of a zoomed map.
    pub fn flag(self: Sheet, target: Point, rgb: u32) !void {
        const p = @max(self.lo + Point{ 4, 19 }, @min(self.hi - Point{ 15, 3 }, target));
        const a: f32 = if (self.visible(target, 0)) 1 else 0.6;
        try self.stroke(p + Point{ 0, 2 }, p - Point{ 0, 17 }, 4, ink, a * 0.8);
        try self.polygon(&.{ p - Point{ 0, 18 }, p + Point{ 14, -12.5 }, p - Point{ 0, 7 } }, ink, a * 0.8);
        try self.stroke(p, p - Point{ 0, 16 }, 2, white, a);
        try self.polygon(&.{ p + Point{ 1, -16.5 }, p + Point{ 12, -12.5 }, p + Point{ 1, -8.5 } }, rgb, a);
        try self.circle(p, 2.5, a, 0, white, 0);
    }

    pub fn goal(self: Sheet, target: Point, radius: f32, rgb: u32) !void {
        if (radius > 0) {
            try self.circle(target, radius, 0.14, 0, rgb, 0);
            try self.circle(target, radius, 0, 3, ink, 0.75);
            try self.circle(target, radius, 0, 1.5, rgb, 1);
        } else {
            const p = self.insetPoint(target, 8);
            try self.circle(p, 6, 0, 3.5, ink, 0.75);
            try self.circle(p, 6, 0, 2, rgb, 1);
        }
    }

    pub fn camera(self: Sheet, orbit: Orbit) !void {
        const at_eye = self.at(orbit.target[0], orbit.target[2]);
        if (!self.visible(at_eye, 0)) {
            // Keep a bearing when zooming into a distant part of the map.
            const p = self.insetPoint(at_eye, 10);
            const delta = at_eye - p;
            const out = delta / both(@sqrt(@reduce(.Add, delta * delta)));
            const side = Point{ -out[1], out[0] };
            for ([_]f32{ 9, 6 }, [_]u32{ ink, white }) |r, rgb| {
                const wing = side * both(0.7 * r);
                const back = p - out * both(0.5 * r);
                try self.polygon(&.{ p + out * both(r), back + wing, back - wing }, rgb, 1);
            }
            return;
        }
        const direction = Point{ @sin(orbit.yaw), @cos(orbit.yaw) };
        const perp = Point{ -direction[1], direction[0] };
        const reach = std.math.clamp(orbit.distance * self.unit * 0.9, 12, self.width * 0.5);
        const center = at_eye + direction * both(reach);
        const side = perp * both(reach * 0.6);
        const a = center - side;
        const b = center + side;
        try self.polygon(&.{ at_eye, a, b }, white, 0.28);
        try self.stroke(a, b, 1, white, 0.45);
        for ([_]f32{ 4.5, 2 }, [_]u32{ ink, white }) |width, rgb| {
            try self.stroke(a, at_eye, width, rgb, 0.95);
            try self.stroke(at_eye, b, width, rgb, 0.95);
        }
        try self.circle(at_eye, 4, 0.9, 0, ink, 0);
        try self.circle(at_eye, 2.75, 1, 0, white, 0);
    }
};

test "map circles keep their segment thresholds and winding" {
    for ([_]f32{ 7.99, 8, 31.99, 32 }, [_]usize{ 12, 20, 20, 40 }) |radius, count| {
        const directions = circleDirections(radius);
        try std.testing.expectEqual(count, directions.len);
        for (directions, 0..) |dir, i| {
            const angle = std.math.tau * f(i) / f(count);
            try std.testing.expectApproxEqAbs(@cos(angle), dir[0], 0.000001);
            try std.testing.expectApproxEqAbs(@sin(angle), dir[1], 0.000001);
        }
    }
}

test "map clips search areas without revealing an offscreen collar position" {
    const t = std.testing;
    var ui = @import("hud.zig").Ui{};
    ui.map.cells = 192;
    var mesh = @import("../../presentation/rendering/mesh.zig").Mesh.init(t.allocator);
    defer mesh.deinit();
    const c = Canvas{ .width = 800, .height = 600, .ui = &ui, .mesh = &mesh };
    const sheet = Sheet.viewport(c, 350, 350, 200, 384, .{ 0.5, 0.5 }, 0.1);
    const target = sheet.at(320, 340);
    try sheet.goal(target, 24, white);
    try t.expectEqual(0, mesh.vertices.items.len);
    try sheet.goal(target, 0, white);
    try t.expect(mesh.vertices.items.len > 0);
    try sheet.flag(target, white);
    try sheet.goal(.{ 350, 350 }, 60, white);
    for (mesh.vertices.items) |v| {
        const x = (1 + v.pos[0]) * c.width / 2;
        const y = (1 - v.pos[1]) * c.height / 2;
        try t.expect(x >= 349.99 and y >= 349.99 and x <= 550.01 and y <= 550.01);
    }
}
