//! Populate a new island's tree grid and SCN1 scenery together, by biome:
//! layered forest, open meadow, savanna, a palm fringe behind the beaches and
//! a thinning tree line on the mountains (Matt, 2026-12-21). Each cell has
//! independent random streams, so `treeRow`, a single tree planted by the
//! player, always looks the same in the same place.
const std = @import("std");
const park = @import("park");
const map = park.map;
const HeightField = @FieldType(map.Map, "field");
const scenery = @import("../../presentation/scenery.zig");
const Row = scenery.Row;
const Rng = park.rng.Rng;
const climate = @import("climate.zig");
const Climate = climate.Climate;

const Stream = enum(u64) { woodland = 0x666f72657374, gaps, stand, cover, tree, stone, trim, shape, giant, grow, carpet, low, thicket };

fn random(seed: u64, x: usize, z: usize, stream: Stream) Rng {
    return park.rng.at(seed, x, z, @backingInt(stream));
}

fn lattice(seed: u64, x: usize, z: usize, stream: Stream) f64 {
    var rng = random(seed, x, z, stream);
    return rng.float();
}

fn smooth(input: f64) f64 {
    const v = std.math.clamp(input, 0, 1);
    return v * v * (3 - 2 * v);
}

// Interpolate between seeded lattice points so adjacent cells share a
// woodland edge. The finer field breaks up the boundaries of large stands.
fn patch(seed: u64, x: usize, z: usize, comptime span: usize, stream: Stream) f64 {
    const ix = x / span;
    const iz = z / span;
    const u = smooth(@as(f64, @floatFromInt(x % span)) / span);
    const v = smooth(@as(f64, @floatFromInt(z % span)) / span);
    const top = std.math.lerp(lattice(seed, ix, iz, stream), lattice(seed, ix + 1, iz, stream), u);
    const bottom = std.math.lerp(lattice(seed, ix, iz + 1, stream), lattice(seed, ix + 1, iz + 1, stream), u);
    return std.math.lerp(top, bottom, v);
}

fn color(a: u32, b: u32, blend: f64, light: f64) u32 {
    var rgb: u32 = 0;
    inline for (.{ 16, 8, 0 }) |bits| {
        const low: f64 = @floatFromInt((a >> bits) & 255);
        const high: f64 = @floatFromInt((b >> bits) & 255);
        rgb |= @as(u32, @intFromFloat(@round(std.math.lerp(low, high, blend) * light))) << bits;
    }
    return rgb;
}

// Approximate unscaled dimensions in meters by family and silhouette,
// measured from the game's SCN1 demo capture. See ParkVisuals.TREE_KEYS.
const Family = struct { kind: scenery.Kind, tint: u32, variants: []const [3]f32 };
const families = [_]Family{
    .{ .kind = .conifer, .tint = 0x3e5d3a, .variants = &.{ .{ 4.8, 6.5, 4.3 }, .{ 1.8, 6.5, 1.8 }, .{ 4.4, 6.1, 4.45 } } },
    .{ .kind = .cycad, .tint = 0x6d8f45, .variants = &.{ .{ 3.4, 3, 3.4 }, .{ 3.74, 3.1, 2.64 } } },
    .{ .kind = .broadleaf, .tint = 0x3f7f6d, .variants = &scenery.broadleaf_sizes },
    .{ .kind = .giant, .tint = 0x1e4a48, .variants = &.{ .{ 9.2, 16, 8.9 }, .{ 8.4, 18.3, 7.9 }, .{ 4.55, 19, 4.6 } } },
};
comptime {
    std.debug.assert(families.len == @backingInt(scenery.Kind.rock));
    for (families, 0..) |family, i| {
        std.debug.assert(@backingInt(family.kind) == i);
        std.debug.assert(family.variants.len > 0 and family.variants.len - 1 <= std.math.maxInt(@FieldType(Row, "variant")));
        for (family.variants) |dimensions| {
            for (dimensions) |size| std.debug.assert(size > 0 and std.math.isFinite(size));
        }
    }
}
const stones = [_][3]f32{
    .{ 1, 0.6, 0.88 },  .{ 1.22, 0.2, 0.82 }, .{ 0.43, 1.27, 0.36 },  .{ 1.08, 0.52, 0.8 },  .{ 0.81, 0.87, 0.65 },
    // Poly Haven scans as cut by tools/polyhaven (docs/handoffs/polyhaven-rocks.md):
    // rock_07, dead_tree_trunk, boulder_01, rock_09, namaqualand_boulder_04
    // and _06, stone_01, three of rock_moss_set_01 and two of rock_moss_set_02.
    .{ 0.52, 0.44, 1 }, .{ 2.2, 0.21, 0.2 },  .{ 0.71, 0.56, 1 },     .{ 0.51, 0.23, 1 },    .{ 1, 0.75, 0.98 },
    .{ 0.55, 0.53, 1 }, .{ 1, 0.49, 0.61 },   .{ 0.67, 0.43, 1 },     .{ 1, 0.83, 0.92 },    .{ 0.6, 0.4, 1 },
    .{ 1, 0.46, 0.91 }, .{ 1, 0.67, 0.79 },
    // Dead wood: dead_tree_trunk_02 and three pieces of dry_branches_medium_01.
      .{ 2.2, 0.568, 0.574 }, .{ 1.4, 0.386, 1.32 },
};
pub const rock_shapes = stones.len;
/// New islands scatter only the Poly Haven rocks the Rocks brush offers
/// (`edit_scenery.Rock.menu`), no fallen logs (Matt, 2026-12-21). 0.5.0
/// drew from shapes 0-6.
pub const generated_shapes = [_]u8{ 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };

/// The nominal width of a rock before its silhouette stretches the mesh.
pub fn rockWidth(row: Row) f64 {
    std.debug.assert(row.kind == .rock and row.variant < stones.len);
    return row.width / stones[row.variant][0];
}

/// How wide a rock stands in the way of people and trucks. They step over
/// and drive over dry branches, whatever their size.
pub fn obstacleWidth(row: Row) f64 {
    return if (row.variant == dry_branches) 0 else rockWidth(row);
}
const dry_branches = 18;

fn place(field: HeightField, x: usize, z: usize, rng: *Rng, kind: scenery.Kind, variant: u8, rgb: u32, size: [3]f32, scale: f32) Row {
    return placeIn(field, x, z, rng, if (kind == .rock) 0.15 else 0.25, kind, variant, rgb, size, scale);
}

/// `spread` is how far from the middle of its cell the row may stand, in cells.
fn placeIn(field: HeightField, x: usize, z: usize, rng: *Rng, spread: f64, kind: scenery.Kind, variant: u8, rgb: u32, size: [3]f32, scale: f32) Row {
    const wx: f32 = @floatCast((@as(f64, @floatFromInt(x)) + 0.5 + rng.range(-spread, spread)) * field.cell);
    const wz: f32 = @floatCast((@as(f64, @floatFromInt(z)) + 0.5 + rng.range(-spread, spread)) * field.cell);
    return .{
        .kind = kind,
        .variant = variant,
        .rgb = rgb,
        .x = wx,
        .z = wz,
        .y = @floatCast(field.heightAt(wx, wz) - @as(f64, switch (kind) {
            .rock => 0,
            .low_plant => 0.02,
            else => 0.1,
        })),
        .width = size[0] * scale,
        .height = size[1] * scale,
        .depth = size[2] * scale,
        .yaw = @floatCast(rng.float() * 2 * std.math.pi),
    };
}

/// A tree the player plants. As in ParkVisuals, the tree family mix varies by
/// stand, with a separate choice of silhouette and individual growth within that family.
pub fn treeRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize, code: u8) Row {
    std.debug.assert(code == map.TREE or code == map.TREE_GIANT);
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .tree);
    const r = rng.float();
    const giant = code == map.TREE_GIANT;
    const kind: scenery.Kind = if (giant)
        .giant
    else if (r > 0.82)
        .cycad
    else if (rng.float() < 0.15 + 0.6 * patch(seed, x, z, 9, .stand))
        .broadleaf
    else
        .conifer;
    const family = families[@backingInt(kind)];
    const variant: u8 = @intCast(rng.below(family.variants.len));
    const shade = rng.float();
    const tint = color(family.tint, 0x6d8f45, shade * 0.4, 0.88 + 0.12 * shade);
    const grow: f32 = @floatCast(if (giant) 0.92 + r * 0.2 else 0.8 + r * 0.6);
    // The willow's draw stays in the stream so every other tree keeps its
    // place, turn and tint; it grows as a fig or magnolia instead.
    return scenery.withoutWillow(place(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, kind, variant, tint, family.variants[variant], grow));
}

/// Low plants in meters as rebuilt by tools/polyhaven/plants.py: fern_02,
/// calathea_orbifolia_01, anthurium_botany_01, shrub_02, shrub_03, shrub_04.
pub const low_plants = [_][3]f32{
    .{ 1.41, 0.53, 1.26 }, .{ 1.24, 0.62, 1.15 }, .{ 1.25, 0.72, 1.02 },
    .{ 1.43, 1.62, 1.64 }, .{ 1.05, 0.79, 1.22 }, .{ 1.14, 0.7, 1.19 },
};

/// A low plant the player plants. Kinds grow in loose patches of their own,
/// with a few strays between them.
pub fn lowPlantRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize) Row {
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .low);
    // Lattice noise gathers around the middle. Spread it over all the kinds.
    const spot = smooth((patch(seed, x, z, 5, .carpet) - 0.18) / 0.64);
    const patchy = @min(low_plants.len - 1, @as(usize, @intFromFloat(spot * low_plants.len)));
    const variant = if (rng.float() < 0.3) rng.below(low_plants.len) else patchy;
    const size = low_plants[variant];
    const grow = grown(&rng, 0.75, 1.45);
    const spread = grow * grown(&rng, 0.9, 1.15);
    return placeIn(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, 0.4, .low_plant, @intCast(variant), 0x5d7f45, .{ size[0] * spread, size[1] * grow, size[2] * spread }, 1);
}

/// Rocks.shape_of and Rocks.size_of are zero-based. Width grows by 40%
/// between neighboring sizes, with separate proportions for each shape.
pub fn rockRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize, shape: u8, size: u8) Row {
    std.debug.assert(shape < stones.len and size < 8);
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .stone);
    const tint = color(0xa39a88, 0xd3c4a2, 0.42 * rng.float(), 1);
    var width: f32 = 0.6;
    for (0..size) |_| width *= 1.4;
    return place(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, .rock, shape, tint, stones[shape], width);
}

/// A tree that seeded itself: its parent's kind, `size` of its full growth
/// (0 to 1) and foliage as `parched` as its ground. Always the same for its
/// cell, so it keeps its place and shape as it grows.
pub fn wildRow(seed: u64, n: usize, cell: f64, corners: []const f32, index: usize, kind: scenery.Kind, variant: u8, size: f32, parched: f32) Row {
    const x = index % n;
    const z = index / n;
    var rng = random(seed, x, z, .grow);
    const family = families[@backingInt(kind)];
    const shade = rng.float();
    const lush = color(family.tint, 0x6d8f45, shade * 0.4, 0.88 + 0.12 * shade);
    const tint = color(lush, 0xa39a52, 0.6 * parched, 1);
    const grow = grown(&rng, 0.6, 1.5);
    const spread = grow * grown(&rng, 0.85, 1.2);
    const full = family.variants[variant];
    return placeIn(.{ .n = @intCast(n), .cell = cell, .heights = corners }, x, z, &rng, 0.42, kind, variant, tint, .{ full[0] * spread, full[1] * grow, full[2] * spread }, size);
}

/// The share of the land around a place that it can keep under trees, as
/// `Map.treeFraction` counts it over 6 cells. Dampness, height and steepness
/// decide, as for a new island (`sprout`), so an ungrazed island holds about
/// as many trees as it began with.
pub fn support(seed: u64, ground: Climate, x: usize, z: usize, height: f64, slope: f64) f64 {
    if (height < sand_top or slope > 2.5) return 0;
    const line = tree_line + 7 * (patch(seed, x, z, 9, .gaps) - 0.5);
    const alpine = smooth((height - alpine_from) / (line - alpine_from));
    const thin = (1 - alpine) * (1 - 0.75 * smooth((slope - 1.2) / 1.3));
    if (!ground.known()) return 0.10 * thin;
    const at = [2]f64{ @as(f64, @floatFromInt(x)) + 0.5, @as(f64, @floatFromInt(z)) + 0.5 };
    const wood = ground.forest(at[0], at[1]);
    const dry = ground.savanna(at[0], at[1]);
    return thin * (wood_share * wood + savanna_share * dry + meadow_share * (1 - wood - dry));
}
const wood_share = 0.20;
const meadow_share = 0.08;
const savanna_share = 0.03;

const Layout = @import("terrain.zig").Layout;

fn clearing(n: usize, x: usize, z: usize) f64 {
    const dx: f64 = @floatFromInt(@max(x, n / 2) - @min(x, n / 2));
    const dz: f64 = @floatFromInt(z -| 19);
    return smooth((dx * dx + dz * dz - 16) / 105);
}

/// One plant or rock a cell may grow. Trees contend for room in order of
/// `reach`, so the tall ones stand first and the young ones fill the gaps.
const Seedling = struct {
    cell: u32,
    kind: scenery.Kind,
    variant: u8,
    /// Times the family's unscaled size: across and up.
    spread: f32,
    grow: f32,
    /// 0 lush to 1 parched foliage.
    parched: f32,
    /// Cells of ground this plant keeps from others. Two plants stand at
    /// least the sum of theirs apart. 0 for a rock.
    reach: f32,
    order: u64,

    fn before(_: void, a: Seedling, b: Seedling) bool {
        if (a.reach != b.reach) return a.reach > b.reach;
        if (a.order != b.order) return a.order < b.order;
        return a.cell < b.cell;
    }
};

const podocarp = 0;
const cypress = 1;
const araucaria = 2;
const fig = 0;
const magnolia = 2;

/// The ground a cell offers a plant.
const Site = struct {
    x: usize,
    z: usize,
    /// Meters above the water, and across the cell's corners.
    height: f64,
    slope: f64,
    /// Cells to the sea.
    sea: f64,
    forest: f64,
    savanna: f64,
    edge: f64,
};

/// Forest trees thin out from here to the tree line, in meters.
const alpine_from = 15.0;
const tree_line = 34.0;
/// Trees keep off the sand (`ground.build` ends it 0.75 m up).
const sand_top = 0.95;

fn grown(rng: *Rng, low: f64, high: f64) f32 {
    // Two draws gather most trees around the middle and leave a few very
    // small and very large ones.
    return @floatCast(low + (high - low) * 0.5 * (rng.float() + rng.float()));
}

/// What grows in a cell before plants contend for room.
fn sprout(seed: u64, n: usize, site: Site) ?Seedling {
    var rng = random(seed, site.x, site.z, .cover);
    const h = site.height;
    const draw = rng.float();
    var out: Seedling = .{
        .cell = @intCast(site.z * n + site.x),
        .kind = .rock,
        .variant = 0,
        .spread = 1,
        .grow = 1,
        .parched = 0,
        .reach = 0,
        .order = rng.next(),
    };
    if (h >= sand_top) {
        // A ragged tree line. The last trees are small, wind-pruned conifers.
        const line = tree_line + 7 * (patch(seed, site.x, site.z, 9, .gaps) - 0.5);
        const alpine = smooth((h - alpine_from) / (line - alpine_from));
        const fringe = smooth((15 - site.sea) / 6) * smooth((4 - h) / 2);
        // Old and young stands, and glades inside a wood.
        const age = patch(seed, site.x, site.z, 13, .stand);
        const glade = smooth((patch(seed, site.x, site.z, 7, .woodland) - 0.2) / 0.22);
        const thin = site.edge * (1 - alpine) * (1 - 0.75 * smooth((site.slope - 1.2) / 1.3));
        const inner = (1 - 0.8 * fringe) * thin;

        // Chances out of one draw, layer by layer.
        const canopy = inner * site.forest * glade * 0.32;
        const under = inner * site.forest * (0.10 + 0.15 * glade);
        // The edge of a wood is shrubby.
        const shrub = inner * 0.5 * site.forest * (1 - site.forest);
        const copse = smooth((patch(seed, site.x, site.z, 6, .gaps) - 0.72) / 0.12);
        const open = inner * (1 - site.forest) * (1 - site.savanna) * (0.022 + 0.22 * copse);
        const plains = inner * site.savanna * (0.012 + 0.07 * smooth((copse - 0.4) / 0.6));
        const palms = fringe * thin * (0.10 + 0.22 * smooth((age - 0.4) / 0.3));
        const pruned = site.edge * alpine * (1 - alpine) * 0.16;

        var at = draw;
        if (at < canopy) {
            out.grow = grown(&rng, 0.72 + 0.38 * age, 1.42 + 0.42 * age);
            out.spread = out.grow * grown(&rng, 0.82, 1.12);
            const wild = rng.float();
            if (rng.float() < 0.25 + 0.6 * smooth((h - 9) / 9)) {
                out.kind = .conifer;
                out.variant = if (wild < 0.5) podocarp else if (wild < 0.84) araucaria else cypress;
            } else if (wild < 0.7) {
                out.kind = .broadleaf;
                out.variant = fig;
            } else {
                // Young stands flower. Old ones close over with podocarps.
                out.kind = if (wild < 0.96 - 0.24 * age) .broadleaf else .conifer;
                out.variant = if (out.kind == .broadleaf) magnolia else podocarp;
            }
            // Uneven room, so a wood has close pairs as well as gaps.
            out.reach = (0.2 + 0.62 * out.grow) * grown(&rng, 0.55, 1.35);
            return out;
        }
        at -= canopy;
        if (at < under + shrub) {
            out.grow = grown(&rng, 0.26, 0.86);
            out.spread = out.grow * grown(&rng, 0.95, 1.35);
            const wild = rng.float();
            if (wild < 0.42) {
                out.kind = .cycad;
                out.variant = @intCast(rng.below(2));
                out.grow = @min(1, out.grow * 1.3);
                out.spread = out.grow;
            } else {
                out.kind = if (wild < 0.76) .broadleaf else .conifer;
                out.variant = if (wild < 0.5) magnolia else if (wild < 0.76) fig else podocarp;
            }
            out.reach = 0.25 + 0.4 * out.grow;
            return out;
        }
        at -= under + shrub;
        if (at < open) {
            out.grow = grown(&rng, 0.45, 1.75);
            out.spread = out.grow * grown(&rng, 0.95, 1.25);
            const wild = rng.float();
            out.kind = if (wild < 0.62) .broadleaf else if (wild < 0.84) .conifer else .cycad;
            out.variant = if (wild < 0.3) fig else if (wild < 0.62) magnolia else if (wild < 0.76) podocarp else if (wild < 0.84) cypress else @intCast(rng.below(2));
            out.parched = 0.25;
            out.reach = 0.6 + 0.75 * out.grow;
            return out;
        }
        at -= open;
        if (at < plains) {
            // Lone flat-topped figs with low scrub between them.
            out.parched = @floatCast(rng.range(0.55, 0.95));
            if (rng.float() < 0.62) {
                out.kind = .broadleaf;
                out.variant = fig;
                out.grow = grown(&rng, 0.55, 1.35);
                out.spread = out.grow * grown(&rng, 1.25, 1.7);
                out.reach = 1 + 1.1 * out.grow;
            } else {
                out.kind = if (rng.float() < 0.5) .cycad else .broadleaf;
                out.variant = if (out.kind == .cycad) @intCast(rng.below(2)) else fig;
                out.grow = grown(&rng, 0.28, 0.62);
                out.spread = out.grow * 1.3;
                out.reach = 0.9;
            }
            return out;
        }
        at -= plains;
        if (at < palms) {
            out.kind = .cycad;
            out.variant = @intCast(rng.below(2));
            out.grow = grown(&rng, 0.6, 1.95);
            out.spread = out.grow * grown(&rng, 0.8, 1.05);
            out.reach = 0.6 + 0.4 * out.grow;
            return out;
        }
        at -= palms;
        if (at < pruned) {
            out.kind = .conifer;
            out.variant = if (rng.float() < 0.6) araucaria else cypress;
            out.grow = grown(&rng, 0.28, 0.85);
            out.spread = out.grow * grown(&rng, 1.0, 1.4);
            out.parched = 0.3;
            out.reach = 0.7 + 0.5 * out.grow;
            return out;
        }
    }
    // Boulders gather on steep and high ground and on the rockier shores.
    const exposed = @max(smooth(site.slope / 1.7), smooth(h / 35), 0.5 * smooth(1 - h / 2));
    const scree = 0.06 * smooth((h - 17) / 14);
    return if (rng.float() < site.edge * (0.002 + 0.024 * exposed + scree)) out else null;
}

/// The seeded row of a plant or rock that found room.
fn settle(seed: u64, n: usize, field: HeightField, s: Seedling) Row {
    const x = s.cell % n;
    const z = s.cell / n;
    if (s.kind == .rock) {
        var rng = random(seed, x, z, .shape);
        const shape = generated_shapes[@intCast(rng.below(generated_shapes.len))];
        // The mountains shed larger blocks.
        const wx: f64 = (@as(f64, @floatFromInt(x)) + 0.5) * field.cell;
        const wz: f64 = (@as(f64, @floatFromInt(z)) + 0.5) * field.cell;
        const crag = smooth((field.heightAt(wx, wz) - 16) / 16);
        const size: u8 = @intFromFloat(@min(7, 8 * std.math.lerp(rng.float() * rng.float(), rng.float(), 0.6 * crag)));
        return rockRow(seed, n, field.cell, field.heights, s.cell, shape, size);
    }
    const family = families[@backingInt(s.kind)];
    var rng = random(seed, x, z, .grow);
    const shade = rng.float();
    const lush = color(family.tint, 0x6d8f45, shade * 0.4, 0.88 + 0.12 * shade);
    const tint = color(lush, 0xa39a52, 0.6 * s.parched, 1);
    const size = family.variants[s.variant];
    // Wider jitter than a planted tree, so no rows of cells show.
    return placeIn(field, x, z, &rng, 0.42, s.kind, s.variant, tint, .{ size[0] * s.spread, size[1] * s.grow, size[2] * s.spread }, 1);
}

/// Fill every grid slot and return caller-owned SCN1 rows in cell order.
/// `ground` is the island's climate (`climate.survey`).
pub fn generate(allocator: std.mem.Allocator, seed: u64, n: usize, cell: f64, level: f64, corners: []const f32, water: []const u8, trees: []u8, ground: Climate, layout: Layout) ![]Row {
    return generateWithin(scenery.max_rows, allocator, seed, n, cell, level, corners, water, trees, ground, layout);
}

fn generateWithin(limit: usize, allocator: std.mem.Allocator, seed: u64, n: usize, cell: f64, level: f64, corners: []const f32, water: []const u8, trees: []u8, ground: Climate, layout: Layout) ![]Row {
    if (n < 64 or n > 1024 or !(cell >= 1 and cell <= 4) or !(@abs(level) <= 128) or !ground.known() or
        corners.len != (n + 1) * (n + 1) or water.len != n * n or trees.len != n * n) return error.InvalidForestGrid;
    for (corners) |h| if (!(@abs(h) < 255)) return error.InvalidForestHeight;
    @memset(trees, 0);
    errdefer @memset(trees, 0);

    const sea = try allocator.dupe(u8, water);
    defer allocator.free(sea);
    try climate.seaOnly(allocator, sea, n);
    const shore = try allocator.alloc(f32, n * n);
    defer allocator.free(shore);
    climate.distances(sea, n, shore);

    var seedlings: std.ArrayList(Seedling) = .empty;
    defer seedlings.deinit(allocator);
    for (water, 0..) |wet, i| {
        if (wet != 0) continue;
        const x = i % n;
        const z = i / n;
        const a = z * (n + 1) + x;
        const b = a + n + 1;
        const lo = @min(corners[a], corners[a + 1], corners[b], corners[b + 1]);
        const slope = @max(corners[a], corners[a + 1], corners[b], corners[b + 1]) - lo;
        if (lo <= level or slope > 4) continue;
        // A leveled layout keeps a gently feathered clearing inland from the
        // southern landing for scripted buildings. On a new island the trees
        // grow to the shore there as everywhere else (Matt, 2026-12-13).
        const edge = if (layout.levels()) clearing(n, x, z) else 1;
        if (edge == 0) continue;
        const at = [2]f64{ @as(f64, @floatFromInt(x)) + 0.5, @as(f64, @floatFromInt(z)) + 0.5 };
        const found = sprout(seed, n, .{
            .x = x,
            .z = z,
            .height = (@as(f64, corners[a]) + corners[a + 1] + corners[b] + corners[b + 1]) * 0.25 - level,
            .slope = slope,
            .sea = shore[i],
            .forest = ground.forest(at[0], at[1]),
            .savanna = ground.savanna(at[0], at[1]),
            .edge = edge,
        }) orelse continue;
        // Only boulders cling to a cliff.
        if (found.kind != .rock and slope > 2.5) continue;
        try seedlings.append(allocator, found);
    }

    const count = try contend(allocator, seed, n, seedlings.items, trees);
    const field: HeightField = .{ .n = @intCast(n), .cell = cell, .heights = corners };
    const rows = try allocator.alloc(Row, @min(count, limit));
    // If a very large island exceeds SCN1, choose evenly across the
    // full island so the final rows of the map are never cut off wholesale.
    var trim = random(seed, n, 0, .trim);
    var used: usize = 0;
    for (seedlings.items[0..count], 0..) |s, k| {
        const remaining = rows.len - used;
        const left = count - k;
        if (left > remaining and trim.below(left) >= remaining) {
            trees[s.cell] = 0;
            continue;
        }
        rows[used] = settle(seed, n, field, s);
        used += 1;
    }
    std.debug.assert(used == rows.len);
    return rows;
}

/// About how many low plants a new island starts with at most. Every one of
/// them costs frame rate (docs/handoffs/low-plants.md), so a large island
/// spreads the same number thinner instead of growing more.
const undergrowth_most = 2400;

/// The rows of a new island with low plants after them, in cell order. They
/// gather in thickets, mostly in and along the woods, and keep off sand,
/// cliffs and rocks.
pub fn undergrowth(allocator: std.mem.Allocator, rows: []const Row, seed: u64, n: usize, cell: f64, level: f64, corners: []const f32, water: []const u8, ground: Climate) ![]Row {
    const Spot = struct { cell: u32, chance: f32 };
    var spots: std.ArrayList(Spot) = .empty;
    defer spots.deinit(allocator);
    const rock = try allocator.alloc(bool, n * n);
    defer allocator.free(rock);
    @memset(rock, false);
    for (rows) |row| if (row.kind == .rock) {
        rock[@as(usize, @intFromFloat(row.z / cell)) * n + @as(usize, @intFromFloat(row.x / cell))] = true;
    };
    var expected: f64 = 0;
    for (water, rock, 0..) |wet, stone, i| {
        if (wet != 0 or stone) continue;
        const x = i % n;
        const z = i / n;
        const thicket = smooth((patch(seed, x, z, 6, .thicket) - 0.58) / 0.16);
        if (thicket == 0) continue;
        const a = z * (n + 1) + x;
        const around = [_]f32{ corners[a], corners[a + 1], corners[a + n + 1], corners[a + n + 2] };
        const low = std.mem.min(f32, &around);
        const slope = std.mem.max(f32, &around) - low;
        const height = low - level;
        if (height < sand_top or slope > 1.5) continue;
        const at = [2]f64{ @as(f64, @floatFromInt(x)) + 0.5, @as(f64, @floatFromInt(z)) + 0.5 };
        const wood = ground.forest(at[0], at[1]);
        const dry = ground.savanna(at[0], at[1]);
        const alpine = smooth((height - alpine_from) / (tree_line - alpine_from));
        const chance = thicket * (1 - alpine) * (0.30 * wood + 0.03 * dry + 0.12 * @max(0, 1 - wood - dry));
        if (chance <= 0) continue;
        try spots.append(allocator, .{ .cell = @intCast(i), .chance = @floatCast(chance) });
        expected += chance;
    }
    const share = @min(1, undergrowth_most / @max(1, expected));
    var out: std.ArrayList(Row) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(allocator, rows);
    for (spots.items) |spot| {
        if (out.items.len >= scenery.max_rows) break;
        var rng = random(seed, spot.cell % n, spot.cell / n, .thicket);
        _ = rng.float(); // the lattice point's own draw
        if (rng.float() < spot.chance * share) try out.append(allocator, lowPlantRow(seed, n, cell, corners, spot.cell));
    }
    return out.toOwnedSlice(allocator);
}

/// Give the seedlings room, tallest first. The ones that found it move to
/// the front in cell order, their trees in the grid. Returns how many.
fn contend(allocator: std.mem.Allocator, seed: u64, n: usize, seedlings: []Seedling, trees: []u8) !usize {
    const none = std.math.maxInt(u32);
    const taken = try allocator.alloc(u32, n * n);
    defer allocator.free(taken);
    @memset(taken, none);
    // Matt (2026-12-10) kept the share of giant trees: 1.2% of the trees.
    for (seedlings) |*s| {
        if (s.kind == .rock or s.kind == .cycad or s.grow < 0.9 or s.parched > 0) continue;
        if (lattice(seed, s.cell % n, s.cell / n, .giant) >= 0.026) continue;
        var rng = random(seed, s.cell % n, s.cell / n, .giant);
        _ = rng.float();
        s.kind = .giant;
        s.variant = @intCast(rng.below(families[@backingInt(scenery.Kind.giant)].variants.len));
        s.grow = grown(&rng, 0.72, 1.3);
        s.spread = s.grow;
        s.reach = 2;
    }
    std.mem.sort(Seedling, seedlings, {}, Seedling.before);
    var kept: usize = 0;
    for (seedlings) |s| {
        const x = s.cell % n;
        const z = s.cell / n;
        if (s.kind != .rock) {
            // No two plants reach further than 5 cells together.
            const blocked = blocked: for (z -| 5..@min(n, z + 6)) |j| {
                for (x -| 5..@min(n, x + 6)) |i| {
                    const other = taken[j * n + i];
                    if (other == none) continue;
                    const dx = @as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(x));
                    const dz = @as(f32, @floatFromInt(j)) - @as(f32, @floatFromInt(z));
                    const apart = s.reach + seedlings[other].reach;
                    if (dx * dx + dz * dz < apart * apart) break :blocked true;
                }
            } else false;
            if (blocked) continue;
            taken[s.cell] = @intCast(kept);
            trees[s.cell] = if (s.kind == .giant) map.TREE_GIANT else map.TREE;
        }
        // Behind every seedling still to be read, so nothing is lost.
        seedlings[kept] = s;
        kept += 1;
    }
    std.mem.sort(Seedling, seedlings[0..kept], {}, struct {
        fn inCellOrder(_: void, a: Seedling, b: Seedling) bool {
            return a.cell < b.cell;
        }
    }.inCellOrder);
    return kept;
}

const t = std.testing;

/// `generate` on the climate its own ground gives it, as a new island does.
fn regrow(allocator: std.mem.Allocator, seed: u64, n: usize, level: f64, corners: []const f32, water: []const u8, trees: []u8, layout: Layout) ![]Row {
    const samples = try climate.survey(t.allocator, seed, n, level, corners, water);
    defer t.allocator.free(samples);
    return generate(allocator, seed, n, 2, level, corners, water, trees, try .read(samples, n), layout);
}

test "a new island's low plants keep off rocks, sand and water, and a large one stays sparse" {
    var count: [2]usize = undefined;
    for (&count, [_]usize{ 128, 512 }) |*got, n| {
        const corners = try t.allocator.alloc(f32, (n + 1) * (n + 1));
        defer t.allocator.free(corners);
        for (corners, 0..) |*h, i| h.* = if (i / (n + 1) < 8) 0.5 else 3;
        const water = try t.allocator.alloc(u8, n * n);
        defer t.allocator.free(water);
        for (water, 0..) |*w, i| w.* = @intFromBool(i % n < 4);
        const samples = try climate.survey(t.allocator, 7, n, 0, corners, water);
        defer t.allocator.free(samples);
        const rock = rockRow(7, n, 2, corners, 40 * n + 40, 5, 0);
        const rows = try undergrowth(t.allocator, &.{rock}, 7, n, 2, 0, corners, water, try .read(samples, n));
        defer t.allocator.free(rows);
        const again = try undergrowth(t.allocator, &.{rock}, 7, n, 2, 0, corners, water, try .read(samples, n));
        defer t.allocator.free(again);
        try t.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(again));
        try t.expectEqual(rock, rows[0]);
        for (rows[1..]) |row| {
            const x: usize = @intFromFloat(row.x / 2);
            const z: usize = @intFromFloat(row.z / 2);
            try t.expect(row.kind == .low_plant and z >= 8 and x >= 4 and !(x == 40 and z == 40));
        }
        got.* = rows.len - 1;
    }
    try t.expect(count[0] > 100 and count[1] < undergrowth_most * 11 / 10);
}

test "low plants cover every kind over an island and gather by kind" {
    const n = 64;
    const corners: [(n + 1) * (n + 1)]f32 = @splat(2);
    var count: [low_plants.len]usize = @splat(0);
    var alike: usize = 0;
    var last: ?u8 = null;
    for (0..n * n) |i| {
        const row = lowPlantRow(12345, n, 2, &corners, i);
        try t.expectEqual(row, lowPlantRow(12345, n, 2, &corners, i));
        try t.expect(row.x >= 0.19 + 2 * @as(f32, @floatFromInt(i % n)) and row.z >= 0.19 + 2 * @as(f32, @floatFromInt(i / n)));
        count[row.variant] += 1;
        if (i % n != 0 and last == row.variant) alike += 1;
        last = row.variant;
    }
    for (count) |k| try t.expect(k > n * n / 25);
    // Independent draws would match their neighbor about a sixth of the time.
    try t.expect(alike > n * n / 3);
}

test "giant tree planting gives new sites a seeded mix of araucaria, sequoia and redwood" {
    const edit = @import("../edit_scenery.zig");
    const places = @import("../../presentation/places.zig");
    const n = 64;
    const seed = 314159;
    var grid = try @import("../world_grid.zig").Grid.init(t.allocator, n, 2, 0);
    defer grid.deinit();
    @memset(grid.heights, 2);
    var changes: [n * n]edit.Change = @splat(.{});
    // Legal, distinct planting sites spaced three cells apart. Reusing
    // one site is deliberately repeatable and cannot measure the mix.
    for (0..21) |z| for (0..21) |x| {
        try edit.apply(&grid, &changes, .giant_tree, 3 * x + 1, 3 * z + 1, 1, 1, 0, 0);
    };
    const m = &park.world.get().map;
    defer park.world.shutdown();
    const data = try grid.bake(t.allocator, m);
    defer t.allocator.free(data);
    const planted = try edit.rebuild(t.allocator, &grid, &changes, seed, &.{}, m, m, &.{}, null);
    defer t.allocator.free(planted);
    try t.expectEqual(21 * 21, planted.len);
    const models = [_][]const u8{ "environment/giant_a", "environment/giant_c", "environment/giant_b" };
    var counts: [models.len]usize = @splat(0);
    var different: usize = 0;
    for (planted) |row| {
        try t.expectEqual(.giant, row.kind);
        try t.expect(row.variant < models.len);
        try t.expectEqualStrings(models[row.variant], places.key(&.{}, row).?);
        counts[row.variant] += 1;
        const cell = m.cellOf(row.x, row.z);
        const i = m.index(cell.x, cell.z);
        try t.expectEqual(row, treeRow(seed, n, 2, grid.heights, i, map.TREE_GIANT));
        if (row.variant != treeRow(seed + 1, n, 2, grid.heights, i, map.TREE_GIANT).variant) different += 1;
    }
    for (counts) |count| try t.expect(count > planted.len / 4 and count < planted.len * 5 / 12);
    try t.expect(different > planted.len / 2);
}

test "each generated placement is deterministic, grounded and backed by its own cell" {
    const n = 128;
    var corners: [(n + 1) * (n + 1)]f32 = undefined;
    for (&corners, 0..) |*h, i| h.* = if (i % 2 == 0) 1.2 else 2.3;
    const land: [n * n]u8 = @splat(0);
    var trees: [n * n]u8 = @splat(255);
    var again: [n * n]u8 = undefined;
    const seed = 12345;
    const rows = try regrow(t.allocator, seed, n, 0, &corners, &land, &trees, .generated);
    defer t.allocator.free(rows);
    const copy = try regrow(t.allocator, seed, n, 0, &corners, &land, &again, .generated);
    defer t.allocator.free(copy);
    try t.expectEqualSlices(u8, &trees, &again);
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(copy));
    const bytes = try scenery.Scenery.encode(t.allocator, rows);
    defer t.allocator.free(bytes);
    var decoded = try scenery.Scenery.init(t.allocator, bytes);
    defer decoded.deinit();
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(decoded.rows));
    const field: HeightField = .{ .cell = 2, .heights = &corners, .n = n };
    var prior: ?usize = null;
    var kinds: [5]usize = @splat(0);
    var adjoining: usize = 0;
    for (rows) |r| {
        const x: usize = @intFromFloat(r.x / 2);
        const z: usize = @intFromFloat(r.z / 2);
        const i = z * n + x;
        if (prior) |p| try t.expect(i > p);
        prior = i;
        kinds[@backingInt(r.kind)] += 1;
        const y = field.heightAt(r.x, r.z);
        if (r.kind == .rock) {
            try t.expectEqual(0, trees[i]);
            try t.expectApproxEqAbs(y, @as(f64, r.y), 1e-5);
            continue;
        }
        try t.expectApproxEqAbs(y - 0.1, @as(f64, r.y), 1e-5);
        try t.expectEqual(if (r.kind == .giant) map.TREE_GIANT else map.TREE, trees[i]);
        if (x > 0 and trees[i - 1] != 0) adjoining += 1;
        if (r.kind == .giant) {
            for (z -| 2..@min(n, z + 3)) |b| {
                for (x -| 2..@min(n, x + 3)) |a| {
                    if (a != x or b != z) try t.expect(trees[b * n + a] != map.TREE_GIANT);
                }
            }
        }
    }
    for (kinds) |count| try t.expect(count != 0);
    const planted = n * n - std.mem.countScalar(u8, &trees, 0);
    try t.expectEqual(rows.len, planted + kinds[4]);
    try t.expect(planted > n * n / 20 and planted < n * n / 4);
    // Trees gather in stands: blocks of 8 cells hold far more pairs than an
    // even scatter would. Inside a stand they keep apart, so an adjacent cell
    // is no likelier to hold one than an arbitrary cell.
    const blocks = n / 8;
    var stands: [blocks * blocks]usize = @splat(0);
    for (trees, 0..) |code, i| stands[(i / n / 8) * blocks + i % n / 8] += @intFromBool(code != 0);
    var pairs: usize = 0;
    for (stands) |count| pairs += count * count;
    try t.expect(pairs * stands.len * 2 > 3 * planted * planted);
    try t.expect(adjoining * (n * n) < planted * planted);
    var failure = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = 0 });
    try t.expectError(error.OutOfMemory, regrow(failure.allocator(), seed, n, 0, &corners, &land, &again, .generated));
    try t.expectEqual(again.len, std.mem.countScalar(u8, &again, 0));
    const other = try regrow(t.allocator, seed + 1, n, 0, &corners, &land, &again, .generated);
    defer t.allocator.free(other);
    try t.expect(!std.mem.eql(u8, &trees, &again));
}

test "woods hold trees of every height, savannas a few, and crowded trees make way" {
    const n = 256;
    const corners = try t.allocator.alloc(f32, (n + 1) * (n + 1));
    defer t.allocator.free(corners);
    @memset(corners, 6);
    const water = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(water);
    @memset(water, 0);
    const trees = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(trees);
    const samples = try climate.survey(t.allocator, 7, n, 0, corners, water);
    defer t.allocator.free(samples);
    const ground = try Climate.read(samples, n);
    const rows = try generate(t.allocator, 7, n, 2, 0, corners, water, trees, ground, .generated);
    defer t.allocator.free(rows);
    var cells = [2]f64{ 0, 0 };
    for (0..n * n) |i| {
        const at = [2]f64{ @floatFromInt(i % n), @floatFromInt(i / n) };
        if (ground.forest(at[0], at[1]) == 1) cells[0] += 1;
        if (ground.savanna(at[0], at[1]) == 1) cells[1] += 1;
    }
    var stand = [2]f64{ 0, 0 };
    // Forest trees under 4 m, 4 to 8 m and over 8 m.
    var heights = [3]f64{ 0, 0, 0 };
    for (rows) |r| {
        if (r.kind == .rock) continue;
        const at = [2]f64{ r.x / 2, r.z / 2 };
        if (ground.savanna(at[0], at[1]) == 1) stand[1] += 1;
        if (ground.forest(at[0], at[1]) != 1) continue;
        stand[0] += 1;
        heights[if (r.height < 4) 0 else if (r.height < 8) 1 else 2] += 1;
    }
    const wood = stand[0] / cells[0];
    const plain = stand[1] / cells[1];
    try t.expect(wood > 0.10 and wood < 0.22);
    try t.expect(plain > 0.004 and plain < 0.04);
    for (heights) |count| try t.expect(count > 0.15 * stand[0]);
}

test "only a leveled layout keeps a clearing at the landing" {
    const n = 128;
    var corners: [(n + 1) * (n + 1)]f32 = undefined;
    for (&corners, 0..) |*h, i| h.* = if (i % 2 == 0) 1.2 else 2.3;
    const land: [n * n]u8 = @splat(0);
    var trees: [n * n]u8 = undefined;
    for ([_]Layout{ .leveled, .generated }) |layout| {
        const rows = try regrow(t.allocator, 12345, n, 0, &corners, &land, &trees, layout);
        defer t.allocator.free(rows);
        var near: usize = 0;
        for (rows) |r| {
            const x: usize = @intFromFloat(r.x / 2);
            const z: usize = @intFromFloat(r.z / 2);
            if (z > 19 or x + 10 < n / 2 or x > n / 2 + 10) continue;
            near += 1;
            if (layout.levels()) try t.expect(x < n / 2 - 4 or x > n / 2 + 4);
        }
        if (layout == .generated) try t.expect(near > 10);
    }
}

test "exclude water and steep slopes and keep mountain tops bare of trees" {
    const n = 64;
    var heights: [(n + 1) * (n + 1)]f32 = @splat(4);
    var water: [n * n]u8 = @splat(1);
    var trees: [n * n]u8 = undefined;
    for (0..4) |mode| {
        switch (mode) {
            0 => {},
            1 => {
                @memset(&water, 0);
                @memset(&heights, 1);
            },
            2 => for (&heights, 0..) |*h, i| {
                h.* = if (i % 2 == 0) 4 else 10;
            },
            3 => @memset(&heights, 48),
            else => unreachable,
        }
        const rows = try regrow(t.allocator, 17, n, 2, &heights, &water, &trees, .generated);
        defer t.allocator.free(rows);
        if (mode != 3) try t.expectEqual(0, rows.len);
        try t.expectEqual(trees.len, std.mem.countScalar(u8, &trees, 0));
    }
    try t.expectError(error.InvalidForestGrid, generate(t.allocator, 1, n, 2, 0, &heights, &water, trees[0..99], .{ .side = 17 }, .generated));
    heights[0] = std.math.nan(f32);
    try t.expectError(error.InvalidForestHeight, generate(t.allocator, 1, n, 2, 0, &heights, &water, &trees, .{ .side = 17 }, .generated));
}

test "a full SCN1 allocation covers even the final rows of a large island" {
    const n = 256;
    const limit = 4096;
    const corners = try t.allocator.alloc(f32, (n + 1) * (n + 1));
    defer t.allocator.free(corners);
    // Rough ground adds rocks between the stands.
    for (corners, 0..) |*h, i| h.* = if (i % 2 == 0) 2 else 3.1;
    const water = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(water);
    @memset(water, 0);
    const trees = try t.allocator.alloc(u8, n * n);
    defer t.allocator.free(trees);
    const samples = try climate.survey(t.allocator, 12345, n, 0, corners, water);
    defer t.allocator.free(samples);
    const ground = try Climate.read(samples, n);
    const all = try generate(t.allocator, 12345, n, 2, 0, corners, water, trees, ground, .generated);
    defer t.allocator.free(all);
    // The largest island grows some 16 times as much and stays within SCN1.
    try t.expect(all.len > limit and all.len * 16 < scenery.max_rows);
    // Trimmed to fewer rows, the choice still runs to the last grid rows.
    const rows = try generateWithin(limit, t.allocator, 12345, n, 2, 0, corners, water, trees, ground, .generated);
    defer t.allocator.free(rows);
    try t.expectEqual(limit, rows.len);
    try t.expect(rows[rows.len - 1].z > 2 * (n - 8));
    var total: usize = 0;
    for (trees) |code| {
        try t.expect(code <= map.TREE_GIANT);
        total += @intFromBool(code != 0);
    }
    for (rows) |row| total += @intFromBool(row.kind == .rock);
    try t.expectEqual(rows.len, total);
}
