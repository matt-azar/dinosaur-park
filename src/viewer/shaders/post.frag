#version 450

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 pixel;
layout(set = 2, binding = 0) uniform sampler2D scene;
layout(set = 3, binding = 0, std140) uniform Options {
    uint glow;
    uint fxaa;
} options;

float luma(vec3 rgb) {
    return dot(rgb, vec3(0.299, 0.587, 0.114));
}

vec3 sampleAt(vec2 offset) {
    return textureLod(scene, uv + offset, 0.0).rgb;
}

// For adapters without multisampling. Trace the local edge and reject
// longer spans when they would pull in a different surface.
vec3 smoothEdges(vec3 center, vec2 texel) {
    float nw = luma(sampleAt(-texel));
    float ne = luma(sampleAt(vec2(1, -1) * texel));
    float sw = luma(sampleAt(vec2(-1, 1) * texel));
    float se = luma(sampleAt(texel));
    float mid = luma(center);
    float low = min(mid, min(min(nw, ne), min(sw, se)));
    float high = max(mid, max(max(nw, ne), max(sw, se)));
    if (high - low < max(0.04, high * 0.12)) return center;

    vec2 tangent = vec2(sw + se - nw - ne, nw + sw - ne - se);
    float damping = max((nw + ne + sw + se) / 32.0, 0.008);
    tangent /= min(abs(tangent.x), abs(tangent.y)) + damping;
    vec2 span = clamp(tangent, -6.0, 6.0) * texel;
    vec3 inner = (sampleAt(span / 6.0) + sampleAt(-span / 6.0)) * 0.5;
    vec3 outer = (sampleAt(span * 0.5) + sampleAt(-span * 0.5)) * 0.25 + inner * 0.5;
    float y = luma(outer);
    return y < low || y > high ? inner : outer;
}

// SDR highlight roll-in. Keep the color of a warm lamp or a pale cloud.
vec3 highlight(vec3 rgb) {
    float brightness = mix(luma(rgb), max(rgb.r, max(rgb.g, rgb.b)), 0.35);
    return rgb * smoothstep(0.71, 0.97, brightness);
}

vec3 glow(vec3 center, vec2 texel) {
    // Three successively wider rings. Half-texel offsets take advantage of
    // the scene's bilinear sampler to smooth the halo in a single pass.
    const vec2 taps[6] = vec2[6](
        vec2(1.5, 0.5), vec2(-0.5, 1.5),
        vec2(1.5, 3.5), vec2(-3.5, 1.5),
        vec2(6.5, -2.5), vec2(2.5, 6.5)
    );
    vec3 light = highlight(center) * 0.16;
    for (int i = 0; i < 6; i++) {
        vec2 offset = taps[i] * texel;
        float weight = i < 2 ? 0.10 : (i < 4 ? 0.07 : 0.04);
        light += (highlight(sampleAt(offset)) + highlight(sampleAt(-offset))) * weight;
    }
    return light;
}

void main() {
    vec4 source = texture(scene, uv);
    vec2 texel = 1.0 / vec2(textureSize(scene, 0));
    vec3 color = source.rgb;
    if (options.fxaa != 0u) color = smoothEdges(color, texel);
    if (options.glow != 0u) color += (1.0 - color) * glow(source.rgb, texel) * 0.24;
    pixel = vec4(color, source.a);
}
