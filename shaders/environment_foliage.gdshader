shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_disable;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	{
		vec3 root = MODEL_MATRIX[3].xyz;
		float h = max(VERTEX.y - 0.9, 0.0);
		VERTEX.x += sin(TIME + root.x * 0.21) * h * 0.03 * wind_strength;
		VERTEX.z += cos(TIME * 0.9 + root.z * 0.17) * h * 0.018 * wind_strength;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 leaf = texture(albedo_tex, UV);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	vec3 c = leaf.rgb;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
