// The owner in a nature reserve (OwnerBody): albedo, tangent-space normals and
// packed occlusion/roughness/metallic, lit like the dinosaurs (creature.gdshader)
// without their scale detail.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_disable;
// Mud from wading and lying in the dirt darkens him from the boots up (0..1).
uniform float mud = 0.0;
varying vec3 wpos;
varying float height;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	height = VERTEX.y;
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	vec3 nm = vec3(texture(normal_tex, UV).rg * 2.0 - 1.0, 0.0);
	nm.z = sqrt(max(0.0, 1.0 - dot(nm.xy, nm.xy)));
	if (surface_detail < 0.5) {
		nm = vec3(0.0, 0.0, 1.0);
	}
	float m = mud * (1.0 - smoothstep(0.1, 0.6, height));
	c = mix(c, c * vec3(0.42, 0.34, 0.26), m);
	vec3 vn = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * nm.z);
	NORMAL = vn;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(vn, 0.0)).xyz);
	float rough = clamp(orm.g + m * 0.2, 0.0, 1.0);
	float rim = pow(1.0 - clamp(dot(vn, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(n) * orm.r + amb_sky * rim * 0.2 * (0.5 + 0.5 * n.y) * rough;
	ROUGHNESS = rough;
	METALLIC = orm.b * 0.5;
}
