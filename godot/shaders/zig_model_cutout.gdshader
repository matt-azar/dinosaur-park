// Cutout / alpha-test model pass: foliage browsing, first-person leaf fade,
// walker arm's-length fade, and onboard utility truck cab window cutout.
shader_type spatial;
render_mode cull_disabled;
#define MODEL_CUTOUT 1
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	vec3 to_eye = CAMERA_POSITION_WORLD - wpos;
	if (kind == 2 && dot(to_eye, to_eye) < 1.21 && (int(look.y) & 1024) == 0) {
		float keep = smoothstep(0.24, 1.21, dot(to_eye, to_eye));
		if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= keep) {
			discard;
		}
	}
	// Open windscreen and side windows on the onboard truck cab (model.frag:90-93).
	if (kind == 7 && mask.y > look.x && mask.y < look.y && mask.z > look.z && mask.z < look.w + 0.16) {
		float pillar = look.w - 0.38 * (mask.y - look.x);
		if (abs(mask.x) < 0.68 || abs(mask.z - pillar) > 0.044) {
			discard;
		}
	}
	vec3 albedo;
	float alpha;
	vec3 emission;
	float rough;
	float metal;
	float spec;
	vec3 n;
	vec3 face_normal = (kind == 3 || kind == 6) && !FRONT_FACING ? -NORMAL : NORMAL;
	shade(albedo, alpha, emission, rough, metal, spec, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, face_normal, VERTEX);
	if (kind == 3) {
		vec4 dye = has_albedo ? texture(albedo_tex, UV) : vec4(1.0);
		bool green = dye.g > max(dye.r, dye.b) + 0.01;
		alpha = leaf_alpha(alpha, green);
		// First-person close leaf fade + look.w foreground fade via screen dither.
		float keep_alpha = tree_alpha(vec4(dye.rgb, alpha), green, VERTEX, FRAGCOORD.xy);
		alpha = keep_alpha;
		if (look.w > 0.0) {
			float threshold = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
			if (threshold < look.w) {
				alpha = 0.0;
			}
		}
	}
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = max(cutoff, 0.001);
	ALBEDO = albedo;
	EMISSION = sun_emission(albedo, emission, n, VIEW, VERTEX, rough, metal, spec, wpos, sun_shadow(wpos, wnrm, VERTEX.z), VIEW_MATRIX);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL = n;
}
