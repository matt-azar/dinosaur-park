//! The Godot host's device (0.5.0). The same calls as the browser
//! bridge (src/web/gpu.zig), recorded into `frame` instead of drawn. The
//! GDScript host (godot/scripts/host.gd) reads the record through `ParkHost`
//! and draws it with Godot's RenderingServer, lights and shadows.
//!
//! Zig still decides what is drawn: culling, level of detail, instances,
//! bone matrices and the terrain mesh. Godot only draws. Zig's own shadow
//! pass is not recorded: Godot's sun casts shadows from the same instances,
//! plus the offscreen casters Zig keeps for its shadow map.
const std = @import("std");
const park = @import("park");
const sdl = @import("sdl");
const device_api = @import("../presentation/rendering/gpu.zig");
const gpu = @import("../presentation/rendering/model_gpu.zig");
const Patch = device_api.Patch;
const Camera = device_api.Camera;
const Vertex = device_api.Vertex;
const types = @import("../core/assets/model_data.zig");
const palette = @import("../presentation/rendering/skin_palette.zig");
const sun = @import("../presentation/sun.zig");
const alloc = std.heap.smp_allocator;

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
    flags: u32, // bit 0 clamp, bit 1 glass, bit 2 shadow only, bits 8.. Finish
};
pub const flag_clamp = 1;
pub const flag_glass = 2;
pub const flag_shadow_only = 4;

pub const Mesh = struct {
    vertices: []types.Vertex,
    indices: []u32,
};
pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []u8,
};

/// Everything the scene handed the device. Uploads accumulate until the
/// host takes them. The per-frame part is replaced on every `startFrame`.
pub const Record = struct {
    meshes: std.ArrayList(?Mesh) = .empty,
    new_meshes: std.ArrayList(u32) = .empty,
    released_meshes: std.ArrayList(u32) = .empty,
    textures: std.ArrayList(?Image) = .empty,
    new_textures: std.ArrayList(u32) = .empty,
    terrain: std.ArrayList(Vertex) = .empty,
    terrain_serial: u32 = 0,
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

    // This frame.
    camera: Camera = undefined,
    light: sun.Light = undefined,
    seconds: f32 = 0,
    has_models: bool = false,
    draws: std.ArrayList(Draw) = .empty,
    instances: []const gpu.Instance = &.{},
    bones: []const palette.Joint = &.{},
    ground: std.ArrayList([2]u32) = .empty,
    cover_start: u32 = 0,
    water_start: u32 = 0,
    total: u32 = 0,
    overlay: std.ArrayList(Vertex) = .empty,
    hud_start: u32 = 0,
    render_scale: f32 = 1,
    msaa: u32 = 0,
    glow: bool = false,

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
fn idOf(ptr: anytype) u32 {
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
    frame.new_textures.deinit(alloc);
    frame.terrain.deinit(alloc);
    if (frame.shore) |old| alloc.free(old.pixels);
    if (frame.land_paint) |old| alloc.free(old.pixels);
    if (frame.atlas_pixels.len > 0) alloc.free(frame.atlas_pixels);
    if (frame.minimap) |old| alloc.free(old.pixels);
    if (frame.pasture) |old| alloc.free(old.pixels);
    frame.surfaces.deinit(alloc);
    frame.params.deinit(alloc);
    frame.draws.deinit(alloc);
    frame.ground.deinit(alloc);
    frame.overlay.deinit(alloc);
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
    try frame.meshes.append(alloc, .{ .vertices = v, .indices = i });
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

fn record(b: *gpu.Batch) void {
    for (b.groups.items) |g| for (&g.ranges, 0..) |*range, lod| {
        const mesh = idOf(g.vertices.gpu.?);
        const extra: u32 = if (lod == 0) @intCast(g.offscreen.items.len) else 0;
        const visible: u32 = @intCast(range.placements.items.len);
        for (g.surfaces) |*surface| {
            const tex = surface.textures;
            var flags: u32 = @intFromBool(tex[0].sampler.clamp);
            if (surface.params.finish == .glass) flags |= flag_glass;
            flags |= @as(u32, @backingInt(surface.params.finish)) << 8;
            const base: Draw = .{
                .mesh = mesh,
                .first = surface.first[lod],
                .count = surface.count[lod],
                .start = range.start,
                .instances = visible,
                .surface = frame.surfaceId(&surface.params, .{ idOf(tex[0].texture.?), idOf(tex[1].texture.?), idOf(tex[2].texture.?) }),
                .albedo = idOf(tex[0].texture.?),
                .normal = idOf(tex[1].texture.?),
                .orm = idOf(tex[2].texture.?),
                .flags = flags,
            };
            if (visible > 0) {
                frame.draws.append(alloc, base) catch return;
                b.countDraw(base.count, visible);
            }
            // Casters outside the view still shade what is in it.
            if (extra > 0 and surface.params.finish != .glass) {
                var shade = base;
                shade.start = range.start - extra;
                shade.instances = extra;
                shade.flags |= flag_shadow_only;
                frame.draws.append(alloc, shade) catch return;
            }
        }
    };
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

    pub fn deinit(self: *Renderer) void {
        if (self.patches.len > 0) std.heap.page_allocator.free(self.patches);
        self.patches = &.{};
        if (self.pasture.pixels.len > 0) std.heap.page_allocator.free(self.pasture.pixels);
        self.pasture = .{};
    }

    pub fn uploadMap(self: *Renderer, m: *const park.map.Map) !void {
        const font = @import("../ui/font.zig");
        if (m.n <= 0 or m.n > font.max_cells) return error.InvalidMapSize;
        const n: u32 = @intCast(m.n);
        const chart = @import("../ui/hud/minimap.zig");
        const image_data = try chart.Texture.prepare(alloc, m);
        defer alloc.free(image_data.storage);

        const detail_len = @as(usize, image_data.side) * image_data.side * 4;
        const detail_copy = try alloc.dupe(u8, image_data.detail[0..detail_len]);
        errdefer alloc.free(detail_copy);

        const pixels = image_data.shore;
        @import("../presentation/terrain.zig").shoreHeights(m, pixels);
        const shore_copy = try alloc.dupe(u8, pixels[0 .. @as(usize, n) * n * 4]);

        if (frame.minimap) |old| alloc.free(old.pixels);
        frame.minimap = .{ .width = image_data.side, .height = image_data.side, .pixels = detail_copy };
        frame.minimap_y = font.map_y;
        frame.minimap_serial +%= 1;

        if (frame.shore) |old| alloc.free(old.pixels);
        frame.shore = .{ .width = n, .height = n, .pixels = shore_copy };
        frame.shore_serial +%= 1;
        self.pasture.invalidate();
    }
    pub fn uploadStatic(self: *Renderer, vertices: []const Vertex, cover_start: u32, water_start: u32) !void {
        const patches = try Patch.scan(vertices, cover_start, water_start);
        errdefer std.heap.page_allocator.free(patches);
        frame.terrain.clearRetainingCapacity();
        try frame.terrain.appendSlice(alloc, vertices);
        frame.terrain_serial +%= 1;
        std.heap.page_allocator.free(self.patches);
        self.patches = patches;
        self.cover_start = cover_start;
        self.water_start = water_start;
        self.total = @intCast(vertices.len);
        frame.cover_start = cover_start;
        frame.water_start = water_start;
        frame.total = self.total;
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
        frame.instances = &.{};
        frame.bones = &.{};
        frame.has_models = false;
        frame.render_scale = @as(f32, @floatFromInt(settings.render_scale + 2)) / 4;
        frame.msaa = settings.msaa;
        frame.glow = settings.glow;
        self.stats = .{};
        if (self.models) |b| {
            try b.collect();
            frame.light = b.light;
            frame.seconds = b.seconds;
            frame.has_models = true;
            frame.instances = b.visible.items;
            frame.bones = b.bones.items;
            record(b);
        }
        // Godot culls the ground by patch itself. Record the same ranges
        // the browser draws so the count by kind stays comparable.
        self.ground(0, self.cover_start);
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
                    self.ground(first, count);
                    count = 0;
                }
            }
            if (count != 0) self.ground(first, count);
        }
        if (self.models) |b| self.stats.addModels(b);
        if (self.total > self.water_start) self.ground(self.water_start, self.total - self.water_start);
        frame.cover_start = self.cover_start;
        frame.water_start = self.water_start;
        frame.total = self.total;
        frame.overlay.clearRetainingCapacity();
        try frame.overlay.appendSlice(alloc, moving);
        frame.hud_start = hud_start;
        self.stats.add(@as(u32, @intCast(moving.len)));
    }
};
