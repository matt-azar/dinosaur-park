#version 450
#extension GL_GOOGLE_include_directive : require
layout(location = 7) flat in vec4 solar;
layout(location = 8) flat in float warmth;
layout(location = 9) flat in vec4 climate;
#include "sky.glsl"
#include "tracks.glsl"
#ifdef LOW_GROUND
// Static land and water only. Low needs neither the shadow sampler
// nor the shore reflection map. Keep local lamps and live weather.
#define LAMP_SLOT 0
layout(set = 2, binding = 0) uniform sampler2D landTex;
#elif defined(RECEIVE_SHADOWS)
#define LAMP_SLOT 1
#define SHADOW_TEXTURE 0
#define SHADOW_UNIFORM 0
#include "sun.glsl"
#else
#define LAMP_SLOT 0
layout(set = 2, binding = 0) uniform sampler2D hudAtlas;
#endif
#include "lamps.glsl"
#ifndef LOW_GROUND
layout(set = 2, binding = 1) uniform sampler2D landTex;
#endif
layout(set = 2, binding = 2) uniform sampler2D shoreTex;
layout(location = 10) in vec3 surfaceNormal;
layout(location = 11) in float worn;

layout(location = 0) in vec3 paint;
layout(location = 1) in vec3 to_eye;
layout(location = 2) flat in vec4 haze;
layout(location = 3) flat in float start;
centroid layout(location = 4) in vec2 worldXZ;
layout(location = 5) flat in vec3 material; // surface code, simulation seconds, graphics preset
layout(location = 6) in vec3 cover;
layout(location = 0) out vec4 pixel;

// Daylight colors from docs/art-direction.md, in the viewer's SDR space.
// Evaluate only where the far plane is visible. The projected plane keeps
// cloud formations fixed in the world as the camera turns.
#include "ground.glsl"
#include "water.glsl"

void main() {
#ifdef LOW_GROUND
    const float quality = 0.0;
#else
    float quality = material.z;
#endif
#if !defined(RECEIVE_SHADOWS) && !defined(LOW_GROUND)
    if (start == -4.0) {
        pixel = vec4(paint * to_eye.x, to_eye.x);
        return;
    }
    if (start == -2.0) {
        // Tighten the edge on small glyphs while keeping premultiplied
        // coverage. Artwork and minimaps keep their usual mip filtering.
        bool text = to_eye.z > 1.5;
        vec4 ink = texture(hudAtlas, to_eye.xy, text ? -0.38 : 0.0);
        if (text) ink = vec4(clamp(1.16 * ink.a - 0.055, 0.0, 1.0));
        pixel = ink * vec4(paint, 1.0);
        return;
    }
#endif
    if (start == -3.0) {
        pixel = vec4(vec3(10,15,13)/255.0, 1.0);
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
            vec2 seaXZ = worldXZ + delta.xz;
            vec3 sea = lake(seaXZ, 4.0, -delta, haze.rgb, material.y, quality).rgb;
            sea *= cloudShade(seaXZ, material.y, atmosphere.x);
            pixel = vec4(applyHaze(sea, -delta, haze, cover.y, material.y), 1.0);
            return;
        }
        pixel = vec4(worldGrade(daylightSky(ray, haze.rgb, material.y)), 1.0);
        return;
    }
    if (material.x == -8.0) {
        // The pointed tail fades to transparent. Premultiply for the scene pass.
        pixel = vec4(vec3(0.77,0.87,0.94)*paint.r, paint.r);
        return;
    }
    if (material.x == -15.0) {
        // Same profiles as godot/shaders/zig_world_overlay.gdshader.
        float d = abs(cover.y);
        float ink = cover.x;
        if (cover.z > 1.5) ink *= (1.0 - d*d) * (1.0 - d*d);
        else if (cover.z > 0.5) ink *= 1.0 - smoothstep(0.45, 1.0, d);
        pixel = vec4(paint * ink, ink);
        return;
    }
    // Do this per fragment so even large faces recede smoothly.
    vec3 surface = paint;
    vec3 normal = surfaceNormal;
    float opacity = 1.0;
#if !defined(RECEIVE_SHADOWS) && !defined(LOW_GROUND)
    if (material.x == -14.0) {
        // Soft sand over packed earth, broken up by the sky's noise field.
        vec2 uv = cover.xy;
        float t = cover.z;
        float d = dot(uv,uv);
        vec2 q = uv * 1.83 + paint.xy + vec2(0.32, -1.1) * t;
        float n = cloudNoise(q);
        float fringe = cloudNoise(q * 2.31 + 9.3);
        float density = 0.8 + 0.94 * (n - 0.5) + 0.5 * (fringe - 0.5) - d;
        opacity = 0.66 * smoothstep(0.0,0.12,t) * (1.0 - smoothstep(0.14,1.0,t));
        opacity *= smoothstep(0.0,0.84,density) * (1.0 - smoothstep(0.62,1.0,d));
        if (opacity < 0.004) discard;
        surface = mix(vec3(143,110,78),vec3(216,196,154),smoothstep(0.31,0.91,n+uv.y*0.32))/255.0;
    } else
#endif
    if (material.x == -10.0) {
        // Tracks carry their own opacity in place of surface quality.
        opacity = printOpacity(cover) * material.z;
        if (opacity < 0.01) discard;
    } else if (material.x == -7.0) {
        // On the title stage the ground recedes into the dark backdrop.
        float tilt = to_eye.y / max(0.001, length(to_eye.xz));
        float fog = exp(-11.0 * max(0.0, tilt - 0.05));
        surface = mix(vec3(57,66,43), vec3(10,15,13), fog) / 255.0;
    } else if (material.x == -3.0) {
        vec4 water = lake(worldXZ,paint.r,to_eye,haze.rgb,material.y,quality);
        surface = water.rgb;
        opacity = water.a;
    } else if (material.x == -11.0 || material.x == -12.0) {
        surface = deckPlanks(paint, material.x == -11.0 ? worldXZ : worldXZ.yx);
    } else if (material.x >= 0.0) {
        surface = paintedGround(paint,worldXZ,material.x,cover,length(to_eye),quality,material.y,normal);
    }
#ifdef RECEIVE_SHADOWS
    float exposure = daylight(to_eye, solar.y);
#else
    float exposure = 1.0;
#endif
    if (material.x == -7.0) {
        surface *= mix(vec3(0.345,0.39,0.54), vec3(1.0), exposure);
    } else if (eyeHeight > -60.0 && material.x != -10.0) {
        // Only the sun disappears in a cast shadow. Skylight and
        // illumination from nearby slopes still reach the surface.
        vec3 n = dot(normal,normal)>0.001 ? normalize(normal) : vec3(0,1,0);
        float passing = cloudShade(worldXZ, material.y, atmosphere.x);
        if (material.x == -3.0) {
            surface *= passing * mix(vec3(0.54,0.58,0.78),vec3(1.0),mix(1.0,exposure,solar.w));
        } else if (dot(normal,normal)>0.001) {
            vec3 ambient = hemisphere(n);
            if (material.x == 0.0 || material.x == 3.0)
                ambient += skyFill() * (0.21 * cover.z);
            vec3 beam = sunlight() * max(dot(n,solar.xyz),0.0) * exposure;
            surface *= sqrt((ambient + beam) * passing);
            surface = shadeColor(surface, exposure);
        }
    }
    if (lamps.count>0 && (material.x>-7.0 || material.x == -11.0 || material.x == -12.0)) {
        vec3 n = dot(normal,normal)>0.001 ? normalize(normal) : vec3(0,1,0);
        vec3 glow = localLight(to_eye,n);
        // Terrain comes pre-lit from the vertex stage. Mix in the local
        // irradiance before fog, with extra headroom for low night light.
        float gain = mix(2.8,0.84,solar.w);
        surface *= sqrt(1.0+gain*glow);
    }
    pixel = vec4(applyHaze(surface, to_eye, haze, start, material.y)*opacity, opacity);
}
