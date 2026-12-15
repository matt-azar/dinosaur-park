shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

// Each row holds eight azimuths. Each tree has rows at 0, 37.5 and 75 degrees.
uniform float tree_count;
uniform sampler2D views_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D normals_tex : filter_linear_mipmap, repeat_disable;
varying vec2 frame;
varying vec3 axis_x;
varying vec3 axis_z;
varying vec3 wpos;
varying float stripped;
varying float life;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec2 browsed = tree_state(center.xz);
	stripped = 1.0 - browsed.x;
	life = browsed.y;
	float span = length(MODEL_MATRIX[0].xyz);
	axis_x = MODEL_MATRIX[0].xyz / span;
	axis_z = MODEL_MATRIX[2].xyz / span;
	vec3 to_eye = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : normalize(INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to_eye);
	right = length(right) > 0.001 ? normalize(right) : normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = normalize(cross(to_eye, right));
	float angle = atan(-dot(right, axis_z), dot(right, axis_x));
	float column = mod(floor(angle * 8.0 / TAU + 0.5), 8.0);
	float elevation = clamp(floor(degrees(asin(clamp(to_eye.y, -1.0, 1.0))) / 37.5 + 0.5), 0.0, 2.0);
	frame = vec2(column, round(INSTANCE_CUSTOM.x * (tree_count - 1.0)) * 3.0 + elevation);
	vec3 offset = right * VERTEX.x + up * VERTEX.y;
	wpos = center + offset * span;
	VERTEX = vec3(dot(offset,axis_x),offset.y,dot(offset,axis_z));
}

void fragment() {
	vec2 uv = (frame + UV) / vec2(8.0, tree_count * 3.0);
	vec4 leaf = texture(views_tex, uv);
	vec3 n = texture(normals_tex, uv).rgb * 2.0 - 1.0;
	vec3 normal_world = normalize(axis_x*n.x + vec3(0.0,n.y,0.0) + axis_z*n.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal_world,0.0)).xyz);
	ALPHA = leaf.a;
	// Stripped by browsers (far away: thinner, lower half first).
	bool green = leaf.g > max(leaf.r, leaf.b) + 0.015;
	if (stripped > 0.01 && green) {
		float clump = texture(noise_tex, UV * 3.0 + frame * 0.37).r;
		if (clump < stripped * 1.35 - (1.0 - UV.y) * 0.65) {
			ALPHA = 0.0;
		}
	}
	vec3 c = leaf.rgb;
	// Strained by browsing, or dead of it (Wildlife.life).
	if (life < 0.995) {
		float keep = 1.0;
		c = tree_life_color(c, green, life, keep);
		ALPHA *= keep;
	}
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normal_world);
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
