//! Hold each model once on the device. Visible instances share one indexed
//! draw per surface. Only placement and joint matrices change every frame.
const std = @import("std");
const sdl = @import("sdl");
const web = @import("builtin").cpu.arch.isWasm();
const host = @import("host.zig");
const platform = @import("../platform/platform.zig");
const buffer = @import("gpu_buffer.zig");
const Buffer = buffer.Buffer;
const failure = buffer.failure;
const data = @import("../../core/assets/model_data.zig");
const bounds = @import("bounds.zig");
const scenery = @import("../distant_scenery.zig");
const sun = @import("../sun.zig");
const palette = @import("skin_palette.zig");
const layout = @import("vertex_layout.zig");
const types = @import("types.zig");
const Camera = types.Camera;
const Allocator = std.mem.Allocator;
const Vertex = data.Vertex;
const Mat4 = data.Mat4;
const Vec4 = data.Vec4;
const Device = sdl.SDL_GPUDevice;
const Format = sdl.SDL_GPUTextureFormat;
const Pipeline = sdl.SDL_GPUGraphicsPipeline;
const Commands = sdl.SDL_GPUCommandBuffer;
pub const Texture = sdl.SDL_GPUTexture;

pub const Kind = enum(u32) { rigid, dinosaur, person, tree, livestock, contact, fish, cab, rigged_person };
pub const Instance = extern struct {
    world: Mat4,
    tint: Vec4 = @splat(1),
    gait: Vec4 = @splat(0),
    look: Vec4 = @splat(0),
    kind: Kind = .rigid,
    first_joint: u32 = 0,
    spare: [2]u32 = .{ 0, 0 },
};
const Finish = enum(u32) { plain, glass, mineral };
const Params = extern struct {
    base: Vec4,
    cutoff: f32,
    normal_amount: f32,
    orm_amount: f32,
    finish: Finish,
};
const Draw = extern struct { start: u32, seconds: f32, spare: [2]f32 = .{ 0, 0 } };
comptime {
    layout.model.check(Vertex);
    // std430 Placed.info packs kind and first_joint into its first two lanes.
    std.debug.assert(@typeInfo(Kind).@"enum".tag_type == u32 and @typeInfo(Finish).@"enum".tag_type == u32);
    types.checkBlock(Instance, 128, .{
        .{ "world", [16]f32, 0 },
        .{ "tint", [4]f32, 64 },
        .{ "gait", [4]f32, 80 },
        .{ "look", [4]f32, 96 },
        .{ "kind", Kind, 112 },
        .{ "first_joint", u32, 116 },
        .{ "spare", [2]u32, 120 },
    });
    types.checkBlock(Params, 32, .{
        .{ "base", [4]f32, 0 },
        .{ "cutoff", f32, 16 },
        .{ "normal_amount", f32, 20 },
        .{ "orm_amount", f32, 24 },
        .{ "finish", Finish, 28 },
    });
    types.checkBlock(Draw, 16, .{
        .{ "start", u32, 0 },
        .{ "seconds", f32, 4 },
        .{ "spare", [2]f32, 8 },
    });
    // WebGL takes four RGBA32UI texels per joint. The SDL storage
    // buffer takes three rows without the unused homogeneous result.
    std.debug.assert(@sizeOf(palette.Joint) == if (web) 64 else 48);
    std.debug.assert(@sizeOf(Vec4) == 16 and @sizeOf(Mat4) == 4 * @sizeOf(Vec4));
}

const Pass = enum { solid, rigid, canopy, glass, shadow };
fn pipeline(device: *Device, color: Format, depth: Format, pass: Pass, samples: sdl.SDL_GPUSampleCount) !*Pipeline {
    const glass = pass == .glass;
    const depth_only = pass == .shadow;
    const reduced = pass == .canopy or pass == .rigid;
    const fragment: []const u8 = switch (pass) {
        .shadow => &sdl.shadow_fragment,
        .canopy => &sdl.canopy_fragment,
        .rigid => &sdl.rigid_fragment,
        .solid, .glass => &sdl.model_fragment,
    };
    const vertex: []const u8 = if (depth_only) &sdl.shadow_vertex else &sdl.model_vertex;
    const vs = sdl.SDL_CreateGPUShader(device, &.{
        .code = vertex.ptr,
        .code_size = vertex.len,
        .entrypoint = platform.entrypoint,
        .format = platform.shader_format,
        .stage = sdl.SDL_GPU_SHADERSTAGE_VERTEX,
        .num_storage_buffers = 2,
        .num_uniform_buffers = 2,
    }) orelse return failure("Model vertex shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, vs);
    const fs = sdl.SDL_CreateGPUShader(device, &.{
        .code = fragment.ptr,
        .code_size = fragment.len,
        .entrypoint = platform.entrypoint,
        .format = platform.shader_format,
        .stage = sdl.SDL_GPU_SHADERSTAGE_FRAGMENT,
        .num_samplers = if (depth_only or reduced) 1 else 4,
        .num_uniform_buffers = if (depth_only) 1 else if (reduced) 2 else 3,
    }) orelse return failure("Model fragment shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, fs);

    const attrs = comptime layout.model.sdlAttributes(sdl);
    const blend = sdl.SDL_GPUColorTargetBlendState{
        .enable_blend = glass,
        .src_color_blendfactor = sdl.SDL_GPU_BLENDFACTOR_SRC_ALPHA,
        .dst_color_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
        .color_blend_op = sdl.SDL_GPU_BLENDOP_ADD,
        .src_alpha_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE,
        .dst_alpha_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
        .alpha_blend_op = sdl.SDL_GPU_BLENDOP_ADD,
    };
    return sdl.SDL_CreateGPUGraphicsPipeline(device, &.{
        .vertex_shader = vs,
        .fragment_shader = fs,
        .vertex_input_state = .{
            .vertex_buffer_descriptions = &.{ .pitch = layout.model.stride },
            .num_vertex_buffers = 1,
            .vertex_attributes = &attrs,
            .num_vertex_attributes = attrs.len,
        },
        .primitive_type = sdl.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
        .multisample_state = .{ .sample_count = samples },
        .rasterizer_state = .{ .enable_depth_clip = true, .cull_mode = sdl.SDL_GPU_CULLMODE_NONE },
        .depth_stencil_state = .{
            .enable_depth_test = true,
            .enable_depth_write = !glass,
            .compare_op = sdl.SDL_GPU_COMPAREOP_LESS_OR_EQUAL,
        },
        .target_info = .{
            .color_target_descriptions = &.{ .format = color, .blend_state = blend },
            .num_color_targets = if (depth_only) 0 else 1,
            .has_depth_stencil_target = true,
            .depth_stencil_format = depth,
        },
    }) orelse return failure("Model graphics pipeline creation failed");
}

pub const Material = struct {
    albedo: ?*Texture = null,
    normal: ?*Texture = null,
    orm: ?*Texture = null,
    skin: ?*Texture = null,
};
/// The full mesh, the near and far reduced levels, then the dinosaurs' two
/// distance levels (`far2`, `far3` in data/scenery.dpz). The SDL viewer picks
/// up to the far level. The Godot host picks any by projected error.
pub const level_count = 5;
pub const Lod = std.math.IntFittingRange(0, level_count - 1);

const Surface = struct {
    first: [level_count]u32,
    count: [level_count]u32,
    params: Params,
    textures: [3]sdl.SDL_GPUTextureSamplerBinding,
};

// The prefix of each instance range also draws into the shadow map.
// All levels share the same vertex buffer, binding and pose palette.
const Range = struct {
    placements: std.ArrayList(Instance) = .empty,
    start: u32 = 0,
    casters: u32 = 0,
};

pub const Group = struct {
    vertices: Buffer = .{},
    indices: Buffer = .{},
    surfaces: []Surface,
    canopy: bool = false,
    skinned: bool = false,
    ranges: [level_count]Range = @splat(.{}),
    // Only fixed scenery can extend into view from outside the frustum.
    offscreen: std.ArrayList(Instance) = .empty,
    triangles: [level_count]u32,

    fn deinit(self: *Group, a: Allocator, device: *Device) void {
        self.vertices.deinit(device);
        self.indices.deinit(device);
        a.free(self.surfaces);
        for (&self.ranges) |*range| range.placements.deinit(a);
        self.offscreen.deinit(a);
        a.destroy(self);
    }
};

pub const Batch = struct {
    terrain: @import("../terrain.zig").Cache = .{ .allocator = std.heap.page_allocator },
    allocator: Allocator,
    device: *Device,
    solid: *Pipeline,
    canopy: ?*Pipeline = null,
    rigid: ?*Pipeline = null,
    use_reduced: bool = false,
    glass: *Pipeline,
    caster: *Pipeline,
    samples: sdl.SDL_GPUSampleCount = sdl.SDL_GPU_SAMPLECOUNT_1,
    shadow: sdl.SDL_GPUTextureSamplerBinding,
    shadow_format: Format,
    shadow_size: u32 = 0,
    shadow_only: usize = 0,
    light: sun.Light = undefined,
    sampler: *sdl.SDL_GPUSampler,
    clamped: *sdl.SDL_GPUSampler,
    white: *Texture,
    textures: std.ArrayList(*Texture) = .empty,
    groups: std.ArrayList(*Group) = .empty,
    visible: std.ArrayList(Instance) = .empty,
    bones: std.ArrayList(palette.Joint) = .empty,
    instances: Buffer = .{},
    matrices: Buffer = .{},
    seconds: f32 = 0,
    triangles: u64 = 0,
    calls: u32 = 0,
    submitted_triangles: u64 = 0,

    pub fn init(a: Allocator, device: *Device, color: Format, depth: Format) !Batch {
        if (host.bridged) return host.Gpu.batchInit(a);
        const solid = try pipeline(device, color, depth, .solid, sdl.SDL_GPU_SAMPLECOUNT_1);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, solid);
        const glass = try pipeline(device, color, depth, .glass, sdl.SDL_GPU_SAMPLECOUNT_1);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, glass);
        const usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER | sdl.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET;
        const format: Format = if (sdl.SDL_GPUTextureSupportsFormat(device, sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, sdl.SDL_GPU_TEXTURETYPE_2D, usage))
            sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT
        else
            sdl.SDL_GPU_TEXTUREFORMAT_D16_UNORM;
        const caster = try pipeline(device, color, format, .shadow, sdl.SDL_GPU_SAMPLECOUNT_1);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, caster);
        var sampling = sdl.SDL_GPUSamplerCreateInfo{
            .min_filter = sdl.SDL_GPU_FILTER_LINEAR,
            .mag_filter = sdl.SDL_GPU_FILTER_LINEAR,
            .mipmap_mode = sdl.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR,
            .address_mode_u = sdl.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .address_mode_v = sdl.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .address_mode_w = sdl.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .max_lod = 16,
            // Preserve signs, frills and fabric at grazing angles.
            .enable_anisotropy = true,
            .max_anisotropy = 4,
        };
        const sampler = sdl.SDL_CreateGPUSampler(device, &sampling) orelse return failure("Model sampler allocation failed");
        errdefer sdl.SDL_ReleaseGPUSampler(device, sampler);
        sampling.address_mode_u = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        sampling.address_mode_v = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        const clamped = sdl.SDL_CreateGPUSampler(device, &sampling) orelse return failure("Clamped sampler allocation failed");
        errdefer sdl.SDL_ReleaseGPUSampler(device, clamped);
        sampling.enable_anisotropy = false;
        sampling.enable_compare = true;
        sampling.compare_op = sdl.SDL_GPU_COMPAREOP_LESS_OR_EQUAL;
        const compare = sdl.SDL_CreateGPUSampler(device, &sampling) orelse return failure("Shadow sampler allocation failed");
        errdefer sdl.SDL_ReleaseGPUSampler(device, compare);
        var b = Batch{
            .terrain = .{ .allocator = a },
            .allocator = a,
            .device = device,
            .solid = solid,
            .glass = glass,
            .sampler = sampler,
            .clamped = clamped,
            .caster = caster,
            .shadow = .{ .texture = null, .sampler = compare },
            .shadow_format = format,
            .white = undefined,
        };
        errdefer b.textures.deinit(a);
        b.white = try b.texture(1, 1, &.{ 255, 255, 255, 255 });
        return b;
    }

    pub fn deinit(self: *Batch) void {
        const a = self.allocator;
        _ = sdl.SDL_WaitForGPUIdle(self.device);
        for (self.groups.items) |mesh| mesh.deinit(a, self.device);
        self.groups.deinit(a);
        self.terrain.deinit();
        for (self.textures.items) |image| sdl.SDL_ReleaseGPUTexture(self.device, image);
        self.textures.deinit(a);
        self.matrices.deinit(self.device);
        self.instances.deinit(self.device);
        self.visible.deinit(a);
        self.bones.deinit(a);
        sdl.SDL_ReleaseGPUSampler(self.device, self.shadow.sampler);
        if (self.shadow.texture) |old| sdl.SDL_ReleaseGPUTexture(self.device, old);
        if (self.rigid) |p| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, p);
        if (self.canopy) |p| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, p);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.caster);
        sdl.SDL_ReleaseGPUSampler(self.device, self.sampler);
        sdl.SDL_ReleaseGPUSampler(self.device, self.clamped);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.solid);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.glass);
    }

    /// Color and depth in the park pass must agree. The sun has its own
    /// single-sample depth target, independent of the view.
    pub fn configure(self: *Batch, color: Format, depth: Format, samples: sdl.SDL_GPUSampleCount, low_reduced: bool) !void {
        if (low_reduced and self.canopy == null) {
            std.debug.assert(samples == sdl.SDL_GPU_SAMPLECOUNT_1);
            self.canopy = try pipeline(self.device, color, depth, .canopy, samples);
        }
        if (low_reduced and self.rigid == null) self.rigid = try pipeline(self.device, color, depth, .rigid, samples);
        self.use_reduced = low_reduced;
        if (self.samples == samples) return;
        const solid = try pipeline(self.device, color, depth, .solid, samples);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, solid);
        const glass = try pipeline(self.device, color, depth, .glass, samples);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.solid);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.glass);
        self.solid = solid;
        self.glass = glass;
        self.samples = samples;
    }

    /// A successful upload transfers texture ownership to the batch. The
    /// caller may free the decoded pixels before the first frame is drawn.
    pub fn texture(self: *Batch, width: u32, height: u32, rgba: []const u8) !*Texture {
        if (width == 0 or width > 8192 or height == 0 or height > 8192 or rgba.len != width * height * 4) return error.InvalidDimensions;
        try self.textures.ensureUnusedCapacity(self.allocator, 1);
        if (host.bridged) return host.Gpu.texture(self, width, height, rgba);
        const levels = std.math.log2_int(u32, @max(width, height)) + @as(u32, 1);
        const image = sdl.SDL_CreateGPUTexture(self.device, &.{
            .format = sdl.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
            .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
            .width = width,
            .height = height,
            .layer_count_or_depth = 1,
            .num_levels = levels,
        }) orelse return failure("Model texture allocation failed");
        errdefer sdl.SDL_ReleaseGPUTexture(self.device, image);
        const transfer = sdl.SDL_CreateGPUTransferBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = @intCast(rgba.len),
        }) orelse return failure("Texture staging allocation failed");
        defer sdl.SDL_ReleaseGPUTransferBuffer(self.device, transfer);
        try buffer.stage(self.device, transfer, rgba);
        const cmd = sdl.SDL_AcquireGPUCommandBuffer(self.device) orelse return failure("Texture command allocation failed");
        const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse {
            _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
            return failure("Texture copy pass failed");
        };
        sdl.SDL_UploadToGPUTexture(copy, &.{ .transfer_buffer = transfer }, &.{ .texture = image, .w = width, .h = height, .d = 1 }, false);
        sdl.SDL_EndGPUCopyPass(copy);
        if (levels > 1) sdl.SDL_GenerateMipmapsForGPUTexture(cmd, image);
        if (!sdl.SDL_SubmitGPUCommandBuffer(cmd)) return failure("Texture submission failed");
        self.textures.appendAssumeCapacity(image);
        return image;
    }

    pub fn model(self: *Batch, mesh: *const data.Model, maps: []const Material) !*Group {
        return self.modelWithLevel(mesh, maps, null);
    }

    pub fn modelWithLevel(self: *Batch, mesh: *const data.Model, maps: []const Material, level: ?scenery.Level) !*Group {
        return self.modelWithLevels(mesh, maps, level, null);
    }

    pub fn modelWithLevels(self: *Batch, mesh: *const data.Model, maps: []const Material, level: ?scenery.Level, smallest: ?scenery.Level) !*Group {
        return self.modelWithChain(mesh, maps, &.{ level, smallest });
    }

    /// `levels[k]` is level k + 1, finest first. A missing level has no
    /// triangles and placing an instance there falls back to the full mesh.
    pub fn modelWithChain(self: *Batch, mesh: *const data.Model, maps: []const Material, levels: []const ?scenery.Level) !*Group {
        if (mesh.surfaces.len != maps.len or mesh.indices.len % 3 != 0 or levels.len >= level_count) return error.InvalidSurface;
        const a = self.allocator;
        try self.groups.ensureUnusedCapacity(a, 1);
        const g = try a.create(Group);
        g.* = .{
            .surfaces = a.alloc(Surface, mesh.surfaces.len) catch |err| {
                a.destroy(g);
                return err;
            },
            .triangles = @splat(0),
            .skinned = mesh.bones.len != 0,
        };
        g.triangles[0] = @intCast(mesh.indices.len / 3);
        errdefer g.deinit(a, self.device);
        // All levels share the same material slots. After the full mesh each
        // level has its own index range, in which every surface, glass
        // included, has its own offset.
        var cursor: [level_count]u32 = @splat(0);
        var next: u32 = @intCast(mesh.indices.len);
        for (levels, 1..) |maybe, k| {
            cursor[k] = next;
            if (maybe) |l| next += @intCast(l.indices.len);
        }
        for (g.surfaces, mesh.surfaces, maps, 0..) |*dst, src, images, i| {
            const sampler = if (src.repeat) self.sampler else self.clamped;
            dst.* = .{
                .first = @splat(0),
                .count = @splat(0),
                .params = .{
                    .base = src.factor,
                    .cutoff = if (src.alpha_mode == .MASK) src.cutoff else 0,
                    .normal_amount = if (images.normal != null) 0.85 else 0,
                    .orm_amount = if (images.orm != null) 1 else 0,
                    .finish = if (src.alpha_mode == .BLEND) .glass else if (src.property("park_finish") == 1) .mineral else .plain,
                },
                .textures = .{
                    .{ .texture = images.albedo orelse self.white, .sampler = sampler },
                    .{ .texture = images.skin orelse images.normal orelse self.white, .sampler = sampler },
                    .{ .texture = images.orm orelse self.white, .sampler = sampler },
                },
            };
            dst.first[0] = src.first;
            dst.count[0] = src.count;
            for (levels, 1..) |maybe, k| {
                const count = if (maybe) |l| l.counts[i] else 0;
                dst.first[k] = cursor[k];
                dst.count[k] = count;
                cursor[k] += count;
            }
        }
        var scratch = std.heap.ArenaAllocator.init(a);
        defer scratch.deinit();
        var indices = mesh.indices;
        var any = false;
        for (levels) |maybe| any = any or maybe != null;
        if (any) {
            var parts: [level_count][]const u32 = undefined;
            parts[0] = indices;
            for (levels, 1..) |maybe, k| {
                parts[k] = if (maybe) |l| l.indices else &.{};
                g.triangles[k] = @intCast(parts[k].len / 3);
            }
            indices = try std.mem.concat(scratch.allocator(), u32, parts[0 .. levels.len + 1]);
        } else if (mesh.bones.len != 0 and mesh.surfaces.len == 1 and g.triangles[0] > 4000) {
            const reduced = try bounds.reducedIndices(scratch.allocator(), mesh);
            if (reduced.len != 0 and reduced.len < indices.len * 3 / 4) {
                g.triangles[1] = @intCast(reduced.len / 3);
                g.surfaces[0].first[1] = @intCast(mesh.indices.len);
                g.surfaces[0].count[1] = @intCast(reduced.len);
                indices = try std.mem.concat(scratch.allocator(), u32, &.{ indices, reduced });
            }
        }
        if (host.bridged) return host.Gpu.model(self, g, mesh.vertices, indices);
        const cmd = sdl.SDL_AcquireGPUCommandBuffer(self.device) orelse return failure("Mesh command allocation failed");
        {
            errdefer _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
            try g.vertices.upload(self.device, cmd, sdl.SDL_GPU_BUFFERUSAGE_VERTEX, std.mem.sliceAsBytes(mesh.vertices));
            try g.indices.upload(self.device, cmd, sdl.SDL_GPU_BUFFERUSAGE_INDEX, std.mem.sliceAsBytes(indices));
        }
        if (!sdl.SDL_SubmitGPUCommandBuffer(cmd)) return failure("Mesh submission failed");
        g.vertices.releaseStage(self.device);
        g.indices.releaseStage(self.device);
        self.groups.appendAssumeCapacity(g);
        return g;
    }

    /// Unlike the visible mesh estimate, this includes off-camera shadow
    /// casters, excludes culled surfaces and applies the chosen LOD.
    pub fn countDraw(self: *Batch, indices: u32, instances: u32) void {
        self.calls += 1;
        self.submitted_triangles += @as(u64, indices / 3) * instances;
    }

    pub fn reset(self: *Batch, seconds: f32) void {
        self.seconds = seconds;
        self.triangles = 0;
        self.calls = 0;
        self.submitted_triangles = 0;
        self.bones.clearRetainingCapacity();
        self.visible.clearRetainingCapacity();
        self.shadow_only = 0;
        for (self.groups.items) |g| {
            g.offscreen.clearRetainingCapacity();
            for (&g.ranges) |*range| {
                range.placements.clearRetainingCapacity();
                range.casters = 0;
            }
        }
    }

    pub fn place(self: *Batch, g: *Group, item: Instance, sphere: bounds.Sphere, distant: bool) !void {
        return self.placeLevel(g, item, sphere, @intFromBool(distant));
    }

    pub fn placeLevel(self: *Batch, g: *Group, item: Instance, sphere: bounds.Sphere, requested: Lod) !void {
        const lod = if (g.triangles[requested] != 0) requested else 0;
        const range = &g.ranges[lod];
        try range.placements.append(self.allocator, item);
        if (item.kind != .contact and item.kind != .fish and self.light.covers(sphere)) {
            const items = range.placements.items;
            if (range.casters < items.len - 1) std.mem.swap(Instance, &items[range.casters], &items[items.len - 1]);
            range.casters += 1;
        }
        self.triangles += g.triangles[lod];
    }

    pub fn pose(self: *Batch, g: *Group, item: Instance, skin: []const Mat4, sphere: bounds.Sphere, distant: bool) !void {
        return self.poseLevel(g, item, skin, sphere, @intFromBool(distant));
    }

    pub fn poseLevel(self: *Batch, g: *Group, item: Instance, skin: []const Mat4, sphere: bounds.Sphere, level: Lod) !void {
        return self.poseAs(.dinosaur, g, item, skin, sphere, level);
    }

    /// A skinned instance of the given kind: `.dinosaur` for animals and the
    /// owner, `.rigged_person` for a guest or worker painted like the crowd.
    pub fn poseAs(self: *Batch, kind: Kind, g: *Group, item: Instance, skin: []const Mat4, sphere: bounds.Sphere, level: Lod) !void {
        var skinned = item;
        skinned.kind = kind;
        skinned.first_joint = @intCast(self.bones.items.len);
        try palette.append(&self.bones, self.allocator, skin);
        try self.placeLevel(g, skinned, sphere, level);
    }

    pub fn collect(self: *Batch) !void {
        self.visible.clearRetainingCapacity();
        // [outside camera | drawn and casting | drawn only] keeps a single
        // instance stream and a single draw per surface in each pass.
        for (self.groups.items) |g| {
            try self.visible.appendSlice(self.allocator, g.offscreen.items);
            self.shadow_only += g.offscreen.items.len;
            for (&g.ranges) |*range| {
                range.start = @intCast(self.visible.items.len);
                try self.visible.appendSlice(self.allocator, range.placements.items);
            }
        }
    }

    pub fn upload(self: *Batch, cmd: *Commands) !void {
        try self.collect();
        if (self.visible.items.len == 0) return;
        const usage = sdl.SDL_GPU_BUFFERUSAGE_GRAPHICS_STORAGE_READ;
        if (self.bones.items.len == 0) try self.bones.append(self.allocator, palette.pack(data.identity));
        try self.instances.upload(self.device, cmd, usage, std.mem.sliceAsBytes(self.visible.items));
        try self.matrices.upload(self.device, cmd, usage, std.mem.sliceAsBytes(self.bones.items));
    }

    pub fn cast(self: *Batch, cmd: *Commands, camera: Camera) !void {
        const size = sun.mapSize(camera.graphics[0]);
        if (size != self.shadow_size) {
            const texture_new = sdl.SDL_CreateGPUTexture(self.device, &.{
                .format = self.shadow_format,
                .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER | sdl.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET,
                .width = size,
                .height = size,
                .layer_count_or_depth = 1,
                .num_levels = 1,
            }) orelse return failure("Model shadow allocation failed");
            if (self.shadow.texture) |old| sdl.SDL_ReleaseGPUTexture(self.device, old);
            self.shadow.texture = texture_new;
            self.shadow_size = size;
        } else if (self.light.bias == 0) return;
        const pass = sdl.SDL_BeginGPURenderPass(cmd, null, 0, &.{
            .texture = self.shadow.texture,
            .clear_depth = 1,
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl.SDL_GPU_STOREOP_STORE,
            .stencil_load_op = sdl.SDL_GPU_LOADOP_DONT_CARE,
            .stencil_store_op = sdl.SDL_GPU_STOREOP_DONT_CARE,
            .cycle = true,
        }) orelse return failure("Shadow pass failed");
        defer sdl.SDL_EndGPURenderPass(pass);
        if (self.light.bias == 0) return;
        var sun_camera = camera;
        sun_camera.mvp = self.light.projection;
        self.drawPass(cmd, pass, sun_camera, .shadow);
    }

    pub fn receive(self: *Batch, cmd: *Commands, pass: *sdl.SDL_GPURenderPass, texture_slot: u32, slot: u32) void {
        sdl.SDL_BindGPUFragmentSamplers(pass, texture_slot, &self.shadow, 1);
        sdl.SDL_PushGPUFragmentUniformData(cmd, slot, &self.light, @offsetOf(sun.Light, "inv_radius"));
    }

    pub fn draw(self: *Batch, cmd: *Commands, pass: *sdl.SDL_GPURenderPass, camera: Camera) void {
        self.drawPass(cmd, pass, camera, .solid);
        if (self.use_reduced) {
            self.drawPass(cmd, pass, camera, .rigid);
            self.drawPass(cmd, pass, camera, .canopy);
        }
        self.drawPass(cmd, pass, camera, .glass);
    }

    fn drawPass(self: *Batch, cmd: *Commands, pass: *sdl.SDL_GPURenderPass, camera: Camera, mode: Pass) void {
        if (self.visible.items.len == 0) return;
        const storage = [_]?*sdl.SDL_GPUBuffer{ self.instances.gpu, self.matrices.gpu };
        const glass = mode == .glass;
        const reduced = mode == .canopy or mode == .rigid;
        const shadow = mode == .shadow;
        sdl.SDL_BindGPUGraphicsPipeline(pass, switch (mode) {
            .solid => self.solid,
            .rigid => self.rigid.?,
            .canopy => self.canopy.?,
            .glass => self.glass,
            .shadow => self.caster,
        });
        if (!shadow) {
            if (!reduced) self.receive(cmd, pass, 3, 1);
            sdl.SDL_PushGPUFragmentUniformData(cmd, if (reduced) 1 else 2, &camera.lights, @sizeOf(types.Lights));
        }
        sdl.SDL_BindGPUVertexStorageBuffers(pass, 0, &storage, storage.len);
        sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @offsetOf(Camera, "lights"));
        for (self.groups.items) |g| for (&g.ranges, 0..) |*range, lod| {
            // Glass and depth always use their own pipelines. Only
            // opaque colors can opt in to a cheaper fragment shader.
            if (!shadow and !glass) {
                const color_pass: Pass = if (!self.use_reduced or g.skinned) .solid else if (g.canopy) .canopy else if (lod == 2) .rigid else .solid;
                if (mode != color_pass) continue;
            }
            const extra: u32 = if (shadow and lod == 0) @intCast(g.offscreen.items.len) else 0;
            const count: u32 = if (shadow) range.casters + extra else @intCast(range.placements.items.len);
            if (count == 0) continue;
            var bound = false;
            for (g.surfaces) |*surface| {
                if ((surface.params.finish == .glass) != glass) continue;
                if (!bound) {
                    const info = Draw{ .start = range.start - extra, .seconds = self.seconds };
                    sdl.SDL_PushGPUVertexUniformData(cmd, 1, &info, @sizeOf(Draw));
                    sdl.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = g.vertices.gpu }, 1);
                    sdl.SDL_BindGPUIndexBuffer(pass, &.{ .buffer = g.indices.gpu }, sdl.SDL_GPU_INDEXELEMENTSIZE_32BIT);
                    bound = true;
                }
                sdl.SDL_BindGPUFragmentSamplers(pass, 0, &surface.textures, if (shadow or reduced) 1 else surface.textures.len);
                sdl.SDL_PushGPUFragmentUniformData(cmd, 0, &surface.params, @sizeOf(Params));
                sdl.SDL_DrawGPUIndexedPrimitives(pass, surface.count[lod], count, surface.first[lod], 0, 0);
                self.countDraw(surface.count[lod], count);
            }
        };
    }
};
