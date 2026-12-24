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
#ifdef PACKED_JOINTS
#define JOINT_MATRIX mat3x4
#else
#define JOINT_MATRIX mat4
#endif
layout(std430, set = 0, binding = STORAGE_BASE) readonly buffer Placements { Placed items[]; };
layout(std430, set = 0, binding = STORAGE_BASE + 1) readonly buffer Poses { JOINT_MATRIX joints[]; };
layout(std140, set = 1, binding = 0) uniform Camera {
    mat4 mvp;
    vec4 eye_start;
    vec4 sky_end;
    vec4 details;
    vec4 sunlight;
    vec4 graphics;
    vec4 weather;
    vec4 environment;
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
layout(location = 2) out vec2 uv;
layout(location = 4) out vec3 mask;
layout(location = 5) flat out vec4 look;
layout(location = 8) flat out uint kind;
layout(location = 13) out vec4 field;
#ifdef SHADOW_PASS
// Keep the same deformation code. Its color and normal work is dead
// in this variant, which exports only the six leaf and cutout inputs.
vec4 paint;
vec4 climate;
#else
layout(location = 1) out vec3 worldNormal;
layout(location = 3) out vec4 paint;
layout(location = 6) flat out vec4 haze;
layout(location = 7) flat out float fogStart;
layout(location = 9) flat out vec4 solar;
layout(location = 10) flat out float warmth;
layout(location = 11) flat out vec4 climate;
layout(location = 12) flat out float eyeHeight;
layout(location = 14) flat out vec2 atmosphere;
#endif

// The stock meshes encode diagonal pairs in the sign of UV2.x. Recover
// height from the exporter's pow(height, 0.8). Exclude the soft underside
// between the legs so a lifted wrist cannot pull the belly into a point.
void poseLivestock(inout vec3 p, inout vec3 n, vec4 motion, vec4 frame, uint number, float build) {
    float hip = frame.x;
    // build: the fraction how far it swims, the whole part its limp and how
    // wasted it is (`stockBuild` in models.zig).
    float whole = floor(build);
    float swim = min(1.0,(build - whole) / 0.99);
    float gaunt = floor(whole / 16.0) / 15.0;
    float limp = mod(whole,16.0) / 15.0;
    float t = pow(abs(rig.x),1.25) * smoothstep(0.08,0.19,abs(p.z));
    float front = sign(p.z);
    float side = (number & 1u) == 0u ? 1.0 : -1.0;
    // Days of hunger narrow the trunk and draw the belly up. The hips,
    // shoulders, legs and skull keep their size, so they stand out.
    float trunk = gaunt * (1.0-t) * (1.0 - min(1.0,abs(rig.y))) * (1.0 - 0.6*smoothstep(0.10,0.30,abs(p.z)));
    p.x *= 1.0 - 0.38*trunk;
    p.y += 0.30*trunk * max(0.0,1.45*hip - p.y);
    float fall = frame.w;
    float fold = smoothstep(0.0,0.56,fall);
    // motion.w: whole part the mud, fraction how far it is lying down, or
    // when negative how far through a rearing strike (Animals.stockRear).
    float coded = abs(motion.w);
    float rear = motion.w < 0.0 ? fract(coded) : 0.0;
    float lie = mix(motion.w < 0.0 ? 0.0 : fract(coded),0.70,fold);
    float stride = motion.y * (1.0-fold);
    float stepSize = smoothstep(0.0,0.34,stride) * (1.0-lie);
    float run = smoothstep(0.46,0.73,stride);
    float a = motion.x * 6.283185307;
    float mud = floor(coded + 0.001) / 15.0 * clamp(1.15 - p.y / (hip * 2.4), 0.25, 1.0);
    paint.rgb = mix(paint.rgb, vec3(0.28, 0.22, 0.15), mud * 0.72);

    // Offset the breath and occasional glance by permanent animal number.
    // Neither the idle clock nor the stride moves a settled carcass.
    float seed = float(number % 199u) * 2.399963;
    float clock = camera.details.x * (6.283185307 / 4096.0);
    float breath = sin(clock * 1293.0 + seed) * (1.0-fold);
    float glance = sin(clock * 754.0 + seed) * smoothstep(0.20,0.94,sin(clock * 405.0 + seed));
    float quiet = 1.0 - clamp(abs(motion.z) + stride,0.0,1.0);
    float turn = rig.y * mix(0.23 * glance * quiet + 0.055 * stepSize * sin(a),-side * 0.10,fold);
    mat2 yaw = mat2(cos(turn),-sin(turn),sin(turn),cos(turn));
    p.xz = vec2(0.0,frame.z) + yaw * (p.xz - vec2(0.0,frame.z));
    n.xz = yaw * n.xz;
    float down = rig.y * mix(motion.z * 0.95 + 0.09 * stepSize * sin(2.0*a - 0.6)
                           + 0.035 * breath,0.58,smoothstep(0.04,0.74,fall));
    down += rig.y * 0.30 * limp * stepSize * max(0.0,sin(a));
    // Lift the snout clear. Ease out of the grazing and walking nod.
    down = mix(down, -0.37 * rig.y, swim);
    mat2 nod = mat2(cos(down),sin(down),-sin(down),cos(down));
    p.yz = frame.yz + nod * (p.yz - frame.yz);
    n.yz = nod * n.yz;
    float toss = max(0.0,-motion.z) * (1.0-fold);
    p.z += toss * (1.0-t) * (0.21 + rig.y * 0.18);
    p.y += toss * (1.0-t) * (0.04 + 0.06 * p.z);

    // A four-beat walk gathers into a diagonal trot. During stance the
    // hoof moves backward by the distance traveled. The swing spline
    // matches that velocity at lift-off and landing.
    bool diagonal = (rig.x == 0.0 ? position.x*front : rig.x) < 0.0;
    float phase = fract(motion.x + (diagonal ? 0.5 : 0.0) - front * (0.125 - 0.08*run));
    float duty = mix(0.48,0.245,run);
    float swing = clamp((phase-duty)/(1.0-duty),0.0,1.0);
    float arc = 4.0*swing*(1.0-swing);
    arc *= arc;
    float reach = stepSize * mix(0.55,0.90,run) * (duty - 2.0*phase + 2.0*smoothstep(0.0,1.0,swing));
    // Brace the forequarters ahead of the hindquarters during the
    // faster recovery. Otherwise both hooves pass through one another.
    reach += front * stepSize * (0.012 + 0.10*run);
    // Let the shoulder blade and haunch rotate into a long step. Only
    // the leading edge of a long reach needs easing before touchdown.
    reach -= front * 0.84 * max(0.0,front*reach - 0.26);
    float root = smoothstep(0.09,0.23,abs(position.z)) * (1.0-smoothstep(0.33,0.43,abs(position.z)));
    root *= smoothstep(0.015,0.07,abs(position.x)) * (1.0-smoothstep(hip,hip*1.6,position.y));
    p.z += 0.22*root*(1.0-t)*reach*(1.0-swim);
    float lift = hip * mix(0.25,0.41,run) * stepSize * arc;
    float chest = smoothstep(-0.25,0.25,position.z);
    float load = cos(2.0*a + mix(1.1,-1.1,chest)*(1.0-run));
    float bob = hip * (stepSize*(0.03+0.045*run)*load + 0.019*breath - 0.82*lie);
    // Lame in a foreleg, it drops its shoulders and nods each time that leg
    // takes the weight.
    float falter = limp * stepSize * (1.0-swim);
    float give = max(0.0,sin(a));
    bob -= hip * 0.20 * falter * give * (0.35 + 0.65*chest);

    // The visible hinges are the wrist and hock. Fold in opposite
    // directions. The lower pair takes the weight before the upper
    // legs relax inward, with the hooves folded back toward the belly.
    float upper = smoothstep(-0.04,0.04,position.x*side);
    float settle = smoothstep(0.35,0.94,fall);
    float bend = front * hip * (0.21*stepSize*arc + 0.37*lie + 0.06*upper*settle);
    reach -= front * hip * (0.32*lie + (0.36*upper-0.10)*settle);
    lift += hip * (0.08 + 0.14*upper) * settle;
    if (swim > 0.0) {
        // Keep paddling while treading. Opposing diagonals pull down
        // and back before recovering with the hoof tucked under the body.
        float stroke = a + clock*4221.0 + seed + (diagonal ? 3.141593 : 0.0) + 0.45*front;
        float pull = sin(stroke);
        float recovery = 0.5 + 0.5*cos(stroke);
        float drive = 0.45 + 0.55*stepSize;
        reach = mix(reach, hip*(0.45*pull*drive - 0.18), swim);
        lift = mix(lift, hip*(0.23 + 0.33*recovery), swim);
        bend = mix(bend, front*hip*(0.16 + 0.18*recovery), swim);
        bob = mix(bob, hip*(-0.22 + 0.057*breath + 0.047*cos(2.0*stroke)), swim);
    }
    // Keep the hoof's width as the lower leg swings over the toes.
    float hoof = smoothstep(0.78,0.92,t);
    p.z += mix(t*reach + 4.0*t*(1.0-t)*bend,reach,hoof);
    p.y += mix(bob,lift,t);
    if (t > 0.0)
        n.y = mix((n.y*hip + n.z*(reach + 4.0*(1.0-2.0*t)*bend)) / (hip + bob - lift),n.y,hoof);
    p.x += hip*(1.0-t)*(0.063*stepSize*sin(a + 1.5*chest) + 0.025*breath*clamp(position.x/hip*3.0,-1.0,1.0));

    if (rear > 0.0) {
        // Up on the hind legs with the front legs folded, then down with
        // the front hooves struck ahead at contact (0.34 of the strike).
        float up = smoothstep(0.0,0.22,rear) * (1.0-smoothstep(0.24,0.36,rear));
        float tuck = smoothstep(0.02,0.2,rear) * (1.0-smoothstep(0.22,0.32,rear));
        float strike = smoothstep(0.22,0.34,rear) * (1.0-smoothstep(0.46,0.85,rear));
        float fore = position.z > 0.0 ? 1.0 : 0.0;
        p.z += fore*hip*(t*(0.36*strike - 0.30*tuck) + 4.0*t*(1.0-t)*0.16*tuck);
        p.y += fore*hip*t*(0.42*tuck + 0.06*strike);
        // Pitch about the hind hips. The hind hooves stay planted.
        float angle = 0.85*up*(1.0 - (1.0-fore)*t);
        float c = cos(angle), s = sin(angle);
        mat2 pitch = mat2(c,-s,s,c);
        vec2 pivot = vec2(hip,-0.29);
        p.yz = pivot + pitch*(p.yz-pivot);
        n.yz = pitch*n.yz;
    }

    if (fall > 0.0) {
        // Drop the chest first. Roll around the rib cage and let the
        // head and the underside of the folded legs settle on the ground.
        p.y -= hip*(0.14+0.13*upper)*settle*4.0*t*(1.0-t);
        float roll = smoothstep(0.22,0.90,fall);
        float angle = side * (1.45*roll + 0.08*sin(3.14159265*settle));
        float c = cos(angle), s = sin(angle);
        mat2 tip = mat2(c,s,-s,c);
        // Transfer support from the outer hoof to the flank.
        float support = max(0.45,(0.87-0.08*settle)*c + 0.303*abs(s));
        p.xy = tip * (p.xy-vec2(0.0,hip*0.87)) + vec2(0.0,hip*support);
        n.xy = tip * n.xy;
        p.y = max(p.y,0.0);
    }
}

void main() {
    climate = camera.weather;
#ifndef SHADOW_PASS
    eyeHeight = camera.eye_start.y;
    atmosphere = camera.environment.yw;
    solar = camera.sunlight;
    warmth = camera.details.w;
#endif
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
        JOINT_MATRIX blend = joints[bone.x] * weights.x + joints[bone.y] * weights.y
                           + joints[bone.z] * weights.z + joints[bone.w] * weights.w;
#ifdef PACKED_JOINTS
        mat4x3 skin = transpose(blend);
#else
        mat4 skin = blend;
#endif
        p = (skin * vec4(p, 1.0)).xyz;
        n = mat3(skin) * n;
    } else if (kind == 2u) {
        paint = item.tint;
        mask = vec3(color.rg, float(rig.y < 0.0));
        posePerson(p, n, rig, color, item.gait, item.look, drawInfo.seconds);
    } else if (kind == 4u) {
        poseLivestock(p, n, item.gait, item.look, item.info.z, uintBitsToFloat(item.info.w));
    } else if (kind == 6u) {
        poseFish(p, n, paint.rgb, item.gait, camera.details.x);
    }
#ifndef SHADOW_PASS
    paint.rgb *= mix(0.80 + 0.20*camera.graphics.w, 1.0, solar.w + climate.w);
#endif
    vec4 world = item.world * vec4(p, 1.0);
    // Rest-space height keeps mud on the boots while crawling or seated.
    if (kind == 1u && look.y > 0.0) mask.x = position.y;
    if (kind == 7u) mask = position;
    if (kind == 0u) mask.x = floor(rig.x+0.5);
    if (kind == 3u) {
        // Deform both passes identically. Keep the browse mask in the
        // resting frame so a moving spray never grows new holes.
        mask = vec3(world.x, world.y - item.world[3].y, world.z);
        float crown = smoothstep(0.06,0.97,mask.y*look.z);
        // Seed variation at planting, with less lean on the old giants.
        world.xz += crown * (world.xz - item.world[3].xz) * item.gait.z;
        world.xz += mask.y * crown * item.gait.xy * (0.054*item.gait.w);
        paint.rgb *= vec3(1.0+item.gait.z,1.0+0.3*item.gait.z,1.0-0.8*item.gait.z);
        float flex = max(0.0,mask.y-0.9) * camera.environment.z;
        vec2 phase = camera.details.x*(6.2831853/4096.0)*vec2(652,587);
        vec2 gust = sin(phase + item.world[3].xz*vec2(0.21,0.17) + vec2(0.0,1.5707963));
        world.xz += flex * vec2(0.030,0.018)*gust;
    }
    field = vec4(world.xz,camera.details.x,camera.graphics.z);
    gl_Position = camera.mvp * world;
    toEye = camera.eye_start.xyz - world.xyz;
#ifndef SHADOW_PASS
    worldNormal = normalize(transpose(inverse(mat3(item.world))) * n);
    haze = camera.sky_end;
    fogStart = camera.eye_start.w;
#endif
}
