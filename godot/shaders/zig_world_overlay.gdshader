// Zig 3D dynamic overlay mesh (build/brush cursors, walk marker, measure
// tubes, seabirds, litter, room interiors/props, camp items, rain, tracks
// and drifting dust). Raw vertex colors travel in CUSTOM0 (RGBA_FLOAT), and
// unpacked vertex normals (carrying track/dust UV, shape and age data per
// src/viewer/shaders/park.vert:151-162) travel in CUSTOM1 (RGBA_FLOAT) so
// Godot does not normalize them.
shader_type spatial;
render_mode blend_mix, cull_disabled, shadows_disabled;
#include "res://shaders/common.gdshaderinc"

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 raw_color;
varying flat float marker;

void vertex() {
	raw_color = CUSTOM0;
	marker = CUSTOM0.a;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Preserve raw packed track/dust values; default lit overlays normalize wnrm.
	wnrm = (marker == -10.0 || marker == -14.0 || marker == -15.0) ? CUSTOM1.xyz : (MODEL_MATRIX * vec4(CUSTOM1.xyz, 0.0)).xyz;
}

float hashPoint(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloudNoise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(mix(hashPoint(i), hashPoint(i + vec2(1.0, 0.0)), t.x),
			mix(hashPoint(i + vec2(0.0, 1.0)), hashPoint(i + vec2(1.0, 1.0)), t.x), t.y);
}

// Ported from src/viewer/shaders/tracks.glsl.
float printOval(vec2 p, vec2 center, vec2 radii) {
	return length((p - center) / radii) - 1.0;
}

float printOpacity(vec3 uv) {
	vec2 p = uv.xy;
	float edge;
	if (uv.z < 0.5) {
		edge = printOval(p, vec2(0.5, 0.36), vec2(0.17, 0.20));
		for (int i = -1; i <= 1; ++i) {
			vec2 axis = vec2(0.47942554 * float(i), i == 0 ? 1.0 : 0.87758256);
			vec2 q = p - vec2(0.5, 0.4);
			float along = clamp(dot(q, axis), 0.16, 0.51);
			float radius = 0.075 - 0.1 * (along - 0.16);
			edge = min(edge, length(q - axis * along) / radius - 1.0);
		}
	} else if (uv.z < 1.5) {
		edge = printOval(p, vec2(0.50, 0.48), vec2(0.33, 0.36));
		for (int i = 0; i < 4; ++i) {
			vec2 toe = vec2(0.26 + float(i) * 0.16, 0.86 - abs(float(i) - 1.5) * 0.05);
			edge = min(edge, printOval(p, toe, vec2(0.07)));
		}
	} else {
		edge = printOval(p, vec2(0.5), vec2(0.2, 0.17));
		edge = min(edge, printOval(p, vec2(0.3, 0.38), vec2(0.09, 0.08)));
		edge = min(edge, printOval(p, vec2(0.7, 0.62), vec2(0.10, 0.08)));
		edge = min(edge, printOval(p, vec2(0.62, 0.28), vec2(0.06)));
		edge = min(edge, printOval(p, vec2(0.34, 0.72), vec2(0.07, 0.06)));
		edge = min(edge, printOval(p, vec2(0.80, 0.4), vec2(0.04)));
		edge = min(edge, printOval(p, vec2(0.2, 0.58), vec2(0.04)));
	}
	float feather = max(0.12, 0.6 * fwidth(edge));
	return 1.0 - smoothstep(-feather, feather, edge);
}

void fragment() {
	if (marker == -1.0 || marker == -6.0) {
		discard;
	}
	if (marker == -8.0) {
		// Rain streak: unlit, red channel holds streak opacity.
		ALBEDO = vec3(0.0);
		EMISSION = to_output(vec3(0.77, 0.87, 0.94));
		ALPHA = clamp(raw_color.r, 0.0, 1.0);
	} else if (marker == -15.0) {
		// Tool outline and tint (src/presentation/rendering/marks.zig): unlit, so night,
		// shade and haze never dim it.
		// The normal holds opacity, place across the ribbon and profile.
		float d = abs(wnrm.y);
		float cover = wnrm.x;
		if (wnrm.z > 1.5) {
			cover *= (1.0 - d * d) * (1.0 - d * d);
		} else if (wnrm.z > 0.5) {
			cover *= 1.0 - smoothstep(0.45, 1.0, d);
		}
		ALBEDO = vec3(0.0);
		EMISSION = to_output(raw_color.rgb);
		SPECULAR = 0.0;
		ALPHA = cover;
		FOG = vec4(0.0);
	} else if (marker == -10.0) {
		// Footprint or blood trail decal (park.vert:156-162, park.frag:112-115).
		float opacity = printOpacity(wnrm) * raw_color.r;
		if (opacity < 0.01) {
			discard;
		}
		// Brown footprints, red blood (0.3.1 tracks.gd and park.vert).
		vec3 tint = wnrm.z > 1.5 ? vec3(0.42, 0.02, 0.02) : vec3(0.08, 0.06, 0.04);
		ALBEDO = vec3(0.0);
		EMISSION = to_output(tint);
		ALPHA = clamp(opacity, 0.0, 1.0);
	} else if (marker == -14.0) {
		// Drifting dust puff (park.frag:97-109).
		vec2 uv = wnrm.xy;
		float t = wnrm.z;
		float d = dot(uv, uv);
		vec2 q = uv * 1.83 + raw_color.xy + vec2(0.32, -1.1) * t;
		float n = cloudNoise(q);
		float fringe = cloudNoise(q * 2.31 + 9.3);
		float density = 0.8 + 0.94 * (n - 0.5) + 0.5 * (fringe - 0.5) - d;
		float opacity = 0.66 * smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.14, 1.0, t));
		opacity *= smoothstep(0.0, 0.84, density) * (1.0 - smoothstep(0.62, 1.0, d));
		if (opacity < 0.004) {
			discard;
		}
		vec3 dust = mix(vec3(143.0, 110.0, 78.0), vec3(216.0, 196.0, 154.0), smoothstep(0.31, 0.91, n + uv.y * 0.32)) / 255.0;
		vec3 dust_albedo = to_output(dust) * cloud_factor(wpos.xz);
		ALBEDO = dust_albedo;
		EMISSION = sun_emission(dust_albedo, dust_albedo * hemi(vec3(0.0, 1.0, 0.0)), NORMAL, VIEW, VERTEX, 1.0, 0.0, 0.5, wpos, 1.0, VIEW_MATRIX);
		ALPHA = clamp(opacity, 0.0, 1.0);
	} else {
		vec3 n = dot(wnrm, wnrm) > 0.001 ? normalize(wnrm) : vec3(0.0, 1.0, 0.0);
		vec3 c = to_output(clamp(raw_color.rgb, vec3(0.0), vec3(1.6)));
		vec3 lit_albedo = c * cloud_factor(wpos.xz);
		vec3 view_n = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
		ALBEDO = lit_albedo;
		// shadows_disabled: the sun without its shadow, as before.
		EMISSION = sun_emission(lit_albedo, lit_albedo * hemi(n), view_n, VIEW, VERTEX, 0.88, 0.0, 0.12, wpos, 1.0, VIEW_MATRIX);
		ALPHA = raw_color.a < 0.0 ? 1.0 : clamp(raw_color.a, 0.0, 1.0);
		NORMAL = view_n;
		ROUGHNESS = 0.88;
		SPECULAR = 0.12;
	}
}
