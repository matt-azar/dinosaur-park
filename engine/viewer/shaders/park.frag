#version 450
#extension GL_GOOGLE_include_directive : require
layout(location = 7) flat in vec4 solar;
layout(location = 8) flat in float warmth;
layout(location = 9) flat in vec4 climate;
#include "sky.glsl"
#include "tracks.glsl"
#ifdef RECEIVE_SHADOWS
#define LAMP_SLOT 1
#define SHADOW_TEXTURE 0
#define SHADOW_UNIFORM 0
#include "sun.glsl"
#else
#define LAMP_SLOT 0
layout(set = 2, binding = 0) uniform sampler2D hudAtlas;
#endif
#include "lamps.glsl"
layout(location = 10) in vec3 surfaceNormal;
layout(location = 11) in float worn;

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
    return 0.55*cloudNoise(p) + 0.27*cloudNoise(turn*p)
         + 0.13*cloudNoise(turn*turn*p) + 0.05*cloudNoise(turn*turn*turn*p);
}

#include "ground.glsl"
#include "water.glsl"

vec3 daylightSky(vec3 ray, vec3 horizon) {
    vec3 sky = skyGradient(ray, horizon);
    float s = max(0.0, dot(ray, solar.xyz));
    vec3 sun = solar.w * (1.0-climate.x) * mix(vec3(1.0,0.941,0.847),vec3(1,0.66,0.34),warmth);
    sky += sun * (0.18*pow(s,6.0) + 0.35*pow(s,60.0) + smoothstep(0.9993,0.9998,s));
    if (ray.y <= 0.0) return sky;
    // Sample higher in the same moving cloud for a shaded underside.
    // Both samples share their drift so the crowns stay attached.
    vec2 p = ray.xz * (1.05 / (ray.y + 0.16));
    float clock = material.y * (6.2831853/4096.0);
    vec2 drift = vec2(1.8*sin(3.0*clock), 1.1-1.1*cos(3.0*clock));
    float edge = max(0.05, 0.64 - 0.50*climate.x - 0.30*climate.y);
    float coverage = smoothstep(edge-0.08, edge+0.07, cloudBank(p+drift)) * smoothstep(0.0,0.18,ray.y);
    float base = max(edge, 0.36);
    float shade = 0.85 * smoothstep(base-0.02,base+0.17,cloudBank(0.88*p+drift));
    vec3 cloud = mix(vec3(246,234,210), vec3(157,154,179), shade)/255.0;
    cloud = mix(cloud, mix(vec3(0.84,0.86,0.87),vec3(0.54,0.58,0.66),shade),climate.x);
    cloud *= mix(vec3(0.52,0.58,0.75),mix(vec3(1),vec3(1.08,0.9,0.75),warmth),solar.w);
    return mix(sky, cloud + sun * (0.28*pow(s,8.0)*(1.0-shade)), coverage);
}

void main() {
#ifndef RECEIVE_SHADOWS
    if (start == -4.0) {
        pixel = vec4(paint * to_eye.x, to_eye.x);
        return;
    }
    if (start == -2.0) {
        pixel = texture(hudAtlas, to_eye.xy) * vec4(paint, 1.0);
        return;
    }
#endif
    if (start == -3.0) {
        vec2 delta = worldXZ - vec2(0.38, 0.08);
        delta.y *= 0.82;
        float glow = exp(-2.9 * dot(delta, delta));
        pixel = vec4(mix(vec3(0.033,0.105,0.113), vec3(0.205,0.374,0.329), glow), 1.0);
        return;
    }
    if (start < 0.0) {
        vec3 ray = normalize(to_eye);
        if (cover.x > 0.0 && -ray.y * haze.w > cover.x) {
            // Ray-plane intersection for the part outside the island. The
            // bed has already written depth everywhere inside the map.
            vec3 delta = ray * (cover.x / -ray.y);
            // Match the generator's four-meter ocean rim. Both sides use
            // the same world-space shoals, independent of the map bounds.
            vec3 sea = lake(worldXZ + delta.xz, 4.0, -delta, haze.rgb, material.y, material.z).rgb;
            pixel = vec4(applyHaze(sea, -delta, haze, cover.y), 1.0);
            return;
        }
        pixel = vec4(worldGrade(daylightSky(ray, haze.rgb)), 1.0);
        return;
    }
    if (material.x == -8.0) {
        // The pointed tail fades to transparent. Premultiply for the scene pass.
        pixel = vec4(vec3(0.77,0.87,0.94)*paint.r, paint.r);
        return;
    }
    // Do this per fragment so even large faces recede smoothly.
    vec3 surface = paint;
    float opacity = 1.0;
    if (material.x == -10.0) {
        opacity = printOpacity(cover) * material.z;
        if (opacity < 0.01) discard;
    } else if (material.x == -7.0) {
        // The pool of light falls off into the same velvet as the backdrop.
        float r = length(worldXZ);
        float fade = 1.0 - smoothstep(3.0,13.0,r);
        float edge = max(0.01, fwidth(r));
        float rings = 1.0-smoothstep(0.01,0.012+edge,min(abs(r-5.88),abs(r-6.04)));
        surface = vec3(0.033,0.105,0.113) + fade * mix(vec3(0.098,0.18,0.162),vec3(0.34,0.38,0.25), exp(-0.07*r*r));
        surface += vec3(0.31,0.23,0.10) * rings * min(1.0, 0.07 / edge);
        surface *= 1.0 - 0.44 * exp(-dot(worldXZ*vec2(0.31,1.18),worldXZ*vec2(0.31,1.18)));
        opacity = 1.0 - smoothstep(9.0,19.0,r);
    } else if (material.x == -3.0) {
        vec4 water = lake(worldXZ,paint.r,to_eye,haze.rgb,material.y,material.z);
        surface = water.rgb;
        opacity = water.a;
    } else if (material.x == -11.0 || material.x == -12.0) {
        surface = deckPlanks(paint, material.x == -11.0 ? worldXZ : worldXZ.yx);
    } else if (material.x >= 0.0) {
        surface = paintedGround(paint,worldXZ,material.x,cover,length(to_eye),material.z);
    }
#ifdef RECEIVE_SHADOWS
    float lit = mix(1.0,daylight(to_eye, solar.y),solar.w);
    surface *= mix(vec3(0.345,0.39,0.54), vec3(1.0), lit);
#endif
    if (lamps.count>0 && material.x>-7.0) {
        vec3 n = dot(surfaceNormal,surfaceNormal)>0.001 ? normalize(surfaceNormal) : vec3(0,1,0);
        vec3 glow = localLight(to_eye,n);
        // Terrain comes pre-lit from the vertex stage. Mix in the local
        // irradiance before fog, with extra headroom for low night light.
        float gain = mix(2.8,0.84,solar.w);
        surface *= sqrt(1.0+gain*glow);
    }
    pixel = vec4(applyHaze(surface, to_eye, haze, start)*opacity, opacity);
}
