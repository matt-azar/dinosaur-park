layout(location = 12) flat in float eyeHeight;
// x controls cloud shadows. Keep the strike in a separate lane so it
// lights both hemispheres without changing time of day or cloud cover.
layout(location = 14) flat in vec2 atmosphere;

float hashPoint(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float cloudNoise(vec2 p) {
    vec2 i = floor(p), t = fract(p);
    t *= t * (3.0 - 2.0 * t);
    return mix(mix(hashPoint(i), hashPoint(i+vec2(1,0)), t.x),
               mix(hashPoint(i+vec2(0,1)), hashPoint(i+vec2(1,1)), t.x), t.y);
}

float cloudBank(vec2 p) {
    mat2 turn = mat2(1.6,1.2,-1.2,1.6);
    return 0.55*cloudNoise(p) + 0.27*cloudNoise(turn*p)
         + 0.13*cloudNoise(turn*turn*p) + 0.05*cloudNoise(turn*turn*turn*p);
}

// The sky, ground bounce, sun and cloud shadows from _update_sky.
// Light is combined in linear space. The textures and SDR framebuffer
// store display values, so the final irradiance multiplies as sqrt(E).
vec3 linearTint(vec3 c) {
    return c*(c*(c*0.305306+0.682171)+0.012523);
}

vec3 skyFill() {
    vec3 tint = mix(vec3(0.548,0.616,0.828), vec3(0.64,0.52,0.56), warmth*0.45);
    tint = mix(tint,vec3(0.58,0.56,0.66),climate.x*0.7);
    return mix(vec3(0.23,0.35,0.56),1.15*linearTint(tint),solar.w+climate.w);
}

vec3 hemisphere(vec3 n) {
    vec3 earth = mix(vec3(0.536,0.448,0.324),vec3(0.58,0.40,0.24),warmth*0.55);
    vec3 bounce = mix(vec3(0.14,0.17,0.26),linearTint(earth)*1.45,solar.w+climate.w);
    vec2 away = -solar.xz/max(0.01,length(solar.xz));
    vec3 light = mix(bounce,skyFill(),0.5+0.5*n.y);
    light += bounce*max(dot(n.xz,away),0.0)*solar.w;
    return light*((1.0-0.25*climate.y)*(1.0-0.16*warmth*solar.w) + 1.2*atmosphere.y);
}

vec3 sunlight() {
    vec3 key = mix(vec3(1,0.941,0.847),vec3(1,0.761,0.478),warmth);
    key = mix(key,vec3(0.78,0.76,0.84),climate.x);
    return linearTint(key)*(solar.w*mix(1.45,1.02,warmth) + 1.5*atmosphere.y);
}

float cloudShade(vec2 p, float seconds, float detail) {
    if (detail < 0.5 || solar.w <= 0.0) return 1.0;
    float clock = seconds * (6.2831853/4096.0);
    vec2 wind = vec2(sin(clock),1.0-cos(clock))*3.4;
    vec2 q = p*0.026 + wind;
    float cloud = 0.72*cloudNoise(q)+0.28*cloudNoise(2.39*q+48.3);
    float strength = clamp(0.18+0.25*climate.x-0.4*climate.y,0.0,0.5);
    return 1.0-strength*solar.w*smoothstep(0.46,0.72,cloud);
}

vec3 shadeColor(vec3 c, float visibility) {
    // Skylight on obscured grass and foliage shifts the whole value
    // group toward violet. Retain enough local color to read the paths.
    float cool = (1.0-visibility)*solar.w;
    float value = dot(c,vec3(0.30,0.55,0.15));
    // Keep pigments legible in shade. The skylight is already blue.
    // A second strong blue shift used to turn sand and pale bark purple.
    return mix(c, vec3(0.86,0.94,1.09)*value,0.39*cool);
}

// Grade._map in SDR. Apply this transfer to the scene only, before
// any HUD work. No extra framebuffer or lookup texture is needed.
vec3 worldGrade(vec3 color) {
    // Environment contrast and saturation precede the paper grade.
    vec3 c = (color-0.5)*1.06+0.5;
    c = clamp(mix(vec3(dot(c,vec3(0.299,0.587,0.114))),c,1.06), 0.0, 1.0);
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

// Keep reflections and the sky on the same moving layer, even at the
// 4096 second clock wrap. Project only upward rays onto this plane.
vec2 cloudDrift(float seconds) {
    float phase = seconds * (6.2831853*3.0/4096.0);
    return vec2(1.8*sin(phase), 1.1-1.1*cos(phase));
}

vec2 cloudPlane(vec3 ray, float seconds) {
    return ray.xz * (1.44 / (ray.y + 0.22)) + cloudDrift(seconds);
}

vec3 daylightSky(vec3 ray, vec3 horizon, float seconds) {
    vec3 sky = skyGradient(ray, horizon);
    float s = max(0.0, dot(ray, solar.xyz));
    vec3 sun = solar.w * (1.0-climate.x) * mix(vec3(1.0,0.941,0.847),vec3(1,0.66,0.34),warmth);
    sky += sun * (0.18*pow(s,6.0) + 0.35*pow(s,60.0) + smoothstep(0.9993,0.9998,s));
    if (ray.y <= 0.0) return sky;
    // Let broad, cool bellies collect below the sunlit scallops. Sample
    // in the direction of the light so the rim turns with the sun.
    vec2 p = cloudPlane(ray, seconds);
    float edge = max(0.05, 0.578 - 0.41*climate.x - 0.30*climate.y);
    // Break up the large airbrushed silhouettes with smaller tufts
    // and thin wind-combed strokes. Fade them at the horizon.
    float tuft = cloudNoise(p*13.0) - 0.5;
    float brush = cloudNoise(p*vec2(24.0,41.0)) - 0.5;
    float fringe = (0.085*tuft + 0.038*brush) * smoothstep(0.02,0.25,ray.y);
    float mass = cloudBank(p) + fringe;
    float coverage = smoothstep(edge-0.016, edge+0.025, mass) * smoothstep(0.01,0.16,ray.y);
    if (coverage <= 0.0) return sky;
    vec2 higher = mix(p,cloudDrift(seconds),0.075) + solar.xz*0.12;
    float above = cloudBank(higher) + 0.026*tuft;
    float density = smoothstep(0.39,0.78,0.65*above+0.35*mass);
    float shade = density * (0.27 + 0.62*smoothstep(-0.045,0.062,above-mass));
    float day = solar.w+climate.w;
    vec3 crown = mix(vec3(246,234,210)/255.0,vec3(1.0,0.77,0.54),warmth);
    vec3 belly = mix(vec3(157,154,179)/255.0,vec3(0.52,0.43,0.58),warmth);
    vec3 cloud = mix(crown,belly,shade);
    cloud = mix(cloud, mix(vec3(0.82,0.84,0.87),vec3(0.44,0.45,0.56),density),climate.x);
    // Diffuse sheet lightning lights the low cloud bank, including at night.
    cloud += vec3(0.25,0.28,0.33)*atmosphere.y;
    cloud *= mix(vec3(0.40,0.46,0.63)*mix(0.33,1.0,warmth), vec3(1), day);
    return mix(sky, cloud + sun * (0.23*pow(s,8.0)*(1.0-shade)), coverage);
}

vec3 applyHaze(vec3 surface, vec3 toEye, vec4 haze, float start, float seconds) {
    if (start >= haze.w) return surface; // screen space
    float d = length(toEye);
    float fade = smoothstep(start, haze.w, d);
    vec3 ray = -toEye / max(d, 0.001);
    // Build up cool air along the sightline. The horizontal distance,
    // not the camera altitude, separates the planes of an island view.
    if (eyeHeight > -60.0) {
        float height = eyeHeight - toEye.y;
        float ground = 1.0 - smoothstep(0.0,25.0,height);
        float span = length(toEye.xz);
        float low = ground * (0.045 + 0.10*smoothstep(3.0,82.0,span));
        low *= 1.0+1.35*climate.y;
        vec3 tint = mix(vec3(0.64,0.66,0.78),vec3(0.86,0.70,0.52),warmth*0.25);
        tint = mix(tint, vec3(0.50,0.48,0.58), climate.x);
        tint = mix(vec3(0.07,0.08,0.14), tint, solar.w+climate.w);
        float scatter = 0.22 * solar.w * pow(max(dot(ray,solar.xyz),0.0), 8.0);
        tint = mix(tint, vec3(1.0,0.86,0.62), scatter);
        float aerial = 1.0-exp(-0.42*span/max(1.0,haze.w));
        surface = mix(surface,tint,mix(aerial,1.0,low));
    }
    if (fade > 0.0) {
        vec3 sky = skyGradient(ray, haze.rgb);
        // Match the actual sun and clouds at the draw limit. A flat fade
        // here left treetop silhouettes cutting holes in the cloud bank.
        if (fade > 0.65)
            sky = mix(sky, daylightSky(ray, haze.rgb, seconds), smoothstep(0.65, 1.0, fade));
        surface = mix(surface, sky, fade);
    }
    return worldGrade(surface);
}
