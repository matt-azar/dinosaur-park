shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/zig_model.gdshaderinc"
uniform int debug_view = 0;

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
	if (debug_view == 1) { ALBEDO = vec3(0.0); EMISSION = texture(albedo_tex, UV).rgb; }
	if (debug_view == 2) { ALBEDO = vec3(0.0); EMISSION = lin(paint.rgb); }
	if (debug_view == 4) { ALBEDO = vec3(0.0); EMISSION = dbg.xyz; }
	if (debug_view == 3) { ALBEDO = vec3(0.0); EMISSION = vec3(fract(UV), 0.0); }
}
