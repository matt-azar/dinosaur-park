// Water: color from depth (read from a height texture of the terrain), two
// layers of scrolling ripples (a normal map) that catch the sun, the sky and
// its clouds mirrored at grazing angles, and foam along the shore.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D ripple_tex : filter_linear_mipmap, repeat_enable;
uniform float cells = 128.0;
uniform float cell_size = 2.0;
uniform float water_level = 0.0;
uniform float detail = 1.0;
uniform vec3 shallow_col : source_color;
uniform vec3 deep_col : source_color;
uniform vec3 sky_col : source_color = vec3(0.6, 0.75, 0.9);
uniform vec3 cloud_col : source_color = vec3(0.95, 0.96, 0.98);
uniform vec3 foam_col : source_color;
uniform float cloud_cover = 0.4;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float ground(vec2 xz) {
	vec2 uv = (xz / cell_size + 0.5) / (cells + 1.0);
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return -8.0;
	}
	return texture(height_tex, uv).r;
}

void fragment() {
	vec2 p = wpos.xz;
	float depth = water_level - ground(p);
	// No water surface under the land (a dome's tunnel runs below sea level).
	if (depth < -0.6) {
		discard;
	}
	float d = clamp(depth / 3.0, 0.0, 1.0);
	vec3 col = mix(shallow_col, deep_col, sqrt(d));
	float t = TIME;
	// Ripples: two layers sliding across each other.
	vec2 r = texture(ripple_tex, p * 0.07 + vec2(t * 0.021, t * 0.013)).xy
			+ texture(ripple_tex, p * 0.19 + vec2(-t * 0.026, t * 0.031)).xy - 1.0;
	// Calmer in the shallows.
	r *= 0.30 + 0.45 * d;
	vec3 nw = normalize(vec3(r.x, 1.0, r.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
	float fres = pow(1.0 - clamp(dot(nw, view_w), 0.0, 1.0), 4.0);
	// The mirrored sky, with clouds where the reflected ray meets the cloud layer.
	vec3 refl = reflect(-view_w, nw);
	vec3 sky = sky_col;
	if (detail > 0.5) {
		vec2 cuv = (p + refl.xz / max(refl.y, 0.08) * 300.0) * 0.0006 + cloud_offset * 2.0;
		float cl = smoothstep(1.0 - cloud_cover - 0.12, 1.0 - cloud_cover + 0.18, texture(noise_tex, cuv).r);
		sky = mix(sky, cloud_col, cl * 0.8);
	}
	float mirror = clamp(0.05 + fres * 0.5, 0.0, 1.0);
	col = mix(col, sky, mirror);
	float foam = 0.0;
	if (detail > 0.5) {
		float edge = 1.0 - smoothstep(0.0, 0.22, depth);
		float nz = texture(noise_tex, p * 0.09 + vec2(t * 0.02, t * 0.012)).r * 0.6
				+ texture(noise_tex, p * 0.31 - vec2(t * 0.025, 0.0)).r * 0.4;
		foam = edge * smoothstep(0.5, 0.72, nz + edge * 0.3) * 0.8;
	}
	ALBEDO = mix(col, foam_col, foam) * cloud_factor(p);
	EMISSION = ALBEDO * hemi(vec3(0.0, 1.0, 0.0)) * 0.6;
	// Let fish show near the bank while keeping the same base opacity at 3 m.
	ALPHA = clamp(mix(0.43, 0.95, d * d) + mirror * 0.3 + foam * 0.4, 0.0, 1.0);
	ROUGHNESS = mix(0.34, 0.5, foam);
	SPECULAR = 0.2;
}
