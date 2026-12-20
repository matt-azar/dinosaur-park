// Cutout / alpha-test model pass: foliage browsing, first-person leaf fade,
// walker arm's-length fade, and onboard utility truck cab window cutout.
shader_type spatial;
render_mode cull_disabled;
#define MODEL_CUTOUT 1
#include "res://shaders/zig_model.gdshaderinc"

float _leaf_hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float _leaf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(
			mix(_leaf_hash(i), _leaf_hash(i + vec2(1.0, 0.0)), t.x),
			mix(_leaf_hash(i + vec2(0.0, 1.0)), _leaf_hash(i + vec2(1.0, 1.0)), t.x),
			t.y);
}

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
	bool caster = sun_caster_pass(CAMERA_VISIBLE_LAYERS);
	if (caster) {
		// The shadow map needs only the cutout's alpha (shade()'s first lines).
		vec4 dye0 = has_albedo ? texture(albedo_tex, UV) : vec4(1.0);
		alpha = dye0.a * paint.a * base_color.a;
	} else {
		vec3 face_normal = (kind == 3 || kind == 6) && !FRONT_FACING ? -NORMAL : NORMAL;
		shade(albedo, alpha, emission, rough, metal, spec, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, face_normal, VERTEX);
	}
	if (kind == 3) {
		vec4 dye = has_albedo ? texture(albedo_tex, UV) : vec4(1.0);
		bool green = dye.g > max(dye.r, dye.b) + 0.01;
		// Browsing mask: stripped leaves disappear lower half first (browse.glsl:18-26).
		if (look.x > 0.01 && green) {
			float up = clamp(mask.y * look.z, 0.0, 1.0);
			if (_leaf_noise(mask.xz * 2.85 + mask.y * vec2(2.2, -1.3)) < look.x * 1.35 - up * 0.65) {
				alpha = 0.0;
			}
		}
		// Dead snag loses green leaves.
		if (look.y > 0.005 && green && (1.0 - smoothstep(0.03, 0.12, 1.0 - look.y)) > 0.5) {
			alpha = 0.0;
		}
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
	if (caster) {
		ALBEDO = sun_caster_albedo(VERTEX);
	} else {
	ALBEDO = albedo;
	EMISSION = sun_emission(albedo, emission, n, VIEW, VERTEX, rough, metal, spec, wpos, sun_shadow(wpos, wnrm, VERTEX.z), VIEW_MATRIX);
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL = n;
	}
}
