// Dinosaur hide: the painted vertex colours, broken up by a scale texture
// with a bump map, a soft sheen, and a faint rim of sky light.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D scale_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D scale_normal : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = srgb_to_lin(COLOR.rgb);
	float rough = 0.7;
	if (surface_detail > 0.5) {
		float d = texture(scale_tex, UV).r;
		float blotch = texture(noise_tex, UV * 0.11).r;
		c *= d * 2.0 * (0.82 + 0.36 * blotch);
		NORMAL_MAP = texture(scale_normal, UV).rgb;
		NORMAL_MAP_DEPTH = 0.9;
		rough = 0.5 + (0.5 - d) * 0.5;
	}
	float cf = cloud_factor(wpos.xz);
	vec3 n = normalize(wnrm);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * cf;
	EMISSION = ALBEDO * hemi(n) + amb_sky * rim * 0.22 * (0.5 + 0.5 * n.y);
	ROUGHNESS = rough;
	SPECULAR = 0.45;
}
