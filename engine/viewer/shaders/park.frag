#version 450
#ifdef RECEIVE_SHADOWS
#extension GL_GOOGLE_include_directive : require
#define SHADOW_TEXTURE 0
#define SHADOW_UNIFORM 0
#include "sun.glsl"
#endif

layout(location = 0) in vec3 paint;
layout(location = 1) in vec3 to_eye;
layout(location = 2) flat in vec4 haze;
layout(location = 3) flat in float start;
layout(location = 0) out vec4 pixel;

void main() {
    // Do this per fragment so even large faces recede smoothly.
    float fog = haze.w > start ? smoothstep(start, haze.w, length(to_eye)) : 0.0;
    vec3 surface = paint;
#ifdef RECEIVE_SHADOWS
    float lit = daylight(to_eye, 0.78);
    surface *= mix(vec3(0.57,0.69,0.81), vec3(1.0), lit);
#endif
    pixel = vec4(mix(surface, haze.rgb, fog), 1.0);
}
