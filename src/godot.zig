//! The Zig game as a Godot GDExtension (0.5.0 trial, docs/handoffs/godot-trial.md).
//! One `ParkHost` object is one game. It runs the simulation, interface and
//! presentation exactly as the SDL viewer and the browser do, and records
//! what to draw (src/godot/gpu.zig). godot/host.gd reads the record and
//! draws it with Godot in 0.3.1's look.
//!
//! The binding (src/godot/gdext.zig, gde.zig) is 0.3.1's, from
//! `shipping/godot` native/src. Methods take and return numbers and packed
//! arrays only, so text travels as bytes.
const std = @import("std");
const gd = @import("godot/gdext.zig");
const sdl = @import("sdl");
const park = @import("park");
const Scene = @import("view.zig").Scene;
const Session = @import("presentation/platform/session.zig").Session;
const title = @import("ui/management/title.zig");
const files = @import("ui/management/filing.zig");
const models = @import("presentation/models.zig");
const gpu = @import("godot/gpu.zig");
const types = @import("core/assets/model_data.zig");

/// Read by src/presentation/rendering/host.zig and src/web/sdl.zig.
pub const godot_host = true;
pub const sdl_host = struct {
    pub fn clock() f64 {
        return @as(f64, @floatFromInt(std.Io.Clock.awake.now(io()).toNanoseconds())) / 1e6;
    }
    pub fn focused() bool {
        return true;
    }
    pub fn capture(value: bool) void {
        pointer_captured = value;
    }
    pub fn copy(_: [*]const u8, _: usize) bool {
        return false;
    }
    pub fn chooseFile() void {}
    pub fn releaseMesh(value: *sdl.SDL_GPUBuffer) void {
        gpu.releaseMesh(value);
    }
};

const alloc = std.heap.smp_allocator;
var pointer_captured = false;
var scene: Scene = undefined;
var session: Session = undefined;
var renderer: gpu.Renderer = .{};
var booted = false;
var failure: [128]u8 = undefined;
var failure_len: usize = 0;
var root_path: [1024:0]u8 = @splat(0);

fn io() std.Io {
    return std.Io.Threaded.global_single_threaded.io();
}

fn fail(err: anyerror) i64 {
    const name = @errorName(err);
    failure_len = @min(name.len, failure.len);
    @memcpy(failure[0..failure_len], name[0..failure_len]);
    return 1;
}

/// `key=value` lines from host.gd.
const Config = struct {
    root: []const u8 = ".",
    profile: []const u8 = "godot-profile",
    save: []const u8 = "",
    models: []const u8 = "",
    width: u32 = 1280,
    height: u32 = 720,
    quality: ?u8 = null,
    threads: usize = 1,

    fn parse(text: []const u8) !Config {
        var c: Config = .{};
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const key = line[0..eq];
            const value = line[eq + 1 ..];
            if (std.mem.eql(u8, key, "root")) c.root = value;
            if (std.mem.eql(u8, key, "profile")) c.profile = value;
            if (std.mem.eql(u8, key, "save")) c.save = value;
            if (std.mem.eql(u8, key, "models")) c.models = value;
            if (std.mem.eql(u8, key, "width")) c.width = try std.fmt.parseInt(u32, value, 10);
            if (std.mem.eql(u8, key, "height")) c.height = try std.fmt.parseInt(u32, value, 10);
            if (std.mem.eql(u8, key, "quality")) c.quality = try std.fmt.parseInt(u8, value, 10);
            if (std.mem.eql(u8, key, "threads")) c.threads = try std.fmt.parseInt(usize, value, 10);
        }
        return c;
    }
};

fn boot(text: []const u8) !void {
    const c = try Config.parse(text);
    if (c.save.len == 0) return error.NoSaveGiven;
    if (c.root.len >= root_path.len) return error.NameTooLong;
    @memcpy(root_path[0..c.root.len], c.root);
    root_path[c.root.len] = 0;
    // Assets, speech and the model pack are read relative to the repository.
    if (std.c.chdir(&root_path) != 0) return error.RootUnavailable;
    const io_ = io();
    var staff = try std.Io.Dir.cwd().openDir(io_, "assets/staff", .{});
    defer staff.close(io_);
    try @import("game/missions/story.zig").load(alloc, io_, staff);
    var advice = try std.Io.Dir.cwd().openDir(io_, "assets/dave", .{});
    defer advice.close(io_);
    try @import("game/advisers/advisers.zig").load(alloc, io_, advice);
    const profile = try std.Io.Dir.cwd().createDirPathOpen(io_, c.profile, .{ .open_options = .{ .iterate = true } });
    scene = .{
        .world = &session.world,
        .session = &session,
        .window = &sdl.window,
        .io = io_,
        .profile = profile,
        .width = c.width,
        .height = c.height,
        .mesh = @import("presentation/rendering/mesh.zig").Mesh.init(alloc),
        .orbit = .{ .target = @splat(0), .distance = 12, .extent = 32 },
        .renderer = &renderer,
    };
    sdl.window.width = @intCast(c.width);
    sdl.window.height = @intCast(c.height);
    scene.ui.at_title = true;
    scene.ui.settings = @import("ui/management/preferences.zig").Preferences.load(io_, profile) catch .{};
    if (c.quality) |q| scene.ui.settings.preset(q);
    try gpu.uploadAtlas();
    try title.stage(&renderer, &scene.mesh);
    if (c.models.len > 0) scene.models = try models.Library.open(alloc, io_, c.models, &renderer);
    scene.lobby.pending = .{ .path = c.save };
    var init: std.process.Init = undefined;
    init.io = io_;
    init.gpa = alloc;
    try scene.enter(init, .{ .file = c.save, .threads = c.threads });
    booted = true;
}

fn step(seconds: f64) !void {
    if (!try scene.fitWindow(&sdl.window)) return;
    const dt: f32 = @floatCast(@min(0.1, @max(0, seconds)));
    const elapsed: u64 = @intFromFloat(@min(0.25, @max(0, seconds)) * 1e9);
    _ = try scene.events(&sdl.window, dt);
    _ = try scene.advance(dt, elapsed, .interactive, 0);
    try scene.draw(true);
}

/// The trading-day fraction the scene lit this frame with (0.3.1's
/// Game.day_time: 6:00 + 16 h × phase). Above 1 during a reserve night.
fn dayPhase() f32 {
    if (scene.capture) |shot| if (shot.light_time) |t| return t;
    const cat = &(scene.world.catalog orelse return 0.3);
    const day = @import("game/economy/economy.zig").dayTicks(cat.data());
    const reserve = @import("game/survival/reserve.zig");
    const time = scene.world.time;
    const t = time.tick % (if (scene.world.isReserve()) reserve.dayTicks(scene.world) else day);
    return @floatCast((@as(f64, @floatFromInt(t)) + time.alpha()) / @as(f64, @floatFromInt(day)));
}

fn floats(n: usize) gd.PackedFloat32Array {
    var out = gd.PackedFloat32Array.init();
    out.resize(n);
    return out;
}
fn ints(n: usize) gd.PackedInt32Array {
    var out = gd.PackedInt32Array.init();
    out.resize(n);
    return out;
}
fn bytesOf(data: []const u8) gd.PackedByteArray {
    var out = gd.PackedByteArray.init();
    out.resize(data.len);
    if (data.len > 0) @memcpy(out.itemsMut(), data);
    return out;
}
fn idList(list: *std.ArrayList(u32)) gd.PackedInt32Array {
    var out = ints(list.items.len);
    for (out.itemsMut(), list.items) |*o, id| o.* = @intCast(id);
    list.clearRetainingCapacity();
    return out;
}

/// A compacted piece of a mesh: one surface at one level of detail.
const Part = struct {
    var key: [3]u32 = .{ 0, 0, 0 };
    var list: std.ArrayList(types.Vertex) = .empty;
    var indices: std.ArrayList(i32) = .empty;
    var remap: std.AutoHashMapUnmanaged(u32, i32) = .empty;

    fn build(mesh: i64, first: i64, count: i64) ![]const types.Vertex {
        const k: [3]u32 = .{ @intCast(mesh), @intCast(first), @intCast(count) };
        if (std.mem.eql(u32, &key, &k)) return list.items;
        list.clearRetainingCapacity();
        indices.clearRetainingCapacity();
        remap.clearRetainingCapacity();
        key = .{ 0, 0, 0 };
        if (k[0] == 0 or k[0] > gpu.frame.meshes.items.len) return error.UnknownMesh;
        const m = gpu.frame.meshes.items[k[0] - 1] orelse return error.ReleasedMesh;
        if (k[1] + k[2] > m.indices.len) return error.RangeOutsideMesh;
        for (m.indices[k[1] .. k[1] + k[2]]) |index| {
            const got = try remap.getOrPut(alloc, index);
            if (!got.found_existing) {
                got.value_ptr.* = @intCast(list.items.len);
                try list.append(alloc, m.vertices[index]);
            }
            try indices.append(alloc, got.value_ptr.*);
        }
        key = k;
        return list.items;
    }
};

fn vec3s(n: usize) gd.PackedVector3Array {
    var out = gd.PackedVector3Array.init();
    out.resize(n);
    return out;
}
fn vec2s(n: usize) gd.PackedVector2Array {
    var out = gd.PackedVector2Array.init();
    out.resize(n);
    return out;
}
fn colors(n: usize) gd.PackedColorArray {
    var out = gd.PackedColorArray.init();
    out.resize(n);
    return out;
}

/// Which attribute of a part or of the terrain a call returns.
const Attribute = enum(i64) { position, normal, uv, uv2, color, joints, weights };

fn terrainSlice(first: i64, count: i64) []const @import("presentation/rendering/types.zig").Vertex {
    const all = gpu.frame.terrain.items;
    const a: usize = @intCast(std.math.clamp(first, 0, @as(i64, @intCast(all.len))));
    const b: usize = @intCast(std.math.clamp(first + count, @as(i64, @intCast(a)), @as(i64, @intCast(all.len))));
    return all[a..b];
}

const ParkHost = struct {
    pub const VERSION: i64 = 1;
    unused: u8 = 0,

    pub fn init(_: *ParkHost) void {}
    pub fn deinit(_: *ParkHost) void {}

    /// 0 when the park is open. Otherwise `error_text()` names the failure.
    pub fn boot_(_: *ParkHost, config: *const gd.PackedByteArray) i64 {
        if (booted) return 0;
        boot(config.items()) catch |err| return fail(err);
        return 0;
    }
    pub fn errorText(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(failure[0..failure_len]);
    }
    /// Input, one simulation step and the scene's drawing for `seconds`.
    pub fn frame(_: *ParkHost, seconds: f64) i64 {
        if (!booted) return 1;
        step(seconds) catch |err| return fail(err);
        return 0;
    }
    pub fn resize(_: *ParkHost, width: i64, height: i64) void {
        sdl.window.width = @intCast(@max(1, width));
        sdl.window.height = @intCast(@max(1, height));
    }
    /// One event in the browser bridge's form: kind, SDL key or button,
    /// modifiers, x, y, dx, dy, repeat (src/web/sdl.zig `event`).
    pub fn input(_: *ParkHost, ev: *const gd.PackedFloat32Array) void {
        const e = ev.items();
        if (e.len < 8) return;
        sdl.event(@intFromFloat(e[0]), @intFromFloat(e[1]), @intFromFloat(e[2]), e[3], e[4], e[5], e[6], e[7] != 0, "");
    }
    pub fn captured(_: *ParkHost) i64 {
        return @intFromBool(pointer_captured);
    }
    /// A fixed camera and light for comparison pictures (the viewer's
    /// --shot): x, y, z, distance, yaw, pitch, fov, light time. Empty clears.
    pub fn setView(_: *ParkHost, view: *const gd.PackedFloat32Array) void {
        const v = view.items();
        if (v.len < 8) {
            scene.capture = null;
            return;
        }
        scene.capture = .{
            .camera = v[0..6].*,
            .fov = if (v[6] > 0) v[6] else null,
            .light_time = if (v[7] >= 0) v[7] else null,
        };
    }
    pub fn setLightTime(_: *ParkHost, phase: f64) void {
        const lt: ?f32 = if (phase >= 0) @floatCast(phase) else null;
        if (scene.capture) |*shot| {
            shot.light_time = lt;
            if (shot.camera == null and shot.fov == null and shot.light_time == null) scene.capture = null;
        } else if (lt != null) {
            scene.capture = .{ .light_time = lt };
        }
    }
    pub fn setQuality(_: *ParkHost, quality: i64) void {
        scene.ui.settings.preset(@intCast(std.math.clamp(quality, 0, 3)));
        scene.ui.settings.rematch();
    }

    pub fn newMeshes(_: *ParkHost) gd.PackedInt32Array {
        return idList(&gpu.frame.new_meshes);
    }
    pub fn releasedMeshes(_: *ParkHost) gd.PackedInt32Array {
        return idList(&gpu.frame.released_meshes);
    }
    /// Positions, normals or one of the other attributes of a part.
    pub fn partVec3(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedVector3Array {
        const vs = Part.build(mesh, first, count) catch return vec3s(0);
        var out = vec3s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.normal)) v.normal else v.position;
            o.* = .{ .x = p[0], .y = p[1], .z = p[2] };
        }
        return out;
    }
    pub fn partVec2(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedVector2Array {
        const vs = Part.build(mesh, first, count) catch return vec2s(0);
        var out = vec2s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.uv2)) v.uv2 else v.uv;
            o.* = .{ .x = p[0], .y = p[1] };
        }
        return out;
    }
    /// Four floats per vertex: color, joints or weights.
    pub fn partVec4(_: *ParkHost, mesh: i64, first: i64, count: i64, what: i64) gd.PackedFloat32Array {
        const vs = Part.build(mesh, first, count) catch return floats(0);
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| {
            o[i * 4 ..][0..4].* = switch (what) {
                @backingInt(Attribute.joints) => .{ @floatFromInt(v.joints[0]), @floatFromInt(v.joints[1]), @floatFromInt(v.joints[2]), @floatFromInt(v.joints[3]) },
                @backingInt(Attribute.weights) => v.weights,
                else => v.color,
            };
        }
        return out;
    }
    pub fn partColors(_: *ParkHost, mesh: i64, first: i64, count: i64) gd.PackedColorArray {
        const vs = Part.build(mesh, first, count) catch return colors(0);
        var out = colors(vs.len);
        for (out.itemsMut(), vs) |*o, v| o.* = .{ .r = v.color[0], .g = v.color[1], .b = v.color[2], .a = v.color[3] };
        return out;
    }
    pub fn partIndices(_: *ParkHost, mesh: i64, first: i64, count: i64) gd.PackedInt32Array {
        _ = Part.build(mesh, first, count) catch return ints(0);
        var out = ints(Part.indices.items.len);
        @memcpy(out.itemsMut(), Part.indices.items);
        return out;
    }
    /// Triples: id, width, height.
    pub fn newTextures(_: *ParkHost) gd.PackedInt32Array {
        const list = &gpu.frame.new_textures;
        var out = ints(list.items.len * 3);
        const o = out.itemsMut();
        for (list.items, 0..) |id, i| {
            const image = gpu.frame.textures.items[id - 1].?;
            o[i * 3 ..][0..3].* = .{ @intCast(id), @intCast(image.width), @intCast(image.height) };
        }
        list.clearRetainingCapacity();
        return out;
    }
    /// RGBA8 pixels, handed over once: the copy here is let go.
    pub fn texturePixels(_: *ParkHost, id: i64) gd.PackedByteArray {
        if (id <= 0 or id > gpu.frame.textures.items.len) return bytesOf(&.{});
        const slot = &gpu.frame.textures.items[@intCast(id - 1)];
        const image = slot.* orelse return bytesOf(&.{});
        const out = bytesOf(image.pixels);
        alloc.free(image.pixels);
        slot.* = null;
        return out;
    }
    pub fn terrainSerial(_: *ParkHost) i64 {
        return gpu.frame.terrain_serial;
    }
    /// Positions or normals of a run of terrain vertices.
    pub fn terrainVec3(_: *ParkHost, first: i64, count: i64, what: i64) gd.PackedVector3Array {
        const vs = terrainSlice(first, count);
        var out = vec3s(vs.len);
        for (out.itemsMut(), vs) |*o, v| {
            const p = if (what == @backingInt(Attribute.normal)) v.normal else v.pos;
            o.* = .{ .x = p[0], .y = p[1], .z = p[2] };
        }
        return out;
    }
    /// The raw color lanes: sRGB, or packed terrain data and tags.
    pub fn terrainColors(_: *ParkHost, first: i64, count: i64) gd.PackedFloat32Array {
        const vs = terrainSlice(first, count);
        var out = floats(vs.len * 4);
        const o = out.itemsMut();
        for (vs, 0..) |v, i| o[i * 4 ..][0..4].* = v.color;
        return out;
    }
    /// Cover start, water start, total, shore side, shore serial, land paint side.
    pub fn terrainRanges(_: *ParkHost) gd.PackedInt32Array {
        var out = ints(6);
        const f = &gpu.frame;
        out.itemsMut()[0..6].* = .{
            @intCast(f.cover_start),
            @intCast(f.water_start),
            @intCast(f.total),
            if (f.shore) |s| @intCast(s.width) else 0,
            @intCast(f.shore_serial),
            if (f.land_paint) |p| @intCast(p.width) else 0,
        };
        return out;
    }
    pub fn shorePixels(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.shore) |s| s.pixels else &.{});
    }
    pub fn landPaint(_: *ParkHost) gd.PackedByteArray {
        return bytesOf(if (gpu.frame.land_paint) |p| p.pixels else &.{});
    }
    /// The Camera block (44 floats), then the view taken apart for Godot:
    /// forward 3, up 3, vertical fov in degrees, near, far, then the day
    /// phase, simulation seconds, render scale, msaa, glow and a flag for
    /// models this frame.
    pub fn camera(_: *ParkHost) gd.PackedFloat32Array {
        const c = gpu.frame.camera;
        var out = floats(60);
        const o = out.itemsMut();
        const head: *const [44]f32 = @ptrCast(&c);
        @memcpy(o[0..44], head);
        const m = c.mvp;
        // Rows of the matrix (camera.zig Orbit.camera): x = right·f/aspect,
        // y = up·f, z = forward·depth, w = forward.
        const row = struct {
            fn get(mat: [16]f32, r: usize) [3]f32 {
                return .{ mat[r], mat[4 + r], mat[8 + r] };
            }
            fn len(v: [3]f32) f32 {
                return @sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
            }
        };
        const fwd = row.get(m, 3);
        const y = row.get(m, 1);
        const z = row.get(m, 2);
        const f = row.len(y);
        const depth = row.len(z);
        const eye_z = c.eye[0] * z[0] + c.eye[1] * z[1] + c.eye[2] * z[2];
        const near = (-m[14] - eye_z) / depth;
        const far = if (depth > 1.0001) depth * near / (depth - 1) else 4000;
        o[44..47].* = fwd;
        o[47..50].* = .{ y[0] / f, y[1] / f, y[2] / f };
        o[50] = 2 * std.math.radiansToDegrees(std.math.atan(1 / f));
        o[51] = near;
        o[52] = far;
        o[53] = dayPhase();
        o[54] = gpu.frame.seconds;
        o[55] = gpu.frame.render_scale;
        o[56] = @floatFromInt(gpu.frame.msaa);
        o[57] = @floatFromInt(@intFromBool(gpu.frame.glow));
        o[58] = @floatFromInt(@intFromBool(gpu.frame.has_models));
        o[59] = @floatFromInt(scene.ui.settings.quality);
        return out;
    }
    /// Ten lanes per draw (src/godot/gpu.zig Draw).
    pub fn draws(_: *ParkHost) gd.PackedInt32Array {
        const raw: []const i32 = @ptrCast(gpu.frame.draws.items);
        var out = ints(raw.len);
        @memcpy(out.itemsMut(), raw);
        return out;
    }
    /// Eight floats per surface id: base color, cutoff, normal and ORM
    /// amounts, finish (as its bits).
    pub fn params(_: *ParkHost) gd.PackedFloat32Array {
        const raw: []const f32 = @ptrCast(gpu.frame.params.items);
        var out = floats(raw.len);
        @memcpy(out.itemsMut(), raw);
        return out;
    }
    /// Twelve floats per visible instance, MultiMesh's own layout: the
    /// transform's three rows. The shader finds the rest in
    /// `instance_data` by the draw's start and Godot's INSTANCE_ID.
    pub fn instances(_: *ParkHost) gd.PackedFloat32Array {
        const list = gpu.frame.instances;
        var out = floats(list.len * 12);
        const o = out.itemsMut();
        for (list, 0..) |inst, i| {
            const w = inst.world;
            o[i * 12 ..][0..12].* = .{ w[0], w[4], w[8], w[12], w[1], w[5], w[9], w[13], w[2], w[6], w[10], w[14] };
        }
        return out;
    }
    /// An RGBA float image 2048 texels wide, 512 instances per row: gait,
    /// look, tint, then kind, first joint and the spare lanes.
    pub fn instanceData(_: *ParkHost) gd.PackedByteArray {
        const list = gpu.frame.instances;
        const rows = @max(1, std.math.divCeil(usize, list.len, 512) catch 1);
        var out = gd.PackedByteArray.init();
        out.resize(rows * 2048 * 16);
        const f: []f32 = @alignCast(std.mem.bytesAsSlice(f32, out.itemsMut()));
        @memset(f, 0);
        for (list, 0..) |inst, i| {
            f[i * 16 ..][0..4].* = inst.gait;
            f[i * 16 + 4 ..][0..4].* = inst.look;
            f[i * 16 + 8 ..][0..4].* = inst.tint;
            f[i * 16 + 12 ..][0..4].* = .{ @floatFromInt(@backingInt(inst.kind)), @floatFromInt(inst.first_joint), @floatFromInt(inst.spare[0]), @bitCast(inst.spare[1]) };
        }
        return out;
    }
    /// An RGBA float image 768 texels wide: three rows per joint, 256
    /// joints per image row (src/presentation/rendering/skin_palette.zig).
    pub fn bones(_: *ParkHost) gd.PackedByteArray {
        const list = gpu.frame.bones;
        const rows = @max(1, std.math.divCeil(usize, list.len, 256) catch 1);
        var out = gd.PackedByteArray.init();
        out.resize(rows * 768 * 16);
        const f: []f32 = @alignCast(std.mem.bytesAsSlice(f32, out.itemsMut()));
        @memset(f, 0);
        const raw: []const f32 = @ptrCast(list);
        @memcpy(f[0..raw.len], raw);
        return out;
    }
    /// Draw calls and triangles the scene counted this frame.
    pub fn stats(_: *ParkHost) gd.PackedInt32Array {
        var out = ints(4);
        const s = renderer.stats;
        out.itemsMut()[0..4].* = .{ @intCast(s.calls), @intCast(@min(s.triangles, std.math.maxInt(i32))), @intCast(gpu.frame.draws.items.len), @intCast(gpu.frame.instances.len) };
        return out;
    }

    fn register() void {
        const n = "ParkHost";
        gd.registerClass(ParkHost, n);
        gd.registerMethod(ParkHost, n, "boot", boot_);
        gd.registerMethod(ParkHost, n, "error_text", errorText);
        gd.registerMethod(ParkHost, n, "frame", frame);
        gd.registerMethod(ParkHost, n, "resize", resize);
        gd.registerMethod(ParkHost, n, "input", input);
        gd.registerMethod(ParkHost, n, "captured", captured);
        gd.registerMethod(ParkHost, n, "set_view", setView);
        gd.registerMethod(ParkHost, n, "set_light_time", setLightTime);
        gd.registerMethod(ParkHost, n, "set_quality", setQuality);
        gd.registerMethod(ParkHost, n, "new_meshes", newMeshes);
        gd.registerMethod(ParkHost, n, "released_meshes", releasedMeshes);
        gd.registerMethod(ParkHost, n, "part_vec3", partVec3);
        gd.registerMethod(ParkHost, n, "part_vec2", partVec2);
        gd.registerMethod(ParkHost, n, "part_vec4", partVec4);
        gd.registerMethod(ParkHost, n, "part_colors", partColors);
        gd.registerMethod(ParkHost, n, "part_indices", partIndices);
        gd.registerMethod(ParkHost, n, "new_textures", newTextures);
        gd.registerMethod(ParkHost, n, "texture_pixels", texturePixels);
        gd.registerMethod(ParkHost, n, "terrain_serial", terrainSerial);
        gd.registerMethod(ParkHost, n, "terrain_vec3", terrainVec3);
        gd.registerMethod(ParkHost, n, "terrain_colors", terrainColors);
        gd.registerMethod(ParkHost, n, "terrain_ranges", terrainRanges);
        gd.registerMethod(ParkHost, n, "shore_pixels", shorePixels);
        gd.registerMethod(ParkHost, n, "land_paint", landPaint);
        gd.registerMethod(ParkHost, n, "camera", camera);
        gd.registerMethod(ParkHost, n, "draws", draws);
        gd.registerMethod(ParkHost, n, "params", params);
        gd.registerMethod(ParkHost, n, "instances", instances);
        gd.registerMethod(ParkHost, n, "instance_data", instanceData);
        gd.registerMethod(ParkHost, n, "bones", bones);
        gd.registerMethod(ParkHost, n, "stats", stats);
    }
};

fn register() void {
    ParkHost.register();
}
fn unregister() void {}

export fn dinopark_host_init(get_proc: gd.c.GDExtensionInterfaceGetProcAddress, library: gd.c.GDExtensionClassLibraryPtr, r_init: [*c]gd.c.GDExtensionInitialization) gd.c.GDExtensionBool {
    return gd.start(get_proc, library, r_init, register, unregister);
}

// Two SDL functions the interface calls directly. Godot owns both jobs in
// a later stage (M2): local time for save dates and opening a folder.
export fn SDL_TimeToDateTime(_: i64, _: *anyopaque, _: bool) bool {
    return false;
}
export fn SDL_OpenURL(_: [*:0]const u8) bool {
    return false;
}
