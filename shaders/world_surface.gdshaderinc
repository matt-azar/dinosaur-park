// The body of world.gdshader, shared with world_far.gdshader (which defines
// FAR_PARTS: the plain parts of many far buildings merged into one mesh).
#include "res://shaders/common.gdshaderinc"
#ifdef FAR_PARTS
#include "res://shaders/far_hide.gdshaderinc"
#endif

// Eye-level interiors use display-space vertex albedo on Compatibility.
uniform bool interior = false;
// Under the ground: lit by its lamps, not by the sky (Looks.underground).
uniform bool lamp_lit = false;
uniform bool architecture = false;
uniform sampler2DArray surface_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 lpos;
varying flat vec3 lnrm;
varying vec3 wnrm;
// A merged far mesh holds parts of all three kinds: CUSTOM0.y says which a
// vertex is (0 world, 1 architecture, 2 interior).
#ifdef FAR_PARTS
varying float far_arch;
#define ARCH (far_arch > 0.5)
#define INTERIOR (far_arch > 1.5)
#else
#define ARCH architecture
#define INTERIOR interior
#endif

void vertex() {
#ifdef FAR_PARTS
	if (far_hidden(CUSTOM0.x)) {
		VERTEX = vec3(0.0);
	}
	far_arch = CUSTOM0.y;
#endif
	lpos = VERTEX;
	lnrm = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float layer = floor(UV.x + 0.5);
	vec3 c = ((INTERIOR || ARCH) && OUTPUT_IS_SRGB) ? COLOR.rgb : srgb_to_lin(COLOR.rgb);
	vec3 n = normalize(wnrm);
	float rough = 0.85;
	float spec = 0.25;
	vec3 glow = vec3(0.0);
	// The sign atlases (layers 14, 15) carry real texture coordinates: the
	// fraction of UV.x is u (scaled by 0.98), UV.y is v. Other layers are
	// laid on along the face's main axis; UV.y = 1 turns them a quarter.
	// From canvas (13) on, layers are paint, not shading.
	bool is_paint = layer > 12.5;
	bool is_sign = layer > 13.5;
	vec3 an = abs(lnrm);
	vec2 puv = an.y > 0.55 ? lpos.zx : (an.x > an.z ? lpos.zy : lpos.xy);
	puv = (UV.y > 0.5 && !is_sign) ? puv.yx : puv;
	vec2 tuv = is_sign ? vec2((UV.x - layer) / 0.98 + 0.5, UV.y) : puv * 0.5;
	float d = texture(surface_tex, vec3(tuv, layer)).r;
	// A honed tile floor has shallow grout. The outdoor tile layer represents curved roof tiles.
	if (INTERIOR && abs(layer - 9.0) < 0.5) {
		vec2 tile = puv * 2.0;
		vec2 edge = min(fract(tile), 1.0 - fract(tile));
		vec2 grout = 1.0 - smoothstep(vec2(0.004), vec2(0.014) + fwidth(tile), edge);
		float fade = 1.0 - smoothstep(0.08, 0.4, max(fwidth(tile.x), fwidth(tile.y)));
		d = 0.51 - 0.055 * max(grout.x, grout.y) * fade;
	} else if ((INTERIOR || ARCH) && (abs(layer - 8.0) < 0.5 || abs(layer - 5.0) < 0.5)) {
		d = mix(0.5, d, 0.32);
	}
	// At basket distance the over-under willow weave is visible. Filter it
	// back to a uniform tone before the strands become smaller than a pixel.
	if (INTERIOR && abs(layer - 11.0) < 0.5 && surface_detail > 0.5) {
		vec2 reed = puv * vec2(16.0, 40.0);
		vec2 crown = 1.0 - abs(fract(reed) * 2.0 - 1.0);
		float over = mod(floor(reed.x) + floor(reed.y), 2.0);
		float strand = mix(sqrt(crown.y), sqrt(crown.x), over * smoothstep(0.32, 0.68, crown.x));
		float fade = smoothstep(0.30, 1.0, max(fwidth(reed.x), fwidth(reed.y)));
		d = mix(0.33 + 0.26 * strand + 0.08 * d, 0.53, fade);
	}
	if (is_paint) {
		// 0.5 is the board's color; above it white paint, below it dark.
		c = d > 0.5 ? mix(c, vec3(0.86, 0.85, 0.8), d * 2.0 - 1.0) : c * d * 2.0;
	} else if (abs(layer - 7.0) < 0.5) {
		// Glass: dark, glossy, and mirroring the sky toward its top edge.
		vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 r = reflect(-view_w, n);
		float sky = smoothstep(-0.25, 0.7, r.y);
		float streak = smoothstep(0.75, 1.0, sin((lpos.x + lpos.z) * 2.2 + lpos.y * 2.8) * 0.5 + 0.5);
		glow = amb_sky * (0.25 + 1.3 * sky + 0.5 * streak * sky);
		c *= 0.35;
		rough = 0.08;
		spec = 0.9;
	} else if (surface_detail > 0.5) {
		c *= d * 2.0;
		if (layer > 3.5 && layer < 4.5) {
			rough = 0.45;
			spec = 0.6;
		}
		// Darker texels (joints, gaps, grain) are also duller.
		rough = min(1.0, rough + (0.5 - d) * 0.3);
		// Bump: the detail texture as a height field (dark is recessed),
		// from its screen-space slope.
		vec3 dpx = dFdx(VERTEX);
		vec3 dpy = dFdy(VERTEX);
		vec3 vn = normalize(NORMAL);
		vec3 r1 = cross(dpy, vn);
		vec3 r2 = cross(vn, dpx);
		float det = dot(dpx, r1);
		float bump = INTERIOR ? 0.002 : (layer < 0.5 ? 0.004 : 0.012);
		vec3 grad = sign(det) * (dFdx(d) * r1 + dFdy(d) * r2) * bump;
		vn = normalize(abs(det) * vn - grad);
		NORMAL = vn;
		n = normalize((INV_VIEW_MATRIX * vec4(vn, 0.0)).xyz);
	}
	ALBEDO = c * cloud_factor(wpos.xz);
	vec3 ambient = hemi(n);
	if (INTERIOR && OUTPUT_IS_SRGB) {
		ambient = sqrt(ambient);
	}
	if (lamp_lit) {
		ambient = vec3(0.86, 0.80, 0.68) * (0.80 + 0.14 * n.y);
	}
	EMISSION = ALBEDO * ambient + glow * cloud_factor(wpos.xz);
	ROUGHNESS = rough;
	SPECULAR = spec;
}
