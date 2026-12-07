// Birds: wing tips (vertex colour alpha < 1 marks a wing) flap up and down.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

void vertex() {
	float wing = 1.0 - COLOR.a;
	float ph = float(INSTANCE_ID) * 1.7;
	VERTEX.y += sin(TIME * 9.0 + ph) * abs(VERTEX.x) * 0.6 * wing;
}

void fragment() {
	ALBEDO = srgb_to_lin(COLOR.rgb);
	EMISSION = ALBEDO * hemi(vec3(0.0, 1.0, 0.0));
	ROUGHNESS = 0.9;
}
