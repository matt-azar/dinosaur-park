//! Shared with the mesh builder. Neither layout needs SDL or a GPU.
pub const Vertex = extern struct {
    pos: [3]f32,
    normal: [3]f32, // Zero for unlit colors, (u,v,1) for HUD atlas samples.
    color: [4]f32, // sRGB, 0..1. Clip space markers are -1 for HUD and -2 for sky.
};

/// Matches two vec4s after a column-major mat4 in the vertex shader.
/// SDL clip space has +Y up and depth 0..1.
pub const Camera = extern struct {
    mvp: [16]f32,
    eye: [3]f32,
    fog_start: f32,
    sky: [3]f32,
    fog_end: f32,
};
