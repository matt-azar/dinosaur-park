//! The fishery's visible stock. One resident mesh, one draw, no simulation
//! entities. A fishing patch always chooses the same sequence of swimmers,
//! so catches remove the last fish and regrowth brings them back in order.
const std = @import("std");
const park = @import("park");
const fishery = @import("../game/wildlife/fishery.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const data = @import("../core/assets/model_data.zig");
const bounds = @import("rendering/bounds.zig");
const gpu = @import("rendering/model_gpu.zig");
const geo = @import("rendering/mesh.zig");
const Vec = data.Vec;
const Map = park.map.Map;
const span = 8; // fishery.patchOf
const most = 600;

fn number(x: anytype) f32 {
    return @floatFromInt(x);
}

const Patch = struct {
    cells: [span * span]u8 = undefined,
    len: usize = 0,

    // The whole orbit and moving tail must fit inside a 3x3 block of
    // uninterrupted water. Test each cell just once, including the apron
    // outside this patch. Revisit visible patches after terrain edits.
    fn survey(m: *const Map, x0: i64, z0: i64) Patch {
        var out: Patch = .{};
        var rows: [span + 2]u16 = @splat(0);
        const floor = m.water_level - 0.82;
        for (&rows, 0..) |*row, j| {
            const z = z0 + @as(i64, @intCast(j)) - 1;
            for (0..span + 2) |i| {
                const x = x0 + @as(i64, @intCast(i)) - 1;
                if (m.isWater(x, z) and !m.isBridge(x, z) and
                    m.cornerHeight(x, z) < floor and m.cornerHeight(x + 1, z) < floor and
                    m.cornerHeight(x, z + 1) < floor and m.cornerHeight(x + 1, z + 1) < floor)
                    row.* |= @as(u16, 1) << @intCast(i);
            }
        }
        for (0..span) |j| {
            const open = rows[j] & rows[j + 1] & rows[j + 2];
            var centers = open & (open >> 1) & (open >> 2);
            while (centers != 0) : (centers &= centers - 1) {
                out.cells[out.len] = @intCast(j * span + @ctz(centers));
                out.len += 1;
            }
        }
        return out;
    }

    fn count(self: *const Patch, density: f64) usize {
        return @intFromFloat(@round(@as(f64, @floatFromInt(self.len)) * 0.22 * density));
    }

    fn take(self: *Patch, key: u32) u8 {
        const index = std.hash.int(key) % self.len;
        const cell = self.cells[index];
        self.len -= 1;
        self.cells[index] = self.cells[self.len];
        return cell;
    }
};

const Swimmer = struct {
    scale: f32,
    depth: f32,
    radius: f32,
    gait: data.Vec4,

    fn at(cell: u32, size: f32) Swimmer {
        const hash = std.hash.int(cell);
        const phase = std.hash.int(hash);
        const scale = 1.0 + number(hash & 255) * (0.8 / 255.0);
        const depth = 0.32 + number((hash >> 8) & 255) * (0.2 / 255.0);
        const room = 1.5 * size - 0.60 * scale;
        const radius = @min(room, 0.8 + number((hash >> 16) & 255) * (1.6 / 255.0));
        const cycles = 163.0 + number((hash >> 24) % 229);
        return .{
            .scale = scale,
            .depth = depth,
            .radius = radius,
            .gait = .{
                radius / scale,
                if (phase & 1 == 0) cycles else -cycles,
                number(phase >> 16) * (std.math.tau / 65536.0),
                if (phase % 25 == 0) depth / scale else -depth / scale,
            },
        };
    }
};

pub const Shoals = struct {
    group: ?*gpu.Group = null,

    /// `lib` (the model Library, or null) gives the Blender fish
    /// `camp/fishery_fish`, in the code fish's frame; the code fish stands
    /// in when it is missing.
    pub fn draw(self: *Shoals, sim: *const Simulation, view: *const bounds.View, batch: *gpu.Batch, lib: anytype) !void {
        const population = if (sim.population) |*p| p else return;
        const m = &park.world.get().map;
        const level: f32 = @floatCast(m.water_level);
        const size: f32 = @floatCast(m.cellSize());
        const reach: f32 = if (view.quality < 1) 40 else if (view.quality < 2) 60 else 80;
        if (m.n == 0 or size < 1 or @abs(view.eye[1] - level) > reach) return;
        const at = m.cellOf(view.eye[0], view.eye[2]);
        const px = @divFloor(at.x, span);
        const pz = @divFloor(at.z, span);
        const steps: i64 = @intFromFloat(@ceil(reach / (size * span)));
        const pad = 0.71 * size * span + 5.0;
        var shown: usize = 0;
        var z0 = @max(0, pz - steps) * span;
        while (z0 < m.n and z0 <= (pz + steps) * span) : (z0 += span) {
            var x0 = @max(0, px - steps) * span;
            while (x0 < m.n and x0 <= (px + steps) * span) : (x0 += span) {
                const mid: Vec = .{ number(x0 + span / 2) * size, level, number(z0 + span / 2) * size };
                if (view.distance2(mid) > (reach + pad) * (reach + pad) or
                    !view.sees(.{ .center = mid, .radius = pad })) continue;
                var patch = Patch.survey(m, x0, z0);
                if (patch.len == 0) continue;
                const id: u32 = @intCast(m.index(x0, z0));
                const count = patch.count(fishery.density(&population.herd, @intCast(id)));
                for (0..count) |k| {
                    const cell = patch.take(id +% @as(u32, @intCast(k)));
                    const x = x0 + cell % span;
                    const z = z0 + cell / span;
                    const f = Swimmer.at(@intCast(m.index(x, z)), size);
                    const pos: Vec = .{ (number(x) + 0.5) * size, level - f.depth, (number(z) + 0.5) * size };
                    const leap: f32 = if (f.gait[3] > 0) 1.6 else 0;
                    const sphere: bounds.Sphere = .{ .center = pos, .radius = f.radius + (0.6 + leap) * f.scale };
                    if (view.distance2(pos) > reach * reach or !view.sees(sphere)) continue;
                    if (self.group == null) self.group = try modeledFish(lib) orelse try batch.model(&fish, &.{.{}});
                    try batch.place(self.group.?, .{
                        .kind = .fish,
                        .world = bounds.world(pos, 0, @splat(f.scale)),
                        .gait = f.gait,
                    }, sphere, false);
                    shown += 1;
                    if (shown == most) return;
                }
            }
        }
    }
};

pub const fish_key = "camp/fishery_fish";

/// The fish model's GPU group from the Library, loaded on first use. The
/// Library has no public lookup, so the load goes through `furnishing` with
/// an empty transform far out of sight, which places nothing.
fn modeledFish(lib: anytype) !?*gpu.Group {
    if (@TypeOf(lib) == @TypeOf(null)) return null;
    if (lib.cache.get(fish_key) == null) _ = try lib.furnishing(fish_key, bounds.world(.{ 0, -1e7, 0 }, 0, @splat(0)));
    const asset = lib.cache.get(fish_key) orelse return null;
    return if (asset) |a| a.group else null;
}

// The shipping Fishery's painted cross sections, in meters, snout to tail.
// Each is z, midline height, half width, half height. The shader bends
// the fork and trunk together and tips the entire fish during a breach.
const sections = [_]data.Vec4{
    .{ 0.455, -0.009, 0.042, 0.039 },
    .{ 0.345, 0.004, 0.081, 0.093 },
    .{ 0.235, 0.009, 0.100, 0.123 },
    .{ 0.065, 0.012, 0.106, 0.132 },
    .{ -0.135, 0.009, 0.076, 0.098 },
    .{ -0.310, 0.001, 0.031, 0.043 },
};
const back = 0x2d5050;
const teal = 0x1e4a48;
const jade = 0x3f7f6d;
const shallows = 0x5f9e8f;
const silver = 0xb6bfb9;
const copper = 0xb38545;
const fin = 0x7f4e38;
const ink = 0x2b231d;
const gold = 0xc68a2e;
const brass = 0xb0893f;
const nose: Vec = .{ 0, -0.012, 0.5 };
const stock: Vec = .{ 0, 0, -0.37 };

const Sculpture = struct {
    vertices: [256]data.Vertex = undefined,
    indices: [168 * 3]u32 = undefined,
    len: u32 = 0,
    used: u32 = 0,

    fn vertex(self: *Sculpture, p: Vec, n: Vec, rgb: u32) u32 {
        const i = self.len;
        self.vertices[i] = .{ .position = p, .normal = n, .color = geo.color(rgb) };
        self.len += 1;
        return i;
    }

    fn tri(self: *Sculpture, side: f32, a: u32, b: u32, c: u32) void {
        self.indices[self.used..][0..3].* = if (side > 0) .{ a, c, b } else .{ a, b, c };
        self.used += 3;
    }

    fn face(self: *Sculpture, side: f32, a: Vec, b: Vec, c: Vec, ca: u32, cb: u32, cc: u32) void {
        const n = geo.mul(geo.unit(geo.cross(geo.sub(c, a), geo.sub(b, a))), side);
        self.tri(side, self.vertex(a, n, ca), self.vertex(b, n, cb), self.vertex(c, n, cc));
    }

    fn ring(s: data.Vec4, side: f32) [5]Vec {
        const w = s[2] * side;
        return .{
            .{ 0, s[1] + s[3], s[0] },
            .{ w * 0.74, s[1] + s[3] * 0.64, s[0] },
            .{ w, s[1], s[0] },
            .{ w * 0.77, s[1] - s[3] * 0.68, s[0] },
            .{ 0, s[1] - s[3], s[0] },
        };
    }

    fn body(self: *Sculpture, side: f32) void {
        const lip = self.vertex(nose, .{ 0, 0, 1 }, ink);
        const tip = self.vertex(nose, .{ 0, 0, 1 }, silver);
        const root = self.vertex(stock, .{ 0, 0, -1 }, back);
        var last: [5]u32 = undefined;
        var last_edge: u32 = undefined;
        for (sections, 0..) |s, i| {
            const pts = ring(s, side);
            const paint = [5]u32{ back, if (i % 2 == 1) shallows else jade, if (i >= 2) copper else silver, 0xd9c9a4, 0xe9dcc0 };
            var row: [5]u32 = undefined;
            for (pts, 0..) |pt, j| {
                // Tangents along and around the body give continuous
                // shading even across the sharp edge of a painted bar.
                const fore = if (i == 0) nose else ring(sections[i - 1], side)[j];
                const aft = if (i + 1 == sections.len) stock else ring(sections[i + 1], side)[j];
                const slope: Vec = switch (j) {
                    0 => .{ side, 0, 0 },
                    4 => .{ -side, 0, 0 },
                    else => geo.sub(pts[j + 1], pts[j - 1]),
                };
                const n = geo.mul(geo.unit(geo.cross(slope, geo.sub(aft, fore))), side);
                row[j] = self.vertex(pt, n, paint[j]);
            }
            const edge = self.vertex(pts[2], self.vertices[row[2]].normal, silver);
            for (0..4) |j| {
                const upper = if (j == 2) edge else row[j];
                if (i == 0) {
                    self.tri(side, if (j == 2) lip else tip, upper, row[j + 1]);
                } else {
                    const bar = if (i >= 3 and j == 1) self.vertex(pts[j], self.vertices[upper].normal, back) else upper;
                    self.tri(side, if (j == 2) last_edge else last[j], bar, last[j + 1]);
                    self.tri(side, last[j + 1], upper, row[j + 1]);
                }
            }
            last = row;
            last_edge = edge;
        }
        for (0..4) |j| self.tri(side, last[j], root, last[j + 1]);
    }

    fn cheek(self: *Sculpture, side: f32) void {
        const hinge: Vec = .{ side * 0.105, 0.009, 0.232 };
        const rim: Vec = .{ side * 0.105, 0.009, 0.249 };
        self.face(side, hinge, rim, .{ side * 0.076, 0.083, 0.276 }, teal, teal, jade);
        self.face(-side, hinge, rim, .{ side * 0.079, -0.071, 0.266 }, teal, teal, 0x6b5139);
        const lip: Vec = .{ side * 0.045, -0.006, 0.455 };
        const jaw: Vec = .{ side * 0.045, -0.016, 0.455 };
        self.face(-side, lip, .{ 0, -0.012, 0.502 }, jaw, ink, ink, teal);
        self.face(-side, jaw, .{ side * 0.073, -0.019, 0.374 }, lip, teal, ink, ink);

        const center: Vec = .{ side * 0.069, 0.029, 0.366 };
        const across = geo.unit(.{ -side * 0.34, 0, 1 });
        const up = geo.unit(.{ -side * 0.34, 1, 0 });
        const n = geo.unit(.{ side, 0.34, 0.34 });
        const pupil = self.vertex(center, n, ink);
        var eye: [8][3]u32 = undefined;
        for (&eye, 0..) |*pair, i| {
            const a = number(i) * (std.math.tau / 8.0);
            const u = geo.add(geo.mul(across, @cos(a)), geo.mul(up, @sin(a)));
            const p = geo.add(center, geo.mul(u, 0.012));
            pair.* = .{ self.vertex(p, n, ink), self.vertex(p, n, gold), self.vertex(geo.add(center, geo.mul(u, 0.023)), n, brass) };
        }
        for (eye, 0..) |p, i| {
            const q = eye[(i + 1) % eye.len];
            self.tri(side, pupil, p[0], q[0]);
            self.tri(side, p[1], p[2], q[1]);
            self.tri(side, q[1], p[2], q[2]);
        }
    }

    // The model pipeline draws both faces, so each membrane occurs once.
    fn fins(self: *Sculpture) void {
        const root: Vec = .{ 0, 0, -0.29 };
        for ([_]f32{ 1, -1 }) |s| {
            const tip: Vec = .{ 0, s * 0.155, -0.54 };
            const edge: Vec = .{ 0, s * 0.112, -0.525 };
            self.face(s, root, .{ 0, s * 0.048, -0.363 }, tip, back, copper, back);
            self.face(s, root, tip, edge, fin, back, fin);
            self.face(s, root, edge, .{ 0, 0, -0.445 }, copper, fin, copper);
            const joint: Vec = .{ s * 0.09, -0.031, 0.228 };
            const point: Vec = .{ s * 0.163, -0.101, 0.046 };
            self.face(s, joint, point, .{ s * 0.137, -0.042, 0.126 }, fin, fin, copper);
            self.face(s, joint, .{ s * 0.076, -0.08, 0.193 }, point, copper, fin, fin);
            self.face(s, .{ s * 0.043, -0.09, -0.01 }, .{ s * 0.084, -0.153, -0.119 }, .{ s * 0.043, -0.085, -0.09 }, copper, fin, copper);
        }
        const crown: Vec = .{ 0, 0.223, -0.045 };
        const base: Vec = .{ 0, 0.099, -0.035 };
        const trailing: Vec = .{ 0, 0.165, -0.112 };
        self.face(1, base, .{ 0, 0.135, 0.105 }, crown, jade, back, back);
        self.face(1, base, crown, trailing, shallows, back, jade);
        self.face(1, base, trailing, .{ 0, 0.068, -0.16 }, back, jade, back);
        self.face(1, .{ 0, -0.065, -0.16 }, .{ 0, -0.126, -0.269 }, .{ 0, -0.04, -0.264 }, copper, fin, fin);
    }
};

const shape = blk: {
    @setEvalBranchQuota(30000);
    var mesh: Sculpture = .{};
    for ([_]f32{ 1, -1 }) |side| {
        mesh.body(side);
        mesh.cheek(side);
    }
    mesh.fins();
    std.debug.assert(mesh.used == mesh.indices.len);
    break :blk mesh;
};

const fish: data.Model = .{
    .vertices = shape.vertices[0..shape.len],
    .indices = &shape.indices,
    .surfaces = &.{.{ .first = 0, .count = shape.used }},
    .min = .{ -0.163, -0.155, -0.54 },
    .max = .{ 0.163, 0.223, 0.502 },
};

test "shoal orbits exclude banks, map edges, bridges and shallow corners" {
    const t = std.testing;
    var flags: [8 * 8]u8 = @splat(park.map.WATER);
    var bridge: [8 * 8]u8 = @splat(0);
    var floor: [9 * 9]f32 = @splat(-2);
    var m: Map = undefined;
    m.init();
    m.n = 8;
    m.flags = &flags;
    m.bridge = &bridge;
    m.field = .{ .n = 8, .heights = &floor };
    var full = Patch.survey(&m, 0, 0);
    try t.expectEqual(36, full.len);
    try t.expectEqual(8, full.count(1));
    try t.expectEqual(4, full.count(0.5));
    try t.expectEqual(0, full.count(0));
    var half = full;
    var occupied: [64]bool = @splat(false);
    for (0..full.count(1)) |k| {
        const cell = full.take(@intCast(k));
        if (k < 4) try t.expectEqual(cell, half.take(@intCast(k)));
        try t.expect(!occupied[cell]);
        occupied[cell] = true;
    }
    bridge[3 * 8 + 3] = 1;
    try t.expectEqual(27, Patch.survey(&m, 0, 0).len);
    flags[7 * 8 + 7] = 0;
    try t.expectEqual(26, Patch.survey(&m, 0, 0).len);
    floor[0] = -0.5;
    try t.expectEqual(25, Patch.survey(&m, 0, 0).len);
    try t.expectEqual(0, Patch.survey(&m, 8, 0).len);
}

test "shoal mesh and stroke fit the surveyed water" {
    const t = std.testing;
    for (fish.indices) |index| {
        const v = fish.vertices[index];
        try t.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 0.001);
        var p = v.position;
        p[0] = @abs(p[0]) + 0.12 * @max(0, 0.3 - p[2]);
        try t.expect(geo.dot(p, p) <= 0.6 * 0.6);
    }
    var leaping: usize = 0;
    for (0..2048) |cell| {
        const f = Swimmer.at(@intCast(cell), 2);
        try t.expect(f.radius + 0.6 * f.scale <= 3.0001);
        try t.expect(f.depth - fish.min[1] * f.scale < 0.82);
        if (f.gait[3] > 0) leaping += 1;
    }
    try t.expect(leaping > 0 and leaping < 150);
}
