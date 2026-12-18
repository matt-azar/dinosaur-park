shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	vec3 albedo;
	float alpha;
	vec3 emission;
	float rough;
	float metal;
	vec3 n;
	shade(albedo, alpha, emission, rough, metal, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, NORMAL, VERTEX);
	ALBEDO = albedo;
	EMISSION = emission;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.3;
	NORMAL = n;
	ALPHA = cutoff > 0.0 ? alpha : 1.0;
	ALPHA_SCISSOR_THRESHOLD = max(cutoff, 0.001);
}
