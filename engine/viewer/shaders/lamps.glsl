// The lamp block follows any shadow/material buffers in the pipeline.
// The torch uses the first slot only while the owner can use it.
layout(set=3, binding=LAMP_SLOT, std140) uniform Lamps {
    vec4 source[8];
    vec4 color[8];
    vec4 axis;
    uint count;
    uint spot;
} lamps;

vec3 localLight(vec3 toEye, vec3 normal) {
    vec3 light = vec3(0);
    for (uint i=0; i<lamps.count; ++i) {
        vec3 delta = toEye + lamps.source[i].xyz;
        float d = max(0.01,length(delta));
        float fade = 1.0-d*lamps.source[i].w;
        if (fade<=0.0) continue;
        vec3 L = delta/d;
        float strength = pow(fade,lamps.color[i].w);
        if (i<lamps.spot) {
            float edge = (dot(-L,lamps.axis.xyz)-lamps.axis.w)/(1.0-lamps.axis.w);
            strength *= pow(clamp(edge,0.0,1.0),0.8);
        }
        // A little reflected light keeps fabric and the ground legible
        // at grazing angles. Radius is always measured in park meters.
        float facing = max(dot(normal,L),0.0);
        light += lamps.color[i].rgb * strength*(0.18+0.82*facing);
    }
    return light;
}
