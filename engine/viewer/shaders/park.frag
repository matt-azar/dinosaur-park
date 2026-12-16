#version 450
#extension GL_GOOGLE_include_directive : require
#include "sky.glsl"
#ifdef RECEIVE_SHADOWS
#define SHADOW_TEXTURE 0
#define SHADOW_UNIFORM 0
#include "sun.glsl"
#else
layout(set = 2, binding = 0) uniform sampler2D hudAtlas;
#endif

layout(location = 0) in vec3 paint;
layout(location = 1) in vec3 to_eye;
layout(location = 2) flat in vec4 haze;
layout(location = 3) flat in float start;
layout(location = 4) in vec2 worldXZ;
layout(location = 5) flat in vec3 material; // surface code, simulation seconds, graphics preset
layout(location = 6) in vec3 cover;
layout(location = 0) out vec4 pixel;

// Daylight colors from docs/art-direction.md, in the viewer's SDR space.
// Evaluate only where the far plane is visible. The projected plane keeps
// cloud formations fixed in the world as the camera turns.
float hashPoint(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float cloudNoise(vec2 p) {
    vec2 i = floor(p), t = fract(p);
    t *= t * (3.0 - 2.0 * t);
    return mix(mix(hashPoint(i), hashPoint(i+vec2(1,0)), t.x),
               mix(hashPoint(i+vec2(0,1)), hashPoint(i+vec2(1,1)), t.x), t.y);
}

float cloudBank(vec2 p) {
    mat2 turn = mat2(1.6,1.2,-1.2,1.6);
    return 0.58*cloudNoise(p) + 0.28*cloudNoise(turn*p) + 0.14*cloudNoise(turn*turn*p);
}

#include "ground.glsl"
#include "water.glsl"

vec3 daylightSky(vec3 ray, vec3 horizon) {
    vec3 sky = skyGradient(ray, horizon);
    float s = max(0.0, dot(ray, normalize(vec3(-0.46,0.82,0.34))));
    vec3 sun = vec3(1.0,0.941,0.847);
    sky += sun * (0.18*pow(s,6.0) + 0.35*pow(s,60.0) + smoothstep(0.9993,0.9998,s));
    if (ray.y <= 0.0) return sky;
    vec2 p = ray.xz * (2.6 / (ray.y + 0.16));
    float clock = material.y * (6.2831853/4096.0);
    p += vec2(1.8*sin(3.0*clock), 1.1-1.1*cos(3.0*clock));
    float coverage = smoothstep(0.51,0.65,cloudBank(p)) * smoothstep(0.0,0.18,ray.y);
    float shade = 0.85 * smoothstep(0.50,0.76,cloudBank(0.90*p));
    vec3 cloud = mix(vec3(246,234,210), vec3(157,154,179), shade)/255.0;
    return mix(sky, cloud + sun * (0.28*pow(s,8.0)*(1.0-shade)), coverage);
}

void main() {
#ifndef RECEIVE_SHADOWS
    if (start == -2.0) {
        pixel = texture(hudAtlas, to_eye.xy) * vec4(paint, 1.0);
        return;
    }
#endif
    if (start < 0.0) {
        pixel = vec4(daylightSky(normalize(to_eye), haze.rgb), 1.0);
        return;
    }
    // Do this per fragment so even large faces recede smoothly.
    vec3 surface = paint;
    float opacity = 1.0;
    if (material.x == -3.0) {
        vec4 water = lake(worldXZ,paint.r,to_eye,haze.rgb,material.y,material.z);
        surface = water.rgb;
        opacity = water.a;
    } else if (material.x >= 0.0) {
        surface = paintedGround(paint,worldXZ,material.x,cover,length(to_eye),material.z);
    }
#ifdef RECEIVE_SHADOWS
    float lit = daylight(to_eye, 0.78);
    surface *= mix(vec3(0.57,0.69,0.81), vec3(1.0), lit);
#endif
    pixel = vec4(applyHaze(surface, to_eye, haze, start)*opacity, opacity);
}
