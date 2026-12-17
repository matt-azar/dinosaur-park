//! Shared HitMarker timing. UI time keeps the confirmation legible at
//! high park speed without affecting the simulation or its saved state.
const std = @import("std");
const Canvas = @import("hud.zig").Canvas;
const pi: f32 = std.math.pi;
const ordinary = 0.35;
const heavy = 0.7;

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
            const width = (if (m.kill) @as(f32, 3) else 2.2) + if (layer == 0) @as(f32, 2.5) else 0;
            const color: u32 = if (layer == 0) 0 else if (m.kill) 0xff3829 else 0xffffff;
            const opacity = if (layer == 0) alpha * 0.55 else alpha;
            for (0..4) |i| {
                const angle = pi / 4 + pi * @as(f32, @floatFromInt(i)) * 0.5;
                const dx = @cos(angle);
                const dy = @sin(angle);
                const sx = dy * width * 0.5;
                const sy = dx * width * 0.5;
                try c.quad(.{ x + dx * from - sx, y + dy * from + sy }, .{ x + dx * to - sx, y + dy * to + sy }, .{ x + dx * to + sx, y + dy * to - sy }, .{ x + dx * from + sx, y + dy * from - sy }, color);
                cover(c, opacity);
            }
        }
    }
};

// Same premultiplied HUD coverage as the translucent map marks.
fn cover(c: Canvas, opacity: f32) void {
    const vertices = c.mesh.vertices.items;
    for (vertices[vertices.len - 6 ..]) |*v| v.normal = .{ opacity, 0, -1 };
}

pub fn bite(c: Canvas, yaw: f32, left: f32) !void {
    if (left <= 0) return;
    const x = c.width * 0.5;
    const y = c.height * 0.5;
    const theta = yaw - 0.5 * pi;
    for (0..20) |i| {
        const a = theta - 0.4 + @as(f32, @floatFromInt(i)) * 0.04;
        const b = a + 0.04;
        try c.quad(.{ x + 125 * @cos(a), y + 125 * @sin(a) }, .{ x + 135 * @cos(a), y + 135 * @sin(a) }, .{ x + 135 * @cos(b), y + 135 * @sin(b) }, .{ x + 125 * @cos(b), y + 125 * @sin(b) }, 0xe6140d);
        cover(c, @min(1, left) * 0.75);
    }
}
