#version 450

layout(set = 1, binding = 0, std140) uniform Camera {
    mat4 mvp;
    vec4 eye_start;
    vec4 sky_end;
    vec4 details;
} camera;

layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec4 color;

layout(location = 0) out vec3 paint;
layout(location = 1) out vec3 to_eye;
layout(location = 2) flat out vec4 haze;
layout(location = 3) flat out float start;

layout(location = 4) out vec2 worldXZ;
layout(location = 5) flat out vec3 material;
layout(location = 6) out vec3 cover;

void main() {
    worldXZ = position.xz;
    material = vec3(-1.0, camera.details.xy);
    cover = vec3(0);
    if (color.a >= 2.0) {
        uint data = uint(color.a) - 2u;
        uint type = data & 7u;
        data >>= 3u;
        material.x = float(type);
        if (type == 1u || type == 2u || type == 5u || type == 6u) {
            cover = vec3(float(data), camera.details.z, 0.0);
        } else {
            cover = vec3(data & 63u, (data >> 6u) & 63u, data >> 12u) / 63.0;
        }
    }
    if (color.a == -2.0) {
        // Camera rows are scaled right, scaled up and unit forward.
        mat4 rows = transpose(camera.mvp);
        vec3 x = rows[0].xyz, y = rows[1].xyz;
        to_eye = rows[3].xyz + x * (position.x / dot(x,x)) + y * (position.y / dot(y,y));
        gl_Position = vec4(position.xy, 1.0, 1.0);
        paint = vec3(0.0);
        haze = camera.sky_end;
        start = -1.0;
        return;
    }
    bool hud = color.a == -1.0;
    gl_Position = hud ? vec4(position.xy, 0.0, 1.0) : camera.mvp * vec4(position, 1.0);
    paint = color.rgb;
    if (hud && normal.z == 1.0) {
        // HUD rectangles and glyphs share one ordered stream. For an
        // atlas quad the normal field carries its UV coordinates.
        to_eye = normal;
        start = -2.0;
        haze = vec4(0.0);
        return;
    }
    if (color.a == -3.0) {
        material.x = -3.0;
    } else if (!hud && dot(normal, normal) > 0.0) {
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
