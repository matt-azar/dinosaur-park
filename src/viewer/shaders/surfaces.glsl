// UV0 follows each plank, brace or strip of trim. UV1 still carries
// MeshBuilder's layer number, including the painted sign atlas tags.
vec3 joinery(vec3 wood, vec2 p, vec2 footprint, bool panel) {
    vec2 edge = min(p,1.0-p);
    vec2 aa = max(footprint*0.7, vec2(0.003));
    float fade = 1.0-smoothstep(0.09,0.42,footprint.y);
    if (fade <= 0.0) return wood;
    if (panel) {
        // A turned edge, dark end sockets and a pale worn arris.
        float socket = 1.0-smoothstep(0.06-aa.x,0.09+aa.x,edge.x);
        float bevel = 1.0-smoothstep(0.02,0.05+aa.y,abs(edge.y-0.07));
        float seam = 1.0-smoothstep(0.024,0.05+aa.y,edge.y);
        wood *= 1.0 + (0.16*bevel - 0.20*seam - 0.17*socket)*fade;
    }
    vec2 grain = p * (panel ? vec2(2.6,11.0) : vec2(1.2,26.0));
    float strokes = cloudNoise(grain + 0.57*cloudNoise(grain*0.39));
    return wood * (1.0+vec3(0.25,0.21,0.15)*(strokes-0.5)*fade);
}

vec3 surfacePaint(vec3 pigment, vec3 dye, int layer, vec2 p, vec2 footprint, bool indoors, float quality) {
    if (layer == 14 || layer == 15) {
        // The midpoint of a sign mask is the board color.
        return mix(pigment*min(1.0,2.0*dye.r),vec3(0.86,0.85,0.80),max(0.0,2.0*dye.r-1.0));
    }
    vec3 c = pigment*dye;
    if (indoors && layer == 9) {
        vec2 tile = p*4.0;
        vec2 edge = 0.5-abs(fract(tile)-0.5);
        vec2 grout = 1.0-smoothstep(vec2(0.004),vec2(0.014)+4.0*footprint,edge);
        float fade = 1.0-smoothstep(0.02,0.10,max(footprint.x,footprint.y));
        c *= 1.01 - 0.15*max(grout.x,grout.y)*fade;
    }
    if (quality < 0.5) return c;
    if (layer == 17 || layer == 1) return joinery(c,p,footprint,layer == 17);
    if (layer == 8 || layer == 5 || layer == 10) {
        float wash = cloudNoise(p*vec2(3.7,5.2)) - 0.5;
        c *= 1.0 + 0.086*wash*(1.0-smoothstep(0.04,0.15,max(footprint.x,footprint.y)));
    }
    if (layer == 11 && indoors) {
        vec2 cane = p * vec2(32.0,80.0);
        vec2 arch = 1.0-abs(fract(cane)*2.0-1.0);
        float raised = mod(floor(cane.x)+floor(cane.y),2.0);
        float weave = mix(arch.y,arch.x,raised*smoothstep(0.25,0.6,arch.x));
        c *= 1.0+0.27*(weave-0.5)*(1.0-smoothstep(0.2,0.85,max(footprint.x*32.0,footprint.y*80.0)));
    }
    return c;
}

// The atlas describes large masses. Keep the small accents on resting
// branches, in the same frame as the browsing mask and independent of
// distance meshes. Smooth them away before reaching the overhead view.
vec3 treePaint(vec3 base, vec3 branch, float d2, bool green) {
    float near = 1.0-smoothstep(144.0,1156.0,d2);
    if (near <= 0.0) return base;
    if (green) {
        // Two scales of broken, directional brushwork. Keep it in the
        // resting crown frame so the small marks travel with their bough.
        vec2 p = vec2(branch.x + branch.z * 0.71, branch.y - branch.z * 0.46);
        float clump = cloudNoise(p*vec2(1.8,3.5));
        p += vec2(clump * 0.22, clump * 0.12);
        float spray = cloudNoise(vec2(p.x+0.48*p.y,p.y-0.32*p.x)*vec2(4.7,10.5));
        float shade = smoothstep(0.33,0.72,0.54*clump+0.46*spray);
        vec3 leaves = mix(vec3(0.67,0.82,0.98),vec3(1.23,1.16,0.89),shade);
        float closeUp = 1.0-smoothstep(100.0,440.0,d2);
        if (closeUp > 0.0) {
            vec2 flank = vec2(p.x-0.52*p.y,p.y+0.35*p.x);
            float fleck = cloudNoise(flank*vec2(8.9,18.5)+spray);
            float lip = smoothstep(0.53,0.73,fleck) * smoothstep(0.27,0.68,spray);
            leaves *= 0.85 + 0.30*fleck;
            leaves += closeUp*lip*vec3(0.39,0.24,0.06);
        }
        return base * mix(vec3(1),leaves,near);
    }
    // Vertical bark furrows break up the low trunks. Spare pale flowers.
    near *= 1.0-smoothstep(0.5,0.78,base.g);
    vec2 grain = 7.5*branch.xz+branch.y*vec2(0.54,0.32);
    float wash = cloudNoise(grain*0.32);
    float ridge = cloudNoise(grain+wash*1.6);
    float furrow = smoothstep(0.27,0.47,ridge);
    float grainTip = cloudNoise(grain*2.8+wash+ridge);
    base *= 1.0 + near * (0.35*(grainTip-0.5) - 0.18*(1.0-furrow));
    return base*(1.0 + near*(vec3(0.11,0.025,-0.06)+0.19*(wash-0.5)+0.27*(furrow-0.7)));
}

// Raised, staggered scales on rough hide. Compute the relief in texture
// space so it follows the skin through articulation. Filter before the
// pattern falls below a few pixels and spare eyes, teeth and polished horns.
void hideScales(inout vec3 color, inout vec3 tangent, vec2 p, vec2 footprint, float roughness) {
    float weight = smoothstep(0.28,0.78,roughness)*(1.0-smoothstep(0.17,0.48,max(footprint.x,footprint.y)));
    if (weight <= 0.0) return;
    p.y *= 1.15;
    p.x += mod(floor(p.y),2.0)*0.5;
    float seed = hashPoint(floor(p));
    vec2 q = fract(p)-0.5 + (vec2(seed,fract(seed*11.3))-0.5)*0.12;
    float d = dot(q,q);
    float dome = 1.0-smoothstep(0.01,0.26,d);
    color *= 1.0+weight*(0.106*(dome-0.42)+0.039*(seed-0.5));
    tangent.xy += 0.34*q*dome*weight;
}
