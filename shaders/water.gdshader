// Water: colour from depth (read from a height texture of the terrain),
// animated wave normals for sun glints, a sky reflection at grazing angles
// and foam along the shore.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform float cells = 128.0;
uniform float cell_size = 2.0;
uniform float water_level = 0.0;
uniform float detail = 1.0;
uniform vec3 shallow_col : source_color = vec3(0.16, 0.55, 0.58);
uniform vec3 deep_col : source_color = vec3(0.04, 0.2, 0.34);
uniform vec3 sky_col : source_color = vec3(0.6, 0.75, 0.9);
uniform vec3 foam_col : source_color = vec3(0.92, 0.95, 0.95);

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
	float d = clamp(depth / 3.0, 0.0, 1.0);
	vec3 col = mix(shallow_col, deep_col, sqrt(d));
	float t = TIME;
	vec2 g = vec2(0.0);
	g += vec2(0.8, 0.3) * cos(dot(p, vec2(0.8, 0.3)) * 0.9 + t * 1.3) * 0.9;
	g += vec2(-0.4, 0.9) * cos(dot(p, vec2(-0.4, 0.9)) * 1.5 + t * 1.7) * 0.6;
	g += vec2(0.6, -0.7) * cos(dot(p, vec2(0.6, -0.7)) * 2.7 + t * 2.2) * 0.35;
	g += vec2(0.2, 0.95) * cos(dot(p, vec2(0.2, 0.95)) * 5.1 + t * 3.1) * 0.2 * detail;
	vec3 nw = normalize(vec3(-g.x * 0.06, 1.0, -g.y * 0.06));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	col = mix(col, sky_col, fres * 0.45);
	float foam = 0.0;
	if (detail > 0.5) {
		float edge = 1.0 - smoothstep(0.0, 0.3, depth);
		float nz = vnoise(p * 1.1 + vec2(t * 0.35, t * 0.22)) * 0.6 + vnoise(p * 2.7 - vec2(t * 0.3, 0.0)) * 0.4;
		foam = edge * smoothstep(0.6, 0.85, nz + edge * 0.35) * 0.8;
	}
	ALBEDO = mix(col, foam_col, foam) * cloud_factor(p);
	ALPHA = clamp(mix(0.55, 0.93, d) + fres * 0.15 + foam * 0.4, 0.0, 1.0);
	ROUGHNESS = mix(0.06, 0.5, foam);
	SPECULAR = 0.6;
}
