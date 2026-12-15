shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_disable;

varying vec3 wpos;
varying vec3 wnrm;
// Browsed (Wildlife.browse): how much of the tree is stripped, and how high
// up the tree this point is (0 at the root, 1 at about 6 m).
varying float stripped;
varying float life;
varying float up;

void vertex() {
	{
		vec3 root = MODEL_MATRIX[3].xyz;
		float h = max(VERTEX.y - 0.9, 0.0);
		VERTEX.x += sin(TIME + root.x * 0.21) * h * 0.03 * wind_strength;
		VERTEX.z += cos(TIME * 0.9 + root.z * 0.17) * h * 0.018 * wind_strength;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec2 browsed = tree_state(MODEL_MATRIX[3].xz);
	stripped = 1.0 - browsed.x;
	life = browsed.y;
	up = clamp(VERTEX.y / 6.0, 0.0, 1.0);
}

void fragment() {
	vec4 leaf = texture(albedo_tex, UV);
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	vec3 c = leaf.rgb;
	// A stripped tree loses its leaves from below first, in clumps, and
	// what is left is duller. The bark (not green) stays.
	bool green = c.g > max(c.r, c.b) + 0.01;
	ALPHA = tree_alpha(leaf, green, VERTEX, FRAGCOORD.xy);
	if (stripped > 0.01 && green) {
		float clump = texture(noise_tex, wpos.xz * 0.9 + vec2(wpos.y * 0.7, 0.0)).r;
		if (clump < stripped * 1.35 - up * 0.65) {
			ALPHA = 0.0;
		}
		c = mix(c, c * vec3(1.05, 0.92, 0.7), stripped * 0.6);
	}
	// Strained by browsing, or dead of it (Wildlife.life).
	if (life < 0.995) {
		float keep = 1.0;
		c = tree_life_color(c, green, life, keep);
		ALPHA *= keep;
	}
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
