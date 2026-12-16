// Objects at the culling distance must fade into the sky at their
// elevation, even when a tall crown stands above the horizon.
vec3 skyGradient(vec3 ray, vec3 horizon) {
    float h = pow(max(ray.y, 0.0), 0.46);
    vec3 middle = mix(vec3(0.31,0.38,0.56),mix(vec3(157,184,200)/255.0,vec3(0.77,0.65,0.64),warmth),solar.w);
    vec3 sky = mix(horizon, middle, smoothstep(0.0,0.34,h));
    sky = mix(sky, mix(vec3(0.14,0.23,0.38),vec3(79,122,163)/255.0,solar.w), smoothstep(0.18,0.88,h));
    sky = mix(sky, horizon * (1.0-0.32*h), climate.x);
    return mix(sky, 0.72*horizon, smoothstep(0.0,0.25,-ray.y));
}

vec3 applyHaze(vec3 surface, vec3 toEye, vec4 haze, float start) {
    float d = length(toEye);
    if (d <= start || start >= haze.w) return surface;
    return mix(surface, skyGradient(-toEye / d, haze.rgb), smoothstep(start, haze.w, d));
}
