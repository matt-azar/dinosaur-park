shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	vec3 albedo;
	float alpha;
	vec3 emission;
	float rough;
	float metal;
	vec3 n;
	vec3 to_eye = CAMERA_POSITION_WORLD - wpos;
	if (kind == 2 && dot(to_eye, to_eye) < 1.21 && (int(look.y) & 1024) == 0) {
		float keep = smoothstep(0.24, 1.21, dot(to_eye, to_eye));
		if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= keep) discard;
	}
	vec3 face_normal = (kind == 3 || kind == 6) && !FRONT_FACING ? -NORMAL : NORMAL;
	shade(albedo, alpha, emission, rough, metal, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, face_normal, VERTEX);
	ALBEDO = albedo;
	EMISSION = emission;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.3;
	NORMAL = n;
	ALPHA = cutoff > 0.0 ? alpha : 1.0;
	ALPHA_SCISSOR_THRESHOLD = max(cutoff, 0.001);
}
