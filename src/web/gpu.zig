//! WebGL2 receives the desktop camera, terrain, animated instances, light
//! matrices and HUD. The browser owns GL names and synchronous GPU uploads.
const std = @import("std");
const park = @import("park");
const sdl = @import("sdl");
const device_api = @import("../presentation/rendering/gpu.zig");
const gpu = @import("../presentation/rendering/model_gpu.zig");
const Patch = device_api.Patch;
const Camera = device_api.Camera;
const Vertex = device_api.Vertex;
const types = @import("../core/assets/model_data.zig");
const sun = @import("../presentation/sun.zig");
const alloc = std.heap.wasm_allocator;

extern "browser" fn landPaint(side: u32, rgba: [*]const u8) void;
extern "browser" fn atlasImage(width: u32, height: u32, pixels: [*]const u8, rows: u32, office: [*]const u8, ox: u32, oy: u32, oh: u32) void;
extern "browser" fn createTexture(w: u32, h: u32, rgba: [*]const u8) ?*gpu.Texture;
extern "browser" fn createMesh(vertices: [*]const types.Vertex, count: usize, indices: [*]const u32, n: usize) ?*sdl.SDL_GPUBuffer;
extern "browser" fn shoreMap(side: u32, rgba: [*]const u8) void;
extern "browser" fn minimap(y: u32, size: u32, pixels: [*]const u8) void;
extern "browser" fn terrain(vertices: [*]const Vertex, count: usize) bool;
extern "browser" fn graze(size: u32, pixels: [*]const u8) void;
extern "browser" fn startFrame(camera: *const Camera, grazing: f32, msaa: u32, scale: f32, glow: bool) void;
extern "browser" fn prepareModels(light: *const sun.Light, side: u32, seconds: f32, instances: [*]const gpu.Instance, count: usize, poses: [*]const types.Mat4, pose_count: usize) void;
extern "browser" fn modelPass(kind: u32) void;
extern "browser" fn drawModel(mesh: *sdl.SDL_GPUBuffer, first: u32, count: u32, start: u32, instances: u32, params: *const anyopaque, albedo: *gpu.Texture, normal: *gpu.Texture, orm: *gpu.Texture, clamp: bool) void;
extern "browser" fn landscape(first: u32, count: u32) void;
extern "browser" fn endFrame(vertices: [*]const Vertex, count: usize, hud_start: u32) void;
var device: sdl.SDL_GPUDevice = .{};
var pipelines: sdl.SDL_GPUGraphicsPipeline = .{};
var repeating: sdl.SDL_GPUSampler = .{};
var clamped: sdl.SDL_GPUSampler = .{ .clamp = true };

// Match renderer.mjs in shader location order. The stride alone cannot
// detect a swap of the two UV sets or a change of component type.
fn checkVertex(comptime T: type, comptime stride: usize, comptime attributes: anytype) void {
    if (@sizeOf(T) != stride or std.meta.fieldNames(T).len != attributes.len)
        @compileError("WebGL vertex size or attribute count changed for " ++ @typeName(T));
    for (attributes) |attribute| {
        const name, const Field, const offset = attribute;
        if (@FieldType(T, name) != Field or @offsetOf(T, name) != offset)
            @compileError("WebGL vertex layout changed at " ++ @typeName(T) ++ "." ++ name);
    }
}

comptime {
    checkVertex(Vertex, 40, .{
        .{ "pos", [3]f32, 0 },
        .{ "normal", [3]f32, 12 },
        .{ "color", [4]f32, 24 },
    });
    checkVertex(types.Vertex, 80, .{
        .{ "position", [3]f32, 0 },
        .{ "normal", [3]f32, 12 },
        .{ "uv", [2]f32, 24 },
        .{ "uv2", [2]f32, 32 },
        .{ "color", [4]f32, 40 },
        .{ "joints", [4]u16, 56 },
        .{ "weights", [4]f32, 64 },
    });
    std.debug.assert(@sizeOf(Camera) == 448 and @sizeOf(gpu.Instance) == 128);
}

pub fn uploadAtlas() !void {
    const font = @import("../ui/font.zig");
    const atlas = @import("../viewer/atlas.zig");
    const png = @import("../core/assets/png.zig");
    var ui = try png.decode(alloc, @embedFile("../viewer/atlas.rgba"));
    defer ui.deinit(alloc);
    var office = try png.decode(alloc, @embedFile("../viewer/office.rgba"));
    defer office.deinit(alloc);
    if (ui.width != atlas.width or ui.height != atlas.height or office.width != 1024 or office.height != font.office_h) return error.InvalidAtlas;
    const tile = @import("../presentation/rendering/land_paint.zig");
    const pixels = try tile.generate(alloc);
    defer alloc.free(pixels);
    landPaint(tile.side, pixels.ptr);
    atlasImage(ui.width, font.texture_height, ui.pixels.ptr, ui.height, office.pixels.ptr, font.office_x, font.office_y, office.height);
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
    const image = createTexture(w, h, pixels.ptr) orelse return error.TextureTooLarge;
    b.textures.appendAssumeCapacity(image);
    return image;
}

pub fn model(b: *gpu.Batch, g: *gpu.Group, vertices: []const types.Vertex, indices: []const u32) !*gpu.Group {
    g.vertices.gpu = createMesh(vertices.ptr, vertices.len, indices.ptr, indices.len) orelse return error.MeshTooLarge;
    b.groups.appendAssumeCapacity(g);
    return g;
}

const Pass = enum(u32) { shadow, solid, glass };
fn objects(b: *gpu.Batch, pass: Pass) void {
    const shadow = pass == .shadow;
    modelPass(@backingInt(pass));
    if ((shadow and b.light.bias == 0) or b.visible.items.len == 0) return;
    for (b.groups.items) |g| for (&g.ranges, 0..) |*range, lod| {
        const extra: u32 = if (shadow and lod == 0) @intCast(g.offscreen.items.len) else 0;
        const count: u32 = if (shadow) range.casters + extra else @intCast(range.placements.items.len);
        if (count == 0) continue;
        for (g.surfaces) |*surface| {
            if ((surface.params.finish == .glass) != (pass == .glass)) continue;
            const tex = surface.textures;
            drawModel(g.vertices.gpu.?, if (lod == 0) surface.first else g.triangles * 3, if (lod == 0) surface.count else g.coarse, range.start - extra, count, &surface.params, tex[0].texture.?, tex[1].texture.?, tex[2].texture.?, tex[0].sampler.clamp);
            b.calls += 1;
        }
    };
}

pub const Renderer = struct {
    device: *sdl.SDL_GPUDevice = &device,
    color_format: u32 = 0,
    depth_format: u32 = 0,
    models: ?*gpu.Batch = null,
    pasture: @import("../presentation/wild_cover.zig").Pasture = .{},
    patches: []const Patch = &.{},
    total: u32 = 0,
    cover_start: u32 = 0,
    water_start: u32 = 0,

    pub fn uploadMap(self: *Renderer, m: *const park.map.Map) !void {
        const font = @import("../ui/font.zig");
        if (m.n <= 0 or m.n > font.max_cells) return error.InvalidMapSize;
        const n: u32 = @intCast(m.n);
        const chart = @import("../ui/hud/minimap.zig");
        const image_data = try chart.Texture.prepare(alloc, m);
        defer alloc.free(image_data.storage);
        minimap(font.map_y, image_data.side, image_data.detail.ptr);
        const pixels = image_data.shore;
        @import("../presentation/terrain.zig").shoreHeights(m, pixels);
        shoreMap(n, pixels.ptr);
        self.pasture.invalidate();
    }
    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32) !void {
        const patches = try Patch.scan(vertices, cover_start, water_start);
        errdefer std.heap.page_allocator.free(patches);
        if (!terrain(vertices.ptr, vertices.len)) return error.TerrainUploadFailed;
        std.heap.page_allocator.free(self.patches);
        self.patches = patches;
        self.cover_start = cover_start;
        self.water_start = water_start;
        self.total = vertices.len;
    }
    pub fn draw(self: *Renderer, moving: []const Vertex, camera: Camera, hud_start: u32, settings: *const @import("../ui/management/preferences.zig").Preferences) !void {
        const p = &self.pasture;
        if (p.pending and p.pixels.len > 0) {
            graze(p.side, p.pixels.ptr);
            p.pending = false;
        }
        startFrame(&camera, p.uv_scale, settings.msaa, @as(f32, @floatFromInt(settings.render_scale + 2)) / 4, settings.glow);
        if (self.models) |b| {
            try b.collect();
            b.shadow_size = sun.mapSize(camera.graphics[0]);
            prepareModels(&b.light, b.shadow_size, b.seconds, b.visible.items.ptr, b.visible.items.len, b.bones.items.ptr, b.bones.items.len);
            objects(b, .shadow);
        }
        landscape(0, self.cover_start);
        if (camera.graphics[1] > 0) {
            var view = @import("../presentation/rendering/bounds.zig").View.from(camera);
            view.fog_end = 24 + 24 * camera.graphics[1];
            var first: u32 = 0;
            var count: u32 = 0;
            for (self.patches) |patch| {
                if (view.sees(patch.sphere)) {
                    if (count == 0) first = patch.first;
                    count += patch.count;
                } else if (count != 0) {
                    landscape(first, count);
                    count = 0;
                }
            }
            if (count != 0) landscape(first, count);
        }
        if (self.models) |b| {
            objects(b, .solid);
            objects(b, .glass);
        }
        if (self.total > self.water_start) landscape(self.water_start, self.total - self.water_start);
        endFrame(moving.ptr, moving.len, hud_start);
    }
};
