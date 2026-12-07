// Guests and staff (see Person): colours come from a palette per person, and
// the legs and arms swing as they walk. Per instance (MultiMesh custom data):
// x = walk phase, y = stride (radians), z = shirt * 16 + trousers,
// w = skin * 16 + hair. Per vertex: UV = (limb, hip or shoulder height),
// UV2 = (knee or elbow height, part).
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D palette : filter_nearest, repeat_disable;
varying vec3 col;
varying vec3 wpos;
varying vec3 wnrm;

// Turns a point (or normal, with pivot 0) in the y-z plane round the X axis.
vec3 rot_x(vec3 v, float pivot, float a) {
	float y = v.y - pivot;
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, y * c - v.z * s + pivot, y * s + v.z * c);
}

void vertex() {
	float limb = floor(UV.x + 0.5);
	float part = floor(UV2.y + 0.5);
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	if (limb > 0.5 && stride > 0.001) {
		bool left = limb < 1.5 || (limb > 2.5 && limb < 3.5);
		float p = phase + (left ? 0.0 : PI);
		float swing;
		float bend;
		if (limb < 2.5) {
			// Legs: forward and back from the hip; the knee folds while the foot swings forward.
			swing = -sin(p) * stride;
			bend = max(0.0, cos(p)) * stride * 1.6;
		} else {
			// Arms swing against the leg on the same side, the elbow bending as they come forward.
			swing = sin(p) * stride * 0.75;
			bend = -0.12 - max(0.0, -swing) * 0.7;
		}
		if (VERTEX.y < UV2.x) {
			VERTEX = rot_x(VERTEX, UV2.x, bend);
			NORMAL = rot_x(NORMAL, 0.0, bend);
		}
		VERTEX = rot_x(VERTEX, UV.y, swing);
		NORMAL = rot_x(NORMAL, 0.0, swing);
	}
	vec3 c = COLOR.rgb;
	if (part > 0.5) {
		float a = INSTANCE_CUSTOM.z;
		float b = INSTANCE_CUSTOM.w;
		float index = part < 1.5 ? floor(a / 16.0) : (part < 2.5 ? mod(a, 16.0) : (part < 3.5 ? floor(b / 16.0) : mod(b, 16.0)));
		c = texelFetch(palette, ivec2(int(index + 0.5), int(part) - 1), 0).rgb;
	}
	col = srgb_to_lin(c);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float cf = cloud_factor(wpos.xz);
	vec3 n = normalize(wnrm);
	// A soft rim of sky light keeps figures readable against the grass.
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	ALBEDO = col * cf;
	EMISSION = ALBEDO * hemi(n) + amb_sky * rim * 0.18;
	ROUGHNESS = 0.78;
	SPECULAR = 0.3;
}
