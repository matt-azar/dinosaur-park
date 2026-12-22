//! The same skin, skeleton and animation clips as the displayed dinosaur.
//! Keep CPU geometry out of the render buffers. A headless game can sample
//! it independently, and only the species in view require allocations.
const std = @import("std");
const data = @import("../core/assets/model_data.zig");
const rigging = @import("animation/dino_rig.zig");
const wings = @import("wild_wings.zig");
const Rig = rigging.Rig;
const math = @import("animation/dino_math.zig");
const Id = @import("../game/dinosaurs/ecology.zig").SpeciesId;
const Hit = @import("../game/wildlife/wild_target.zig");
const Vec = @Vector(3, f32);
const Alloc = std.mem.Allocator;
const name_count = @import("../game/dinosaurs/ecology.zig").species_count;
const Vertex = struct {
    point: Vec,
    weights: [4]f32,
    bones: [4]u8,
    zone: Hit.Zone,
};

fn dot(a: Vec, b: Vec) f32 {
    return @reduce(.Add, a * b);
}
fn cross(a: Vec, b: Vec) Vec {
    return Vec{ a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0] };
}
fn scale(v: Vec, k: f32) Vec {
    return v * @as(Vec, @splat(k));
}

pub const Library = struct {
    arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator),
    models: [name_count]?*Mesh = @splat(null),

    pub fn deinit(self: *Library) void {
        self.arena.deinit();
        self.* = .{};
    }
    pub fn get(self: *Library, kind: Id, model: []const u8) !*Mesh {
        const index: usize = @backingInt(kind);
        const key = model;
        if (self.models[index]) |m| {
            if (!std.mem.eql(u8, m.name, key)) return error.MismatchedDinosaurRig;
            return m;
        }
        const a = self.arena.allocator();
        const m = try a.create(Mesh);
        m.* = try Mesh.load(a, key);
        self.models[index] = m;
        return m;
    }
};

/// The pack contains independently compressed GLBs. Bones and channels
/// use the ordinary GLB parser and are kept after temporary arrays go away.
fn read(a: Alloc, key: []const u8) ![]const u8 {
    const source = @import("content").file("targets.dpt");
    var r = std.Io.Reader.fixed(source);
    if (!std.mem.eql(u8, try r.take(4), "DPT1")) return error.InvalidTargetPack;
    while (r.bufferedLen() != 0) {
        const len = try r.takeByte();
        const size = try r.takeInt(u32, .little);
        const compressed = try r.takeInt(u32, .little);
        const name = try r.take(len);
        const payload = try r.take(compressed);
        if (!std.mem.eql(u8, name, key)) continue;
        if (size > 8 * 1024 * 1024) return error.InvalidTargetPack;
        var input = std.Io.Reader.fixed(payload);
        var window: [std.compress.flate.max_window_len]u8 = undefined;
        var dec = std.compress.flate.Decompress.init(&input, .zlib, &window);
        const bytes = try a.alloc(u8, size);
        try dec.reader.readSliceAll(bytes);
        return bytes;
    }
    return error.UnknownDinosaurRig;
}

fn strongest(v: data.Vertex) u16 {
    var pick: usize = 0;
    for (v.weights, 0..) |value, j| {
        if (value > v.weights[pick]) pick = j;
    }
    return v.joints[pick];
}

/// DinoModel.neck_top maps the upper 34–55% of the neck to the skull.
/// Its length depends on the actual head vertices and the bind skeleton.
const Regions = struct {
    body_z: f32,
    head: Vec,
    top_squared: f32,
    parts: [data.max_bones]Hit.Zone,

    fn init(model: *const data.Model) Regions {
        var zones: Regions = .{ .body_z = 0, .head = @splat(0), .top_squared = 0, .parts = @splat(.limb) };
        var rest: [data.max_bones]math.Joint = undefined;
        var skull: usize = 0;
        for (model.bones, 0..) |bone, i| {
            const local = math.Joint{ .position = bone.translation, .rotation = bone.rotation };
            rest[i] = if (bone.parent) |parent| rest[parent].child(local) else local;
            const name = bone.name;
            if (std.mem.eql(u8, name, "head")) {
                skull = i;
                zones.head = rest[i].position;
                zones.parts[i] = .head;
            } else if (std.mem.eql(u8, name, "jaw")) {
                zones.parts[i] = .head;
            } else if (std.mem.startsWith(u8, name, "neck")) {
                zones.parts[i] = .neck;
            } else if (std.mem.startsWith(u8, name, "tail")) {
                zones.parts[i] = .tail;
            } else if (std.mem.eql(u8, name, "body")) {
                zones.body_z = rest[i].position[2];
                zones.parts[i] = .body;
            }
        }
        var b = skull;
        var neck: f32 = 0;
        while (model.bones[b].parent) |j| {
            if (zones.parts[j] != .neck) break;
            const d = @as(Vec, rest[b].position) - @as(Vec, rest[j].position);
            neck += @sqrt(dot(d, d));
            b = j;
        }
        var size: f32 = 0;
        for (model.vertices) |v| {
            if (strongest(v) != skull) continue;
            const offset = @as(Vec, v.position) - zones.head;
            size = @max(size, dot(offset, offset));
        }
        const top = std.math.clamp(@sqrt(size) * 0.8, neck * 0.34, neck * 0.55);
        zones.top_squared = top * top;
        return zones;
    }

    fn zone(self: *const Regions, v: data.Vertex) Hit.Zone {
        const part = self.parts[strongest(v)];
        const offset = @as(Vec, v.position) - self.head;
        if (part == .neck and dot(offset, offset) < self.top_squared) return .head;
        if (part == .body and v.position[2] > self.body_z) return .chest;
        return part;
    }
};

const Matrix = struct {
    x: Vec,
    y: Vec,
    z: Vec,
    origin: Vec,
    fn of(m: data.Mat4) Matrix {
        return .{ .x = m[0..3].*, .y = m[4..7].*, .z = m[8..11].*, .origin = m[12..15].* };
    }
    fn local(self: Matrix, v: Vec) Vec {
        const inverse = 1 / dot(self.x, self.x);
        return scale(.{ dot(v, self.x), dot(v, self.y), dot(v, self.z) }, inverse);
    }
    fn apply(self: Matrix, v: Vec) Vec {
        return self.origin + scale(self.x, v[0]) + scale(self.y, v[1]) + scale(self.z, v[2]);
    }
};

pub const Mesh = struct {
    name: []const u8,
    rig: ?Rig,
    vertices: []const Vertex,
    faces: []const u32,
    scratch: []Vec,

    fn load(a: Alloc, name: []const u8) !Mesh {
        var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer scratch.deinit();
        const temp = scratch.allocator();
        var model = try @import("../core/assets/glb.zig").parseForUpload(a, temp, try read(temp, name));
        const rig = try Rig.init(a, &model, name);
        try rig.fitSkin(temp, &model);
        const regions: Regions = .init(&model);
        const vertices = try a.alloc(Vertex, model.vertices.len);
        for (vertices, model.vertices) |*v, src| {
            v.* = .{ .point = src.position, .weights = src.weights, .bones = undefined, .zone = regions.zone(src) };
            for (&v.bones, src.joints) |*id, n| id.* = @intCast(n);
        }
        return .{
            .name = try a.dupe(u8, name),
            .rig = rig,
            .vertices = vertices,
            .faces = try a.dupe(u32, model.indices),
            .scratch = try a.alloc(Vec, vertices.len),
        };
    }

    /// Blend the same joints as the skin shader. Work in model coordinates
    /// so intersections near the edge of a large island keep their precision.
    pub fn pose(self: *const Mesh, skin: []const data.Mat4) void {
        var matrices: [data.max_bones]Matrix = undefined;
        for (skin, 0..) |m, i| matrices[i] = Matrix.of(m);
        for (self.vertices, self.scratch) |v, *out| {
            var point: Vec = @splat(0);
            for (v.bones, v.weights) |id, w| {
                if (w > 0) point += scale(matrices[id].apply(v.point), w);
            }
            out.* = point;
        }
    }

    /// The smallest space between a line that misses the posed skin and its
    /// vertices, with the distance along the line to that vertex.
    pub fn clearance(self: *const Mesh, world: data.Mat4, line: Hit.Line) struct { gap: f32, depth: f32 } {
        const transform = Matrix.of(world);
        const size = @sqrt(dot(transform.x, transform.x));
        const origin = transform.local(@as(Vec, @floatCast(line.origin)) - transform.origin);
        const dir = scale(transform.local(@floatCast(line.dir)), size);
        var gap = std.math.inf(f32);
        var depth: f32 = 0;
        for (self.scratch) |v| {
            const offset = v - origin;
            const along = dot(offset, dir);
            const aside = offset - scale(dir, along);
            const d = dot(aside, aside);
            if (d >= gap) continue;
            gap = d;
            depth = along;
        }
        return .{ .gap = @sqrt(gap) * size, .depth = depth * size };
    }

    /// Test both sides, including close shots from below and open wing
    /// membranes. Nearest triangle wins, with the largest barycentric weight
    /// deciding which zone is hit at a seam.
    pub fn cast(self: *const Mesh, world: data.Mat4, line: Hit.Line, row: usize, pick: *Hit.Pick) void {
        const transform = Matrix.of(world);
        const origin = transform.local(@as(Vec, @floatCast(line.origin)) - transform.origin);
        const dir = transform.local(@floatCast(line.dir));
        var k: usize = 0;
        while (k < self.faces.len) : (k += 3) {
            const tri = self.faces[k..][0..3];
            const a = self.scratch[tri[0]];
            const ab = self.scratch[tri[1]] - a;
            const ac = self.scratch[tri[2]] - a;
            const p = cross(dir, ac);
            const det = dot(ab, p);
            if (@abs(det) < 1e-10) continue;
            const offset = origin - a;
            const u = dot(offset, p) / det;
            if (u < 0 or u > 1) continue;
            const q = cross(offset, ab);
            const v = dot(dir, q) / det;
            if (v < 0 or u + v > 1) continue;
            const t = dot(ac, q) / det;
            if (t < 0 or t >= pick.distance) continue;
            const nearest: usize = if (1 - u - v > @max(u, v)) 0 else if (u > v) 1 else 2;
            pick.* = .{ .distance = t, .row = row, .zone = self.vertices[tri[nearest]].zone };
        }
    }
};

test "all original animal skins and motion clips load headlessly, the flyer with its gliding pose" {
    var lib: Library = .{};
    defer lib.deinit();
    for (@import("content").rules.profiles, 0..) |profile, i| {
        const m = try lib.get(@fromBackingInt(@intCast(i)), profile.model);
        try std.testing.expect(m.rig != null and m.faces.len >= 3000);
        var zones = std.EnumSet(Hit.Zone).init(.{});
        for (m.vertices) |v| zones.insert(v.zone);
        try std.testing.expect(zones.contains(.head) and zones.contains(.chest) and zones.contains(.neck));
    }
    const flyer = try lib.get(.quetzalcoatlus, "pterosaur");
    try std.testing.expect(flyer.rig.?.glide != null);
}
