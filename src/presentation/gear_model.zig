//! The shipping fitted iron model has its origin at the centre of its
//! original bounding box. Keep its raised sights and the camera on the
//! same line as the bolt moves and the player feeds each missing round.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const clock = @import("../integration/clock.zig");
const kit = @import("../game/survival/survival_gear.zig");
const Library = @import("models.zig").Library;
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const Mat = @import("../core/assets/model_data.zig").Mat4;
const add = geo.add;
const mul = geo.mul;

fn smooth(start: f32, end: f32, t: f32) f32 {
    const a = std.math.clamp((t - start) / (end - start), 0, 1);
    return a * a * (3 - 2 * a);
}

fn jolt(t: f32, instant: f32, period: f32) f32 {
    return if (t > instant) @exp((instant - t) / period) else 0;
}

pub const Work = struct {
    roll: f32 = 0,
    pitch: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,

    pub fn at(g: *const kit.State, alpha: f64) Work {
        const part: f32 = @floatCast(alpha);
        if (g.reload != 0) {
            const elapsed = (@as(f32, @floatFromInt(kit.refill_ticks - g.reload)) + part) / clock.HZ;
            const k = smooth(0, 0.3, elapsed) * (1 - smooth(2.86, 3, elapsed));
            var push = jolt(elapsed, 0.25, 0.05);
            for (0..@min(kit.full - g.loaded, g.spare)) |i| push += jolt(elapsed, 0.7 + @as(f32, @floatFromInt(i)) * 0.36, 0.05);
            return .{ .roll = 0.55 * k, .pitch = 0.22 * k, .y = -0.09 * k - 0.009 * push, .z = -0.03 * k + 0.012 * jolt(elapsed, 2.84, 0.06) };
        }
        if (g.cycle == 0 or g.dart_mode) return .{};
        const elapsed = (@as(f32, @floatFromInt(kit.cycle_ticks - g.cycle)) + part) / clock.HZ;
        const k = smooth(0.2, 0.36, elapsed) * (1 - smooth(1.05, 1.15, elapsed));
        return .{ .roll = 0.3 * k, .pitch = 0.05 * k, .y = -0.018 * k, .z = -0.022 * jolt(elapsed, 0.3, 0.07) + 0.012 * jolt(elapsed, 0.99, 0.05) };
    }
};

const Pose = struct {
    x: Vec,
    y: Vec,
    z: Vec,
    base: Vec,

    fn orient(base: Vec, forward: Vec, up: Vec, work: Work) Pose {
        const left = geo.unit(geo.cross(up, forward));
        const top = geo.cross(forward, left);
        const x = add(mul(left, @cos(work.roll)), mul(top, @sin(work.roll)));
        const y = geo.cross(forward, x);
        const z = add(mul(forward, @cos(work.pitch)), mul(y, @sin(work.pitch)));
        return .{
            .x = x,
            .y = geo.cross(z, x),
            .z = z,
            .base = add(add(base, mul(top, work.y)), mul(forward, work.z)),
        };
    }
    fn rotate(p: Pose, a: Vec) Vec {
        return add(add(mul(p.x, a[0]), mul(p.y, a[1])), mul(p.z, a[2]));
    }
    fn local(p: Pose, a: Vec) Vec {
        return add(p.base, p.rotate(a));
    }
    fn fitted(p: Pose) Mat {
        const origin = p.local(.{ -0.0156, 0.0235, 0 });
        return .{
            p.x[0],    p.x[1],    p.x[2],    0,
            p.y[0],    p.y[1],    p.y[2],    0,
            p.z[0],    p.z[1],    p.z[2],    0,
            origin[0], origin[1], origin[2], 1,
        };
    }
};

fn iron(mesh: *Mesh) !void {
    const dark = 0x211f23;
    // U-shaped notch at the rear and a brass bead 34 mm above the bore.
    try mesh.box(.{ 0, 0.010, 0.667 }, .{ 0.016, 0.007, 0.016 }, 0, dark);
    for ([_]f32{ -1, 1 }) |side| try mesh.box(.{ side * 0.0055, 0.02575, 0.6665 }, .{ 0.005, 0.0245, 0.003 }, 0, dark);
    try mesh.box(.{ 0, 0.021, 0.6665 }, .{ 0.006, 0.015, 0.003 }, 0, dark);
    try mesh.box(.{ 0, 0.0125, 1.082 }, .{ 0.012, 0.01, 0.034 }, 0, dark);
    try mesh.box(.{ 0, 0.02575, 1.093 }, .{ 0.003, 0.0165, 0.004 }, 0, dark);
    try mesh.box(.{ 0, 0.034, 1.0925 }, .{ 0.005, 0.005, 0.005 }, 0, 0xe7b756);
}

fn basic(mesh: *Mesh) !void {
    // A model-free preview still has a solid stock and legible sights.
    try mesh.tube(.{ 0, -0.09, 0 }, .{ 0, -0.034, 0.4 }, 0.052, 0.033, 7, 0x73442c);
    try mesh.tube(.{ 0, -0.034, 0.4 }, .{ 0, -0.017, 0.77 }, 0.033, 0.018, 7, 0x925e3a);
    try mesh.tube(.{ 0, -0.006, 0.4 }, .{ 0, -0.006, 0.65 }, 0.025, 0.017, 8, 0x4b4948);
    try mesh.tube(.{ 0, 0, 0.64 }, .{ 0, 0, 1.12 }, 0.011, 0.011, 8, 0x3c3938);
}

pub fn draw(mesh: *Mesh, models: ?*Library, base: Vec, forward: Vec, up: Vec, work: Work, flash: bool) !void {
    const pose = Pose.orient(base, forward, up, work);
    const loaded = if (models) |lib| try lib.furnishing("camp/rifle_iron", pose.fitted()) else false;
    const first = mesh.vertices.items.len;
    // The model carries its own sights (tools/blender/props rifle_sights,
    // merged into rifle_iron.glb on this sight line).
    if (!loaded) {
        try basic(mesh);
        try iron(mesh);
    }
    if (flash) {
        try mesh.tube(.{ 0, 0, 1.12 }, .{ 0, 0, 1.21 }, 0.018, 0.042, 7, 0xffe3a2);
        try mesh.tube(.{ 0, 0, 1.21 }, .{ 0, 0, 1.39 }, 0.042, 0.002, 7, 0xffbe62);
    }
    for (mesh.vertices.items[first..]) |*v| {
        v.pos = pose.local(v.pos);
        v.normal = pose.rotate(v.normal);
    }
}
