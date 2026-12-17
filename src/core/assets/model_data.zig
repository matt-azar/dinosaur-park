//! The viewer's small glTF profile. Parsed names, meshes and animation keys
//! belong to a single model arena. Matrices are column major, +Y up, +Z ahead.
pub const Vec = [3]f32;
pub const Vec4 = [4]f32;
pub const Mat4 = [16]f32;
pub const identity: Mat4 = .{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 };
pub const max_bones = 128;

pub const Vertex = extern struct {
    position: Vec,
    normal: Vec,
    uv: [2]f32 = .{ 0, 0 },
    uv2: [2]f32 = .{ 0, 0 },
    color: Vec4 = @splat(1),
    joints: [4]u16 = @splat(0),
    weights: Vec4 = .{ 1, 0, 0, 0 },
};

pub const Surface = struct {
    first: u32,
    count: u32,
    albedo: ?[]const u8 = null,
    normal: ?[]const u8 = null,
    orm: ?[]const u8 = null,
    factor: Vec4 = @splat(1),
    alpha_mode: enum { OPAQUE, MASK, BLEND } = .OPAQUE,
    cutoff: f32 = 0.5,
    repeat: bool = true,
    properties: []const Property = &.{},

    // Numeric material extras are exporter-defined. Keep their names and
    // values independent of the parser's temporary JSON storage.
    pub const Property = struct { name: []const u8, value: f32 };

    pub fn property(self: Surface, name: []const u8) ?f32 {
        for (self.properties) |p| if (@import("std").mem.eql(u8, p.name, name)) return p.value;
        return null;
    }
};

pub const Bone = struct {
    name: []const u8,
    parent: ?u16 = null,
    translation: Vec = .{ 0, 0, 0 },
    rotation: Vec4 = .{ 0, 0, 0, 1 },
    scale: Vec = @splat(1),
    inverse_bind: Mat4 = identity,
};

pub const Channel = struct {
    bone: u16,
    path: enum { rotation, translation, scale },
    times: []const f32,
    values: []const Vec4,
};

pub const Clip = struct {
    name: []const u8,
    duration: f32,
    channels: []const Channel,
};

pub const Bounds = struct { min: Vec, max: Vec };

pub const Model = struct {
    vertices: []const Vertex,
    indices: []const u32,
    surfaces: []const Surface,
    min: Vec,
    max: Vec,
    bones: []const Bone = &.{},
    clips: []const Clip = &.{},

    /// The vehicle packs use disjoint vertex ranges for each moving part.
    /// An older static mesh can still be displayed without the extra joints.
    pub fn bindRigid(self: *Model, allocator: @import("std").mem.Allocator, surfaces: []const u16) !void {
        if (self.surfaces.len != surfaces.len) return;
        const vertices = try allocator.dupe(Vertex, self.vertices);
        for (self.surfaces, surfaces) |surface, joint| {
            for (self.indices[surface.first..][0..surface.count]) |index| {
                vertices[index].joints = .{ joint, 0, 0, 0 };
                vertices[index].weights = .{ 1, 0, 0, 0 };
            }
        }
        self.vertices = vertices;
    }
};
