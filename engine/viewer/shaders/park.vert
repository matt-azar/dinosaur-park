#version 450

layout(set = 1, binding = 0, std140) uniform Camera {
    mat4 mvp;
    vec4 eye_start;
    vec4 sky_end;
} camera;

layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec4 color;

layout(location = 0) out vec3 paint;
layout(location = 1) out vec3 to_eye;
layout(location = 2) flat out vec4 haze;
layout(location = 3) flat out float start;

void main() {
    bool hud = color.a == -1.0;
    gl_Position = hud ? vec4(position.xy, 0.0, 1.0) : camera.mvp * vec4(position, 1.0);
    paint = color.rgb;
    if (!hud && dot(normal, normal) > 0.0) {
        vec3 n = normalize(normal);
        vec3 sun = normalize(vec3(-0.46, 0.82, 0.34));
        vec3 bounce = mix(vec3(0.43, 0.42, 0.50), vec3(0.58, 0.70, 0.84), 0.5 + 0.5 * n.y);
        vec3 light = bounce + vec3(0.80, 0.63, 0.35) * max(dot(n, sun), 0.0);
        // Vertex colors and the default SDR target both use sRGB values.
        paint *= sqrt(light);
    }
    to_eye = camera.eye_start.xyz - position;
    haze = camera.sky_end;
    start = hud ? haze.w : camera.eye_start.w;
}
