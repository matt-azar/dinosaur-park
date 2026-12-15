shader_type spatial;
// Goats and pigs (Livestock): one MultiMesh per kind. The mesh stands square;
// UV2.x says how far down a leg a vertex is (signed: the two diagonal pairs),
// UV2.y how much of the head and neck it is. INSTANCE_CUSTOM: x stride phase
// (one whole cycle per 1.0), y stride (0 standing .. 1 running), z head down
// (negative for a tusk toss), w: whole part the mud on it in fifteenths, fraction how far it is
// lying down (legs folded under, body on the ground).
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_disable;
uniform float hip = 0.35;
uniform vec2 shoulder = vec2(0.6, 0.4);   // height, how far forward
varying vec3 wpos;
varying vec3 wnrm;
varying float muddy;

void vertex() {
	float stride = INSTANCE_CUSTOM.y;
	float lie = fract(INSTANCE_CUSTOM.w);
	// Mud from a wallow, thickest on the legs and belly.
	muddy = floor(INSTANCE_CUSTOM.w + 0.001) / 15.0 * clamp(1.15 - VERTEX.y / (hip * 2.4), 0.25, 1.0);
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
	// The snout lifts as the pig drives through its shoulders. Keep the
	// hooves planted and let the forequarters lead the hindquarters.
	float toss = max(0.0, -INSTANCE_CUSTOM.z);
	float brace = 1.0 - abs(UV2.x);
	VERTEX.z += toss * brace * (0.21 + UV2.y * 0.18);
	VERTEX.y += toss * brace * (0.04 + 0.06 * VERTEX.z);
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
	// Lying down: the legs fold up toward the belly and the body sinks onto them.
	VERTEX.y += leg * hip * 0.85 * lie - hip * 0.82 * lie;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	vec3 lin = OUTPUT_IS_SRGB ? c : srgb_to_lin(c);
	lin = mix(lin, vec3(0.055, 0.038, 0.022), muddy * 0.75);
	ALBEDO = lin * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
}
