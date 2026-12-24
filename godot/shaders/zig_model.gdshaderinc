// The Zig game's models (src/viewer/shaders/model.vert and model.frag)
// lit the 0.3.1 way: Godot's sun and shadows for the key light, the
// sky-and-ground hemisphere as emission (common.gdshaderinc hemi), Filmic
// tone mapping and the grade in the environment. Zig sends one MultiMesh
// instance per placement: only its transform. The rest (gait, look, tint,
// kind and first joint) is in inst_tex at draw_start + INSTANCE_ID, since
// the Compatibility renderer keeps MultiMesh custom data too coarsely.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray surface_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D scale_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D scale_normal : hint_normal, filter_linear_mipmap, repeat_enable;
// 0 = non-world, 1 = world, 2 = architecture, 3 = interior.
uniform int world_mode = 0;
uniform bool has_albedo = true;
// 2048 wide: four texels per instance (gait, look, tint, kind and first
// joint), 512 a row.
uniform sampler2D inst_tex : filter_nearest, repeat_disable;
// 768 wide: three rows of a 3x4 joint matrix per joint, 256 a row.
uniform sampler2D bones_tex : filter_nearest, repeat_disable;
uniform vec4 base_color = vec4(1.0);
uniform float cutoff = 0.0;
uniform float normal_amount = 0.0;
uniform float orm_amount = 0.0;
uniform int finish = 0;
// Simulation seconds (wind and breathing clocks). One global write a frame
// instead of one per material.
global uniform float model_seconds;
// The draw's first instance in Zig's visible list (one per MultiMesh).
uniform int draw_start = 0;

varying flat int kind;
varying flat vec4 look;
varying vec4 paint;
varying vec3 mask;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 lpos;
varying flat vec3 lnrm;
varying vec2 surf_uv2;

vec4 inst_texel(int index, int lane) {
	int t = index * 4 + lane;
	return texelFetch(inst_tex, ivec2(t % 2048, t / 2048), 0);
}

vec4 joint_row(int joint, int row) {
	int t = joint * 3 + row;
	return texelFetch(bones_tex, ivec2(t % 768, t / 768), 0);
}


vec3 lin_to_srgb(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// --- People (src/viewer/shaders/people.vert.glsl and people.frag.glsl) -------

void personJoint(inout vec2 v, inout vec2 n, vec2 pivot, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	mat2 turn = mat2(vec2(c, s), vec2(-s, c));
	v = pivot + turn * (v - pivot);
	n = turn * n;
}

vec4 personArm(int pose, bool left, out float turn) {
	turn = 0.0;
	if (pose == 1) {
		return vec4(-0.12, 0.25, 0.72, 1.3);
	} else if (pose == 2) {
		turn = 1.2;
		return vec4(0.32, left ? 1.5 : 1.72, 0.0, 0.0);
	} else if (pose == 3) {
		return left ? vec4(0.0) : vec4(1.3, 0.12, 0.0, 0.0);
	} else if (pose == 4) {
		turn = 0.42;
		return vec4(0.95, 2.05, 0.0, 0.0);
	} else if (pose == 5) {
		turn = left ? 0.55 : 0.0;
		return left ? vec4(1.15, 2.0, 0.0, 0.0) : vec4(0.0);
	} else if (pose == 6) {
		return vec4(-0.34, -0.1, 0.0, 0.75);
	} else if (pose == 7) {
		return vec4(2.65, 0.35, 0.0, 0.0);
	} else if (pose == 8) {
		return vec4(0.5, 0.55, 0.0, 0.0);
	}
	return vec4(0.0);
}

void posePerson(inout vec3 pos, inout vec3 normal, vec2 uv2, vec4 color,
		vec4 gait, vec4 plook, float sec) {
	vec3 rest = pos;
	int limb = int(floor(uv2.x));
	float weight = clamp(fract(uv2.x) * 4.0, 0.0, 1.0);
	float pivot = color.a * 2.0;
	float stride = gait.y;
	float mid_z = gait.z;
	float arm_x = gait.w;
	int pose = (int(plook.y) >> 6) & 15;
	bool patient = pose == 9;
	float look_k = stride <= 0.0 && !patient ? plook.w : 0.0;
	float phase = look_k > 0.0 ? 0.0 : gait.x;
	float look_yaw = plook.z;
	int za = int(plook.x);
	int wa = int(plook.y);
	int seed = (za >> 7) & 15;

	float own = float((seed & 7) > 0);
	float h1 = fract(float(seed & 7) * 0.37 + 0.13);
	float h2 = fract(float(seed & 7) * 0.61 + 0.29);
	float h3 = fract(float(seed & 7) * 0.83 + 0.57);
	float arm_k = mix(1.0, mix(0.55, 1.3, h1), own);
	float carry = mix(0.0, mix(-0.05, 0.4, h2), own);
	float lean_k = mix(0.0, mix(-0.03, 0.05, h3), own);
	float bounce_k = mix(1.0, mix(0.6, 1.5, h2), own);
	float roll_k = mix(1.0, mix(0.6, 1.6, h3), own);
	float skip = float((seed & 8) != 0);
	float walk = smoothstep(0.0, 0.2, stride);
	float run = smoothstep(0.46, 0.6, stride);
	float sn = stride / 0.42;
	float t = sec + float(seed) * 1.7 + float(za & 127) * 0.37 + float(wa & 63) * 0.91;
	float sit = patient ? plook.z : float(pose == 8) * (1.0 - walk);

	if (limb >= 1 && limb <= 4) {
		bool left = limb == 1 || limb == 3;
		float p = phase + (left ? 0.0 : 3.141592654);
		float below = weight * (1.0 - smoothstep(uv2.y - 0.035, uv2.y + 0.035, rest.y));
		float swing;
		float bend;
		float twist = 0.0;
		float spread = 0.0;
		float side = sign(rest.x);
		if (limb <= 2) {
			swing = -(sin(p) + 0.22 * walk) * stride;
			float lift = pow(max(0.0, cos(p + 0.5)), 1.4);
			float land = pow(max(0.0, -sin(p + 0.5)), 4.0);
			bend = stride * (0.06 + (1.75 + 1.2 * run + 0.5 * skip) * lift + 0.3 * land);
			swing = mix(swing, -1.45, sit);
			bend = mix(bend, 1.45, patient ? plook.w : sit);
			float foot = (1.0 - smoothstep(0.075, 0.115, rest.y)) * weight;
			float toes = -0.55 * bend * smoothstep(-0.2, 0.5, cos(p))
					+ 0.35 * stride * pow(max(0.0, sin(p)), 2.0);
			personJoint(pos.yz, normal.yz, vec2(0.085, mid_z - 0.02), toes * foot);
		} else {
			float sw = sin(p) * stride * (0.62 + 0.5 * run + 0.3 * skip) * arm_k;
			float bw = mix(-0.26 - carry - max(0.0, -sw) * 0.9, -1.25 - 0.25 * sin(p), run);
			float si = 0.03 * sin(t * 0.8 + (left ? 0.0 : 2.1));
			float bi = -0.14 - 0.05 * sin(t * 0.6 + (left ? 0.0 : 1.3));
			swing = mix(si, sw, walk);
			bend = mix(bi, bw, walk);
			if (pose > 0 && walk < 1.0) {
				float turn;
				vec4 a = personArm(patient ? 8 : pose, left, turn);
				float amount = patient ? sit : 1.0 - walk;
				if (pose == 3 || pose == 4 || pose == 5 || pose == 7) {
					amount *= smoothstep(-0.25, 0.25, sin(t * 0.42 + float(seed) * 0.9));
				}
				if (pose == 7) a.z += 0.12 * sin(t * 7.0 + (left ? 0.0 : 1.6));
				if (any(notEqual(a, vec4(0.0)))) {
					swing = mix(swing, -a.x, amount);
					bend = mix(bend, -a.y, amount);
					personJoint(pos.xy, normal.xy, vec2(side * arm_x, uv2.y), -side * a.w * amount * below);
					twist = -side * turn * amount * weight;
					spread = side * a.z * amount * weight;
				}
			}
		}
		personJoint(pos.yz, normal.yz, vec2(uv2.y, mid_z), bend * below);
		if (twist != 0.0) personJoint(pos.zx, normal.zx, vec2(mid_z, side * arm_x), twist);
		personJoint(pos.yz, normal.yz, vec2(pivot, mid_z), swing * weight);
		if (spread != 0.0) personJoint(pos.xy, normal.xy, vec2(side * arm_x * 0.85, pivot), spread);
	}

	float twist = sin(phase) * stride * (0.22 + 0.1 * run) * roll_k;
	if (limb == 5) {
		float about = 0.55 * sin(t * 0.27) * smoothstep(-0.2, 0.6, sin(t * 0.13 + 1.3));
		float held = look_yaw * 0.78 + 0.07 * sin(t * 0.5);
		float yaw = mix(mix(about, held, look_k), -twist, walk);
		float nod = mix(0.06 * sin(t * 0.31) - 0.02, 0.035 * sn * sin(2.0 * phase) - 0.1 * run, walk)
				+ lean_k * 1.5;
		personJoint(pos.yz, normal.yz, vec2(pivot, mid_z), nod * weight);
		personJoint(pos.zx, normal.zx, vec2(mid_z, 0.0), yaw * weight);
	}
	if (limb != 1 && limb != 2) {
		float a = (twist + look_yaw * look_k * 0.22) * smoothstep(0.9, 1.42, rest.y);
		personJoint(pos.zx, normal.zx, vec2(mid_z, 0.0), a);
	}

	float upper = smoothstep(0.35, 0.95, rest.y);
	pos.x -= 0.02 * sn * cos(phase) * upper * walk * roll_k;
	pos.z += (0.06 * sn + 0.2 * run + lean_k) * max(rest.y - 0.9, 0.0) * upper * walk;
	pos.z += lean_k * 0.6 * max(rest.y - 0.9, 0.0) * upper * (1.0 - walk);
	pos.y -= 0.9 * (1.0 - cos(stride * abs(sin(phase))));
	pos.y += (0.05 * run + 0.012 * (bounce_k - 1.0) * walk + 0.07 * skip * walk) * abs(cos(phase));
	pos.x += 0.012 * sin(t * 0.4) * upper * (1.0 - walk);
	float chest = smoothstep(1.0, 1.2, rest.y) * (1.0 - smoothstep(1.3, 1.45, rest.y));
	if (limb == 0) pos.z += 0.004 * sin(t * 1.6) * chest * sign(rest.z - mid_z) * (1.0 - walk);
	pos.y -= 0.38 * sit;
	normal = normalize(normal);
}

const uint PERSON_SHIRTS[16] = uint[16](
	0x9e503fu, 0x4f6a86u, 0xc6974fu, 0x3f7f6du, 0xe9dcc0u, 0x6a6590u, 0xc6974fu, 0x3f7f6du,
	0xb67a6eu, 0x3a3936u, 0x4f6a86u, 0xb9a77au, 0xb9a77au, 0x9e503fu, 0xa8996bu, 0x3d72c6u);
const uint PERSON_PANTS[8] = uint[8](
	0x4f6a86u, 0xb9a77au, 0x3a3936u, 0x6a6590u, 0x3a3936u, 0x3f7f6du, 0x9e503fu, 0xe9dcc0u);
const uint PERSON_SKIN[6] = uint[6](
	0xf4ccadu, 0xe5b28cu, 0xc6916bu, 0x9e6d4cu, 0x724c33u, 0x513526u);
const uint PERSON_HAIR[8] = uint[8](
	0x110f0cu, 0x332114u, 0x603d21u, 0x7f3819u, 0xc69e56u, 0xe5cc8cu, 0x8c8984u, 0xdbd8d3u);

vec3 personColor(uint rgb) {
	return vec3(float(rgb >> 16u), float((rgb >> 8u) & 255u), float(rgb & 255u)) / 255.0;
}

vec3 paintPerson(vec3 albedo, vec3 pmask, vec3 complexion, vec4 plook) {
	int za = int(plook.x);
	int wa = int(plook.y);
	vec3 shirt = personColor(PERSON_SHIRTS[za & 15]);
	vec3 pants = personColor(PERSON_PANTS[(za >> 4) & 7]);
	vec3 skin = personColor(PERSON_SKIN[min(wa & 7, 5)]);
	vec3 hair = personColor(PERSON_HAIR[(wa >> 3) & 7]);
	float light = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
	vec3 c = mix(albedo, shirt * (0.40 + light), pmask.r * 0.72);
	c = mix(c, pants * (0.40 + light), pmask.g * 0.63);
	c = mix(c, hair * (0.35 + light), pmask.b * 0.60);
	vec3 face = skin * (complexion.y * 1.55) + vec3(0.89, 0.84, 0.75) * (1.0 - complexion.z);
	return mix(c, face, complexion.x);
}

// --- Livestock (src/viewer/shaders/model.vert poseLivestock) -----------------

void poseLivestock(inout vec3 p, inout vec3 n, inout vec3 paint_rgb, vec2 rig,
		vec4 motion, vec4 frame, uint number, float build, float sec) {
	vec3 position = p;
	float hip = frame.x;
	// build: the fraction how far it swims, the whole part its limp and how
	// wasted it is (`stockBuild` in models.zig).
	float whole = floor(build);
	float swim = min(1.0, (build - whole) / 0.99);
	float gaunt = floor(whole / 16.0) / 15.0;
	float limp = mod(whole, 16.0) / 15.0;
	float t = pow(abs(rig.x), 1.25) * smoothstep(0.08, 0.19, abs(p.z));
	float front = sign(p.z);
	float side = (number & 1u) == 0u ? 1.0 : -1.0;
	// Days of hunger narrow the trunk and draw the belly up. The hips,
	// shoulders, legs and skull keep their size, so they stand out.
	float trunk = gaunt * (1.0 - t) * (1.0 - min(1.0, abs(rig.y))) * (1.0 - 0.6 * smoothstep(0.10, 0.30, abs(p.z)));
	p.x *= 1.0 - 0.38 * trunk;
	p.y += 0.30 * trunk * max(0.0, 1.45 * hip - p.y);
	float fall = frame.w;
	float fold = smoothstep(0.0, 0.56, fall);
	// motion.w: whole part the mud, fraction how far it is lying down, or
	// when negative how far through a rearing strike (Animals.stockRear).
	float coded = abs(motion.w);
	float rear = motion.w < 0.0 ? fract(coded) : 0.0;
	float lie = mix(motion.w < 0.0 ? 0.0 : fract(coded), 0.70, fold);
	float stride = motion.y * (1.0 - fold);
	float stepSize = smoothstep(0.0, 0.34, stride) * (1.0 - lie);
	float run = smoothstep(0.46, 0.73, stride);
	float a = motion.x * 6.283185307;
	float mud = floor(coded + 0.001) / 15.0 * clamp(1.15 - p.y / (hip * 2.4), 0.25, 1.0);
	paint_rgb = mix(paint_rgb, vec3(0.28, 0.22, 0.15), mud * 0.72);

	float seed = float(number % 199u) * 2.399963;
	float clock = sec * (6.283185307 / 4096.0);
	float breath = sin(clock * 1293.0 + seed) * (1.0 - fold);
	float glance = sin(clock * 754.0 + seed) * smoothstep(0.20, 0.94, sin(clock * 405.0 + seed));
	float quiet = 1.0 - clamp(abs(motion.z) + stride, 0.0, 1.0);
	float turn = rig.y * mix(0.23 * glance * quiet + 0.055 * stepSize * sin(a), -side * 0.10, fold);
	mat2 yaw = mat2(vec2(cos(turn), -sin(turn)), vec2(sin(turn), cos(turn)));
	p.xz = vec2(0.0, frame.z) + yaw * (p.xz - vec2(0.0, frame.z));
	n.xz = yaw * n.xz;
	float down = rig.y * mix(motion.z * 0.95 + 0.09 * stepSize * sin(2.0 * a - 0.6)
			+ 0.035 * breath, 0.58, smoothstep(0.04, 0.74, fall));
	down += rig.y * 0.30 * limp * stepSize * max(0.0, sin(a));
	down = mix(down, -0.37 * rig.y, swim);
	mat2 nod = mat2(vec2(cos(down), sin(down)), vec2(-sin(down), cos(down)));
	p.yz = frame.yz + nod * (p.yz - frame.yz);
	n.yz = nod * n.yz;
	float toss = max(0.0, -motion.z) * (1.0 - fold);
	p.z += toss * (1.0 - t) * (0.21 + rig.y * 0.18);
	p.y += toss * (1.0 - t) * (0.04 + 0.06 * p.z);

	bool diagonal = (rig.x == 0.0 ? position.x * front : rig.x) < 0.0;
	float phase = fract(motion.x + (diagonal ? 0.5 : 0.0) - front * (0.125 - 0.08 * run));
	float duty = mix(0.48, 0.245, run);
	float swing = clamp((phase - duty) / (1.0 - duty), 0.0, 1.0);
	float arc = 4.0 * swing * (1.0 - swing);
	arc *= arc;
	float reach = stepSize * mix(0.55, 0.90, run) * (duty - 2.0 * phase + 2.0 * smoothstep(0.0, 1.0, swing));
	reach += front * stepSize * (0.012 + 0.10 * run);
	reach -= front * 0.84 * max(0.0, front * reach - 0.26);
	float root = smoothstep(0.09, 0.23, abs(position.z)) * (1.0 - smoothstep(0.33, 0.43, abs(position.z)));
	root *= smoothstep(0.015, 0.07, abs(position.x)) * (1.0 - smoothstep(hip, hip * 1.6, position.y));
	p.z += 0.22 * root * (1.0 - t) * reach * (1.0 - swim);
	float lift = hip * mix(0.25, 0.41, run) * stepSize * arc;
	float chest = smoothstep(-0.25, 0.25, position.z);
	float load = cos(2.0 * a + mix(1.1, -1.1, chest) * (1.0 - run));
	float bob = hip * (stepSize * (0.03 + 0.045 * run) * load + 0.019 * breath - 0.82 * lie);
	// Lame in a foreleg, it drops its shoulders and nods each time that leg
	// takes the weight.
	float falter = limp * stepSize * (1.0 - swim);
	float give = max(0.0, sin(a));
	bob -= hip * 0.20 * falter * give * (0.35 + 0.65 * chest);

	float upper = smoothstep(-0.04, 0.04, position.x * side);
	float settle = smoothstep(0.35, 0.94, fall);
	float bend = front * hip * (0.21 * stepSize * arc + 0.37 * lie + 0.06 * upper * settle);
	reach -= front * hip * (0.32 * lie + (0.36 * upper - 0.10) * settle);
	lift += hip * (0.08 + 0.14 * upper) * settle;
	if (swim > 0.0) {
		float stroke = a + clock * 4221.0 + seed + (diagonal ? 3.141593 : 0.0) + 0.45 * front;
		float pull = sin(stroke);
		float recovery = 0.5 + 0.5 * cos(stroke);
		float drive = 0.45 + 0.55 * stepSize;
		reach = mix(reach, hip * (0.45 * pull * drive - 0.18), swim);
		lift = mix(lift, hip * (0.23 + 0.33 * recovery), swim);
		bend = mix(bend, front * hip * (0.16 + 0.18 * recovery), swim);
		bob = mix(bob, hip * (-0.22 + 0.057 * breath + 0.047 * cos(2.0 * stroke)), swim);
	}
	float hoof = smoothstep(0.78, 0.92, t);
	p.z += mix(t * reach + 4.0 * t * (1.0 - t) * bend, reach, hoof);
	p.y += mix(bob, lift, t);
	if (t > 0.0)
		n.y = mix((n.y * hip + n.z * (reach + 4.0 * (1.0 - 2.0 * t) * bend)) / (hip + bob - lift), n.y, hoof);
	p.x += hip * (1.0 - t) * (0.063 * stepSize * sin(a + 1.5 * chest) + 0.025 * breath * clamp(position.x / hip * 3.0, -1.0, 1.0));

	if (rear > 0.0) {
		// Up on the hind legs with the front legs folded, then down with
		// the front hooves struck ahead at contact (0.34 of the strike).
		float up = smoothstep(0.0, 0.22, rear) * (1.0 - smoothstep(0.24, 0.36, rear));
		float tuck = smoothstep(0.02, 0.2, rear) * (1.0 - smoothstep(0.22, 0.32, rear));
		float strike = smoothstep(0.22, 0.34, rear) * (1.0 - smoothstep(0.46, 0.85, rear));
		float fore = position.z > 0.0 ? 1.0 : 0.0;
		p.z += fore * hip * (t * (0.36 * strike - 0.30 * tuck) + 4.0 * t * (1.0 - t) * 0.16 * tuck);
		p.y += fore * hip * t * (0.42 * tuck + 0.06 * strike);
		// Pitch about the hind hips. The hind hooves stay planted.
		float angle = 0.85 * up * (1.0 - (1.0 - fore) * t);
		float c = cos(angle), s = sin(angle);
		mat2 pitch = mat2(vec2(c, -s), vec2(s, c));
		vec2 pivot = vec2(hip, -0.29);
		p.yz = pivot + pitch * (p.yz - pivot);
		n.yz = pitch * n.yz;
	}

	if (fall > 0.0) {
		p.y -= hip * (0.14 + 0.13 * upper) * settle * 4.0 * t * (1.0 - t);
		float roll = smoothstep(0.22, 0.90, fall);
		float angle = side * (1.45 * roll + 0.08 * sin(3.14159265 * settle));
		float c = cos(angle), s = sin(angle);
		mat2 tip = mat2(vec2(c, s), vec2(-s, c));
		float support = max(0.45, (0.87 - 0.08 * settle) * c + 0.303 * abs(s));
		p.xy = tip * (p.xy - vec2(0.0, hip * 0.87)) + vec2(0.0, hip * support);
		n.xy = tip * n.xy;
		p.y = max(p.y, 0.0);
	}
}

// --- Fish (src/viewer/shaders/fish.glsl) -------------------------------------

void poseFish(inout vec3 p, inout vec3 n, inout vec3 pigment, vec4 swim, float sec) {
	float clockAngle = sec * (6.283185307 / 4096.0);
	float a = clockAngle * swim.y + swim.z;
	vec2 radial = vec2(cos(a), sin(a));
	mat2 heading = mat2(radial, vec2(-radial.y, radial.x)) * sign(swim.y);

	float beat = clockAngle * 4563.0 + swim.z * 5.0 + p.z * 4.0;
	float tail = max(0.3 - p.z, 0.0);
	p.x += 0.12 * tail * sin(beat);
	if (tail > 0.0) n.z -= n.x * 0.12 * (4.0 * tail * cos(beat) - sin(beat));

	if (swim.w > 0.0) {
		float k = fract(sec * (57.0 / 4096.0) + swim.z * 0.37) * (4096.0 / 57.0);
		if (k < 1.0) {
			float pitch = 0.9 * (1.0 - 2.0 * k) * smoothstep(0.0, 0.18, min(k, 1.0 - k));
			mat2 tip = mat2(vec2(cos(pitch), -sin(pitch)), vec2(sin(pitch), cos(pitch)));
			p.yz = tip * p.yz;
			n.yz = tip * n.yz;
			p.y += 1.6 * sin(3.141592654 * k);
		}
	}
	p.xz = radial * swim.x + heading * p.xz;
	n.xz = heading * n.xz;
	float exposed = smoothstep(-0.12, 0.04, p.y - abs(swim.w));
	pigment *= mix(vec3(0.36, 0.44, 0.50), vec3(1.0), exposed);
}

void vertex() {
	int index = draw_start + INSTANCE_ID;
	vec4 info = inst_texel(index, 3);
	kind = int(info.x + 0.5);
	int first_joint = int(info.y + 0.5);
	vec4 gait = inst_texel(index, 0);
	look = inst_texel(index, 1);
	vec4 tint = inst_texel(index, 2);
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	paint = tint * COLOR;
	mask = vec3(0.0);
	if (kind == 1 || kind == 8) {
		// Skinning, as the browser does: the palette is Zig's.
		ivec4 j = ivec4(CUSTOM0 + 0.5) + ivec4(first_joint);
		vec4 w = CUSTOM1;
		vec4 r0 = joint_row(j.x, 0) * w.x + joint_row(j.y, 0) * w.y + joint_row(j.z, 0) * w.z + joint_row(j.w, 0) * w.w;
		vec4 r1 = joint_row(j.x, 1) * w.x + joint_row(j.y, 1) * w.y + joint_row(j.z, 1) * w.z + joint_row(j.w, 1) * w.w;
		vec4 r2 = joint_row(j.x, 2) * w.x + joint_row(j.y, 2) * w.y + joint_row(j.z, 2) * w.z + joint_row(j.w, 2) * w.w;
		vec4 h = vec4(p, 1.0);
		p = vec3(dot(r0, h), dot(r1, h), dot(r2, h));
		n = vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n));
		if (kind == 8) {
			// A rigged guest or worker (item-195): painted and lit as the crowd.
			kind = 2;
			paint = tint;
			mask = vec3(COLOR.rg, float(UV2.y < 0.0));
		} else if (look.y > 0.0) {
			mask.x = VERTEX.y;
		}
	} else if (kind == 2) {
		paint = tint;
		mask = vec3(COLOR.rg, float(UV2.y < 0.0));
		posePerson(p, n, UV2, COLOR, gait, look, model_seconds);
	} else if (kind == 4) {
		poseLivestock(p, n, paint.rgb, UV2, gait, look, uint(max(0.0, info.z) + 0.5), info.w, model_seconds);
	} else if (kind == 6) {
		poseFish(p, n, paint.rgb, gait, model_seconds);
	} else if (kind == 7) {
		mask = p;
	} else if (kind == 0) {
		mask.x = floor(UV2.x + 0.5);
	}
	lpos = p;
	lnrm = n;
	surf_uv2 = UV2;
	VERTEX = p;
	NORMAL = n;
	wpos = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
	if (kind == 3) {
		// Trees: seed lean and wind as model.vert does.
		vec3 root = MODEL_MATRIX[3].xyz;
		mask = vec3(wpos.x, wpos.y - root.y, wpos.z);
		float crown = smoothstep(0.06, 0.97, mask.y * look.z);
		vec3 moved = wpos;
		moved.xz += crown * (wpos.xz - root.xz) * gait.z;
		moved.xz += mask.y * crown * gait.xy * (0.054 * gait.w);
		paint.rgb *= vec3(1.0 + gait.z, 1.0 + 0.3 * gait.z, 1.0 - 0.8 * gait.z);
		float flex = max(0.0, mask.y - 0.9) * wind_strength;
		vec2 phase = mod(model_seconds, 4096.0) * (6.2831853 / 4096.0) * vec2(652.0, 587.0);
		vec2 gust = sin(phase + root.xz * vec2(0.21, 0.17) + vec2(0.0, 1.5707963));
		moved.xz += flex * vec2(0.030, 0.018) * gust;
		VERTEX = (inverse(MODEL_MATRIX) * vec4(moved, 1.0)).xyz;
		wpos = moved;
	}
	wnrm = normalize(mat3(MODEL_MATRIX) * n);
}

#include "res://shaders/tree_crown.gdshaderinc"

float _leaf_hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float _leaf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(
			mix(_leaf_hash(i), _leaf_hash(i + vec2(1.0, 0.0)), t.x),
			mix(_leaf_hash(i + vec2(0.0, 1.0)), _leaf_hash(i + vec2(1.0, 1.0)), t.x),
			t.y);
}

// A tree's leaf alpha after browsing and dying (shared by the cutout pass
// and its sun shadow caster).
float leaf_alpha(float alpha, bool green) {
	// Browsing mask: stripped leaves disappear lower half first (browse.glsl:18-26).
	if (look.x > 0.01 && green) {
		float up = clamp(mask.y * look.z, 0.0, 1.0);
		if (_leaf_noise(mask.xz * 2.85 + mask.y * vec2(2.2, -1.3)) < look.x * 1.35 - up * 0.65) {
			alpha = 0.0;
		}
	}
	// Dead snag loses green leaves.
	if (look.y > 0.005 && green && (1.0 - smoothstep(0.03, 0.12, 1.0 - look.y)) > 0.5) {
		alpha = 0.0;
	}
	return alpha;
}

void shade(out vec3 albedo, out float alpha, out vec3 emission, out float rough, out float metal, out float spec, out vec3 view_normal,
		vec2 uv, vec3 view_dir, mat4 inv_view, mat4 view, vec3 vnormal, vec3 vertex) {
	// Derivatives first, in uniform control flow (see tree_lod).
	float leaf_lod = tree_lod(uv);
	vec4 dye = has_albedo ? (kind == 3 ? tree_dye(uv) : texture(albedo_tex, uv)) : vec4(1.0);
	vec3 orm = mix(vec3(1.0, 0.84, 0.0), texture(orm_tex, uv).rgb, orm_amount);
	alpha = dye.a * paint.a * base_color.a;
	spec = 0.3;
	bool is_world_surface = kind == 0 && (world_mode > 0 || !has_albedo);
	bool is_arch = world_mode == 2 || world_mode == 3;
	bool is_interior = world_mode == 3;
	vec3 raw_pigment = clamp(paint.rgb * base_color.rgb, vec3(0.0), vec3(1.0));
	vec3 raw_base = dye.rgb;
	if (kind == 2) {
		vec3 person_in = OUTPUT_IS_SRGB ? raw_base : lin_to_srgb(raw_base);
		raw_base = paintPerson(person_in, mask, texture(normal_tex, uv).rga, look);
	}
	if (kind == 1 && look.y > 0.0) {
		float soil = look.y * (1.0 - smoothstep(0.1, 0.6, mask.x));
		raw_base *= mix(vec3(1.0), vec3(0.42, 0.34, 0.26), soil);
		orm.g = min(1.0, orm.g + 0.2 * soil);
	}
	bool green_leaf = kind == 3 && dye.g > max(dye.r, dye.b) + 0.01;
	if (kind == 3) {
		if (look.x > 0.01 && green_leaf) {
			raw_base *= mix(vec3(1.0), vec3(1.05, 0.92, 0.70), look.x * 0.6);
		}
		if (look.y > 0.005 && green_leaf) {
			raw_base *= mix(vec3(1.0), vec3(1.12, 0.98, 0.55), look.y * 0.75);
		}
	}
	float layer_f = kind == 0 ? floor(surf_uv2.x + 0.5) : 0.0;
	int layer = int(layer_f);
	vec3 c = to_output(clamp(raw_base * raw_pigment, vec3(0.0), vec3(1.0)));
	vec3 n = normalize(vnormal);
	if (kind == 3) {
		// Thin twigs: a triangle of a twig's tube (and more so of the mid and
		// low levels' flattened twigs) can have vertex normals that point
		// apart, so the interpolated normal shrinks to nothing inside it.
		// Normalizing that gave stray bright pixels in the crowns on Intel
		// (Matt, 2026-12-20, "a weird sparkle"). Fall back to the face there.
		vec3 face = cross(dFdx(vertex), dFdy(vertex));
		face *= dot(face, view_dir) < 0.0 ? -1.0 : 1.0;
		float keep_n = smoothstep(0.25, 0.6, length(wnrm));
		vec3 safe = keep_n > 0.0 && length(vnormal) > 0.5 ? n : vec3(0.0);
		n = normalize(mix(normalize(face + vec3(0.0, 0.0, 1e-6)), safe, keep_n));
	}
	vec3 glow = vec3(0.0);
	rough = layer == 4 ? 0.46 : max(0.2, orm.g);
	metal = orm.b;
	if (is_world_surface) {
		// Ported from 0.3.1 world_surface.gdshaderinc: non-arch world mode
		// (world_mode == 1) always converts sRGB to linear; arch/interior
		// modes (2/3) honor OUTPUT_IS_SRGB.
		vec3 wc = is_arch ? to_output(raw_pigment) : srgb_to_lin(raw_pigment);
		if (has_albedo && layer != 14 && layer != 15) {
			vec3 tinted = clamp(raw_base * raw_pigment, vec3(0.0), vec3(1.0));
			wc = is_arch ? to_output(tinted) : srgb_to_lin(tinted);
		}
		rough = 0.85;
		spec = 0.25;
		bool is_paint = layer_f > 12.5 && layer_f < 15.5;
		bool is_sign = abs(layer_f - 14.0) < 0.5 || abs(layer_f - 15.0) < 0.5;
		vec3 an = abs(lnrm);
		vec2 puv = an.y > 0.55 ? lpos.zx : (an.x > an.z ? lpos.zy : lpos.xy);
		puv = (surf_uv2.y > 0.5 && !is_sign) ? puv.yx : puv;
		float sign_frac = surf_uv2.x - layer_f;
		vec2 tuv = is_sign
				? (abs(sign_frac) > 0.001 ? vec2(sign_frac / 0.98 + 0.5, surf_uv2.y) : uv)
				: puv * 0.5;
		float d = (is_sign && has_albedo)
				? texture(albedo_tex, uv).r
				: texture(surface_tex, vec3(tuv, clamp(layer_f, 0.0, 17.0))).r;
		if (is_interior && abs(layer_f - 9.0) < 0.5) {
			// Honed indoor tile floor with shallow grout.
			vec2 tile = puv * 2.0;
			vec2 edge = min(fract(tile), 1.0 - fract(tile));
			vec2 grout = 1.0 - smoothstep(vec2(0.004), vec2(0.014) + fwidth(tile), edge);
			float fade = 1.0 - smoothstep(0.08, 0.4, max(fwidth(tile.x), fwidth(tile.y)));
			d = 0.51 - 0.055 * max(grout.x, grout.y) * fade;
		} else if (is_arch && (abs(layer_f - 8.0) < 0.5 || abs(layer_f - 5.0) < 0.5)) {
			// Softened plaster and stone indoors and on architecture.
			d = mix(0.5, d, 0.32);
		}
		if (is_interior && abs(layer_f - 11.0) < 0.5 && surface_detail > 0.5) {
			// Over-under willow/reed weave filtered back to a uniform tone.
			vec2 reed = puv * vec2(16.0, 40.0);
			vec2 crown = 1.0 - abs(fract(reed) * 2.0 - 1.0);
			float over = mod(floor(reed.x) + floor(reed.y), 2.0);
			float strand = mix(sqrt(crown.y), sqrt(crown.x), over * smoothstep(0.32, 0.68, crown.x));
			float fade = smoothstep(0.30, 1.0, max(fwidth(reed.x), fwidth(reed.y)));
			d = mix(0.33 + 0.26 * strand + 0.08 * d, 0.53, fade);
		}
		if (is_paint) {
			vec3 white_paint = to_output(vec3(0.86, 0.85, 0.80));
			wc = d > 0.5 ? mix(wc, white_paint, d * 2.0 - 1.0) : wc * d * 2.0;
		} else if (abs(layer_f - 7.0) < 0.5) {
			// Glass: dark, glossy, reflecting sky with faint streaks.
			vec3 wn_g = normalize((inv_view * vec4(n, 0.0)).xyz);
			vec3 view_w = (inv_view * vec4(view_dir, 0.0)).xyz;
			vec3 r = reflect(-view_w, wn_g);
			float sky_r = smoothstep(-0.25, 0.7, r.y);
			float streak = smoothstep(0.75, 1.0, sin((lpos.x + lpos.z) * 2.2 + lpos.y * 2.8) * 0.5 + 0.5);
			glow = amb_sky * (0.25 + 1.3 * sky_r + 0.5 * streak * sky_r);
			wc *= 0.35;
			rough = 0.08;
			spec = 0.9;
		} else if (surface_detail > 0.5) {
			wc *= d * 2.0;
			if (layer_f > 3.5 && layer_f < 4.5) {
				rough = 0.45;
				spec = 0.6;
			}
			rough = min(1.0, rough + (0.5 - d) * 0.3);
			vec3 dpx = dFdx(vertex);
			vec3 dpy = dFdy(vertex);
			vec3 r1 = cross(dpy, n);
			vec3 r2 = cross(n, dpx);
			float det = dot(dpx, r1);
			float bump = is_interior ? 0.002 : (layer_f < 0.5 ? 0.004 : 0.012);
			vec3 grad = sign(det) * (dFdx(d) * r1 + dFdy(d) * r2) * bump;
			n = normalize(abs(det) * n - grad);
		}
		c = wc;
	} else if (layer == 14 || layer == 15) {
		// Sign masks: the midpoint is the board color.
		float d = has_albedo ? texture(albedo_tex, uv).r : texture(surface_tex, vec3(uv, clamp(layer_f, 0.0, 17.0))).r;
		vec3 board = to_output(raw_pigment);
		vec3 white_paint = to_output(vec3(0.86, 0.85, 0.80));
		c = mix(board * min(1.0, 2.0 * d), white_paint, max(0.0, 2.0 * d - 1.0));
	}
	if (finish == 2) {
		float value = dot(c, vec3(0.299, 0.587, 0.114));
		c = mix(vec3(value), c, 0.78) * vec3(1.02, 1.0, 0.95);
	}
	bool apply_scales = kind == 1 && surface_detail > 0.5;
	if (normal_amount > 0.0 || apply_scales) {
		vec3 tn = normal_amount > 0.0
				? mix(vec3(0.0, 0.0, 1.0), texture(normal_tex, uv).rgb * 2.0 - 1.0, normal_amount)
				: vec3(0.0, 0.0, 1.0);
		if (apply_scales) {
			float dscale = look.x > 0.0 ? look.x : 20.0;
			vec2 duv = uv * dscale;
			float sd = texture(scale_tex, duv).r;
			vec3 sn = texture(scale_normal, duv).rgb * 2.0 - 1.0;
			float sw = orm.g * surface_detail;
			c *= mix(1.0, 0.7 + sd * 0.6, sw);
			tn.xy += sn.xy * sw * 0.35;
		}
		tn = normalize(tn);
		// Tangent frame from screen derivatives, as model.frag's relief().
		vec3 dx = dFdx(vertex), dy = dFdy(vertex);
		vec2 du = dFdx(uv), dv = dFdy(uv);
		float det = du.x * dv.y - du.y * dv.x;
		vec3 t = (dx * dv.y - dy * du.y) * sign(det);
		t -= n * dot(n, t);
		if (dot(t, t) > 1e-20) {
			t = normalize(t);
			vec3 b = cross(n, t) * sign(dot(cross(n, t), (dy * du.x - dx * dv.x)) * det);
			n = normalize(mat3(t, b, n) * tn);
		}
	}
	view_normal = n;
	vec3 wn = normalize((inv_view * vec4(n, 0.0)).xyz);
	float cf = cloud_factor(wpos.xz);
	albedo = c * cf;
	if (kind == 2) {
		// Match 0.3.1 person_surface.gdshaderinc.
		emission = albedo * hemi(wn);
		rough = 0.82;
		spec = 0.25;
		metal = 0.0;
	} else {
		float occlusion = is_world_surface ? 1.0 : mix(0.35, 1.0, orm.r);
		vec3 ambient = hemi(wn);
		if (kind == 3 && surf_uv2.y > 0.5) crown_light(ambient, alpha, leaf_lod, wn, surf_uv2.x, green_leaf);
		if (is_interior && OUTPUT_IS_SRGB) {
			ambient = sqrt(ambient);
		}
		emission = albedo * ambient * occlusion + glow * cf;
		if (kind == 1) {
			float rim = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), 3.0);
			emission += amb_sky * rim * (0.5 + 0.5 * wn.y) * orm.g * 0.35;
			vec3 fdir = normalize(fill_dir + vec3(0.0, 0.2, 0.0));
			emission += albedo * amb_ground * 0.28 * max(0.0, dot(wn, fdir) + 0.3);
		}
	}
	if (green_leaf) {
		rough = 0.86;
		metal = 0.0;
		spec = 0.22;
	}
}
