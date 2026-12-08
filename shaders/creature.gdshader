// Species albedo, tangent-space normals and packed occlusion/roughness/metallic.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_disable;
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
	vec3 orm = texture(orm_tex, UV).rgb;
	vec3 c = a.rgb * tint;
	// The normal map is imported VRAM-compressed as two channels (RGTC):
	// rebuild z from x and y.
	vec3 nm = vec3(texture(normal_tex, UV).rg * 2.0 - 1.0, 0.0);
	nm.z = sqrt(max(0.0, 1.0 - dot(nm.xy, nm.xy)));
	float rough = orm.g;
	if (surface_detail > 0.5) {
		vec2 duv = UV * detail_scale;
		float d = texture(scale_tex, duv).r;
		vec3 dn = texture(scale_normal, duv).rgb * 2.0 - 1.0;
		c *= mix(1.0, 0.7 + d * 0.6, rough);
		nm.xy += dn.xy * rough * 0.35;

	}
	nm = normalize(nm);
	vec3 vn = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * nm.z);
	NORMAL = vn;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(vn, 0.0)).xyz);
	float cf = cloud_factor(wpos.xz);
	float rim = pow(1.0 - clamp(dot(vn, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * cf;
	EMISSION = ALBEDO * hemi(n) * orm.r + amb_sky * rim * 0.2 * (0.5 + 0.5 * n.y) * rough;
	ROUGHNESS = rough;
	METALLIC = orm.b;
}
