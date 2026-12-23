// Dinosaur Park 0.4.0 lakes (src/viewer/shaders/water.glsl lake()), lit
// the 0.3.1 way (godot031 water.gdshader): transparent, the color mixed
// with the mirrored sky as albedo, Godot's sun for the key light and its
// glints (specular), the hemisphere as emission. 0.4.0's pigments, the
// two sliding wave sheets from the land paint tile, the reflected banks
// (shore_tex), the broken cream foam lip and the depth-based opacity are
// kept. The mirrored sky and clouds follow sky.gdshader, so reflections
// match the dome Godot draws.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D land_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D water_normal_tex : filter_linear_mipmap, repeat_enable;
uniform int water_detail = 1;
// Minimap colors (RGB, sRGB) and terrain height (A: 8 * (y - water + 3)),
// one texel per cell, reversed (shoreHeights in terrain.zig).
uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform float cell_size = 2.0;
// Simulation seconds (camera.details.x). Below 0: Godot's TIME instead.
uniform float seconds = -1.0;
// The sky dome's colors (sky.gdshader). Plain sRGB values, as host.gd
// passes them to the sky; the defaults are the daytime dome.
uniform vec3 top_col = vec3(0.310, 0.478, 0.639);
uniform vec3 mid_col = vec3(0.616, 0.722, 0.784);
uniform vec3 horizon_col = vec3(0.925, 0.863, 0.737);
uniform vec3 cloud_lit = vec3(0.965, 0.918, 0.824);
uniform vec3 cloud_dark = vec3(0.616, 0.604, 0.702);
uniform float cover = 0.4;

varying vec3 wpos;
varying float bed;
// How foul crowded animals have made the lake, 0 to 1.
varying float foul;

void vertex() {
	// terrain.zig: red holds the bed depth below the surface (negative at
	// dry corners, so the edge meets the bank exactly).
	bed = CUSTOM0.r;
	foul = CUSTOM0.g;
	wpos = VERTEX;
}

float hashPoint(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloudNoise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(mix(hashPoint(i), hashPoint(i + vec2(1.0, 0.0)), t.x),
			mix(hashPoint(i + vec2(0.0, 1.0)), hashPoint(i + vec2(1.0, 1.0)), t.x), t.y);
}

// sky.gdshader's dome in the direction `d` (sRGB).
vec3 dome(vec3 d, bool clouds) {
	float up = max(d.y, 0.0);
	float h = pow(up, 0.46);
	vec3 c = mix(horizon_col, mid_col, smoothstep(0.0, 0.34, h));
	c = mix(c, top_col, smoothstep(0.18, 0.88, h));
	if (clouds) {
		vec2 uv = d.xz * (0.15 / (up + 0.16));
		vec2 drift = cloud_offset * 1.4;
		float n = texture(noise_tex, uv + drift).r;
		float lo = 1.0 - cover;
		float cl = smoothstep(lo - 0.08, lo + 0.07, n);
		float above = texture(noise_tex, uv * 0.88 + drift).r;
		float base = max(lo, 0.36);
		float shade = smoothstep(base - 0.02, base + 0.17, above);
		vec3 cc = mix(cloud_lit, cloud_dark, shade * 0.85);
		c = mix(c, cc, cl * smoothstep(0.0, 0.18, d.y));
	}
	return mix(c, horizon_col * 0.72, smoothstep(0.0, 0.25, -d.y));
}

// The nearest banks and canopy, marched through the shore height map.
vec4 reflectedBank(vec2 p, vec3 ray, float taps_f, float ripple) {
	float width = cell_size * float(textureSize(shore_tex, 0).x);
	vec3 rgb = vec3(0.0);
	float occupied = 0.0;
	float t = 1.4 + clamp(ripple, -0.68, 0.68);
	int taps = int(taps_f);
	for (int i = 0; i < taps; ++i) {
		vec2 uv = vec2(1.0) - (p + t * ray.xz) / width;
		if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) break;
		vec4 bank = textureLod(shore_tex, uv, 0.0);
		float excess = bank.a * (255.0 / 8.0) - 3.0 - t * max(0.018, ray.y);
		float hit = smoothstep(0.02, 0.47 + 0.058 * t, excess) * (1.0 - smoothstep(14.0, 49.0, t));
		rgb += (1.0 - occupied) * hit * bank.rgb;
		occupied += (1.0 - occupied) * hit;
		if (occupied > 0.98) break;
		t = t * 1.49 + 1.15;
	}
	return vec4(rgb, occupied);
}

void fragment() {
	vec3 shallows = vec3(95.0, 158.0, 143.0) / 255.0;
	vec3 deep = vec3(30.0, 74.0, 72.0) / 255.0;
	vec3 cream = vec3(239.0, 230.0, 207.0) / 255.0;
	bool detailed = surface_detail > 0.5;
	vec2 p = wpos.xz;
	float depth = max(0.0, bed);
	float d = clamp(depth / 3.0, 0.0, 1.0);
	vec3 v = normalize(CAMERA_POSITION_WORLD - wpos);
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float footprint = max(length(dx), length(dy));
	float bankWidth = min(fwidth(bed), 0.5);
	float waves = 1.0 - smoothstep(0.26, 1.20, footprint);
	float fine = 1.0 - smoothstep(0.06, 0.30, footprint);
	float t_sec = seconds >= 0.0 ? seconds : TIME;
	float clock = t_sec / 4096.0;

	// Two sheets slide past one another, the larger along the wind.
	mat2 wind = mat2(vec2(0.049, -0.029), vec2(0.015, 0.093));
	mat2 crosswind = mat2(vec2(0.15, 0.112), vec2(-0.11, 0.16));
	vec4 primary = textureGrad(land_tex, wind * p + clock * vec2(86.0, 53.0), wind * dx, wind * dy) - 0.5;
	vec4 secondary = textureGrad(land_tex, crosswind * p + clock * vec2(-107.0, 127.0), crosswind * dx, crosswind * dy) - 0.5;
	vec2 slope = (transpose(wind) * primary.rg) / 0.084 + (transpose(crosswind) * secondary.rg) / 0.21;
	float storm = clamp((wind_strength - 1.5) / 2.2, 0.0, 1.0);
	if (water_detail > 0 && detailed && fine > 0.0) {
		// Small capillaries bent by the larger waves.
		vec2 uv = p * vec2(0.29, 0.49) + clock * vec2(219.0, -188.0) + 0.044 * slope;
		vec2 ripple = textureGrad(land_tex, uv, dx * 0.46, dy * 0.46).rg - 0.5;
		slope += ripple * fine * (0.27 + storm * 0.58);
	}
	if (water_detail > 0) {
		// Blend 0.3.1 scrolling normal-map ripples for crisp aqua sun glints.
		vec2 rn = texture(water_normal_tex, p * 0.07 + vec2(t_sec * 0.021, t_sec * 0.013)).xy
				+ texture(water_normal_tex, p * 0.19 + vec2(-t_sec * 0.026, t_sec * 0.031)).xy - 1.0;
		slope = mix(slope, rn * (0.45 + 0.55 * d), 0.35);
	}
	float wash = cloudNoise(p * vec2(0.14, 0.21) + primary.rg * 0.24) - 0.5;
	slope *= (0.36 + 0.35 * d) * (1.0 + 0.40 * wash + 0.48 * storm) * waves;
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 reflection = reflect(-v, n);
	float fresnel = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 4.0);
	float daylight = length(fill_dir);

	// Warm green over the sand shelf, blue teal as the bottom recedes.
	vec3 color = mix(shallows, deep, sqrt(d)) * (1.0 + 0.23 * wash + 0.15 * primary.b);
	// Mud and dung: brown, dull and hard to see through.
	vec3 mud = mix(vec3(80.0, 54.0, 24.0), vec3(52.0, 37.0, 18.0), sqrt(d)) / 255.0;
	color = mix(color, mud * (1.0 + 0.3 * wash), 0.97 * foul);
	vec3 sky = dome(reflection, detailed);
	float mirror = (0.085 + fresnel * 0.58) * (1.0 - 0.6 * foul);
	if (detailed && water_detail >= 2 && v.y < 0.82) {
		vec3 ray = mix(vec3(-v.x, v.y, -v.z), reflection, 0.41);
		vec4 bank = reflectedBank(p, ray, 6.0, 1.43 * primary.g + 1.28 * secondary.r);
		float strength = 1.0 - smoothstep(0.48, 0.82, v.y);
		float occluded = strength * bank.a;
		// The minimap colors are lit paint: show them as shaded banks.
		sky = sky * (1.0 - occluded) + bank.rgb * (0.45 + 0.4 * daylight) * strength;
		mirror += 0.16 * occluded;
	}
	// Crests and ribbons catch a little more of the sky.
	float crest = smoothstep(0.08, 0.32, primary.g + secondary.g * 0.57);
	float skyLight = smoothstep(0.02, 0.48, reflection.y);
	float ribbon = smoothstep(0.30, 0.54, primary.g + secondary.r * 0.68) * smoothstep(0.15, 0.72, 1.0 - v.y);
	float glance = (1.0 - 0.6 * foul) * (0.3 + 0.7 * daylight) * waves * (0.04 + 0.13 * crest * skyLight + 0.34 * ribbon);

	// A broken cream lip and a softer, receding wash.
	float foam = 0.0;
	if (depth < 0.86) {
		float surge = clamp(0.5 + 1.15 * primary.g + 0.71 * secondary.r + wash * 0.72, 0.0, 1.0);
		float lip = 0.085 + 0.21 * surge;
		float edge = 1.0 - smoothstep(0.0, lip + 0.65 * bankWidth, depth);
		foam = edge * (0.46 + 0.45 * smoothstep(0.16, 0.61, surge));
		float line = abs(depth - lip * 1.36);
		foam += (1.0 - smoothstep(0.0, 0.054 + 0.5 * bankWidth, line)) * smoothstep(0.37, 0.79, surge) * waves * 0.51;
		// Mud laps without a clean white lip.
		foam = min(foam, 1.0) * (1.0 - 0.95 * smoothstep(0.0, 0.7, foul));
	}
	// Keep the first meter clear for fish and wading feet; the four-meter
	// rim matches the solid ocean beyond the grid. 0.4.0 used d * d; Godot's
	// sun lights the sandy bed undimmed, so the water closes in sooner.
	float body_cover = mix(0.43, 0.95, smoothstep(0.0, 1.7, depth));
	body_cover = mix(body_cover, 0.96, foul * smoothstep(-0.02, 0.04, depth));
	float opacity = clamp(body_cover + mirror * 0.3 + foam * 0.4, 0.0, 1.0);
	opacity = mix(opacity, 1.0, smoothstep(3.0, 4.0, depth));

	// 0.3.1's water: the mirrored sky is mixed into the albedo and lit with
	// the body, so it takes the sun's color (gold at either end of the day)
	// and stays darker than the sky itself, and the sun's glint (specular)
	// stands out against it. Drawn as unlit emission, the reflection kept
	// the water bright and cool at sunrise and sunset and drowned the glint.
	float reflected = clamp(mirror + glance, 0.0, 1.0) * (1.0 - foam);
	vec3 body = clamp(mix(color, cream, foam), vec3(0.0), vec3(1.0));
	vec3 mirrored = mix(body, clamp(sky, vec3(0.0), vec3(1.0)), reflected);
	vec3 water_albedo = to_output(mirrored) * cloud_factor(p);
	float water_rough = mix(0.32, 0.50, foam);
	ALBEDO = water_albedo;
	EMISSION = sun_emission(water_albedo, water_albedo * hemi(vec3(0.0, 1.0, 0.0)) * 0.6, NORMAL, VIEW, VERTEX, water_rough, 0.0, 0.20,
			wpos, sun_shadow(wpos, vec3(0.0, 1.0, 0.0), VERTEX.z), VIEW_MATRIX);
	ALPHA = opacity;
	ROUGHNESS = water_rough;
	SPECULAR = 0.20;
}
