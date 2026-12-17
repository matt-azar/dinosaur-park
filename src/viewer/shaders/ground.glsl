layout(location = 13) in vec4 land; // height above water, dryness, road neighbors, cell size

// Ground pigments in SDR space. The shared terrain pass shades the result
// under trees and buildings before applying haze and the display grade.
// A stroke narrower than a screen pixel loses coverage as well as contrast.
float groundStroke(float d, float radius, float aa) {
    return (1.0 - smoothstep(max(0.0, radius-aa), radius+aa, d)) * min(1.0, radius/aa);
}

// Three curved, tapered leaves share a root. Scatter their centers and
// vary the lean, height and spread of each fan. The outer ends stay inside
// their own patch, so no neighboring patch lookups are necessary.
float leafFan(vec2 q, vec2 sweep, float aa) {
    vec2 tile = floor(q);
    float seed = hashPoint(tile);
    vec3 r = fract(seed * vec3(17.13, 47.41, 9.19));
    // A few blades follow each sweep of paint. Scatter the centers and
    // break the angle slightly between neighbors, even on a flat field.
    vec2 local = fract(q) - 0.5 - (r.xy - 0.5) * 0.17;
    vec2 axis = normalize(sweep + vec2(r.z-0.5, fract(seed*81.3)-0.5));
    local = mat2(axis, vec2(-axis.y,axis.x)) * local;
    local.y += 0.16;
    float t = local.y * (1.91 + 0.8*r.z);
    float x = local.x - (r.x - 0.5)*0.21*t*t;
    vec3 u = t * vec3(1.36 + 0.24*r.z, 1.0, 1.18 + 0.31*r.y);
    vec3 center = vec3(-0.21, 0.025, 0.19) * u * (1.13 - 0.28*u);
    vec3 width = vec3(0.044,0.055,0.034) * (1.0 - u*u);
    vec3 d = min(width - abs(x-center), u*0.38);
    float edge = max(d.x, max(d.y, d.z));
    float mask = smoothstep(-aa, aa, edge);
    return mask * (smoothstep(0.10, 0.80, t) - 0.38) * smoothstep(0.22, 0.77, seed);
}

// Native wayCode: bits 1,2,4,8 join west, east, north, south. This
// also joins two halves of a road across a chunk boundary.
vec2 openEdges(vec2 f, int joined) {
    vec4 d = vec4(f.x, 1.0-f.x, f.y, 1.0-f.y);
    d = mix(d, vec4(1.0), notEqual(ivec4(joined) & ivec4(1,2,4,8), ivec4(0)));
    return min(d.xz,d.yw);
}

// Curve coordinates are signed distance inside the route, distance
// from the center line, progress through a quarter turn and curb radius.
// Negative center or angle leaves the corresponding straight markings.
vec3 pavedGround(vec3 base, vec2 p, int kind, vec3 cover, float pixel, float wash, vec4 curve) {
    float cell = max(1.0, cover.y);
    vec2 q = p/cell;
    vec2 f = fract(q);
    int code = int(cover.x + 0.5);
    int joined = code & 15;
    int other = (code >> 4) & 15;
    vec2 edges = openEdges(f, kind == 6 ? joined | other : joined);
    float edge = min(curve.x,min(edges.x,edges.y));
    float aa = pixel/cell;
    float rim = groundStroke(edge,kind == 1 ? 0.08 : 0.12,aa);
    float lengthwise = edges.x < edges.y ? p.y : p.x;
    if (curve.z >= 0.0 && curve.x < 0.25)
        lengthwise = curve.z * 1.57079633 * curve.w * cell;
    float blockEnd = groundStroke(0.5-abs(fract(lengthwise*2.0)-0.5),0.021,2.0*pixel);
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
        float tint = hashPoint(vec2(floor(x),floor(p.y/2.0)*3.0+float(course))) - 0.5;
        // A joint is one pixel of the old 256 px tile. Break its edges
        // with the same brush wash as the stone and fade it in a wide view.
        float joint = min(0.5 - abs(fract(x)-0.5), min(along, depth-along));
        float seam = groundStroke(joint, 0.5 / 64.0, pixel);
        float bevel = groundStroke(joint,0.027,pixel);
        float face = 0.052*tint + 0.038*bevel - 0.17*seam*clamp(0.84-wash,0.35,1.0);
        if (pixel < 0.052) {
            // Broken sweeps run along each flag, stopping at the joint.
            float rowY = along*12.0 + 0.72*wash + tint*fract(x)*1.7;
            float mark = cloudNoise(vec2(2.65*fract(x)+tint*71.0,rowY));
            face += 0.039*(smoothstep(0.32,0.68,mark)-0.5)*(1.0-smoothstep(0.012,0.052,pixel));
        }
        float cut = groundStroke(abs(edge-0.08),0.006,aa);
        vec3 flags = vec3(0.906,0.925,0.943)*(1.0+closeUp*face);
        vec3 border = vec3(0.68,0.71,0.73)*(1.0-0.17*blockEnd);
        return base * mix(flags,border,rim) * (1.0 + 0.054*wash - 0.12*cut);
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

    // A one-cell turn follows a quarter-circle about the joined
    // corner. Leave tees, crossings and multi-lane markings alone.
    bool turn = other == 0 && (joined == 5 || joined == 6 || joined == 9 || joined == 10);
    if (curve.y >= 0.0) {
        center = curve.y;
        across = 0.5 + center;
        along = fract(curve.z*4.0);
        marked = true;
    } else if (turn) {
        vec2 delta = vec2((joined & 1) != 0 ? f.x : 1.0-f.x,(joined & 4) != 0 ? f.y : 1.0-f.y);
        center = abs(length(delta)-0.5);
        across = 0.5+center;
        along = 0.5+0.85*(delta.x-delta.y);
    }
    if (kind == 2) {
        float groove = 0.0, grass = 0.0;
        if (marked || single || turn) {
            float grooveD = abs(center + 0.016*wash - (marked ? 0.44 : 0.32));
            groove = groundStroke(grooveD,0.070,aa+0.038);
            grass = groundStroke(center,0.13+0.035*wash,aa+0.055);
        }
        float fringe = groundStroke(edge,0.075+0.026*wash,aa+0.04);
        base *= 0.94 + 0.16*wash - 0.31*groove;
        return base * mix(vec3(1.0),vec3(0.64,0.97,0.61),max(fringe,grass));
    }

    // A continuous concrete curb, a narrow gutter and warm cream paint.
    // Keep paint responsive to light by scaling the underlying gravel.
    float gutter = groundStroke(abs(edge-0.13),0.051,aa+0.015);
    vec3 curb = base * vec3(1.41,1.38,1.27)*(1.0+0.08*wash-0.20*blockEnd-0.10*gutter);
    vec3 cream = base * vec3(1.78,1.72,1.56)*(0.96+0.058*wash);
    base *= vec3(0.55,0.58,0.75)*(1.0 + 0.10*wash - 0.19*gutter);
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
        if (marked || turn || (single && other == 0)) {
            dash = groundStroke(center,0.036,aa)*groundStroke(abs(along-0.5),0.28,aa);
            float tire = groundStroke(abs(abs(across-0.5)-0.24),0.067,aa+0.047);
            base *= 1.0 - 0.10*tire;
        }
        paintLine = max(dash,groundStroke(abs(edge-0.19),0.023,aa));
    }
    vec3 road = mix(base,cream,paintLine);
    return mix(road,curb,rim);
}

// Eight planks per 2 m tile. Cut across the span, with the wood
// grain along each plank. Mute fine streaks at oblique distances.
vec3 deckPlanks(vec3 base, vec2 p) {
    float pixel = max(0.001, 0.5 * fwidth(p.y));
    float plank = floor(p.y*4.0);
    float seed = hashPoint(vec2(plank, 3.0));
    float edge = 0.25 * (0.5 - abs(fract(p.y*4.0) - 0.5));
    float seam = groundStroke(edge, 0.009, pixel);
    float bevel = groundStroke(edge, 0.024, pixel);
    float grain = cloudNoise(vec2(p.x*1.6, p.y*43.0+seed));
    float tone = (smoothstep(0.25,0.75,grain)-0.5) * 0.16 * (1.0-smoothstep(0.006,0.028,pixel));
    tone += 0.13*(seed-0.5) - 0.36*seam - 0.13*bevel;
    return base * (1.0 + tone*(1.0-smoothstep(0.04,0.15,pixel))) * (1.0-0.15*climate.y);
}

vec3 paintedGround(vec3 base, vec2 p, float material, vec3 cover, float distanceM, float quality) {
    int kind = int(material+0.5);
    // Meters across a half pixel. Use the longer axis at grazing angles
    // so fine details vanish before the surface breaks into dots.
    float pixel = max(0.001, 0.5*max(length(dFdx(p)),length(dFdy(p))));
    float rise = max(0.001, 0.5*fwidth(land.x));
    // Broad patches of meadow break up the bare field. Change the
    // direction of the smaller dabs between patches to avoid diagonal rows.
    vec2 field = mat2(0.8,0.6,-0.6,0.8)*p;
    vec2 drift = vec2(cloudNoise(p*0.17),cloudNoise(p.yx*0.11+9.0))-0.5;
    float meadow = cloudNoise(field*vec2(0.139,0.177)+drift*0.49);
    float broad = smoothstep(0.24,0.76,meadow)-0.5;
    float nearPaint = 1.0-smoothstep(0.05,0.24,pixel);
    float stroke = 0.0;
    float bristle = 0.0;
    if (nearPaint > 0.0) {
        vec2 brush = p+drift*1.43;
        float light = cloudNoise(mat2(0.82,1.3,-0.33,3.25)*brush);
        float dark = cloudNoise(mat2(1.83,-2.37,0.86,4.39)*brush);
        stroke = (smoothstep(0.26,0.74,0.54*light+0.46*dark)-0.5)*nearPaint;
        if (quality >= 1.0) {
            float dab = cloudNoise(mat2(3.8,5.5,-1.2,13.7)*brush);
            bristle = (smoothstep(0.28,0.72,dab)-0.5)*(1.0-smoothstep(0.011,0.052,pixel));
        }
    }
    float wash = 0.53*broad + 0.53*stroke + 0.19*bristle;
    float damp = 1.0-0.15*climate.y;

    // Curved routes use the same road paint and turf as straight cells.
    // Keep both on the edge so a distant shoulder is filtered in pixels.
    float verge = land.z;
    float shoulder = 1.0;
    float coverage = 0.0;
    int pavingKind = kind;
    vec3 pigment = base;
    vec3 marks = cover;
    vec4 curve = vec4(1,-1,-1,1);
    if (kind == 1 || kind == 2 || kind == 5 || kind == 6) {
        coverage = 1.0;
    } else if (kind >= 16) {
        int route = kind - 16;
        kind = route & 7;
        int way = (route >> 3) & 255;
        int bend = route >> 11;
        int other = way >> 4;
        bool diagonal = (kind == 0 || kind == 2) && (other == 3 || other == 12);
        bool track = diagonal || bend >= 401;
        bool fillet = !diagonal && bend >= (track ? 601 : 201);
        bool paved = kind == 5 || kind == 2;
        vec2 q = p/land.w;
        if (diagonal) {
            float sep = other == 3 ? q.x-q.y : q.x+q.y;
            curve.y = abs(sep-float(bend-1024))*0.70710678;
            curve.x = 1.05-curve.y;
        } else {
            // ground.bendCode groups every cell of a turn about the
            // same corner, even on opposite sides of a mesh chunk.
            int span = track ? 4 : 6;
            int b = bend - (track ? 401 : 1) - (fillet ? 200 : 0);
            int quadrant = b/(span*span);
            ivec2 offset = ivec2((b/span)%span,b%span);
            vec2 f = fract(q);
            vec2 local = vec2(offset) + mix(f,1.0-f,notEqual(ivec2(quadrant)&ivec2(1,2),ivec2(0)));
            float r = length(local);
            float mid = track ? 2.0 : 3.0;
            curve.x = fillet ? r-1.0 : mid-1.0-abs(r-mid);
            if (!fillet || track) curve.y = abs(r-mid);
            if (!track && r > 0.0) {
                curve.z = atan(local.y,local.x)*0.63661977;
                curve.w = r > mid ? 5.0 : 1.0;
            }
            int towardX = (quadrant & 1) != 0 ? 2 : 1;
            int towardZ = (quadrant & 2) != 0 ? 8 : 4;
            if (fillet && paved && !track)
                way |= offset.x > 0 ? towardX : towardZ;
            if (!paved && !track) {
                verge = 0.0;
                if (offset.x == 5) verge = float(way & 15 & ~towardX);
                if (offset.y == 5) verge = float(way & 15 & ~towardZ);
            }
        }
        if (!track) shoulder = max(0.0,-curve.x);
        float aa = pixel/land.w;
        if (paved || land.x > 0.05)
            coverage = smoothstep(-aa,aa,curve.x);
        // Whole bends, diagonal ribbons and the filled notch retain
        // full meadow tint. Match the gentler tint on straight paving.
        float brightness = fillet && paved ? base.g : mix(1.0,base.g,0.25);
        pigment = (track ? vec3(162,135,102) : vec3(129,124,114)) * (brightness/255.0);
        marks = vec3(float(fillet && paved && !track ? way : 255),land.w,0);
        pavingKind = track ? 2 : 5;
        if (paved) kind = 0;
    }
    vec3 paving = vec3(0.0);
    if (coverage > 0.0) {
        paving = pavedGround(pigment,p,pavingKind,marks,pixel,wash,curve) * damp;
        if (coverage >= 1.0) return paving;
    }
    // Blend pigments here, after interpolation. The old vertex blend
    // smeared a sandy bank all the way to the dry corner of its triangle.
    float brightness = base.g;
    vec3 w = clamp(cover,0.0,1.0);
    float stone = smoothstep(0.23,0.77,w.z+0.23*wash);
    float sand = smoothstep(0.23,0.77,w.y+0.28*wash);
    float wet = 1.0-smoothstep(-rise,0.36+rise,land.x+0.09*wash);
    sand = max(sand,wet);
    float grass = (1.0-stone)*(1.0-sand);
    vec3 leaf = vec3(109,143,69)/255.0;
    vec3 moss = vec3(62,93,58)/255.0;
    vec3 straw = vec3(169,154,91)/255.0;
    vec3 earth = vec3(143,110,78)/255.0;
    // Keep a moist lowland green, with straw gaining ground uphill.
    float dry = mix(smoothstep(0.16,1.0,land.y),1.0,climate.z*(0.55+0.4*broad));
    base = mix(mix(moss,leaf,0.60),straw,dry);
    vec3 tint = vec3(0.24,0.17,0.06)*broad + vec3(0.13,0.11,0.08)*stroke + 0.073*bristle;
    float detail = (1.0-smoothstep(0.017,0.075,pixel)) *
                   (1.0-smoothstep(34.0,82.0,distanceM));
    if (quality >= 1.0 && detail > 0.0 && grass > 0.0 && w.x < 0.7) {
        vec2 clump = (p + drift)*vec2(2.08,2.28) + vec2(meadow, broad)*1.7;
        vec2 sweep = vec2(0.71,0.0) + vec2(0.32,2.8)*drift;
        float blades = leafFan(clump,sweep,pixel*2.0+0.011);
        if (quality >= 2.0)
            blades += 0.64*leafFan(mat2(1.41,-0.76,0.76,1.41)*clump+4.37,sweep,pixel*3.2+0.012);
        tint += vec3(0.33,0.27,0.11) * blades * detail;
    }
    // GrazeMarks. Thin grass first, then break through to trampled
    // soil. Keep the same lighting, strokes, coastline and exposed rock.
    if (worn > 0.02 && grass > 0.0) {
        float ragged = meadow * 0.6 + 0.4 * cloudNoise(field * 0.43);
        float bare = smoothstep(0.42, 0.78, worn + (ragged - 0.5) * 0.8);
        vec3 dirt = earth * (0.91 + wash * 0.13);
        vec3 thin = mix(base, mix(straw, dirt, 0.12), smoothstep(0.05, 0.55, worn) * 0.7);
        base = mix(base, mix(thin, dirt, bare), grass);
        tint *= 1.0 - grass * bare * 0.68;
    }
    base *= 1.0+tint;

    // Keep moss on the fringe of a wood and show litter at its center.
    float forest = smoothstep(0.08,0.70,w.x+0.20*wash);
    vec3 litter = mix(moss,earth*0.78,smoothstep(0.24,0.85,w.x+0.42*wash));
    if (kind == 4) litter = earth;
    base = mix(base,litter*(1.0+0.17*wash),forest);
    base = mix(base,vec3(216,196,154)/255.0*(0.97+0.10*wash),sand);
    if (stone > 0.0) {
        // Tilt the strata through the hillside in three dimensions. A bed
        // remains the same width on a cliff and across a chunk boundary.
        float bed = 0.79*(land.x + dot(p,vec2(0.12,-0.07))) + 0.54*broad + 0.08*stroke;
        // Vary the thickness between beds and break each mineral seam
        // separately, including on steep faces where p barely changes.
        float slab = cloudNoise(vec2(p.x*0.37+p.y*0.26,bed*1.23));
        if (quality >= 1.0)
            bed += 0.64*(cloudNoise(vec2(p.x*0.17-p.y*0.23,bed*0.43))-0.5);
        float aa = rise+0.19*pixel;
        float seam = groundStroke(abs(fract(bed)-0.5),0.044,aa+0.018);
        float lip = groundStroke(abs(fract(bed-0.083)-0.5),0.044,aa+0.022);
        float strata = (0.16*lip - 0.33*seam)*smoothstep(0.26,0.63,0.28*meadow+0.72*slab);
        float tone = clamp(0.70 + 0.38*wash + (slab-0.5)*0.41 + strata,0.0,1.0);
        vec3 mineral = mix(vec3(98,93,110),vec3(163,154,136),tone)/255.0;
        base = mix(base,mineral,stone);
    }
    if (verge > 0.5 || shoulder < 1.0) {
        // Ground.vergeCode lists the sides touching a road. Feather the
        // gravel into the field and keep a narrow seal against the curb.
        vec2 edges = openEdges(fract(p/land.w),~int(verge+0.5));
        float edge = min(shoulder,min(edges.x,edges.y));
        float band = 1.0-smoothstep(0.02,0.31+wash*0.11,edge);
        vec3 gravel = mix(earth,vec3(140,133,119)/255.0,0.74);
        float seal = groundStroke(edge,0.037,pixel/land.w+0.019);
        base = mix(base,gravel*(0.94 + 0.17*wash - 0.30*seal),band*(1.0-wet));
    }
    // Dark wet sand and a cooler submerged bed beneath translucent water.
    float depth = clamp(-land.x*0.35,0.0,1.0);
    vec3 turf = base*brightness*(1.0-0.16*wet)*mix(vec3(1.0),vec3(0.67,0.87,0.89),depth);
    return mix(turf,paving,coverage);
}
