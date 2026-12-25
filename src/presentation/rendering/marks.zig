//! Lines that tools draw on the ground: brush circles, path and fence
//! outlines, building lots, the measuring line. They light themselves, so
//! night and shade do not dim them, and a dark rim sets them off from pale
//! sand and snow-white blossom. From far out they keep a minimum width on
//! screen. Tools queue them on `Mesh.marks`. `draw` turns the queue into
//! ribbons that face the camera, once the camera is final.
const std = @import("std");
const geo = @import("mesh.zig");
const Vec = geo.Vec;

/// Bright enough to tell apart in a line two pixels wide.
pub const ready = 0xfff3d2;
pub const applied = 0x6cf0b4;
pub const rejected = 0xff5b3a;
pub const hint = 0x5fe3ea;
pub const gold = 0xffb021;
const rim = 0x14201c;

/// Vertex alpha of a mark: unlit in zig_world_overlay.gdshader. The SDL
/// viewer leaves any vertex without a normal unlit.
pub const tag = -15;

pub const Mark = struct {
    a: Vec,
    b: Vec,
    /// Half the width in meters before `slim`, used while it is wider than
    /// the minimum.
    radius: f32,
    rgb: u32,
    /// Light marks are thinner and have no rim, for many small squares
    /// inside a brush circle.
    light: bool = false,
};

/// Half the least width, as a part of the picture's height.
const least = 0.0011;
const rim_width = 1.75;
/// Up close a line is this part of the size its tool asks for.
const slim = 0.6;
/// Marks move this far along the line of sight, as a part of their distance.
/// They stay where they are on screen, but win over the coarser ground,
/// grass and the tops of trees in front of them.
const nearer = 0.045;

pub fn draw(mesh: *geo.Mesh, camera: *const @import("types.zig").Camera) !void {
    const m = &camera.mvp;
    const view = View{
        .eye = camera.eye,
        .forward = .{ m[3], m[7], m[11] },
        .least = 2 * least / @max(1e-3, @sqrt(m[1] * m[1] + m[5] * m[5] + m[9] * m[9])),
    };
    try mesh.vertices.ensureUnusedCapacity(mesh.allocator, mesh.marks.items.len * 12);
    // The overlay blends in the order of its triangles, so every rim goes
    // below every line. The SDL viewer tests depth and needs the gap.
    for (mesh.marks.items) |mark| {
        if (!mark.light) ribbon(mesh, view, mark, rim_width, nearer, rim);
    }
    for (mesh.marks.items) |mark| ribbon(mesh, view, mark, if (mark.light) 0.6 else 1, nearer * 1.1, mark.rgb);
    mesh.marks.clearRetainingCapacity();
}

const View = struct {
    eye: Vec,
    forward: Vec,
    least: f32,

    fn halfWidth(view: View, at: Vec, radius: f32) f32 {
        return @max(radius * slim, geo.dot(view.forward, geo.sub(at, view.eye)) * view.least);
    }
};

fn ribbon(mesh: *geo.Mesh, view: View, mark: Mark, scale: f32, pull: f32, rgb: u32) void {
    const along = geo.unit(geo.sub(mark.b, mark.a));
    var corners: [4]Vec = undefined;
    for ([_]Vec{ mark.a, mark.b }, [_]f32{ -1, 1 }, 0..) |at, end, i| {
        const sight = geo.sub(view.eye, at);
        const half = view.halfWidth(at, mark.radius) * scale * (1 - pull);
        const side = geo.mul(geo.unit(geo.cross(along, sight)), half);
        // Past the end by half a width, which fills the corners.
        const tip = geo.add(geo.add(at, geo.mul(along, end * half)), geo.mul(sight, pull));
        corners[i * 2] = geo.sub(tip, side);
        corners[i * 2 + 1] = geo.add(tip, side);
    }
    var color = geo.color(rgb);
    color[3] = tag;
    for ([_]usize{ 0, 2, 3, 0, 3, 1 }) |i|
        mesh.vertices.appendAssumeCapacity(.{ .pos = corners[i], .normal = @splat(0), .color = color });
}

test "a mark keeps its width on screen from far out and never gets thinner than its own size up close" {
    const t = std.testing;
    var mesh = geo.Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 5, 100, 400 }) |distance| {
        mesh.clear();
        // Looking down -Z with a 90 degree field of view.
        var mvp: [16]f32 = @splat(0);
        mvp[0] = 1;
        mvp[5] = 1;
        mvp[11] = -1;
        const camera = @import("types.zig").Camera{ .mvp = mvp, .eye = .{ 0, 0, distance }, .fog_start = 0, .sky = @splat(0), .fog_end = 0 };
        try mesh.mark(.{ -1, 0, 0 }, .{ 1, 0, 0 }, 0.05, ready);
        try draw(&mesh, &camera);
        try t.expectEqual(0, mesh.marks.items.len);
        try t.expectEqual(12, mesh.vertices.items.len);
        const line = mesh.vertices.items[6..];
        const depth = distance - line[0].pos[2];
        const width = @abs(line[0].pos[1] - line[5].pos[1]) / depth;
        try t.expectApproxEqRel(@max(2 * 0.05 * slim / distance, 4 * least), width, 0.01);
        for (mesh.vertices.items) |v| try t.expectEqual(@as(f32, tag), v.color[3]);
    }
}
