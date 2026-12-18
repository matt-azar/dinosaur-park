//! Static meshes discard their staging memory. Streams cycle both sides
//! of an upload so the driver may still consume the previous frame.
const std = @import("std");
const sdl = @import("sdl");
const Device = sdl.SDL_GPUDevice;
const Commands = sdl.SDL_GPUCommandBuffer;

pub fn failure(comptime cause: []const u8) error{SdlGpu} {
    std.log.err(cause ++ " ({s})", .{sdl.SDL_GetError()});
    return error.SdlGpu;
}

pub fn stage(device: *Device, buf: *sdl.SDL_GPUTransferBuffer, bytes: []const u8) !void {
    const dst = sdl.SDL_MapGPUTransferBuffer(device, buf, true) orelse return failure("Mapping GPU upload failed");
    @memcpy(@as([*]u8, @ptrCast(dst))[0..bytes.len], bytes);
    sdl.SDL_UnmapGPUTransferBuffer(device, buf);
}

pub const Buffer = struct {
    gpu: ?*sdl.SDL_GPUBuffer = null,
    transfer: ?*sdl.SDL_GPUTransferBuffer = null,
    capacity: u32 = 0,

    pub fn releaseStage(self: *Buffer, device: *Device) void {
        if (self.transfer) |buf| sdl.SDL_ReleaseGPUTransferBuffer(device, buf);
        self.transfer = null;
    }

    pub fn deinit(self: *Buffer, device: *Device) void {
        self.releaseStage(device);
        if (self.gpu) |buf| sdl.SDL_ReleaseGPUBuffer(device, buf);
        self.* = .{};
    }

    fn reserve(self: *Buffer, device: *Device, usage: sdl.SDL_GPUBufferUsageFlags, size: u32) !void {
        if (self.transfer != null and size <= self.capacity) return;
        const capacity = @max(size, self.capacity +| (self.capacity / 2));
        const gpu = sdl.SDL_CreateGPUBuffer(device, &.{ .usage = usage, .size = capacity }) orelse return failure("GPU buffer allocation failed");
        errdefer sdl.SDL_ReleaseGPUBuffer(device, gpu);
        const transfer = sdl.SDL_CreateGPUTransferBuffer(device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = capacity,
        }) orelse return failure("Upload buffer allocation failed");
        self.deinit(device);
        self.* = .{ .gpu = gpu, .transfer = transfer, .capacity = capacity };
    }

    /// A static park edit retains unchanged ranges. Pack only the dirty
    /// spans into staging and do not cycle the destination between copies.
    pub fn patchVertices(self: *Buffer, device: *Device, cmd: *Commands, vertices: []const @import("types.zig").Vertex, spans: []const @import("terrain_chunks.zig").Span) !void {
        const stride = @sizeOf(@import("types.zig").Vertex);
        std.debug.assert(vertices.len * stride <= self.capacity);
        var bytes: u32 = 0;
        for (spans) |s| bytes += s.count * stride;
        if (bytes == 0) return;
        const transfer = sdl.SDL_CreateGPUTransferBuffer(device, &.{
            .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
            .size = bytes,
        }) orelse return failure("Park patch allocation failed");
        defer sdl.SDL_ReleaseGPUTransferBuffer(device, transfer);
        const data = sdl.SDL_MapGPUTransferBuffer(device, transfer, false) orelse return failure("Mapping park patch failed");
        const dst: [*]u8 = @ptrCast(data);
        var offset: u32 = 0;
        for (spans) |s| {
            const len = s.count * stride;
            @memcpy(dst[offset..][0..len], std.mem.sliceAsBytes(vertices[s.first..][0..s.count]));
            offset += len;
        }
        sdl.SDL_UnmapGPUTransferBuffer(device, transfer);
        const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse return failure("Park patch copy pass failed");
        offset = 0;
        for (spans) |s| {
            const len = s.count * stride;
            sdl.SDL_UploadToGPUBuffer(copy, &.{ .transfer_buffer = transfer, .offset = offset }, &.{ .buffer = self.gpu, .offset = s.first * stride, .size = len }, false);
            offset += len;
        }
        sdl.SDL_EndGPUCopyPass(copy);
    }

    pub fn upload(self: *Buffer, device: *Device, cmd: *Commands, usage: sdl.SDL_GPUBufferUsageFlags, bytes: []const u8) !void {
        if (bytes.len == 0) return;
        if (bytes.len > std.math.maxInt(u32)) return error.MeshTooLarge;
        const size: u32 = @intCast(bytes.len);
        try self.reserve(device, usage, size);
        try stage(device, self.transfer.?, bytes);
        const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse return failure("GPU buffer copy pass failed");
        sdl.SDL_UploadToGPUBuffer(copy, &.{ .transfer_buffer = self.transfer }, &.{ .buffer = self.gpu, .size = size }, true);
        sdl.SDL_EndGPUCopyPass(copy);
    }
};
