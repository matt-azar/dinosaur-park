//! Recover model names and local-to-world transforms from the park's existing
//! placements. SCN1 stores meters and a yaw that turns local +Z toward +X.
const std = @import("std");
const park = @import("park");
const cells = park.map;
const Map = cells.Map;
const geo = @import("rendering/mesh.zig");
const landmarks = @import("landmarks.zig");
const Row = @import("scenery.zig").Row;
const Role = @import("../game/simulation/entities.zig").Role;
const validId = @import("content").research.validId;
const data = @import("../core/assets/model_data.zig");
const Vec = data.Vec;
const Mat4 = data.Mat4;
const Text = []const u8;

const Building = struct {
    id: Text,
    theme: ?Text = null,
    variant: u8,
    width: f32,
    height: f32,
    depth: f32,
};

const Entry = struct {
    name: Text,
    size: Vec,
    next: ?*const Entry,

    fn matches(self: *const Entry, size: Vec, tolerance: f32) bool {
        for (self.size, size) |a, b| if (!(@abs(a - b) <= tolerance)) return false;
        return true;
    }
};

// Captures use the mesh bounds. Generated parks round the same heights to
// decimal meters in building_visual.zig. A millimeter leaves the themes distinct.
const tolerance_m = 0.001;

pub const Index = struct {
    by_variant: [256]?*const Entry = @splat(null),

    /// The returned index owns its model keys in the caller's arena. The
    /// JSON bytes can be released as soon as this returns.
    pub fn parse(arena: std.mem.Allocator, json: Text) !Index {
        if (json.len == 0 or json.len > 256 * 1024) return error.InvalidBuildingIndex;
        const rows = try std.json.parseFromSliceLeaky([]const Building, arena, json, .{ .max_value_len = 64 });
        if (rows.len == 0 or rows.len > 512) return error.InvalidBuildingIndex;
        var index: Index = .{};
        const entries = try arena.alloc(Entry, rows.len);
        for (rows, entries) |b, *entry| {
            if (!validId(b.id) or b.variant != landmarks.variantId(b.id)) return error.InvalidBuildingIndex;
            const size = Vec{ b.width, b.height, b.depth };
            for (size) |v| if (!(v > 0 and v <= 256)) return error.InvalidBuildingIndex;
            const name = if (b.theme) |theme| blk: {
                if (!validId(theme)) return error.InvalidBuildingIndex;
                break :blk try std.fmt.allocPrint(arena, "buildings/{s}_{s}", .{ b.id, theme });
            } else try std.fmt.allocPrint(arena, "buildings/{s}", .{b.id});

            // Several types share the low byte of String.hash(). Reject
            // overlapping matches so the file order can never choose a mesh.
            const head = &index.by_variant[b.variant];
            var prior = head.*;
            while (prior) |other| : (prior = other.next) {
                if (std.mem.eql(u8, other.name, name) or other.matches(size, 2 * tolerance_m))
                    return error.AmbiguousBuildingIndex;
            }
            entry.* = .{ .name = name, .size = size, .next = head.* };
            head.* = entry;
        }
        return index;
    }

    fn find(self: *const Index, row: Row) ?Text {
        if (row.kind == .pad and row.variant == landmarks.construction) return null;
        var it = self.by_variant[row.variant];
        while (it) |entry| : (it = entry.next) {
            if (entry.matches(.{ row.width, row.height, row.depth }, tolerance_m)) return entry.name;
        }
        return null;
    }
};

pub fn key(index: *const Index, row: Row) ?Text {
    // ParkVisuals.TREE_KEYS puts the third silhouette in the middle.
    const names: []const Text = switch (row.kind) {
        .conifer => &.{ "environment/conifer_a", "environment/conifer_c", "environment/conifer_b" },
        .cycad => &.{ "environment/cycad_a", "environment/cycad_b" },
        // Variant 1, the removed willow, is replaced when rows load or grow
        // (`scenery.withoutWillow`); a stray one draws as the magnolia.
        .broadleaf => &.{ "environment/broadleaf_a", "environment/broadleaf_b", "environment/broadleaf_b" },
        .giant => &.{ "environment/giant_a", "environment/giant_c", "environment/giant_b" },
        .rock => &.{ "environment/rock_0", "environment/rock_1", "environment/rock_2", "environment/rock_3", "environment/rock_4", "environment/rock_scan", "environment/fallen_log", "environment/rock_boulder", "environment/rock_dark", "environment/rock_granite_a", "environment/rock_granite_b", "environment/rock_red", "environment/rock_moss_a", "environment/rock_moss_b", "environment/rock_moss_c", "environment/rock_moss_d", "environment/rock_moss_e", "environment/fallen_trunk", "environment/dry_branches" },
        .low_plant => &.{ "environment/plant_fern", "environment/plant_calathea", "environment/plant_anthurium", "environment/plant_shrub_a", "environment/plant_shrub_b", "environment/plant_shrub_c" },
        else => return index.find(row),
    };
    return if (row.variant < names.len) names[row.variant] else null;
}

pub const Placement = struct {
    position: Vec,
    yaw: f32,
    scale: Vec = @splat(1),
};

pub fn place(row: Row, model: data.Bounds) Placement {
    // Preserve the original pivot, even for an asymmetric canopy, the
    // entrance forecourt or stairs that extend below the building's lot.
    var p = Placement{ .position = .{ row.x, row.y, row.z }, .yaw = row.yaw };
    switch (row.kind) {
        .conifer, .cycad, .broadleaf, .giant, .low_plant => {
            // SCN1 already includes each tree's growth and ground offset.
            const size = Vec{ row.width, row.height, row.depth };
            for (&p.scale, size, model.min, model.max) |*scale, target, lo, hi| {
                if (hi - lo > 0.001) scale.* = target / (hi - lo);
            }
        },
        .rock => {
            // The export uses Rocks.width = 1. SCN1's approximate bounding
            // box (park_scenery.gd STONE_SIZE) has a different width per shape.
            const widths = [_]f32{ 1, 1.22, 0.43, 1.08, 0.81, 0.52, 2.2, 0.71, 0.51, 1, 0.55, 1, 0.67, 1, 0.6, 1, 1, 2.2, 1.4 };
            p.scale = @splat(row.width / widths[row.variant]);
        },
        // A building's local dimensions describe its lot, not the mesh.
        else => {},
    }
    return p;
}

pub fn vehicleKey(role: Role) ?Text {
    return switch (role) {
        .tour => "environment/tour",
        .bus => "environment/bus",
        .ranger => "environment/ranger",
        .maintenance => "environment/maintenance",
        .old_truck => "environment/old_truck",
        .security => "environment/security_cart",
        .medic => "environment/medic_buggy",
        .helicopter => "environment/helicopter",
        else => null,
    };
}

/// Vehicle._model and Medic use the fitted chassis in meters, +Z forward.
/// Keep the axle origin on the simulation's ground point, including on bridges.
pub fn vehicle(pos: Vec, yaw: f32) Placement {
    return .{ .position = pos, .yaw = yaw };
}

pub const Docked = struct { name: Text, placement: Placement };

/// ENT1 has no flight poses. Use Balloon._ready and Helicopter._pad_spot
/// at rest. Their offsets and headings are in world space even on a turned lot.
pub fn docked(row: Row, name: Text) ?Docked {
    if (row.kind != .pad or row.variant == landmarks.construction) return null;
    if (std.mem.eql(u8, name, "buildings/balloon_field")) return .{
        .name = "environment/balloon",
        .placement = .{ .position = .{ row.x, row.y + 0.2, row.z - 0.3 }, .yaw = 0 },
    };
    if (std.mem.eql(u8, name, "buildings/helipad")) return .{
        .name = "environment/helicopter",
        .placement = .{ .position = .{ row.x, row.y + 0.3, row.z }, .yaw = std.math.pi },
    };
    return null;
}

// The model pass uses the whole kit or leaves the terrain's rails in place.
const posts = [_]Text{ "environment/basic_post", "environment/tall_post" };
const panels = [_]Text{ "environment/basic_panel", "environment/tall_panel" };
const ends = [_]Text{ "environment/basic_gate_end", "environment/tall_gate_end" };
const frames = [_]Text{ "environment/basic_gate_frame", "environment/tall_gate_frame" };
const leaves = [_]Text{ "environment/gate_slide", "environment/gate_slide_high" };
const bollard = "environment/bollard";
pub const fence_keys = posts ++ panels ++ ends ++ frames ++ leaves ++ [_]Text{bollard};

const up = Vec{ 0, 1, 0 };

fn transform(x: Vec, y: Vec, z: Vec, p: Vec) Mat4 {
    return .{
        x[0], x[1], x[2], 0,
        y[0], y[1], y[2], 0,
        z[0], z[1], z[2], 0,
        p[0], p[1], p[2], 1,
    };
}

/// An edge starts at a vertex and runs along +X or +Z. Map queries allow
/// looking one edge back even at a boundary, where there is no predecessor.
const Edge = struct {
    map: *const Map,
    x: i64,
    z: i64,
    vertical: bool,

    fn along(e: Edge, n: i64) Edge {
        var other = e;
        if (e.vertical) other.z += n else other.x += n;
        return other;
    }

    fn kind(e: Edge) u8 {
        return if (e.vertical) e.map.fenceBetween(e.x - 1, e.z, e.x, e.z) else e.map.fenceBetween(e.x, e.z - 1, e.x, e.z);
    }

    fn gate(e: Edge) bool {
        return if (e.vertical) e.map.gateBetween(e.x - 1, e.z, e.x, e.z) else e.map.gateBetween(e.x, e.z - 1, e.x, e.z);
    }

    fn open(e: Edge) bool {
        const m = e.map;
        return if (e.vertical) m.open_v[@intCast(e.z * (m.n + 1) + e.x)] != 0 else m.open_h[@intCast(e.z * m.n + e.x)] != 0;
    }

    fn corner(e: Edge, leaf: bool) Vec {
        const m = e.map;
        const x = @as(f64, @floatFromInt(e.x)) * m.cellSize();
        const z = @as(f64, @floatFromInt(e.z)) * m.cellSize();
        const y = if (leaf) m.groundY(x, z) else m.cornerHeight(e.x, e.z);
        return .{ @floatCast(x), @floatCast(@max(y, m.waterY(x, z))), @floatCast(z) };
    }

    fn section(e: Edge, lift: f32, offset: f32) Mat4 {
        // ParkVisuals._panel stretches a two-meter panel along the whole
        // slope. Gates._leaf_xf keeps the sliding leaf's length fixed.
        const leaf = offset != 0;
        const a = e.corner(leaf);
        const b = e.along(1).corner(leaf);
        const span = geo.sub(b, a);
        const axis = if (leaf) geo.mul(geo.unit(span), @floatCast(e.map.cellSize() * 0.5)) else geo.mul(span, 0.5);
        const normal: Vec = if (e.vertical) .{ -1, 0, 0 } else .{ 0, 0, 1 };
        const middle = geo.mul(geo.add(a, b), 0.5);
        const pos = geo.add(middle, geo.add(geo.mul(up, lift), geo.mul(normal, offset)));
        return transform(axis, up, normal, pos);
    }

    /// MAP1 records open or shut. As in Gates._leaf, the two halves of a
    /// run slide apart and stack just beyond the ends, a layer per leaf.
    fn gateRun(first: Edge, context: anytype) !void {
        var n: i64 = 1;
        while (first.along(n).kind() != cells.FENCE_NONE and first.along(n).gate()) n += 1;
        var k: i64 = 0;
        while (k < n) : (k += 1) {
            const edge = first.along(k);
            const tall = edge.kind() == cells.FENCE_HIGH;
            const i = @intFromBool(tall);
            try context.fence(frames[i], edge.section(0, 0));
            const layer: f32 = @floatFromInt(@min(k, n - 1 - k));
            const offset = @as(f32, if (tall) 0.4 else 0.3) + 0.17 * layer;
            const stack = first.along(if (2 * k < n) -1 else n);
            if (@hasDecl(@TypeOf(context.*), "slidingGate")) {
                try context.slidingGate(leaves[i], @intCast(edge.x), @intCast(edge.z), edge.vertical, edge.section(0.04, offset), stack.section(0.04, offset));
            } else {
                const at = if (edge.open()) stack else edge;
                try context.fence(leaves[i], at.section(0.04, offset));
            }
        }
    }
};

fn bollards(m: *const Map, x: i64, z: i64, context: anytype) !void {
    // Follow adjoining bollards, otherwise lay the pair across the path.
    const across = if (m.hasBollard(x + 1, z) or m.hasBollard(x - 1, z))
        true
    else if (m.hasBollard(x, z + 1) or m.hasBollard(x, z - 1))
        false
    else blk: {
        const px = @intFromBool(m.isStaffCell(x + 1, z)) + @as(u8, @intFromBool(m.isStaffCell(x - 1, z)));
        const pz = @intFromBool(m.isStaffCell(x, z + 1)) + @as(u8, @intFromBool(m.isStaffCell(x, z - 1)));
        break :blk pz > px;
    };
    const mid = m.cellCenter(x, z);
    const axis: Vec = if (across) .{ 1.15, 0, 0 } else .{ 0, 0, -1.15 };
    for ([_]f64{ -0.25, 0.25 }) |side| {
        const step = side * m.cellSize();
        const wx = mid.x + if (across) step else 0;
        const wz = mid.z + if (across) 0 else step;
        const p = Vec{ @floatCast(wx), @floatCast(m.groundY(wx, wz) - 0.02), @floatCast(wz) };
        try context.fence(bollard, transform(axis, geo.mul(up, 1.15), geo.cross(axis, up), p));
    }
}

/// The Blender pier (tools/blender/props: 38 cm square, 1 m from its foot)
/// stretched from 20 cm under the bed to the top, and its steel collar
/// (41 cm square, origin at the top). False when the context has no
/// models: the code boxes stand in.
fn pier(context: anytype, p: Vec, bed: f32, top: f32, width: f32) !bool {
    if (!@hasDecl(@TypeOf(context.*), "placeFixed")) return false;
    const k = width / 0.38;
    const foot = bed - 0.2;
    const shaft: Mat4 = .{ k, 0, 0, 0, 0, top - foot, 0, 0, 0, 0, k, 0, p[0], foot, p[2], 1 };
    if (!try context.placeFixed("camp/fence_pier", shaft)) return false;
    const c = (width + 0.03) / 0.41;
    _ = try context.placeFixed("camp/fence_pier_collar", .{ c, 0, 0, 0, 0, 1, 0, 0, 0, 0, c, 0, p[0], top, p[2], 1 });
    return true;
}

/// Visit each corner once, including the far boundary. Adjacent panels share
/// one upright. A gate run has no posts between the sliding sections.
pub fn fences(m: *const Map, context: anytype, mesh: *geo.Mesh) !void {
    if (m.n <= 0 or m.n > 1024) return error.InvalidMapSize;
    var z: i64 = 0;
    while (z <= m.n) : (z += 1) {
        var x: i64 = 0;
        while (x <= m.n) : (x += 1) {
            if (m.hasBollard(x, z)) try bollards(m, x, z, context);
            var post = cells.FENCE_NONE;
            var end = cells.FENCE_NONE;
            var inside = false;
            var edge = Edge{ .map = m, .x = x, .z = z, .vertical = false };
            for ([_]bool{ false, true }) |vertical| {
                edge.vertical = vertical;
                const prev = edge.along(-1);
                const left = prev.kind();
                const right = edge.kind();
                post = @max(post, left, right);
                const before = left != cells.FENCE_NONE and prev.gate();
                const after = right != cells.FENCE_NONE and edge.gate();
                if (before and after) inside = true;
                if (before != after) end = @max(end, if (after) right else left);
                if (after) {
                    if (!before) try edge.gateRun(context);
                } else if (right != cells.FENCE_NONE) {
                    const tall = right == cells.FENCE_HIGH;
                    try context.fence(panels[@intFromBool(tall)], edge.section(if (tall) 0.58 else 0.60, 0));
                }
            }
            if (post == cells.FENCE_NONE or inside) continue;
            var p = edge.corner(false);
            const bed: f32 = @floatCast(m.cornerHeight(x, z));
            if (bed < p[1] - 0.05) {
                // One concrete pier per shared corner, even at a gate end.
                const width: f32 = if (post == cells.FENCE_HIGH) 0.5 else 0.38;
                const top = p[1] + 0.15;
                if (!try pier(context, p, bed, top, width)) {
                    try mesh.box(.{ p[0], (bed + top) * 0.5 - 0.10, p[2] }, .{ width, top - bed + 0.20, width }, 0, 0x99968a);
                    try mesh.box(.{ p[0], p[1] - 0.12, p[2] }, .{ width + 0.03, 0.34, width + 0.03 }, 0, 0x454f38);
                }
                p[1] = top;
            }
            const world = transform(.{ 1, 0, 0 }, up, .{ 0, 0, 1 }, p);
            try context.fence(posts[@intFromBool(post == cells.FENCE_HIGH)], world);
            if (end != cells.FENCE_NONE) try context.fence(ends[@intFromBool(end == cells.FENCE_HIGH)], world);
        }
    }
}

test {
    _ = @import("places_test.zig");
}
