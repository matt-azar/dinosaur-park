// UV holds albedo. UV2 holds weighted limb ID and bend height.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

#include "res://shaders/person_surface.gdshaderinc"

// Turns a point (or normal, with pivot 0) in the y-z plane round the X axis.
vec3 rot_x(vec3 v, float pivot, float a) {
	float y = v.y - pivot;
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, y * c - v.z * s + pivot, y * s + v.z * c);
}

// Round the vertical axis through the origin.
vec3 rot_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

void vertex() {
	vec3 rest = VERTEX;
	int limb = int(floor(UV2.x));
	float weight = clamp(fract(UV2.x) * 4.0, 0.0, 1.0);
	float pivot = COLOR.a * 2.0;
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	int za = int(INSTANCE_CUSTOM.z + 0.5);
	int wa = int(INSTANCE_CUSTOM.w + 0.5);
	shirt = texelFetch(palette, ivec2(za & 15, 0), 0).rgb;
	pants = texelFetch(palette, ivec2((za >> 4) & 7, 1), 0).rgb;
	skin = texelFetch(palette, ivec2(wa & 7, 2), 0).rgb;
	hair = texelFetch(palette, ivec2((wa >> 3) & 7, 3), 0).rgb;
	hair_mask = float(UV2.y < 0.0);
	masks = COLOR.rgb;
	// `stride` is how far the legs swing (radians): 0 standing, about 0.42 at
	// a walk, 0.62 running, and anything between while setting off, slowing
	// or shuffling (Gait.swing). Every part of the pose blends on it, so
	// starting and stopping take a step or two instead of a snap.
	float walk = smoothstep(0.0, 0.2, stride);
	float run = smoothstep(0.46, 0.6, stride);
	float sn = stride / 0.42;
	float t = TIME + phase * 5.3;   // each standing person idles on their own clock
	vec3 v = VERTEX;
	vec3 n = NORMAL;

	// Legs and arms swing from the hip or shoulder and fold at the knee or elbow.
	if (limb >= 1 && limb <= 4) {
		bool left = limb == 1 || limb == 3;
		float p = phase + (left ? 0.0 : PI);
		float swing = 0.0;
		float bend = 0.0;
		if (limb <= 2) {
			// The thigh leads a little more than it trails; the knee folds as
			// the foot comes through (higher when running) and gives slightly
			// as the weight lands on it.
			swing = -(sin(p) + 0.12 * walk) * stride;
			float lift = pow(max(0.0, cos(p)), 1.5);
			float land = pow(max(0.0, -sin(p + 0.5)), 4.0);
			bend = stride * (0.1 + (1.5 + 1.3 * run) * lift + 0.35 * land);
		} else {
			// Arms: loose at a walk, the forearm trailing on the back swing;
			// held bent and pumping at a run; hanging and drifting at rest.
			float sw = sin(p) * stride * (0.8 + 0.5 * run);
			float bw = mix(-0.2 - max(0.0, -sw) * 0.9, -1.25 - 0.25 * sin(p), run);
			float si = 0.03 * sin(t * 0.8 + (left ? 0.0 : 2.1));
			float bi = -0.14 - 0.05 * sin(t * 0.6 + (left ? 0.0 : 1.3));
			swing = mix(si, sw, walk);
			bend = mix(bi, bw, walk);
		}
		{
			bend *= weight * (1.0 - smoothstep(UV2.y - 0.035, UV2.y + 0.035, rest.y));
			v = rot_x(v, UV2.y, bend);
			n = rot_x(n, 0.0, bend);
		}
		v = rot_x(v, pivot, swing * weight);
		n = rot_x(n, 0.0, swing * weight);
	}
	// The shoulders turn against the hips; the head keeps looking ahead.
	float twist = sin(phase) * stride * (0.22 + 0.1 * run);
	if (limb == 5) {
		// Walking: steady, a slight nod. Standing: looking about, slow turns
		// with pauses, and now and then up or down.
		float yaw = mix(0.55 * sin(t * 0.27) * smoothstep(-0.2, 0.6, sin(t * 0.13 + 1.3)), -twist, walk);
		float nod = mix(0.06 * sin(t * 0.31) - 0.02, 0.035 * sn * sin(2.0 * phase) - 0.1 * run, walk);
		v = rot_x(v, pivot, nod * weight);
		n = rot_x(n, 0.0, nod * weight);
		v = rot_y(v, yaw * weight);
		n = rot_y(n, yaw * weight);
	}
	if (limb != 1 && limb != 2) {
		float a = twist * smoothstep(0.9, 1.42, rest.y);
		v = rot_y(v, a);
		n = rot_y(n, a);
	}
	float upper = smoothstep(0.35, 0.95, rest.y);
	// Walking: weight over the standing leg, a lean into the stride (well
	// forward at a run), and the hips dip as the legs spread so both feet
	// stay on the ground; a runner also bounces off each step.
	v.x -= 0.02 * sn * cos(phase) * upper * walk;
	v.z += (0.06 * sn + 0.2 * run) * max(rest.y - 0.9, 0.0) * upper * walk;
	v.y -= 0.9 * (1.0 - cos(stride * abs(sin(phase))));
	v.y += 0.05 * run * abs(cos(phase));
	// Standing: a slow shift of weight, and breathing.
	v.x += 0.012 * sin(t * 0.4) * upper * (1.0 - walk);
	float chest = smoothstep(1.0, 1.2, rest.y) * (1.0 - smoothstep(1.3, 1.45, rest.y));
	v.z += 0.004 * sin(t * 1.6) * chest * sign(rest.z) * (limb == 0 ? 1.0 : 0.0) * (1.0 - walk);
	VERTEX = v;
	NORMAL = normalize(n);

	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
