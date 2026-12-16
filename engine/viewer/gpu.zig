//! Persistent park geometry, instanced models, streamed overlays and HUD. The screen and the readback test share the same render pass.
const std = @import("std");
pub const sdl = @import("sdl");
pub const Camera = @import("types.zig").Camera;
pub const Vertex = @import("types.zig").Vertex;

const Device = sdl.SDL_GPUDevice;
const Texture = sdl.SDL_GPUTexture;
const Commands = sdl.SDL_GPUCommandBuffer;
const Format = sdl.SDL_GPUTextureFormat;
const Pipeline = sdl.SDL_GPUGraphicsPipeline;
const color_format: Format = sdl.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
const depth_usage = sdl.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET;

comptime {
    std.debug.assert(@sizeOf(Camera) == 144 and @offsetOf(Camera, "sky") == 80);
}

const buffer = @import("gpu_buffer.zig");
const failure = buffer.failure;
const Batch = @import("model_gpu.zig").Batch;

fn makePipeline(device: *Device, color: Format, depth: Format, shadows: bool) !*Pipeline {
    const fragment: []const u8 = if (shadows) &sdl.ground_fragment else &sdl.park_fragment;
    const vs = sdl.SDL_CreateGPUShader(device, &.{
        .code = &sdl.park_vertex,
        .code_size = sdl.park_vertex.len,
        .entrypoint = "main",
        .format = sdl.SDL_GPU_SHADERFORMAT_SPIRV,
        .stage = sdl.SDL_GPU_SHADERSTAGE_VERTEX,
        .num_uniform_buffers = 1,
    }) orelse return failure("Vertex shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, vs);
    const fs = sdl.SDL_CreateGPUShader(device, &.{
        .code = fragment.ptr,
        .code_size = fragment.len,
        .num_samplers = 1,
        .num_uniform_buffers = @intFromBool(shadows),
        .entrypoint = "main",
        .format = sdl.SDL_GPU_SHADERFORMAT_SPIRV,
        .stage = sdl.SDL_GPU_SHADERSTAGE_FRAGMENT,
    }) orelse return failure("Fragment shader creation failed");
    defer sdl.SDL_ReleaseGPUShader(device, fs);

    const attributes = [_]sdl.SDL_GPUVertexAttribute{
        .{ .location = 0, .format = sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(Vertex, "pos") },
        .{ .location = 1, .format = sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(Vertex, "normal") },
        .{ .location = 2, .format = sdl.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4, .offset = @offsetOf(Vertex, "color") },
    };
    return sdl.SDL_CreateGPUGraphicsPipeline(device, &.{
        .vertex_shader = vs,
        .fragment_shader = fs,
        .vertex_input_state = .{
            .vertex_buffer_descriptions = &.{ .pitch = @sizeOf(Vertex) },
            .num_vertex_buffers = 1,
            .vertex_attributes = &attributes,
            .num_vertex_attributes = attributes.len,
        },
        .primitive_type = sdl.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
        .rasterizer_state = .{ .enable_depth_clip = true, .cull_mode = sdl.SDL_GPU_CULLMODE_NONE },
        .depth_stencil_state = .{
            .enable_depth_test = true,
            .enable_depth_write = true,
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
            .has_depth_stencil_target = true,
            .depth_stencil_format = depth,
        },
    }) orelse return failure("Pipeline creation failed");
}

fn target(device: *Device, width: u32, height: u32, format: Format) !*Texture {
    if (width == 0 or height == 0 or @as(u64, width) * height > std.math.maxInt(u32) / 4)
        return error.InvalidDimensions;
    return sdl.SDL_CreateGPUTexture(device, &.{
        .format = format,
        .usage = if (format == color_format) sdl.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET else depth_usage,
        .width = width,
        .height = height,
        .layer_count_or_depth = 1,
        .num_levels = 1,
    }) orelse return failure("Render target allocation failed");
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

fn uploadAtlas(device: *Device) !Binding {
    const a = std.heap.page_allocator;
    var pixels = try @import("png.zig").decode(a, @embedFile("atlas.rgba"));
    defer pixels.deinit(a);
    const atlas = @import("atlas.zig");
    if (pixels.width != atlas.width or pixels.height != atlas.height) return error.InvalidAtlas;
    const image = sdl.SDL_CreateGPUTexture(device, &.{
        .format = color_format,
        .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
        .width = pixels.width,
        .height = pixels.height,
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
    const transfer = sdl.SDL_CreateGPUTransferBuffer(device, &.{
        .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
        .size = @intCast(pixels.pixels.len),
    }) orelse return failure("HUD staging allocation failed");
    defer sdl.SDL_ReleaseGPUTransferBuffer(device, transfer);
    try buffer.stage(device, transfer, pixels.pixels);
    const cmd = try begin(device);
    const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse {
        _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
        return failure("HUD texture copy pass failed");
    };
    sdl.SDL_UploadToGPUTexture(copy, &.{ .transfer_buffer = transfer }, &.{ .texture = image, .w = pixels.width, .h = pixels.height, .d = 1 }, false);
    sdl.SDL_EndGPUCopyPass(copy);
    sdl.SDL_GenerateMipmapsForGPUTexture(cmd, image);
    try submit(cmd);
    return .{ .texture = image, .sampler = sampler };
}

fn releaseAtlas(device: *Device, atlas: Binding) void {
    sdl.SDL_ReleaseGPUTexture(device, atlas.texture);
    sdl.SDL_ReleaseGPUSampler(device, atlas.sampler);
}

const bounds = @import("bounds.zig");
const geo = @import("mesh.zig");

/// Sequential groups share the static upload. Reject whole patches outside
/// the frustum, then join adjacent visible ranges to limit draw calls.
const Patch = struct {
    sphere: bounds.Sphere,
    first: u32,
    count: u32,

    fn scan(vertices: []const Vertex, first: u32, end: u32) ![]Patch {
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

    fn draw(self: Mesh, pass: *sdl.SDL_GPURenderPass) void {
        self.drawRange(pass, 0, self.count);
    }

    fn drawRange(self: Mesh, pass: *sdl.SDL_GPURenderPass, first: u32, count: u32) void {
        if (count == 0) return;
        sdl.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = self.vertices.gpu }, 1);
        sdl.SDL_DrawGPUPrimitives(pass, count, 1, first, 0);
    }
};

pub const Renderer = struct {
    device: *Device,
    window: ?*sdl.SDL_Window,
    pipeline: *Pipeline,
    hud: Binding,
    ground: ?*Pipeline = null,
    color_format: Format,
    models: ?*Batch = null,
    offscreen: ?*Texture,
    depth: *Texture,
    depth_format: Format,
    width: u32,
    height: u32,
    park: Mesh = .{},
    water_start: u32 = 0,
    cover_start: u32 = 0,
    patches: []const Patch = &.{},
    moving: Mesh = .{},
    rendered: bool = false,

    /// Pass null to draw to a fixed-size RGBA texture with no window.
    pub fn init(window: ?*sdl.SDL_Window, width: u32, height: u32) !Renderer {
        const device = sdl.SDL_CreateGPUDevice(sdl.SDL_GPU_SHADERFORMAT_SPIRV, false, "vulkan") orelse return failure("SDL Vulkan device creation failed");
        errdefer sdl.SDL_DestroyGPUDevice(device);
        if (window != null and !sdl.SDL_ClaimWindowForGPUDevice(device, window)) return failure("Claiming window failed");
        errdefer if (window != null) sdl.SDL_ReleaseWindowFromGPUDevice(device, window);
        const color = if (window == null) color_format else sdl.SDL_GetGPUSwapchainTextureFormat(device, window);
        const depth: Format = if (sdl.SDL_GPUTextureSupportsFormat(device, sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, sdl.SDL_GPU_TEXTURETYPE_2D, depth_usage))
            sdl.SDL_GPU_TEXTUREFORMAT_D32_FLOAT
        else
            sdl.SDL_GPU_TEXTUREFORMAT_D16_UNORM;
        const pipeline = try makePipeline(device, color, depth, false);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, pipeline);
        const hud = try uploadAtlas(device);
        errdefer releaseAtlas(device, hud);
        const z = try target(device, width, height, depth);
        errdefer sdl.SDL_ReleaseGPUTexture(device, z);
        return .{
            .device = device,
            .window = window,
            .pipeline = pipeline,
            .hud = hud,
            .color_format = color,
            .width = width,
            .height = height,
            .depth = z,
            .depth_format = depth,
            .offscreen = if (window == null) try target(device, width, height, color) else null,
        };
    }

    pub fn deinit(self: *Renderer) void {
        _ = sdl.SDL_WaitForGPUIdle(self.device);
        releaseAtlas(self.device, self.hud);
        std.heap.page_allocator.free(self.patches);
        self.park.deinit(self.device);
        self.moving.deinit(self.device);
        if (self.offscreen) |image| sdl.SDL_ReleaseGPUTexture(self.device, image);
        sdl.SDL_ReleaseGPUTexture(self.device, self.depth);
        if (self.ground) |ground| sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, ground);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.pipeline);
        if (self.window) |window| sdl.SDL_ReleaseWindowFromGPUDevice(self.device, window);
        sdl.SDL_DestroyGPUDevice(self.device);
    }

    /// Keep the old scenery until its replacement has been submitted.
    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32) !void {
        const patches = try Patch.scan(vertices, cover_start, water_start);
        errdefer std.heap.page_allocator.free(patches);
        std.debug.assert(water_start <= vertices.len and water_start % 3 == 0);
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
        self.water_start = water_start;
        self.cover_start = cover_start;
        std.heap.page_allocator.free(self.patches);
        self.patches = patches;
    }

    pub fn draw(self: *Renderer, moving: []const Vertex, camera: Camera) !void {
        const cmd = try begin(self.device);
        self.record(cmd, moving, camera) catch |err| {
            // SDL forbids canceling after a swapchain image has been acquired.
            _ = sdl.SDL_SubmitGPUCommandBuffer(cmd);
            return err;
        };
        try submit(cmd);
        self.rendered = true;
    }

    fn record(self: *Renderer, cmd: *Commands, moving: []const Vertex, camera: Camera) !void {
        var color = self.offscreen;
        if (self.window) |window| {
            var w: u32 = 0;
            var h: u32 = 0;
            if (!sdl.SDL_WaitAndAcquireGPUSwapchainTexture(cmd, window, &color, &w, &h)) return failure("Acquiring swapchain failed");
            if (color == null) return; // Minimized.
            if (w != self.width or h != self.height) {
                const z = try target(self.device, w, h, self.depth_format);
                sdl.SDL_ReleaseGPUTexture(self.device, self.depth);
                self.depth = z;
                self.width = w;
                self.height = h;
            }
        }
        try self.moving.upload(self.device, cmd, moving);
        if (self.models) |batch| {
            if (self.ground == null) self.ground = try makePipeline(self.device, self.color_format, self.depth_format, true);
            try batch.upload(cmd);
            try batch.cast(cmd, camera);
        }
        const sky = camera.sky;
        const pass = sdl.SDL_BeginGPURenderPass(cmd, &.{
            .texture = color,
            .clear_color = .{ .r = sky[0], .g = sky[1], .b = sky[2], .a = 1 },
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl.SDL_GPU_STOREOP_STORE,
        }, 1, &.{
            .texture = self.depth,
            .clear_depth = 1,
            .load_op = sdl.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl.SDL_GPU_STOREOP_DONT_CARE,
            .stencil_load_op = sdl.SDL_GPU_LOADOP_DONT_CARE,
            .stencil_store_op = sdl.SDL_GPU_STOREOP_DONT_CARE,
            .cycle = true,
        }) orelse return failure("Render pass failed");
        sdl.SDL_BindGPUGraphicsPipeline(pass, if (self.models == null) self.pipeline else self.ground.?);
        if (self.models) |batch| batch.receive(cmd, pass, 0, 0) else sdl.SDL_BindGPUFragmentSamplers(pass, 0, &self.hud, 1);
        sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @sizeOf(Camera));
        self.park.drawRange(pass, 0, self.cover_start);
        if (camera.graphics[1] > 0) {
            var view = bounds.View.from(camera);
            view.fog_end = 24 + 24 * camera.graphics[1];
            var first: u32 = 0;
            var count: u32 = 0;
            for (self.patches) |patch| {
                if (view.sees(patch.sphere)) {
                    if (count == 0) first = patch.first;
                    count += patch.count;
                } else if (count != 0) {
                    self.park.drawRange(pass, first, count);
                    count = 0;
                }
            }
            self.park.drawRange(pass, first, count);
        }
        if (self.models) |batch| {
            batch.draw(cmd, pass, camera);
            // Draw the lakes after the bed and the animals, but before the HUD.
            if (self.park.count > self.water_start) {
                sdl.SDL_BindGPUGraphicsPipeline(pass, self.ground.?);
                batch.receive(cmd, pass, 0, 0);
                sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @sizeOf(Camera));
                self.park.drawRange(pass, self.water_start, self.park.count - self.water_start);
            }
            sdl.SDL_BindGPUGraphicsPipeline(pass, self.pipeline);
            sdl.SDL_BindGPUFragmentSamplers(pass, 0, &self.hud, 1);
            sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @sizeOf(Camera));
        } else self.park.drawRange(pass, self.water_start, self.park.count - self.water_start);
        self.moving.draw(pass);
        sdl.SDL_EndGPURenderPass(pass);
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
