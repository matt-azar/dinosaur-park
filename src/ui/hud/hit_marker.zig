//! Shared HitMarker timing. UI time keeps the confirmation legible at
//! high park speed without affecting the simulation or its saved state.
const std = @import("std");
const Canvas = @import("hud.zig").Canvas;
const clay = @import("../clay.zig");
const pi: f32 = std.math.pi;
const ordinary = 0.35;
const heavy = 0.7;

/// Every first-person sight and every confirmed hit shares the same
/// point, including odd-sized displays and non-integer UI scales.
pub fn center(c: Canvas) clay.Rect {
    return clay.anchor(.{ .w = c.width, .h = c.height }, 0, 0, .center, .center);
}

pub const Mark = struct {
    left: f32 = 0,
    kill: bool = false,
    head: bool = false,

    pub fn step(m: *Mark, dt: f32) void {
        m.left = @max(m.left - dt, 0);
    }
    pub fn hit(m: *Mark, kill: bool, head: bool, held: bool) void {
        if (held and !kill) {
            // Sustained fire can extend the ordinary mark. Protect the
            // heavier one for a quarter second before replacing it.
            if (m.kill and m.left >= heavy - 0.25) return;
            m.left = @max(m.left, ordinary);
        } else m.left = if (kill) heavy else ordinary;
        m.kill = kill;
        m.head = head;
    }
    pub fn draw(m: *const Mark, c: Canvas, x: f32, y: f32, mounted: bool) !void {
        if (m.left <= 0) return;
        const life: f32 = if (m.kill) heavy else ordinary;
        const t = std.math.clamp((life - m.left) / 0.07, 0, 1);
        const pop = 1 + 0.55 * (1 - t * t * (3 - 2 * t));
        const alpha = @min(1, m.left / 0.15);
        const inner: f32 = if (mounted) (if (m.kill) @as(f32, 30) else 27) else if (m.kill) 8 else 6;
        const outer: f32 = if (mounted) (if (m.kill) @as(f32, 46) else 38) else if (m.kill) 22 else 15;
        const from = inner * pop;
        const to = outer * pop * if (m.kill and m.head) @as(f32, 1.12) else 1;
        for (0..2) |layer| {
            const width = (if (m.kill) @as(f32, 3) else 2.2) + if (layer == 0) @as(f32, 2.5) / c.ui.scale else 0;
            const color: u32 = if (layer == 0) 0 else if (m.kill) 0xff3829 else 0xffffff;
            const opacity = if (layer == 0) alpha * 0.55 else alpha;
            const d = @sqrt(0.5);
            for ([_]V{ .{ d, d }, .{ -d, d }, .{ -d, -d }, .{ d, -d } }) |dir| {
                const a = point(x, y, dir, from);
                const b = point(x, y, dir, to);
                const normal = V{ -dir[1], dir[0] };
                try stroke(c, a, b, normal, normal, width, color, opacity);
            }
        }
    }
};

const V = @Vector(2, f32);

fn point(x: f32, y: f32, dir: V, distance: f32) V {
    return V{ x, y } + dir * @as(V, @splat(distance));
}

/// A one-device-pixel feather on each long edge, sharing the coverage
/// channel of translucent HUD quads. Keep the centers fully opaque.
fn stroke(c: Canvas, a: V, b: V, na: V, nb: V, width: f32, rgb: u32, alpha: f32) !void {
    const fringe = @min(width * 0.5, 0.5 / c.ui.scale);
    const outer = width * 0.5 + fringe;
    const inner = width * 0.5 - fringe;
    const edge = [_]f32{ -outer, -inner, inner, outer };
    for (0..3) |i| {
        const l: V = @splat(edge[i]);
        const r: V = @splat(edge[i + 1]);
        const start = c.mesh.vertices.items.len;
        try c.quad(a + na * l, a + na * r, b + nb * r, b + nb * l, rgb);
        const u = if (i == 0) 0 else alpha;
        const v = if (i == 2) 0 else alpha;
        for (c.mesh.vertices.items[start..], [_]f32{ u, v, v, u, v, u }) |*vertex, opacity| vertex.normal = .{ opacity, 0, -1 };
    }
}

pub fn gunSight(c: Canvas, x: f32, y: f32) !void {
    const circle = comptime blk: {
        var dirs: [40]V = undefined;
        for (&dirs, 0..) |*dir, i| {
            const angle = @as(f32, @floatFromInt(i)) * pi / 20;
            dir.* = .{ @cos(angle), @sin(angle) };
        }
        break :blk dirs;
    };
    for ([_]f32{ 4, 2 }, 0..) |width, layer| {
        const color: u32 = if (layer == 0) 0 else 0xff5238;
        const opacity: f32 = if (layer == 0) 0.55 else 0.95;
        var prev = circle[circle.len - 1];
        for (circle) |dir| {
            try stroke(c, point(x, y, prev, 15), point(x, y, dir, 15), prev, dir, width, color, opacity);
            prev = dir;
        }
        for ([_]V{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |dir| {
            const normal = V{ -dir[1], dir[0] };
            try stroke(c, point(x, y, dir, 9), point(x, y, dir, 24), normal, normal, width, color, opacity);
        }
        const radius = width * 0.5 + 0.6;
        try c.shade(x - radius, y - radius, 2 * radius, 2 * radius, radius, color, opacity);
    }
}

pub fn bite(c: Canvas, yaw: f32, left: f32) !void {
    if (left <= 0) return;
    const aim = center(c);
    const x = aim.x;
    const y = aim.y;
    const start = yaw - 0.5 * pi - 0.4;
    var prev = V{ @cos(start), @sin(start) };
    for (1..21) |i| {
        const angle = start + @as(f32, @floatFromInt(i)) * 0.04;
        const dir = V{ @cos(angle), @sin(angle) };
        try stroke(c, point(x, y, prev, 130), point(x, y, dir, 130), prev, dir, 10, 0xe6140d, @min(1, left) * 0.75);
        prev = dir;
    }
}
