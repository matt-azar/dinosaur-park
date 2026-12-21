// Sun shadow caster pass for the ground (--own-shadow, sun_shadow.gd): the
// ground's chunks drawn again on visual layer 20 by caster twins, writing
// only their depth from the cascade camera. The ground layer's vertices are
// not moved by zig_ground.gdshader's vertex() (only blades and stones on
// the cover layer are, and those cast no shadow), so none of it is needed.
shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/common.gdshaderinc"

varying flat float backdrop;

void vertex() {
	// The title stage's backdrop at infinity casts nothing.
	backdrop = CUSTOM0.a == -6.0 ? 1.0 : 0.0;
}

void fragment() {
	if (backdrop > 0.5) {
		discard;
	}
	ALBEDO = sun_caster_albedo(VERTEX);
}
