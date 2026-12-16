// One comparison depth map in the direction of the viewer's daylight.
// Clamp at the image edge, then fade to open sky outside the covered area.
layout(set = 2, binding = SHADOW_TEXTURE) uniform sampler2DShadow shadowMap;
layout(set = 3, binding = SHADOW_UNIFORM, std140) uniform Sun {
    mat4 projection;
    vec4 eye_bias;
} sunView;
float daylight(vec3 toEye, float facing) {
    vec3 p = (sunView.projection * vec4(sunView.eye_bias.xyz - toEye, 1.0)).xyz;
    float edge = max(abs(p.x), abs(p.y));
    if (edge >= 1.0 || p.z <= 0.0 || p.z >= 1.0) return 1.0;
    vec2 q = vec2(0.5) + vec2(0.5,-0.5) * p.xy;
    // Compare four bilinear taps around the receiver to soften nearby
    // silhouettes. Increase the bias on glancing surfaces.
    float depth = p.z - sunView.eye_bias.w * (0.62 + 2.2 * (1.0 - facing));
    vec2 r = 0.69 / vec2(textureSize(shadowMap, 0));
    float lit = 0.25 * (
        texture(shadowMap, vec3(q + vec2(-r.x,-r.y), depth)) +
        texture(shadowMap, vec3(q + vec2(-r.x, r.y), depth)) +
        texture(shadowMap, vec3(q + vec2( r.x,-r.y), depth)) +
        texture(shadowMap, vec3(q + vec2( r.x, r.y), depth)));
    return mix(lit, 1.0, smoothstep(0.86, 1.0, edge));
}
