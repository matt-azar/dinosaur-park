// Camera and sun both use the same clumps. Keep them at the branches
// as the view moves and as the distant tree mesh takes over.
float leafHash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float leafNoise(vec2 p) {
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
        if (state.x > 0.01 && leafNoise(point.xz * 2.85 + point.y * vec2(2.2, -1.3)) < state.x * 1.35 - up * 0.65) discard;
        c *= mix(vec3(1.0), vec3(1.05,0.92,0.70), state.x * 0.6);
        c *= mix(vec3(1.0), vec3(1.12,0.98,0.55), state.y * 0.75);
    }
}

// A tapered mark, dark on one side of its fold, gold on the other.
// Jitter and turn each stroke within its cell. Offset the next row
// before applying the tilt to avoid straight borders across a bough.
vec2 leaflet(vec2 p) {
    p.x += floor(p.y)*0.47;
    vec2 cell = floor(p);
    float t = leafHash(cell);
    vec2 v = fract(p) - 0.5;
    v.y += (t-0.5)*0.36;
    v.y += (t-0.5)*v.x*0.91 - 0.09*(1.0-4.0*v.x*v.x);
    float rim = 1.0 - abs(v.x)*1.97 - abs(v.y)*2.85;
    float fold = 0.33*smoothstep(-0.06,0.07,v.y)+0.45*t+0.22*(v.x+0.5);
    return vec2(smoothstep(0.0,0.18,rim),fold);
}

// The sun and camera share the two scales of foliage. Only the color
// pass needs the curl, folded leaf geometry and individual strokes.
float crownDensity(vec3 branch, out vec2 p, out float clump, out float spray) {
    // Two scales of broken, directional brushwork. Keep it in the
    // resting crown frame so the small marks travel with their bough.
    p = vec2(branch.x + branch.z * 0.71, branch.y - branch.z * 0.46);
    clump = leafNoise(p*vec2(1.8,3.5));
    p += vec2(clump * 0.22, clump * 0.12);
    spray = leafNoise(vec2(p.x+0.48*p.y,p.y-0.32*p.x)*vec2(4.7,10.5));
    // Open the darkest interstices between sprays. Evaluate in
    // rest space, so the gaps stay attached when the crown moves.
    return 0.46*clump+0.54*spray;
}

// The atlas describes large masses. Keep the small accents on resting
// branches, in the same frame as the browsing mask and independent of
// distance meshes. Smooth them away before reaching the overhead view.
vec3 crownPaint(vec3 branch, float d2) {
    if (d2 >= 1156.0) return vec3(1);
    float near = 1.0-smoothstep(144.0,1156.0,d2);
    vec2 p;
    float clump, spray;
    float density = crownDensity(branch, p, clump, spray);
    float closeUp = 1.0-smoothstep(186.0,870.0,d2);
    float shade = smoothstep(0.35,0.68,density);
    vec3 leaves = mix(vec3(0.71,0.83,1.01),vec3(1.20,1.13,0.88),shade);
    if (closeUp > 0.0) {
        // The layers run in different directions through the volume.
        // A third axis prevents stretching into ribbons on edge.
        vec2 q = vec2(branch.z - branch.x*0.86,branch.y+branch.x*0.27);
        float curl = leafNoise(q*vec2(3.4,2.3));
        p += vec2(0.07*spray,0.10*curl-0.09*clump);
        q += vec2(0.23*curl-0.12*clump,0.18*clump+0.06*spray);
        vec2 a = leaflet(vec2(p.x+0.45*p.y,p.y-0.43*p.x)*vec2(6.9,10.2));
        vec2 b = leaflet(vec2(q.x-0.57*q.y,q.y+0.54*q.x)*vec2(7.0,10.8));
        float coverage = max(a.x,b.x);
        float light = mix(a.y,b.y,b.x);
        // Leave a few sunlit leaflets silhouetted across open gaps.
        density += (coverage-0.55)*0.31*closeUp;
        if (density < 0.455*near) discard;
        vec3 stroke = mix(vec3(0.56,0.72,0.83),vec3(1.64,1.44,1.06),light);
        leaves *= mix(vec3(1),mix(vec3(0.70,0.78,0.94),stroke,coverage),closeUp);
    }
    return mix(vec3(1),leaves,near);
}
