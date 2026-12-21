// Far ordinary trees as octahedral impostors (2026-12-20, item-183; replaces the
// 8 x 3 view billboards ported from 0.3.1).
// Atlas (assets/environment/forest_views.png albedo + cover, forest_normals.jpg
// object-space normals), baked by tools/landscape/forest.py:
//   each tree is a GRID x GRID block of views from the upper hemisphere, placed by
//   the hemi-octahedral map; blocks sit COLS to a row in tree_index order
//   (policy.tree_keys): 0 conifer_a, 1 conifer_c, 2 conifer_b, 3 cycad_a,
//   4 cycad_b, 5 broadleaf_a, 6 broadleaf_b, 7 giant_a, 8 giant_c, 9 giant_b
//   (the weeping willow, broadleaf_c, was removed on 2026-12-20).
// The quad faces the camera. Each fragment casts its view ray onto the plane of
// the four nearest baked views and blends them, so the tree turns and tilts
// smoothly from the ground to straight overhead.
// far_tree_tex is RGBAF, width 1024 (512 trees per row, 2 texels per tree):
//   texel 2*i   = (tree_index, browse, sway_phase, height_m), browse =
//     round(stripped * 255) + 256 * round(strain * 255) (ParkHost.farTreeData)
//   texel 2*i+1 = (tint.r, tint.g, tint.b, alpha)
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

const float GRID = 6.0;
const float COLS = 4.0;
uniform float tree_count = 10.0;
uniform sampler2D views_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D normals_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D far_tree_tex : filter_nearest, repeat_disable;
uniform vec3 sun_dir = vec3(0.4, 0.8, 0.4);
uniform vec3 sun_color = vec3(1.0, 0.94, 0.85);
uniform vec3 ambient_top = vec3(0.55, 0.62, 0.78);
uniform vec3 ambient_bot = vec3(0.45, 0.40, 0.32);
uniform float night_amt = 0.0;
uniform float wind_time = 0.0;
// 4: blend the four nearest baked views (High and up). 1: one view a pixel,
// picked from the same four by their weights against a screen dither, a
// quarter of the texture reads (Low and Medium; on Matt's Intel UHD laptop the
// four-view blend cost 12 ms a frame in the map view, 2026-12-20).
uniform int views = 4;

varying vec3 center;
varying vec3 axis_x;
varying vec3 axis_z;
varying vec3 wpos;
varying float span;
varying float stripped;
varying float life;
varying flat vec4 tree_tint;
varying flat vec2 block;
varying flat vec2 cell;
varying flat vec2 blend;

// Hemi-octahedral grid position (0..GRID-1) of a direction in the tree's frame.
vec2 hemi_oct(vec3 d) {
	d.y = max(d.y, 0.0);
	d /= abs(d.x) + abs(d.y) + abs(d.z);
	return (vec2(d.x + d.z, d.x - d.z) * 0.5 + 0.5) * (GRID - 1.0);
}

// Direction of the baked view at a grid point (forest.py frame_dir).
vec3 frame_dir(vec2 g) {
	vec2 o = g / (GRID - 1.0) * 2.0 - 1.0;
	float ox = (o.x + o.y) * 0.5;
	float oz = (o.x - o.y) * 0.5;
	return normalize(vec3(ox, 1.0 - abs(ox) - abs(oz), oz));
}

void vertex() {
	int tx = (INSTANCE_ID % 512) * 2;
	int ty = INSTANCE_ID / 512;
	vec4 meta = texelFetch(far_tree_tex, ivec2(tx, ty), 0);
	tree_tint = texelFetch(far_tree_tex, ivec2(tx + 1, ty), 0);
	float tree_index = clamp(floor(meta.x + 0.5), 0.0, max(0.0, tree_count - 1.0));
	float sway_phase = meta.z;
	float height_m = max(meta.w, 0.0);

	center = MODEL_MATRIX[3].xyz;
	// Browsing and dying come with the tree (the near tree's look.x, look.y),
	// not from a map texture.
	float browse = max(meta.y, 0.0);
	float strain = floor(browse / 256.0 + 0.001);
	stripped = (browse - strain * 256.0) / 255.0;
	life = 1.0 - strain / 255.0;
	span = max(length(MODEL_MATRIX[0].xyz), 0.001);
	axis_x = MODEL_MATRIX[0].xyz / span;
	axis_z = MODEL_MATRIX[2].xyz / span;
	vec3 to_eye = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : normalize(INV_VIEW_MATRIX[3].xyz - center);
	vec3 right = cross(vec3(0.0, 1.0, 0.0), to_eye);
	right = length(right) > 0.001 ? normalize(right) : normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 up = normalize(cross(to_eye, right));
	vec3 local_eye = vec3(dot(to_eye, axis_x), to_eye.y, dot(to_eye, axis_z));
	vec2 g = hemi_oct(local_eye);
	cell = clamp(floor(g), vec2(0.0), vec2(GRID - 2.0));
	blend = clamp(g - cell, vec2(0.0), vec2(1.0));
	block = vec2(mod(tree_index, COLS), floor(tree_index / COLS));
	// Gentle crown sway scaled by upper half of the billboard and wind_strength.
	float crown = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	float sway = sin(wind_time * 1.15 + sway_phase) * 0.015 * wind_strength * crown * crown * (height_m > 0.0 ? clamp(height_m / 12.0, 0.4, 1.6) : 1.0);
	// A little larger than the tree's box so the cast views are not clipped
	// when the camera looks across the plane of a neighboring view.
	vec3 offset = (right * (VERTEX.x + sway) + up * VERTEX.y) * 1.08;
	wpos = center + offset * span;
	VERTEX = vec3(dot(offset, axis_x), offset.y, dot(offset, axis_z));
}

// Where the view ray meets the plane of the baked view at grid point g (0..1
// across the tree's tile).
vec2 view_uv(vec2 g, vec3 ro, vec3 rd) {
	vec3 d = frame_dir(g);
	vec3 r = cross(vec3(0.0, 1.0, 0.0), d);
	r = length(r) < 1.0e-4 ? vec3(1.0, 0.0, 0.0) : normalize(r);
	vec3 u = cross(d, r);
	float den = dot(rd, d);
	float t = abs(den) > 1.0e-4 ? -dot(ro, d) / den : 0.0;
	vec3 p = ro + rd * t;
	return vec2(0.5 + dot(p, r) / span, 0.5 - dot(p, u) / span);
}

// One baked view: where the view ray meets that view's plane, in atlas space.
// grad_uv > 0.5 takes the texture gradients from gx, gy (the one-view path,
// whose neighboring pixels may read different views) instead of from uv.
void sample_view(vec2 g, vec3 ro, vec3 rd, float w, float grad_uv, vec2 gx, vec2 gy, inout vec4 color, inout vec3 normal, inout float total) {
	vec2 uv = view_uv(g, ro, rd);
	vec2 atlas_scale = 1.0 / vec2(COLS * GRID, ceil(tree_count / COLS) * GRID);
	vec2 at = (block * GRID + g + clamp(uv, vec2(0.0), vec2(1.0))) * atlas_scale;
	vec2 dx = (grad_uv > 0.5 ? gx : dFdx(uv)) * atlas_scale;
	vec2 dy = (grad_uv > 0.5 ? gy : dFdy(uv)) * atlas_scale;
	vec4 c = textureGrad(views_tex, at, dx, dy);
	// Mipmaps average a crown's gaps into its leaves. Keep the cover as it shrinks.
	vec2 size = vec2(textureSize(views_tex, 0));
	float lod = max(0.0, 0.5 * log2(max(dot(dx * size, dx * size), dot(dy * size, dy * size))));
	c.a = min(1.0, c.a * (1.0 + lod * 0.3));
	vec3 n = textureGrad(normals_tex, at, dx, dy).rgb * 2.0 - 1.0;
	bool inside = all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)));
	c.a = inside ? c.a : 0.0;
	color += vec4(c.rgb * c.a, c.a) * w;
	normal += n * c.a * w;
	total += w;
}

void fragment() {
	vec3 eye = PROJECTION_MATRIX[3][3] > 0.5 ? wpos + INV_VIEW_MATRIX[2].xyz * 1000.0 : CAMERA_POSITION_WORLD;
	vec3 ray = normalize(wpos - eye);
	vec3 rel = eye - center;
	vec3 ro = vec3(dot(rel, axis_x), rel.y, dot(rel, axis_z));
	vec3 rd = vec3(dot(ray, axis_x), ray.y, dot(ray, axis_z));
	vec4 acc = vec4(0.0);
	vec3 nacc = vec3(0.0);
	float total = 0.0;
	if (views >= 4) {
		sample_view(cell, ro, rd, (1.0 - blend.x) * (1.0 - blend.y), 0.0, vec2(0.0), vec2(0.0), acc, nacc, total);
		sample_view(cell + vec2(1.0, 0.0), ro, rd, blend.x * (1.0 - blend.y), 0.0, vec2(0.0), vec2(0.0), acc, nacc, total);
		sample_view(cell + vec2(0.0, 1.0), ro, rd, (1.0 - blend.x) * blend.y, 0.0, vec2(0.0), vec2(0.0), acc, nacc, total);
		sample_view(cell + vec2(1.0, 1.0), ro, rd, blend.x * blend.y, 0.0, vec2(0.0), vec2(0.0), acc, nacc, total);
	} else {
		// Interleaved gradient noise: a steady per-pixel threshold, so a tree
		// between two views shows a fine mix of both instead of snapping.
		// Two independent thresholds, so each view is picked by its bilinear weight.
		float hx = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		float hy = fract(52.9829189 * fract(dot(FRAGCOORD.xy + vec2(5.588, 5.0), vec2(0.06711056, 0.00583715))));
		vec2 pick = vec2(hx < blend.x ? 1.0 : 0.0, hy < blend.y ? 1.0 : 0.0);
		// Gradients from the nearest view, the same for the whole pixel quad:
		// a neighbor on another view's plane would make them jump.
		vec2 steady = view_uv(cell + floor(blend + 0.5), ro, rd);
		// One mip coarser than the four-view blend: on mjapc the sharper reads
		// cost 3 ms of the 7 saved (2026-12-20). Far trees are small on screen.
		sample_view(cell + pick, ro, rd, 1.0, 1.0, 2.0 * dFdx(steady), 2.0 * dFdy(steady), acc, nacc, total);
	}
	vec3 leaf_rgb = acc.rgb / max(acc.a, 1.0e-4);
	float cover = acc.a / max(total, 1.0e-4);
	vec3 n = nacc / max(acc.a, 1.0e-4);
	n = length(n) > 1.0e-3 ? normalize(n) : vec3(0.0, 1.0, 0.0);
	vec3 normal_world = normalize(axis_x * n.x + vec3(0.0, n.y, 0.0) + axis_z * n.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal_world, 0.0)).xyz);
	// Blending views halves the cover where they disagree. Sharpen it back.
	float alpha = clamp((cover - 0.5) * 1.6 + 0.5, 0.0, 1.0) * (tree_tint.a > 0.0 ? tree_tint.a : 1.0);
	bool green = leaf_rgb.g > max(leaf_rgb.r, leaf_rgb.b) + 0.015;
	vec2 face_uv = vec2(dot(wpos - center, axis_x), wpos.y - center.y) / span + 0.5;
	// Sampled outside the per-pixel `green` test: implicit derivatives inside it
	// are undefined, and a cutoff the depth prepass and color pass decide
	// differently leaves holes (see tree_lod in tree_crown.gdshaderinc).
	float clump = texture(noise_tex, face_uv * 3.0 + block * 0.37).r;
	if (stripped > 0.01 && green) {
		if (clump < stripped * 1.35 - face_uv.y * 0.65) {
			alpha = 0.0;
		}
	}
	vec3 tint_rgb = dot(tree_tint.rgb, tree_tint.rgb) > 0.0001 ? tree_tint.rgb : vec3(1.0);
	vec3 c = leaf_rgb * tint_rgb;
	if (life < 0.995) {
		float keep = 1.0;
		c = tree_life_color(c, green, life, keep);
		alpha *= keep;
	}
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	vec3 far_albedo = to_output(clamp(c, vec3(0.0), vec3(1.6))) * cloud_factor(wpos.xz);
	ALBEDO = far_albedo;
	// Far trees lie beyond the shadow's reach: the sun unshadowed (sun.gdshaderinc).
	EMISSION = sun_emission(far_albedo, far_albedo * hemi(normal_world), NORMAL, VIEW, VERTEX, 0.86, 0.0, 0.22, wpos, 1.0, VIEW_MATRIX);
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
