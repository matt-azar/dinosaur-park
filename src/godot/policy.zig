//! 0.3.1 drawing policy constants, model group classification, and per-frame
//! kind counters shared between the Godot host bridge (src/godot/gpu.zig) and
//! ParkHost exports (src/godot.zig).
const std = @import("std");
const data = @import("../core/assets/model_data.zig");
const level_count = @import("../presentation/rendering/model_gpu.zig").level_count;

/// Render distance tiers in meters (Short, Normal, Far, Very far).
/// 0.3.1 `Settings.VIEW_M`, except Normal (380 m there): Medium sits between
/// Low and High (Matt, 2026-12-19, performance audit choice 3).
pub const VIEW_M = [4]f32{ 240.0, 320.0, 560.0, 850.0 };

/// Screen-space mesh LOD pixel error threshold (0.3.1 `Settings.lod_pixels`).
/// Medium is 2.0 (1.5 in 0.3.1), between Low and High (Matt, 2026-12-19).
pub const LOD_PIXELS = [4]f32{ 3.0, 2.0, 1.0, 0.75 };

/// Max distance for fence shadow casting (0.3.1 `ParkVisuals.FENCE_SHADOW_REACH`).
pub const FENCE_SHADOW_REACH = [4]f32{ 0.0, 50.0, 130.0, 1.0e9 };

/// Full-detail fence radius (0.3.1 `ParkVisuals.FENCE_FULL_R`).
pub const FENCE_FULL_R = [4]f32{ 12.0, 24.0, 34.0, 50.0 };

/// Building full-detail radius at BASE_FOV (0.3.1 `BuildingDraw.NEAR_R`).
/// Medium is 45 m (60 m in 0.3.1), between Low and High (Matt, 2026-12-19).
pub const NEAR_R = [4]f32{ 30.0, 45.0, 80.0, 110.0 };

/// Directional shadow reach in orbit view (0.3.1 `main._apply_shadows`).
pub const SHADOW_ORBIT = [4]f32{ 110.0, 110.0, 170.0, 260.0 };

/// Directional shadow reach in walk/first-person view (0.3.1 `main._apply_shadows`).
pub const SHADOW_WALK = [4]f32{ 50.0, 50.0, 70.0, 90.0 };

/// 0.3.1's farthest orbit zoom (`CameraRig`, `_want_distance` up to 260 m).
pub const ORBIT_MAX: f32 = 260.0;

/// Extra reach past people's draw distance (0.3.1 `ParkSim.DRAW_MARGIN`).
pub const PERSON_MARGIN: f32 = 20.0;

/// How far people are drawn from the camera: 0.3.1 `ParkSim.draw_frame`
/// (`view_distance() * 0.6 + DRAW_MARGIN`).
pub fn personReach(vd: f32) f32 {
    return vd * 0.6 + PERSON_MARGIN;
}

/// The point draw distances are measured from. 0.3.1 measured every
/// visibility range from the camera, so zooming out sheds what is drawn.
/// Past 0.3.1's farthest zoom the ranges stay where that zoom put them, on
/// the same line of sight, so the far zoom costs what the 260 m view costs.
pub fn rangeEye(eye: [3]f32, focus: [3]f32, walking: bool) [3]f32 {
    if (walking) return eye;
    const d = [3]f32{ eye[0] - focus[0], eye[1] - focus[1], eye[2] - focus[2] };
    const len = @sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    if (len <= ORBIT_MAX) return eye;
    const k = ORBIT_MAX / len;
    return .{ focus[0] + d[0] * k, focus[1] + d[1] * k, focus[2] + d[2] * k };
}

test "draw ranges are measured from the camera up to 0.3.1's farthest zoom" {
    const focus = [3]f32{ 10, 5, 20 };
    const near = [3]f32{ 10, 105, 20 };
    try std.testing.expectEqual(near, rangeEye(near, focus, false));
    const far = rangeEye(.{ 10, 605, 20 }, focus, false);
    try std.testing.expectApproxEqAbs(@as(f32, 265), far[1], 0.01);
    try std.testing.expectEqual([3]f32{ 10, 605, 20 }, rangeEye(.{ 10, 605, 20 }, focus, true));
    try std.testing.expectApproxEqAbs(@as(f32, 212), personReach(320), 0.01);
}

/// Reference vertical FOV for NEAR_R scaling (0.3.1 `BuildingDraw.BASE_FOV`).
pub const BASE_FOV: f32 = 60.0;

/// Game-seconds the reserve night takes to deepen and lift (0.3.1 `main.NIGHT_FADE`).
pub const NIGHT_FADE: f32 = 30.0;

/// Static terrain chunk size in meters along X and Z.
pub const CHUNK_SIZE: f32 = 64.0;

/// Triangles spanning more than this in XZ go into an unbounded chunk.
pub const UNBOUNDED_SPAN: f32 = 96.0;

/// Ground cover reach by the Clutter setting, from the camera's
/// `graphics[1]` (0.3.1 `Settings.clutter_distance()`). Off draws none.
pub const CLUTTER_DIST = [4]f32{ 0.0, 45.0, 70.0, 100.0 };

pub fn clutterDistance(clutter: f32) f32 {
    return CLUTTER_DIST[@intFromFloat(std.math.clamp(@round(clutter), 0.0, 3.0))];
}

pub fn viewDistance(view_range: u8) f32 {
    return VIEW_M[@min(view_range, 3)];
}

pub fn lodPixels(quality: u8) f32 {
    return LOD_PIXELS[@min(quality, 3)];
}

pub fn fenceShadowReach(shadow: u8) f32 {
    return FENCE_SHADOW_REACH[@min(shadow, 3)];
}

pub fn fenceFullR(quality: u8) f32 {
    return FENCE_FULL_R[@min(quality, 3)];
}

pub fn nearR(quality: u8, fov_deg: f32) f32 {
    const q = @min(quality, 3);
    const fov = @max(20.0, fov_deg);
    return NEAR_R[q] * (BASE_FOV / fov);
}

pub fn shadowMax(shadow: u8, walking: bool) f32 {
    const s = @min(shadow, 3);
    return if (walking) SHADOW_WALK[s] else SHADOW_ORBIT[s];
}

/// Tree billboard handoff distance (0.3.1 `ParkVisuals.set_tree_distance`).
pub fn treeLodDist(vd: f32) f32 {
    return std.math.clamp(vd * 0.45, 130.0, 400.0);
}

pub fn smoothstep(edge0: f32, edge1: f32, x: f32) f32 {
    const span = edge1 - edge0;
    if (span == 0) return if (x >= edge1) 1.0 else 0.0;
    const t = std.math.clamp((x - edge0) / span, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

/// Twilight factor across the day wrap (0.3.1 `main.night_at`).
pub fn nightAt(phase: f32) f32 {
    const t = phase - @floor(phase);
    return std.math.clamp(1.0 - smoothstep(0.005, 0.022, t) + smoothstep(0.978, 0.995, t), 0.0, 1.0);
}

/// Deep night ramp for a reserve night (0.3.1 `main._update_sky`).
pub fn deepNight(night_left: f32, night_length: f32) f32 {
    if (night_left <= 0 or night_length <= 0) return 0.0;
    return smoothstep(0.0, NIGHT_FADE, night_length - night_left) * smoothstep(0.0, NIGHT_FADE, night_left);
}

/// Model group role for drawing policy and kind reporting.
pub const Role = enum(u8) {
    terrain,
    building,
    fence,
    road_bridge,
    tree,
    flora,
    scenery,
    creature,
    person,
    vehicle,
    litter,
    effect,
    interior,
    office,
};

/// Metadata derived from a `models.Library` entry for one `gpu.Group`.
pub const GroupMeta = struct {
    role: Role = .scenery,
    tree_index: ?u8 = null,
    /// 0 = non-world (creature/person/foliage/effect), 1 = world, 2 = architecture, 3 = interior.
    world_mode: u8 = 1,
    /// Bounding sphere radius in local model space.
    extent: f32 = 1.0,
    /// The simplifier's error of each mesh level (0 for the full mesh and
    /// for levels the model does not have), as `models.Asset.level_error_m`.
    level_error_m: [level_count]f32 = @splat(0),
};

/// Exact block order of `assets/environment/forest_views.png` (`tools/landscape/forest.py` KEYS).
/// The weeping willow (broadleaf_c) was removed on 2026-12-20.
/// Matches 0.3.1 `ParkVisuals.TREE_KEYS` and `tools/landscape/forest.py`.
pub const tree_keys = [_][]const u8{
    "environment/conifer_a", // 0
    "environment/conifer_c", // 1
    "environment/conifer_b", // 2
    "environment/cycad_a", // 3
    "environment/cycad_b", // 4
    "environment/broadleaf_a", // 5
    "environment/broadleaf_b", // 6
    "environment/giant_a", // 7
    "environment/giant_c", // 8
    "environment/giant_b", // 9
};

pub const merged_tree_kinds: u8 = 7;

pub fn treeIndex(key: []const u8) ?u8 {
    for (tree_keys, 0..) |name, i| {
        if (std.mem.eql(u8, key, name)) return @intCast(i);
    }
    return null;
}

fn isFenceKey(name: []const u8) bool {
    const fences = [_][]const u8{
        "basic_post",       "tall_post",
        "basic_panel",      "tall_panel",
        "basic_gate_end",   "tall_gate_end",
        "basic_gate_frame", "tall_gate_frame",
        "gate_slide",       "gate_slide_high",
        "bollard",
    };
    for (fences) |f| {
        if (std.mem.eql(u8, name, f)) return true;
    }
    return false;
}

fn isVehicleKey(name: []const u8) bool {
    const vehicles = [_][]const u8{
        "tour",        "bus",        "ranger",
        "maintenance", "old_truck",  "security_cart",
        "medic_buggy", "helicopter", "balloon",
    };
    for (vehicles) |v| {
        if (std.mem.eql(u8, name, v)) return true;
    }
    return false;
}

pub fn boundsRadius(b: data.Bounds) f32 {
    const dx = b.max[0] - b.min[0];
    const dy = b.max[1] - b.min[1];
    const dz = b.max[2] - b.min[2];
    return 0.5 * @sqrt(dx * dx + dy * dy + dz * dz);
}

pub fn classify(key: []const u8, extent: data.Bounds, level_error_m: [level_count]f32) GroupMeta {
    const radius = @max(0.1, boundsRadius(extent));
    var meta = GroupMeta{
        .extent = radius,
        .level_error_m = level_error_m,
    };

    if (std.mem.startsWith(u8, key, "art/")) {
        const sub = key["art/".len..];
        const is_office = std.mem.indexOf(u8, sub, "computer") != null or
            std.mem.indexOf(u8, sub, "monitor") != null or
            std.mem.indexOf(u8, sub, "desk") != null or
            std.mem.indexOf(u8, sub, "pinball") != null or
            std.mem.indexOf(u8, sub, "card") != null or
            std.mem.indexOf(u8, sub, "journal") != null;
        meta.role = if (is_office) .office else .interior;
        meta.world_mode = 3;
        return meta;
    }
    if (std.mem.startsWith(u8, key, "buildings/")) {
        meta.role = .building;
        meta.world_mode = 2;
        return meta;
    }
    if (std.mem.startsWith(u8, key, "assets/models/") or std.mem.startsWith(u8, key, "wildlife/")) {
        meta.role = .creature;
        meta.world_mode = 0;
        return meta;
    }
    if (std.mem.startsWith(u8, key, "people/") or std.mem.startsWith(u8, key, "assets/people/")) {
        meta.role = .person;
        meta.world_mode = 0;
        return meta;
    }
    if (std.mem.startsWith(u8, key, "environment/")) {
        if (treeIndex(key)) |idx| {
            meta.role = .tree;
            meta.tree_index = idx;
            meta.world_mode = 0;
            return meta;
        }
        const sub = key["environment/".len..];
        if (std.mem.startsWith(u8, sub, "plant_")) {
            meta.role = .flora;
            meta.world_mode = 0;
            return meta;
        }
        if (isFenceKey(sub)) {
            meta.role = .fence;
            meta.world_mode = 2;
            return meta;
        }
        if (isVehicleKey(sub)) {
            meta.role = .vehicle;
            meta.world_mode = 1;
            return meta;
        }
        if (std.mem.eql(u8, sub, "goat") or std.mem.eql(u8, sub, "pig")) {
            meta.role = .creature;
            meta.world_mode = 0;
            return meta;
        }
        if (std.mem.startsWith(u8, sub, "rock_")) {
            meta.role = .scenery;
            meta.world_mode = 1;
            return meta;
        }
        meta.role = .scenery;
        meta.world_mode = 1;
        return meta;
    }
    if (std.mem.startsWith(u8, key, "camp/") or std.mem.startsWith(u8, key, "outpost/")) {
        meta.role = .scenery;
        meta.world_mode = 1;
        return meta;
    }
    return meta;
}

/// One distant tree billboard handed to Godot via `far_tree_transforms()` and `far_tree_data()`.
pub const FarTree = struct {
    world: [16]f32,
    tree_index: u8,
    variant_flags: u8, // bit 0: giant, bit 1: browsed/stripped
    /// Leaves browsed off (0 full .. 1 bare) and strain (0 healthy .. 0.85
    /// dying), the near tree's `look.x` and `look.y` (`wild_plants.damage`).
    stripped: f32 = 0,
    strain: f32 = 0,
    sway_phase: f32,
    height_m: f32,
    tint: [3]f32,
    alpha: f32,
};

/// Reported drawing kinds matching the M3 `kind_report()` contract.
pub const ReportKind = enum(usize) {
    terrain,
    cover,
    water,
    building,
    fence,
    road_bridge,
    tree_near,
    tree_far,
    flora,
    scenery,
    creature,
    person,
    vehicle,
    litter,
    effect,
    interior,
    office,
    glass,
    shadow_only,
};

pub const report_kind_count = std.meta.fieldNames(ReportKind).len;

pub fn roleToReportKind(role: Role) ReportKind {
    return switch (role) {
        .terrain => .terrain,
        .building => .building,
        .fence => .fence,
        .road_bridge => .road_bridge,
        .tree => .tree_near,
        .flora => .flora,
        .scenery => .scenery,
        .creature => .creature,
        .person => .person,
        .vehicle => .vehicle,
        .litter => .litter,
        .effect => .effect,
        .interior => .interior,
        .office => .office,
    };
}

pub const KindCount = struct {
    draws: u32 = 0,
    instances: u32 = 0,
    triangles: u64 = 0,

    pub fn add(self: *KindCount, inst_count: u32, tris_per_inst: u64) void {
        self.draws += 1;
        self.instances += inst_count;
        self.triangles += tris_per_inst * inst_count;
    }
};

pub const KindCounters = struct {
    items: [report_kind_count]KindCount = @splat(.{}),

    pub fn reset(self: *KindCounters) void {
        self.items = @splat(.{});
    }

    pub fn add(self: *KindCounters, kind: ReportKind, inst_count: u32, tris_per_inst: u64) void {
        self.items[@backingInt(kind)].add(inst_count, tris_per_inst);
    }

    pub fn writeJson(self: *const KindCounters, alloc: std.mem.Allocator, out: *std.ArrayList(u8)) !void {
        out.clearRetainingCapacity();
        var total_draws: u64 = 0;
        var total_instances: u64 = 0;
        var total_triangles: u64 = 0;
        try out.append(alloc, '{');
        for (std.meta.fieldNames(ReportKind), 0..) |name, i| {
            const c = self.items[i];
            total_draws += c.draws;
            total_instances += c.instances;
            total_triangles += c.triangles;
            var buf: [160]u8 = undefined;
            const sep = if (i == 0) "" else ",";
            const chunk = try std.fmt.bufPrint(
                &buf,
                "{s}\"{s}\":{{\"draws\":{d},\"instances\":{d},\"triangles\":{d}}}",
                .{ sep, name, c.draws, c.instances, c.triangles },
            );
            try out.appendSlice(alloc, chunk);
        }
        var tail: [160]u8 = undefined;
        const totals = try std.fmt.bufPrint(
            &tail,
            ",\"totals\":{{\"draws\":{d},\"instances\":{d},\"triangles\":{d}}}}}",
            .{ total_draws, total_instances, total_triangles },
        );
        try out.appendSlice(alloc, totals);
    }
};

/// Projects a bounding sphere radius to estimated screen pixels for LOD selection.
pub fn projectedErrorPx(error_m: f32, dist: f32, fov_deg: f32, viewport_h: f32) f32 {
    if (error_m <= 0) return 0;
    const fov_rad = std.math.degreesToRadians(@max(20.0, fov_deg));
    const focal = 0.5 * @max(1.0, viewport_h) / @tan(0.5 * fov_rad);
    return error_m * focal / @max(0.5, dist);
}

/// The coarsest mesh level, up to `coarsest`, whose error projects under
/// `lod_px` pixels at `dist`, or 0 (0.3.1 chose Godot's mesh LODs so).
pub fn levelByError(meta: GroupMeta, coarsest: usize, scale: f32, dist: f32, fov_deg: f32, viewport_h: f32, lod_px: f32) usize {
    var k = @min(coarsest, level_count - 1);
    while (k > 0) : (k -= 1) {
        const error_m = meta.level_error_m[k];
        if (error_m > 0 and projectedErrorPx(error_m * scale, dist, fov_deg, viewport_h) < lod_px) return k;
    }
    return 0;
}

test "distance levels follow projected error" {
    var meta = GroupMeta{ .role = .creature };
    meta.level_error_m = .{ 0, 0.013, 0.026, 0.029, 0.077 };
    // 720 lines at 50 degrees: about 772 pixels per unit at 1 m.
    try std.testing.expectEqual(@as(usize, 0), levelByError(meta, 4, 1, 5, 50, 720, 1.5));
    try std.testing.expectEqual(@as(usize, 1), levelByError(meta, 4, 1, 8, 50, 720, 1.5));
    try std.testing.expectEqual(@as(usize, 3), levelByError(meta, 4, 1, 20, 50, 720, 1.5));
    try std.testing.expectEqual(@as(usize, 4), levelByError(meta, 4, 1, 120, 50, 720, 1.5));
    try std.testing.expectEqual(@as(usize, 2), levelByError(meta, 2, 1, 120, 50, 720, 1.5));
    // A bigger animal or a finer preset keeps detail longer.
    try std.testing.expectEqual(@as(usize, 3), levelByError(meta, 4, 2, 60, 50, 720, 1.5));
    try std.testing.expectEqual(@as(usize, 3), levelByError(meta, 4, 1, 60, 50, 720, 0.75));
    meta.level_error_m[3] = 0;
    try std.testing.expectEqual(@as(usize, 2), levelByError(meta, 3, 1, 120, 50, 720, 1.5));
}
