#version 450
#extension GL_GOOGLE_include_directive : require
#include "browse.glsl"
// Same vertex stage as the color pass, including all skinning and joint
// controls. A tree casts the shape of its leaves, not their entire card.
layout(location = 2) in vec2 uv;
layout(location = 4) in vec3 mask;
layout(location = 5) flat in vec4 look;
layout(location = 8) flat in uint kind;
layout(set = 2, binding = 0) uniform sampler2D albedoTex;
layout(set = 3, binding = 0, std140) uniform ShadowMaterial {
    vec4 base;
    float cutoff;
} material;
void main() {
    if (material.cutoff <= 0.0 && kind != 3u) return;
    vec4 dye = texture(albedoTex, uv);
    if (dye.a * material.base.a < material.cutoff) discard;
    if (kind == 3u) browseTree(dye.rgb, mask, look.xyz);
}
