// The Zig game's models (src/viewer/shaders/model.vert and model.frag)
// lit the 0.3.1 way: Godot's sun and shadows for the key light, the
// sky-and-ground hemisphere as emission (common.gdshaderinc hemi), Filmic
// tone mapping and the grade in the environment. Zig sends one MultiMesh
// instance per placement: only its transform. The rest (gait, look, tint,
// kind and first joint) is in inst_tex at draw_start + INSTANCE_ID, since
// the Compatibility renderer keeps MultiMesh custom data too coarsely.
#include "res://shaders/common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_enable;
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
// Simulation seconds (wind and breathing clocks).
uniform float seconds = 0.0;
// The draw's first instance in Zig's visible list (one per MultiMesh).
instance uniform int draw_start = 0;

varying flat int kind;
varying flat vec4 look;
varying vec4 paint;
varying vec3 mask;
varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 dbg;

vec4 inst_texel(int index, int lane) {
	int t = index * 4 + lane;
	return texelFetch(inst_tex, ivec2(t % 2048, t / 2048), 0);
}

vec4 joint_row(int joint, int row) {
	int t = joint * 3 + row;
	return texelFetch(bones_tex, ivec2(t % 768, t / 768), 0);
}

void vertex() {
	int index = draw_start + INSTANCE_ID;
	vec4 info = inst_texel(index, 3);
	dbg = vec4(float(index % 64) / 64.0, float(index / 1024) / 4.0, info.x / 8.0, 0.0);
	kind = int(info.x + 0.5);
	int first_joint = int(info.y + 0.5);
	vec4 gait = inst_texel(index, 0);
	look = inst_texel(index, 1);
	vec4 tint = inst_texel(index, 2);
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	paint = tint * COLOR;
	mask = vec3(0.0);
	if (kind == 1) {
		// Skinning, as the browser does: the palette is Zig's.
		ivec4 j = ivec4(CUSTOM0 + 0.5) + ivec4(first_joint);
		vec4 w = CUSTOM1;
		vec4 r0 = joint_row(j.x, 0) * w.x + joint_row(j.y, 0) * w.y + joint_row(j.z, 0) * w.z + joint_row(j.w, 0) * w.w;
		vec4 r1 = joint_row(j.x, 1) * w.x + joint_row(j.y, 1) * w.y + joint_row(j.z, 1) * w.z + joint_row(j.w, 1) * w.w;
		vec4 r2 = joint_row(j.x, 2) * w.x + joint_row(j.y, 2) * w.y + joint_row(j.z, 2) * w.z + joint_row(j.w, 2) * w.w;
		vec4 h = vec4(p, 1.0);
		p = vec3(dot(r0, h), dot(r1, h), dot(r2, h));
		n = vec3(dot(r0.xyz, n), dot(r1.xyz, n), dot(r2.xyz, n));
		if (look.y > 0.0) mask.x = VERTEX.y;
	} else if (kind == 2) {
		// People are posed in the vertex stage in 0.4.0 (people.vert.glsl).
		// Not ported in the trial: they stand in their rest pose.
		paint = tint;
		mask = vec3(COLOR.rg, float(UV2.y < 0.0));
	} else if (kind == 0) {
		mask.x = floor(UV2.x + 0.5);
	}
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
		vec2 phase = mod(seconds, 4096.0) * (6.2831853 / 4096.0) * vec2(652.0, 587.0);
		vec2 gust = sin(phase + root.xz * vec2(0.21, 0.17) + vec2(0.0, 1.5707963));
		moved.xz += flex * vec2(0.030, 0.018) * gust;
		VERTEX = (inverse(MODEL_MATRIX) * vec4(moved, 1.0)).xyz;
		wpos = moved;
	}
	wnrm = normalize(mat3(MODEL_MATRIX) * n);
}

vec3 lin(vec3 c) {
	return srgb_to_lin(clamp(c, 0.0, 1.0));
}

void shade(out vec3 albedo, out float alpha, out vec3 emission, out float rough, out float metal, out vec3 view_normal,
		vec2 uv, vec3 view_dir, mat4 inv_view, mat4 view, vec3 vnormal, vec3 vertex) {
	vec4 dye = texture(albedo_tex, uv);
	vec3 orm = mix(vec3(1.0, 0.84, 0.0), texture(orm_tex, uv).rgb, orm_amount);
	alpha = dye.a * paint.a * base_color.a;
	// The albedo texture is linear here (source_color). Paint is sRGB.
	vec3 pigment = lin(paint.rgb * base_color.rgb);
	vec3 c = dye.rgb * pigment;
	int layer = kind == 0 ? int(mask.x + 0.5) : 0;
	if (layer == 14 || layer == 15) {
		// Sign masks: the midpoint is the board color.
		float d = texture(albedo_tex, uv).r;
		c = mix(pigment * min(1.0, 2.0 * d), lin(vec3(0.86, 0.85, 0.80)), max(0.0, 2.0 * d - 1.0));
	}
	if (finish == 2) {
		float value = dot(c, vec3(0.299, 0.587, 0.114));
		c = mix(vec3(value), c, 0.78) * vec3(1.02, 1.0, 0.95);
	}
	if (kind == 1 && look.y > 0.0) {
		float soil = look.y * (1.0 - smoothstep(0.1, 0.6, mask.x));
		c *= mix(vec3(1.0), lin(vec3(0.42, 0.34, 0.26)), soil);
	}
	bool leaf = kind == 3 && dye.g > max(dye.r, dye.b) + 0.01;
	vec3 n = normalize(vnormal);
	if (normal_amount > 0.0) {
		// Tangent frame from screen derivatives, as model.frag's relief().
		vec3 tn = mix(vec3(0.0, 0.0, 1.0), texture(normal_tex, uv).rgb * 2.0 - 1.0, normal_amount);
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
	float occlusion = mix(0.35, 1.0, orm.r);
	emission = albedo * hemi(wn) * occlusion;
	// 0.4.0's fill and rim on creatures keep them readable against foliage.
	if (kind == 1 || kind == 2) {
		float rim = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), 3.0);
		emission += amb_sky * rim * (0.5 + 0.5 * wn.y) * orm.g * (kind == 1 ? 0.35 : 0.2);
		emission += albedo * amb_ground * (kind == 1 ? 0.45 : 0.25) * max(0.0, -dot(wn, normalize(fill_dir + vec3(0.0, 0.2, 0.0))) + 0.3);
	}
	rough = layer == 4 ? 0.46 : max(0.2, orm.g);
	metal = orm.b;
	if (leaf) {
		rough = 0.86;
		metal = 0.0;
	}
}
