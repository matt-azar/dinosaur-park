#version 450

layout(location = 0) in vec3 paint;
layout(location = 1) in vec3 to_eye;
layout(location = 2) flat in vec4 haze;
layout(location = 3) flat in float start;
layout(location = 0) out vec4 pixel;

void main() {
    // Do this per fragment so even large faces recede smoothly.
    float fog = haze.w > start ? smoothstep(start, haze.w, length(to_eye)) : 0.0;
    pixel = vec4(mix(paint, haze.rgb, fog), 1.0);
}
