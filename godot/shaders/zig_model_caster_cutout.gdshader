// Sun shadow caster pass for cutout models (leaf cards): depth where the
// cutout's alpha passes, as zig_model_caster.gdshader. Leaves keep their
// browsing and dying; the camera-based leaf fades are left out.
shader_type spatial;
render_mode cull_disabled, unshaded;
#define MODEL_CUTOUT 1
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	vec4 dye = has_albedo ? (kind == 3 ? tree_dye(UV) : texture(albedo_tex, UV)) : vec4(1.0);
	float alpha = dye.a * paint.a * base_color.a;
	if (kind == 3) {
		alpha = leaf_alpha(alpha, dye.g > max(dye.r, dye.b) + 0.01);
	}
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = max(cutoff, 0.001);
	ALBEDO = sun_caster_albedo(VERTEX);
}
