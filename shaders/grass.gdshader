// Ground clutter (grass tufts, flowers, stones). The vertex colour's alpha
// says how much a vertex sways; clutter shrinks into the ground with distance
// so it never pops.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform float fade_start = 40.0;
uniform float fade_end = 60.0;
varying vec3 wpos;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float k = 1.0 - smoothstep(fade_start, fade_end, distance(w.xz, cam.xz));
	float sway = COLOR.a;
	float t = TIME;
	float s = sin(t * 1.7 + w.x * 0.35 + w.z * 0.21) + 0.5 * sin(t * 3.1 + w.z * 0.5);
	VERTEX.x += s * sway * 0.07 * wind_strength;
	VERTEX.z += cos(t * 1.3 + w.x * 0.27) * sway * 0.05 * wind_strength;
	// Sink the whole tuft (not just squash it) as it fades out.
	VERTEX.y -= (1.0 - k) * 0.8;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = srgb_to_lin(COLOR.rgb) * cloud_factor(wpos.xz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
