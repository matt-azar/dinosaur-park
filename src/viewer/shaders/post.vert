#version 450

layout(location = 0) out vec2 uv;

void main() {
    // A single oversized triangle. SDL's texture origin is top left,
    // where the corresponding clip-space point is (-1, +1).
    uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(uv * vec2(2.0, -2.0) + vec2(-1.0, 1.0), 0.0, 1.0);
}
