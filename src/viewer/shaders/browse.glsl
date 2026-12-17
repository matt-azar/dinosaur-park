// Camera and sun both use the same clumps. Keep them at the branches
// as the view moves and as the distant tree mesh takes over.
float leafHash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float leafClump(vec3 pos) {
    vec2 p = pos.xz * 2.85 + pos.y * vec2(2.2, -1.3);
    vec2 i = floor(p), t = fract(p);
    t *= t * (3.0 - 2.0*t);
    return mix(mix(leafHash(i), leafHash(i+vec2(1,0)), t.x),
               mix(leafHash(i+vec2(0,1)), leafHash(i+vec2(1,1)), t.x), t.y);
}

// look.xyz carries missing leaves, lost vigor and reciprocal crown height.
// The original atlas separates bark and foliage by green dominance.
void browseTree(inout vec3 c, vec3 point, vec3 state) {
    if (state.x <= 0.01 && state.y < 0.005) return;
    if (c.g > max(c.r, c.b) + 0.01) {
        float up = clamp(point.y * state.z, 0.0, 1.0);
        if (state.x > 0.01 && leafClump(point) < state.x * 1.35 - up * 0.65) discard;
        c *= mix(vec3(1.0), vec3(1.05,0.92,0.70), state.x * 0.6);
        c *= mix(vec3(1.0), vec3(1.12,0.98,0.55), state.y * 0.75);
    }
}
