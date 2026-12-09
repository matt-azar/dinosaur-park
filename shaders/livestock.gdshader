shader_type spatial;
// Goats and pigs (Livestock): one MultiMesh per kind. The mesh stands square;
// UV2.x says how far down a leg a vertex is (signed: the two diagonal pairs),
// UV2.y how much of the head and neck it is. INSTANCE_CUSTOM: x stride phase
// (one whole cycle per 1.0), y stride (0 standing .. 1 running), z head down
// (0..1), w unused.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform float hip = 0.35;
uniform vec2 shoulder = vec2(0.6, 0.4);   // height, how far forward
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	float stride = INSTANCE_CUSTOM.y;
	float a = INSTANCE_CUSTOM.x * 6.2831853;
	// Head and neck turn down about the shoulder to graze, and nod in step.
	float down = UV2.y * (INSTANCE_CUSTOM.z * 0.95 + stride * 0.06 * sin(a * 2.0));
	if (UV2.y > 0.0) {
		vec2 p = vec2(VERTEX.z - shoulder.y, VERTEX.y - shoulder.x);
		float c = cos(down);
		float s = sin(down);
		VERTEX.z = shoulder.y + p.x * c + p.y * s;
		VERTEX.y = shoulder.x - p.x * s + p.y * c;
		NORMAL = vec3(NORMAL.x, -NORMAL.z * s + NORMAL.y * c, NORMAL.z * c + NORMAL.y * s);
	}
	// Legs swing about the belly line, each diagonal pair together.
	float leg = abs(UV2.x);
	if (leg > 0.0) {
		float swing = sin(a + (UV2.x < 0.0 ? 3.14159 : 0.0));
		float ang = swing * stride * 0.55;
		float reach = hip * leg;
		VERTEX.z += sin(ang) * reach;
		VERTEX.y += (1.0 - cos(ang)) * reach + max(0.0, cos(a + (UV2.x < 0.0 ? 3.14159 : 0.0))) * stride * 0.07 * leg;
	}
	VERTEX.y += abs(sin(a)) * stride * stride * 0.04;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
}
