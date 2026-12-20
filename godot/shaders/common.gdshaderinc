// Shared helpers for the game's shaders. The global uniforms are declared in
// project.godot ([shader_globals]) and driven by main.gd each frame.
global uniform float wind_strength;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;
// Ambient light: from the sky above and bounced off the ground below (linear).
global uniform vec3 amb_sky;
global uniform vec3 amb_ground;
// Horizontal direction away from the sun: sunlight bounced back off the land
// softly lights the sides of things that face away from it.
global uniform vec3 fill_dir;
// 0 = plain surfaces (Low preset), 1 = detail textures and bump maps.
global uniform float surface_detail;
// 0..1: how far into the dry season the grass has browned (Season.dryness, parks and reserves).
global uniform float dry_season;

#include "res://shaders/sun.gdshaderinc"

// Overgrazing (GrazeMarks): grass left per pasture patch and leaves left per
// tree cell, 1 untouched. graze_world is the map's width in meters, 0 = none.
// Note: Zig's pasture texture (src/presentation/wild_cover.zig) is RG8 with
// r = eaten (0 untouched, 1 bare) and g = cut (0 unmown, 1 mown), matching
// `worn` in src/viewer/shaders/park.vert:62,69,118.
global uniform float graze_world;
global uniform sampler2D graze_tex;
global uniform sampler2D browse_tex;

// Pasture state at a place on the ground: r = eaten (0 untouched, 1 bare),
// g = cut (0 unmown, 1 mown).
vec2 pasture_at(vec2 xz) {
	if (graze_world <= 0.0) {
		return vec2(0.0);
	}
	return textureLod(graze_tex, xz / graze_world, 0.0).rg;
}

// Grass left at a place on the ground, 0..1 (smooth across patches).
float grass_left(vec2 xz) {
	if (graze_world <= 0.0) {
		return 1.0;
	}
	return 1.0 - textureLod(graze_tex, xz / graze_world, 0.0).r;
}

// The tree standing at `xz` (its root) as browsing has left it: x the leaves
// left 0..1 (Wildlife.browse), y its life (Wildlife.life: 1 healthy, lower as
// browsing strains it, 0 a dead snag).
vec2 tree_state(vec2 xz) {
	if (graze_world <= 0.0) {
		return vec2(1.0);
	}
	// A texel a 2 m cell (Game.CELL).
	float cells = graze_world * 0.5;
	return textureLod(browse_tex, (floor(xz * 0.5) + 0.5) / cells, 0.0).rg;
}

float leaves_left(vec2 xz) {
	return tree_state(xz).x;
}

// Fade only nearby leaves through the existing alpha cutout. A fixed screen
// pattern gives overlapping sprays the same holes, even inside a dense crown.
// View space follows the current pass, so the sun still sees the whole tree.
float tree_alpha(vec4 leaf, bool green, vec3 view_pos, vec2 pixel) {
	float d2 = dot(view_pos, view_pos);
	if (green && d2 < 3.25 * 3.25) {
		float coverage = smoothstep(2.25 * 2.25, 3.25 * 3.25, d2);
		float threshold = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
		if (coverage <= threshold) {
			return 0.0;
		}
	}
	return leaf.a;
}

// A strained tree's leaves (`leaf`: a green texel) dull and yellow; a dead
// one has no green left (`keep` set to 0) and the rest, bark and the olive
// and gray leaves the green test misses, dries to a weathered brown gray.
vec3 tree_life_color(vec3 c, bool leaf, float life, inout float keep) {
	float dead = 1.0 - smoothstep(0.03, 0.12, life);
	if (leaf) {
		keep *= 1.0 - step(0.5, dead);
		return mix(c, c * vec3(1.12, 0.98, 0.55), (1.0 - life) * 0.75);
	}
	float lum = dot(c, vec3(0.3, 0.5, 0.2));
	return mix(c, lum * vec3(0.98, 0.84, 0.66), dead * 0.8);
}

// Grass browned toward straw in the dry season (`k` varies it over the ground).
vec3 season_grass(vec3 c, float k) {
	float lum = dot(c, vec3(0.3, 0.5, 0.2));
	return mix(c, lum * vec3(1.45, 1.12, 0.58), dry_season * mix(0.35, 0.75, k));
}

// Soft tiling noise (Tex.clouds): cloud shadows and large-scale variation.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

// Mesh colors are authored in sRGB; lighting wants linear.
vec3 srgb_to_lin(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

// The same, cheaper: for texture colors, where the small error doesn't show.
vec3 tex_to_lin(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

// In GL Compatibility OUTPUT_IS_SRGB is true even with Filmic tone mapping,
// and textures/colors/attributes arrive unmodified. Convert only when linear.
vec3 to_output(vec3 c) {
	return OUTPUT_IS_SRGB ? c : srgb_to_lin(c);
}

// 1 in sunlight, less under a drifting cloud shadow.
float cloud_factor(vec2 xz) {
	if (cloud_shadow <= 0.001) {
		return 1.0;
	}
	float n = texture(noise_tex, xz * 0.0035 + cloud_offset).r;
	return 1.0 - cloud_shadow * smoothstep(0.5, 0.68, n);
}

// Ambient light on a surface facing `n` (world space): sky light from above,
// warmer bounce light from below. Added as emission; the environment's own
// ambient light is off.
vec3 hemi(vec3 n) {
	return mix(amb_ground, amb_sky, n.y * 0.5 + 0.5) + amb_ground * max(dot(n, fill_dir), 0.0);
}
