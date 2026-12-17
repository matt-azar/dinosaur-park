#version 450
#extension GL_GOOGLE_include_directive : require
#include "people.vert.glsl"
#include "fish.glsl"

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
    // Below the belly, these meshes describe the wrist and hock,
    // not the elbow and thigh. The wrist folds forward, the hock back.
    // Undo the exporter's pow(height, 0.8) to recover linear height.
    float t = pow(leg, 1.25);
    float front = sign(p.z);
    float swing = max(0.0, cos(phase));
    float travel = stride * (1.0-lie);
    float reach = hip * (0.72 * sqrt(travel) * sin(phase) - front * 0.32 * lie);
    float bob = hip * (0.085 * travel * travel * abs(sin(a)) - 0.82 * lie);
    float lift = hip * 0.32 * travel * swing * swing;
    float fold = front * hip * (0.19 * travel * swing + 0.37 * lie);
    p.z += t * reach + 4.0 * t * (1.0-t) * fold;
    p.y += mix(bob,lift,t);
    // Match the normal to the tangent of the bent limb. The planted
    // hoof stays level, independent of the bounce at the shoulder.
    if (leg > 0.0)
        n.y = (n.y*hip + n.z*(reach + 4.0*(1.0-2.0*t)*fold)) / (hip + bob - lift);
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
    } else if (kind == 6u) {
        poseFish(p, n, paint.rgb, item.gait, camera.details.x);
    }
    paint.rgb *= mix(0.80 + 0.20*camera.graphics.w, 1.0, solar.w + climate.w);
    vec4 world = item.world * vec4(p, 1.0);
    if (kind == 0u) mask.x = floor(rig.x+0.5);
    if (kind == 3u) {
        // Deform both passes identically. Keep the browse mask in the
        // resting frame so a moving spray never grows new holes.
        mask = vec3(world.x, world.y - item.world[3].y, world.z);
        float flex = max(0.0,mask.y-0.9) * (0.34+0.66*climate.y);
        vec2 phase = camera.details.x*(6.2831853/4096.0)*vec2(652,587);
        vec2 gust = sin(phase + item.world[3].xz*vec2(0.21,0.17));
        world.xz += flex * vec2(0.030,0.018)*gust;
    }
    field = vec4(world.xz,camera.details.x,camera.graphics.z);
    gl_Position = camera.mvp * world;
    worldNormal = normalize(transpose(inverse(mat3(item.world))) * n);
    toEye = camera.eye_start.xyz - world.xyz;
    haze = camera.sky_end;
    fogStart = camera.eye_start.w;
}
