// Glass and soft contact shadows: the transparent pass.
shader_type spatial;
render_mode cull_disabled, depth_draw_never, blend_mix;
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	if (kind == 5) {
		// Soft contact under feet, roots and furniture.
		float fade;
		if (look.x > 0.0) {
			vec2 d = (abs(UV) - 1.0) * look.xy + 0.24;
			fade = 1.0 - smoothstep(0.0, 0.24, length(max(vec2(0.0), d)));
		} else {
			fade = 1.0 - smoothstep(0.0, 1.0, length(UV));
		}
		ALBEDO = to_output(vec3(0.042, 0.055, 0.074));
		EMISSION = ALBEDO * hemi(vec3(0.0, 1.0, 0.0)) * 0.25;
		ALPHA = paint.a * fade * 0.8;
	} else {
		vec3 albedo;
		float alpha;
		vec3 emission;
		float rough;
		float metal;
		float spec;
		vec3 n;
		shade(albedo, alpha, emission, rough, metal, spec, n, UV, VIEW, INV_VIEW_MATRIX, VIEW_MATRIX, NORMAL, VERTEX);
		float fresnel = pow(1.0 - min(1.0, abs(dot(n, VIEW))), 3.0);
		vec3 wn = normalize((INV_VIEW_MATRIX * vec4(n, 0.0)).xyz);
		vec3 r = reflect(-(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, wn);
		ALBEDO = albedo * 0.35;
		EMISSION = emission * 0.35 + amb_sky * (0.25 + 1.3 * smoothstep(-0.25, 0.7, r.y)) * (0.4 + fresnel);
		ROUGHNESS = 0.08;
		SPECULAR = 0.9;
		ALPHA = clamp(alpha * 0.65 + 0.21 * fresnel, 0.0, 1.0);
	}
}
