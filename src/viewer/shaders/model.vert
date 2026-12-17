#version 450
#extension GL_GOOGLE_include_directive : require
#include "people.vert.glsl"

struct Placed {
    mat4 world;
    vec4 tint;
    vec4 gait;
    vec4 look;
    uvec4 info;
};
// SDL Metal uses one buffer namespace. Uniform buffers occupy 0 and 1.
// Vulkan's descriptor sets separate uniform and storage bindings.
#ifdef PARK_METAL
#define STORAGE_BASE 2
#else
#define STORAGE_BASE 0
#endif
layout(std430, set = 0, binding = STORAGE_BASE) readonly buffer Placements { Placed items[]; };
layout(std430, set = 0, binding = STORAGE_BASE + 1) readonly buffer Poses { mat4 joints[]; };
layout(std140, set = 1, binding = 0) uniform Camera {
    mat4 mvp;
    vec4 eye_start;
    vec4 sky_end;
    vec4 details;
    vec4 sunlight;
    vec4 graphics;
    vec4 weather;
} camera;
layout(std140, set = 1, binding = 1) uniform Draw {
    uint start;
    float seconds;
    vec2 spare;
} drawInfo;

layout(location = 0) in vec3 position;
layout(location = 1) in vec3 normal;
layout(location = 2) in vec2 texCoord;
layout(location = 3) in vec2 rig;
layout(location = 4) in vec4 color;
layout(location = 5) in uvec4 joint;
layout(location = 6) in vec4 weights;

layout(location = 0) out vec3 toEye;
layout(location = 1) out vec3 worldNormal;
layout(location = 2) out vec2 uv;
layout(location = 3) out vec4 paint;
layout(location = 4) out vec3 mask;
layout(location = 5) flat out vec4 look;
layout(location = 6) flat out vec4 haze;
layout(location = 7) flat out float fogStart;
layout(location = 8) flat out uint kind;

// The livestock rig stores the diagonal leg pairs and the influence of
// the head in its second UV channel. Same pivots as livestock.gdshader.
void poseLivestock(inout vec3 p, inout vec3 n, vec4 motion, vec3 frame) {
    float a = motion.x * 6.283185307;
    float stride = motion.y;
    float leg = abs(rig.x);
    float lie = fract(motion.w);
    float hip = frame.x;
    float mud = floor(motion.w + 0.001) / 15.0 * clamp(1.15 - p.y / (hip * 2.4), 0.25, 1.0);
    paint.rgb = mix(paint.rgb, vec3(0.28, 0.22, 0.15), mud * 0.72);
    float down = rig.y * (motion.z * 0.95 + stride * 0.06 * sin(a * 2.0));
    mat2 nod = mat2(cos(down), sin(down), -sin(down), cos(down));
    p.yz = frame.yz + nod * (p.yz - frame.yz);
    n.yz = nod * n.yz;
    float toss = max(0.0, -motion.z);
    p.z += toss * (1.0 - leg) * (0.21 + rig.y * 0.18);
    p.y += toss * (1.0 - leg) * (0.04 + 0.06 * p.z);
    float phase = a + (rig.x < 0.0 ? 3.141592654 : 0.0);
    float angle = sin(phase) * stride * 0.55;
    p.z += sin(angle) * hip * leg;
    p.y += (1.0 - cos(angle)) * hip * leg + max(0.0, cos(phase)) * stride * 0.07 * leg;
    p.y += abs(sin(a)) * stride * stride * 0.04 + hip * (0.85 * leg - 0.82) * lie;
}

layout(location = 9) flat out vec4 solar;
layout(location = 10) flat out float warmth;

layout(location = 11) flat out vec4 climate;

layout(location = 12) flat out float eyeHeight;
layout(location = 13) out vec4 field;

void main() {
    eyeHeight = camera.eye_start.y;
    climate = camera.weather;
    solar = camera.sunlight;
    warmth = camera.details.w;
    Placed item = items[drawInfo.start + gl_InstanceIndex];
    kind = item.info.x;
    vec3 p = position;
    vec3 n = normal;
    paint = item.tint * color;
    uv = texCoord;
    mask = vec3(0.0);
    look = item.look;
    if (kind == 1u) {
        uvec4 bone = joint + uvec4(item.info.y);
        mat4 skin = joints[bone.x] * weights.x + joints[bone.y] * weights.y
                  + joints[bone.z] * weights.z + joints[bone.w] * weights.w;
        p = (skin * vec4(p, 1.0)).xyz;
        n = mat3(skin) * n;
    } else if (kind == 2u) {
        paint = item.tint;
        mask = vec3(color.rg, float(rig.y < 0.0));
        posePerson(p, n, rig, color, item.gait, item.look, drawInfo.seconds);
    } else if (kind == 4u) {
        poseLivestock(p, n, item.gait, item.look.xyz);
    }
    paint.rgb *= mix(0.80 + 0.20*camera.graphics.w, 1.0, solar.w + climate.w);
    vec4 world = item.world * vec4(p, 1.0);
    field = vec4(world.xz,camera.details.x,camera.graphics.z);
    if (kind == 3u) mask = vec3(world.x, world.y - item.world[3].y, world.z);
    gl_Position = camera.mvp * world;
    worldNormal = normalize(transpose(inverse(mat3(item.world))) * n);
    toEye = camera.eye_start.xyz - world.xyz;
    haze = camera.sky_end;
    fogStart = camera.eye_start.w;
}
