shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float park_finish = 0.0;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * COLOR.rgb;
	// A warm mineral white and quiet painted colours across the park buildings.
	float value = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, mix(vec3(value), c, 0.78) * vec3(1.02, 1.0, 0.95), park_finish);
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
