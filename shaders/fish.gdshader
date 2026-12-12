shader_type spatial;
render_mode cull_back;
// Fish in the island's water (Fishery): one MultiMesh. Each instance stands at
// the middle of the circle it swims, just under the surface. INSTANCE_CUSTOM:
// x the circle's radius (in the instance's own units), y how fast it goes round
// (radians a second, the sign is the way round), z where on it it starts, w 1
// for the rare fish that leaps clear of the water (one in 25, once in about 70 s).
#include "res://shaders/common.gdshaderinc"

uniform float water_y = 0.0;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 col;

void vertex() {
	float a = TIME * INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.z;
	float way = sign(INSTANCE_CUSTOM.y);
	vec3 at = vec3(cos(a), 0.0, sin(a)) * INSTANCE_CUSTOM.x;
	vec3 fwd = normalize(vec3(-sin(a), 0.0, cos(a)) * way);
	vec3 side = vec3(fwd.z, 0.0, -fwd.x);
	// The tail beats: more toward the tail end (-Z).
	float tail = clamp(0.3 - VERTEX.z, 0.0, 1.0);
	vec3 v = VERTEX;
	v.x += sin(TIME * 7.0 + INSTANCE_CUSTOM.z * 5.0 - v.z * 4.0) * 0.12 * tail;
	// A leap: rarely it arcs out of the water.
	float pitch = 0.0;
	float lift = 0.0;
	if (INSTANCE_CUSTOM.w > 0.5) {
		// One leap in about 70 s, lasting about a second.
		float cyc = fract(TIME * 0.014 + INSTANCE_CUSTOM.z * 0.37);
		float k = clamp(cyc / 0.014, 0.0, 1.0);
		if (cyc < 0.014) {
			lift = sin(3.14159 * k) * 1.6;
			pitch = mix(0.9, -0.9, k);
		}
	}
	float cp = cos(pitch);
	float sp = sin(pitch);
	v = vec3(v.x, v.y * cp + v.z * sp, -v.y * sp + v.z * cp);
	vec3 n = vec3(NORMAL.x, NORMAL.y * cp + NORMAL.z * sp, -NORMAL.y * sp + NORMAL.z * cp);
	VERTEX = side * v.x + vec3(0.0, v.y, 0.0) + fwd * v.z + at + vec3(0.0, lift, 0.0);
	NORMAL = side * n.x + vec3(0.0, n.y, 0.0) + fwd * n.z;
	col = srgb_to_lin(COLOR.rgb);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	// Under the surface a fish is a dark shape in the water (the water drawn
	// over it lets some through); out of it, its own colors.
	float under = smoothstep(water_y + 0.05, water_y - 0.15, wpos.y);
	ALBEDO = mix(col, col * vec3(0.12, 0.17, 0.2), under) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm)) * (1.0 - 0.6 * under);
	ROUGHNESS = mix(0.35, 1.0, under);
	SPECULAR = mix(0.6, 0.0, under);
}
