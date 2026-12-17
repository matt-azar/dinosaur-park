// Ground pigments in SDR space. The shared terrain pass shades the result
// under trees and buildings before applying haze and the display grade.
// A stroke narrower than a screen pixel loses coverage as well as contrast.
float groundStroke(float d, float radius, float aa) {
    return (1.0 - smoothstep(max(0.0, radius-aa), radius+aa, d)) * min(1.0, radius/aa);
}

// Three curved, tapered leaves share a root. Scatter their centers and
// vary the lean, height and spread of each fan. The outer ends stay inside
// their own patch, so no neighboring patch lookups are necessary.
float leafFan(vec2 q, float aa) {
    vec2 tile = floor(q);
    float seed = hashPoint(tile);
    vec3 r = fract(seed * vec3(17.13, 47.41, 9.19));
    // Tilt each patch independently so a low camera sees scattered
    // brushwork. Keep each fan inside its own cell, even after rotation.
    vec2 local = fract(q) - 0.5 - (r.xy - 0.5) * 0.11;
    vec2 axis = normalize(vec2(r.z-0.5, fract(seed*81.3)-0.498));
    local = mat2(axis, vec2(-axis.y,axis.x)) * local;
    local.y += 0.16;
    float t = local.y * (1.91 + 0.8*r.z);
    float x = local.x - (r.x - 0.5)*0.21*t*t;
    vec3 u = t * vec3(1.36 + 0.24*r.z, 1.0, 1.18 + 0.31*r.y);
    vec3 center = vec3(-0.21, 0.025, 0.19) * u * (1.13 - 0.28*u);
    vec3 width = vec3(0.036,0.049,0.034) * (1.0 - u*u);
    vec3 d = min(width - abs(x-center), u*0.38);
    float edge = max(d.x, max(d.y, d.z));
    float mask = smoothstep(-aa, aa, edge);
    return mask * (smoothstep(0.02, 0.63, t) - 0.38) * smoothstep(0.12, 0.65, seed);
}

// Native wayCode: bits 1,2,4,8 join west, east, north, south. This
// also joins two halves of a road across a chunk boundary.
float openEdge(vec2 f, int joined) {
    vec4 d = vec4(f.x, 1.0-f.x, f.y, 1.0-f.y);
    d = mix(d, vec4(1.0), notEqual(ivec4(joined) & ivec4(1,2,4,8), ivec4(0)));
    return min(min(d.x,d.y), min(d.z,d.w));
}

vec3 pavedGround(vec3 base, vec2 p, int kind, vec3 cover, float pixel, float wash) {
    float cell = max(1.0, cover.y);
    vec2 q = p/cell;
    vec2 f = fract(q);
    int code = int(cover.x + 0.5);
    int joined = code & 15;
    int other = (code >> 4) & 15;
    float edge = openEdge(f, kind == 6 ? joined | other : joined);
    float aa = pixel/cell;
    float rim = groundStroke(edge, 0.085, aa);
    float closeUp = 1.0 - smoothstep(0.065, 0.26, pixel);
    if (kind == 1) {
        // Tex._paving lays six staggered courses every four meters,
        // each 0.5 or 1 m deep. Offsets are _hash(row,7) % 64.
        const float offset[6] = float[](35.0,44.0,25.0,33.0,26.0,12.0);
        float z = mod(p.y, 2.0);
        int course = int(step(0.5,z)) + int(step(1.5,z));
        int row = course + 3 * int(mod(floor(p.y / 2.0), 2.0));
        float depth = course == 1 ? 1.0 : 0.5;
        float along = z - (course == 0 ? 0.0 : (course == 1 ? 0.5 : 1.5));
        float x = p.x + offset[row] / 64.0;
        float tint = hashPoint(vec2(mod(floor(x),4.0),float(row))) - 0.5;
        // A joint is one pixel of the old 256 px tile. Break its edges
        // with the same brush wash as the stone and fade it in a wide view.
        float joint = min(0.5 - abs(fract(x)-0.5), min(along, depth-along));
        float seam = groundStroke(joint, 0.5 / 64.0, pixel);
        float flags = closeUp * (0.041*tint - 0.11*seam*clamp(0.84-wash,0.35,1.0));
        base *= vec3(0.955,0.944,1.048) * (1.0 + flags + 0.045*wash);
        return base * mix(vec3(1.0),vec3(0.71,0.73,0.77),rim);
    }

    // Across the route, measured from the lane marking or track crown.
    // Straight spans with no divider still have a travel direction.
    bool single = (joined & 3) == 0 || (joined & 12) == 0;
    bool marked = other != 0 && other != 15;
    bool north = marked ? other <= 3 : (joined & 3) == 0;
    float across = north ? f.x : f.y;
    float along = north ? f.y : f.x;
    float center = abs(across - 0.5);
    if (marked && other != 3 && other != 12)
        center = (other & 5) != 0 ? across : 1.0-across;

    if (kind == 2) {
        float groove = 0.0, grass = 0.0;
        if (marked || single) {
            float grooveD = abs(center + 0.016*wash - (marked ? 0.44 : 0.32));
            groove = groundStroke(grooveD,0.070,aa+0.038);
            grass = groundStroke(center,0.13+0.035*wash,aa+0.055);
        }
        float fringe = groundStroke(edge,0.075+0.026*wash,aa+0.04);
        base *= 1.0 + 0.09*wash - 0.26*groove;
        return base * mix(vec3(1.0),vec3(0.65,0.96,0.63),max(fringe,grass));
    }

    // A continuous concrete curb, a narrow gutter and warm cream paint.
    // Keep paint responsive to light by scaling the underlying gravel.
    float gutter = groundStroke(abs(edge-0.12),0.038,aa+0.015);
    base *= vec3(1.02,1.0,0.98)*(0.93 + 0.048*wash - 0.14*gutter);
    vec3 curb = base * vec3(1.46,1.40,1.32);
    float paintLine;
    if (kind == 6) {
        bool vertical = ((code >> 8) & 15) == 5;
        float stripe = abs(fract((vertical ? f.x : f.y)*3.0)-0.5);
        float run = vertical ? f.y : f.x;
        float ends = 1.0;
        if ((joined & (vertical ? 4 : 1)) != 0) ends *= smoothstep(0.08-aa,0.12+aa,run);
        if ((joined & (vertical ? 8 : 2)) != 0) ends *= smoothstep(0.08-aa,0.12+aa,1.0-run);
        paintLine = ends*groundStroke(stripe,0.25,aa*3.0);
    } else {
        float dash = 0.0;
        if (marked || (single && other == 0)) {
            dash = groundStroke(center,0.036,aa)*groundStroke(abs(along-0.5),0.28,aa);
            float tire = groundStroke(abs(abs(across-0.5)-0.24),0.067,aa+0.047);
            base *= 1.0 - 0.10*tire;
        }
        paintLine = max(dash,groundStroke(abs(edge-0.19),0.023,aa));
    }
    vec3 road = base * mix(vec3(1.0),vec3(1.82,1.77,1.65),paintLine);
    return mix(road,curb,rim);
}

// Eight planks per 2 m tile. Cut across the span, with the wood
// grain along each plank. Mute fine streaks at oblique distances.
vec3 deckPlanks(vec3 base, vec2 p) {
    float pixel = max(0.001, 0.5 * fwidth(p.y));
    float plank = floor(p.y*4.0);
    float seed = hashPoint(vec2(mod(plank,8.0), 3.0));
    float edge = 0.25 * (0.5 - abs(fract(p.y*4.0) - 0.5));
    float seam = groundStroke(edge, 0.009, pixel);
    float bevel = groundStroke(edge, 0.024, pixel);
    float grain = cloudNoise(vec2(p.x*1.6, p.y*73.0+seed));
    float tone = (grain-0.5) * 0.22 * (1.0-smoothstep(0.004,0.02,pixel));
    tone += 0.13*(seed-0.5) - 0.36*seam - 0.13*bevel;
    return base * (1.0 + tone*(1.0-smoothstep(0.04,0.15,pixel))) * (1.0-0.15*climate.y);
}

vec3 paintedGround(vec3 base, vec2 p, float material, vec3 cover, float distanceM, float quality) {
    int kind = int(material+0.5);
    // Meters across a half pixel. Use the longer axis at grazing angles
    // so fine details vanish before the surface breaks into dots.
    float pixel = max(0.001, 0.5*max(length(dFdx(p)),length(dFdy(p))));
    // Broad patches of meadow break up the bare field. Change the
    // direction of the smaller dabs between patches to avoid diagonal rows.
    vec2 field = mat2(0.8,0.6,-0.6,0.8)*p;
    vec2 drift = vec2(cloudNoise(p*0.17),cloudNoise(p.yx*0.11+9.0))-0.5;
    float meadow = cloudNoise(field*vec2(0.139,0.177)+drift*0.49);
    float broad = smoothstep(0.24,0.76,meadow)-0.5;
    float nearPaint = 1.0-smoothstep(0.05,0.24,pixel);
    float stroke = 0.0;
    float grain = 0.0;
    if (nearPaint > 0.0) {
        vec2 brush = p+drift*1.43;
        float light = cloudNoise(brush*vec2(1.63,2.25));
        float dark = cloudNoise(mat2(2.9,-1.8,1.2,3.1)*brush);
        stroke = (smoothstep(0.22,0.78,0.54*light+0.46*dark)-0.5)*nearPaint;
        if (quality >= 1.0)
            grain = (cloudNoise(brush*vec2(8.1,10.5))-0.5)*(1.0-smoothstep(0.021,0.086,pixel));
    }
    float wash = 0.53*broad + 0.53*stroke + 0.19*grain;
    if (kind == 1 || kind == 2 || kind == 5 || kind == 6)
        return pavedGround(base,p,kind,cover,pixel,wash) * (1.0-0.15*climate.y);
    if (kind == 4) return base * (1.0+0.12*wash);

    // Irregular edges between grass, sand and rock. Only perturb the
    // blends at their margins, leaving the full beach and cliff colors.
    vec3 w = clamp(cover,0.0,1.0);
    float stone = smoothstep(0.2,0.8,w.z+0.19*wash);
    float sand = smoothstep(0.15,0.85,w.y+0.24*wash);
    base *= 1.0 + (sand-w.y)*(1.0-w.z)*vec3(0.36,0.19,0.32);
    base *= 1.0 + (stone-w.z)*vec3(0.14,0.04,0.24);
    vec3 fieldTint = vec3(0.15,0.104,0.035)*broad + vec3(0.10,0.091,0.062)*stroke + 0.09*grain;
    fieldTint *= 1.0-0.38*w.x;
    float detail = (1.0-smoothstep(0.017,0.075,pixel)) *
                   (1.0-smoothstep(34.0,82.0,distanceM));
    if (quality >= 1.0 && detail > 0.0 && max(stone,sand) < 1.0) {
        vec2 clump = (p + drift)*vec2(2.08,2.28) + vec2(meadow, broad)*1.7;
        float blades = leafFan(clump,pixel*2.0+0.011);
        if (quality >= 2.0)
            blades += 0.64*leafFan(mat2(1.41,-0.76,0.76,1.41)*clump+4.37,pixel*3.2+0.012);
        fieldTint += vec3(0.29,0.23,0.064) * blades * detail * (1.0-0.55*w.x);
    }
    vec3 tint = mix(fieldTint,vec3(0.072,0.062,0.049)*wash,sand);
    if (stone > 0.0) {
        // Broad, broken beds alternate warm limestone and violet faces.
        float band = dot(p,vec2(0.32,-0.73)) + 1.35*meadow + 0.093*stroke;
        float seam = groundStroke(abs(fract(band)-0.5),0.043,pixel+0.022);
        vec3 mineral = vec3(0.16,0.12,0.055)*wash;
        mineral -= vec3(0.19,0.15,0.065)*seam*nearPaint*smoothstep(0.18,0.62,meadow);
        tint = mix(tint,mineral,stone);
    }
    // Mottled dry pasture, preserving the coast, stone and wet-season greens.
    float grass = 1.0 - max(stone, sand);
    float luminance = dot(base, vec3(0.3,0.5,0.2));
    vec3 straw = luminance * vec3(1.45,1.12,0.58);
    base *= mix(vec3(1.0),vec3(0.91,0.95,0.94),grass);
    base = mix(base, straw, climate.z * grass * (0.55+0.4*broad));
    // GrazeMarks. Thin grass first, then break through to trampled
    // soil. Keep the same lighting, strokes, coastline and exposed rock.
    if (worn > 0.02 && grass > 0.0) {
        float ragged = meadow * 0.6 + 0.4 * cloudNoise(field * 0.43);
        float bare = smoothstep(0.42, 0.78, worn + (ragged - 0.5) * 0.8);
        vec3 dirt = luminance * vec3(1.22, 0.92, 0.64) * (0.91 + wash * 0.13);
        vec3 thin = mix(base, mix(straw, dirt, 0.12), smoothstep(0.05, 0.55, worn) * 0.7);
        base = mix(base, mix(thin, dirt, bare), grass);
        tint *= 1.0 - grass * bare * 0.68;
    }
    return base * (1.0+tint);
}
