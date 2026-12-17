// Signed depth comes from the two actual triangles of the lake bed. Return
// straight color here and premultiply once, after lighting and haze.
vec4 lake(vec2 p, float bed, vec3 toEye, vec3 horizon, float seconds, float quality) {
    const vec3 shallows = vec3(95,158,143)/255.0;
    const vec3 deep = vec3(30,74,72)/255.0;
    const vec3 cream = vec3(239,230,207)/255.0;
    float depth = max(0.0, bed);
    float d = clamp(depth / 3.0,0.0,1.0);
    vec3 v = normalize(toEye);

    // Resolve waves by the length of water behind a pixel. At grazing
    // angles even nearby ripples can be too small to sample reliably.
    float span = max(length(dFdx(p)),length(dFdy(p)));
    float bankWidth = min(fwidth(bed),0.5);
    float broad = 1.0-smoothstep(0.75,3.0,span);
    float waves = 1.0-smoothstep(0.20,0.72,span);
    float fine = 1.0-smoothstep(0.045,0.21,span);

    // Long brush strokes run across the wind. A slower swell bends them
    // into groups, with a second current crossing at an angle. All drift
    // periods divide the simulation clock's 4096-second wrap.
    float clock = seconds * (6.2831853/4096.0);
    vec2 flow = vec2(cos(11.0*clock),sin(11.0*clock));
    vec2 wind = mat2(0.96,-0.28,0.28,0.96)*p;
    float wash = (cloudNoise(wind*vec2(0.092,0.205)+flow*1.7)-0.5)*broad;
    float crest = 0.0;
    vec2 slope = vec2(0.0);
    if (waves > 0.0) {
        vec2 drift = vec2(cos(67.0*clock),sin(67.0*clock));
        float lift = cloudNoise(wind*vec2(0.38,1.35)+drift*2.1+wash*1.9)-0.5;
        float crosswind = cloudNoise(mat2(0.55,0.76,-0.41,0.96)*wind-drift.yx*1.6-wash)-0.5;
        slope = vec2(lift*0.25-crosswind, lift+crosswind*0.67);
        if (quality > 0.5 && fine > 0.0) {
            vec2 uv = wind*vec2(0.84,4.7)+vec2(crosswind,lift*1.6)+drift*3.1;
            float ripple = cloudNoise(uv)-0.5;
            slope += vec2(0.17,0.61)*ripple*fine;
            crest = smoothstep(0.12,0.42,ripple)*smoothstep(-0.11,0.27,lift)*fine;
            if (quality > 1.5) {
                // A few finer dabs catch the tops of the waves on foot.
                float fleck = cloudNoise(uv*vec2(2.3,2.1)-drift.yx*5.0+wash);
                crest *= 1.0+(fleck-0.5)*(1.0-smoothstep(0.02,0.09,span));
            }
        }
        slope *= (1.0+1.4*climate.y)*(0.48+0.52*d)*waves;
    }
    vec3 n = normalize(vec3(slope.x*0.17,1.0,slope.y*0.17));
    vec3 reflection = reflect(-v,n);
    float fresnel = pow(1.0-clamp(dot(n,v),0.0,1.0),4.0);

    // Keep the jade shelf distinct from the deep channel. Painted folds
    // carry some of the sky color even when viewed straight down.
    vec3 color = mix(shallows,deep,d*(1.45-0.45*d));
    color *= 1.0+0.19*wash+0.13*slope.y;
    vec3 sky = skyGradient(reflection,horizon);
    if (quality > 0.5 && reflection.y > 0.0) {
        float cover = cloudBank(cloudPlane(reflection,seconds));
        float cloud = smoothstep(0.50,0.76,cover)*smoothstep(0.0,0.22,reflection.y);
        sky = mix(sky,cream,cloud*0.8*solar.w);
    }
    float mirror = 0.05+fresnel*0.50;
    color = mix(color,sky,mirror);
    float shine = pow(max(0.0,dot(reflection,solar.xyz)),48.0);
    float key = solar.w*(1.0-climate.x);
    vec3 glint = mix(cream,vec3(1.0,0.76,0.48),warmth*0.65);
    color = mix(color,glint,0.28*shine*key+crest*(0.17+0.12*key));
    color *= mix(vec3(0.48,0.61,0.81),vec3(1.12,1.13,1.16),solar.w);

    // A broken cream lip and a softer, receding wash. Follow the actual
    // slope at steep banks, filtering the contact over its pixel footprint.
    float foam = 0.0;
    if (depth < 0.82) {
        float surge = 0.5+wash;
        if (quality > 0.5) {
            float froth = cloudNoise(p*0.92+flow*3.1);
            float fringe = cloudNoise(p*2.9-flow.yx*2.4);
            surge = mix(surge, froth+(fringe-0.5)*fine*0.55, waves);
        }
        float lip = 0.13+0.22*smoothstep(0.2,0.8,surge);
        float edge = 1.0-smoothstep(0.0,lip+0.65*bankWidth,depth);
        foam = edge*(0.24+0.64*smoothstep(0.21,0.63,surge));
        float line = abs(depth-lip*1.42);
        foam += (1.0-smoothstep(0.0,0.058+0.5*bankWidth,line))*smoothstep(0.55,0.84,surge)*waves*0.38;
    }
    color = mix(color,cream*mix(0.53,1.0,solar.w),foam);
    // Preserve the first meter for fish and wading feet. Match the solid
    // ocean beyond the grid when the bed reaches the four-meter map rim.
    float opacity = clamp(mix(0.43,0.95,d*d)+mirror*0.3+foam*0.4,0.0,1.0);
    return vec4(color,mix(opacity,1.0,smoothstep(3.0,4.0,depth)));
}
