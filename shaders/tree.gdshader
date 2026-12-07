// Trees: cut-out leaf cards and bark from Tex.foliage (the layer is in the
// vertex colour's alpha, the rest of the colour is a tint), swaying more with
// height and wind.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

uniform sampler2DArray foliage_tex : filter_linear_mipmap, repeat_enable;
// Distant forest is one MultiMesh per chunk whose mesh holds a simple tree of
// every kind (UV2.x = kind); each instance draws only its own kind.
uniform float lod_kinds = 0.0;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	if (lod_kinds > 0.5 && abs(UV2.x - INSTANCE_CUSTOM.x) > 0.5) {
		VERTEX = vec3(0.0);
	}
	vec3 root = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h = max(VERTEX.y - 0.9, 0.0);
	float t = TIME;
	float s = sin(t * 1.1 + root.x * 0.13 + root.z * 0.09) * 0.6 + sin(t * 2.6 + root.x * 0.31 + root.z * 0.2) * 0.25;
	VERTEX.x += s * h * 0.03 * wind_strength;
	VERTEX.z += cos(t * 0.9 + root.z * 0.17) * h * 0.018 * wind_strength;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 t = texture(foliage_tex, vec3(UV, floor(COLOR.a * 8.0 + 0.5)));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	// The mesh's normals are meant as given, whichever side of a card is seen.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = tex_to_lin(t.rgb) * COLOR.rgb * 2.0 * cloud_factor(wpos.xz);
	// Leaves let some light through, so their shaded side is never very dark.
	EMISSION = ALBEDO * (hemi(normalize(wnrm)) + amb_sky * 0.25);
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
}
