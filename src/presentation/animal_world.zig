//! Visual consequences of the live wildlife records. A clutch is drawn at
//! the same terrain point that is used for picking and for relocation.
//! The nest and each egg are fal models (`camp/dino_nest`, `camp/dino_egg`,
//! 2026-12-20), with the code-built clutch as the fallback. The egg the
//! player is (`played_egg.zig`) is the clutch's first and rocks on input.
const std = @import("std");
const park = @import("park");
const Sim = @import("../game/simulation/simulation.zig").Simulation;
const Nest = @import("../game/dinosaurs/ecology.zig").Nest;
const bounds = @import("rendering/bounds.zig");
const Camera = @import("rendering/types.zig").Camera;
const Library = @import("models.zig").Library;
const Mat = @import("../core/assets/model_data.zig").Mat4;
const geo = @import("rendering/mesh.zig");
const Mesh = geo.Mesh;
const Vec = geo.Vec;
const tau = 2 * std.math.pi;
fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

const Clutch = struct {
    base: Vec,
    size: f32,
    seed: u32,
    fn of(s: *const Sim, n: Nest) Clutch {
        const m = &park.world.get().map;
        const cell: i64 = n.cell;
        const at = m.cellCenter(@rem(cell, m.n), @divTrunc(cell, m.n));
        const bulk = s.catalog.?.data().species[n.species].bulk;
        return .{
            .base = .{ @floatCast(at.x), @floatCast(m.groundY(at.x, at.z)), @floatCast(at.z) },
            .size = @import("../game/dinosaurs/nest_site.zig").size(bulk),
            .seed = n.id *% 0x9E3779B9,
        };
    }
    fn atAngle(c: Clutch, a: f32, height: f32, radius: f32) Vec {
        const pos = geo.local(c.base, a, .{ 0, 0, c.size * radius });
        const y: f32 = @floatCast(park.world.get().map.groundY(pos[0], pos[2]));
        return .{ pos[0], y + c.size * height, pos[2] };
    }
    const Rim = struct { inside: Vec, high: Vec, outside: Vec };
    const Level = enum { far, medium, close };

    fn noise(c: Clutch, i: usize) f32 {
        const h = std.hash.int(c.seed +% @as(u32, @intCast(i)));
        return f(h & 0xffff) / 65535;
    }

    fn rim(c: Clutch, spin: f32, i: usize, sides: usize) Rim {
        const a = spin + (f(i) + c.noise(i + 13) * 0.26) * tau / f(sides);
        const lip = 0.12 + c.noise(i + 43) * 0.065;
        return .{
            .inside = c.atAngle(a, 0.052, 0.48 + 0.08 * c.noise(i)),
            .high = c.atAngle(a, lip, 0.7 + 0.082 * c.noise(i + 25)),
            .outside = c.atAngle(a, -0.08, 0.91 + 0.13 * c.noise(i + 54)),
        };
    }

    fn stem(c: Clutch, mesh: *Mesh, i: usize, a: f32) !void {
        const n = c.noise(120 + i);
        const first = c.atAngle(a, 0.14 + 0.027 * n, 0.64 + 0.21 * n);
        const last = c.atAngle(a + 0.43 + 0.53 * c.noise(i + 76), 0.155 + 0.061 * n, 0.71 + 0.22 * c.noise(i + 95));
        const strand = if (i % 3 == 0) @as(u32, 0xb58b50) else 0x88613d;
        try mesh.tube(first, last, (0.015 + 0.015 * n) * c.size, 0.009 * c.size, 3, geo.tint(strand, 0.86 + 0.28 * n));
        if (i % 4 != 1) return;
        // Folded leaves tucked into the outer twigs. The lighter half
        // faces upward and the tip droops towards the surrounding earth.
        const rise = 0.055 + 0.054 * n;
        const p = c.atAngle(a + 0.22, 0.2 + rise, 0.825);
        const q = c.atAngle(a + 0.14, 0.18 + rise * 0.4, 0.875);
        const r = c.atAngle(a + 0.3, 0.16 + rise * 0.4, 0.79);
        const tip = c.atAngle(a + 0.41, 0.1 + rise, 1.035);
        const leaf = if (i % 8 == 1) @as(u32, 0x787240) else 0x9e7e41;
        try mesh.tri(first, q, p, leaf);
        try mesh.tri(q, tip, p, leaf);
        try mesh.tri(first, p, r, geo.tint(leaf, 1.26));
        try mesh.tri(p, tip, r, geo.tint(leaf, 1.26));
    }

    fn egg(c: Clutch, mesh: *Mesh, count: u8, i: usize, spin: f32, level: Level) !void {
        const n = c.noise(175 + i);
        const a = spin + (f(i) + 0.075 * n) * tau / f(count);
        const radius: f32 = if (count == 1) 0.048 else 0.28 + 0.065 * c.noise(195 + i);
        const pos = c.atAngle(a, 0.025, radius);
        const height = c.size * (0.43 + 0.065 * n);
        const width = c.size * (0.165 + 0.014 * n);
        const shell = geo.tint(if (i % 2 == 0) 0xe0d7b8 else 0xd8cba8, 0.96 + 0.08 * n);
        if (level != .close) {
            const center = geo.add(pos, .{ 0, height * 0.5, 0 });
            return mesh.ellipsoid(center, .{ 2 * width, height, 2 * width }, a, if (level == .far) 5 else 7, if (level == .far) 3 else 4, shell);
        }
        // Round lower half, tapered crown and a small individual lean.
        // The speckles sit on actual egg facets, avoiding floating decals.
        const sides = 10;
        const heights = [_]f32{ 0.0, 0.16, 0.37, 0.58, 0.78, 0.93, 1.0 };
        const radii = [_]f32{ 0, 0.79, 1, 0.97, 0.75, 0.45, 0 };
        var lower: [sides]Vec = @splat(pos);
        for (heights[1..], radii[1..], 1..) |y, r, j| {
            const top = geo.local(pos, a, .{ (n - 0.5) * height * y * 0.67, y * height, (0.5 - c.noise(211 + i)) * height * y * 0.21 });
            var upper: [sides]Vec = undefined;
            for (&upper, 0..) |*p, k| p.* = geo.local(top, a + f(k) * tau / sides, .{ 0, 0, r * width });
            const color = geo.tint(shell, 0.86 + 0.16 * y);
            for (0..sides) |k| {
                const l = (k + 1) % sides;
                if (j != 1) try mesh.tri(lower[k], lower[l], upper[l], color);
                if (j + 1 != heights.len) try mesh.tri(lower[k], upper[l], upper[k], color);
                if (j < 3) continue;
                const mottling = c.noise(317 + i * 71 + j * sides + k);
                if (mottling < 0.76) continue;
                const v = lower[k];
                const u = lower[l];
                const w = upper[l];
                const normal = geo.unit(geo.cross(geo.sub(u, v), geo.sub(w, v)));
                const center = geo.add(geo.mul(geo.add(geo.add(v, u), w), 1.0 / 3.0), geo.mul(normal, c.size * 0.0018));
                const spot = 0.15 + 0.32 * (mottling - 0.76) / 0.24;
                try mesh.tri(geo.add(center, geo.mul(geo.sub(v, center), spot)), geo.add(center, geo.mul(geo.sub(u, center), spot)), geo.add(center, geo.mul(geo.sub(w, center), spot)), geo.tint(shell, 0.65 + 0.16 * n));
            }
            lower = upper;
        }
    }

    /// The fal nest, scaled to the clutch, and its eggs, each standing on
    /// the nest's floor with a small lean. Returns false without the
    /// models, so the code-built clutch is drawn instead.
    fn model(c: Clutch, lib: *Library, count: u8, egg_view: Egg) !bool {
        const spin = c.noise(999) * tau;
        const nest = bounds.world(c.base, spin, @splat(2.1 * c.size));
        if (!try lib.furnishing("camp/dino_nest", nest)) return false;
        for (0..count) |i| {
            const n = c.noise(175 + i);
            const a = spin + (f(i) + 0.075 * n) * tau / f(count);
            const radius: f32 = if (count == 1) 0.048 else 0.28 + 0.065 * c.noise(195 + i);
            // On the model nest's floor, about a tenth of its size up.
            const pos = c.atAngle(a, 0.09, radius);
            const height = c.size * (0.43 + 0.065 * n);
            // A resting lean away from the nest's center, more for eggs
            // further out. The player's egg rocks about its base.
            var lean = 0.12 * radius / 0.34 + 0.05 * (n - 0.5);
            var dir = a;
            if (i == 0 and egg_view.rocking()) {
                if (egg_view.hidden) continue;
                lean += egg_view.rock;
                dir = egg_view.yaw;
            }
            _ = try lib.furnishing("camp/dino_egg", tilted(pos, a, dir, lean, height));
        }
        return true;
    }

    fn draw(c: Clutch, mesh: *Mesh, count: u8, level: Level) !void {
        const spin = c.noise(999) * tau;
        const sides: usize = switch (level) {
            .far => 8,
            .medium => 11,
            .close => 16,
        };
        const mid = geo.add(c.base, .{ 0, c.size * 0.033, 0 });
        var last = c.rim(spin, sides - 1, sides);
        for (0..sides) |i| {
            const next = c.rim(spin, i, sides);
            const shade = 0.83 + 0.25 * c.noise(455 + i);
            try mesh.tri(mid, last.inside, next.inside, geo.tint(0x4b3724, shade));
            try mesh.quad(last.inside, last.high, next.high, next.inside, geo.tint(0x765333, shade));
            try mesh.quad(last.high, last.outside, next.outside, next.high, geo.tint(0x67442a, shade));
            last = next;
        }
        const stems: usize = switch (level) {
            .far => 0,
            .medium => 9,
            .close => 28,
        };
        for (0..stems) |i| try c.stem(mesh, i, spin + f(i) * 2.4);
        for (0..count) |i| try c.egg(mesh, count, i, spin, level);
    }
};

pub fn pick(s: *const Sim, x: f64, z: f64) ?u32 {
    var best: ?u32 = null;
    var distance = std.math.inf(f64);
    for (s.population.?.herd.ecology.nests.items) |n| {
        const c = Clutch.of(s, n);
        const d = park.animals.hyp(x - c.base[0], z - c.base[2]);
        if (d < distance and d < 1.1 * c.size) {
            best = n.id;
            distance = d;
        }
    }
    return best;
}

/// The egg the player is: how far it leans this frame and toward where.
/// Hidden in first person, where the view is from inside it.
pub const Egg = struct {
    nest: u32 = 0,
    rock: f32 = 0,
    yaw: f32 = 0,
    hidden: bool = false,
    fn rocking(e: Egg) bool {
        return e.nest != 0;
    }
};

/// An egg of the given height standing at `pos`, turned by `spin` about
/// its axis and leaning `lean` radians toward the compass angle `dir`.
fn tilted(pos: Vec, spin: f32, dir: f32, lean: f32, height: f32) Mat {
    const toward = Vec{ @sin(dir), 0, @cos(dir) };
    const side = Vec{ toward[2], 0, -toward[0] };
    // Rotate the up axis toward `toward` about `side`.
    const up = geo.add(geo.mul(.{ 0, 1, 0 }, @cos(lean)), geo.mul(toward, @sin(lean)));
    const fwd = geo.sub(geo.mul(toward, @cos(lean)), geo.mul(.{ 0, 1, 0 }, @sin(lean)));
    // Spin the shell about its own axis so speckles differ egg to egg.
    const cs = @cos(spin);
    const sn = @sin(spin);
    const x = geo.add(geo.mul(side, cs), geo.mul(fwd, -sn));
    const z = geo.add(geo.mul(side, sn), geo.mul(fwd, cs));
    const w = height;
    return .{
        x[0] * w,       x[1] * w,       x[2] * w,       0,
        up[0] * height, up[1] * height, up[2] * height, 0,
        z[0] * w,       z[1] * w,       z[2] * w,       0,
        pos[0],         pos[1],         pos[2],         1,
    };
}

pub fn draw(mesh: *Mesh, models: ?*Library, s: *const Sim, camera: Camera, egg: Egg) !void {
    const eggs = s.population.?.herd.ecology.nests.items;
    if (eggs.len == 0) return;
    const view = bounds.View.from(camera);
    for (eggs) |n| {
        const c = Clutch.of(s, n);
        const sphere = bounds.Sphere{ .center = c.base, .radius = 1.35 * c.size };
        if (!view.sees(sphere)) continue;
        const coverage = view.coverage(sphere);
        const level: Clutch.Level = if (!mesh.effects or coverage < 0.034) .far else if (coverage < 0.117) .medium else .close;
        const mine: Egg = if (egg.nest == n.id) egg else .{};
        if (models) |lib| if (try c.model(lib, n.count, mine)) continue;
        try c.draw(mesh, n.count, level);
    }
}

test "nest detail preserves terrain contact and shell geometry within the live picking radius" {
    const t = std.testing;
    defer park.world.shutdown();
    _ = try @import("../game/dinosaurs/behavior_test.zig").habitat(32);
    var mesh = Mesh.init(t.allocator);
    defer mesh.deinit();
    for ([_]f32{ 0.6, 1.8 }) |scale| {
        const c = Clutch{ .base = .{ 24, 0, 24 }, .size = scale, .seed = 7 };
        var count: usize = 0;
        for ([_]Clutch.Level{ .far, .medium, .close }) |level| {
            mesh.clear();
            try c.draw(&mesh, 4, level);
            try t.expect(mesh.vertices.items.len > count);
            count = mesh.vertices.items.len;
            var high: f32 = 0;
            var low: f32 = 0;
            for (mesh.vertices.items) |vert| {
                const d = geo.sub(vert.pos, c.base);
                try t.expect(d[0] * d[0] + d[2] * d[2] <= 1.1 * 1.1 * scale * scale);
                try t.expect(std.math.isFinite(geo.dot(vert.normal, vert.normal)));
                high = @max(high, d[1]);
                low = @min(low, d[1]);
            }
            try t.expect(high > 0.38 * scale and low < 0);
        }
    }
}
