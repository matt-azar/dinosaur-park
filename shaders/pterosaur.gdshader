shader_type spatial;
render_mode cull_disabled;
// The Quetzalcoatlus in flight (Dinosaur's flight; tools/environment/vulture.py
// pterosaur): one mesh gliding with its wings out flat along X. UV2.x says how
// far out along a wing a vertex is. `flap` is 0 gliding, 1 beating hard
// (taking off and landing); `phase` keeps two animals out of step.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform float flap = 0.0;
uniform float phase = 0.0;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	float out_k = UV2.x * UV2.x;
	// Slow, deep strokes, and a slight flex in the glide.
	float beat = sin(TIME * mix(0.9, 2.3, flap) + phase);
	VERTEX.y += beat * out_k * mix(0.18, 2.2, flap);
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
