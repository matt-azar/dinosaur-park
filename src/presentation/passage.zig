//! The lining follows the same stations as the visitors and the owner.
//! The shipped dome includes its stair shaft. The entrance asset is a
//! shell, so its landing, steps and ceiling are built here.
//!
//! With the model pack the lining is Blender models (camp/tunnel_*,
//! tools/blender/props/shapes_tunnel*.py), fitted to each section. The
//! code shapes stay as the fallback, and for the footprints, the stair's
//! walls and rails and the hut.
const std = @import("std");
const geo = @import("rendering/mesh.zig");
const Vec = geo.Vec;
const Mesh = geo.Mesh;
const Camera = @import("rendering/types.zig").Camera;
const lamp = @import("lamps.zig").lamp;
const decks = @import("../game/buildings/decks.zig");
const Way = decks.Way;
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const add = geo.add;
const mul = geo.mul;
const sub = geo.sub;
const timber = 0x724a31;
const plaster = 0xc9bda4;
const skirting = 0x563725;
const moss = 0x437063;
const brass = 0xcc9345;
const iron = 0x383d39;
const cream = 0xffedc2;
const height = 2.3;
const Mat = [16]f32;
const world = @import("rendering/bounds.zig").world;

/// Where a pass draws. The lights and the tunnel's own light go in before
/// the model library begins its frame, the models after it (view.zig), so
/// with the pack each tunnel is walked twice: `lights` only, then
/// `shapes` with the library.
const Out = struct {
    mesh: *Mesh,
    camera: *Camera,
    /// Add the lamps and darken the light inside.
    lights: bool,
    /// Draw the code shapes where no model draws.
    shapes: bool,
};

/// Places one model through the library (null in a code-only pass).
fn model(lib: anytype, key: []const u8, m: Mat) !bool {
    if (@TypeOf(lib) == @TypeOf(null)) return false;
    if (@typeInfo(@TypeOf(lib)) == .optional) {
        const l = lib orelse return false;
        return l.furnishing(key, m);
    }
    return lib.furnishing(key, m);
}

fn frame(origin: Vec, x: Vec, y: Vec, z: Vec) Mat {
    return .{ x[0], x[1], x[2], 0, y[0], y[1], y[2], 0, z[0], z[1], z[2], 0, origin[0], origin[1], origin[2], 1 };
}

/// The modeled run of a tunnel section along x (shapes_tunnel.py).
const run = 1.5;

/// A section model stretched from `origin` along `along` (its 1.5 m x),
/// with `y` and `z` the game vectors its unit y and z map to. The sections
/// are symmetric about their middle along x, so a frame that would turn
/// left-handed starts from the far end instead (its faces stay outward).
fn fitted(origin: Vec, along: Vec, y: Vec, z: Vec) Mat {
    if (geo.dot(geo.cross(along, y), z) < 0) return frame(add(origin, along), mul(along, -1.0 / run), y, z);
    return frame(origin, mul(along, 1.0 / run), y, z);
}

fn vec(p: decks.Point) Vec {
    return .{ @floatCast(p[0]), @floatCast(p[1]), @floatCast(p[2]) };
}
fn up(p: Vec, dy: f32) Vec {
    return add(p, .{ 0, dy, 0 });
}
fn flat(a: Vec, b: Vec) Vec {
    const d = sub(b, a);
    return geo.unit(.{ d[0], 0, d[2] });
}
fn length(v: Vec) f32 {
    return @sqrt(geo.dot(v, v));
}
fn side(d: Vec) Vec {
    return .{ -d[2], 0, d[0] };
}
fn quad(mesh: *Mesh, a: Vec, b: Vec, c: Vec, d: Vec, toward: Vec, color: u32) !void {
    if (geo.dot(geo.cross(sub(b, a), sub(c, a)), toward) < 0)
        try mesh.quad(a, d, c, b, color)
    else
        try mesh.quad(a, b, c, d, color);
}
fn panel(mesh: *Mesh, a: Vec, b: Vec, y: f32, high: f32, normal: Vec, color: u32) !void {
    try quad(mesh, up(a, y), up(b, y), up(b, high), up(a, high), normal, color);
}

const Station = struct {
    at: Vec,
    across: Vec,
    left: Vec,
    right: Vec,
    corner: bool,

    fn from(w: *const Way, i: usize) Station {
        const p = vec(w.points[i]);
        const before = flat(vec(w.points[i - 1]), p);
        const after = flat(p, vec(w.points[i + 1]));
        // Miter the wall joints. Even a right-angle turn leaves clearance
        // for the eye and both shoulders.
        const sum = add(before, after);
        const across = if (geo.dot(sum, sum) > 0.04) side(geo.unit(sum)) else before;
        const half: f32 = if (i == 3 or i == w.size - 3) 0.55 else 0.75;
        const out = mul(across, half / @max(0.5, @abs(geo.dot(across, side(before)))));
        return .{ .at = p, .across = across, .left = sub(p, out), .right = add(p, out), .corner = geo.dot(before, after) < 0.95 };
    }

    fn arch(r: Station, o: Out, lib: anytype) !void {
        const mesh = o.mesh;
        const yaw = std.math.atan2(-r.across[2], r.across[0]);
        for ([_]Vec{ r.left, r.right }) |p| {
            const base = add(p, mul(flat(p, r.at), 0.068));
            if (try model(lib, "camp/tunnel_post", world(base, yaw, @splat(1)))) continue;
            if (!o.shapes) continue;
            try mesh.box(up(base, 1.13), .{ 0.137, 2.32, 0.14 }, yaw, timber);
            try mesh.box(up(base, 0.103), .{ 0.164, 0.21, 0.17 }, yaw, skirting);
            try mesh.box(up(base, 2.09), .{ 0.18, 0.1, 0.18 }, yaw, brass);
        }
        const span = @sqrt(geo.dot(sub(r.right, r.left), sub(r.right, r.left)));
        if (try model(lib, "camp/tunnel_beam", world(up(r.at, height - 0.08), yaw, .{ span / run, 1, 1 }))) return;
        if (o.shapes) try mesh.box(up(r.at, height - 0.08), .{ span, 0.16, 0.14 }, yaw, timber);
    }

    fn lintel(r: Station, o: Out, lib: anytype, face: Vec) !void {
        if (try model(lib, "camp/tunnel_lintel", fitted(up(r.left, 1.905), sub(r.right, r.left), .{ 0, 1, 0 }, face))) return;
        if (!o.shapes) return;
        const mesh = o.mesh;
        const a = add(r.left, mul(face, 0.012));
        const b = add(r.right, mul(face, 0.012));
        try panel(mesh, a, b, 1.905, height, face, skirting);
        const base = up(add(a, mul(face, 0.01)), 1.94);
        const step = mul(sub(b, a), 1.0 / 12.0);
        const slant = up(mul(step, 0.9), 0.17);
        for (0..11) |i| {
            const p = add(base, mul(step, @floatFromInt(i)));
            const q = add(p, step);
            try quad(mesh, p, q, add(q, slant), add(p, slant), face, if (i % 2 == 0) 0xf1c653 else iron);
        }
    }
};

fn light(o: Out, lib: anytype, at: Vec, yaw: f32) !void {
    if (o.lights) lamp(o.camera, up(at, -0.29), .{ 1, 0.77, 0.48 }, 1.32, 5.6, 1.48);
    if (try model(lib, "camp/tunnel_light", world(at, yaw, @splat(1))) or !o.shapes) return;
    try o.mesh.box(up(at, -0.035), .{ 0.43, 0.07, 0.36 }, yaw, iron);
    try o.mesh.box(up(at, -0.087), .{ 0.36, 0.045, 0.29 }, yaw, 0xfff0c3);
}

/// A wall model's frame: its origin on the wall at `at`, +z along
/// `normal` out of the wall, +x along the wall (right-handed).
fn onWall(at: Vec, normal: Vec) Mat {
    return frame(at, geo.cross(.{ 0, 1, 0 }, normal), .{ 0, 1, 0 }, normal);
}

// A small enamel print. The pale egg, frond and footprint are built
// directly in the board's plane so they remain legible on a bend.
const Print = struct {
    origin: Vec,
    axis: Vec,
    normal: Vec,
    fn at(self: Print, x: f32, y: f32, z: f32) Vec {
        return up(add(self.origin, add(mul(self.axis, x), mul(self.normal, z))), y);
    }
    fn layer(self: Print, mesh: *Mesh, w: f32, h: f32, z: f32, color: u32) !void {
        try panel(mesh, self.at(-w, 0, z), self.at(w, 0, z), -h, h, self.normal, color);
    }
    fn oval(self: Print, mesh: *Mesh, x: f32, y: f32, rx: f32, ry: f32, lean: f32, color: u32) !void {
        const c = self.at(x, y, 0.054);
        var prev = self.at(x + rx, y, 0.054);
        for (1..13) |k| {
            const angle = @as(f32, @floatFromInt(k)) * std.math.pi / 6.0;
            const dy = @sin(angle) * ry;
            const next = self.at(x + rx * @cos(angle) + dy * lean, y + dy, 0.054);
            try mesh.tri(c, prev, next, color);
            prev = next;
        }
    }
    fn direction(o: Out, lib: anytype, base: Vec, heading: Vec, normal: Vec, dome: bool) !void {
        // The arrow points along the model's +x: both signs (left wall
        // facing on, right wall facing back) are right-handed frames.
        if (try model(lib, if (dome) "camp/tunnel_sign_dome" else "camp/tunnel_sign_exit", frame(up(base, 1.6), heading, .{ 0, 1, 0 }, normal))) return;
        if (!o.shapes) return;
        const mesh = o.mesh;
        const board = Print{ .origin = up(base, 1.6), .axis = heading, .normal = normal };
        try board.layer(mesh, 0.48, 0.222, 0.022, timber);
        try board.layer(mesh, 0.448, 0.197, 0.031, cream);
        try board.layer(mesh, 0.433, 0.182, 0.042, 0x285043);
        const z = 0.054;
        if (dome) {
            // Arch and lintel of the glass dome.
            try board.oval(mesh, -0.21, -0.047, 0.154, 0.151, 0, cream);
            try panel(mesh, board.at(-0.38, 0, z + 0.006), board.at(-0.04, 0, z + 0.006), -0.172, -0.079, normal, 0x285043);
            try panel(mesh, board.at(-0.38, 0, z + 0.008), board.at(-0.04, 0, z + 0.008), -0.109, -0.078, normal, 0xf3b943);
        } else {
            try board.oval(mesh, -0.21, 0, 0.079, 0.079, 0, 0xffd066);
            for (0..8) |i| {
                const angle = @as(f32, @floatFromInt(i)) * std.math.pi / 4;
                const x = @cos(angle);
                const y = @sin(angle);
                try mesh.tri(board.at(-0.21 + x * 0.164, y * 0.164, z), board.at(-0.21 + x * 0.098 - y * 0.026, y * 0.098 + x * 0.026, z), board.at(-0.21 + x * 0.098 + y * 0.026, y * 0.098 - x * 0.026, z), cream);
            }
        }
        try panel(mesh, board.at(0.064, 0, z), board.at(0.235, 0, z), -0.035, 0.035, normal, cream);
        try mesh.tri(board.at(0.235, -0.116, z), board.at(0.235, 0.116, z), board.at(0.39, 0, z), cream);
    }

    fn draw(o: Out, lib: anytype, a: Vec, b: Vec, normal: Vec, index: usize) !void {
        const keys = [_][]const u8{ "camp/tunnel_print_0", "camp/tunnel_print_1", "camp/tunnel_print_2", "camp/tunnel_print_3" };
        const motif = index % 4;
        if (try model(lib, keys[motif], onWall(up(mul(add(a, b), 0.5), 1.57), normal))) return;
        if (!o.shapes) return;
        const mesh = o.mesh;
        const colors = [_]u32{ 0x395e53, 0x974c30, 0x3a566d, 0x8b6231 };
        const board = Print{ .origin = up(mul(add(a, b), 0.5), 1.57), .axis = side(normal), .normal = normal };
        try board.layer(mesh, 0.36, 0.31, 0.027, timber);
        try board.layer(mesh, 0.312, 0.264, 0.035, cream);
        try board.layer(mesh, 0.298, 0.25, 0.043, colors[motif]);
        switch (motif) {
            0 => {
                try board.oval(mesh, 0, -0.07, 0.108, 0.088, 0, cream);
                for ([_]f32{ -1, 0, 1 }) |toe| try board.oval(mesh, 0.122 * toe, 0.105 - 0.04 * @abs(toe), 0.033, 0.091, 0.33 * toe, cream);
            },
            1 => {
                try board.oval(mesh, 0, 0, 0.178, 0.04, 0, cream);
                for ([_]f32{ -0.18, 0.18 }) |x| for ([_]f32{ -0.047, 0.047 }) |y| try board.oval(mesh, x, y, 0.047, 0.055, 0, cream);
            },
            2 => {
                try board.oval(mesh, -0.06, 0.01, 0.108, 0.161, -0.13, cream);
                try board.oval(mesh, 0.114, -0.044, 0.077, 0.107, 0.28, 0xeeb85f);
            },
            else => {
                try board.oval(mesh, 0, 0, 0.012, 0.20, 0, cream);
                for ([_]f32{ -1, 1 }) |dir| for ([_]f32{ -0.103, 0, 0.103 }) |y| try board.oval(mesh, dir * 0.081, y, 0.054, 0.046, 1.35 * dir, cream);
            },
        }
    }
};

fn tracks(mesh: *Mesh, at: Vec, along: Vec, across: Vec, step: f32) !void {
    const mid = up(add(at, mul(across, step)), 0.012);
    const base = sub(mid, mul(along, 0.115));
    for ([_]f32{ -1, 0, 1 }) |toe| {
        const v = add(mul(along, 0.135 - 0.051 * @abs(toe)), mul(across, toe * 0.104));
        const point = add(mid, v);
        const a = add(mid, mul(across, toe * 0.041 - 0.042));
        const b = add(mid, mul(across, toe * 0.041 + 0.042));
        try quad(mesh, base, a, point, b, .{ 0, 1, 0 }, 0x926033);
    }
}

fn lining(o: Out, lib: anytype, w: *const Way) !void {
    const mesh = o.mesh;
    const last = w.size - 3;
    const start = Station.from(w, 3);
    var r = start;
    var distance: f32 = 0;
    var trail: f32 = 0;
    var mark: usize = 0;
    var hung: usize = 0;
    try start.lintel(o, lib, flat(start.at, vec(w.points[4])));
    for (4..last + 1) |i| {
        const next = Station.from(w, i);
        const delta = sub(next.at, r.at);
        const span = @sqrt(geo.dot(delta, delta));
        const center = mul(add(next.at, r.at), 0.5);
        const across = geo.unit(add(next.across, r.across));
        // The modeled floor and ceiling are parallelograms fitted to the
        // section's left edge. Where a bend makes the section a trapezoid
        // a second copy fitted to the right edge covers the rest, a little
        // above (or below) the first. The code paving and ceiling stay
        // under them, in the joint's color.
        const skew = @abs(length(sub(next.left, r.left)) - length(sub(next.right, r.right))) > 0.04;
        var floored = false;
        var roofed = false;
        for ([_]Vec{ r.left, r.right }, [_]Vec{ next.left, next.right }, [_]f32{ 0.006, 0.008 }, 0..) |a, b, lift, k| {
            if (k == 1 and !skew) break;
            const along = sub(b, a);
            const width = if (k == 0) sub(r.right, r.left) else sub(r.left, r.right);
            floored = try model(lib, "camp/tunnel_floor", fitted(up(a, lift), width, .{ 0, 1, 0 }, mul(along, 1.0 / run))) or floored;
            roofed = try model(lib, "camp/tunnel_ceiling", fitted(up(a, height - lift), width, .{ 0, 1, 0 }, mul(along, 1.0 / run))) or roofed;
        }
        if (o.shapes) {
            try quad(mesh, r.left, r.right, next.right, next.left, .{ 0, 1, 0 }, if (floored) 0x66574a else if (i % 2 == 0) 0xa69984 else 0x9f907c);
            // Narrow sunk joins between the paving slabs.
            const groove = mul(delta, @min(0.1, 0.019 / span));
            if (!floored) try quad(mesh, up(r.left, 0.004), up(r.right, 0.004), up(add(r.right, groove), 0.004), up(add(r.left, groove), 0.004), .{ 0, 1, 0 }, 0x66574a);
            try quad(mesh, up(r.left, height), up(r.right, height), up(next.right, height), up(next.left, height), .{ 0, -1, 0 }, if (roofed) 0x897762 else 0xa19581);
        }
        for ([_]Vec{ r.left, r.right }, [_]Vec{ next.left, next.right }, [_]f32{ 1, -1 }) |a, b, sign| {
            const normal = mul(across, sign);
            if (try model(lib, "camp/tunnel_wall", fitted(a, sub(b, a), .{ 0, 1, 0 }, normal))) continue;
            if (!o.shapes) continue;
            try panel(mesh, a, b, 0, height, normal, plaster);
            const left = add(a, mul(normal, 0.012));
            const right = add(b, mul(normal, 0.012));
            try panel(mesh, left, right, 0, 0.143, normal, skirting);
            try panel(mesh, left, right, 0.143, 0.98, normal, 0x8c9b86);
            try panel(mesh, left, right, 2.03, 2.28, normal, timber);
            try panel(mesh, left, right, 0.98, 1.12, normal, moss);
            try panel(mesh, left, right, 1.135, 1.154, normal, brass);
            const offset = up(mul(normal, 0.077), 0.86);
            try mesh.tube(add(a, offset), add(b, offset), 0.028, 0.028, 5, brass);
        }
        const cable = up(mul(across, 0.165), height - 0.235);
        if (!try model(lib, "camp/tunnel_cable", fitted(add(r.left, cable), sub(next.left, r.left), .{ 0, 1, 0 }, across)) and o.shapes)
            try mesh.tube(add(r.left, cable), add(next.left, cable), 0.024, 0.024, 5, iron);
        if (i < last and (i % 2 == 0 or next.corner or i + 1 == last)) {
            try next.arch(o, lib);
            if (i % 4 == 0 and !next.corner) {
                // Warm, low lanterns are visible in both directions.
                const side_on = i % 8 == 0;
                const post = if (side_on) next.left else next.right;
                const out = if (side_on) next.across else mul(next.across, -1);
                const at = up(add(post, mul(out, 0.183)), 1.81);
                if (o.lights) lamp(o.camera, add(at, mul(out, 0.15)), .{ 1, 0.59, 0.26 }, 1.26, 2.6, 2);
                // The model's origin is on the post's face, 13.65 cm out.
                if (!try model(lib, "camp/tunnel_lantern", onWall(up(add(post, mul(out, 0.1365)), 1.81), out)) and o.shapes) {
                    const yaw = std.math.atan2(-next.across[2], next.across[0]);
                    try mesh.box(at, .{ 0.08, 0.22, 0.108 }, yaw, 0xffda8a);
                    for ([_]f32{ -0.114, 0.114 }) |y| try mesh.box(up(at, y), .{ 0.11, 0.029, 0.145 }, yaw, iron);
                }
            }
        }
        distance += span;
        if (distance >= 6) {
            try light(o, lib, up(center, height - 0.022), std.math.atan2(-across[2], across[0]));
            distance = 0;
        }
        trail += span;
        if (span >= 1 and !r.corner and !next.corner and i > 4 and i < last) {
            if (trail >= 2.4) {
                if (o.shapes) try tracks(mesh, center, mul(delta, 1 / span), across, if (mark % 2 == 0) -0.17 else 0.17);
                trail = 0;
                mark += 1;
            }
            if (i == 6 or i == last - 2) {
                const inward = if (i == 6) across else mul(across, -1);
                const wall = if (i == 6) add(r.left, next.left) else add(r.right, next.right);
                const heading = if (i == 6) flat(r.at, next.at) else flat(next.at, r.at);
                try Print.direction(o, lib, mul(wall, 0.5), heading, inward, i == 6);
            } else if (i % 2 == 1) {
                const left = hung % 2 == 0;
                const a = if (left) r.left else r.right;
                const b = if (left) next.left else next.right;
                try Print.draw(o, lib, a, b, mul(across, if (left) 1 else -1), hung);
                hung += 1;
            }
        }
        r = next;
    }
    try r.lintel(o, lib, flat(r.at, vec(w.points[last - 1])));
    if (o.lights) for ([_]Station{ start, r }) |end|
        lamp(o.camera, up(end.at, 1.67), .{ 1, 0.75, 0.48 }, 0.86, 5.2, 1.5);
}

/// The modeled step's riser (shapes_tunnel.py RISE).
const step_rise = 0.186;

fn stairwell(o: Out, lib: anytype, top: Vec, foot: Vec, hut: bool) !void {
    const mesh = o.mesh;
    const back = flat(top, foot);
    const across = side(back);
    const half = mul(across, 0.55);
    const rise = (top[1] - foot[1]) / 14;
    const run_step = mul(back, 0.22);
    const cap = top[1] + if (hut) @as(f32, 2.05) else 0.0;
    if (hut) {
        if (o.lights) lamp(o.camera, up(top, 1.69), .{ 1, 0.82, 0.57 }, 0.88, 3, 1.4);
        if (o.shapes) {
            const step = sub(top, mul(back, 0.15));
            const left = sub(top, half);
            const right = add(top, half);
            const a = sub(step, half);
            const b = add(step, half);
            try quad(mesh, left, right, b, a, .{ 0, 1, 0 }, plaster);
            try quad(mesh, up(left, 2.05), up(right, 2.05), up(b, 2.05), up(a, 2.05), .{ 0, -1, 0 }, timber);
            try panel(mesh, left, a, 0, 2.05, across, timber);
            try panel(mesh, right, b, 0, 2.05, mul(across, -1), timber);
        }
    }
    if (!o.shapes) return;
    for (0..14) |i| {
        const t: f32 = @floatFromInt(i);
        const a = up(add(top, mul(run_step, t)), -(t + 1) * rise);
        const b = add(a, run_step);
        const c0 = @min(a[1] + rise + 2.1, cap);
        const c1 = @min(b[1] + 2.1, cap);
        const a0 = sub(a, half);
        const a1 = add(a, half);
        const b0 = sub(b, half);
        const b1 = add(b, half);
        // The step model's +x is the stair's other side (a right-handed
        // frame with +z down the stair).
        if (!try model(lib, "camp/tunnel_step", frame(a, mul(across, -1), .{ 0, rise / step_rise, 0 }, back))) {
            try panel(mesh, a0, a1, 0, rise, back, skirting);
            try quad(mesh, a0, a1, b1, b0, .{ 0, 1, 0 }, timber);
            const lip = up(mul(run_step, 0.16), 0.003);
            try quad(mesh, up(b0, 0.003), up(b1, 0.003), sub(up(b1, 0.006), lip), sub(up(b0, 0.006), lip), .{ 0, 1, 0 }, brass);
        }
        for ([_]Vec{ a0, a1 }, [_]Vec{ b0, b1 }, [_]f32{ 1, -1 }) |p, q, sign| {
            const normal = mul(across, sign);
            try quad(mesh, p, q, up(q, c1 - q[1]), up(p, c0 - p[1]), normal, plaster);
            const rail = up(mul(normal, 0.045), 0.825);
            try mesh.tube(up(add(p, rail), rise), add(q, rail), 0.032, 0.032, 6, timber);
        }
        if (hut or a[1] + rise + 2.1 <= cap + 0.0001)
            try quad(mesh, up(a0, c0 - a[1]), up(a1, c0 - a[1]), up(b1, c1 - b[1]), up(b0, c1 - b[1]), .{ 0, -1, 0 }, 0x897762);
    }
}

/// The hut's floor, its stair and the tunnel are built here, so the
/// ground under the hut is open: draw every tunnel near the eye, not only
/// the one the owner walks (Matt, 2026-12-20: the hut's doorway showed the
/// sky color from outside). Only the owner's own tunnel takes on its light.
///
/// With the model pack (`models`) this pass only adds the lights and the
/// tunnel's own light: `nearbyModels` draws the lining after the library
/// begins its frame.
pub fn nearby(mesh: *Mesh, camera: *Camera, s: *const Simulation, models: bool) !void {
    try each(.{ .mesh = mesh, .camera = camera, .lights = true, .shapes = !models }, null, s, models);
}

/// The lining with the model library (`lib` a *Library): models where
/// they load, code shapes for the rest.
pub fn nearbyModels(mesh: *Mesh, camera: *Camera, s: *const Simulation, lib: anytype) !void {
    try each(.{ .mesh = mesh, .camera = camera, .lights = false, .shapes = true }, lib, s, true);
}

fn each(o: Out, lib: anytype, s: *const Simulation, models: bool) !void {
    const data = (s.catalog orelse return).data();
    const m = &@import("park").world.get().map;
    const cell = m.cellSize();
    const p = &s.owner;
    const own: u32 = if (p.mode == .deck) p.lot else 0;
    const eye = o.camera.eye;
    for (s.buildings.rows.items) |e| {
        if (e.definition(data).kind != .dome_entrance) continue;
        const x = cell * @as(f32, @floatFromInt(e.site.x));
        const z = cell * @as(f32, @floatFromInt(e.site.z));
        const mine = own != 0 and (own == e.id or own == e.pair);
        if (!mine and (eye[0] - x) * (eye[0] - x) + (eye[2] - z) * (eye[2] - z) > reach * reach) continue;
        const w = decks.route(s, e.id) orelse continue;
        try drawWith(o, lib, &w, if (mine) p.deck_dist else -1, models);
    }
}

/// Past this the hut's door is too small to show its stair.
const reach = 40;

pub fn draw(mesh: *Mesh, camera: *Camera, w: *const Way, dist: f64, models: bool) !void {
    try drawWith(.{ .mesh = mesh, .camera = camera, .lights = true, .shapes = true }, null, w, dist, models);
}

fn drawWith(o: Out, lib: anytype, w: *const Way, dist: f64, models: bool) !void {
    if (w.kind != .dome) return;
    if (o.lights and dist >= w.lengths[1] and dist <= w.lengths[w.size - 2]) {
        const camera = o.camera;
        camera.graphics[0] = 0;
        camera.weather = @splat(0);
        camera.environment[2] = 0;
        camera.environment[3] = 0;
        camera.sunlight = .{ 0.11, 0.94, 0.22, 0.18 };
        camera.sky = .{ 0.31, 0.28, 0.22 };
        camera.fog_start = 18;
        camera.fog_end = 40;
    }
    try stairwell(o, lib, vec(w.points[2]), vec(w.points[3]), true);
    if (!models) try stairwell(o, lib, vec(w.points[w.size - 2]), vec(w.points[w.size - 3]), false);
    try lining(o, lib, w);
}
