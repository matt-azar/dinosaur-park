// Creatures built by tools/blender: a baked colour map (alpha = surface kind:
// 1 scaly hide, 0.6 horn / claw / tooth / feather, 0.25 wet mouth, 0 eye)
// and a baked normal map from the sculpt, with the tiled scale texture
// laid over the hide for close-up detail. Ambient comes from hemi() as in
// the other shaders; `tint` shades the hide for colour variants.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D scale_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D scale_normal : hint_normal, filter_linear_mipmap, repeat_enable;
// Scale-texture repeats per unit of UV (the layout has an even texel density).
uniform float detail_scale = 20.0;
uniform vec3 tint = vec3(1.0);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	float kind = a.a;
	float hide = smoothstep(0.8, 0.95, kind);
	float horn = smoothstep(0.4, 0.5, kind) * (1.0 - hide);
	float eye = 1.0 - smoothstep(0.08, 0.15, kind);
	float wet = clamp(1.0 - hide - horn - eye, 0.0, 1.0);
	vec3 c = a.rgb * mix(vec3(1.0), tint, hide);
	// The normal map is imported VRAM-compressed as two channels (RGTC):
	// rebuild z from x and y.
	vec3 nm = vec3(texture(normal_tex, UV).rg * 2.0 - 1.0, 0.0);
	nm.z = sqrt(max(0.0, 1.0 - dot(nm.xy, nm.xy)));
	float rough = mix(0.72, 0.42, horn);
	rough = mix(rough, 0.3, wet);
	rough = mix(rough, 0.05, eye);
	if (surface_detail > 0.5) {
		vec2 duv = UV * detail_scale;
		float d = texture(scale_tex, duv).r;
		vec3 dn = texture(scale_normal, duv).rgb * 2.0 - 1.0;
		float amt = hide + horn * 0.2;
		c *= mix(1.0, 0.55 + d * 0.9, amt);
		nm = vec3(nm.xy + dn.xy * amt * 0.8, nm.z);
		rough = mix(rough, 0.55 + (0.5 - d) * 0.4, hide);
	}
	nm = normalize(nm);
	vec3 vn = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * nm.z);
	NORMAL = vn;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(vn, 0.0)).xyz);
	float cf = cloud_factor(wpos.xz);
	float rim = pow(1.0 - clamp(dot(vn, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * cf;
	EMISSION = ALBEDO * hemi(n) + amb_sky * rim * 0.2 * (0.5 + 0.5 * n.y) * (1.0 - eye) * hide;
	ROUGHNESS = rough;
	SPECULAR = mix(0.4, 0.9, eye + wet * 0.5);
}
