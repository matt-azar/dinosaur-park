layout(location = 12) flat in float eyeHeight;

// Grade._map in SDR. Apply this transfer to the scene only, before
// any HUD work. No extra framebuffer or lookup texture is needed.
vec3 worldGrade(vec3 color) {
    vec3 c = clamp(color, 0.0, 1.0);
    float luma = dot(c, vec3(0.30,0.55,0.15));
    float dark = pow(max(0.0, (0.45-luma)/0.45), 1.7);
    float light = pow(max(0.0, (luma-0.62)/0.38), 1.45);
    c += vec3(0.042,0.055,0.074) * (1.0-c) * dark;
    c = mix(c, vec3(1.0,0.86,0.62), light*0.28);
    return mix(c, vec3(0.974,0.948,0.888), light*0.40);
}

// Objects at the culling distance must fade into the sky at their
// elevation, even when a tall crown stands above the horizon.
vec3 skyGradient(vec3 ray, vec3 horizon) {
    float h = pow(max(ray.y, 0.0), 0.46);
    vec3 middle = mix(vec3(0.31,0.38,0.56),mix(vec3(157,184,200)/255.0,vec3(0.77,0.65,0.64),warmth),solar.w);
    vec3 sky = mix(horizon, middle, smoothstep(0.0,0.34,h));
    sky = mix(sky, mix(vec3(0.14,0.23,0.38),vec3(79,122,163)/255.0,solar.w), smoothstep(0.18,0.88,h));
    sky = mix(sky, horizon * (1.0-0.32*h), climate.x);
    // Lift the blue end of the clear dome in SDR. Preserve storm and night tones.
    sky += vec3(0.115,0.154,0.17)*solar.w*(1.0-climate.x)*smoothstep(0.0,0.36,h);
    return mix(sky, 0.72*horizon, smoothstep(0.0,0.25,-ray.y));
}

vec3 applyHaze(vec3 surface, vec3 toEye, vec4 haze, float start) {
    if (start >= haze.w) return surface; // screen space
    float d = length(toEye);
    float fade = smoothstep(start, haze.w, d);
    vec3 ray = -toEye / max(d, 0.001);
    // The low violet veil in main._update_sky uses the height of the
    // fragment, so it still reads from an overlook. Rooms have no mist.
    if (eyeHeight > -60.0) {
        float below = clamp(18.0 - (eyeHeight - toEye.y), 0.0, 24.0);
        float low = below * 0.005 * (1.0 + 2.0*climate.y);
        vec3 tint = mix(vec3(0.64,0.66,0.78),vec3(0.86,0.70,0.52),warmth*0.25);
        tint = mix(tint, vec3(0.50,0.48,0.58), climate.x);
        tint = mix(vec3(0.07,0.08,0.14), tint, solar.w+climate.w);
        float scatter = 0.22 * solar.w * pow(max(dot(ray,solar.xyz),0.0), 8.0);
        tint = mix(tint, vec3(1.0,0.86,0.62), scatter);
        surface = mix(surface, tint, max(0.0, low-fade));
    }
    if (fade > 0.0) surface = mix(surface, skyGradient(ray, haze.rgb), fade);
    return worldGrade(surface);
}
