#version 450
#extension GL_GOOGLE_include_directive : require
#include "browse.glsl"
// Shared deformation with the color pass, including all skinning and joint
// controls. A tree casts the shape of its leaves, not their entire card.
layout(location = 0) in vec3 toEye;
layout(location = 13) in vec4 field;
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
    if (kind == 3u) {
        bool green = dye.g > max(dye.r,dye.b)+0.01;
        browseTree(dye.rgb, mask, look.xyz);
        // The light pass shares the camera position. Only evaluate the
        // cutouts where leaf gaps can still be seen from that position.
        float d2 = dot(toEye,toEye);
        if (green && field.w > 0.5 && d2 < 870.0) {
            vec2 p;
            float clump, spray;
            float density = crownDensity(mask, p, clump, spray);
            // Filter the shadow at spray scale. Compensate for the space
            // between individual strokes while they fade out of view.
            float near = 1.0-smoothstep(144.0,1156.0,d2);
            float closeUp = 1.0-smoothstep(186.0,870.0,d2);
            float cutoff = 0.455 + closeUp*(0.025 + 0.17*(1.0-near));
            if (density < cutoff*near) discard;
        }
    }
}
