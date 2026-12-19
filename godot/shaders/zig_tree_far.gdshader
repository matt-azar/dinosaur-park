// Billboarded far ordinary trees, ported from 0.3.1 (0ac406c5:shaders/tree.gdshader).
// Atlas layout (assets/environment/forest_views.png & forest_normals.jpg):
//   1024 x 4224, 8 azimuth columns x 33 rows (11 trees x 3 pitches: 0, 37.5, 75 deg).
//   Row = tree_index * 3 + elevation.
//   tree_index order (0ac406c5:tools/landscape/forest.py KEYS):
//     0 conifer_a, 1 conifer_c, 2 conifer_b,
//     3 cycad_a,   4 cycad_b,
//     5 broadleaf_a, 6 broadleaf_c, 7 broadleaf_b,
//     8 giant_a,   9 giant_c,   10 giant_b
// far_tree_tex is RGBAF, width 1024 (512 trees per row, 2 texels per tree):
//   texel 2*i   = (tree_index, variant_flags, sway_phase, height_m)
//   texel 2*i+1 = (tint.r, tint.g, tint.b, alpha)
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform float tree_count = 11.0;
uniform sampler2D views_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D normals_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D far_tree_tex : filter_nearest, repeat_disable;
uniform vec3 sun_dir = vec3(0.4, 0.8, 0.4);
uniform vec3 sun_color = vec3(1.0, 0.94, 0.85);
uniform vec3 ambient_top = vec3(0.55, 0.62, 0.78);
uniform vec3 ambient_bot = vec3(0.45, 0.40, 0.32);
uniform float night_amt = 0.0;
uniform float wind_time = 0.0;

varying vec2 frame;
varying vec3 axis_x;
varying vec3 axis_z;
varying vec3 wpos;
varying float stripped;
varying float life;
varying flat vec4 tree_tint;

void vertex() {
	int tx = (INSTANCE_ID % 512) * 2;
	int ty = INSTANCE_ID / 512;
	vec4 meta = texelFetch(far_tree_tex, ivec2(tx, ty), 0);
	tree_tint = texelFetch(far_tree_tex, ivec2(tx + 1, ty), 0);
	float tree_index = clamp(floor(meta.x + 0.5), 0.0, max(0.0, tree_count - 1.0));
	float sway_phase = meta.z;
	float height_m = max(meta.w, 0.0);

	vec3 center = MODEL_MATRIX[3].xyz;
	vec2 browsed = tree_state(center.xz);
	stripped = 1.0 - browsed.x;
	life = browsed.y;
	float span = max(length(MODEL_MATRIX[0].xyz), 0.001);
	axis_x = MODEL_MATRIX[0].xyz / span;
	axis_z = MODEL_MATRIX[2].xyz / span;
	vec3 to_eye = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : normalize(INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to_eye);
	right = length(right) > 0.001 ? normalize(right) : normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = normalize(cross(to_eye, right));
	float angle = atan(-dot(right, axis_z), dot(right, axis_x));
	float column = mod(floor(angle * 8.0 / TAU + 0.5), 8.0);
	float elevation = clamp(floor(degrees(asin(clamp(to_eye.y, -1.0, 1.0))) / 37.5 + 0.5), 0.0, 2.0);
	frame = vec2(column, tree_index * 3.0 + elevation);
	// Gentle crown sway scaled by upper half of the billboard and wind_strength.
	float crown = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	float sway = sin(wind_time * 1.15 + sway_phase) * 0.015 * wind_strength * crown * crown * (height_m > 0.0 ? clamp(height_m / 12.0, 0.4, 1.6) : 1.0);
	vec3 offset = right * (VERTEX.x + sway) + up * VERTEX.y;
	wpos = center + offset * span;
	VERTEX = vec3(dot(offset, axis_x), offset.y, dot(offset, axis_z));
}

void fragment() {
	vec2 uv = (frame + UV) / vec2(8.0, tree_count * 3.0);
	vec4 leaf = texture(views_tex, uv);
	vec3 n = texture(normals_tex, uv).rgb * 2.0 - 1.0;
	vec3 normal_world = normalize(axis_x * n.x + vec3(0.0, n.y, 0.0) + axis_z * n.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal_world, 0.0)).xyz);
	float alpha = leaf.a * (tree_tint.a > 0.0 ? tree_tint.a : 1.0);
	bool green = leaf.g > max(leaf.r, leaf.b) + 0.015;
	if (stripped > 0.01 && green) {
		float clump = texture(noise_tex, UV * 3.0 + frame * 0.37).r;
		if (clump < stripped * 1.35 - (1.0 - UV.y) * 0.65) {
			alpha = 0.0;
		}
	}
	vec3 tint_rgb = dot(tree_tint.rgb, tree_tint.rgb) > 0.0001 ? tree_tint.rgb : vec3(1.0);
	vec3 c = leaf.rgb * tint_rgb;
	if (life < 0.995) {
		float keep = 1.0;
		c = tree_life_color(c, green, life, keep);
		alpha *= keep;
	}
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALBEDO = to_output(clamp(c, vec3(0.0), vec3(1.6))) * cloud_factor(wpos.xz);
	// Use common hemi() driven by host.gd; fall back smoothly at night without double-dimming.
	EMISSION = ALBEDO * hemi(normal_world);
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
