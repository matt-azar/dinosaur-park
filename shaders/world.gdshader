// The shared vertex-colour material for buildings, dinosaurs, fences, guests.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = srgb_to_lin(COLOR.rgb) * cloud_factor(wpos.xz);
	ROUGHNESS = 0.82;
	SPECULAR = 0.3;
}
