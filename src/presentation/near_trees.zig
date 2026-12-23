//! Close range geometry derived once from each tree's own depth atlas.
//! A leaf spray inherits the colour of the exact painted branch it grows
//! from. All faces use the original cutout material, including shadows.
const std = @import("std");
const circle = @import("rendering/directions.zig").circle;
const data = @import("../core/assets/model_data.zig");
const Image = @import("../core/assets/png.zig").Image;
const geo = @import("rendering/mesh.zig");
const Vec = geo.Vec;
const UV = [2]f32;
const Vertex = data.Vertex;
const Allocator = std.mem.Allocator;

const Trunk = struct { radius: f32, top: f32 };
fn bole(name: []const u8) ?Trunk {
    // Radius at chest height, then the height of the first large fork
    // as a fraction of the tree. Keep forked cycads and wispy flowering
    // trees on their own painted branches.
    const trees = .{
        .{ "giant_a", 0.78, 0.78 },     .{ "giant_b", 0.93, 0.52 },   .{ "giant_c", 1.22, 0.70 },
        .{ "conifer_a", 0.165, 0.66 },  .{ "conifer_b", 0.16, 0.35 }, .{ "conifer_c", 0.14, 0.42 },
        .{ "broadleaf_a", 0.32, 0.36 },
    };
    inline for (trees) |row| if (std.mem.endsWith(u8, name, row[0])) return .{ .radius = row[1], .top = row[2] };
    return null;
}

/// The modeled trunk of a giant tree, wrapped in its own painted bark
/// (tools/trees/bark.py). It replaces the painted stem at every distance
/// but the farthest, on every preset.
const Giant = struct {
    /// Bark repeats round the trunk, and meters one repeat is tall.
    around: f32,
    tile: f32,
    /// Buttress roots, and how far they reach in trunk radii.
    roots: f32,
    reach: f32,
    /// Broad ribs up the trunk and their depth in trunk radii.
    ribs: f32,
    depth: f32,
};
fn giantTrunk(name: []const u8) ?Giant {
    const giants = .{
        .{ "giant_a", Giant{ .around = 3, .tile = 1.9, .roots = 5, .reach = 0.85, .ribs = 6, .depth = 0.025 } },
        .{ "giant_b", Giant{ .around = 2, .tile = 3.1, .roots = 7, .reach = 1.05, .ribs = 13, .depth = 0.045 } },
        .{ "giant_c", Giant{ .around = 3, .tile = 2.8, .roots = 6, .reach = 0.9, .ribs = 11, .depth = 0.05 } },
    };
    inline for (giants) |row| if (std.mem.endsWith(u8, name, row[0])) return row[1];
    return null;
}

fn f(i: usize) f32 {
    return @floatFromInt(i);
}

fn pixel(image: Image, uv: UV) *const [4]u8 {
    const x: usize = @intFromFloat(std.math.clamp(uv[0] * f(image.width), 0, f(image.width - 1)));
    const y: usize = @intFromFloat(std.math.clamp(uv[1] * f(image.height), 0, f(image.height - 1)));
    return image.pixels[(x + y * image.width) * 4 ..][0..4];
}

fn bark(image: Image) ?UV {
    // Middle two slices hold the stem. Sample an opaque interior texel
    // so that gaps in a painted root do not punch holes in the wood.
    for ([_]f32{ 0.30, 0.31, 0.29, 0.32 }) |y| {
        for ([_]f32{ 0.375, 0.625 }) |x| {
            const c = pixel(image, .{ x, y });
            if (c[3] > 245 and c[0] > c[1] and c[0] > 38) return .{ x, y };
        }
    }
    return null;
}

const Builder = struct {
    a: Allocator,
    v: std.ArrayList(Vertex) = .empty,
    idx: std.ArrayList(u32) = .empty,
    seed: u32 = 85037,
    /// Triangles drawn with a giant's bark instead of the painted atlas.
    wood: std.ArrayList(u32) = .empty,

    fn random(b: *Builder) f32 {
        b.seed = b.seed *% 1664525 +% 1013904223;
        return f(b.seed >> 8) * (1.0 / 16777216.0);
    }

    fn trunk(b: *Builder, t: Trunk, h: f32, uv: UV) !void {
        const sides: u32 = 32;
        const trunk_arc = comptime circle(sides, .divide_last);
        const flutes = comptime blk: {
            var samples: [sides]f32 = undefined;
            for (&samples, 0..) |*value, i| value.* = @sin(trunk_arc[i].angle * 3);
            break :blk samples;
        };
        const top = t.top * h;
        const foot = @min(top * 0.33, t.radius * 1.85);
        const levels = [_]f32{ -0.18, 0.04, foot * 0.33, foot, top * 0.68, top, top * 1.10 };
        for (levels, 0..) |y, row| {
            const start: u32 = @intCast(b.v.items.len);
            for (0..sides) |i| {
                const dir = trunk_arc[i];
                const ridge = @sin(dir.angle * 7 + y * 0.3 + flutes[i]);
                const flare = @max(0, 1 - y / foot);
                const root = @max(0, ridge);
                const width = (1.07 - 0.43 * y / top + 0.052 * ridge + flare * flare * (0.28 + 0.78 * root));
                const r = if (row == levels.len - 1) 0 else t.radius * width;
                const sn = dir.sin;
                const cs = dir.cos;
                const shade = (0.91 + 0.19 * ridge + b.random() * 0.07) * (1 - flare * 0.21);
                try b.v.append(b.a, .{
                    .position = .{ cs * r, y, sn * r },
                    .normal = geo.unit(.{ cs, 0.04 + 0.35 * flare, sn }),
                    .uv = uv,
                    .color = .{ shade * 1.14, shade * 1.05, shade * 0.95, 1 },
                });
                if (row == 0) continue;
                const a = start + @as(u32, @intCast(i));
                const c = start + @as(u32, @intCast((i + 1) % sides));
                try b.idx.appendSlice(b.a, &.{ a - sides, a, c, a - sides, c, c - sides });
            }
        }
    }

    /// How far a point of the bark is up a buttress root: 0 between two
    /// roots, 1 on the crest of one. Roots differ in width and reach.
    fn buttress(g: Giant, angle: f32) [2]f32 {
        const turn = angle * g.roots + 0.8 * @sin(2 * angle + 0.7) + 0.5 * @sin(3 * angle + 2.1);
        const crest = 0.5 + 0.5 * @cos(turn);
        return .{ crest * crest, 0.78 + 0.22 * @sin(2 * angle + 4.3) + 0.12 * @sin(5 * angle) };
    }

    fn surface(t: Trunk, g: Giant, top: f32, angle: f32, y: f32) Vec {
        const up = @min(y / top, 1);
        // Below the soil the foot goes straight down, so that slopes
        // never show its underside.
        const foot = @exp(-@max(0, y) / (t.radius * 1.15));
        const crest, const length = buttress(g, angle);
        const rib = @sin(g.ribs * angle + 0.55 * @sin(y * 0.8 + 2 * angle) + 0.9 * @sin(3 * angle));
        const lump = @sin(3 * angle + 0.9 * y) * @sin(0.75 * y - angle);
        const width = 1.05 - 0.43 * up + 0.16 * foot + foot * foot * crest * length * g.reach +
            g.depth * (0.75 + foot) * rib + 0.028 * lump;
        const r = t.radius * width;
        return .{ @cos(angle) * r, y, @sin(angle) * r };
    }

    /// A giant's trunk and roots in one skin, with rows crowded at the foot.
    fn sculpt(b: *Builder, t: Trunk, g: Giant, h: f32, sides: u32, rows: u32) !void {
        const top = t.top * h;
        const start: u32 = @intCast(b.v.items.len);
        const across = sides + 1;
        for (0..rows + 1) |row| {
            const last = row == rows;
            const k = if (row == 0) 0 else f(row - 1) / f(rows - 2);
            const y = if (row == 0) -0.9 else if (last) top * 1.10 else top * 1.05 * std.math.pow(f32, k, 1.9);
            for (0..across) |i| {
                const angle = f(i % sides) * std.math.tau / f(sides);
                const at = surface(t, g, top, angle, y);
                const step = 0.02;
                const around = geo.sub(surface(t, g, top, angle + step, y), surface(t, g, top, angle - step, y));
                const rise = geo.sub(surface(t, g, top, angle, y + step), surface(t, g, top, angle, y - step));
                const crest, _ = buttress(g, angle);
                const foot = @exp(-@max(0, y) / (t.radius * 1.15));
                // Shade the clefts between roots and the soil line, then the
                // stem under the crown.
                const cleft = 1 - 0.42 * foot * (1 - crest);
                const soil = 0.72 + 0.28 * @min(1, @max(0, y) / 0.5);
                const shaded = 1 - 0.3 * std.math.clamp((y / top - 0.75) * 4, 0, 1);
                const tone = 1.12 * cleft * soil * shaded;
                // Moss climbs unevenly from the damp clefts.
                const patch = 0.5 + 0.5 * @sin(4 * angle + 1.3 * y + 1.1 * @sin(7 * angle - y));
                const moss = std.math.clamp((1.25 - y / (t.radius * 1.9)) * patch * (1.1 - 0.5 * crest), 0, 0.75);
                // Follow the skin down over the roots so the bark isn't stretched.
                const v = if (row == 0) 0 else blk: {
                    const under = b.v.items[b.v.items.len - across];
                    const d = geo.sub(at, under.position);
                    break :blk under.uv[1] - @sqrt(geo.dot(d, d)) / g.tile;
                };
                try b.v.append(b.a, .{
                    .position = if (last) .{ 0, y, 0 } else at,
                    .normal = if (last) .{ 0, 1, 0 } else geo.unit(geo.cross(rise, around)),
                    .uv = .{ g.around * f(i) / f(sides), v },
                    .color = .{ tone * (1 - 0.48 * moss), tone * (1 - 0.06 * moss), tone * (1 - 0.52 * moss), 1 },
                });
                if (row == 0 or i == 0) continue;
                const c = start + @as(u32, @intCast(row * across + i));
                const a = c - 1;
                try b.wood.appendSlice(b.a, &.{ a - across, a, c, a - across, c, c - across });
            }
        }
        level(b.v.items[start..], across);
    }

    /// Line the bark up at the top, so its courses run level round the stem
    /// and only bend where the skin runs out over the roots.
    fn level(skin: []Vertex, across: usize) void {
        for (0..across) |i| {
            const top = skin[skin.len - across + i].uv[1];
            var row = i;
            while (row < skin.len) : (row += across) skin[row].uv[1] -= top;
        }
    }

    /// Short dead snags where a giant shed its lower branches.
    fn snags(b: *Builder, t: Trunk, g: Giant, h: f32) !void {
        const top = t.top * h;
        for (0..5) |i| {
            const y = top * (0.34 + 0.11 * f(i) + 0.05 * b.random());
            const angle = f(i) * 2.4 + b.random();
            const skin = surface(t, g, top, angle, y);
            const out = Vec{ @cos(angle), 0, @sin(angle) };
            const length = 0.22 + 0.34 * b.random();
            try b.limb(.{
                geo.add(skin, geo.mul(out, -0.12)),
                geo.add(geo.add(skin, geo.mul(out, length * 0.5)), .{ 0, 0.02, 0 }),
                geo.add(geo.add(skin, geo.mul(out, length)), .{ 0, 0.16 * length + 0.05, 0 }),
            }, 0.09 + 0.05 * b.random(), .{ 0, 0 }, g);
        }
    }

    // A tapered, bent limb. Use one frame through the bend so the bark
    // ridges continue around it. Ends die inside a leaf cluster or soil.
    // On a giant it wears the trunk's bark instead of one painted texel.
    fn limb(b: *Builder, points: [3]Vec, width: f32, uv: UV, giant: ?Giant) !void {
        const axis = geo.unit(geo.sub(points[2], points[0]));
        const left = geo.unit(geo.cross(axis, .{ 0, 1, 0 }));
        const up = geo.cross(left, axis);
        const sides = 6;
        const limb_arc = comptime circle(sides, .fixed_step);
        const tones = comptime blk: {
            var samples: [sides]f32 = undefined;
            for (&samples, 0..) |*value, j| value.* = 0.08 * @sin(2 * limb_arc[j].angle);
            break :blk samples;
        };
        const across: u32 = if (giant == null) sides else sides + 1;
        const faces = if (giant == null) &b.idx else &b.wood;
        var along: f32 = 0;
        for (points, [_]f32{ 1, 0.60, 0.06 }, 0..) |p, scale, row| {
            const first: u32 = @intCast(b.v.items.len);
            if (row > 0) {
                const d = geo.sub(p, points[row - 1]);
                along += @sqrt(geo.dot(d, d));
            }
            for (0..across) |column| {
                const j = column % sides;
                const n = geo.add(geo.mul(left, limb_arc[j].cos), geo.mul(up, limb_arc[j].sin));
                const tone = 0.85 + 0.22 * n[1] + tones[j];
                try b.v.append(b.a, .{
                    .position = geo.add(p, geo.mul(n, width * scale)),
                    .normal = n,
                    .uv = if (giant) |g| .{ f(column) / sides, -along / g.tile } else uv,
                    .color = .{ tone * 1.13, tone, tone * 0.89, 1 },
                });
                if (row == 0 or column == sides) continue;
                const i = first + @as(u32, @intCast(j));
                const k = first + @as(u32, @intCast((j + 1) % across));
                try faces.appendSlice(b.a, &.{ i - across, i, k, k, k - across, i - across });
            }
        }
    }

    fn roots(b: *Builder, t: Trunk, uv: UV) !void {
        for (0..6) |j| {
            const angle = (f(j) + b.random() * 0.5) * (std.math.tau / 6.0);
            const dir = Vec{ @cos(angle), 0, @sin(angle) };
            const radius = t.radius;
            try b.limb(.{
                geo.add(geo.mul(dir, radius * 0.66), .{ 0, radius * 1.71, 0 }),
                geo.add(geo.mul(dir, radius * 1.51), .{ 0, radius * 0.33, 0 }),
                geo.add(geo.mul(dir, radius * (2.4 + b.random())), .{ 0, -0.16, 0 }),
            }, radius * (0.30 + 0.19 * b.random()), uv, null);
        }
    }

    fn bough(b: *Builder, t: Trunk, top: f32, at: Vec, uv: UV, giant: ?Giant) !void {
        const y = @min(top * (0.71 + b.random() * 0.27), at[1] * 0.83);
        const start = Vec{ 0, y, 0 };
        const shift = geo.mul(.{ at[2], y - at[1], -at[0] }, 0.15);
        const bend = geo.add(geo.mul(geo.add(start, at), 0.5), shift);
        const width = @min(t.radius * 0.43, @sqrt(geo.dot(at, at) - at[1] * at[1]) * 0.096);
        try b.limb(.{ start, bend, at }, width, uv, giant);
    }

    fn leaf(b: *Builder, p: Vec, normal: Vec, uv: UV, extent: f32, tilt: f32, narrow: bool) !void {
        const sn = @sin(tilt);
        const cs = @cos(tilt);
        const ray = geo.unit(geo.add(normal, .{ cs, 0.61 - 1.25 * b.random(), sn }));
        const across = geo.unit(geo.cross(ray, .{ 0, 1, 0 }));
        const span: f32 = if (narrow) 0.13 else 0.26;
        const side = geo.mul(across, extent * span * (0.68 + 0.56 * b.random()));
        const mid = geo.add(p, geo.mul(ray, extent * 0.51));
        const n = geo.unit(geo.add(normal, .{ cs * 0.25, 0.51, sn * 0.25 }));
        const rib = geo.add(mid, geo.mul(n, extent * 0.12));
        const end = geo.add(geo.add(p, geo.mul(ray, extent)), .{ 0, -0.13 * extent, 0 });
        const tone = 1.02 + b.random() * 0.35;
        const i: u32 = @intCast(b.v.items.len);
        // Let one edge catch more light than the other. The midrib
        // arches up, tips fall away and the base stays in deep shade.
        const positions = [_]Vec{ p, geo.add(mid, side), end, geo.sub(mid, side), rib };
        for (positions, [_]f32{ 0.58, 1.11, 1.32, 0.78, 1.18 }, [_]f32{ 0, 0.5, 0, -0.5, 0 }) |position, shade, roll| {
            const k = tone * shade;
            try b.v.append(b.a, .{
                .position = position,
                .normal = geo.unit(geo.add(n, geo.mul(across, roll))),
                .uv = uv,
                .color = .{ k * (0.80 + 0.23 * shade), k, 0.85 * k, 1 },
            });
        }
        try b.idx.appendSlice(b.a, &.{ i, i + 1, i + 4, i + 1, i + 2, i + 4, i + 2, i + 3, i + 4, i + 3, i, i + 4 });
    }
};

pub const Bake = struct {
    arena: Allocator,
    name: []const u8,
    source: data.Model,
    close: ?data.Model = null,
    /// The ordinary mesh of a giant with the modeled trunk in place of the
    /// painted one. Its second surface, as in `close`, is the bark.
    body: ?data.Model = null,

    /// The painted sheets without the cells that only hold stem or root,
    /// which would stand out of the modeled trunk as flat fins.
    fn crownOnly(self: *Bake, image: Image) ![]const u32 {
        const m = self.source;
        var kept: std.ArrayList(u32) = .empty;
        var first: usize = 0;
        while (first + 6 <= m.indices.len) : (first += 6) {
            const quad = m.indices[first..][0..6];
            var low: UV = @splat(1);
            var high: UV = @splat(0);
            for (quad) |i| for (0..2) |k| {
                low[k] = @min(low[k], m.vertices[i].uv[k]);
                high[k] = @max(high[k], m.vertices[i].uv[k]);
            };
            var painted: usize = 0;
            var green: usize = 0;
            const steps = 24;
            for (0..steps * steps) |n| {
                const at = UV{ (f(n % steps) + 0.5) / steps, (f(n / steps) + 0.5) / steps };
                const c = pixel(image, .{ std.math.lerp(low[0], high[0], at[0]), std.math.lerp(low[1], high[1], at[1]) });
                if (c[3] < 107) continue;
                painted += 1;
                if (c[1] > c[0]) green += 1;
            }
            if (green * 12 > painted) try kept.appendSlice(self.arena, quad);
        }
        return kept.items;
    }

    fn joined(self: *Bake, b: *Builder) !data.Model {
        const m = self.source;
        const surfaces = try b.a.alloc(data.Surface, if (b.wood.items.len > 0) 2 else 1);
        surfaces[0] = m.surfaces[0];
        surfaces[0].count = @intCast(b.idx.items.len);
        if (surfaces.len == 2) {
            surfaces[1] = .{ .first = surfaces[0].count, .count = @intCast(b.wood.items.len) };
            try b.idx.appendSlice(b.a, b.wood.items);
        }
        return .{ .vertices = b.v.items, .indices = b.idx.items, .surfaces = surfaces, .min = m.min, .max = m.max };
    }

    pub fn build(self: *Bake, image: Image) !void {
        const m = self.source;
        if (image.width * 3 != image.height * 4 or m.surfaces.len != 1 or m.indices.len % 3 != 0) return;
        var b = Builder{ .a = self.arena };
        try b.v.appendSlice(b.a, m.vertices);
        const giant_trunk = giantTrunk(self.name);
        const sheets = if (giant_trunk != null) try self.crownOnly(image) else m.indices;
        try b.idx.appendSlice(b.a, sheets);
        const height = m.max[1] - m.min[1];
        const trunk = bole(self.name);
        const wood = if (trunk != null) bark(image) else null;
        if (giant_trunk) |g| {
            var plain = Builder{ .a = self.arena };
            try plain.v.appendSlice(b.a, m.vertices);
            try plain.idx.appendSlice(b.a, sheets);
            try plain.sculpt(trunk.?, g, height, 40, 16);
            self.body = try self.joined(&plain);
            try b.sculpt(trunk.?, g, height, 72, 30);
            try b.snags(trunk.?, g, height);
        } else if (wood) |uv| {
            try b.trunk(trunk.?, height, uv);
            try b.roots(trunk.?, uv);
        }
        const narrow = std.mem.indexOf(u8, self.name, "conifer") != null or std.mem.indexOf(u8, self.name, "cycad") != null;
        var sectors: [12]bool = @splat(false);
        const giant = height > 12;
        const length = std.math.clamp(height * 0.045, 0.105, 0.45);
        const pairs: usize = if (giant) 1570 else 1010;
        for (0..pairs * 10) |_| {
            if (b.idx.items.len >= sheets.len + pairs * 18 + 1024) break;
            const pick = @as(usize, @intFromFloat(b.random() * f(m.indices.len / 3))) * 3;
            const a = m.vertices[m.indices[pick]];
            const c = m.vertices[m.indices[pick + 1]];
            const d = m.vertices[m.indices[pick + 2]];
            const root = @sqrt(b.random());
            const u = root * b.random();
            const weights = [_]f32{ 1 - root, u, root - u };
            var uv = UV{ 0, 0 };
            var at: Vec = @splat(0);
            var n: Vec = @splat(0);
            for ([_]Vertex{ a, c, d }, weights) |v, w| {
                inline for (0..2) |j| uv[j] += v.uv[j] * w;
                at = geo.add(at, geo.mul(v.position, w));
                n = geo.add(n, geo.mul(v.normal, w));
            }
            const col = pixel(image, uv);
            if (col[3] < 219 or col[1] <= @max(col[0], col[2]) or col[1] < 42) continue;
            // Tangled sheets also carry inward normals. Orient the new
            // sprays away from the centre and favour the open crown.
            const radial = geo.unit(.{ at[0], (at[1] - height * 0.55) * 0.67, at[2] });
            n = geo.unit(geo.add(radial, geo.mul(n, if (geo.dot(n, radial) < 0) -0.54 else 0.54)));
            // Connect the scaffold to actual painted foliage, one bough
            // in each occupied sector. Spare hanging and apical shoots.
            if (wood) |stem| {
                const t = trunk.?;
                const radial2 = at[0] * at[0] + at[2] * at[2];
                if (radial2 > 5 * t.radius * t.radius and at[1] > height * 0.32 and at[1] < height * 0.90) {
                    const angle = std.math.atan2(at[0], at[2]) + std.math.pi;
                    const sector = @min(sectors.len - 1, @as(usize, @intFromFloat(angle * (f(sectors.len) / std.math.tau))));
                    if (!sectors[sector]) {
                        sectors[sector] = true;
                        try b.bough(t, height * t.top, at, stem, giant_trunk);
                    }
                }
            }
            const angle = b.random() * std.math.tau;
            const size = length * (0.53 + 0.83 * b.random());
            try b.leaf(at, n, uv, size, angle, narrow);
            try b.leaf(at, n, uv, size * 0.78, angle + 1.14, narrow);
            try b.leaf(at, n, uv, size * 0.91, angle - 1.02, narrow);
        }
        if (b.idx.items.len == sheets.len and giant_trunk == null) return;
        self.close = try self.joined(&b);
    }
};

test "close geometry stays attached to paint and leaves transparent cells empty" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var pixels: [4 * 3 * 4]u8 = @splat(0);
    const image = Image{ .width = 4, .height = 3, .pixels = &pixels };
    const v = Vertex{ .position = .{ 1, 2, 3 }, .normal = .{ 0, 1, 0 }, .uv = .{ 0.5, 0.5 } };
    var b = Bake{ .arena = arena.allocator(), .name = "test", .source = .{
        .vertices = &.{v},
        .indices = &.{ 0, 0, 0 },
        .min = @splat(0),
        .max = @splat(3),
        .surfaces = &.{.{ .first = 0, .count = 3, .alpha_mode = .MASK }},
    } };
    try b.build(image);
    try std.testing.expect(b.close == null);
    pixels[24..28].* = .{ 80, 119, 64, 255 };
    try b.build(image);
    const near = b.close.?;
    try std.testing.expect(near.indices.len > 3 and near.indices.len < 20000);
    try std.testing.expectEqual(v.position, near.vertices[1].position);
    for (near.indices) |i| try std.testing.expect(i < near.vertices.len);
}

test "tree limbs taper into the crown and leaf folds keep finite normals" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var b = Builder{ .a = arena.allocator() };
    const t = bole("environment/broadleaf_a").?;
    const tip = Vec{ 2, 3, -1 };
    const bark_uv = UV{ 0.375, 0.31 };
    try b.bough(t, 2.3, tip, bark_uv, null);
    const end = geo.sub(b.v.items[12].position, tip);
    try std.testing.expect(geo.dot(end, end) < 0.0001);
    try std.testing.expect(b.v.items[0].position[1] < tip[1]);
    try b.roots(t, bark_uv);
    const root = b.v.items.len;
    try b.leaf(tip, .{ 0, 1, 0 }, .{ 0.5, 0.1 }, 0.24, 0.0, false);
    try std.testing.expectEqual(tip, b.v.items[root].position);
    try std.testing.expect(b.v.items[root + 4].position[1] > b.v.items[root + 1].position[1]);
    for (b.v.items) |v| try std.testing.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 0.0001);
    for (b.idx.items) |i| try std.testing.expect(i < b.v.items.len);
}

test "a giant's modeled trunk closes round, stays rooted and replaces its painted stem" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    // One quad of stem and one of leaves.
    var pixels: [4 * 3 * 4]u8 = @splat(255);
    for (0..12) |i| pixels[i * 4 ..][0..4].* = if (i % 4 < 2) .{ 90, 60, 40, 255 } else .{ 60, 110, 50, 255 };
    const image = Image{ .width = 4, .height = 3, .pixels = &pixels };
    var sheet: [8]Vertex = undefined;
    for (&sheet, 0..) |*v, i| {
        const x = f(i % 4 % 2);
        const y = f(i % 4 / 2);
        const u: f32 = if (i < 4) 0 else 0.5;
        v.* = .{ .position = .{ x * 4 - 2, y * 18, 0 }, .normal = .{ 0, 0, 1 }, .uv = .{ u + x * 0.49, y } };
    }
    for ([_][]const u8{ "environment/giant_a", "environment/giant_b", "environment/giant_c" }) |name| {
        var b = Bake{ .arena = arena.allocator(), .name = name, .source = .{
            .vertices = &sheet,
            .indices = &.{ 0, 1, 2, 1, 3, 2, 4, 5, 6, 5, 7, 6 },
            .min = .{ -2, 0, -2 },
            .max = .{ 2, 18, 2 },
            .surfaces = &.{.{ .first = 0, .count = 12, .alpha_mode = .MASK }},
        } };
        try b.build(image);
        const t = bole(name).?;
        for ([_]data.Model{ b.body.?, b.close.? }) |m| {
            try std.testing.expectEqual(2, m.surfaces.len);
            try std.testing.expectEqual(m.surfaces[0].count, m.surfaces[1].first);
            try std.testing.expectEqual(m.indices.len, m.surfaces[1].first + m.surfaces[1].count);
            // Only the leafy quad is left of the painting.
            try std.testing.expectEqual(4, m.indices[0]);
            var low: f32 = 0;
            for (m.indices) |i| try std.testing.expect(i < m.vertices.len);
            for (m.vertices) |v| {
                try std.testing.expectApproxEqAbs(@as(f32, 1), geo.dot(v.normal, v.normal), 0.001);
                low = @min(low, v.position[1]);
            }
            try std.testing.expect(low < -0.5);
        }
        const g = giantTrunk(name).?;
        const first = Builder.surface(t, g, 10, 0, 1);
        const last = Builder.surface(t, g, 10, std.math.tau, 1);
        for (first, last) |x, y| try std.testing.expectApproxEqAbs(x, y, 0.001);
        // The skin faces out.
        const trunk_first = b.body.?.indices[b.body.?.surfaces[1].first];
        const v = b.body.?.vertices[trunk_first + 41 * 8];
        try std.testing.expect(v.position[0] * v.normal[0] + v.position[2] * v.normal[2] > 0);
    }
}
