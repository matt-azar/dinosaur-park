// The trees of a chunk merged into one mesh (ParkVisuals, 2026-12-13): what
// environment_foliage.gdshader does for one tree of a MultiMesh, for many
// trees at once. Every tree's texture is a layer of one array (LayerStack).
// Each vertex carries its tree in CUSTOM0 (four floats, native/src/tree_kernel.zig):
// the root in the mesh's space (xyz), then the texture's layer, the tree's size
// and its turn as one whole number (w: layer * 2^20 + size in 128ths * 2^12 +
// turn in 4096ths), so the wind sways each tree as it swayed it alone. (Godot
// 4.7's Compatibility renderer passes only the first two of four half floats,
// so the channel is floats and holds what it must in four.)
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2DArray albedo_tex : filter_linear_mipmap, repeat_disable;

varying vec3 wpos;
varying vec3 wnrm;
varying float stripped;
varying float life;
varying float up;
varying flat float layer;

void vertex() {
	vec3 base = CUSTOM0.xyz;
	vec3 root = (MODEL_MATRIX * vec4(base, 1.0)).xyz;
	float packed = CUSTOM0.w;
	float lay = floor(packed / 1048576.0);
	float rest = packed - lay * 1048576.0;
	float size_128 = floor(rest / 4096.0);
	float turn = (rest - size_128 * 4096.0) * (TAU / 4096.0);
	float grow = max(size_128, 1.0) / 128.0;
	// The single tree's sway, in its own space and size, then turned and grown as it was.
	float h = max((VERTEX.y - base.y) / grow - 0.9, 0.0);
	vec2 sway = vec2(sin(TIME + root.x * 0.21) * h * 0.03, cos(TIME * 0.9 + root.z * 0.17) * h * 0.018) * wind_strength * grow;
	float c = cos(turn);
	float s = sin(turn);
	VERTEX.x += sway.x * c + sway.y * s;
	VERTEX.z += -sway.x * s + sway.y * c;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec2 browsed = tree_state(root.xz);
	stripped = 1.0 - browsed.x;
	life = browsed.y;
	up = clamp((VERTEX.y - base.y) / grow / 6.0, 0.0, 1.0);
	layer = lay;
}

void fragment() {
	vec4 leaf = texture(albedo_tex, vec3(UV, layer));
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	vec3 c = leaf.rgb;
	// A stripped tree loses its leaves from below first, in clumps, and
	// what is left is duller. The bark (not green) stays.
	bool green = c.g > max(c.r, c.b) + 0.01;
	ALPHA = tree_alpha(leaf, green, VERTEX, FRAGCOORD.xy);
	if (stripped > 0.01 && green) {
		float clump = texture(noise_tex, wpos.xz * 0.9 + vec2(wpos.y * 0.7, 0.0)).r;
		if (clump < stripped * 1.35 - up * 0.65) {
			ALPHA = 0.0;
		}
		c = mix(c, c * vec3(1.05, 0.92, 0.7), stripped * 0.6);
	}
	// Strained by browsing, or dead of it (Wildlife.life).
	if (life < 0.995) {
		float keep = 1.0;
		c = tree_life_color(c, green, life, keep);
		ALPHA *= keep;
	}
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
