//! One resident triangle list for the park and one streamed list for actors
//! and HUD. The screen and the readback test share the same render pass.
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
    std.debug.assert(@sizeOf(Camera) == 96 and @offsetOf(Camera, "sky") == 80);
}

fn failure(comptime cause: []const u8) error{SdlGpu} {
    std.log.err(cause ++ " ({s})", .{sdl.SDL_GetError()});
    return error.SdlGpu;
}

fn makePipeline(device: *Device, color: Format, depth: Format) !*Pipeline {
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
        .code = &sdl.park_fragment,
        .code_size = sdl.park_fragment.len,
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
            .color_target_descriptions = &.{ .format = color },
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

const Mesh = struct {
    vertices: ?*sdl.SDL_GPUBuffer = null,
    transfer: ?*sdl.SDL_GPUTransferBuffer = null,
    capacity: u32 = 0,
    count: u32 = 0,

    fn deinit(self: Mesh, device: *Device) void {
        if (self.transfer) |buf| sdl.SDL_ReleaseGPUTransferBuffer(device, buf);
        if (self.vertices) |verts| sdl.SDL_ReleaseGPUBuffer(device, verts);
    }

    fn reserve(self: *Mesh, device: *Device, size: u32) !void {
        if (size <= self.capacity) return;
        const capacity = @max(size, self.capacity +| (self.capacity / 2));
        const verts = sdl.SDL_CreateGPUBuffer(device, &.{
            .usage = sdl.SDL_GPU_BUFFERUSAGE_VERTEX,
            .size = capacity,
        }) orelse return failure("Vertex buffer allocation failed");
        errdefer sdl.SDL_ReleaseGPUBuffer(device, verts);
        const transfer = sdl.SDL_CreateGPUTransferBuffer(device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = capacity,
        }) orelse return failure("Upload buffer allocation failed");
        self.deinit(device);
        self.* = .{ .vertices = verts, .transfer = transfer, .capacity = capacity };
    }

    fn upload(self: *Mesh, device: *Device, cmd: *Commands, vertices: []const Vertex) !void {
        if (vertices.len % 3 != 0) return error.IncompleteTriangle;
        if (vertices.len > std.math.maxInt(u32) / @sizeOf(Vertex)) return error.MeshTooLarge;
        if (vertices.len != 0) {
            const data = std.mem.sliceAsBytes(vertices);
            const size: u32 = @intCast(data.len);
            try self.reserve(device, size);

            // Both buffers cycle if the previous frame is still reading them.
            const dst = sdl.SDL_MapGPUTransferBuffer(device, self.transfer, true) orelse return failure("Mapping vertex upload failed");
            @memcpy(@as([*]u8, @ptrCast(dst))[0..data.len], data);
            sdl.SDL_UnmapGPUTransferBuffer(device, self.transfer);
            const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse return failure("Vertex copy pass failed");
            sdl.SDL_UploadToGPUBuffer(copy, &.{ .transfer_buffer = self.transfer }, &.{ .buffer = self.vertices, .size = size }, true);
            sdl.SDL_EndGPUCopyPass(copy);
        }
        self.count = @intCast(vertices.len);
    }

    fn draw(self: Mesh, pass: *sdl.SDL_GPURenderPass) void {
        if (self.count == 0) return;
        sdl.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = self.vertices }, 1);
        sdl.SDL_DrawGPUPrimitives(pass, self.count, 1, 0, 0);
    }
};

pub const Renderer = struct {
    device: *Device,
    window: ?*sdl.SDL_Window,
    pipeline: *Pipeline,
    offscreen: ?*Texture,
    depth: *Texture,
    depth_format: Format,
    width: u32,
    height: u32,
    park: Mesh = .{},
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
        const pipeline = try makePipeline(device, color, depth);
        errdefer sdl.SDL_ReleaseGPUGraphicsPipeline(device, pipeline);
        const z = try target(device, width, height, depth);
        errdefer sdl.SDL_ReleaseGPUTexture(device, z);
        return .{
            .device = device,
            .window = window,
            .pipeline = pipeline,
            .width = width,
            .height = height,
            .depth = z,
            .depth_format = depth,
            .offscreen = if (window == null) try target(device, width, height, color) else null,
        };
    }

    pub fn deinit(self: *Renderer) void {
        _ = sdl.SDL_WaitForGPUIdle(self.device);
        self.park.deinit(self.device);
        self.moving.deinit(self.device);
        if (self.offscreen) |image| sdl.SDL_ReleaseGPUTexture(self.device, image);
        sdl.SDL_ReleaseGPUTexture(self.device, self.depth);
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.pipeline);
        if (self.window) |window| sdl.SDL_ReleaseWindowFromGPUDevice(self.device, window);
        sdl.SDL_DestroyGPUDevice(self.device);
    }

    /// Keep the old scenery until its replacement has been submitted.
    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex) !void {
        const cmd = try begin(self.device);
        var park: Mesh = .{};
        errdefer park.deinit(self.device);
        park.upload(self.device, cmd, vertices) catch |err| {
            _ = sdl.SDL_CancelGPUCommandBuffer(cmd);
            return err;
        };
        try submit(cmd);
        if (park.transfer) |upload| sdl.SDL_ReleaseGPUTransferBuffer(self.device, upload);
        park.transfer = null;
        self.park.deinit(self.device);
        self.park = park;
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
        sdl.SDL_BindGPUGraphicsPipeline(pass, self.pipeline);
        sdl.SDL_PushGPUVertexUniformData(cmd, 0, &camera, @sizeOf(Camera));
        self.park.draw(pass);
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
