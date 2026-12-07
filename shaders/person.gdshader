// Guests and staff (see Person). Colours come from palettes per person; the
// legs and arms swing, the body bobs, sways and twists and the head nods as
// they walk; standing, they shift their weight and look about. Faces,
// hairlines, hems, belts, shirt patterns, uniform details and soles are
// painted here rather than modelled.
// Per instance (MultiMesh custom data): x = walk phase, y = stride (radians),
// z = shirt + 16 trousers + 128 pattern + 512 sleeves,
// w = skin + 8 hair + 64 shoes + 512 hem (Person.custom).
// Per vertex: UV = (limb, hip/shoulder/neck height), UV2 = (knee or elbow
// height, part), COLOR = fixed colour or part data (Person PART_* notes).
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D palette : filter_nearest, repeat_disable;

const int P_FIXED = 0;
const int P_SHIRT = 1;
const int P_PANTS = 2;
const int P_SKIN = 3;
const int P_HAIR = 4;
const int P_FACE = 5;
const int P_TORSO = 6;
const int P_ARM = 7;
const int P_LEG = 8;
const int P_SHOE = 9;
const int P_ACCENT = 10;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 rest;          // model-space position before animation
varying vec3 hd;            // face and hair: direction from the head's centre
varying flat vec3 col_a;    // the part's main colour (sRGB)
varying flat vec3 col_b;    // second colour: trousers below the belt, skin below a hem, hair, sole
varying flat vec3 col_c;    // trim / accent / eyes
varying flat vec4 info;     // part, hem or belt height, shoulder or knee height, uniform * 4 + pattern

vec3 pal(int x, int y) {
	return texelFetch(palette, ivec2(x, y), 0).rgb;
}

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

// Person.hair_mask: how much hair covers the head in direction d.
float hair_mask(vec3 d, int style) {
	if (style == 0) {
		return 0.0;
	}
	if (style == 3) {
		float band = (1.0 - smoothstep(0.12, 0.3, d.y)) * smoothstep(-0.55, -0.38, d.y);
		return band * (1.0 - smoothstep(0.1, 0.4, d.z));
	}
	vec3 l = vec3(0.5, 0.16, -0.5);
	if (style == 2) { l = vec3(0.44, -0.45, -0.95); }
	else if (style == 4) { l = vec3(0.2, -0.5, -0.8); }
	else if (style == 5) { l = vec3(0.48, 0.02, -0.62); }
	else if (style == 6) { l = vec3(0.4, 0.12, -0.55); }
	else if (style == 7) { l = vec3(0.34, 0.12, -0.12); }
	float line = d.z >= 0.0 ? mix(l.y, l.x, smoothstep(0.0, 0.75, d.z)) : mix(l.y, l.z, smoothstep(0.0, 0.8, -d.z));
	return smoothstep(line - 0.07, line + 0.07, d.y);
}

void vertex() {
	rest = VERTEX;
	int limb = int(UV.x + 0.5);
	int part = int(UV2.y + 0.5);
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	int za = int(INSTANCE_CUSTOM.z + 0.5);
	int wa = int(INSTANCE_CUSTOM.w + 0.5);
	int shirt = za & 15;
	int pants = (za >> 4) & 7;
	int pattern = (za >> 7) & 3;
	int sleeve = (za >> 9) & 3;
	int skin = wa & 7;
	int hair = (wa >> 3) & 7;
	int shoe = (wa >> 6) & 7;
	int hem = (wa >> 9) & 3;
	bool walking = stride > 0.001;
	float sn = stride / 0.42;
	float t = TIME + phase * 5.3;   // each standing person idles on their own clock
	vec3 v = VERTEX;
	vec3 n = NORMAL;

	// Extras only some people carry (balloons, cameras).
	bool optional = (part == P_FIXED || part == P_ACCENT) && abs(COLOR.a - 0.5) < 0.1;
	if (optional && ((shirt ^ pants) & 1) == 1) {
		v = vec3(0.0, 1.0, 0.0);
	}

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
		if (rest.y < UV2.x) {
			v = rot_x(v, UV2.x, bend);
			n = rot_x(n, 0.0, bend);
		}
		v = rot_x(v, UV.y, swing);
		n = rot_x(n, 0.0, swing);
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
		v = rot_x(v, UV.y, nod);
		n = rot_x(n, 0.0, nod);
		v = rot_y(v, yaw);
		n = rot_y(n, yaw);
	}
	if (limb == 6) {
		// A balloon on its string, bobbing and trailing behind a walker.
		v += vec3(0.06 * sin(t * 1.1), 0.04 * sin(t * 1.7), 0.05 * cos(t * 0.9) - (walking ? 0.15 * sn : 0.0));
	}
	if (limb != 1 && limb != 2 && limb != 6) {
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

	// Colours.
	vec3 c_shirt = pal(shirt, 0);
	vec3 c_pants = pal(pants, 1);
	vec3 c_skin = pal(skin, 2);
	vec3 c_hair = pal(hair, 3);
	vec3 c_acc = pal((shoe + shirt * 3 + hair) & 7, 5);
	int uni = 0;
	if (part >= P_TORSO && part <= P_LEG) {
		uni = int(COLOR.g * 8.0 + 0.5);
		if (uni > 0) {
			c_shirt = pal((uni - 1) * 3, 6);
			c_pants = pal((uni - 1) * 3 + 1, 6);
			c_acc = pal((uni - 1) * 3 + 2, 6);
		}
	}
	vec3 a = COLOR.rgb;
	vec3 b = vec3(0.0);
	vec3 c = vec3(0.0);
	vec4 inf = vec4(float(part), 0.0, 0.0, 0.0);
	hd = COLOR.rgb * 2.0 - 1.0;
	if (part == P_SHIRT) {
		a = c_shirt;
	} else if (part == P_PANTS) {
		a = c_pants;
	} else if (part == P_SKIN) {
		a = c_skin;
	} else if (part == P_HAIR) {
		a = c_hair;
	} else if (part == P_ACCENT) {
		a = c_acc;
	} else if (part == P_FACE) {
		a = c_skin;
		b = c_hair;
		c = pal((hair < 3 || skin > 2) ? (hair & 1) : ((hair + shirt) & 3), 7);
		inf.y = COLOR.a * 8.0;
		inf.z = float(skin);
	} else if (part == P_TORSO) {
		a = c_shirt;
		b = c_pants;
		c = c_acc;
		inf.y = COLOR.r * 2.0;
		inf.z = COLOR.b * 2.0;
		inf.w = float(uni * 4 + pattern);
	} else if (part == P_ARM) {
		a = c_shirt;
		b = c_skin;
		c = c_acc;
		int kind = int(COLOR.r * 4.0 + 0.5);
		if (kind == 0) {
			kind = sleeve < 2 ? 1 : (sleeve == 2 ? 2 : 3);
		}
		inf.y = kind == 1 ? UV2.x + 0.13 : (kind == 2 ? -1.0 : UV2.x - 0.08);
		inf.z = COLOR.b * 2.0;
		inf.w = float(uni * 4 + pattern);
	} else if (part == P_LEG) {
		a = uni == 2 ? c_shirt : c_pants;
		b = c_skin;
		c = c_acc;
		int kind = int(COLOR.r * 4.0 + 0.5);
		float knee = UV2.x;
		if (kind == 0) {
			// Trousers, now and then cropped (never on a uniform).
			inf.y = (hem == 3 && uni == 0) ? knee - 0.15 : -1.0;
		} else if (kind == 1) {
			inf.y = hem == 2 ? knee + 0.02 : (hem == 3 ? knee + 0.22 : knee + 0.12);
		} else {
			inf.y = 9.0;
			if (hem == 3) {
				// Leggings.
				inf.y = -1.0;
				a = c_pants * 0.6;
			}
		}
		inf.z = knee;
		inf.w = float(uni * 4);
	} else if (part == P_SHOE) {
		a = COLOR.a > 0.5 ? COLOR.rgb : pal(shoe, 4);
		b = (shoe == 0 || shoe == 4) ? vec3(0.92, 0.91, 0.88) : a * 0.4;
	}
	col_a = a;
	col_b = b;
	col_c = c;
	info = inf;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Hair with strands, fading to its plain colour where they would shimmer.
vec3 hair_shade(vec3 h, vec3 d, float px) {
	float strands = sin(atan(d.x, d.z) * 26.0 + d.y * 5.0);
	return h * (0.9 + 0.12 * strands * clamp(1.0 - px * 8.0, 0.0, 1.0));
}

// Shirt patterns and uniform details.
vec3 shirt_look(vec3 s, vec3 acc, vec3 r, float sh, int code, bool arm, float aa) {
	int uni = code >> 2;
	int pat = code & 3;
	float chest = sh - 0.2;
	vec3 c = s;
	if (uni == 0) {
		if (pat == 1) {
			float f = abs(fract(r.y * 11.0) - 0.5);
			float fade = clamp(1.0 - aa * 30.0, 0.0, 1.0);
			c = mix(s, mix(s, acc, 0.45), mix(0.5, smoothstep(0.24 - aa * 11.0, 0.24 + aa * 11.0, f), fade));
		} else if (pat == 2) {
			c = mix(s, acc, smoothstep(sh - 0.1 - aa, sh - 0.1 + aa, r.y));
		} else if (pat == 3 && !arm && r.z > 0.0) {
			float d = length(vec2(r.x, r.y - chest - 0.02));
			float ring = 1.0 - smoothstep(0.055 - aa, 0.055 + aa, d);
			float hole = 1.0 - smoothstep(0.03 - aa, 0.03 + aa, d);
			c = mix(s, acc, ring * (1.0 - hole * 0.75));
		}
	} else if (uni == 1) {
		// Ranger: chest pockets with flaps, a badge, shoulder straps.
		if (!arm && r.z > 0.0) {
			vec2 q = vec2(abs(r.x) - 0.075, r.y - chest);
			float box = max(abs(q.x) - 0.042, abs(q.y) - 0.04);
			c = mix(c, s * 0.82, 1.0 - smoothstep(-aa, aa, box));
			float flap = max(abs(q.x) - 0.045, abs(q.y - 0.034) - 0.012);
			c = mix(c, acc, 1.0 - smoothstep(-aa, aa, flap));
			float badge = length(vec2(r.x - 0.075, r.y - chest - 0.08)) - 0.02;
			c = mix(c, vec3(0.92, 0.76, 0.3), 1.0 - smoothstep(-aa, aa, badge));
		}
		c = mix(c, acc, smoothstep(sh - 0.04 - aa, sh - 0.04 + aa, r.y));
	} else if (uni == 2) {
		// Mechanic's coveralls: reflective bands.
		float y0 = arm ? sh - 0.42 : chest + 0.02;
		c = mix(c, acc, 1.0 - smoothstep(0.016 - aa, 0.016 + aa, abs(r.y - y0)));
	} else if (uni == 3) {
		// Cleaner: a pale yoke and a band across the chest.
		if (!arm) {
			c = mix(c, acc, smoothstep(sh - 0.07 - aa, sh - 0.07 + aa, r.y));
			c = mix(c, acc, 1.0 - smoothstep(0.012 - aa, 0.012 + aa, abs(r.y - chest + 0.05)));
		}
	} else if (uni == 4) {
		// Tour driver: a waistcoat over the shirt, and a tie.
		if (!arm) {
			float open = r.z > 0.0 ? smoothstep(0.045 - aa, 0.045 + aa, abs(r.x)) : 1.0;
			float vest = open * (1.0 - smoothstep(sh - 0.03 - aa, sh - 0.03 + aa, r.y));
			c = mix(c, acc, vest);
			float tie = (r.z > 0.0 && r.y > chest - 0.16) ? 1.0 - smoothstep(0.011 - aa, 0.011 + aa, abs(r.x)) : 0.0;
			c = mix(c, vec3(0.14, 0.16, 0.32), tie);
		}
	}
	// A darker collar round the neck.
	if (!arm) {
		c *= 1.0 - 0.18 * smoothstep(sh + 0.02 - aa, sh + 0.02 + aa, r.y);
	}
	return c;
}

// The face (seen from the front of the head, d is the direction from its centre).
vec3 face(vec3 d, vec3 skin, vec3 hair, vec3 eye, int style, float skin_idx, float px) {
	vec3 c = skin;
	float fem = (style == 2 || style == 4 || style == 5) ? 1.0 : 0.0;
	float kid = style == 6 ? 1.0 : 0.0;
	float vis = clamp((0.16 - px) / 0.08, 0.0, 1.0);
	if (d.z > 0.25 && vis > 0.0) {
		float aa = max(px * 0.7, 0.006);
		float ax = abs(d.x);
		// Cheeks.
		float blush = 1.0 - smoothstep(0.0, 0.17, length(vec2(ax - 0.44, d.y + 0.22)));
		c = mix(c, c * vec3(1.04, 0.84, 0.82), blush * (0.3 * fem + 0.45 * kid) * vis);
		// Eyes: white, iris, a lid line on top, a glint.
		vec2 er = vec2(0.15, 0.1) * (1.0 + 0.15 * kid);
		vec2 q = vec2(ax - 0.34, d.y - 0.06);
		float sd_eye = (length(q / er) - 1.0) * er.y;
		float m_eye = 1.0 - smoothstep(-aa, aa, sd_eye);
		float sd_iris = length(q - vec2(0.0, -0.008)) - er.y * 0.92;
		float m_iris = (1.0 - smoothstep(-aa, aa, sd_iris)) * m_eye;
		float m_pupil = (1.0 - smoothstep(-aa, aa, length(q - vec2(0.0, -0.008)) - er.y * 0.45)) * m_eye;
		float m_glint = (1.0 - smoothstep(-aa, aa, length(q - vec2(-0.025 * sign(d.x), 0.022)) - 0.018)) * m_eye;
		float lid = (1.0 - smoothstep(-aa, aa, abs(sd_eye) - 0.008 - 0.01 * fem)) * smoothstep(-0.03, 0.0, q.y);
		c = mix(c, vec3(0.95, 0.94, 0.9), m_eye * vis);
		c = mix(c, eye, m_iris * vis);
		c = mix(c, vec3(0.03, 0.025, 0.02), m_pupil * vis);
		c = mix(c, vec3(1.0), m_glint * vis * 0.9);
		c = mix(c, vec3(0.08, 0.06, 0.05), lid * vis);
		// Brows, in the hair's colour (a little darker).
		vec2 bq = vec2(ax - 0.34, d.y - 0.26 + 1.2 * (ax - 0.34) * (ax - 0.34));
		float sd_brow = max(abs(bq.x) - 0.14, abs(bq.y) - (0.026 - 0.008 * fem));
		c = mix(c, hair * 0.75, (1.0 - smoothstep(-aa, aa, sd_brow)) * vis);
		// Mouth: a small smile.
		float my = d.y + 0.47 - 1.1 * d.x * d.x;
		float sd_mouth = max(ax - 0.15, abs(my) - (0.016 + 0.012 * fem));
		vec3 lip = mix(skin * vec3(0.72, 0.45, 0.42), vec3(0.72, 0.24, 0.28), 0.5 * fem);
		c = mix(c, lip, (1.0 - smoothstep(-aa, aa, sd_mouth)) * vis);
	}
	// The painted hairline under the hair shell.
	float m = hair_mask(d, style);
	float w = max(px * 2.0, 0.04);
	c = mix(c, hair_shade(hair, d, px), smoothstep(0.5 - w, 0.5 + w, m));
	return c;
}

void fragment() {
	int part = int(info.x + 0.5);
	vec3 fw = fwidth(rest);
	float px = length(fwidth(hd));
	float aa = max(max(fw.x, fw.y), 0.0015);
	vec3 c = col_a;
	if (part == P_TORSO || part == P_ARM) {
		int code = int(info.w + 0.5);
		float cut = info.y;
		vec3 shirt = shirt_look(col_a, col_c, rest, info.z, code, part == P_ARM, aa);
		vec3 lower = col_b;
		float top = cut;
		if (part == P_TORSO && cut > 0.3 && cut < 1.9) {
			// A belt between trousers and shirt (none on coveralls).
			top = cut + 0.035;
			vec3 belt = (code >> 2) == 2 ? col_a * 0.8 : vec3(0.2, 0.14, 0.1);
			lower = mix(col_b, belt, smoothstep(cut - aa, cut + aa, rest.y));
		}
		c = mix(lower, shirt, smoothstep(top - aa, top + aa, rest.y));
		// A hem shadow just below a sleeve's edge.
		if (part == P_ARM && cut > 0.0) {
			c *= 1.0 - 0.2 * (1.0 - smoothstep(0.0, 0.012 + aa, cut - rest.y)) * step(rest.y, cut);
		}
	} else if (part == P_LEG) {
		float cut = info.y;
		c = mix(col_b, col_a, smoothstep(cut - aa, cut + aa, rest.y));
		if (cut > 0.0 && cut < 2.0) {
			c *= 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.015 + aa, cut - rest.y)) * step(rest.y, cut);
		}
		if (int(info.w + 0.5) >> 2 == 2) {
			c = mix(c, col_c, 1.0 - smoothstep(0.018 - aa, 0.018 + aa, abs(rest.y - info.z + 0.14)));
		}
	} else if (part == P_SHOE) {
		c = mix(col_b, col_a, smoothstep(0.02 - aa, 0.02 + aa, rest.y));
	} else if (part == P_FACE) {
		c = face(normalize(hd), col_a, col_b, col_c, int(info.y + 0.5), info.z, px);
	} else if (part == P_HAIR) {
		c = hair_shade(col_a, normalize(hd), px);
	}
	vec3 lin = srgb_to_lin(c);
	float cf = cloud_factor(wpos.xz);
	vec3 n = normalize(wnrm);
	// A soft rim of sky light keeps figures readable against the grass.
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	ALBEDO = lin * cf;
	EMISSION = ALBEDO * hemi(n) + amb_sky * rim * 0.18;
	ROUGHNESS = part == P_HAIR ? 0.6 : 0.8;
	SPECULAR = part == P_FACE || part == P_SKIN ? 0.35 : 0.25;
}
