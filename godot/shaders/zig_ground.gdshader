// Placeholder: replaced by the port of ground.glsl.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"
uniform sampler2D land_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;
varying vec4 raw;
varying vec3 wpos;
void vertex() {
	raw = CUSTOM0;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 c = raw.a >= 0.0 && raw.a <= 1.0 ? raw.rgb : vec3(0.36, 0.42, 0.22);
	c = srgb_to_lin(clamp(c, 0.0, 1.0));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ALBEDO = c * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(n);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
