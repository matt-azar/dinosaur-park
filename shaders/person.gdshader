// UV holds albedo. UV2 holds weighted limb ID and bend height.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

#include "res://shaders/person_surface.gdshaderinc"

uniform float mid_z = 0.0;   // where the body's middle is, front to back (Person.meshes)
uniform float arm_x = 0.21;  // how far out the arms hang

// Turns a point (or normal, with pivot 0) in the y-z plane round the X axis.
vec3 rot_x(vec3 v, float pivot, float a) {
	float y = v.y - pivot;
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, y * c - v.z * s + pivot, y * s + v.z * c);
}

// The same about a line across the body at height `py`, `pz` forward.
vec3 rot_xz(vec3 v, float py, float pz, float a) {
	v.z -= pz;
	v = rot_x(v, py, a);
	v.z += pz;
	return v;
}

// Round the vertical axis through the origin.
vec3 rot_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c);
}

// Round the axis that points forward, through (px, py): positive swings
// what hangs below the pivot towards +X.
vec3 rot_z(vec3 v, float px, float py, float a) {
	float x = v.x - px;
	float y = v.y - py;
	float c = cos(a);
	float s = sin(a);
	return vec3(x * c - y * s + px, x * s + y * c + py, v.z);
}

// How one arm is held in each standing pose (Person.POSE_*): x = the upper
// arm forward (radians), y = the elbow bent forward, z = the arm lifted out
// sideways, w = the forearm brought in across the body.
vec4 arm_pose(int pose, bool left, out float turn) {
	turn = 0.0;   // the whole arm turned inward about its own length
	if (pose == 1) {          // hands on hips
		return vec4(-0.12, 0.25, 0.72, 1.3);
	} else if (pose == 2) {   // arms folded
		turn = 1.2;
		return vec4(0.32, left ? 1.5 : 1.72, 0.0, 0.0);
	} else if (pose == 3) {   // pointing (right arm)
		return left ? vec4(0.0) : vec4(1.3, 0.12, 0.0, 0.0);
	} else if (pose == 4) {   // camera or binoculars up
		turn = 0.42;
		return vec4(0.95, 2.05, 0.0, 0.0);
	} else if (pose == 5) {   // a hand shading the eyes (left arm)
		turn = left ? 0.55 : 0.0;
		return left ? vec4(1.15, 2.0, 0.0, 0.0) : vec4(0.0);
	} else if (pose == 6) {   // hands behind the back
		return vec4(-0.34, -0.1, 0.0, 0.75);
	} else if (pose == 7) {   // both arms up
		return vec4(2.65, 0.35, 0.0, 0.0);
	} else if (pose == 8) {   // seated: hands on the knees
		return vec4(0.5, 0.55, 0.0, 0.0);
	}
	return vec4(0.0);
}

void vertex() {
	vec3 rest = VERTEX;
	int limb = int(floor(UV2.x));
	float weight = clamp(fract(UV2.x) * 4.0, 0.0, 1.0);
	float pivot = COLOR.a * 2.0;
	// Custom data (Person.custom). Walking: x = phase, y = stride. Standing
	// with the head turned to something: x = how far it is turned, y = -1 -
	// how much of the turn is on.
	bool looking = INSTANCE_CUSTOM.y < -0.5;
	float phase = looking ? 0.0 : INSTANCE_CUSTOM.x;
	float stride = looking ? 0.0 : max(INSTANCE_CUSTOM.y, 0.0);
	float look_k = looking ? clamp(-INSTANCE_CUSTOM.y - 1.0, 0.0, 1.0) : 0.0;
	float look_yaw = looking ? INSTANCE_CUSTOM.x : 0.0;
	int za = int(INSTANCE_CUSTOM.z + 0.5);
	int wa = int(INSTANCE_CUSTOM.w + 0.5);
	int seed = (za >> 7) & 15;
	int pose = (wa >> 6) & 15;
	shirt = texelFetch(palette, ivec2(za & 15, 0), 0).rgb;
	pants = texelFetch(palette, ivec2((za >> 4) & 7, 1), 0).rgb;
	skin = texelFetch(palette, ivec2(wa & 7, 2), 0).rgb;
	hair = texelFetch(palette, ivec2((wa >> 3) & 7, 3), 0).rgb;
	hair_mask = float(UV2.y < 0.0);
	masks = COLOR.rgb;
	// Each person's own way of walking, from the seed (0: the plain walk):
	// how far the arms swing, how upright they carry themselves, how much
	// they bounce and roll. Bit 3: a child who skips along.
	float own = float((seed & 7) > 0);
	float h1 = fract(float(seed & 7) * 0.37 + 0.13);
	float h2 = fract(float(seed & 7) * 0.61 + 0.29);
	float h3 = fract(float(seed & 7) * 0.83 + 0.57);
	float arm_k = mix(1.0, mix(0.55, 1.3, h1), own);
	float carry = mix(0.0, mix(-0.05, 0.4, h2), own);      // elbows more or less bent
	float lean_k = mix(0.0, mix(-0.03, 0.05, h3), own);    // upright or stooping a little
	float bounce_k = mix(1.0, mix(0.6, 1.5, h2), own);
	float roll_k = mix(1.0, mix(0.6, 1.6, h3), own);
	float skip = float((seed & 8) != 0);
	// `stride` is how far the legs swing (radians): 0 standing, about 0.42 at
	// a walk, 0.62 running, and anything between while setting off, slowing
	// or shuffling (Gait.swing). Every part of the pose blends on it, so
	// starting and stopping take a step or two instead of a snap.
	float walk = smoothstep(0.0, 0.2, stride);
	float run = smoothstep(0.46, 0.6, stride);
	float sn = stride / 0.42;
	// Each standing person idles on their own clock.
	float t = TIME + float(seed) * 1.7 + float(za & 127) * 0.37 + float(wa & 63) * 0.91;
	float sit = float(pose == 8) * (1.0 - walk);
	vec3 v = VERTEX;
	vec3 n = NORMAL;

	// Legs and arms swing from the hip or shoulder and fold at the knee or elbow.
	if (limb >= 1 && limb <= 4) {
		bool left = limb == 1 || limb == 3;
		float p = phase + (left ? 0.0 : PI);
		float swing = 0.0;
		float bend = 0.0;
		if (limb <= 2) {
			// The thigh reaches further ahead than it trails. The knee is all
			// but straight as the heel comes down, gives a little under the
			// weight, starts to fold while the foot is still pushing off
			// (the heel comes up first) and is most bent just after the foot
			// leaves the ground, higher when running.
			swing = -(sin(p) + 0.22 * walk) * stride;
			float lift = pow(max(0.0, cos(p + 0.5)), 1.4);
			float land = pow(max(0.0, -sin(p + 0.5)), 4.0);
			bend = stride * (0.06 + (1.75 + 1.2 * run + 0.5 * skip) * lift + 0.3 * land);
			// The ankle: toes held up as the foot swings through, so the foot
			// does not hang from a bent knee, and the sole comes nearer flat
			// as the heel lands.
			// Seated (Person.POSE_SIT): thighs level, shins hanging.
			swing = mix(swing, -1.45, sit);
			bend = mix(bend, 1.45, sit);
			float foot = (1.0 - smoothstep(0.075, 0.115, rest.y)) * weight;
			float toes = -0.55 * bend * smoothstep(-0.2, 0.5, cos(p)) + 0.35 * stride * pow(max(0.0, sin(p)), 2.0);
			v = rot_xz(v, 0.085, mid_z - 0.02, toes * foot);
			n = rot_x(n, 0.0, toes * foot);
		} else {
			// Arms: loose at a walk, the forearm trailing on the back swing;
			// held bent and pumping at a run; hanging and drifting at rest.
			float sw = sin(p) * stride * (0.62 + 0.5 * run + 0.3 * skip) * arm_k;
			float bw = mix(-0.26 - carry - max(0.0, -sw) * 0.9, -1.25 - 0.25 * sin(p), run);
			float si = 0.03 * sin(t * 0.8 + (left ? 0.0 : 2.1));
			float bi = -0.14 - 0.05 * sin(t * 0.6 + (left ? 0.0 : 1.3));
			swing = mix(si, sw, walk);
			bend = mix(bi, bw, walk);
			// Standing: the pose the arms are held in (resting ones for as
			// long as they stand, gestures come up for a while and go down).
			if (pose > 0) {
				float turn;
				vec4 a = arm_pose(pose, left, turn);
				float amt = 1.0 - walk;
				if (pose == 3 || pose == 4 || pose == 5 || pose == 7) {
					amt *= smoothstep(-0.25, 0.25, sin(t * 0.42 + float(seed) * 0.9));
				}
				if (pose == 7) {
					a.z += 0.12 * sin(t * 7.0 + (left ? 0.0 : 1.6));
				}
				float side = sign(rest.x);
				float below = weight * (1.0 - smoothstep(UV2.y - 0.035, UV2.y + 0.035, rest.y));
				float used = float(abs(a.x) + abs(a.y) + abs(a.z) + abs(a.w) > 0.0) * amt;
				swing = mix(swing, -a.x, used);
				bend = mix(bend, -a.y, used);
				// The forearm in across the body, then the whole arm turned
				// about its length and lifted out from the shoulder.
				float in_a = -side * a.w * used * below;
				v = rot_z(v, side * arm_x, UV2.y, in_a);
				n = rot_z(n, 0.0, 0.0, in_a);
				// (bend before the turn: the turn carries the bent forearm in)
				float b0 = bend * below;
				v = rot_xz(v, UV2.y, mid_z, b0);
				n = rot_x(n, 0.0, b0);
				bend = 0.0;
				float tw = -side * turn * used * weight;
				v.x -= side * arm_x;
				v.z -= mid_z;
				v = rot_y(v, tw);
				v.x += side * arm_x;
				v.z += mid_z;
				n = rot_y(n, tw);
				float out_a = side * a.z * used * weight;
				v = rot_xz(v, pivot, mid_z, swing * weight);
				n = rot_x(n, 0.0, swing * weight);
				swing = 0.0;
				v = rot_z(v, side * arm_x * 0.85, pivot, out_a);
				n = rot_z(n, 0.0, 0.0, out_a);
			}
		}
		{
			bend *= weight * (1.0 - smoothstep(UV2.y - 0.035, UV2.y + 0.035, rest.y));
			v = rot_xz(v, UV2.y, mid_z, bend);
			n = rot_x(n, 0.0, bend);
		}
		v = rot_xz(v, pivot, mid_z, swing * weight);
		n = rot_x(n, 0.0, swing * weight);
	}
	// The shoulders turn against the hips; the head keeps looking ahead.
	float twist = sin(phase) * stride * (0.22 + 0.1 * run) * roll_k;
	// Looking at something: the head turns most of the way, the shoulders a little.
	float body_look = look_yaw * look_k * 0.22;
	if (limb == 5) {
		// Walking: steady, a slight nod. Standing: looking about, slow turns
		// with pauses, and now and then up or down; or turned to what they
		// are watching, with small glances off it.
		float about = 0.55 * sin(t * 0.27) * smoothstep(-0.2, 0.6, sin(t * 0.13 + 1.3));
		float held = look_yaw * 0.78 + 0.07 * sin(t * 0.5);
		float yaw = mix(mix(about, held, look_k), -twist, walk);
		float nod = mix(0.06 * sin(t * 0.31) - 0.02, 0.035 * sn * sin(2.0 * phase) - 0.1 * run, walk) + lean_k * 1.5;
		v = rot_xz(v, pivot, mid_z, nod * weight);
		n = rot_x(n, 0.0, nod * weight);
		v.z -= mid_z;
		v = rot_y(v, yaw * weight);
		v.z += mid_z;
		n = rot_y(n, yaw * weight);
	}
	if (limb != 1 && limb != 2) {
		float a = (twist + body_look) * smoothstep(0.9, 1.42, rest.y);
		v.z -= mid_z;
		v = rot_y(v, a);
		v.z += mid_z;
		n = rot_y(n, a);
	}
	float upper = smoothstep(0.35, 0.95, rest.y);
	// Walking: weight over the standing leg, a lean into the stride (well
	// forward at a run), and the hips dip as the legs spread so both feet
	// stay on the ground; a runner also bounces off each step.
	v.x -= 0.02 * sn * cos(phase) * upper * walk * roll_k;
	v.z += (0.06 * sn + 0.2 * run + lean_k) * max(rest.y - 0.9, 0.0) * upper * walk;
	v.z += lean_k * 0.6 * max(rest.y - 0.9, 0.0) * upper * (1.0 - walk);
	v.y -= 0.9 * (1.0 - cos(stride * abs(sin(phase))));
	v.y += (0.05 * run + 0.012 * (bounce_k - 1.0) * walk + 0.07 * skip * walk) * abs(cos(phase));
	// Standing: a slow shift of weight, and breathing.
	v.x += 0.012 * sin(t * 0.4) * upper * (1.0 - walk);
	float chest = smoothstep(1.0, 1.2, rest.y) * (1.0 - smoothstep(1.3, 1.45, rest.y));
	v.z += 0.004 * sin(t * 1.6) * chest * sign(rest.z - mid_z) * (limb == 0 ? 1.0 : 0.0) * (1.0 - walk);
	v.y -= 0.38 * sit;
	VERTEX = v;
	NORMAL = normalize(n);

	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
