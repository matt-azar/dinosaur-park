#version 450
#extension GL_GOOGLE_include_directive : require
#include "people.frag.glsl"
#include "browse.glsl"
#define SHADOW_TEXTURE 3
#define SHADOW_UNIFORM 1
#include "sun.glsl"
#define LAMP_SLOT 2
#include "lamps.glsl"
layout(location = 9) flat in vec4 solar;
layout(location = 10) flat in float warmth;
layout(location = 11) flat in vec4 climate;
#include "sky.glsl"

layout(location = 13) in vec4 field;
layout(location = 0) in vec3 toEye;
layout(location = 1) in vec3 worldNormal;
layout(location = 2) in vec2 uv;
layout(location = 3) in vec4 paint;
layout(location = 4) in vec3 mask;
layout(location = 5) flat in vec4 look;
layout(location = 6) flat in vec4 haze;
layout(location = 7) flat in float fogStart;
layout(location = 8) flat in uint kind;
layout(location = 0) out vec4 pixel;

layout(set = 2, binding = 0) uniform sampler2D albedoTex;
layout(set = 2, binding = 1) uniform sampler2D detailTex;
layout(set = 2, binding = 2) uniform sampler2D ormTex;
layout(set = 3, binding = 0, std140) uniform Material {
    vec4 base;
    float cutoff;
    float normalAmount;
    float ormAmount;
    float glazing;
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
    if (kind == 5u) {
        // Soft shadow under a pedestrian. It shares the transparent
        // pass with glass, but has no reflections or hard outer edge.
        float visibility = fogStart < haze.w ? 1.0 - smoothstep(fogStart, haze.w, length(toEye)) : 1.0;
        pixel = vec4(0.042, 0.055, 0.074, paint.a * visibility);
        return;
    }
    vec4 dye = texture(albedoTex, uv);
    vec4 detail = texture(detailTex, uv);
    vec3 orm = mix(vec3(1.0, 0.84, 0.0), texture(ormTex, uv).rgb, material.ormAmount);
    float alpha = dye.a * paint.a * material.base.a;
    if (alpha < material.cutoff) discard;
    if (kind == 3u) {
        // In first person only the nearest leaves yield to the camera.
        // Keep bark solid and leave the tree intact in the sun pass.
        float fade = look.w;
        if (dye.g > max(dye.r, dye.b) + 0.01) {
            float keep = smoothstep(2.25 * 2.25, 3.25 * 3.25, dot(toEye, toEye));
            fade = max(fade, 1.0 - keep);
        }
        float threshold = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        if (threshold < fade) discard;
    }
    vec3 base = dye.rgb;
    if (kind == 3u) browseTree(base, mask, look.xyz);
    if (kind == 2u) base = paintPerson(base, mask, detail.rga, look);
    base *= paint.rgb * material.base.rgb;
    vec3 n = normalize(worldNormal);
    vec3 v = normalize(toEye);
    if (kind == 3u && dot(v,n) < 0.0) n = -n;
    if (material.normalAmount > 0.0) {
        n = relief(n, mix(vec3(0,0,1), detail.rgb * 2.0 - 1.0, material.normalAmount));
    }
    vec3 sun = solar.xyz;
    float facing = max(dot(n, sun), 0.0);
    float exposure = daylight(toEye, max(0.0, dot(normalize(worldNormal),sun)));
    float lit = solar.w * exposure;
    float occlusion = mix(0.35, 1.0, orm.r);
    bool exterior = eyeHeight > -60.0 && fogStart < haze.w;
    vec3 bounce = mix(vec3(0.35,0.32,0.40), vec3(0.52,0.65,0.82), 0.5 + 0.5*n.y);
    vec3 key = vec3(0.91,0.75,0.48) * facing * lit;
    float passing = 1.0;
    if (exterior) {
        bounce = hemisphere(n);
        key = sunlight()*facing*exposure;
        passing = cloudShade(field.xy,field.z,field.w);
        if (kind == 3u) {
            // Backlit crowns catch warm light between leaf cards.
            key += vec3(0.42,0.45,0.16)*max(-dot(n,sun),0.0)*lit;
            bounce += skyFill()*0.15;
        }
    }
    float roughness = max(0.2, orm.g);
    float spec = pow(max(dot(n,normalize(v+sun)),0.0), mix(160.0, 8.0, roughness * roughness));
    vec3 light = (bounce*occlusion + key)*passing + localLight(toEye,n)*occlusion;
    vec3 rgb = base * sqrt(light) + vec3(1.0,0.94,0.77) * lit * spec * (0.015 + 0.18*(1.0-roughness) + orm.b * 0.12);
    if (exterior) {
        rgb = shadeColor(rgb,exposure);
        float rim = pow(1.0-clamp(dot(n,v),0.0,1.0),3.0);
        rgb += skyFill()*rim*(0.5+0.5*n.y)*roughness*(kind == 3u ? 0.14 : 0.20);
    }
    if (material.glazing > 0.0) {
        float fresnel = pow(1.0 - abs(dot(n,v)), 4.0);
        rgb = mix(rgb,haze.rgb,0.27 + 0.50*fresnel);
        alpha = clamp(alpha + 0.44*fresnel, 0.0, 1.0);
    } else alpha = 1.0;
    // Roll off the highest highlights before conversion to the SDR target.
    // This preserves the painted skin and fabric detail in direct sunlight.
    vec3 high = max(vec3(0.0), rgb - 0.75);
    rgb = min(rgb,vec3(0.75)) + 0.25 * (1.0 - exp(-4.0*high));
    pixel = vec4(applyHaze(rgb, toEye, haze, fogStart, field.z), alpha);
}
