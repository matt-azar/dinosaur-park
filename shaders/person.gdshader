// UV holds albedo. UV2 holds weighted limb ID and bend height.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D palette : filter_nearest, repeat_disable;
uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 masks;
varying flat vec3 shirt;
varying flat vec3 pants;
varying flat vec3 skin;
varying flat vec3 hair;
varying float hair_mask;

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
	bool walking = stride > 0.001;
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
			if (walking) {
				swing = -sin(p) * stride;
				bend = stride * (0.1 + 1.5 * pow(max(0.0, cos(p)), 1.5));
			}
		} else if (walking) {
			swing = sin(p) * stride * 0.8;
			bend = -0.2 - max(0.0, -swing) * 0.9;
		} else {
			swing = 0.03 * sin(t * 0.8 + (left ? 0.0 : 2.1));
			bend = -0.14 - 0.05 * sin(t * 0.6 + (left ? 0.0 : 1.3));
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
	float twist = walking ? sin(phase) * stride * 0.22 : 0.0;
	if (limb == 5) {
		float yaw = -twist;
		float nod = 0.035 * sn * sin(2.0 * phase);
		if (!walking) {
			// Looking about: slow turns with pauses, and now and then up or down.
			yaw = 0.55 * sin(t * 0.27) * smoothstep(-0.2, 0.6, sin(t * 0.13 + 1.3));
			nod = 0.06 * sin(t * 0.31) - 0.02;
		}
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
	if (walking) {
		// Weight over the standing leg, a slight lean, and the hips dip as the
		// legs spread so both feet stay on the ground.
		v.x -= 0.02 * sn * cos(phase) * upper;
		v.z += 0.06 * sn * max(rest.y - 0.9, 0.0) * upper;
		v.y -= 0.9 * (1.0 - cos(stride * abs(sin(phase))));
	} else {
		v.x += 0.012 * sin(t * 0.4) * upper;
		// Breathing.
		float chest = smoothstep(1.0, 1.2, rest.y) * (1.0 - smoothstep(1.3, 1.45, rest.y));
		v.z += 0.004 * sin(t * 1.6) * chest * sign(rest.z) * (limb == 0 ? 1.0 : 0.0);
	}
	VERTEX = v;
	NORMAL = normalize(n);

	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float light = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, shirt * (0.40 + light), masks.r * 0.72);
	c = mix(c, pants * (0.40 + light), masks.g * 0.63);
	c = mix(c, skin * (0.32 + light), masks.b * 0.60);
	c = mix(c, hair * (0.35 + light), hair_mask * 0.60);
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.82;
	SPECULAR = 0.25;
}
