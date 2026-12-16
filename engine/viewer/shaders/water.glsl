// Signed depth comes from the two actual triangles of the lake bed. Shallow
// water is translucent even where the terrain plunges across just one cell.
// Return straight color here and premultiply once, after lighting and haze.
vec4 lake(vec2 p, float bed, vec3 toEye, vec3 horizon, float seconds, float quality) {
    const vec3 shallows = vec3(95,158,143)/255.0;
    const vec3 jade = vec3(63,127,109)/255.0;
    const vec3 deep = vec3(30,74,72)/255.0;
    const vec3 cream = vec3(239,230,207)/255.0;
    float depth = max(0.0, bed);
    vec3 v = normalize(toEye);
    float range = length(toEye);
    float fade = 1.0 - smoothstep(29.0, 99.0 + 20.0*quality, range);
    // Long overlapping swells. Periods divide the clock wrap of 4096 s.
    float clock = seconds * (6.2831853/4096.0);
    vec2 flow = vec2(cos(11.0*clock),sin(11.0*clock));
    float wash = cloudNoise(p*0.31 + flow*1.7);
    float a = sin(dot(p,vec2(0.92,3.54)) + wash*5.0 + clock*817.0);
    float b = sin(dot(p,vec2(-2.01,2.63)) - wash*3.0 - clock*657.0);
    vec2 slope = vec2(a*0.25-b*0.60, a+b*0.62);
    float stroke = 0.0;
    if (quality > 0.5 && fade > 0.0) {
        vec2 uv = vec2(dot(p, vec2(1.07,0.27)), dot(p,vec2(-0.76,4.18)));
        float variation = cloudNoise(uv + vec2(wash, 0.82*a + flow.x*3.0));
        slope += vec2(0.4,1.55)*(variation-0.5);
        stroke = smoothstep(0.69,0.90,variation) * smoothstep(-0.2,0.65,a) * fade;
        if (quality > 1.5) {
            float ripple = sin(dot(p,vec2(-4.3,8.72)) + variation*3.2 + clock*1129.0);
            slope += vec2(-0.18,0.31) * ripple * fade;
        }
    }
    slope *= 1.0 + 1.6 * climate.y;
    vec3 n = normalize(vec3(slope.x*0.048*fade, 1.0, slope.y*0.048*fade));
    vec3 reflection = reflect(-v,n);
    float fresnel = pow(1.0 - clamp(dot(n,v),0.0,1.0), 3.0);
    vec3 color = mix(shallows, jade, smoothstep(0.1,2.6,depth));
    float seaBed = depth;
    if (depth > 2.6) {
        float shoal = cloudNoise(p*0.012 + vec2(7.0, -1.7));
        seaBed += smoothstep(2.6, 4.0, depth) * (2.35 - 3.3 * shoal);
    }
    color = mix(color, deep, smoothstep(1.6,6.0,seaBed));
    color *= 1.0 + 0.14*(wash-0.5) + fade*(0.035*a + 0.022*b);
    vec3 sky = skyGradient(reflection, horizon);
    color = mix(color, sky, 0.10 + 0.46*fresnel);
    vec3 sun = solar.xyz;
    float shine = solar.w * (1.0-climate.x) * pow(max(0.0,dot(reflection,sun)),38.0);
    color = mix(color, cream, 0.22*shine + 0.26*stroke);
    color *= mix(vec3(0.48,0.61,0.81),vec3(1.0),solar.w);
    float opacity = 0.46 + 0.34*smoothstep(0.0,0.65,depth) + 0.20*smoothstep(0.65,3.0,depth);
    opacity = mix(opacity,1.0,0.74*fresnel);

    // Broken strokes run parallel to the shore, with a second, fainter
    // crest offshore. Broaden very thin lines in the overview.
    float width = clamp(fwidth(bed), 0.008, 0.15);
    float front = 0.095 + 0.058*a + 0.027*b;
    float gap = cloudNoise(p*1.65 + flow*2.0);
    float rim = 1.0-smoothstep(0.012,0.065+width,abs(depth-front));
    float crest = 1.0-smoothstep(0.006,0.036+width,abs(depth-front*1.4-0.16));
    float foam = (rim*0.85 + crest*0.44)*smoothstep(0.28,0.70,gap)*fade;
    color = mix(color,cream*mix(0.62,1.0,solar.w),foam);
    opacity = mix(opacity,1.0,foam);
    return vec4(color,opacity);
}
