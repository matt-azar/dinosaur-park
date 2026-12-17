// Ground pigments in SDR space. Leave the sunlight in the vertex paint
// and let the shared terrain pass shade the result under trees and buildings.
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
    vec2 local = fract(q) - vec2(0.5, 0.22) - (r.xy - 0.5) * vec2(0.24, 0.28);
    float t = local.y * (1.75 + 0.9*r.z);
    float x = local.x - (r.x - 0.5)*0.21*t*t;
    vec3 u = t * vec3(1.36 + 0.24*r.z, 1.0, 1.18 + 0.31*r.y);
    vec3 center = vec3(-0.21, 0.025, 0.19) * u * (1.13 - 0.28*u);
    vec3 width = vec3(0.053,0.069,0.049) * (1.0 - u*u);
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
        // Limestone flags in a running bond. The stagger carries across
        // plazas. Only an edge open to the grass gets a dark border.
        vec2 slab = q*vec2(2.0,3.0);
        slab.x += 0.5*mod(floor(slab.y),2.0);
        vec2 gap = (0.5 - abs(fract(slab)-0.5))*vec2(0.5, 1.0/3.0);
        float joint = min(gap.x,gap.y);
        float tint = hashPoint(floor(slab)) - 0.5;
        float bevel = groundStroke(joint,0.030,aa) - groundStroke(joint,0.014,aa);
        float seam = groundStroke(joint,0.009,aa);
        float flags = closeUp*(0.085*tint + 0.05*bevel - 0.23*seam);
        base *= vec3(0.97,1.0,1.05) * (1.0 + flags + 0.045*wash);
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

vec3 paintedGround(vec3 base, vec2 p, float material, vec3 cover, float distanceM, float quality) {
    int kind = int(material+0.5);
    // Meters across a half pixel. Use the longer axis at grazing angles
    // so fine details vanish before the surface breaks into dots.
    float pixel = max(0.001, 0.5*max(length(dFdx(p)),length(dFdy(p))));
    vec2 field = mat2(0.8,0.6,-0.6,0.8)*p;
    float meadow = cloudNoise(field*vec2(0.14,0.22));
    float broad = smoothstep(0.27,0.71,meadow)-0.5;
    float nearPaint = 1.0-smoothstep(0.08,0.38,pixel);
    float stroke = 0.0;
    if (nearPaint > 0.0) {
        // Break the edge of one broad wash with shorter, angled strokes.
        float pigment = cloudNoise(field*vec2(1.22,3.95)+meadow*2.1);
        stroke = (smoothstep(0.36,0.63,pigment)-0.5)*nearPaint;
    }
    float wash = broad + stroke;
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
    vec3 fieldTint = vec3(0.18,0.12,0.045)*broad + vec3(0.11,0.081,0.043)*stroke;
    fieldTint *= 1.0-0.38*w.x;
    float detail = (1.0-smoothstep(0.010,0.050,pixel)) *
                   (1.0-smoothstep(28.0,66.0,distanceM));
    if (quality >= 1.0 && detail > 0.0 && max(stone,sand) < 1.0) {
        vec2 clump = field * vec2(1.64,1.91) + vec2(meadow, broad)*1.7;
        float blades = leafFan(clump,pixel*2.0+0.011);
        if (quality >= 2.0)
            blades += 0.64*leafFan(mat2(1.41,-0.76,0.76,1.41)*clump+4.37,pixel*3.2+0.012);
        fieldTint += vec3(0.41,0.28,0.055) * blades * detail * (1.0-0.55*w.x);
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
