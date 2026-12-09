shader_type spatial;
render_mode cull_disabled;
// Vultures at a carcass (Livestock): one MultiMesh. The mesh glides with its
// wings out flat along X; UV2.x says how far out along a wing a vertex is.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	float beat = sin(TIME * 2.6 + float(INSTANCE_ID) * 1.7);
	VERTEX.y += beat * UV2.x * UV2.x * 0.32;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
