// Chunk-batched understory and rocks. Vertex alpha controls wind sway.
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D ground_details : filter_linear_mipmap, repeat_disable;
uniform float fade_start = 40.0;
uniform float fade_end = 60.0;
varying vec3 wpos;
varying vec3 wnrm;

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
	VERTEX.y -= (1.0 - k) * 0.9;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(ground_details, UV);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	// Both faces of a grass card follow the ground lighting. Rocks keep their mesh normals.
	NORMAL = normalize((VIEW_MATRIX * vec4(wnrm, 0.0)).xyz);
	ALBEDO = tex_to_lin(t.rgb) * COLOR.rgb * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
