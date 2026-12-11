shader_type spatial;
// The owner's rifle (Rifle), axe (Axe) and campfire (Campfire): one small textured mesh, in his hands or in
// front of his own view. Steel and walnut: a little shine, no bump.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform float shade = 1.0;   // the campfire's stones and ash came out too pale in the sun
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * shade;
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.55;
	SPECULAR = 0.35;
}
