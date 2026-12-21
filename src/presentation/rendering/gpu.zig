//! Persistent park geometry, instanced models, streamed overlays and HUD. The screen and the readback test share the same frame path.
const std = @import("std");
pub const sdl = @import("sdl");
const layout = @import("vertex_layout.zig");
const platform = @import("../platform/platform.zig");
pub const Camera = @import("types.zig").Camera;
pub const DrawStats = @import("types.zig").DrawStats;
pub const Vertex = @import("types.zig").Vertex;

const Device = sdl.SDL_GPUDevice;
const Texture = sdl.SDL_GPUTexture;
const Commands = sdl.SDL_GPUCommandBuffer;
const Format = sdl.SDL_GPUTextureFormat;
const Pipeline = sdl.SDL_GPUGraphicsPipeline;
const color_format: Format = sdl.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
const depth_usage = sdl.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET;

comptime {
    layout.terrain.check(Vertex);
}

const buffer = @import("gpu_buffer.zig");
const failure = buffer.failure;
const Batch = @import("model_gpu.zig").Batch;

const ScenePass = enum { park, ground, low_ground };

fn makePipeline(device: *Device, color: Format, depth: ?Format, mode: ScenePass, samples: sdl.SDL_GPUSampleCount) !*Pipeline {
    const fragment: []const u8 = switch (mode) {
        .park => &sdl.park_fragment,
        .ground => &sdl.ground_fragment,
        .low_ground => &sdl.low_ground_fragment,
    };
    const vs = sdl.SDL_CreateGPUShader(device, &.{
        .code = &sdl.park_vertex,
        .code_size = sdl.park_vertex.len,
        .entrypoint = platform.entrypoint,
        .format = platform.shader_format,
        .stage = sdl.SDL_GPU_SHADERSTAGE_VERTEX,
        .num_samplers = 1,
        .num_uniform_buffers = 2,
    }) orelse return failure("Vertex shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, vs);
    const fs = sdl.SDL_CreateGPUShader(device, &.{
        .code = fragment.ptr,
        .code_size = fragment.len,
        .num_samplers = if (mode == .low_ground) 1 else 3,
        .num_uniform_buffers = if (mode == .ground) 2 else 1,
        .entrypoint = platform.entrypoint,
        .format = platform.shader_format,
        .stage = sdl.SDL_GPU_SHADERSTAGE_FRAGMENT,
    }) orelse return failure("Fragment shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, fs);

    const attributes = comptime layout.terrain.sdlAttributes(sdl);
    return sdl.SDL_CreateGPUGraphicsPipeline(device, &.{
        .vertex_shader = vs,
        .fragment_shader = fs,
        .vertex_input_state = .{
            .vertex_buffer_descriptions = &.{ .pitch = layout.terrain.stride },
            .num_vertex_buffers = 1,
            .vertex_attributes = &attributes,
            .num_vertex_attributes = attributes.len,
        },
        .primitive_type = sdl.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
        .rasterizer_state = .{ .enable_depth_clip = true, .cull_mode = sdl.SDL_GPU_CULLMODE_NONE },
        .multisample_state = .{ .sample_count = samples },
        .depth_stencil_state = .{
            .enable_depth_test = depth != null,
            .enable_depth_write = depth != null,
            .compare_op = sdl.SDL_GPU_COMPAREOP_LESS_OR_EQUAL,
        },
        .target_info = .{
            .color_target_descriptions = &.{ .format = color, .blend_state = .{
                .enable_blend = true,
                .src_color_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE,
                .dst_color_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
                .color_blend_op = sdl.SDL_GPU_BLENDOP_ADD,
                .src_alpha_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE,
                .dst_alpha_blendfactor = sdl.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
                .alpha_blend_op = sdl.SDL_GPU_BLENDOP_ADD,
            } },
            .num_color_targets = 1,
            .has_depth_stencil_target = depth != null,
            .depth_stencil_format = depth orelse sdl.SDL_GPU_TEXTUREFORMAT_INVALID,
        },
    }) orelse return failure("Pipeline creation failed");
}

const Samples = sdl.SDL_GPUSampleCount;
const single = sdl.SDL_GPU_SAMPLECOUNT_1;
const Preference = @import("../../ui/management/preferences.zig").Preferences;
const prefs = @import("../../ui/management/preferences.zig");
const Post = @import("post.zig").Post;

fn target(device: *Device, width: u32, height: u32, format: Format, usage: sdl.SDL_GPUTextureUsageFlags, samples: Samples) !*Texture {
    if (width == 0 or height == 0 or @as(u64, width) * height > std.math.maxInt(u32) / 4) return error.InvalidDimensions;
    return sdl.SDL_CreateGPUTexture(device, &.{
        .format = format,
        .usage = usage,
        .width = width,
        .height = height,
        .layer_count_or_depth = 1,
        .num_levels = 1,
        .sample_count = samples,
    }) orelse return failure("Render target allocation failed");
}

const Viewport = struct {
    width: u32,
    height: u32,
    samples: Samples,
    fxaa: bool,
    composite: bool,

    fn select(renderer: *const Renderer, pref: *const Preference) Viewport {
        const eighths = prefs.render_eighths[@min(pref.render_scale, prefs.render_eighths.len - 1)];
        const samples = renderer.sample_modes[pref.msaa];
        return .{
            .width = @max(1, (renderer.width * eighths + 4) / 8),
            .height = @max(1, (renderer.height * eighths + 4) / 8),
            .samples = samples,
            .fxaa = pref.msaa != 0 and samples == single,
            .composite = eighths != 8 or pref.glow or pref.msaa != 0,
        };
    }
};

/// The default Medium path still renders directly into the swapchain.
/// Effects and scaled views use a sampled texture before the native-size HUD.
const Targets = struct {
    view: Viewport,
    depth: *Texture,
    color: ?*Texture = null,
    multi: ?*Texture = null,

    fn init(renderer: *const Renderer, view: Viewport) !Targets {
        const device = renderer.device;
        const w = view.width;
        const h = view.height;
        const z = try target(device, w, h, renderer.depth_format, depth_usage, view.samples);
        var result = Targets{ .view = view, .depth = z };
        errdefer result.deinit(device);
        const usage = sdl.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET;
        if (view.composite) result.color = try target(device, w, h, renderer.color_format, usage | sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER, single);
        if (view.samples != single) result.multi = try target(device, w, h, renderer.color_format, usage, view.samples);
        return result;
    }

    fn deinit(self: Targets, device: *Device) void {
        sdl.SDL_ReleaseGPUTexture(device, self.depth);
        if (self.color) |image| sdl.SDL_ReleaseGPUTexture(device, image);
        if (self.multi) |image| sdl.SDL_ReleaseGPUTexture(device, image);
    }
};

fn selectSamples(device: *Device, color: Format, depth: Format) [3]Samples {
    var choices: [3]Samples = @splat(single);
    for ([_]Samples{ sdl.SDL_GPU_SAMPLECOUNT_2, sdl.SDL_GPU_SAMPLECOUNT_4 }, 1..) |n, i| {
        choices[i] = if (sdl.SDL_GPUTextureSupportsSampleCount(device, color, n) and sdl.SDL_GPUTextureSupportsSampleCount(device, depth, n)) n else choices[i - 1];
    }
    return choices;
}

fn begin(device: *Device) !*Commands {
    return sdl.SDL_AcquireGPUCommandBuffer(device) orelse return failure("Command buffer allocation failed");
}

fn submit(cmd: *Commands) !void {
    if (!sdl.SDL_SubmitGPUCommandBuffer(cmd)) return failure("Submitting GPU commands failed");
}

// UI images and white glyph masks share one premultiplied texture.
// Two mip levels beyond the base keep samples inside the baked gutters.
const Binding = sdl.SDL_GPUTextureSamplerBinding;

fn uploadLandscape(device: *Device) !Binding {
    const tile = @import("land_paint.zig");
    const pixels = try tile.generate(std.heap.page_allocator);
    defer std.heap.page_allocator.free(pixels);
    const image = sdl.SDL_CreateGPUTexture(device, &.{
        .format = color_format,
        .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
        .width = tile.side,
        .height = tile.side,
        .layer_count_or_depth = 1,
        .num_levels = tile.levels,
    }) orelse return failure("Landscape texture allocation failed");
    errdefer sdl.SDL_ReleaseGPUTexture(device, image);
    const sampler = sdl.SDL_CreateGPUSampler(device, &.{
        .min_filter = sdl.SDL_GPU_FILTER_LINEAR,
        .mag_filter = sdl.SDL_GPU_FILTER_LINEAR,
        .mipmap_mode = sdl.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR,
        .address_mode_u = sdl.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
        .address_mode_v = sdl.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
        .max_lod = tile.levels - 1,
        .enable_anisotropy = true,
        .max_anisotropy = 4,
    }) orelse return failure("Landscape sampler allocation failed");
    errdefer sdl.SDL_ReleaseGPUSampler(device, sampler);
    try uploadPixels(device, image, tile.side, tile.side, 0, 0, pixels, true);
    return .{ .texture = image, .sampler = sampler };
}

fn uploadAtlas(device: *Device) !Binding {
    const a = std.heap.page_allocator;
    var pixels = try @import("../../core/assets/png.zig").decode(a, @embedFile("../../viewer/atlas.rgba"));
    defer pixels.deinit(a);
    const atlas = @import("../../viewer/atlas.zig");
    if (pixels.width != atlas.width or pixels.height != atlas.height) return error.InvalidAtlas;
    const image = sdl.SDL_CreateGPUTexture(device, &.{
        .format = color_format,
        .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
        .width = pixels.width,
        .height = @import("../../ui/font.zig").texture_height,
        .layer_count_or_depth = 1,
        .num_levels = 3,
    }) orelse return failure("HUD texture allocation failed");
    errdefer sdl.SDL_ReleaseGPUTexture(device, image);
    const sampler = sdl.SDL_CreateGPUSampler(device, &.{
        .min_filter = sdl.SDL_GPU_FILTER_LINEAR,
        .mag_filter = sdl.SDL_GPU_FILTER_LINEAR,
        .mipmap_mode = sdl.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR,
        .address_mode_u = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
        .address_mode_v = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
        .max_lod = 2,
    }) orelse return failure("HUD sampler allocation failed");
    errdefer sdl.SDL_ReleaseGPUSampler(device, sampler);
    try uploadPixels(device, image, pixels.width, pixels.height, 0, 0, pixels.pixels, true);
    const font = @import("../../ui/font.zig");
    var office = try @import("../../core/assets/png.zig").decode(a, @embedFile("../../viewer/office.rgba"));
    defer office.deinit(a);
    if (office.width != 1024 or office.height != font.office_h) return error.InvalidAtlas;
    try uploadPixels(device, image, office.width, office.height, font.office_x, font.office_y, office.pixels, true);
    return .{ .texture = image, .sampler = sampler };
}

fn uploadPixels(device: *Device, image: *Texture, width: u32, height: u32, x: u32, y: u32, bytes: []const u8, mipmaps: bool) !void {
    const transfer = sdl.SDL_CreateGPUTransferBuffer(device, &.{
        .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
        .size = @intCast(bytes.len),
    }) orelse return failure("Texture staging allocation failed");
    defer sdl.SDL_ReleaseGPUTransferBuffer(device, transfer);
    try buffer.stage(device, transfer, bytes);
    const cmd = try begin(device);
    const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse {
        _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
        return failure("Texture copy pass failed");
    };
    sdl.SDL_UploadToGPUTexture(copy, &.{ .transfer_buffer = transfer }, &.{ .texture = image, .x = x, .y = y, .w = width, .h = height, .d = 1 }, false);
    sdl.SDL_EndGPUCopyPass(copy);
    if (mipmaps) sdl.SDL_GenerateMipmapsForGPUTexture(cmd, image);
    try submit(cmd);
}

fn releaseImage(device: *Device, atlas: Binding) void {
    sdl.SDL_ReleaseGPUTexture(device, atlas.texture);
    sdl.SDL_ReleaseGPUSampler(device, atlas.sampler);
}

const bounds = @import("bounds.zig");
const chunks = @import("terrain_chunks.zig");
const geo = @import("mesh.zig");

/// Sequential groups share the static upload. Reject whole patches outside
/// the frustum, then join adjacent visible ranges to limit draw calls.
pub const Patch = struct {
    sphere: bounds.Sphere,
    first: u32,
    count: u32,

    pub fn scan(vertices: []const Vertex, first: u32, end: u32) ![]Patch {
        const stride = 192 * 3;
        const list = try std.heap.page_allocator.alloc(Patch, std.math.divCeil(u32, end - first, stride) catch unreachable);
        var start = first;
        for (list) |*patch| {
            const finish = @min(end, start + stride);
            var lo = vertices[start].pos;
            var hi = lo;
            for (vertices[start..finish]) |v| {
                inline for (0..3) |i| {
                    lo[i] = @min(lo[i], v.pos[i]);
                    hi[i] = @max(hi[i], v.pos[i]);
                }
            }
            const half = geo.mul(geo.sub(hi, lo), 0.5);
            patch.* = .{
                .first = start,
                .count = finish - start,
                .sphere = .{ .center = geo.add(lo, half), .radius = @sqrt(geo.dot(half, half)) + 0.2 },
            };
            start = finish;
        }
        return list;
    }
};

const Mesh = struct {
    vertices: buffer.Buffer = .{},
    count: u32 = 0,

    fn deinit(self: *Mesh, device: *Device) void {
        self.vertices.deinit(device);
    }

    fn upload(self: *Mesh, device: *Device, cmd: *Commands, vertices: []const Vertex) !void {
        if (vertices.len % 3 != 0) return error.IncompleteTriangle;
        try self.vertices.upload(device, cmd, sdl.SDL_GPU_BUFFERUSAGE_VERTEX, std.mem.sliceAsBytes(vertices));
        self.count = @intCast(vertices.len);
    }

    fn draw(self: Mesh, stats: *DrawStats, pass: *sdl.SDL_GPURenderPass) void {
        self.drawRange(stats, pass, 0, self.count);
    }

    fn drawTerrain(self: Mesh, stats: *DrawStats, pass: *sdl.SDL_GPURenderPass, ranges: []const chunks.Range, view: *const bounds.View, start: u32, end: u32) void {
        var runs = chunks.Runs{ .ranges = ranges, .cursor = start, .end = end };
        const first = runs.next(view) orelse return;
        self.drawRange(stats, pass, first.first, first.count);
        while (runs.next(view)) |run| {
            sdl.SDL_DrawGPUPrimitives(pass, run.count, 1, run.first, 0);
            stats.add(run.count);
        }
    }

    fn drawRange(self: Mesh, stats: *DrawStats, pass: *sdl.SDL_GPURenderPass, first: u32, count: u32) void {
        if (count == 0) return;
        sdl.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = self.vertices.gpu }, 1);
        sdl.SDL_DrawGPUPrimitives(pass, count, 1, first, 0);
        stats.add(count);
    }
};

pub const Renderer = if (@import("host.zig").bridged) @import("host.zig").Gpu.Renderer else Desktop;

const Desktop = struct {
    stats: DrawStats = .{},
    device: *Device,
    window: ?*sdl.SDL_Window,
    pipeline: *Pipeline,
    hud: Binding,
    landscape: Binding,
    shore: ?*Texture = null,
    ground: ?*Pipeline = null,
    low_ground: ?*Pipeline = null,
    color_format: Format,
    models: ?*Batch = null,
    offscreen: ?*Texture,
    targets: ?Targets = null,
    sample_modes: [3]Samples,
    post: ?Post = null,
    overlay: ?*Pipeline = null,
    depth_format: Format,
    width: u32,
    height: u32,
    park: Mesh = .{},
    pasture: @import("../wild_cover.zig").Pasture = .{},
    water_start: u32 = 0,
    cover_start: u32 = 0,
    ranges: []const chunks.Range = &.{},
    patches: []const Patch = &.{},
    moving: Mesh = .{},
    rendered: bool = false,

    /// Pass null to draw to a fixed-size RGBA texture with no window.
    pub fn init(window: ?*sdl.SDL_Window, width: u32, height: u32) !Renderer {
        const device = sdl.SDL_CreateGPUDevice(platform.shader_format, false, platform.driver) orelse return failure("SDL " ++ platform.driver ++ " device creation failed");
        errdefer sdl.SDL_DestroyGPUDevice(device);
        if (window != null and !sdl.SDL_ClaimWindowForGPUDevice(device, window)) return failure("Claiming window failed");
        errdefer if (window != null) sdl.SDL_ReleaseWindowFromGPUDevice(device, window);
        const color = if (window == null) color_format else sdl.SDL_GetGPUSwapchainTextureFormat(device, window);
        const depth: Format = if (sdl.SDL_GPUTextureSupportsFormat(device, sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, sdl.SDL_GPU_TEXTURETYPE_2D, depth_usage))
            sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT
        else
            sdl.SDL_GPU_TEXTUREFORMAT_D16_UNORM;
        const pipeline = try makePipeline(device, color, depth, .park, single);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, pipeline);
        const hud = try uploadAtlas(device);
        errdefer releaseImage(device, hud);
        const landscape = try uploadLandscape(device);
        errdefer releaseImage(device, landscape);
        return .{
            .device = device,
            .window = window,
            .pipeline = pipeline,
            .hud = hud,
            .landscape = landscape,
            .color_format = color,
            .width = width,
            .height = height,
            .sample_modes = selectSamples(device, color, depth),
            .depth_format = depth,
            .offscreen = if (window == null) try target(device, width, height, color, sdl.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET, single) else null,
        };
    }

    pub fn deinit(self: *Renderer) void {
        _ = sdl.SDL_WaitForGPUIdle(self.device);
        releaseImage(self.device, self.hud);
        releaseImage(self.device, self.landscape);
        if (self.shore) |tex| sdl.SDL_ReleaseGPUTexture(self.device, tex);
        std.heap.page_allocator.free(self.patches);
        std.heap.page_allocator.free(self.ranges);
        self.pasture.deinit(self.device);
        self.park.deinit(self.device);
        self.moving.deinit(self.device);
        if (self.offscreen) |image| sdl.SDL_ReleaseGPUTexture(self.device, image);
        if (self.targets) |t| t.deinit(self.device);
        if (self.post) |*post| post.deinit();
        if (self.overlay) |overlay| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, overlay);
        if (self.low_ground) |ground| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, ground);
        if (self.ground) |ground| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, ground);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.pipeline);
        if (self.window) |window| sdl.SDL_ReleaseWindowFromGPUDevice(self.device, window);
        sdl.SDL_DestroyGPUDevice(self.device);
    }

    // Rebind after switching from models. Before a park opens, use the
    // existing HUD image for the title screen's unused shoreline slot.
    fn bindLandscape(self: *Renderer, pass: *sdl.SDL_GPURenderPass, cmd: *Commands) void {
        const layers = [_]Binding{ self.landscape, .{ .texture = self.shore orelse self.hud.texture, .sampler = self.hud.sampler } };
        sdl.SDL_BindGPUFragmentSamplers(pass, 1, &layers, layers.len);
        self.pasture.bind(pass, cmd, self.hud.sampler);
    }

    // Both static draws (before and after models) use the same bindings.
    fn bindGround(self: *Renderer, pass: *sdl.SDL_GPURenderPass, cmd: *Commands, camera: *const Camera, mode: ScenePass) void {
        const shader = switch (mode) {
            .park => self.pipeline,
            .ground => self.ground.?,
            .low_ground => self.low_ground.?,
        };
        sdl.SDL_BindGPUGraphicsPipeline(pass, shader);
        if (mode == .low_ground) {
            sdl.SDL_BindGPUFragmentSamplers(pass, 0, &self.landscape, 1);
            self.pasture.bind(pass, cmd, self.hud.sampler);
        } else {
            if (self.models) |batch| batch.receive(cmd, pass, 0, 0) else sdl.SDL_BindGPUFragmentSamplers(pass, 0, &self.hud, 1);
            self.bindLandscape(pass, cmd);
        }
        sdl.SDL_PushGPUVertexUniformData(cmd, 0, camera, @offsetOf(Camera, "lights"));
        sdl.SDL_PushGPUFragmentUniformData(cmd, @intFromBool(mode == .ground), &camera.lights, @sizeOf(@import("types.zig").Lights));
    }

    /// Keep the old scenery until its replacement has been submitted.
    pub fn uploadMap(self: *Renderer, m: *const @import("park").map.Map) !void {
        const font = @import("../../ui/font.zig");
        if (m.n <= 0 or m.n > font.max_cells) return error.InvalidMapSize;
        const n: u32 = @intCast(m.n);
        const chart = @import("../../ui/hud/minimap.zig");
        const image_data = try chart.Texture.prepare(std.heap.page_allocator, m);
        defer std.heap.page_allocator.free(image_data.storage);
        try uploadPixels(self.device, self.hud.texture.?, image_data.side, image_data.side, 0, font.map_y, image_data.detail, true);
        const pixels = image_data.shore;
        @import("../terrain.zig").shoreHeights(m, pixels);
        const shore = sdl.SDL_CreateGPUTexture(self.device, &.{
            .format = color_format,
            .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
            .width = n,
            .height = n,
            .layer_count_or_depth = 1,
            .num_levels = 1,
        }) orelse return failure("Shoreline texture allocation failed");
        errdefer sdl.SDL_ReleaseGPUTexture(self.device, shore);
        try uploadPixels(self.device, shore, n, n, 0, 0, pixels, false);
        if (self.shore) |old| sdl.SDL_ReleaseGPUTexture(self.device, old);
        self.shore = shore;
        self.pasture.invalidate();
    }

    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32) !void {
        const patches = try Patch.scan(vertices, cover_start, water_start);
        errdefer std.heap.page_allocator.free(patches);
        std.debug.assert(water_start <= vertices.len and water_start % 3 == 0);
        const a = std.heap.page_allocator;
        const ranges = if (self.models) |batch| try batch.terrain.snapshot(a, cover_start, water_start, vertices.len) else &.{};
        errdefer a.free(ranges);
        if (ranges.len != 0 and ranges.len == self.ranges.len and vertices.len <= self.park.vertices.capacity / @sizeOf(Vertex)) {
            const scratch = try a.alloc(chunks.Span, ranges.len + 1);
            defer a.free(scratch);
            const spans = chunks.changes(scratch, self.ranges, ranges, @intCast(vertices.len));
            const cmd = try begin(self.device);
            self.park.vertices.patchVertices(self.device, cmd, vertices, spans) catch |err| {
                _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
                return err;
            };
            try submit(cmd);
            self.park.count = @intCast(vertices.len);
        } else {
            const cmd = try begin(self.device);
            var park: Mesh = .{};
            errdefer park.deinit(self.device);
            park.upload(self.device, cmd, vertices) catch |err| {
                _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
                return err;
            };
            try submit(cmd);
            park.vertices.releaseStage(self.device);
            self.park.deinit(self.device);
            self.park = park;
        }
        self.water_start = water_start;
        self.cover_start = cover_start;
        std.heap.page_allocator.free(self.patches);
        std.heap.page_allocator.free(self.ranges);
        self.patches = patches;
        self.ranges = ranges;
    }

    fn configure(self: *Renderer, settings: *const Preference) !Targets {
        const view = Viewport.select(self, settings);
        if (self.targets) |t| if (std.meta.eql(t.view, view)) return t;
        const next = try Targets.init(self, view);
        errdefer next.deinit(self.device);
        if (view.composite) {
            if (self.post == null) self.post = try Post.init(self.device, self.color_format);
            if (self.overlay == null) self.overlay = try makePipeline(self.device, self.color_format, null, .park, single);
        }
        const old = if (self.targets) |t| t.view.samples else single;
        if (old != view.samples) {
            const replacement = try makePipeline(self.device, self.color_format, self.depth_format, .park, view.samples);
            sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.pipeline);
            self.pipeline = replacement;
            if (self.ground) |ground| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, ground);
            self.ground = null;
        }
        if (self.targets) |t| t.deinit(self.device);
        self.targets = next;
        return next;
    }

    pub fn describe(self: *const Renderer) void {
        const view = (self.targets orelse return).view;
        std.debug.print("VIEW scene={d}x{d} output={d}x{d} samples={d} fxaa={} composite={}\n", .{
            view.width, view.height, self.width, self.height, @as(u32, 1) << @intCast(view.samples), view.fxaa, view.composite,
        });
    }

    pub fn draw(self: *Renderer, moving: []const Vertex, camera: Camera, hud_start: u32, settings: *const Preference) !void {
        const cmd = try begin(self.device);
        self.record(cmd, moving, camera, hud_start, settings) catch |err| {
            // SDL forbids canceling after a swapchain image has been acquired.
            _ = sdl.SDL_SubmitGPUCommandBuffer(cmd);
            return err;
        };
        try submit(cmd);
        self.rendered = true;
    }

    fn record(self: *Renderer, cmd: *Commands, moving: []const Vertex, camera: Camera, hud_start: u32, settings: *const Preference) !void {
        var color = self.offscreen;
        if (self.window) |window| {
            var w: u32 = 0;
            var h: u32 = 0;
            if (!sdl.SDL_WaitAndAcquireGPUSwapchainTexture(cmd, window, &color, &w, &h)) return failure("Acquiring swapchain failed");
            if (color == null) return; // Minimized.
            self.width = w;
            self.height = h;
        }
        const frame = try self.configure(settings);
        try self.pasture.upload(self.device, cmd);
        self.stats = .{};
        try self.moving.upload(self.device, cmd, moving);
        var mode: ScenePass = .park;
        if (self.models) |batch| {
            // Custom can change detail or shadows without resizing. The
            // specialized pipeline is single-sample and survives MSAA changes.
            const low = settings.surface == 0 and settings.water == 0 and !settings.effects and settings.shadow == 0 and frame.view.samples == single;
            mode = if (low) .low_ground else .ground;
            const slot = if (low) &self.low_ground else &self.ground;
            if (slot.* == null) slot.* = try makePipeline(self.device, self.color_format, self.depth_format, mode, frame.view.samples);
            try batch.configure(self.color_format, self.depth_format, frame.view.samples, low and settings.quality == 0);
            try batch.upload(cmd);
            try batch.cast(cmd, camera);
        }
        const sky = camera.sky;
        const pass = sdl.SDL_BeginGPURenderPass(cmd, &.{
            .texture = frame.multi orelse frame.color orelse color,
            .clear_color = .{ .r = sky[0], .g = sky[1], .b = sky[2], .a = 1 },
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = if (frame.multi != null) sdl.SDL_GPU_STOREOP_RESOLVE else sdl.SDL_GPU_STOREOP_STORE,
            .resolve_texture = frame.color,
            .cycle = frame.view.composite,
            .cycle_resolve_texture = frame.multi != null,
        }, 1, &.{
            .texture = frame.depth,
            .clear_depth = 1,
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl.SDL_GPU_STOREOP_DONT_CARE,
            .stencil_load_op = sdl.SDL_GPU_LOADOP_DONT_CARE,
            .stencil_store_op = sdl.SDL_GPU_STOREOP_DONT_CARE,
            .cycle = true,
        }) orelse return failure("Render pass failed");
        self.bindGround(pass, cmd, &camera, mode);
        var terrain_view = bounds.View.from(camera);
        if (camera.fog_start >= camera.fog_end) terrain_view.fog_end = 0;
        const split = self.ranges.len / 2;
        self.park.drawTerrain(&self.stats, pass, self.ranges[0..split], &terrain_view, 0, self.cover_start);
        if (camera.graphics[1] > 0) {
            var view = terrain_view;
            view.fog_end = 24 + 24 * camera.graphics[1];
            var first: u32 = 0;
            var count: u32 = 0;
            for (self.patches) |patch| {
                if (view.sees(patch.sphere)) {
                    if (count == 0) first = patch.first;
                    count += patch.count;
                } else if (count != 0) {
                    self.park.drawRange(&self.stats, pass, first, count);
                    count = 0;
                }
            }
            self.park.drawRange(&self.stats, pass, first, count);
        }
        if (self.models) |batch| {
            batch.draw(cmd, pass, camera);
            self.stats.addModels(batch);
            // Draw the lakes after the bed and the animals, but before the HUD.
            if (self.park.count > self.water_start) {
                self.bindGround(pass, cmd, &camera, mode);
                // Keep the full reflection pass in a single draw. Splitting
                // water on Intel UHD changed pixels between paused MSAA
                // frames in the street view. Low uses the simpler shader.
                const water = if (mode == .low_ground) self.ranges[split..] else &.{};
                self.park.drawTerrain(&self.stats, pass, water, &terrain_view, self.water_start, self.park.count);
            }
            sdl.SDL_BindGPUGraphicsPipeline(pass, self.pipeline);
            sdl.SDL_BindGPUFragmentSamplers(pass, 0, &self.hud, 1);
            self.bindLandscape(pass, cmd);
            sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @offsetOf(Camera, "lights"));
            sdl.SDL_PushGPUFragmentUniformData(cmd, 0, &camera.lights, @sizeOf(@import("types.zig").Lights));
        } else self.park.drawRange(&self.stats, pass, self.water_start, self.park.count - self.water_start);
        if (frame.color) |image| {
            self.moving.drawRange(&self.stats, pass, 0, hud_start);
            sdl.SDL_EndGPURenderPass(pass);
            const final = sdl.SDL_BeginGPURenderPass(cmd, &.{
                .texture = color,
                .load_op = sdl.SDL_GPU_LOADOP_DONT_CARE,
                .store_op = sdl.SDL_GPU_STOREOP_STORE,
            }, 1, null) orelse return failure("Compositing failed");
            self.post.?.draw(cmd, final, image, settings.glow, frame.view.fxaa);
            self.stats.add(3);
            if (hud_start != self.moving.count) {
                sdl.SDL_BindGPUGraphicsPipeline(final, self.overlay.?);
                sdl.SDL_BindGPUFragmentSamplers(final, 0, &self.hud, 1);
                self.bindLandscape(final, cmd);
                sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @offsetOf(Camera, "lights"));
                sdl.SDL_PushGPUFragmentUniformData(cmd, 0, &camera.lights, @sizeOf(@import("types.zig").Lights));
                self.moving.drawRange(&self.stats, final, hud_start, self.moving.count - hud_start);
            }
            sdl.SDL_EndGPURenderPass(final);
        } else {
            self.moving.draw(&self.stats, pass);
            sdl.SDL_EndGPURenderPass(pass);
        }
    }

    /// Synchronous, only for offscreen checks. Rows start at the upper left.
    pub fn readback(self: *Renderer, bytes: []u8) !void {
        const image = self.offscreen orelse return error.WindowReadback;
        if (!self.rendered) return error.NoFrame;
        const size = self.width * self.height * 4;
        if (bytes.len != size) return error.InvalidReadbackSize;
        const download = sdl.SDL_CreateGPUTransferBuffer(self.device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD,
            .size = size,
        }) orelse return failure("Readback buffer allocation failed");
        defer sdl.SDL_ReleaseGPUTransferBuffer(self.device, download);
        const cmd = try begin(self.device);
        const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse {
            _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
            return failure("Readback pass failed");
        };
        sdl.SDL_DownloadFromGPUTexture(copy, &.{
            .texture = image,
            .w = self.width,
            .h = self.height,
            .d = 1,
        }, &.{ .transfer_buffer = download });
        sdl.SDL_EndGPUCopyPass(copy);
        const fence = sdl.SDL_SubmitGPUCommandBufferAndAcquireFence(cmd) orelse return failure("Readback submission failed");
        defer sdl.SDL_ReleaseGPUFence(self.device, fence);
        if (!sdl.SDL_WaitForGPUFences(self.device, true, &fence, 1)) return failure("Waiting for readback failed");
        const src = sdl.SDL_MapGPUTransferBuffer(self.device, download, false) orelse return failure("Mapping readback failed");
        @memcpy(bytes, @as([*]const u8, @ptrCast(src))[0..size]);
        sdl.SDL_UnmapGPUTransferBuffer(self.device, download);
    }
};
