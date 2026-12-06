// Trees: the shared look plus a gentle sway that grows with height and wind.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

varying vec3 wpos;

void vertex() {
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h = max(VERTEX.y - 0.9, 0.0);
	float t = TIME;
	float s = sin(t * 1.1 + root.x * 0.13 + root.z * 0.09) * 0.6 + sin(t * 2.6 + root.x * 0.31 + root.z * 0.2) * 0.25;
	VERTEX.x += s * h * 0.03 * wind_strength;
	VERTEX.z += cos(t * 0.9 + root.z * 0.17) * h * 0.018 * wind_strength;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = srgb_to_lin(COLOR.rgb) * cloud_factor(wpos.xz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
