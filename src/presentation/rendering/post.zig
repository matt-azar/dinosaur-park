//! Scale the resolved scene and apply optional effects before the HUD.
const sdl = @import("sdl");
const platform = @import("../platform/platform.zig");
const failure = @import("gpu_buffer.zig").failure;
const Device = sdl.SDL_GPUDevice;

pub const Post = struct {
    device: *Device,
    pipeline: *sdl.SDL_GPUGraphicsPipeline,
    sampler: *sdl.SDL_GPUSampler,

    pub fn init(device: *Device, color: sdl.SDL_GPUTextureFormat) !Post {
        const vs = sdl.SDL_CreateGPUShader(device, &.{
            .code = &sdl.post_vertex,
            .code_size = sdl.post_vertex.len,
            .entrypoint = platform.entrypoint,
            .format = platform.shader_format,
            .stage = sdl.SDL_GPU_SHADERSTAGE_VERTEX,
        }) orelse return failure("Post vertex shader creation failed");
        defer sdl.SDL_ReleaseGPUShader(device, vs);
        const fs = sdl.SDL_CreateGPUShader(device, &.{
            .code = &sdl.post_fragment,
            .code_size = sdl.post_fragment.len,
            .entrypoint = platform.entrypoint,
            .format = platform.shader_format,
            .stage = sdl.SDL_GPU_SHADERSTAGE_FRAGMENT,
            .num_samplers = 1,
            .num_uniform_buffers = 1,
        }) orelse return failure("Post fragment shader creation failed");
        defer sdl.SDL_ReleaseGPUShader(device, fs);
        const sampler = sdl.SDL_CreateGPUSampler(device, &.{
            .min_filter = sdl.SDL_GPU_FILTER_LINEAR,
            .mag_filter = sdl.SDL_GPU_FILTER_LINEAR,
            .address_mode_u = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
            .address_mode_v = sdl.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
        }) orelse return failure("Post sampler creation failed");
        errdefer sdl.SDL_ReleaseGPUSampler(device, sampler);
        const pipeline = sdl.SDL_CreateGPUGraphicsPipeline(device, &.{
            .vertex_shader = vs,
            .fragment_shader = fs,
            .primitive_type = sdl.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
            .rasterizer_state = .{ .enable_depth_clip = true, .cull_mode = sdl.SDL_GPU_CULLMODE_NONE },
            .target_info = .{
                .color_target_descriptions = &.{ .format = color },
                .num_color_targets = 1,
            },
        }) orelse return failure("Post pipeline creation failed");
        return .{ .device = device, .pipeline = pipeline, .sampler = sampler };
    }

    pub fn deinit(self: *Post) void {
        sdl.SDL_ReleaseGPUGraphicsPipeline(self.device, self.pipeline);
        sdl.SDL_ReleaseGPUSampler(self.device, self.sampler);
    }

    pub fn draw(self: *Post, cmd: *sdl.SDL_GPUCommandBuffer, pass: *sdl.SDL_GPURenderPass, source: *sdl.SDL_GPUTexture, glow: bool, fxaa: bool) void {
        const options = [4]u32{ @intFromBool(glow), @intFromBool(fxaa), 0, 0 };
        sdl.SDL_BindGPUGraphicsPipeline(pass, self.pipeline);
        sdl.SDL_BindGPUFragmentSamplers(pass, 0, &.{ .texture = source, .sampler = self.sampler }, 1);
        sdl.SDL_PushGPUFragmentUniformData(cmd, 0, &options, @sizeOf(@TypeOf(options)));
        sdl.SDL_DrawGPUPrimitives(pass, 3, 1, 0, 0);
    }
};
