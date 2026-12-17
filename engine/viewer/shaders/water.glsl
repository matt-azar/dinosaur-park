// Signed depth comes from the two actual triangles of the lake bed. Shallow
// water is translucent even where the terrain plunges across just one cell.
// Return straight color here and premultiply once, after lighting and haze.
vec4 lake(vec2 p, float bed, vec3 toEye, vec3 horizon, float seconds, float quality) {
    const vec3 shallows = vec3(95,158,143)/255.0;
    const vec3 deep = vec3(30,74,72)/255.0;
    const vec3 cream = vec3(239,230,207)/255.0;
    float depth = max(0.0, bed);
    float d = clamp(depth / 3.0,0.0,1.0);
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
    slope *= (1.0 + 1.6 * climate.y) * (0.42+0.58*d);
    vec3 n = normalize(vec3(slope.x*0.048*fade, 1.0, slope.y*0.048*fade));
    vec3 reflection = reflect(-v,n);
    float fresnel = pow(1.0 - clamp(dot(n,v),0.0,1.0), 4.0);
    // Match water.gdshader. The lit bed shows through until the third
    // meter of depth. Shorelines brighten without a solid painted outline.
    vec3 color = mix(shallows, deep, sqrt(d));
    color *= 1.0 + 0.075*(wash-0.5) + fade*(0.012*a + 0.009*b);
    vec3 sky = skyGradient(reflection, horizon);
    if (quality > 0.5) {
        vec2 mirrored = reflection.xz / max(reflection.y,0.08);
        float skyCover = cloudBank(p*0.009 + 2.7*mirrored + flow);
        sky = mix(sky,cream,smoothstep(0.48,0.76,skyCover)*0.8*solar.w);
    }
    float mirror = 0.05 + fresnel*0.5;
    color = mix(color,sky,mirror);
    float shine = solar.w * (1.0-climate.x) * pow(max(0.0,dot(reflection,solar.xyz)),48.0);
    color = mix(color,cream,0.23*shine + 0.094*stroke);
    color *= mix(vec3(0.48,0.61,0.81),vec3(1.12,1.13,1.16),solar.w);
    float foam = 0.0;
    if (quality > 0.5) {
        float width = clamp(fwidth(bed),0.0,0.10);
        float edge = 1.0-smoothstep(0.0,0.22+width,depth);
        float ripple = 0.6*cloudNoise(p*0.82+flow*3.1) + 0.4*cloudNoise(p*2.9-flow.yx*2.4);
        foam = edge*smoothstep(0.5,0.72,ripple+edge*0.3)*0.8;
    }
    color = mix(color,cream*mix(0.62,1.0,solar.w),foam);
    float opacity = clamp(mix(0.43,0.95,d*d)+mirror*0.3+foam*0.4,0.0,1.0);
    return vec4(color,opacity);
}
