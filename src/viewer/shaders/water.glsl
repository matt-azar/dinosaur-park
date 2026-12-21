// Reflect the nearest banks and canopy without rendering the park twice.
// Each sample spans more ground farther from the source. Broad silhouettes
// move with the viewer, while the wave normals break up their edges.
vec4 reflectedBank(vec2 p, vec3 ray, float quality, float ripple) {
    float width = land.w * float(textureSize(shoreTex,0).x);
    vec3 rgb = vec3(0.0);
    float occupied = 0.0;
    // Stagger the starting point across each ripple. Fixed distances can
    // echo a straight bank several times on a calm sheet of water.
    float t = 1.4 + clamp(ripple,-0.68,0.68);
    int taps = quality > 2.5 ? 7 : 6;
    for (int i=0; i<taps; ++i) {
        // Minimap texels run opposite to the park axes. Fade across gaps
        // between samples and lose the far bank to haze.
        vec2 uv = vec2(1.0)-(p+t*ray.xz)/width;
        if (any(lessThan(uv,vec2(0.0))) || any(greaterThan(uv,vec2(1.0)))) break;
        vec4 bank = textureLod(shoreTex,uv,0.0);
        float excess = bank.a*(255.0/8.0)-3.0 - t*max(0.018,ray.y);
        float hit = smoothstep(0.02,0.47+0.058*t,excess) * (1.0-smoothstep(14.0,49.0,t));
        rgb += (1.0-occupied)*hit*bank.rgb;
        occupied += (1.0-occupied)*hit;
        if (occupied>0.98) break;
        t = t*1.49+1.15;
    }
    return vec4(rgb,occupied);
}

// A shared, filtered normal field. Each current completes a whole number
// of tiles per 4096 simulation seconds so waves cross the clock wrap.
vec4 lake(vec2 p, float bed, vec3 toEye, vec3 horizon, float seconds, float quality) {
    const vec3 shallows = vec3(95,158,143)/255.0;
    const vec3 deep = vec3(30,74,72)/255.0;
    const vec3 cream = vec3(239,230,207)/255.0;
    float depth = max(0.0, bed);
    float d = clamp(depth / 3.0,0.0,1.0);
    vec3 v = normalize(toEye);
    vec2 dx = dFdx(p), dy = dFdy(p);
    float footprint = max(length(dx),length(dy));
    float bankWidth = min(fwidth(bed),0.5);
    float waves = 1.0-smoothstep(0.26,1.20,footprint);
    float fine = 1.0-smoothstep(0.06,0.30,footprint);
    float clock = seconds / 4096.0;

    // Two sheets slide past one another as in Tex.water_normal. Stretch
    // the larger toward the prevailing wind, turning the shorter crests
    // across it. Transform the sampled slopes back into world space.
    const mat2 wind = mat2(0.049,-0.029,0.015,0.093);
    const mat2 crosswind = mat2(0.15,0.112,-0.11,0.16);
    vec4 primary = textureGrad(landTex, wind*p + clock*vec2(86,53), wind*dx, wind*dy)-0.5;
    vec4 secondary = textureGrad(landTex, crosswind*p + clock*vec2(-107,127), crosswind*dx, crosswind*dy)-0.5;
    vec2 slope = (transpose(wind)*primary.rg)/0.084 + (transpose(crosswind)*secondary.rg)/0.21;
    float storm = climate.y;
    if (quality > 1.5 && fine > 0.0) {
        // Small capillaries darken the troughs in rain. Let the larger
        // waves bend the reflection through them instead of white noise.
        vec2 uv = p*vec2(0.29,0.49)+clock*vec2(219,-188)+0.044*slope;
        vec2 ripple = textureGrad(landTex,uv,dx*0.46,dy*0.46).rg-0.5;
        slope += ripple*fine*(0.27+storm*0.58);
    }
    float wash = cloudNoise(p*vec2(0.14,0.21)+primary.rg*0.24)-0.5;
    slope *= (0.36 + 0.35*d) * (1.0 + 0.40*wash + 0.48*storm) * waves;
    vec3 n = normalize(vec3(slope.x,1.0,slope.y));
    vec3 reflection = reflect(-v,n);
    float fresnel = pow(1.0-clamp(dot(n,v),0.0,1.0),4.0);
    float daylight = solar.w + climate.w;
    float key = solar.w*(1.0-climate.x);

    // Sand transmits warm light at the shelf. As the bottom recedes the
    // green band narrows to blue teal, independent of surface coverage.
    vec3 color = mix(shallows,deep,sqrt(d));
    vec3 ambient = hemisphere(n);
    vec3 beam = sunlight()*max(dot(n,solar.xyz),0.0);
    color *= sqrt(ambient + beam) * (1.0 + 0.23*wash + 0.15*primary.b);
    // Mirror the same projected cloud field as the sky, including the
    // expansion of the cloud bank during a storm. Soften the silhouette.
    vec3 sky = skyGradient(reflection,horizon);
    if (quality > 0.5 && reflection.y > 0.0) {
        float cover = cloudBank(cloudPlane(reflection,seconds));
        float edge = max(0.05,0.578 - 0.41*climate.x - 0.30*storm);
        float cloud = smoothstep(edge-0.07,edge+0.095,cover)*smoothstep(0.0,0.22,reflection.y);
        vec3 crown = mix(cream,vec3(0.55,0.55,0.68),0.58*storm+0.36*climate.x);
        sky = mix(sky,crown,cloud*0.83*daylight);
    }
    float mirror = 0.085+fresnel*0.58;
    float occluded = 0.0;
    if (quality > 1.5 && land.w > 0.0 && v.y < 0.82) {
        vec3 ray = mix(vec3(-v.x,v.y,-v.z),reflection,0.41);
        vec4 bank = reflectedBank(p,ray,quality,1.43*primary.g+1.28*secondary.r);
        float strength = 1.0-smoothstep(0.48,0.82,v.y);
        occluded = strength*bank.a;
        vec3 light = sqrt(ambient+0.39*beam);
        sky = sky*(1.0-occluded) + bank.rgb*light*strength;
        mirror += 0.16*occluded;
    }
    color = mix(color,sky,mirror);

    // Sloping faces catch a broad warm reflection, with small accents
    // only on the crests turned directly toward the sun. Broaden and
    // reduce those accents where a pixel spans several ripples.
    float alignment = max(0.0,dot(reflection,solar.xyz));
    float sheen = 0.36*pow(alignment,19.0);
    float sparkle = 0.65*pow(alignment,mix(48.0,146.0,fine))*waves;
    vec3 glint = mix(cream,vec3(1.0,0.76,0.48),warmth*0.65);
    color = mix(color,glint,clamp((sheen+sparkle)*key*(1.0-occluded),0.0,1.0));
    float crest = smoothstep(0.08,0.32,primary.g + secondary.g*0.57);
    float skyLight = smoothstep(0.02,0.48,reflection.y);
    float ribbon = smoothstep(0.30,0.54,primary.g+secondary.r*0.68)*smoothstep(0.15,0.72,1.0-v.y);
    color += sky*daylight*waves*(0.04 + 0.13*crest*skyLight + 0.34*ribbon);

    // A broken cream lip and a softer, receding wash. The edge uses the
    // signed terrain depth, filtered in meters instead of fixed pixels.
    float foam = 0.0;
    if (depth < 0.86) {
        float surge = clamp(0.5 + 1.15*primary.g + 0.71*secondary.r + wash*0.72,0.0,1.0);
        float lip = 0.085 + 0.21*surge;
        float edge = 1.0-smoothstep(0.0,lip+0.65*bankWidth,depth);
        foam = edge*(0.46+0.45*smoothstep(0.16,0.61,surge));
        float line = abs(depth-lip*1.36);
        foam += (1.0-smoothstep(0.0,0.054+0.5*bankWidth,line))*smoothstep(0.37,0.79,surge)*waves*0.51;
    }
    color = mix(color,cream*mix(vec3(0.25,0.35,0.55),vec3(1.0),solar.w),foam);
    // Preserve the first meter for fish and wading feet. Match the solid
    // ocean beyond the grid when the bed reaches the four-meter map rim.
    float opacity = clamp(mix(0.43,0.95,d*d)+mirror*0.3+foam*0.4,0.0,1.0);
    return vec4(color,mix(opacity,1.0,smoothstep(3.0,4.0,depth)));
}
