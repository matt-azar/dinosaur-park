// Placeholder: replaced by the port of water.glsl.
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;
#include "res://shaders/common.gdshaderinc"
void fragment() {
	ALBEDO = srgb_to_lin(vec3(0.20, 0.36, 0.40));
	EMISSION = ALBEDO * amb_sky;
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
	ALPHA = 0.85;
}
