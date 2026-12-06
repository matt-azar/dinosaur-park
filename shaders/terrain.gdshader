// Terrain: flat-shaded vertex colours, broken up with soft world-space noise
// so big grass areas don't look like flat paint, wet sand at the shore, and
// cloud shadows.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform float water_level = 0.0;
uniform float detail = 1.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = srgb_to_lin(COLOR.rgb);
	vec2 p = wpos.xz;
	float n = vnoise(p * 0.045) * 0.6 + vnoise(p * 0.19 + 3.0) * 0.4;
	c *= mix(1.0, 0.84 + 0.32 * n, detail);
	// Slight warm/cool shift across the land.
	float hue = vnoise(p * 0.012 + 11.0);
	c *= mix(vec3(1.0), mix(vec3(1.05, 1.0, 0.9), vec3(0.95, 1.02, 0.97), hue), detail);
	// Wet, darker ground just above the water line.
	float wet = 1.0 - smoothstep(water_level, water_level + 0.35, wpos.y);
	c *= 1.0 - 0.28 * wet;
	ALBEDO = c * cloud_factor(p);
	ROUGHNESS = mix(0.95, 0.5, wet);
	SPECULAR = 0.12;
}
