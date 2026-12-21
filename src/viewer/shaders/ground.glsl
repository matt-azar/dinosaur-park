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
vec3 pavedGround(vec3 base, vec2 p, int kind, vec3 cover, float pixel, float wash, vec4 curve, vec2 arcNormal, vec2 aggregate, inout vec3 normal) {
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
        vec2 fromCenter = vec2(fract(x)-0.5,along-0.5*depth);
        vec2 gap = vec2(0.5,0.5*depth)-abs(fromCenter);
        float joint = min(gap.x,gap.y);
        float seam = groundStroke(joint, 0.5 / 64.0, pixel);
        float bevel = groundStroke(joint,0.026,pixel);
        float face = 0.072*tint + 0.033*bevel - 0.23*seam*clamp(0.84-wash,0.35,1.0);
        // Small pits chip the limestone. Round the two sides of each
        // joint toward the gap and fade the relief before it can shimmer.
        face += 0.080*aggregate.x + 0.096*aggregate.y;
        vec2 toward = gap.x < gap.y ? vec2(sign(fromCenter.x),0) : vec2(0,sign(fromCenter.y));
        normal.xz += toward * (0.22*bevel*(1.0-rim)*(1.0-smoothstep(0.006,0.049,pixel)));
        if (pixel < 0.052) {
            // Broken sweeps run along each flag, stopping at the joint.
            float rowY = along*12.0 + 0.72*wash + tint*fract(x)*1.7;
            float mark = cloudNoise(vec2(2.65*fract(x)+tint*71.0,rowY));
            face += 0.039*(smoothstep(0.32,0.68,mark)-0.5)*(1.0-smoothstep(0.012,0.052,pixel));
        }
        float cut = groundStroke(abs(edge-0.08),0.006,aa);
        vec3 flags = vec3(0.906,0.925,0.943)*(1.0+closeUp*face);
        vec3 border = vec3(0.68,0.71,0.73)*(1.0-0.21*blockEnd+0.17*aggregate.y);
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
        base *= 0.94 + 0.16*wash + 0.42*aggregate.y + 0.13*aggregate.x - 0.31*groove;
        return base * mix(vec3(1.0),vec3(0.64,0.97,0.61),max(fringe,grass));
    }

    // A continuous concrete curb, a narrow gutter and warm cream paint.
    // Keep paint responsive to light by scaling the underlying gravel.
    float gutter = groundStroke(abs(edge-0.13),0.051,aa+0.015);
    vec3 curb = base * vec3(1.41,1.38,1.27)*(1.0+0.08*wash+0.16*aggregate.y-0.26*blockEnd-0.17*gutter);
    vec3 cream = base * vec3(1.78,1.72,1.56)*(0.96+0.058*wash);
    base *= vec3(0.55,0.58,0.75)*(1.0 + 0.10*wash + 0.31*aggregate.y + 0.09*aggregate.x - 0.19*gutter);
    // The road has a gently crowned cross section and a raised curb.
    // Follow the normal of the painted arc on a broad turn.
    vec2 outward = edges.x < edges.y ? vec2(sign(f.x-0.5),0) : vec2(0,sign(f.y-0.5));
    if (curve.z >= 0.0 && curve.x <= min(edges.x,edges.y)) outward = arcNormal;
    float lip = 1.0-smoothstep(0.0,0.14+aa,edge);
    normal.xz += outward*(0.52*lip + (1.0-lip)*0.20*gutter);
    if (!turn && single && other == 0 && kind == 5)
        normal.xz += (north ? vec2(1,0) : vec2(0,1)) * ((across-0.5)*0.39);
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
    float seam = groundStroke(edge,0.007,pixel);
    float bevel = groundStroke(edge,0.020,pixel);
    // A few wide brush strokes follow the board. Smaller broken streaks
    // change along its length. Keep the two scales independent so the
    // grain survives past the point where the fine fibers disappear.
    vec2 timber = p*vec2(0.13,0.54);
    float stain = textureGrad(landTex,timber+seed,dFdx(timber),dFdy(timber)).b-0.5;
    float growth = cloudNoise(vec2(p.x*1.35,p.y*18.0+31.0*seed));
    float line = p.y*54.0+seed*71.0+stain*1.4+growth*0.82;
    float grain = cloudNoise(vec2(p.x*6.8+seed,line));
    float tone = 0.24*stain + 0.13*(seed-0.5) - 0.23*seam - 0.09*bevel;
    tone += 0.15*(growth-0.5)*(1.0-smoothstep(0.014,0.050,pixel));
    tone += 0.27*(grain-0.5)*(1.0-smoothstep(0.005,0.020,pixel));
    vec3 oak = base*vec3(0.94,0.99,1.07);
    return oak * (1.0 + tone*(1.0-smoothstep(0.04,0.15,pixel))) * (1.0-0.15*climate.y);
}

vec3 paintedGround(vec3 base, vec2 p, float material, vec3 cover, float distanceM, float quality, float seconds, inout vec3 normal) {
    int kind = int(material+0.5);
    // Meters across a half pixel. Use the longer axis at grazing angles
    // so fine details vanish before the surface breaks into dots.
    vec2 dx = dFdx(p), dy = dFdy(p);
    float hx = dFdx(land.x), hy = dFdy(land.x);
    float pixel = max(0.001, 0.5*max(length(dx),length(dy)));
    float rise = max(0.001, 0.5*(abs(hx)+abs(hy)));
    // Broad patches of meadow break up the bare field. Change the
    // direction of the smaller dabs between patches to avoid diagonal rows.
    vec2 field = mat2(0.8,0.6,-0.6,0.8)*p;
    vec2 drift = vec2(cloudNoise(p*0.17),cloudNoise(p.yx*0.11+9.0))-0.5;
    float meadow = cloudNoise(field*vec2(0.139,0.177)+drift*0.49);
    float broad = smoothstep(0.24,0.76,meadow)-0.5;
    // Mipmapped strokes at approximately the two grass scales of the
    // original ground material. The finer pass turns across the broad one.
    const mat2 sweep = mat2(0.171,0.083,-0.083,0.171);
    vec2 uv = p + drift*0.53;
    vec4 coarse = textureGrad(landTex,uv*0.044,dx*0.044,dy*0.044)-0.5;
    vec4 small = textureGrad(landTex,sweep*uv,sweep*dx,sweep*dy)-0.5;
    float stroke = 0.75*coarse.b+0.19*coarse.a;
    float bristle = 0.85*small.b+0.16*small.a;
    vec2 aggregate = small.ba;
    if (quality > 0.5) {
        vec2 grit = textureGrad(landTex,p*0.51,dx*0.51,dy*0.51).ba-0.5;
        aggregate = 0.60*aggregate + 0.80*grit;
        bristle += 0.38*grit.x;
    }
    float wash = 0.55*broad + 0.58*stroke + 0.26*bristle;
    float damp = 1.0-0.15*climate.y;

    // Curved routes use the same road paint and turf as straight cells.
    // Keep both on the edge so a distant shoulder is filtered in pixels.
    float verge = land.z;
    float shoulder = 1.0;
    float coverage = 0.0;
    int pavingKind = kind;
    vec3 pigment = base;
    vec3 marks = cover;
    vec2 arcNormal = vec2(0.0);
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
                vec2 direction = mix(vec2(1),vec2(-1),notEqual(ivec2(quadrant)&ivec2(1,2),ivec2(0)));
                arcNormal = direction*local/r*(r > mid ? 1.0 : -1.0);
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
        vec3 pavedNormal = normal;
        paving = pavedGround(pigment,p,pavingKind,marks,pixel,wash,curve,arcNormal,aggregate,pavedNormal) * damp;
        normal = mix(normal,pavedNormal,coverage);
        if (coverage >= 1.0) return paving;
    }
    // Blend pigments here, after interpolation. The old vertex blend
    // smeared a sandy bank all the way to the dry corner of its triangle.
    float brightness = base.g;
    vec3 w = clamp(cover,0.0,1.0);
    // Keep the mesher's exposed ridges, then break up long grassy slopes
    // with smaller outcrops. Erosion overtakes the higher shelves first.
    float jag = 0.45*wash + 0.20*coarse.r;
    float highland = smoothstep(6.0,24.0,land.x);
    float slope = smoothstep(0.072,0.25,1.0-normal.y);
    float rock = max(w.z,slope*(0.62+0.28*highland));
    float rubble = (jag*1.62+0.25*coarse.a)*smoothstep(0.0,0.21,rock);
    float stone = smoothstep(0.23,0.82,rock+rubble);
    float sand = smoothstep(0.27,0.73,w.y+jag);
    float wet = 1.0-smoothstep(-rise,0.36+rise,land.x+0.09*wash);
    sand = max(sand,wet);
    float grass = (1.0-stone)*(1.0-sand);
    vec3 leaf = vec3(109,143,69)/255.0;
    vec3 moss = vec3(62,93,58)/255.0;
    vec3 straw = vec3(169,154,91)/255.0;
    vec3 earth = vec3(143,110,78)/255.0;
    // Keep deep moss in the joints between tufts and carry straw onto
    // the brighter tips. Dryness shifts hue without flattening the paint.
    float dry = mix(land.y,1.0,climate.z*(0.55+0.40*broad));
    float leafTone = 0.50 + 0.39*broad + 0.40*stroke + 0.59*bristle;
    base = mix(moss,leaf,smoothstep(0.00,0.68,leafTone));
    base = mix(base,mix(leaf,straw,0.54),smoothstep(0.58,1.0,leafTone));
    base = mix(base,straw*(base.g/leaf.g),dry);
    vec3 tint = vec3(0.13,0.14,0.11)*broad + vec3(0.10,0.14,0.12)*stroke + 0.19*bristle;
    normal.xz += (0.12*coarse.rg + 0.07*small.rg) * (1.0-stone);
    float detail = (1.0-smoothstep(0.017,0.075,pixel)) *
                   (1.0-smoothstep(34.0,82.0,distanceM));
    if (quality >= 1.0 && detail > 0.0 && grass > 0.0 && w.x < 0.7) {
        vec2 clump = (p + drift)*vec2(2.08,2.28) + vec2(meadow, broad)*1.7;
        vec2 lean = vec2(0.71,0.0) + vec2(0.32,2.8)*drift;
        float blades = leafFan(clump,lean,pixel*2.0+0.011);
        if (quality >= 2.0)
            blades += 0.64*leafFan(mat2(1.41,-0.76,0.76,1.41)*clump+4.37,lean,pixel*3.2+0.012);
        tint += vec3(0.33,0.27,0.11) * blades * detail;
    }
    // GrazeMarks. Thin grass first, then break through to trampled
    // soil. Keep the same lighting, strokes, coastline and exposed rock.
    if (worn > 0.02 && grass > 0.0) {
        float ragged = meadow * 0.6 + 0.4 * cloudNoise(field * 0.43);
        float bare = smoothstep(0.42, 0.78, worn + (ragged - 0.5) * 0.8);
        vec3 dirt = earth * (0.91 + wash * 0.13 + 0.41*aggregate.y);
        vec3 thin = mix(base, mix(straw, dirt, 0.12), smoothstep(0.05, 0.55, worn) * 0.7);
        base = mix(base, mix(thin, dirt, bare), grass);
        tint *= 1.0 - grass * bare * 0.68;
    }
    base *= 1.0+tint;

    // Keep moss on the fringe of a wood and show litter at its center.
    float forest = smoothstep(0.12,0.68,w.x+jag);
    vec3 litter = mix(moss,earth*0.78,smoothstep(0.24,0.83,w.x+0.58*wash));
    if (kind == 4) litter = earth;
    litter *= 1.0 + 0.22*wash + 0.45*aggregate.y + 0.16*bristle;
    float leaves = smoothstep(0.13,0.41,bristle)*smoothstep(0.02,0.24,coarse.b);
    base = mix(base,mix(litter,straw,0.51*leaves),forest);
    vec3 beach = vec3(216,196,154)/255.0*(0.96+0.14*wash+0.13*aggregate.x+0.11*aggregate.y);
    // Submerged sand catches the broken light of the same crossing ripples.
    if (land.x < 0.0 && sand > 0.0 && quality > 1.5) {
        vec2 bedUV = p - solar.xz*land.x;
        float tick = seconds/4096.0;
        vec2 a = textureGrad(landTex,bedUV*0.074+vec2(86,53)*tick,dx*0.074,dy*0.074).rg;
        vec2 b = textureGrad(landTex,bedUV*0.19+vec2(-107,127)*tick,dx*0.19,dy*0.19).rg;
        float lens = smoothstep(0.15,0.58,max(abs(a.x+b.y-1.0),abs(a.y+b.x-1.0)));
        beach *= 1.0 + solar.w*(lens-0.46)*0.33*smoothstep(0.0,0.22,-land.x);
    }
    base = mix(base,beach,sand);
    if (stone > 0.0) {
        // Tilt the strata through the hillside in three dimensions. A bed
        // remains the same width on a cliff and across a chunk boundary.
        float bed = 0.74*(land.x + dot(p,vec2(0.12,-0.07))) + 0.80*broad + 0.12*stroke;
        // Vary the thickness between beds and break each mineral seam
        // separately, including on steep faces where p barely changes.
        float slab = cloudNoise(vec2(p.x*0.37+p.y*0.26,bed*1.23));
        if (quality >= 1.0)
            bed += 0.64*(cloudNoise(vec2(p.x*0.17-p.y*0.23,bed*0.43))-0.5);
        float aa = rise+0.19*pixel;
        float seam = groundStroke(abs(fract(bed)-0.5),0.044,aa+0.018);
        float lip = groundStroke(abs(fract(bed-0.083)-0.5),0.044,aa+0.022);
        float strata = (0.12*lip - 0.26*seam)*smoothstep(0.33,0.69,0.24*meadow+0.76*slab);
        // Project the chipped faces across the cliff, not down the wall.
        // Favor the dominant plane around ridges to keep the joints crisp.
        vec3 axes = normal*normal;
        axes *= axes;
        axes /= max(0.0001,dot(axes,vec3(1.0)));
        vec2 tilt = vec2(0.12,-0.07);
        float h = land.x+dot(p,tilt);
        float alongX = hx+dot(dx,tilt), alongY = hy+dot(dy,tilt);
        vec3 point = vec3(p,h);
        vec3 ds = vec3(dx,alongX), dt = vec3(dy,alongY);
        // Expose whole split faces at ~1.5 m, then scuff the faces with
        // smaller chips. The larger facets break the strata into ledges.
        vec4 face = textureGrad(landTex,0.022*p,0.022*dx,0.022*dy)*axes.y;
        face += textureGrad(landTex,0.022*point.yz,0.022*ds.yz,0.022*dt.yz)*axes.x;
        face += textureGrad(landTex,0.022*point.xz,0.022*ds.xz,0.022*dt.xz)*axes.z;
        face -= 0.5;
        float chip = 0.18*bristle;
        // The three chip taps are High and up. Low and Medium keep the faces
        // alone (Matt, 2026-12-19).
        if (quality >= 2.0) {
            vec2 skin = textureGrad(landTex,0.10*p,0.10*dx,0.10*dy).ba*axes.y;
            skin += textureGrad(landTex,0.10*point.yz,0.10*ds.yz,0.10*dt.yz).ba*axes.x;
            skin += textureGrad(landTex,0.10*point.xz,0.10*ds.xz,0.10*dt.xz).ba*axes.z;
            chip += dot(skin-0.5,vec2(0.26,0.48));
        }
        float ledge = strata*(0.56+1.35*abs(face.a));
        float tone = clamp(0.50 + 0.46*wash + (slab-0.5)*0.55 + 0.86*face.a + 0.33*face.b + ledge + chip,0.0,1.0);
        vec3 mineral = mix(vec3(81,75,88),vec3(181,172,150),tone)/255.0;
        mineral *= 1.0 + ledge + 0.28*chip;
        normal.y += (0.43*face.a + 0.37*face.b + ledge)*stone;
        normal.xz += face.rg*0.24*stone;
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
        base = mix(base,gravel*(0.94 + 0.17*wash + 0.47*aggregate.y - 0.30*seal),band*(1.0-wet));
    }
    // Dark wet sand and a cooler submerged bed beneath translucent water.
    float depth = clamp(-land.x*0.35,0.0,1.0);
    vec3 turf = base*brightness*(1.0-0.16*wet)*mix(vec3(1.0),vec3(0.67,0.87,0.89),depth);
    return mix(turf,paving,coverage);
}
