//! The Godot host's device (0.5.0). The same calls as the browser
//! bridge (src/web/gpu.zig), recorded into `frame` instead of drawn. The
//! GDScript host (godot/scripts/host.gd) reads the record through `ParkHost`
//! and draws it with Godot's RenderingServer, lights and shadows.
//!
//! Zig still decides what is drawn: culling, 0.3.1 LOD policy, instances,
//! distant tree billboards, bone matrices and chunked terrain meshes. Godot
//! only draws. Zig's own shadow pass is not recorded: Godot's sun casts
//! shadows from the same instances, plus the offscreen casters Zig keeps.
const std = @import("std");
const prefs = @import("../ui/management/preferences.zig");
const park = @import("park");
const sdl = @import("sdl");
const device_api = @import("../presentation/rendering/gpu.zig");
const gpu = @import("../presentation/rendering/model_gpu.zig");
const policy = @import("policy.zig");
const Patch = device_api.Patch;
const Box = @import("../presentation/rendering/terrain_chunks.zig").Box;
const Segment = @import("../presentation/rendering/terrain_chunks.zig").Segment;
const Camera = device_api.Camera;
const Vertex = device_api.Vertex;
const types = @import("../core/assets/model_data.zig");
const palette = @import("../presentation/rendering/skin_palette.zig");
const sun = @import("../presentation/sun.zig");
const alloc = if (@import("builtin").cpu.arch.isWasm()) std.heap.c_allocator else std.heap.smp_allocator;

/// A draw as GDScript reads it: ten 32-bit lanes (PackedInt32Array).
pub const Draw = extern struct {
    mesh: u32,
    first: u32,
    count: u32,
    start: u32,
    instances: u32,
    surface: u32, // stable per surface: GDScript keeps one material per id
    albedo: u32,
    normal: u32,
    orm: u32,
    /// bit 0 clamp, bit 1 glass, bit 2 shadow only, bit 3 no shadow,
    /// bit 4 cutout, bit 5 has non-placeholder albedo,
    /// bits 8..9 Finish, bits 10..11 world_mode.
    flags: u32,
};
pub const flag_clamp = 1;
pub const flag_glass = 2;
pub const flag_shadow_only = 4;
pub const flag_no_shadow = 8;
pub const flag_cutout = 16;
pub const flag_has_albedo = 32;
pub const world_mode_shift = 10;

pub const Mesh = struct {
    vertices: []types.Vertex,
    indices: []u32,
    center: [3]f32 = .{ 0, 0, 0 },
    span: f32 = 1.0,
};
pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []u8,
};

pub const TerrainChunk = struct {
    layer: u8, // 0 = terrain, 1 = cover, 2 = water
    unbounded: u8, // 1 if triangle XZ span > 96.0 m
    cx: i32 = 0,
    cz: i32 = 0,
    /// Changes only when this chunk's vertices change, so the host rebuilds
    /// only the chunks an edit touched (`buildTerrainChunks`).
    rev: u32 = 0,
    vertices: std.ArrayList(Vertex) = .empty,

    fn deinit(self: *TerrainChunk) void {
        self.vertices.deinit(alloc);
    }
};

pub const PolicyContext = struct {
    active: bool = false, // true outdoors (!at_title and eye[1] > -60.0)
    quality: u8 = 1,
    shadow: u8 = 1,
    view_range: u8 = 1,
    walking: bool = false,
    fov_deg: f32 = 60.0,
    viewport_h: f32 = 720.0,
    night: f32 = 0.0,
    deep_night: f32 = 0.0,
    focus: [3]f32 = .{ 0, 0, 0 },
};

/// Everything the scene handed the device. Uploads accumulate until the
/// host takes them. The per-frame part is replaced on every `startFrame`.
pub const Record = struct {
    meshes: std.ArrayList(?Mesh) = .empty,
    new_meshes: std.ArrayList(u32) = .empty,
    released_meshes: std.ArrayList(u32) = .empty,
    textures: std.ArrayList(?Image) = .empty,
    texture_sizes: std.ArrayList([2]u32) = .empty,
    new_textures: std.ArrayList(u32) = .empty,
    terrain_chunks: std.ArrayList(TerrainChunk) = .empty,
    /// Cached runs of the static scene by id (`buildTerrainChunks`).
    segments: std.AutoHashMapUnmanaged(u64, SegmentInfo) = .empty,
    segment_seen: u32 = 0,
    terrain_serial: u32 = 0,
    /// The chunks changed by a step of the lakes, a few centimeters of
    /// water: the host may bring them in over several frames.
    terrain_gradual: bool = false,
    terrain_rev: u32 = 0,
    shore: ?Image = null,
    shore_serial: u32 = 0,
    land_paint: ?Image = null,
    atlas_pixels: []u8 = &.{},
    atlas_width: u32 = 0,
    atlas_height: u32 = 0,
    atlas_serial: u32 = 0,
    minimap: ?Image = null,
    minimap_y: u32 = 0,
    minimap_serial: u32 = 0,
    pasture: ?Image = null,
    pasture_serial: u32 = 0,
    pasture_scale: f32 = 0,
    surfaces: std.AutoHashMapUnmanaged(usize, u32) = .empty,
    params: std.ArrayList([8]f32) = .empty,
    group_meta: std.AutoHashMapUnmanaged(u32, policy.GroupMeta) = .empty,

    // This frame.
    camera: Camera = undefined,
    light: sun.Light = undefined,
    policy_ctx: PolicyContext = .{},
    seconds: f32 = 0,
    has_models: bool = false,
    draws: std.ArrayList(Draw) = .empty,
    instances_out: std.ArrayList(gpu.Instance) = .empty,
    instances: []const gpu.Instance = &.{},
    bones: []const palette.Joint = &.{},
    far_trees: std.ArrayList(policy.FarTree) = .empty,
    kind_counts: policy.KindCounters = .{},
    kind_json: std.ArrayList(u8) = .empty,
    ground: std.ArrayList([2]u32) = .empty,
    cover_start: u32 = 0,
    water_start: u32 = 0,
    total: u32 = 0,
    overlay: std.ArrayList(Vertex) = .empty,
    hud_start: u32 = 0,
    render_scale: f32 = 1,
    msaa: u32 = 0,
    glow: bool = false,

    // Reusable per-group sorting buckets: [lod][no_shadow][is_cab].
    buckets: [gpu.level_count][2][2]std.ArrayList(gpu.Instance) = @splat(@splat(@splat(.empty))),
    off_buckets: [2]std.ArrayList(gpu.Instance) = @splat(.empty),

    /// By content, not address: the library rebuilds its groups when a
    /// park opens, and a freed surface's address can return for another.
    fn surfaceId(self: *Record, params: *const anyopaque, textures: [3]u32) u32 {
        var h = std.hash.Wyhash.init(0);
        h.update(std.mem.asBytes(@as(*const [8]f32, @ptrCast(@alignCast(params)))));
        h.update(std.mem.asBytes(&textures));
        const key: usize = @truncate(h.final());
        if (self.surfaces.get(key)) |id| return id;
        const id: u32 = @intCast(self.params.items.len);
        const raw: *const [8]f32 = @ptrCast(@alignCast(params));
        self.params.append(alloc, raw.*) catch return 0;
        self.surfaces.put(alloc, key, id) catch {};
        return id;
    }

    pub fn setGroupMeta(self: *Record, group_ptr: *const gpu.Group, meta: policy.GroupMeta) void {
        const buf = group_ptr.vertices.gpu orelse return;
        const id = idOf(buf);
        if (id == 0) return;
        self.group_meta.put(alloc, id, meta) catch {};
    }

    fn getGroupMeta(self: *const Record, mesh_id: u32) policy.GroupMeta {
        return self.group_meta.get(mesh_id) orelse .{};
    }

    fn hasRealAlbedo(self: *const Record, albedo_id: u32) bool {
        if (albedo_id == 0 or albedo_id > self.texture_sizes.items.len) return false;
        const sz = self.texture_sizes.items[albedo_id - 1];
        return !(sz[0] <= 1 and sz[1] <= 1);
    }

    fn clearTerrainChunks(self: *Record) void {
        for (self.terrain_chunks.items) |*chunk| chunk.deinit();
        self.terrain_chunks.clearRetainingCapacity();
    }
};
pub var frame: Record = .{};

var device: sdl.SDL_GPUDevice = .{};
var pipelines: sdl.SDL_GPUGraphicsPipeline = .{};
var repeating: sdl.SDL_GPUSampler = .{};
var clamped: sdl.SDL_GPUSampler = .{ .clamp = true };

// Ids are list positions plus one, carried as the opaque handles the
// scene stores. Zero never names a mesh or texture.
fn handle(comptime T: type, id: usize) *T {
    return @ptrFromInt(id);
}
pub fn idOf(ptr: anytype) u32 {
    return @intCast(@intFromPtr(ptr));
}

pub fn releaseMesh(value: *sdl.SDL_GPUBuffer) void {
    const id = idOf(value);
    if (id == 0 or id > frame.meshes.items.len) return;
    if (frame.meshes.items[id - 1]) |m| {
        alloc.free(m.vertices);
        alloc.free(m.indices);
    }
    frame.meshes.items[id - 1] = null;
    _ = frame.group_meta.remove(id);
    frame.released_meshes.append(alloc, id) catch {};
}

/// Frees all GPU-record allocations held by the host on shutdown.
pub fn releaseForShutdown() void {
    for (frame.meshes.items) |slot| {
        if (slot) |m| {
            alloc.free(m.vertices);
            alloc.free(m.indices);
        }
    }
    frame.meshes.deinit(alloc);
    frame.new_meshes.deinit(alloc);
    frame.released_meshes.deinit(alloc);
    for (frame.textures.items) |slot| {
        if (slot) |img| alloc.free(img.pixels);
    }
    frame.textures.deinit(alloc);
    frame.texture_sizes.deinit(alloc);
    frame.new_textures.deinit(alloc);
    frame.clearTerrainChunks();
    frame.terrain_chunks.deinit(alloc);
    frame.segments.deinit(alloc);
    if (frame.shore) |old| alloc.free(old.pixels);
    if (frame.land_paint) |old| alloc.free(old.pixels);
    if (frame.atlas_pixels.len > 0) alloc.free(frame.atlas_pixels);
    if (frame.minimap) |old| alloc.free(old.pixels);
    if (frame.pasture) |old| alloc.free(old.pixels);
    frame.surfaces.deinit(alloc);
    frame.params.deinit(alloc);
    frame.group_meta.deinit(alloc);
    frame.draws.deinit(alloc);
    frame.instances_out.deinit(alloc);
    frame.far_trees.deinit(alloc);
    frame.kind_json.deinit(alloc);
    frame.ground.deinit(alloc);
    frame.overlay.deinit(alloc);
    for (&frame.buckets) |*by_shadow| {
        for (by_shadow) |*by_cab| {
            for (by_cab) |*list| list.deinit(alloc);
        }
    }
    for (&frame.off_buckets) |*list| list.deinit(alloc);
    frame = .{};
}

pub fn batchInit(a: std.mem.Allocator) !gpu.Batch {
    var b = gpu.Batch{
        .allocator = a,
        .device = &device,
        .sampler = &repeating,
        .clamped = &clamped,
        .shadow = .{ .texture = null, .sampler = &clamped },
        .shadow_format = 0,
        .solid = &pipelines,
        .glass = &pipelines,
        .caster = &pipelines,
        .white = undefined,
    };
    errdefer b.textures.deinit(a);
    b.white = try b.texture(1, 1, &.{ 255, 255, 255, 255 });
    return b;
}

pub fn texture(b: *gpu.Batch, w: u32, h: u32, pixels: []const u8) !*gpu.Texture {
    const copy = try alloc.dupe(u8, pixels);
    errdefer alloc.free(copy);
    try frame.textures.append(alloc, .{ .width = w, .height = h, .pixels = copy });
    try frame.texture_sizes.append(alloc, .{ w, h });
    const id = frame.textures.items.len;
    try frame.new_textures.append(alloc, @intCast(id));
    const image = handle(gpu.Texture, id);
    b.textures.appendAssumeCapacity(image);
    return image;
}

pub fn model(b: *gpu.Batch, g: *gpu.Group, vertices: []const types.Vertex, indices: []const u32) !*gpu.Group {
    const v = try alloc.dupe(types.Vertex, vertices);
    errdefer alloc.free(v);
    const i = try alloc.dupe(u32, indices);
    errdefer alloc.free(i);
    var min_p = [3]f32{ std.math.inf(f32), std.math.inf(f32), std.math.inf(f32) };
    var max_p = [3]f32{ -std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
    if (v.len > 0) {
        for (v) |vert| {
            for (0..3) |a| {
                min_p[a] = @min(min_p[a], vert.position[a]);
                max_p[a] = @max(max_p[a], vert.position[a]);
            }
        }
    } else {
        min_p = .{ 0, 0, 0 };
        max_p = .{ 0, 0, 0 };
    }
    const dx = max_p[0] - min_p[0];
    const dy = max_p[1] - min_p[1];
    const dz = max_p[2] - min_p[2];
    const center = [3]f32{
        (min_p[0] + max_p[0]) * 0.5,
        (min_p[1] + max_p[1]) * 0.5,
        (min_p[2] + max_p[2]) * 0.5,
    };
    const span = @max(1.0, @sqrt(dx * dx + dy * dy + dz * dz) * 1.035);
    try frame.meshes.append(alloc, .{ .vertices = v, .indices = i, .center = center, .span = span });
    const id = frame.meshes.items.len;
    try frame.new_meshes.append(alloc, @intCast(id));
    g.vertices.gpu = handle(sdl.SDL_GPUBuffer, id);
    b.groups.appendAssumeCapacity(g);
    return g;
}

/// Decodes the shared HUD/office atlas and generates the land paint tile,
/// mirroring src/web/gpu.zig:41-55.
pub fn uploadAtlas() !void {
    const font = @import("../ui/font.zig");
    const atlas = @import("../viewer/atlas.zig");
    const png = @import("../core/assets/png.zig");
    var ui = try png.decode(alloc, @embedFile("../viewer/atlas.rgba"));
    defer ui.deinit(alloc);
    var office = try png.decode(alloc, @embedFile("../viewer/office.rgba"));
    defer office.deinit(alloc);
    if (ui.width != atlas.width or ui.height != atlas.height or office.width != 1024 or office.height != font.office_h) return error.InvalidAtlas;

    const total_w: usize = ui.width;
    const total_h: usize = font.texture_height;
    const pixels = try alloc.alloc(u8, total_w * total_h * 4);
    errdefer alloc.free(pixels);
    @memset(pixels, 0);

    const ui_bytes = @as(usize, ui.width) * ui.height * 4;
    @memcpy(pixels[0..ui_bytes], ui.pixels[0..ui_bytes]);

    const office_row_bytes: usize = 1024 * 4;
    for (0..office.height) |row| {
        const dst_off = (@as(usize, font.office_y) + row) * total_w * 4 + @as(usize, font.office_x) * 4;
        const src_off = row * office_row_bytes;
        @memcpy(pixels[dst_off .. dst_off + office_row_bytes], office.pixels[src_off .. src_off + office_row_bytes]);
    }

    if (frame.atlas_pixels.len > 0) alloc.free(frame.atlas_pixels);
    frame.atlas_pixels = pixels;
    frame.atlas_width = ui.width;
    frame.atlas_height = font.texture_height;
    frame.atlas_serial +%= 1;

    const tile = @import("../presentation/rendering/land_paint.zig");
    const land = try tile.generate(alloc);
    if (frame.land_paint) |old| alloc.free(old.pixels);
    frame.land_paint = .{ .width = tile.side, .height = tile.side, .pixels = land };
}

fn instanceDist(inst: gpu.Instance, eye: [3]f32) f32 {
    const dx = inst.world[12] - eye[0];
    const dy = inst.world[13] - eye[1];
    const dz = inst.world[14] - eye[2];
    return @sqrt(dx * dx + dy * dy + dz * dz);
}

fn instanceScale(inst: gpu.Instance) f32 {
    const w = inst.world;
    const s0 = @sqrt(w[0] * w[0] + w[1] * w[1] + w[2] * w[2]);
    const s1 = @sqrt(w[4] * w[4] + w[5] * w[5] + w[6] * w[6]);
    const s2 = @sqrt(w[8] * w[8] + w[9] * w[9] + w[10] * w[10]);
    return @max(s0, @max(s1, s2));
}

/// The coarsest level the group has, no coarser than `requested`.
fn pickLod(g: *const gpu.Group, requested: usize) gpu.Lod {
    var k = @min(requested, gpu.level_count - 1);
    while (k > 0 and g.triangles[k] == 0) k -= 1;
    return @intCast(k);
}

fn appendSurfaceDraws(
    b: *gpu.Batch,
    g: *const gpu.Group,
    mesh: u32,
    meta: policy.GroupMeta,
    lod: gpu.Lod,
    start: u32,
    count: u32,
    no_shadow: bool,
    shadow_only: bool,
    is_cab: bool,
) void {
    if (count == 0) return;
    const world_bits: u32 = @as(u32, meta.world_mode & 3) << world_mode_shift;
    const report_kind = policy.roleToReportKind(meta.role);
    for (g.surfaces) |*surface| {
        const tri_indices = surface.count[lod];
        if (tri_indices == 0) continue;
        const is_glass = surface.params.finish == .glass;
        if (shadow_only and is_glass) continue;
        const tex = surface.textures;
        const albedo_id = idOf(tex[0].texture.?);
        const normal_id = idOf(tex[1].texture.?);
        const orm_id = idOf(tex[2].texture.?);
        var flags: u32 = @intFromBool(tex[0].sampler.clamp);
        if (is_glass) flags |= flag_glass;
        if (shadow_only) flags |= flag_shadow_only;
        if (no_shadow or is_glass) flags |= flag_no_shadow;
        if (surface.params.cutoff > 0.0 or is_cab) flags |= flag_cutout;
        if (frame.hasRealAlbedo(albedo_id)) flags |= flag_has_albedo;
        flags |= @as(u32, @backingInt(surface.params.finish)) << 8;
        flags |= world_bits;
        const draw_item: Draw = .{
            .mesh = mesh,
            .first = surface.first[lod],
            .count = tri_indices,
            .start = start,
            .instances = count,
            .surface = frame.surfaceId(&surface.params, .{ albedo_id, normal_id, orm_id }),
            .albedo = albedo_id,
            .normal = normal_id,
            .orm = orm_id,
            .flags = flags,
        };
        frame.draws.append(alloc, draw_item) catch return;
        const tris: u64 = tri_indices / 3;
        if (shadow_only) {
            frame.kind_counts.add(.shadow_only, count, tris);
        } else {
            b.countDraw(tri_indices, count);
            if (is_glass) {
                frame.kind_counts.add(.glass, count, tris);
            } else {
                frame.kind_counts.add(report_kind, count, tris);
            }
        }
    }
}

fn record(b: *gpu.Batch) void {
    const ctx = frame.policy_ctx;
    const eye = frame.camera.eye;
    const vd = policy.viewDistance(ctx.view_range);
    const out_r = 0.9 * vd;
    const person_r = policy.personReach(vd);
    const range_eye = policy.rangeEye(eye, ctx.focus, ctx.walking);
    const tree_lod = policy.treeLodDist(vd);
    const lod_px = policy.lodPixels(ctx.quality);
    const shadow_max = policy.shadowMax(ctx.shadow, ctx.walking);
    const near_r = policy.nearR(ctx.quality, ctx.fov_deg);
    const mid_r = @max(near_r, shadow_max);
    const fence_full = policy.fenceFullR(ctx.quality);
    const fence_shadow = policy.fenceShadowReach(ctx.shadow);
    const shadows_on = ctx.shadow > 0;

    frame.instances_out.clearRetainingCapacity();
    frame.far_trees.clearRetainingCapacity();
    b.calls = 0;
    b.submitted_triangles = 0;

    for (b.groups.items) |g| {
        const gpu_buf = g.vertices.gpu orelse continue;
        const mesh = idOf(gpu_buf);
        const meta = frame.getGroupMeta(mesh);

        for (&frame.buckets) |*by_shadow| {
            for (by_shadow) |*by_cab| {
                for (by_cab) |*list| list.clearRetainingCapacity();
            }
        }
        frame.off_buckets[0].clearRetainingCapacity();
        frame.off_buckets[1].clearRetainingCapacity();

        for (&g.ranges, 0..) |*range, orig_lod_usize| {
            const orig_lod: gpu.Lod = @intCast(orig_lod_usize);
            for (range.placements.items) |inst| {
                var target_lod: gpu.Lod = orig_lod;
                var no_shadow: bool = !shadows_on or inst.kind == .contact or inst.kind == .fish;
                var inst_dist: f32 = 1.0e6;
                if (ctx.active) {
                    const dist = instanceDist(inst, eye);
                    inst_dist = dist;
                    const scale = instanceScale(inst);
                    const eff_dist = @max(0.0, dist - meta.extent * scale);
                    // Visibility ranges from the camera as in 0.3.1 (fixed
                    // past its 260 m zoom, `policy.rangeEye`). Detail levels,
                    // tree pictures and shadows go by the real eye distance.
                    const vis_dist = @max(0.0, instanceDist(inst, range_eye) - meta.extent * scale);
                    switch (meta.role) {
                        .tree => {
                            if (meta.tree_index) |tidx| {
                                if (vis_dist > vd) continue;
                                if (dist > tree_lod and inst.look[1] < 0.99) {
                                    const giant_flag: u8 = if (tidx >= policy.merged_tree_kinds) 1 else 0;
                                    const browsed_flag: u8 = if (inst.look[0] > 0.01) 2 else 0;
                                    const height_m: f32 = if (inst.look[2] > 1.0e-4) 1.0 / inst.look[2] else meta.extent * scale;
                                    const bounds = if (mesh > 0 and mesh <= frame.meshes.items.len) frame.meshes.items[mesh - 1] else null;
                                    const bc: [3]f32 = if (bounds) |bm| bm.center else .{ 0, 0, 0 };
                                    const bspan: f32 = if (bounds) |bm| bm.span else @max(1.0, meta.extent * 2.0);
                                    const w = inst.world;
                                    const far_world = [16]f32{
                                        w[0] * bspan,                                       w[1] * bspan,                                       w[2] * bspan,                                        w[3],
                                        w[4] * bspan,                                       w[5] * bspan,                                       w[6] * bspan,                                        w[7],
                                        w[8] * bspan,                                       w[9] * bspan,                                       w[10] * bspan,                                       w[11],
                                        w[0] * bc[0] + w[4] * bc[1] + w[8] * bc[2] + w[12], w[1] * bc[0] + w[5] * bc[1] + w[9] * bc[2] + w[13], w[2] * bc[0] + w[6] * bc[1] + w[10] * bc[2] + w[14], w[15],
                                    };
                                    frame.far_trees.append(alloc, .{
                                        .world = far_world,
                                        .tree_index = tidx,
                                        .variant_flags = giant_flag | browsed_flag,
                                        .stripped = std.math.clamp(inst.look[0], 0.0, 1.0),
                                        .strain = std.math.clamp(inst.look[1], 0.0, 1.0),
                                        .sway_phase = std.math.atan2(inst.gait[0], inst.gait[1]),
                                        .height_m = height_m,
                                        .tint = inst.tint[0..3].*,
                                        .alpha = std.math.clamp(1.0 - inst.look[3], 0.0, 1.0),
                                    }) catch {};
                                    continue;
                                }
                            } else if (vis_dist > vd) {
                                continue;
                            }
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        .building => {
                            if (vis_dist > out_r) continue;
                            if (eff_dist < near_r) {
                                target_lod = pickLod(g, 0);
                            } else if (eff_dist < mid_r) {
                                target_lod = pickLod(g, 1);
                            } else {
                                target_lod = pickLod(g, 2);
                                no_shadow = true;
                            }
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        .fence => {
                            if (vis_dist > vd) continue;
                            // 0.3.1 drew posts and panels past the full-detail
                            // radius at their distant level (`_fence_far`).
                            // Further out, once its error is under the
                            // preset's pixel limit, a post is its bare shaft
                            // and a panel's rails are sheets (`far2/`), so
                            // zooming out does not add fence triangles.
                            if (eff_dist >= fence_full) target_lod = pickLod(g, @max(2, policy.levelByError(meta, 3, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > fence_shadow) no_shadow = true;
                        },
                        .creature => {
                            if (vis_dist > out_r) continue;
                            // Every baked level, the dinosaurs' distance
                            // levels included, by projected error.
                            target_lod = pickLod(g, @max(orig_lod, policy.levelByError(meta, gpu.level_count - 1, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        .person => {
                            if (vis_dist > person_r) continue;
                            target_lod = pickLod(g, @max(orig_lod, policy.levelByError(meta, 1, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        .vehicle => {
                            // By the center, so tires (0.5 m) and bodies
                            // (3-6 m) drop at the same distance.
                            if (instanceDist(inst, range_eye) > vd) continue;
                            target_lod = pickLod(g, @max(orig_lod, policy.levelByError(meta, 2, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        .flora => {
                            // A low plant is as small as a person. Each has a
                            // reach of its own (`Foliage.stagger`), so they
                            // thin out with distance, not end in a ring.
                            const share = std.math.clamp(0.7 + 3 * inst.gait[2], 0.4, 1);
                            if (vis_dist > person_r * share) continue;
                            target_lod = pickLod(g, @max(orig_lod, policy.levelByError(meta, 2, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > 0.5 * shadow_max) no_shadow = true;
                        },
                        .scenery => {
                            if (vis_dist > vd) continue;
                            target_lod = pickLod(g, @max(orig_lod, policy.levelByError(meta, 2, scale, dist, ctx.fov_deg, ctx.viewport_h, lod_px)));
                            if (eff_dist > shadow_max) no_shadow = true;
                        },
                        else => {
                            if (meta.world_mode != 3 and eff_dist > shadow_max) no_shadow = true;
                        },
                    }
                } else {
                    if (meta.world_mode == 3) no_shadow = !shadows_on or inst.kind == .contact;
                }
                const needs_cutout = inst.kind == .cab or ((inst.kind == .person or inst.kind == .rigged_person) and inst_dist < 1.25) or (inst.kind == .tree and inst.look[3] > 0.005);
                const cab_idx: usize = @intFromBool(needs_cutout);
                frame.buckets[target_lod][@intFromBool(no_shadow)][cab_idx].append(alloc, inst) catch return;
            }
        }

        if (shadows_on) {
            for (g.offscreen.items) |inst| {
                var off_lod: gpu.Lod = 0;
                if (ctx.active) {
                    const dist = instanceDist(inst, eye);
                    const scale = instanceScale(inst);
                    const eff_dist = @max(0.0, dist - meta.extent * scale);
                    const limit = switch (meta.role) {
                        .fence => fence_shadow,
                        .flora => 0.5 * shadow_max,
                        else => shadow_max,
                    };
                    if (eff_dist > limit) continue;
                    if (eff_dist > near_r) off_lod = pickLod(g, 1);
                }
                frame.off_buckets[off_lod].append(alloc, inst) catch return;
            }
        }

        for (0..gpu.level_count) |lod_usize| {
            const lod: gpu.Lod = @intCast(lod_usize);
            for (0..2) |no_sh_idx| {
                for (0..2) |cab_idx| {
                    const list = &frame.buckets[lod_usize][no_sh_idx][cab_idx];
                    if (list.items.len == 0) continue;
                    const start: u32 = @intCast(frame.instances_out.items.len);
                    frame.instances_out.appendSlice(alloc, list.items) catch return;
                    appendSurfaceDraws(
                        b,
                        g,
                        mesh,
                        meta,
                        lod,
                        start,
                        @intCast(list.items.len),
                        no_sh_idx != 0,
                        false,
                        cab_idx != 0,
                    );
                }
            }
        }

        for (0..2) |lod_usize| {
            const list = &frame.off_buckets[lod_usize];
            if (list.items.len == 0) continue;
            const start: u32 = @intCast(frame.instances_out.items.len);
            frame.instances_out.appendSlice(alloc, list.items) catch return;
            appendSurfaceDraws(
                b,
                g,
                mesh,
                meta,
                @intCast(lod_usize),
                start,
                @intCast(list.items.len),
                false,
                true,
                false,
            );
        }
    }

    if (frame.far_trees.items.len > 0) {
        const count: u32 = @intCast(frame.far_trees.items.len);
        frame.kind_counts.add(.tree_far, count, 2);
    }
    frame.instances = frame.instances_out.items;
}

/// Turns one triangle front side out for Godot (clockwise, culled at the
/// back). The SDL viewer draws without culling, so the static mesh has no
/// fixed winding and the vertex normals say which side is the front.
///
/// A triangle whose three normals all point up is ground, a deck or a roof:
/// its front is its upper side, read from the face itself. On the showcase's
/// steep mountains a smooth corner normal can lean the other way from the
/// face, and trusting one corner turned those cells inside out, so the
/// ground's back-face culling cut holes in the cliffs (Matt, 2026-12-20).
/// Anything else, walls and rails, asks all three normals.
fn fixWinding(t: *[3]Vertex) void {
    var n: [3]f32 = @splat(0);
    var up = true;
    for (t) |v| {
        inline for (0..3) |k| n[k] += v.normal[k];
        up = up and v.normal[1] > 0.0;
    }
    const n2 = n[0] * n[0] + n[1] * n[1] + n[2] * n[2];
    if (n2 < 1.0e-8) return;
    const e1x = t[1].pos[0] - t[0].pos[0];
    const e1y = t[1].pos[1] - t[0].pos[1];
    const e1z = t[1].pos[2] - t[0].pos[2];
    const e2x = t[2].pos[0] - t[0].pos[0];
    const e2y = t[2].pos[1] - t[0].pos[1];
    const e2z = t[2].pos[2] - t[0].pos[2];
    const cx = e1y * e2z - e1z * e2y;
    const cy = e1z * e2x - e1x * e2z;
    const cz = e1x * e2y - e1y * e2x;
    // Upward and not standing on edge (over 0.6 degrees from vertical).
    const facing = if (up and cy * cy > 1.0e-4 * (cx * cx + cy * cy + cz * cz))
        cy
    else
        cx * n[0] + cy * n[1] + cz * n[2];
    if (facing > 0.0) std.mem.swap(Vertex, &t[1], &t[2]);
}

const ChunkKey = struct {
    layer: u8,
    unbounded: u8,
    cx: i32,
    cz: i32,
};

fn chunkKeyLess(_: void, a: ChunkKey, b: ChunkKey) bool {
    if (a.layer != b.layer) return a.layer < b.layer;
    if (a.unbounded != b.unbounded) return a.unbounded < b.unbounded;
    if (a.cx != b.cx) return a.cx < b.cx;
    return a.cz < b.cz;
}

fn chunkKeyOf(c: *const TerrainChunk) ChunkKey {
    return .{ .layer = c.layer, .unbounded = c.unbounded, .cx = c.cx, .cz = c.cz };
}

fn chunkKeyOrder(a: ChunkKey, b: ChunkKey) std.math.Order {
    if (chunkKeyLess({}, a, b)) return .lt;
    if (chunkKeyLess({}, b, a)) return .gt;
    return .eq;
}

/// The chunk of one triangle from `layer`. Open sea in the ground layer
/// goes to water, and it and any triangle wider than UNBOUNDED_SPAN to the
/// layer's unbounded chunk.
fn triangleKey(layer: u8, t: *const [3]Vertex) ChunkKey {
    const v0 = t[0];
    const v1 = t[1];
    const v2 = t[2];
    const is_open_sea = layer == 0 and @abs(v0.color[3] - (-3.0)) < 0.1;
    const into: u8 = if (is_open_sea) 2 else layer;
    const min_x = @min(v0.pos[0], @min(v1.pos[0], v2.pos[0]));
    const max_x = @max(v0.pos[0], @max(v1.pos[0], v2.pos[0]));
    const min_z = @min(v0.pos[2], @min(v1.pos[2], v2.pos[2]));
    const max_z = @max(v0.pos[2], @max(v1.pos[2], v2.pos[2]));
    const span = @max(max_x - min_x, max_z - min_z);
    if (is_open_sea or span > policy.UNBOUNDED_SPAN) return .{ .layer = into, .unbounded = 1, .cx = 0, .cz = 0 };
    const mid_x = (v0.pos[0] + v1.pos[0] + v2.pos[0]) / 3.0;
    const mid_z = (v0.pos[2] + v1.pos[2] + v2.pos[2]) / 3.0;
    return .{
        .layer = into,
        .unbounded = 0,
        .cx = @intFromFloat(@floor(mid_x / policy.CHUNK_SIZE)),
        .cz = @intFromFloat(@floor(mid_z / policy.CHUNK_SIZE)),
    };
}

/// What is known of a cached run (`Segment`) by its id: the one chunk all
/// its triangles fall in, if they do, and its bounds for the cover counts.
const SegmentInfo = struct {
    key: ChunkKey,
    whole: bool,
    sphere: @import("../presentation/rendering/bounds.zig").Sphere,
    seen: u32,

    fn of(layer: u8, verts: []const Vertex) SegmentInfo {
        const key = triangleKey(layer, verts[0..3]);
        var whole = true;
        var i: usize = 3;
        while (i + 2 < verts.len) : (i += 3) {
            if (!std.meta.eql(triangleKey(layer, verts[i..][0..3]), key)) {
                whole = false;
                break;
            }
        }
        const box = Box.scan(verts);
        const geo = @import("../presentation/rendering/mesh.zig");
        const half = geo.mul(geo.sub(box.hi, box.lo), 0.5);
        return .{ .key = key, .whole = whole, .seen = 0, .sphere = .{ .center = geo.add(box.lo, half), .radius = @sqrt(geo.dot(half, half)) + 0.2 } };
    }
};

/// Sorts the static scene's triangles into 64 m chunks by layer. A chunk
/// whose vertices are byte for byte the ones it had keeps its `rev`, so a
/// terrain edit costs the host only the few chunks it changed. `touched`
/// (terrain.Cache) bounds every triangle added or removed since the last
/// build: a bounded chunk outside it with as many triangles as before is
/// the same chunk and is neither compared nor read. Null compares every
/// chunk.
///
/// `verts` is the static buffer (ground, cover from `cover_start`, water
/// from `water_start`), sorted triangle by triangle. `segs` are cached runs
/// (ground tiles, meadow patches) handed over where they are: a run whose
/// triangles all fall in one chunk, known by its id from the last builds,
/// is placed whole without reading it, so an edit on a 768-cell island no
/// longer walks two million triangles (item-179).
fn buildTerrainChunks(verts: []const Vertex, cover_start: u32, water_start: u32, segs: []const Segment, touched: ?Box, parts: []const Box) !void {
    var build = try sortTerrainChunks(verts, cover_start, water_start, segs, touched, parts);
    build.take();
}

/// The chunks of a new static scene, worked out beside the ones on screen.
/// Until `take` puts them there, `frame.terrain_chunks` must not change.
const ChunkBuild = struct {
    fresh: []TerrainChunk,
    /// The chunk on screen that each fresh one equals, or `none`.
    match: []u32,
    order: []u32,
    next: std.ArrayList(TerrainChunk),

    const none = std.math.maxInt(u32);

    fn deinit(self: *ChunkBuild) void {
        for (self.fresh) |*c| c.deinit();
        alloc.free(self.fresh);
        alloc.free(self.match);
        alloc.free(self.order);
        self.next.deinit(alloc);
    }

    fn take(self: *ChunkBuild) void {
        const old = frame.terrain_chunks.items;
        for (self.order) |i| {
            const fresh = &self.fresh[i];
            if (self.match[i] != none) {
                // Unchanged: take over the old chunk's vertices and rev.
                const was = &old[self.match[i]];
                fresh.vertices.deinit(alloc);
                fresh.vertices = was.vertices;
                fresh.rev = was.rev;
                was.vertices = .empty;
            } else {
                frame.terrain_rev +%= 1;
                fresh.rev = frame.terrain_rev;
            }
            self.next.appendAssumeCapacity(fresh.*);
            fresh.* = .{ .layer = 0, .unbounded = 0 };
        }
        frame.clearTerrainChunks();
        frame.terrain_chunks.deinit(alloc);
        frame.terrain_chunks = self.next;
        self.next = .empty;
        self.deinit();
    }
};

fn sortTerrainChunks(verts: []const Vertex, cover_start: u32, water_start: u32, segs: []const Segment, touched: ?Box, parts: []const Box) !ChunkBuild {
    const total: u32 = @intCast(verts.len);
    const Source = struct { verts: []const Vertex, layer: u8 };
    const sources = try alloc.alloc(Source, 3 + segs.len);
    defer alloc.free(sources);
    sources[0] = .{ .verts = verts[0..@min(cover_start, total)], .layer = 0 };
    sources[1] = .{ .verts = verts[@min(cover_start, total)..@min(water_start, total)], .layer = 1 };
    sources[2] = .{ .verts = verts[@min(water_start, total)..total], .layer = 2 };
    for (segs, sources[3..]) |seg, *src| src.* = .{ .verts = seg.vertices, .layer = seg.layer };

    // A piece is a run of whole triangles of one source in one chunk.
    const Piece = struct { chunk: u32, src: u32, first: u32, count: u32 };
    var pieces: std.ArrayList(Piece) = .empty;
    defer pieces.deinit(alloc);
    var map: std.AutoHashMapUnmanaged(ChunkKey, u32) = .empty;
    defer map.deinit(alloc);
    var lists: std.ArrayList(TerrainChunk) = .empty;
    defer {
        for (lists.items) |*c| c.deinit();
        lists.deinit(alloc);
    }
    var counts: std.ArrayList(u32) = .empty;
    defer counts.deinit(alloc);
    frame.segment_seen +%= 1;
    const seen = frame.segment_seen;

    // Triangles come in runs from one tile, so the last chunk is a cheap
    // first guess before the hash map.
    var last_key: ?ChunkKey = null;
    var last_idx: u32 = 0;
    for (sources, 0..) |src, si| {
        const whole: ?ChunkKey = if (si < 3 or src.verts.len < 3) null else blk: {
            const id = segs[si - 3].id;
            const got = try frame.segments.getOrPut(alloc, id);
            if (!got.found_existing) got.value_ptr.* = SegmentInfo.of(src.layer, src.verts);
            got.value_ptr.seen = seen;
            break :blk if (got.value_ptr.whole) got.value_ptr.key else null;
        };
        var i: usize = 0;
        while (i + 2 < src.verts.len) {
            const key = whole orelse triangleKey(src.layer, src.verts[i..][0..3]);
            var end = if (whole != null) src.verts.len - src.verts.len % 3 else i + 3;
            // Extend a run of single triangles while they stay in one chunk.
            if (whole == null) while (end + 2 < src.verts.len and std.meta.eql(triangleKey(src.layer, src.verts[end..][0..3]), key)) : (end += 3) {};
            const idx = if (last_key != null and std.meta.eql(last_key.?, key)) last_idx else blk: {
                const got = try map.getOrPut(alloc, key);
                if (!got.found_existing) {
                    got.value_ptr.* = @intCast(lists.items.len);
                    try lists.append(alloc, .{ .layer = key.layer, .unbounded = key.unbounded, .cx = key.cx, .cz = key.cz });
                    try counts.append(alloc, 0);
                }
                last_key = key;
                last_idx = got.value_ptr.*;
                break :blk got.value_ptr.*;
            };
            try pieces.append(alloc, .{ .chunk = idx, .src = @intCast(si), .first = @intCast(i), .count = @intCast(end - i) });
            counts.items[idx] += @intCast(end - i);
            i = end;
        }
    }
    // Forget runs no longer in the scene. A build with no runs (the title's
    // studio) keeps them for the park that follows.
    if (segs.len > 0 and frame.segments.count() > 2 * segs.len + 64) {
        var stale: std.ArrayList(u64) = .empty;
        defer stale.deinit(alloc);
        var it = frame.segments.iterator();
        while (it.next()) |e| if (e.value_ptr.seen != seen) try stale.append(alloc, e.key_ptr.*);
        for (stale.items) |id| _ = frame.segments.remove(id);
    }
    // Sort the new chunks by key and line each up with the old chunk of the
    // same key and size, if there is one.
    const order = try alloc.alloc(u32, lists.items.len);
    errdefer alloc.free(order);
    for (order, 0..) |*o, i| o.* = @intCast(i);
    const Order = struct {
        chunks: []const TerrainChunk,
        fn less(ctx: @This(), a: u32, b: u32) bool {
            return chunkKeyLess({}, chunkKeyOf(&ctx.chunks[a]), chunkKeyOf(&ctx.chunks[b]));
        }
    };
    std.mem.sort(u32, order, Order{ .chunks = lists.items }, Order.less);
    const old = frame.terrain_chunks.items;
    // `match[i]` is the old chunk that new chunk `i` may equal, or none.
    const none = ChunkBuild.none;
    const match = try alloc.alloc(u32, lists.items.len);
    errdefer alloc.free(match);
    var o: usize = 0;
    for (order) |i| {
        const key = chunkKeyOf(&lists.items[i]);
        while (o < old.len and chunkKeyOrder(chunkKeyOf(&old[o]), key) == .lt) : (o += 1) {}
        match[i] = if (o < old.len and chunkKeyOrder(chunkKeyOf(&old[o]), key) == .eq and
            old[o].vertices.items.len == counts.items[i]) @intCast(o) else none;
    }
    // A triangle belongs to the chunk of its centroid, which lies inside
    // the box of its vertices, so a chunk clear of `touched` lost or gained
    // none. Unbounded chunks are always compared.
    const same = try alloc.alloc(bool, lists.items.len);
    defer alloc.free(same);
    for (same, lists.items, match) |*keep, c, m| {
        const t = touched orelse {
            keep.* = false;
            continue;
        };
        const x0 = @as(f32, @floatFromInt(c.cx)) * policy.CHUNK_SIZE;
        const z0 = @as(f32, @floatFromInt(c.cz)) * policy.CHUNK_SIZE;
        const slack = 0.5;
        const clear = for (if (parts.len != 0) parts else &.{t}) |b| {
            if (b.hi[0] >= x0 - slack and b.lo[0] <= x0 + policy.CHUNK_SIZE + slack and
                b.hi[2] >= z0 - slack and b.lo[2] <= z0 + policy.CHUNK_SIZE + slack) break false;
        } else true;
        keep.* = m != none and c.unbounded == 0 and clear;
    }
    // The pieces of each chunk in scene order.
    const begin = try alloc.alloc(u32, lists.items.len + 1);
    defer alloc.free(begin);
    @memset(begin, 0);
    for (pieces.items) |pc| begin[pc.chunk + 1] += 1;
    for (1..begin.len) |i| begin[i] += begin[i - 1];
    const bucket = try alloc.alloc(u32, pieces.items.len);
    defer alloc.free(bucket);
    const fill_at = try alloc.alloc(u32, lists.items.len);
    defer alloc.free(fill_at);
    @memcpy(fill_at, begin[0..lists.items.len]);
    for (pieces.items, 0..) |pc, pi| {
        bucket[fill_at[pc.chunk]] = @intCast(pi);
        fill_at[pc.chunk] += 1;
    }
    // Second pass, chunk by chunk: compare each triangle with the old
    // chunk's in place. Only a chunk that differs is copied, so an edit
    // writes a few chunks, not the whole map.
    for (lists.items, 0..) |*chunk, c| {
        if (same[c]) continue;
        var at: u32 = 0;
        for (bucket[begin[c]..begin[c + 1]]) |pi| {
            const pc = pieces.items[pi];
            const src = sources[pc.src];
            var i: usize = pc.first;
            while (i < pc.first + pc.count) : (i += 3) {
                var t: [3]Vertex = src.verts[i..][0..3].*;
                if (src.layer != 1) fixWinding(&t);
                const here = at;
                at += 3;
                if (match[c] != none) {
                    const before = old[match[c]].vertices.items[here..][0..3];
                    if (std.mem.eql(u8, std.mem.asBytes(before), std.mem.asBytes(&t))) continue;
                    // The first difference: copy what matched so far, then
                    // go on copying.
                    try chunk.vertices.ensureTotalCapacityPrecise(alloc, counts.items[c]);
                    chunk.vertices.appendSliceAssumeCapacity(old[match[c]].vertices.items[0..here]);
                    match[c] = none;
                } else if (chunk.vertices.capacity == 0) {
                    try chunk.vertices.ensureTotalCapacityPrecise(alloc, counts.items[c]);
                }
                chunk.vertices.appendSliceAssumeCapacity(&t);
            }
        }
    }

    var next: std.ArrayList(TerrainChunk) = .empty;
    errdefer next.deinit(alloc);
    try next.ensureTotalCapacity(alloc, lists.items.len);
    return .{ .fresh = try lists.toOwnedSlice(alloc), .match = match, .order = order, .next = next };
}

/// Test only: check each build that skipped chunks against a full one.
pub var verify_chunks = false;

/// Every chunk's key and its triangles in any order.
fn chunkDigest() u64 {
    var h = std.hash.Wyhash.init(0);
    for (frame.terrain_chunks.items) |*c| {
        const key = chunkKeyOf(c);
        std.hash.autoHash(&h, key);
        var sum: u64 = 0;
        var i: usize = 0;
        while (i + 2 < c.vertices.items.len) : (i += 3) sum +%= std.hash.Wyhash.hash(0, std.mem.asBytes(c.vertices.items[i..][0..3]));
        h.update(std.mem.asBytes(&sum));
        h.update(std.mem.asBytes(&c.vertices.items.len));
    }
    return h.final();
}

pub const Renderer = struct {
    stats: device_api.DrawStats = .{},
    device: *sdl.SDL_GPUDevice = &device,
    color_format: u32 = 0,
    depth_format: u32 = 0,
    models: ?*gpu.Batch = null,
    pasture: @import("../presentation/wild_cover.zig").Pasture = .{},
    patches: []const Patch = &.{},
    total: u32 = 0,
    cover_start: u32 = 0,
    water_start: u32 = 0,
    /// Set by Scene.load before `uploadStatic` (terrain.Cache `touched`
    /// and `builds`): see `buildTerrainChunks`.
    touched: ?Box = null,
    /// The boxes that make up `touched`, or none when only it can tell.
    touched_parts: []const Box = &.{},
    /// The lakes' level moved since the last build.
    lake_step: bool = false,
    /// By one step, and nothing else changed: see `Record.terrain_gradual`.
    gradual: bool = false,
    build: u64 = 0,
    last_build: u64 = 0,
    /// Set with `build`: whether `uploadMap` has anything new to paint.
    map_moved: bool = true,
    skip_map: bool = false,
    /// Set with `map_moved`: the cells the minimap and shore must repaint,
    /// or null for all (terrain.Cache `mapCells`). `map_rect` is it once
    /// trusted, for the next `uploadMap`.
    map_cells: ?@import("../presentation/terrain.zig").Cells = null,
    map_rect: ?@import("../presentation/terrain.zig").Cells = null,
    /// The lakes' level moved, for the next `uploadMap`.
    map_level: bool = false,
    /// Set with `map_cells`: the blocks of it that changed.
    map_blocks: @import("../presentation/terrain.zig").Blocks = .{},
    /// The last painted minimap (alpha 255) and shore (alpha height) of a
    /// map whose minimap is one pixel a cell, kept to repaint only the
    /// cells an edit changed.
    painted: []u8 = &.{},
    shore_painted: []u8 = &.{},

    pub fn deinit(self: *Renderer) void {
        if (self.patches.len > 0) std.heap.page_allocator.free(self.patches);
        self.patches = &.{};
        if (self.pasture.pixels.len > 0) std.heap.page_allocator.free(self.pasture.pixels);
        self.pasture = .{};
        alloc.free(self.painted);
        alloc.free(self.shore_painted);
        self.painted = &.{};
        self.shore_painted = &.{};
    }

    /// The minimap and the shore of a map, painted but not on screen yet.
    pub const Painted = struct {
        side: u32,
        n: u32,
        detail: []u8,
        shore: []u8,

        pub fn deinit(self: Painted) void {
            alloc.free(self.detail);
            alloc.free(self.shore);
        }
    };

    pub fn uploadMap(self: *Renderer, m: *const park.map.Map) !void {
        if (try self.paintMap(m)) |p| self.takeMap(p) else self.pasture.invalidate();
    }

    pub fn takeMap(self: *Renderer, p: Painted) void {
        if (frame.minimap) |old| alloc.free(old.pixels);
        frame.minimap = .{ .width = p.side, .height = p.side, .pixels = p.detail };
        frame.minimap_y = @import("../ui/font.zig").map_y;
        frame.minimap_serial +%= 1;
        if (frame.shore) |old| alloc.free(old.pixels);
        frame.shore = .{ .width = p.n, .height = p.n, .pixels = p.shore };
        frame.shore_serial +%= 1;
        self.pasture.invalidate();
    }

    /// Null when nothing the map shows has changed.
    pub fn paintMap(self: *Renderer, m: *const park.map.Map) !?Painted {
        if (self.skip_map) {
            self.skip_map = false;
            return null;
        }
        const font = @import("../ui/font.zig");
        if (m.n <= 0 or m.n > font.max_cells) return error.InvalidMapSize;
        const n: u32 = @intCast(m.n);
        const chart = @import("../ui/hud/minimap.zig");
        const rect = self.map_rect;
        self.map_rect = null;
        if (chart.textureSide(n) == n) return try self.repaintMap(m, rect);
        const image_data = try chart.Texture.prepare(alloc, m);
        defer alloc.free(image_data.storage);

        const detail_len = @as(usize, image_data.side) * image_data.side * 4;
        const detail_copy = try alloc.dupe(u8, image_data.detail[0..detail_len]);
        errdefer alloc.free(detail_copy);

        const pixels = image_data.shore;
        @import("../presentation/terrain.zig").shoreHeights(m, pixels);
        const shore_copy = try alloc.dupe(u8, pixels[0 .. @as(usize, n) * n * 4]);

        return .{ .side = image_data.side, .n = n, .detail = detail_copy, .shore = shore_copy };
    }
    /// `uploadMap` for a map drawn one pixel a cell (the big islands): only
    /// the cells in `rect` are painted again when the last paint is of the
    /// same map, the rest is kept.
    fn repaintMap(self: *Renderer, m: *const park.map.Map, rect: ?@import("../presentation/terrain.zig").Cells) !Painted {
        const n: usize = @intCast(m.n);
        const chart = @import("../ui/hud/minimap.zig");
        const land = @import("../presentation/terrain.zig");
        const len = n * n * 4;
        const kept = self.painted.len == len and self.shore_painted.len == len;
        const box = if (kept) rect else null;
        errdefer {
            alloc.free(self.painted);
            alloc.free(self.shore_painted);
            self.painted = &.{};
            self.shore_painted = &.{};
        }
        if (!kept) {
            alloc.free(self.painted);
            alloc.free(self.shore_painted);
            self.painted = &.{};
            self.shore_painted = &.{};
            self.painted = try alloc.alloc(u8, len);
            self.shore_painted = try alloc.alloc(u8, len);
        }
        if (box) |c| {
            const x1 = @min(n, c.x1);
            const z1 = @min(n, c.z1);
            const size = land.Blocks.size;
            const blocks = self.map_blocks;
            if (c.x0 < x1 and c.z0 < z1) for (c.z0 / size..(z1 - 1) / size + 1) |bz| for (c.x0 / size..(x1 - 1) / size + 1) |bx| {
                if (!blocks.on[bz * blocks.side + bx]) continue;
                const left = bx * size;
                const right = @min(n, left + size);
                const top = bz * size;
                const bottom = @min(n, top + size);
                chart.paintRect(m, self.painted, left, top, right, bottom);
                // The shore keeps the minimap's colors with the height as alpha.
                for (top..bottom) |z| {
                    const first = (n * n - z * n - right) * 4;
                    const last = (n * n - z * n - left) * 4;
                    @memcpy(self.shore_painted[first..last], self.painted[first..last]);
                }
                if (!self.map_level) land.shoreRect(m, self.shore_painted, left, top, right, bottom);
            };
            // The shore holds heights above the water, dry land's too.
            if (self.map_level) land.shoreHeights(m, self.shore_painted);
        } else {
            chart.paint(m, self.painted);
            @memcpy(self.shore_painted, self.painted);
            land.shoreHeights(m, self.shore_painted);
        }
        if (verify_chunks and box != null) {
            // Test only (`--edit_bench --verify_chunks`): the cells kept must
            // be the ones a full paint gives.
            const full = try alloc.alloc(u8, 2 * len);
            defer alloc.free(full);
            chart.paint(m, full[0..len]);
            @memcpy(full[len..], full[0..len]);
            land.shoreHeights(m, full[len..]);
            const same = std.mem.eql(u8, full[0..len], self.painted) and std.mem.eql(u8, full[len..], self.shore_painted);
            std.debug.print("MAP_VERIFY {s}\n", .{if (same) "PASS" else "FAIL"});
        }
        const detail_copy = try alloc.dupe(u8, self.painted);
        errdefer alloc.free(detail_copy);
        const shore_copy = try alloc.dupe(u8, self.shore_painted);
        return .{ .side = @intCast(n), .n = @intCast(n), .detail = detail_copy, .shore = shore_copy };
    }

    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32) !void {
        return self.uploadSegments(vertices, cover_start, water_start, &.{});
    }

    /// The static scene: `vertices` as `uploadStatic`, plus cached runs
    /// (ground tiles, meadow patches, lake water) that the build did not
    /// copy into it. Ranges and totals count the runs as if they followed
    /// each layer's part of `vertices`.
    pub fn uploadSegments(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32, segs: []const Segment) !void {
        const verify = verify_chunks and self.touched != null and self.build == self.last_build + 1;
        if (try self.sortSegments(vertices, cover_start, water_start, segs)) |sorted| {
            self.takeSegments(sorted);
        } else if (verify) std.debug.print("CHUNK_VERIFY unchanged\n", .{});
        if (verify) try verifyChunks(vertices, cover_start, water_start, segs);
    }

    pub fn verifying() bool {
        return verify_chunks;
    }

    /// Test only (`--edit_bench`): the chunks kept unseen must be the ones a
    /// full comparison gives, triangle for triangle.
    pub fn verifyChunks(vertices: []const Vertex, cover_start: u32, water_start: u32, segs: []const Segment) !void {
        const kept = chunkDigest();
        try buildTerrainChunks(vertices, cover_start, water_start, segs, null, &.{});
        std.debug.print("CHUNK_VERIFY {s}\n", .{if (kept == chunkDigest()) "PASS" else "FAIL"});
    }

    /// A static scene ready to put on screen (`takeSegments`).
    pub const Sorted = struct {
        chunks: ChunkBuild,
        patches: []const Patch,
        cover_at: u32,
        water_at: u32,
        total: u32,
        gradual: bool,

        pub fn deinit(self: *Sorted) void {
            self.chunks.deinit();
            std.heap.page_allocator.free(self.patches);
        }
    };

    pub fn takeSegments(self: *Renderer, sorted: Sorted) void {
        var s = sorted;
        s.chunks.take();
        frame.terrain_serial +%= 1;
        frame.terrain_gradual = s.gradual;
        std.heap.page_allocator.free(self.patches);
        self.patches = s.patches;
        self.cover_start = s.cover_at;
        self.water_start = s.water_at;
        self.total = s.total;
        frame.cover_start = s.cover_at;
        frame.water_start = s.water_at;
        frame.total = s.total;
    }

    /// The slow part of `uploadSegments`: reads what is on screen and
    /// changes none of it. Null when the scene stands as it is.
    pub fn sortSegments(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32, segs: []const Segment) !?Sorted {
        var in_layer: [3]u32 = @splat(0);
        for (segs) |seg| in_layer[seg.layer] += @intCast(seg.vertices.len);
        const total: u32 = @as(u32, @intCast(vertices.len)) + in_layer[0] + in_layer[1] + in_layer[2];
        const cover_at = cover_start + in_layer[0];
        const water_at = water_start + in_layer[0] + in_layer[1];
        // Trust `touched` only from the build right after the one these
        // chunks came from: any other upload (the title's studio, a
        // failed build) compares everything.
        const trusted = self.build != 0 and self.build == self.last_build + 1;
        const touched = if (trusted) self.touched else null;
        const parts = self.touched_parts;
        const gradual = trusted and self.gradual;
        self.map_level = self.lake_step;
        self.touched_parts = &.{};
        self.lake_step = false;
        self.gradual = false;
        self.skip_map = trusted and !self.map_moved;
        self.map_rect = if (trusted) self.map_cells else null;
        self.map_cells = null;
        self.last_build = self.build;
        self.build = 0;
        self.touched = null;
        self.map_moved = true;
        errdefer {
            self.last_build = 0;
            self.skip_map = false;
            self.map_rect = null;
        }
        // Nothing added or removed anywhere: the chunks stand as they are.
        const still = if (touched) |t| t.lo[0] > t.hi[0] and total == self.total and
            cover_at == self.cover_start and water_at == self.water_start else false;
        if (still) return null;
        var sorted = try sortTerrainChunks(vertices, cover_start, water_start, segs, touched, parts);
        errdefer sorted.deinit();
        // Cover keeps SDL's winding. Ground and water are turned to Godot's
        // while they are sorted into chunks. Cover patches, for the counts
        // by kind: the buffer's in runs of 192 triangles, a cached meadow
        // patch as one.
        const patches = if (segs.len == 0) try Patch.scan(vertices, cover_start, water_start) else blk: {
            var cover: usize = 0;
            for (segs) |seg| cover += @intFromBool(seg.layer == 1);
            const list = try std.heap.page_allocator.alloc(Patch, cover);
            var at = cover_at + (water_start - cover_start);
            var i: usize = 0;
            for (segs) |seg| if (seg.layer == 1) {
                const sphere = if (frame.segments.get(seg.id)) |info| info.sphere else SegmentInfo.of(1, seg.vertices).sphere;
                list[i] = .{ .sphere = sphere, .first = at, .count = @intCast(seg.vertices.len) };
                at += @intCast(seg.vertices.len);
                i += 1;
            };
            break :blk list;
        };
        return .{ .chunks = sorted, .patches = patches, .cover_at = cover_at, .water_at = water_at, .total = total, .gradual = gradual };
    }
    fn ground(self: *Renderer, first: u32, count: u32) void {
        frame.ground.append(alloc, .{ first, count }) catch {};
        self.stats.add(count);
    }

    pub fn draw(self: *Renderer, moving: []const Vertex, camera: Camera, hud_start: u32, settings: *const @import("../ui/management/preferences.zig").Preferences) !void {
        const p = &self.pasture;
        if (p.pending and p.pixels.len > 0) {
            const expected = @as(usize, p.side) * p.side * 2;
            if (p.pixels.len == expected) {
                if (frame.pasture) |old| alloc.free(old.pixels);
                if (alloc.dupe(u8, p.pixels)) |dup| {
                    frame.pasture = .{ .width = p.side, .height = p.side, .pixels = dup };
                    frame.pasture_serial +%= 1;
                } else |_| {
                    frame.pasture = null;
                }
                p.pending = false;
            }
        }
        frame.pasture_scale = p.uv_scale;
        frame.camera = camera;
        frame.draws.clearRetainingCapacity();
        frame.ground.clearRetainingCapacity();
        frame.instances_out.clearRetainingCapacity();
        frame.far_trees.clearRetainingCapacity();
        frame.kind_counts.reset();
        frame.instances = &.{};
        frame.bones = &.{};
        frame.has_models = false;
        frame.render_scale = prefs.renderScale(settings.render_scale);
        frame.msaa = settings.msaa;
        frame.glow = settings.glow;
        self.stats = .{};
        if (self.models) |b| {
            try b.collect();
            frame.light = b.light;
            frame.seconds = b.seconds;
            frame.has_models = true;
            frame.bones = b.bones.items;
            record(b);
        }
        // Godot culls the ground by chunk itself. Record the same ranges
        // the browser draws so the count by kind stays comparable.
        self.ground(0, self.cover_start);
        if (self.cover_start > 0) frame.kind_counts.add(.terrain, 1, self.cover_start / 3);
        if (camera.graphics[1] > 0) {
            var view = @import("../presentation/rendering/bounds.zig").View.from(camera);
            view.fog_end = policy.clutterDistance(camera.graphics[1]);
            var first: u32 = 0;
            var count: u32 = 0;
            for (self.patches) |patch| {
                if (view.sees(patch.sphere)) {
                    if (count == 0) first = patch.first;
                    count += patch.count;
                } else if (count != 0) {
                    self.ground(first, count);
                    frame.kind_counts.add(.cover, 1, count / 3);
                    count = 0;
                }
            }
            if (count != 0) {
                self.ground(first, count);
                frame.kind_counts.add(.cover, 1, count / 3);
            }
        }
        if (self.models) |b| self.stats.addModels(b);
        if (self.total > self.water_start) {
            const wc = self.total - self.water_start;
            self.ground(self.water_start, wc);
            frame.kind_counts.add(.water, 1, wc / 3);
        }
        frame.cover_start = self.cover_start;
        frame.water_start = self.water_start;
        frame.total = self.total;
        frame.overlay.clearRetainingCapacity();
        try frame.overlay.appendSlice(alloc, moving);
        frame.hud_start = hud_start;
        self.stats.add(@as(u32, @intCast(moving.len)));
    }
};
