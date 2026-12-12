shader_type spatial;
// Fruit on the trees that bear forage (ForageMarks) and other small plain
// things: the instance or vertex color, lit by the sun and by the shared
// ambient (the environment's own ambient light is off, so without `hemi` a
// fruit in the shade drew as a black dot, 2026-12-12).
#include "res://shaders/common.gdshaderinc"

varying vec3 wnrm;
varying vec3 wpos;
varying vec3 col;

void vertex() {
	col = srgb_to_lin(COLOR.rgb);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	ALBEDO = col * cloud_factor(wpos.xz);
	EMISSION = col * hemi(normalize(wnrm));
	ROUGHNESS = 0.55;
	SPECULAR = 0.2;
}
