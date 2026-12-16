//! Shared with the mesh builder. Neither layout needs SDL or a GPU.
pub const Vertex = extern struct {
    pos: [3]f32,
    normal: [3]f32, // Zero for unlit colors, (u,v,1) for HUD atlas samples.
    color: [4]f32, // sRGB. Alpha tags HUD (-1), sky (-2), water (-3), rain (-8) and packed terrain (>=2).
};

/// Matches six vec4s after a column-major mat4 in the vertex shader.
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
};
