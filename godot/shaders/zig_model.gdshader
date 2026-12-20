// Opaque model pass (no ALPHA or ALPHA_SCISSOR_THRESHOLD writes for early-Z).
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	if (sun_caster_pass(CAMERA_VISIBLE_LAYERS)) {
		ALBEDO = sun_caster_albedo(VERTEX);
	} else {
	vec3 albedo;
	float alpha;
	vec3 emission;
	float rough;
	float metal;
	float spec;
	vec3 n;
	vec3 face_normal = (kind == 3 || kind == 6) && !FRONT_FACING ? -NORMAL : NORMAL;
	shade(albedo, alpha, emission, rough, metal, spec, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, face_normal, VERTEX);
	ALBEDO = albedo;
	EMISSION = sun_emission(albedo, emission, n, VIEW, VERTEX, rough, metal, spec, wpos, sun_shadow(wpos, wnrm, VERTEX.z), VIEW_MATRIX);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL = n;
	}
}
