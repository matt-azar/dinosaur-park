// Ground clutter: grass tufts and flowers are cut-out cards, stones are solid
// (UV2.x is the layer of Tex.foliage). The vertex color is a tint and its
// alpha says how much a vertex sways; clutter sinks into the ground with
// distance so it never pops.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/palette.gdshaderinc"

uniform sampler2DArray foliage_tex : filter_linear_mipmap, repeat_enable;
uniform float fade_start = 40.0;
uniform float fade_end = 60.0;
varying vec3 wpos;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float k = 1.0 - smoothstep(fade_start, fade_end, distance(w.xz, cam.xz));
	float sway = COLOR.a;
	float t = TIME;
	float s = sin(t * 1.7 + w.x * 0.35 + w.z * 0.21) + 0.5 * sin(t * 3.1 + w.z * 0.5);
	VERTEX.x += s * sway * 0.07 * wind_strength;
	VERTEX.z += cos(t * 1.3 + w.x * 0.27) * sway * 0.05 * wind_strength;
	// Sink the whole tuft (not just squash it) as it fades out, and as the
	// grass is grazed down (only what sways: stones stay).
	float grazed = sway > 0.001 ? 1.0 - grass_left(w.xz) : 0.0;
	VERTEX.y -= (1.0 - k) * 0.9 + grazed * 0.75;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(foliage_tex, vec3(UV, floor(UV2.x + 0.5)));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	// Both sides of a tuft follow the lawn. Keep the original stone normals.
	float tuft = 1.0 - step(0.5, UV2.x);
	vec3 up = VIEW_MATRIX[1].xyz;
	NORMAL = mix(FRONT_FACING ? NORMAL : -NORMAL, up, tuft);
	// Let the base merge into the lawn, keeping the painted folds at the tips.
	vec3 blade = mix(t.rgb, grass_leaf, smoothstep(0.45, 1.0, UV.y));
	vec3 c = grass_color(blade, fract(wpos.x * 0.013 + wpos.z * 0.017), 0.0);
	ALBEDO = tex_to_lin(mix(t.rgb, c, tuft)) * COLOR.rgb * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(vec3(0.0, 1.0, 0.0));
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
