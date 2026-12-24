//! Shared with the mesh builder. Neither layout needs SDL or a GPU.
const std = @import("std");
/// Submitted triangle primitives, including the depth pass and the HUD.
/// A model instance contributes triangles for each surface actually drawn.
pub const DrawStats = struct {
    calls: u32 = 0,
    triangles: u64 = 0,

    pub fn add(self: *DrawStats, vertices: u32) void {
        if (vertices == 0) return;
        self.calls += 1;
        self.triangles += vertices / 3;
    }

    pub fn addModels(self: *DrawStats, batch: anytype) void {
        self.calls += batch.calls;
        self.triangles += batch.submitted_triangles;
    }
};

pub const Vertex = extern struct {
    pos: [3]f32,
    normal: [3]f32, // Zero for unlit colors, (u,v,1) for HUD atlas samples.
    color: [4]f32, // sRGB. Alpha tags HUD (-1), sky (-2), water (-3), rain (-8), dust (-14), tool outlines (-15) and packed terrain (>=2).
};

/// Fragment shader block. Slots hold eye-relative position and inverse
/// radius, then RGB intensity and distance falloff.
pub const Lights = extern struct {
    pub const limit = 8;
    sources: [limit][4]f32 = @splat(@splat(0)),
    colors: [limit][4]f32 = @splat(@splat(0)),
    axis: [4]f32 = @splat(0),
    count: u32 = 0,
    spot: u32 = 0,
    padding: [2]u32 = @splat(0),
};

/// The vertex prefix matches seven vec4s after a column-major mat4.
/// SDL clip space has +Y up and depth 0..1.
pub const Camera = extern struct {
    mvp: [16]f32,
    eye: [3]f32,
    fog_start: f32,
    sky: [3]f32,
    fog_end: f32,
    // Simulation seconds, graphics preset, meters per terrain cell, golden hour.
    details: [4]f32 = .{ 0, 1, 2, 0 },
    // Unit direction to the light and strength of direct sunlight.
    sunlight: [4]f32 = .{ -0.46, 0.82, 0.34, 1 },
    // Shadow quality, ground cover, surface detail and twilight brightness.
    graphics: [4]f32 = @splat(1),
    // Cloud cover, rain intensity, grass dryness and sunlight lost to cloud.
    weather: [4]f32 = @splat(0),
    // Water detail, optional effects, wind and lightning.
    environment: [4]f32 = .{ 1, 1, 0, 0 },
    lights: Lights = .{},
};

// The names are part of the contract. A same-sized field swap would
// otherwise leave valid bytes in the wrong shader lanes.
pub fn checkBlock(comptime T: type, comptime size: usize, comptime fields: anytype) void {
    if (@sizeOf(T) != size or std.meta.fieldNames(T).len != fields.len)
        @compileError("Shader block size or field count changed for " ++ @typeName(T));
    for (fields, std.meta.fieldNames(T)) |field, actual| {
        const name, const Field, const offset = field;
        if (!std.mem.eql(u8, actual, name) or @FieldType(T, name) != Field or @offsetOf(T, name) != offset)
            @compileError("Shader layout changed at " ++ @typeName(T) ++ "." ++ name);
    }
}

comptime {
    // Camera.eye_start and sky_end each combine a vec3 and a scalar.
    // The Lamps block begins immediately after the vertex uniform prefix.
    checkBlock(Camera, 464, .{
        .{ "mvp", [16]f32, 0 },
        .{ "eye", [3]f32, 64 },
        .{ "fog_start", f32, 76 },
        .{ "sky", [3]f32, 80 },
        .{ "fog_end", f32, 92 },
        .{ "details", [4]f32, 96 },
        .{ "sunlight", [4]f32, 112 },
        .{ "graphics", [4]f32, 128 },
        .{ "weather", [4]f32, 144 },
        .{ "environment", [4]f32, 160 },
        .{ "lights", Lights, 176 },
    });
    checkBlock(Lights, 288, .{
        .{ "sources", [8][4]f32, 0 },
        .{ "colors", [8][4]f32, 128 },
        .{ "axis", [4]f32, 256 },
        .{ "count", u32, 272 },
        .{ "spot", u32, 276 },
        .{ "padding", [2]u32, 280 },
    });
}
