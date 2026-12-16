#version 450
// Same vertex stage as the color pass, including all skinning and joint
// controls. A tree casts the shape of its leaves, not their entire card.
layout(location = 2) in vec2 uv;
layout(set = 2, binding = 0) uniform sampler2D albedoTex;
layout(set = 3, binding = 0, std140) uniform ShadowMaterial {
    vec4 base;
    float cutoff;
} material;
void main() {
    if (material.cutoff > 0.0 && texture(albedoTex, uv).a * material.base.a < material.cutoff)
        discard;
}
