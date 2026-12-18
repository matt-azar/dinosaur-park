#version 450
#extension GL_GOOGLE_include_directive : require
#include "people.frag.glsl"
#include "browse.glsl"
#if defined(LOW_CANOPY) || defined(LOW_RIGID)
// Low single-sample passes need only albedo and local lights.
#define LOW_MATERIAL
#define LAMP_SLOT 1
#ifdef LOW_CANOPY
const uint kind = 3u;
#else
const uint kind = 0u;
#endif
#else
layout(location = 8) flat in uint kind;
#define SHADOW_TEXTURE 3
#define SHADOW_UNIFORM 1
#include "sun.glsl"
#define LAMP_SLOT 2
#endif
#include "lamps.glsl"
layout(location = 9) flat in vec4 solar;
layout(location = 10) flat in float warmth;
layout(location = 11) flat in vec4 climate;
#include "sky.glsl"
#include "surfaces.glsl"

layout(location = 13) in vec4 field;
layout(location = 0) in vec3 toEye;
layout(location = 1) in vec3 worldNormal;
layout(location = 2) in vec2 uv;
layout(location = 3) in vec4 paint;
layout(location = 4) in vec3 mask;
layout(location = 5) flat in vec4 look;
layout(location = 6) flat in vec4 haze;
layout(location = 7) flat in float fogStart;
layout(location = 0) out vec4 pixel;

layout(set = 2, binding = 0) uniform sampler2D albedoTex;
#ifndef LOW_MATERIAL
layout(set = 2, binding = 1) uniform sampler2D detailTex;
layout(set = 2, binding = 2) uniform sampler2D ormTex;
#endif
layout(set = 3, binding = 0, std140) uniform Material {
    vec4 base;
    float cutoff;
    float normalAmount;
    float ormAmount;
    uint finish; // 0 plain, 1 transparent glass, 2 park architecture
} material;

// Recover the texture tangent frame after skinning. Keep the handedness
// of mirrored UV islands. Degenerate UVs keep the mesh's smooth normal.
vec3 relief(vec3 n, vec3 tangentNormal) {
    vec3 dx = dFdx(-toEye), dy = dFdy(-toEye);
    vec2 du = dFdx(uv), dv = dFdy(uv);
    float det = du.x * dv.y - du.y * dv.x;
    vec3 t = (dx * dv.y - dy * du.y) * sign(det);
    t -= n * dot(n, t);
    if (dot(t, t) < 1e-20) return n;
    t = normalize(t);
    vec3 b = cross(n, t) * sign(dot(cross(n, t), (dy * du.x - dx * dv.x)) * det);
    return normalize(mat3(t, b, n) * tangentNormal);
}

void main() {
#ifdef LOW_MATERIAL
    const float quality = 0.0;
#else
    float quality = field.w;
#endif
#ifdef LOW_CANOPY
    const uint finish = 0u;
#else
    uint finish = material.finish;
#endif
#if !defined(GL_ES) && !defined(LOW_MATERIAL)
    gl_SampleMask[0] = -1;
#endif
    // A walker can pass through the lens in a crowd. Clear only
    // fragments at arm's length, leaving the rest of the figure lit.
    // Bit 10 marks the seated crew next to the owner (occupants.zig).
    if (kind == 2u && dot(toEye,toEye) < 1.21 && (int(look.y) & 1024) == 0) {
        float keep = smoothstep(0.24,1.21,dot(toEye,toEye));
        if (fract(52.9829189 * fract(dot(gl_FragCoord.xy,vec2(0.06711056,0.00583715)))) >= keep) discard;
    }
    // The two utility trucks have painted glass welded to the shell.
    // Open the windscreen and side lights only for the onboard camera.
    // The shadow pass and every exterior view keep the original hull.
    if (kind == 7u && mask.y > look.x && mask.y < look.y && mask.z > look.z && mask.z < look.w + 0.16) {
        float pillar = look.w - 0.38 * (mask.y - look.x);
        if (abs(mask.x) < 0.68 || abs(mask.z - pillar) > 0.044) discard;
    }
    if (kind == 5u) {
        // Soft contact under feet, roots and furniture. It shares the transparent
        // pass with glass, but has no reflections or hard outer edge.
        float visibility = fogStart < haze.w ? 1.0 - smoothstep(fogStart, haze.w, length(toEye)) : 1.0;
        float fade;
        if (look.x > 0.0) {
            vec2 distanceM = (abs(uv)-1.0)*look.xy + 0.24;
            fade = 1.0-smoothstep(0.0,0.24,length(max(vec2(0.0),distanceM)));
        } else {
            fade = 1.0-smoothstep(0.0,1.0,length(uv));
        }
        pixel = vec4(0.042, 0.055, 0.074, paint.a * visibility * fade);
        return;
    }
    vec2 footprint = fwidth(uv);
    vec4 dye = texture(albedoTex, uv);
#ifdef LOW_MATERIAL
    const vec4 detail = vec4(0);
    const vec3 orm = vec3(1.0, 0.84, 0.0);
#else
    vec4 detail = texture(detailTex, uv);
    vec3 orm = mix(vec3(1.0, 0.84, 0.0), texture(ormTex, uv).rgb, material.ormAmount);
#endif
    float alpha = dye.a * paint.a * material.base.a;
    // Carry weak leaf edges across the multisample thresholds below
    // instead of snapping all samples on and off at the cutout line.
    float edge = 0.0;
#if !defined(GL_ES) && !defined(LOW_MATERIAL)
    if (kind == 3u && quality >= 1.5) {
        float band = clamp(fwidth(alpha)*0.53,0.045,0.29);
        edge = 1.0-smoothstep(material.cutoff-band,material.cutoff+band,alpha);
        if (edge >= 1.0) discard;
    } else
#endif
    if (alpha < material.cutoff) discard;
    if (kind == 3u) {
        // In first person only the nearest leaves yield to the camera.
        // Keep bark solid and leave the tree intact in the sun pass.
        float fade = max(edge,look.w);
        if (dye.g > max(dye.r, dye.b) + 0.01) {
            float keep = smoothstep(2.25 * 2.25, 3.25 * 3.25, dot(toEye, toEye));
            fade = max(fade, 1.0 - keep);
        }
        float threshold = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
#if defined(GL_ES) || defined(LOW_MATERIAL)
        if (threshold < fade) discard;
#else
        // Thin the canopy a sample at a time. The first bit retains
        // the single-sample pattern, two samples split it in half,
        // and four give four distinct thresholds inside the pixel.
        if (fade > 0.0) {
            vec4 d = fract(threshold + vec4(0.0,0.5,0.25,0.75));
            ivec4 keep = ivec4(step(vec4(fade),d));
            int coverage = keep.x + 2*keep.y + 4*keep.z + 8*keep.w;
            if (coverage == 0) discard;
            gl_SampleMask[0] = coverage;
        }
#endif
    }
    vec3 base = dye.rgb;
    if (kind == 3u) {
        browseTree(base, mask, look.xyz);
        if (quality > 0.5)
            base = treePaint(base, mask, dot(toEye,toEye), dye.g > max(dye.r,dye.b)+0.01);
    }
    if (kind == 2u) base = paintPerson(base, mask, detail.rga, look);
    if (kind == 1u && look.y > 0.0) {
        float soil = look.y * (1.0-smoothstep(0.1,0.6,mask.x));
        base *= mix(vec3(1),vec3(0.42,0.34,0.26),soil);
#ifndef LOW_MATERIAL
        orm.g = min(1.0,orm.g + 0.2*soil);
#endif
    }
    bool indoors = eyeHeight <= -60.0;
    vec3 pigment = paint.rgb * material.base.rgb;
    int layer = kind == 0u ? int(mask.x+0.5) : 0;
    if (layer != 0) base = surfacePaint(pigment,dye.rgb,layer,uv,footprint,indoors,quality);
    else base *= pigment;
    if (finish == 2u) {
        // Use the artist's park_finish flag. Neutralize only the painted
        // architecture, leaving the neighboring furniture and signs alone.
        float value = dot(base, vec3(0.299,0.587,0.114));
        base = mix(vec3(value),base,0.78)*vec3(1.02,1.0,0.95);
    }
    vec3 n = normalize(worldNormal);
    vec3 v = normalize(toEye);
    if ((kind == 3u || kind == 6u) && dot(v,n) < 0.0) n = -n;
#ifndef LOW_MATERIAL
    if (material.normalAmount > 0.0) {
        vec3 tangent = mix(vec3(0,0,1), detail.rgb * 2.0 - 1.0, material.normalAmount);
        if (kind == 1u && look.x > 0.0 && quality > 0.5)
            hideScales(base,tangent,uv*look.x,footprint*look.x,orm.g);
        n = relief(n,tangent);
    }
#endif
    vec3 sun = solar.xyz;
    float facing = max(dot(n, sun), 0.0);
#ifdef LOW_MATERIAL
    const float exposure = 1.0;
#else
    float exposure = daylight(toEye, max(0.0, dot(normalize(worldNormal),sun)));
#endif
    float lit = solar.w * exposure;
    float occlusion = mix(0.35, 1.0, orm.r);
    bool exterior = eyeHeight > -60.0 && fogStart < haze.w;
    vec3 bounce = mix(vec3(0.35,0.32,0.40), vec3(0.52,0.65,0.82), 0.5 + 0.5*n.y);
    vec3 key = vec3(0.91,0.75,0.48) * facing * lit;
    float passing = 1.0;
    if (exterior) {
        bounce = hemisphere(n);
        key = sunlight()*facing*exposure;
        passing = cloudShade(field.xy,field.z,atmosphere.x);
        if (kind == 3u && dye.g > max(dye.r,dye.b)+0.01) {
            // Hold the crown together even when two intersecting sprays
            // face opposite ways. Let low branches keep their cool shade.
            float crown = smoothstep(0.15,0.90,mask.y*look.z);
            float leaf = mix(abs(dot(n,sun)),solar.y,0.55);
            float backLight = max(0.0,dot(-v,sun));
            leaf += 0.24 * backLight * backLight * crown;
            key = sunlight()*leaf*exposure*vec3(0.92,0.96,0.69);
            bounce = mix(bounce,skyFill(),0.42)*(0.96+0.40*crown);
            base *= mix(vec3(0.83,0.98,0.98),vec3(1.08,1.04,0.96),crown);
        } else if (kind == 2u || (kind == 1u && look.x > 0.0)) {
            // Soft fill on the shaded side of faces, frills and flanks.
            float fill = (kind == 1u ? 0.32 : 0.16) * solar.w;
            bounce += vec3(1.0,0.87,0.78)*fill*(1.0-facing*exposure);
        }
    } else if (indoors) {
        bounce = mix(vec3(0.43,0.35,0.27),vec3(0.68,0.62,0.53),0.5+0.5*n.y);
        key *= 0.52;
    }
    float roughness = layer == 4 ? 0.46 : max(0.2, orm.g);
#ifdef LOW_MATERIAL
    // Retain broad rim lighting and omit subpixel glossy highlights.
    const float spec = 0.0;
#else
    float spec = pow(max(dot(n,normalize(v+sun)),0.0), mix(160.0, 8.0, roughness * roughness));
#endif
    vec3 light = (bounce*occlusion + key)*passing + localLight(toEye,n)*occlusion;
    vec3 rgb = base * sqrt(light) + vec3(1.0,0.94,0.77) * lit * spec * (0.015 + 0.18*(1.0-roughness) + orm.b * 0.12);
    if (exterior) {
        rgb = shadeColor(rgb,exposure);
        float rim = pow(1.0-clamp(dot(n,v),0.0,1.0),3.0);
        rgb += skyFill()*rim*(0.5+0.5*n.y)*roughness*(kind == 3u ? 0.14 : (kind == 1u ? 0.35 : 0.20));
    }
    if (layer == 7 && exterior) {
        float sky = smoothstep(-0.25,0.7,reflect(-v,n).y);
        float streak = smoothstep(0.79,1.0,sin(dot(uv, vec2(4.4,5.6))));
        rgb += skyFill()*(0.16+sky*(0.46+0.16*streak))*passing;
    }
    if (finish == 1u) {
        float fresnel = pow(1.0 - min(1.0,abs(dot(n,v))), 3.0);
        vec3 reflection = exterior ? skyGradient(reflect(-v,n),haze.rgb) : haze.rgb;
        rgb = mix(rgb,reflection,0.27+0.5*fresnel);
        alpha = clamp(alpha*0.65 + 0.21*fresnel, 0.0, 1.0);
    } else alpha = 1.0;
    // Roll off the highest highlights before conversion to the SDR target.
    // This preserves the painted skin and fabric detail in direct sunlight.
    vec3 high = max(vec3(0.0), rgb - 0.75);
    rgb = min(rgb,vec3(0.75)) + 0.25 * (1.0 - exp(-4.0*high));
    pixel = vec4(applyHaze(rgb, toEye, haze, fogStart, field.z), alpha);
}
