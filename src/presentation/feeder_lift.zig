//! The Livestock Feeder's lift (Matt, 2026-12-20). A steel hatch lies on the
//! cell where the feeder lets its animal out. At each release the hatch
//! slides open, a cage with the goat or pig inside rises out of the ground,
//! its walls fold down to let the animal walk off, and once the cage is
//! empty the walls fold up and it sinks back under the hatch.
//!
//! The simulation times nothing here beyond holding the new animal still for
//! `hunting.lift_hold_s` (see `supply`). Everything else follows from the
//! feeder's clock, so the lift needs no saved state: the time since the last
//! release is the clock's period less the time left, plus the part of a
//! second the stock clock has gathered since it last ran.
const std = @import("std");
const park = @import("park");
const geo = @import("rendering/mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const hunting = @import("../game/dinosaurs/hunting.zig");
const tick = @import("../integration/clock.zig").TICK;

const hatch_s = 0.8; // leaves slide apart
const rise_s = 3.0; // the cage comes up
const fold_s = hunting.lift_hold_s - hatch_s - rise_s; // walls fold down
const min_open_s = 8.0; // walls stay down at least this long
const max_open_s = 40.0; // and fold up then even if an animal lingers
const height = 1.7; // inside height of the cage
const depth = height + 0.45; // how far below the ground it waits

comptime {
    std.debug.assert(fold_s > 0.3);
}

const steel = 0x3f4a3d; // outpost green paint
const bar = 0x5b6158;
const plate = 0x6b6f66;
const tread = 0x4d514b;
const deck = 0x8f8b80;
const hazard = 0xd2a12e;
const ink = 0x27261f;
const pit = 0x141310;

/// One feeder's lift, as seen this frame.
pub const Lift = struct {
    center: Vec, // ground at the middle of the release cell
    yaw: f32, // local +Z points away from the feeder building
    half: f32, // half the cage's width
    since: f64, // game seconds since the last release
    hatch: f32 = 0, // 0 shut, 1 open
    rise: f32 = 0, // 0 waiting below, 1 at ground level
    fold: f32 = 0, // 0 walls upright, 1 lying flat
    walls: [4]bool = .{ false, false, false, false }, // +X, -X, +Z, -Z may fold

    /// How far below its simulated height to draw an animal standing at
    /// (x, z), while it rides the cage up. Zero once the cage is at the top.
    pub fn sink(l: *const Lift, x: f64, z: f64) f32 {
        if (l.since >= hunting.lift_hold_s or l.rise >= 1) return 0;
        const dx: f32 = @as(f32, @floatCast(x)) - l.center[0];
        const dz: f32 = @as(f32, @floatCast(z)) - l.center[2];
        if (@abs(dx) > l.half or @abs(dz) > l.half) return 0;
        return depth * (1 - l.rise);
    }
};

fn ease(t: f64) f32 {
    const u: f32 = @floatCast(std.math.clamp(t, 0, 1));
    return u * u * (3 - 2 * u);
}

fn clamp01(t: f64) f32 {
    return @floatCast(std.math.clamp(t, 0, 1));
}

/// When the walls of one cycle started folding up, in game seconds since its
/// release. Drawing state only: a reload starts the count again.
const Close = struct { lot: u32 = 0, release: f64 = -1, at: f64 = 0 };
var closing: [64]Close = @splat(.{});

fn closeAt(lot: u32, release: f64, since: f64, empty: bool) f64 {
    const slot = &closing[lot % closing.len];
    const same = slot.lot == lot and @abs(slot.release - release) < 0.5;
    if (same) return slot.at;
    if (since < min_open_s or !empty) return max_open_s;
    slot.* = .{ .lot = lot, .release = release, .at = since };
    return since;
}

fn occupied(sim: anytype, center: Vec, half: f32) bool {
    const k = sim.population.?.herd.kernel;
    for (k.s_live, 0..) |live, i| {
        if (live == 0) continue;
        const a = k.stockRow(i);
        if (a.has(park.animals.SF.SF_GONE)) continue;
        if (@abs(@as(f32, @floatCast(a.x)) - center[0]) < half + 0.3 and @abs(@as(f32, @floatCast(a.z)) - center[2]) < half + 0.3) return true;
    }
    return false;
}

/// Every feeder with a release cell, with its lift's pose at `alpha`.
pub fn lifts(sim: anytype, alpha: f64, buf: []Lift) []Lift {
    const population = if (sim.population) |*p| p else return buf[0..0];
    const herd = &population.herd;
    const stock = &herd.stock;
    if (stock.feeders.len == 0) return buf[0..0];
    const m = &park.world.get().map;
    const cell = m.cellSize();
    const period = herd.kernel.tune.Game_DAY_LENGTH * 0.25;
    const now = (@as(f64, @floatFromInt(sim.time.tick)) + alpha) * tick;
    var n: usize = 0;
    for (stock.feeders) |fd| {
        if (n == buf.len) break;
        if (fd.cell < 0) continue;
        const cx: i64 = @rem(fd.cell, @as(i32, @intCast(m.n)));
        const cz: i64 = @divTrunc(fd.cell, @as(i32, @intCast(m.n)));
        const mid = m.cellCenter(cx, cz);
        const dirs = [_][2]i64{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
        // Face away from the feeder building beside the cell.
        var yaw: f32 = 0;
        for (dirs) |d| if (m.inBounds(cx + d[0], cz + d[1]) and m.isBuilt(cx + d[0], cz + d[1])) {
            yaw = std.math.atan2(@as(f32, @floatFromInt(-d[0])), @as(f32, @floatFromInt(-d[1])));
            break;
        };
        const since = @max(0, period - fd.left_s + stock.acc + alpha * tick);
        var l = Lift{
            .center = .{ @floatCast(mid.x), @floatCast(m.roadY(mid.x, mid.z)), @floatCast(mid.z) },
            .yaw = yaw,
            .half = @floatCast(cell * 0.475),
            .since = since,
        };
        // A wall folds only onto open ground of the same enclosure.
        const c = @cos(yaw);
        const s = @sin(yaw);
        for ([_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }, 0..) |side, i| {
            const wx = side[0] * c + side[1] * s;
            const wz = side[1] * c - side[0] * s;
            const nx = cx + @as(i64, @intFromFloat(@round(wx)));
            const nz = cz + @as(i64, @intFromFloat(@round(wz)));
            l.walls[i] = m.inBounds(nx, nz) and m.isWalkable(nx, nz) and !m.isBuilt(nx, nz) and
                m.fenceBetween(cx, cz, nx, nz) == park.map.FENCE_NONE;
        }
        if (since < max_open_s + fold_s + rise_s + hatch_s) {
            const shut = if (since < min_open_s)
                max_open_s
            else
                @min(max_open_s, closeAt(fd.lot, now - since, since, !occupied(sim, l.center, l.half)));
            if (since < shut) {
                l.hatch = clamp01(since / hatch_s);
                l.rise = ease((since - hatch_s) / rise_s);
                l.fold = ease((since - hatch_s - rise_s) / fold_s);
            } else {
                const u = since - shut;
                l.fold = 1 - ease(u / fold_s);
                l.rise = 1 - ease((u - fold_s) / rise_s);
                l.hatch = 1 - clamp01((u - fold_s - rise_s) / hatch_s);
            }
        }
        buf[n] = l;
        n += 1;
    }
    return buf[0..n];
}

const Frame = struct {
    mesh: *Mesh,
    base: Vec,
    yaw: f32,

    fn at(p: Frame, v: Vec) Vec {
        return geo.local(p.base, p.yaw, v);
    }

    fn box(p: Frame, center: Vec, size: Vec, color: u32) !void {
        try p.mesh.box(p.at(center), size, p.yaw, color);
    }

    fn rod(p: Frame, a: Vec, b: Vec, r: f32, color: u32) !void {
        try p.mesh.tube(p.at(a), p.at(b), r, r, 4, color);
    }
};

/// Draw each hatch, and each cage that is not all the way down.
pub fn draw(mesh: *Mesh, all: []const Lift, models: anytype, seconds: f64) !void {
    for (all) |*l| {
        if (@TypeOf(models) != @TypeOf(null)) if (models) |lib| {
            if (!lib.view.sees(.{ .center = l.center, .radius = 4 })) continue;
        };
        if (@TypeOf(models) != @TypeOf(null)) if (models) |lib| if (try modeled(lib, l, seconds)) continue;
        try hatch(mesh, l, seconds);
        if (l.rise > 0) try cage(mesh, l);
    }
}

/// The lift as Blender models (tools/blender/props), one per moving part:
/// the fixed rim and rails, two sliding leaves, the beacon's lamp, the cage
/// and its four folding walls. They are modeled for a 2 m cell and scaled
/// to this one. False when the model pack lacks them, and the code shapes
/// below draw instead.
fn modeled(lib: anytype, l: *const Lift, seconds: f64) !bool {
    const bounds = @import("rendering/bounds.zig");
    const k = l.half / 0.95;
    const p = Frame{ .mesh = undefined, .base = l.center, .yaw = l.yaw };
    if (!try lib.furnishing("camp/lift_hatch", bounds.world(l.center, l.yaw, @splat(k)))) return false;
    const s = l.half;
    const out = l.hatch * (s + 0.02);
    for ([_]f32{ -1, 1 }) |side| {
        const turn: f32 = if (side < 0) std.math.pi else 0;
        _ = try lib.furnishing("camp/lift_leaf", bounds.world(p.at(.{ side * (s * 0.5 + out), 0.05, 0 }), l.yaw + turn, @splat(k)));
    }
    const rim = 0.12;
    const b = -(s + rim + 0.18);
    const lit = l.hatch > 0 and @mod(seconds * 2.5, 1.0) < 0.5;
    const glow: f32 = if (lit) 1.6 else 0.45;
    _ = try lib.tinted("camp/lift_beacon", bounds.world(p.at(.{ b, 0.725 * k, b }), l.yaw, @splat(k)), .{ glow, glow, glow, 1 });
    if (l.rise <= 0) return true;
    const base = geo.add(l.center, .{ 0, -depth * (1 - l.rise), 0 });
    const q = Frame{ .mesh = undefined, .base = base, .yaw = l.yaw };
    const c = (l.half - 0.03) / 0.92;
    _ = try lib.furnishing("camp/lift_cage", bounds.world(base, l.yaw, @splat(c)));
    const angle = l.fold * std.math.pi * 0.5 * 0.97;
    const sides = [_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
    for (sides, 0..) |side, w| {
        const tilt = if (l.walls[w]) angle else 0;
        const outward: Vec = .{ side[0], 0, side[1] };
        const along: Vec = .{ -side[1], 0, side[0] };
        const lean = geo.add(geo.mul(.{ 0, 1, 0 }, @cos(tilt)), geo.mul(outward, @sin(tilt)));
        const normal = geo.cross(along, lean);
        const hinge = geo.add(geo.mul(outward, l.half - 0.03), .{ 0, 0.03, 0 });
        const o = q.at(hinge);
        const axes = [_]Vec{ along, lean, normal };
        var m: @import("../core/assets/model_data.zig").Mat4 = undefined;
        for (axes, 0..) |v, i| {
            const r = geo.mul(geo.local(.{ 0, 0, 0 }, l.yaw, v), c);
            m[i * 4 ..][0..4].* = .{ r[0], r[1], r[2], 0 };
        }
        m[12..16].* = .{ o[0], o[1], o[2], 1 };
        _ = try lib.furnishing("camp/lift_wall", m);
    }
    return true;
}

fn hatch(mesh: *Mesh, l: *const Lift, seconds: f64) !void {
    const p = Frame{ .mesh = mesh, .base = l.center, .yaw = l.yaw };
    const s = l.half;
    const rim = 0.12;
    const y = 0.015;
    // The opening, painted dark so the cage seems to come out of a shaft.
    try p.box(.{ 0, y, 0 }, .{ 2 * s, 0.02, 2 * s }, pit);
    // Yellow rim with black corners.
    for ([_]f32{ -1, 1 }) |k| {
        try p.box(.{ 0, y, k * (s + rim * 0.5) }, .{ 2 * s, 0.07, rim }, hazard);
        try p.box(.{ k * (s + rim * 0.5), y, 0 }, .{ rim, 0.07, 2 * s }, hazard);
        for ([_]f32{ -1, 1 }) |j| try p.box(.{ k * (s + rim * 0.5), y, j * (s + rim * 0.5) }, .{ rim + 0.01, 0.075, rim + 0.01 }, ink);
        // Rails the leaves run out on.
        try p.box(.{ k * (s * 1.5 + rim), y - 0.01, 0 }, .{ s + 0.05, 0.03, 2 * s + 0.1 }, tread);
    }
    // Two leaves slide apart sideways.
    const out = l.hatch * (s + 0.02);
    for ([_]f32{ -1, 1 }) |k| {
        const x = k * (s * 0.5 + out);
        try p.box(.{ x, y + 0.035, 0 }, .{ s - 0.01, 0.045, 2 * s - 0.02 }, plate);
        for ([_]f32{ -0.55, 0, 0.55 }) |t| try p.box(.{ x, y + 0.06, t * s }, .{ s * 0.8, 0.015, 0.08 }, tread);
    }
    // A beacon on a short post by the feeder, lit while the lift works.
    const busy = l.hatch > 0;
    const lit = busy and @mod(seconds * 2.5, 1.0) < 0.5;
    const bx = -(s + rim + 0.18);
    const bz = -(s + rim + 0.18);
    try p.rod(.{ bx, 0, bz }, .{ bx, 0.75, bz }, 0.04, steel);
    try p.box(.{ bx, 0.75, bz }, .{ 0.16, 0.14, 0.16 }, if (lit) 0xffb43a else 0x8a5a22);
}

fn cage(mesh: *Mesh, l: *const Lift) !void {
    const base = geo.add(l.center, .{ 0, -depth * (1 - l.rise), 0 });
    const p = Frame{ .mesh = mesh, .base = base, .yaw = l.yaw };
    const s = l.half - 0.03;
    const h = height;
    const post = s - 0.05;
    // The deck the animal stands on, its top level with the ground.
    try p.box(.{ 0, -0.13, 0 }, .{ 2 * s, 0.15, 2 * s }, deck);
    try p.box(.{ 0, -0.3, 0 }, .{ 2 * s - 0.1, 0.2, 2 * s - 0.1 }, steel);
    for ([_]f32{ -1, 1 }) |k| for ([_]f32{ -1, 1 }) |j| {
        try p.rod(.{ k * post, -0.25, j * post }, .{ k * post, h, j * post }, 0.055, steel);
    };
    // Roof frame and grille.
    for ([_]f32{ -1, 1 }) |k| {
        try p.rod(.{ -post, h, k * post }, .{ post, h, k * post }, 0.045, steel);
        try p.rod(.{ k * post, h, -post }, .{ k * post, h, post }, 0.045, steel);
    }
    var i: usize = 1;
    while (i < 6) : (i += 1) {
        const x = -post + 2 * post * @as(f32, @floatFromInt(i)) / 6;
        try p.rod(.{ x, h, -post }, .{ x, h, post }, 0.02, bar);
    }
    // The hydraulic ram under the deck, seen only while the cage is high.
    try p.rod(.{ 0, -0.4, 0 }, .{ 0, -depth, 0 }, 0.12, 0x9c9d96);
    // Four barred walls, each hinged at the deck's edge. Each folds out flat
    // unless something stands beside the cell on that side.
    const angle = l.fold * std.math.pi * 0.5 * 0.97;
    const sides = [_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
    for (sides, 0..) |side, w| {
        const tilt = if (l.walls[w]) angle else 0;
        const out: Vec = .{ side[0], 0, side[1] };
        const along: Vec = .{ -side[1], 0, side[0] };
        const lean = geo.add(geo.mul(.{ 0, 1, 0 }, @cos(tilt)), geo.mul(out, @sin(tilt)));
        const hinge = geo.add(geo.mul(out, s), .{ 0, 0.03, 0 });
        const span = post - 0.09;
        const top = h - 0.1;
        const corner = struct {
            fn point(hg: Vec, al: Vec, ln: Vec, u: f32, v: f32) Vec {
                return geo.add(geo.add(hg, geo.mul(al, u)), geo.mul(ln, v));
            }
        }.point;
        // Frame.
        try p.rod(corner(hinge, along, lean, -span, 0.04), corner(hinge, along, lean, span, 0.04), 0.035, steel);
        try p.rod(corner(hinge, along, lean, -span, top), corner(hinge, along, lean, span, top), 0.035, steel);
        try p.rod(corner(hinge, along, lean, -span, h * 0.5), corner(hinge, along, lean, span, h * 0.5), 0.028, steel);
        try p.rod(corner(hinge, along, lean, -span, 0.04), corner(hinge, along, lean, -span, top), 0.035, steel);
        try p.rod(corner(hinge, along, lean, span, 0.04), corner(hinge, along, lean, span, top), 0.035, steel);
        // Bars.
        var b: usize = 1;
        while (b < 6) : (b += 1) {
            const u = -span + 2 * span * @as(f32, @floatFromInt(b)) / 6;
            try p.rod(corner(hinge, along, lean, u, 0.04), corner(hinge, along, lean, u, top), 0.018, bar);
        }
    }
}

test "the cage comes up, opens for the hold time and waits for the animal" {
    const t = std.testing;
    try t.expect(hatch_s + rise_s + fold_s == hunting.lift_hold_s);
    try t.expectEqual(@as(f32, 0), ease(-1));
    try t.expectEqual(@as(f32, 1), ease(2));
    closing = @splat(.{});
    // Never before the minimum, and only once empty.
    try t.expectEqual(max_open_s, closeAt(7, 100, 5, true));
    try t.expectEqual(max_open_s, closeAt(7, 100, 9, false));
    try t.expectEqual(@as(f64, 12), closeAt(7, 100, 12, true));
    // The same cycle keeps its moment even if an animal steps back in.
    try t.expectEqual(@as(f64, 12), closeAt(7, 100.1, 14, false));
    // A new release starts over.
    try t.expectEqual(max_open_s, closeAt(7, 220, 3, true));
    const l = Lift{ .center = .{ 10, 1, 10 }, .yaw = 0, .half = 0.95, .since = 2, .rise = 0.5 };
    try t.expectApproxEqAbs(depth * 0.5, l.sink(10.3, 9.8), 1e-5);
    try t.expectEqual(@as(f32, 0), l.sink(12, 10));
}
