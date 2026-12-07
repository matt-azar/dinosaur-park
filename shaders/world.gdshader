// The shared material for buildings, vehicles, fences, guests and staff:
// vertex colours shaded by a detail texture chosen per face (UV.x is the
// layer of Tex.surface: plain, wood, brick, shingle, metal, stone, stripe,
// glass). The texture is laid on along the face's main axis, 2 m per tile.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2DArray surface_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 lpos;
varying flat vec3 lnrm;
varying vec3 wnrm;

void vertex() {
	lpos = VERTEX;
	lnrm = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float layer = floor(UV.x + 0.5);
	vec3 c = srgb_to_lin(COLOR.rgb);
	vec3 n = normalize(wnrm);
	float rough = 0.85;
	float spec = 0.25;
	vec3 glow = vec3(0.0);
	if (layer > 6.5) {
		// Glass: dark, glossy, and mirroring the sky towards its top edge.
		vec3 view_w = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 r = reflect(-view_w, n);
		float sky = smoothstep(-0.25, 0.7, r.y);
		float streak = smoothstep(0.75, 1.0, sin((lpos.x + lpos.z) * 2.2 + lpos.y * 2.8) * 0.5 + 0.5);
		glow = amb_sky * (0.25 + 1.3 * sky + 0.5 * streak * sky);
		c *= 0.35;
		rough = 0.08;
		spec = 0.9;
	} else if (surface_detail > 0.5) {
		vec3 an = abs(lnrm);
		vec2 uv = an.y > 0.55 ? lpos.zx : (an.x > an.z ? lpos.zy : lpos.xy);
		float d = texture(surface_tex, vec3(uv * 0.5, layer)).r;
		c *= d * 2.0;
		if (layer > 3.5 && layer < 4.5) {
			rough = 0.45;
			spec = 0.6;
		}
		// Darker texels (joints, gaps, grain) are also duller.
		rough = min(1.0, rough + (0.5 - d) * 0.3);
	}
	ALBEDO = c * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(n) + glow * cloud_factor(wpos.xz);
	ROUGHNESS = rough;
	SPECULAR = spec;
}
