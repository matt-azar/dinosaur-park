// Print profiles follow scripts/world/tracks.gd. Three toes, padded feet
// and a short-lived trail use the same two-triangle ground patch.
float printOval(vec2 p, vec2 center, vec2 radii) {
    return length((p-center)/radii) - 1.0;
}

float printOpacity(vec3 uv) {
    vec2 p=uv.xy;
    float edge;
    if (uv.z < 0.5) {
        edge=printOval(p, vec2(0.5,0.36), vec2(0.17,0.20));
        for (int i=-1; i<=1; ++i) {
            vec2 axis=vec2(0.47942554*float(i), i==0 ? 1.0 : 0.87758256);
            vec2 q=p-vec2(0.5,0.4);
            float along=clamp(dot(q,axis),0.16,0.51);
            float radius=0.075-0.1*(along-0.16);
            edge=min(edge,length(q-axis*along)/radius-1.0);
        }
    } else if (uv.z < 1.5) {
        edge=printOval(p,vec2(0.50,0.48),vec2(0.33,0.36));
        for (int i=0; i<4; ++i) {
            vec2 toe=vec2(0.26+float(i)*0.16,0.86-abs(float(i)-1.5)*0.05);
            edge=min(edge,printOval(p,toe,vec2(0.07)));
        }
    } else {
        edge=printOval(p,vec2(0.5),vec2(0.2,0.17));
        edge=min(edge,printOval(p,vec2(0.3,0.38),vec2(0.09,0.08)));
        edge=min(edge,printOval(p,vec2(0.7,0.62),vec2(0.10,0.08)));
        edge=min(edge,printOval(p,vec2(0.62,0.28),vec2(0.06)));
        edge=min(edge,printOval(p,vec2(0.34,0.72),vec2(0.07,0.06)));
        edge=min(edge,printOval(p,vec2(0.80,0.4),vec2(0.04)));
        edge=min(edge,printOval(p,vec2(0.2,0.58),vec2(0.04)));
    }
    float feather=max(0.12,0.6*fwidth(edge));
    return 1.0-smoothstep(-feather,feather,edge);
}
