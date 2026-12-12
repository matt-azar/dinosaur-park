shader_type spatial;
render_mode cull_disabled;
// The mission flag (MissionFlag): the cloth waves along UV.x, the distance
// from the pole; the pole and the cairn have UV.x of 0 and stand still.
#include "res://shaders/common.gdshaderinc"

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 col;

void vertex() {
	float k = UV.x;
	col = srgb_to_lin(COLOR.rgb);
	float t = TIME * 3.2 - k * 5.0;
	VERTEX.z += sin(t) * 0.22 * k * (0.6 + 0.4 * wind_strength);
	VERTEX.y += sin(t * 0.7 + 1.3) * 0.05 * k;
	NORMAL = normalize(NORMAL + vec3(0.0, 0.0, -cos(t) * 0.6 * k));
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = normalize(wnrm);
	// With cull_disabled the engine flips NORMAL on back faces: put it back, so
	// both sides of the cloth are lit by the mesh's own normal.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 c = col;
	ALBEDO = c * cloud_factor(wpos.xz);
	// The cloth glows a little so it reads from far off and at dusk.
	// A prototype marker: lit well whatever the sun does, the cloth most of all.
	EMISSION = c * (hemi(n) + 0.3 + 0.25 * UV.y);
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
}
