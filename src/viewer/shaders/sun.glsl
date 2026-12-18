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
    } else {
        // A separable 1:2:3:2:1 tent centered continuously on the
        // receiver. Pair adjacent texels into hardware bilinear taps.
        // A fractional shift f gives weights 1-f,2-f,3-f,2+f,1+f,f.
        vec2 cell = q*side - 0.5;
        vec2 f = fract(cell);
        vec2 texel = floor(cell) + 0.5;
        vec2 w[3] = vec2[](3.0-2.0*f, vec2(5.0), 1.0+2.0*f);
        vec2 uv[3] = vec2[](
            (texel - 2.0 + (2.0-f)/w[0])/side,
            (texel + (2.0+f)/w[1])/side,
            (texel + 2.0 + f/w[2])/side);
        // Keep every bilinear tap in row order. Constant indices let
        // the compiler issue independent reads without two dynamic loops
        // and per-fragment indexing into the weight and UV arrays.
#define TAP(X, Y) lit += w[X].x*w[Y].y*texture(shadowMap, vec3(uv[X].x,uv[Y].y,depth))
        TAP(0, 0); TAP(1, 0); TAP(2, 0);
        TAP(0, 1); TAP(1, 1); TAP(2, 1);
        TAP(0, 2); TAP(1, 2); TAP(2, 2);
#undef TAP
        lit *= 1.0/81.0;
    }
    return mix(lit, 1.0, smoothstep(0.86, 1.0, edge));
}
