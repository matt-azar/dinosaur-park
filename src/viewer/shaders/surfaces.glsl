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

vec3 treePaint(vec3 base, vec3 branch, float d2, bool green) {
    if (green) return base * crownPaint(branch,d2);
    float near = 1.0-smoothstep(144.0,1156.0,d2);
    if (near <= 0.0) return base;
    // Vertical bark furrows break up the low trunks. Spare pale flowers.
    near *= 1.0-smoothstep(0.5,0.78,base.g);
    vec2 grain = 12.0*branch.xz+branch.y*vec2(0.54,0.32);
    float wash = cloudNoise(grain*0.32);
    float ridge = cloudNoise(grain+wash*1.6);
    float furrow = smoothstep(0.27,0.47,ridge);
    float grainTip = cloudNoise(grain*2.8+wash+ridge);
    base *= 1.0 + near * (0.56*(grainTip-0.5) - 0.27*(1.0-furrow));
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
