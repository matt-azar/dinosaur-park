// One comparison depth map in the direction of the viewer's daylight.
// Clamp at the image edge, then fade to open sky outside the covered area.
layout(set = 2, binding = SHADOW_TEXTURE) uniform sampler2DShadow shadowMap;
layout(set = 3, binding = SHADOW_UNIFORM, std140) uniform Sun {
    mat4 projection;
    vec4 eye_bias;
} sunView;
float daylight(vec3 toEye, float facing) {
    if (sunView.eye_bias.w == 0.0) return 1.0;
    vec3 p = (sunView.projection * vec4(sunView.eye_bias.xyz - toEye, 1.0)).xyz;
    float edge = max(abs(p.x), abs(p.y));
    if (edge >= 1.0 || p.z <= 0.0 || p.z >= 1.0) return 1.0;
    vec2 q = vec2(0.5) + vec2(0.5,-0.5) * p.xy;
    // Every tap already compares four texels in hardware. The finer maps
    // use a tent filter so the penumbra stays soft as coverage increases.
    float side = float(textureSize(shadowMap, 0).x);
    float bias = sunView.eye_bias.w * (0.62 + 2.2 * (1.0 - facing));
    float depth = p.z - bias;
    float lit = 0.0;
    if (side <= 2048.0) {
        vec2 r = vec2(0.69 / side);
        lit = 0.25 * (
            texture(shadowMap, vec3(q + vec2(-r.x,-r.y), depth)) +
            texture(shadowMap, vec3(q + vec2(-r.x, r.y), depth)) +
            texture(shadowMap, vec3(q + vec2( r.x,-r.y), depth)) +
            texture(shadowMap, vec3(q + vec2( r.x, r.y), depth)));
    } else if (side <= 3072.0) {
        const float w[3] = float[](0.25, 0.5, 0.25);
        for (int y = 0; y < 3; ++y)
            for (int x = 0; x < 3; ++x) {
                vec2 uv = q + (vec2(x,y) - 1.0) * (1.13 / side);
                lit += w[x] * w[y] * texture(shadowMap, vec3(uv, depth));
            }
    } else {
        const float w[4] = float[](0.125, 0.375, 0.375, 0.125);
        for (int y = 0; y < 4; ++y)
            for (int x = 0; x < 4; ++x) {
                vec2 uv = q + (vec2(x,y) - 1.5) * (1.15 / side);
                lit += w[x] * w[y] * texture(shadowMap, vec3(uv, depth));
            }
    }
    return mix(lit, 1.0, smoothstep(0.86, 1.0, edge));
}
