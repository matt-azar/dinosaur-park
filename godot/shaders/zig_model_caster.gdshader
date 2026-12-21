// Sun shadow caster pass for models (--own-shadow, sun_shadow.gd): the
// models' own vertex() (pose, skinning, wind), and a fragment that writes
// only the depth from the cascade camera. Drawn by separate caster
// instances on visual layer 20, so the cascade passes skip the full shading.
shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/zig_model.gdshaderinc"

void fragment() {
	ALBEDO = sun_caster_albedo(VERTEX);
}
