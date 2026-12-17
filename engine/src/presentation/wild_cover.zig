//! GrazeMarks in the standalone viewer. One filtered byte per pasture
//! patch, shared by terrain and meadow blades. Tree crowns have their own
//! instance fields and use the same refresh interval. Neither rewrites the
//! terrain nor changes a plant's simulated clock.
const std = @import("std");
const sdl = @import("sdl");
const park = @import("park");
const buffer = @import("rendering/gpu_buffer.zig");
const Simulation = @import("../game/simulation/simulation.zig").Simulation;
const HZ = @import("../integration/clock.zig").HZ;
const Device = sdl.SDL_GPUDevice;
const Command = sdl.SDL_GPUCommandBuffer;
const alloc = std.heap.page_allocator;

pub const Pasture = struct {
    second: ?u64 = null,
    pixels: []u8 = &.{},
    uv_scale: f32 = 0,
    side: u32 = 1,
    pending: bool = true,
    capacity: u32 = 0,
    texture: ?*sdl.SDL_GPUTexture = null,
    staging: ?*sdl.SDL_GPUTransferBuffer = null,

    pub fn deinit(self: *Pasture, device: *Device) void {
        alloc.free(self.pixels);
        self.release(device);
        self.* = .{};
    }

    pub fn invalidate(self: *Pasture) void {
        self.second = null;
    }

    pub fn refresh(self: *Pasture, s: *const Simulation) !bool {
        const second = s.time.tick / HZ;
        if (self.second == second) return false;
        if (s.population) |*p| {
            const grass = &p.herd.kernel.pasture;
            if (grass.side > 0) {
                try self.sample(grass, park.world.get().map.cellSize());
                self.second = second;
                return true;
            }
        }
        self.uv_scale = 0;
        self.second = second;
        return true;
    }

    fn sample(self: *Pasture, grass: *const park.animals.Pasture, cell: f64) !void {
        if (self.pixels.len != grass.left.len) {
            self.pixels = try alloc.realloc(self.pixels, grass.left.len);
            self.side = @intCast(grass.side);
            self.pending = true;
        }
        // Do not sample the path flags at a corner. A patch can be partly
        // paved. The ground shader already knows which fragments are grass.
        var used = false;
        for (self.pixels, grass.left, grass.then) |*dst, left, then| {
            const quantity = @as(f64, left) + (grass.clock - then) / grass.regrow;
            const value: u8 = @intFromFloat(@round(255 * std.math.clamp(1 - quantity, 0, 1)));
            if (!self.pending and dst.* != value) self.pending = true;
            dst.* = value;
            used = used or value != 0;
        }
        const width = cell * @as(f64, @floatFromInt(grass.patch)) * @as(f64, @floatFromInt(grass.side));
        self.uv_scale = if (used) @floatCast(1 / width) else 0;
    }

    fn release(self: *Pasture, device: *Device) void {
        if (self.texture) |t| sdl.SDL_ReleaseGPUTexture(device, t);
        if (self.staging) |b| sdl.SDL_ReleaseGPUTransferBuffer(device, b);
    }

    pub fn upload(self: *Pasture, device: *Device, cmd: *Command) !void {
        if (!self.pending) return;
        if (self.capacity != self.side) {
            const tex = sdl.SDL_CreateGPUTexture(device, &.{
                .usage = sdl.SDL_GPU_TEXTUREUSAGE_SAMPLER,
                .format = sdl.SDL_GPU_TEXTUREFORMAT_R8_UNORM,
                .width = self.side,
                .height = self.side,
                .layer_count_or_depth = 1,
                .num_levels = 1,
            }) orelse return buffer.failure("Allocating pasture texture failed");
            errdefer sdl.SDL_ReleaseGPUTexture(device, tex);
            const stage = sdl.SDL_CreateGPUTransferBuffer(device, &.{
                .usage = sdl.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD,
                // SDL's upload minimum also applies to the title's 1×1 fallback.
                .size = @max(4, self.side * self.side),
            }) orelse return buffer.failure("Allocating pasture upload failed");
            self.release(device);
            self.texture = tex;
            self.staging = stage;
            self.capacity = self.side;
        }
        // The title and an island without a herd bind a neutral pixel.
        try buffer.stage(device, self.staging.?, if (self.pixels.len == 0) &.{0} else self.pixels);
        const copy = sdl.SDL_BeginGPUCopyPass(cmd) orelse return buffer.failure("Pasture texture copy failed");
        sdl.SDL_UploadToGPUTexture(copy, &.{ .transfer_buffer = self.staging }, &.{ .texture = self.texture, .w = self.side, .h = self.side, .d = 1 }, true);
        sdl.SDL_EndGPUCopyPass(copy);
        self.pending = false;
    }

    pub fn bind(self: *const Pasture, pass: *sdl.SDL_GPURenderPass, cmd: *Command, sampler: ?*sdl.SDL_GPUSampler) void {
        const scale = [4]f32{ self.uv_scale, 0, 0, 0 };
        sdl.SDL_BindGPUVertexSamplers(pass, 0, &.{ .texture = self.texture, .sampler = sampler }, 1);
        sdl.SDL_PushGPUVertexUniformData(cmd, 1, &scale, @sizeOf(@TypeOf(scale)));
    }
};

const draw = @import("rendering/model_gpu.zig");
const data = @import("../core/assets/model_data.zig");
const geo = @import("rendering/mesh.zig");

/// The leaf atlases omit most of the trunk behind the canopy. A fully
/// stripped tree therefore needs a solid snag. Both render passes use
/// this one mesh, scaled to each tree's original crown and turned with it.
pub fn snag(batch: *draw.Batch) !*draw.Group {
    var scratch = std.heap.ArenaAllocator.init(batch.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var mesh = geo.Mesh.init(arena);
    try mesh.reserve(320);
    const a = geo.Vec{ 0, -0.05, 0 };
    const b = geo.Vec{ 0.014, 0.14, -0.009 };
    const c = geo.Vec{ -0.015, 0.39, 0.008 };
    const d = geo.Vec{ 0.035, 0.65, 0.016 };
    try mesh.tube(a, b, 0.086, 0.042, 7, 0x655748);
    try mesh.tube(b, c, 0.043, 0.035, 7, 0x867769);
    try mesh.tube(c, d, 0.036, 0.023, 6, 0x988976);
    try mesh.tube(d, .{ -0.04, 0.85, -0.025 }, 0.025, 0.009, 5, 0xa19682);
    for (0..7) |i| {
        const n: f32 = @floatFromInt(i);
        const turn = n * 2.39996;
        const root = geo.add(c, geo.mul(geo.sub(d, c), n / 6));
        const span = 1 - 0.062 * n;
        const bend = geo.local(root, turn, .{ -0.027, 0.08, 0.16 * span });
        const fork = geo.local(bend, turn, .{ 0.034, 0.12, 0.09 * span });
        const tip = geo.local(fork, turn, .{ -0.042, 0.055, 0.085 * span });
        try mesh.tube(root, bend, span * 0.024, span * 0.016, 4, 0x908172);
        try mesh.tube(bend, fork, span * 0.017, span * 0.009, 4, 0xa49884);
        try mesh.tube(fork, tip, span * 0.010, 0, 3, 0xb6a795);
        if (i % 2 == 0) try mesh.tube(bend, geo.local(bend, turn, .{ -0.12 * span, 0.068, 0.036 }), 0.011, 0, 4, 0xa69888);
    }
    const vertices = try arena.alloc(data.Vertex, mesh.vertices.items.len);
    const indices = try arena.alloc(u32, vertices.len);
    for (vertices, indices, mesh.vertices.items, 0..) |*v, *index, src, i| {
        v.* = .{ .position = src.pos, .normal = src.normal, .color = src.color };
        index.* = @intCast(i);
    }
    return batch.model(&.{
        .vertices = vertices,
        .indices = indices,
        .surfaces = &.{.{ .first = 0, .count = @intCast(indices.len) }},
        .min = .{ -0.45, -0.05, -0.45 },
        .max = .{ 0.45, 1.0, 0.45 },
    }, &.{.{}});
}
