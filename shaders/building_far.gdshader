// Imported models far from the camera, many buildings merged into one mesh
// (BuildingDraw): `environment_art.gdshader` with every model's texture as a
// layer of one array (LayerStack). UV2.x is the vertex's layer, UV2.y the
// park finish of its material, CUSTOM0.x its building's slot (far_hide).
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/far_hide.gdshaderinc"

uniform sampler2DArray albedo_tex : filter_linear_mipmap, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	if (far_hidden(CUSTOM0.x)) {
		VERTEX = vec3(0.0);
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 c = texture(albedo_tex, vec3(UV, floor(UV2.x + 0.5))).rgb * COLOR.rgb;
	// A warm mineral white and quiet painted colors across the park buildings.
	float value = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, mix(vec3(value), c, 0.78) * vec3(1.02, 1.0, 0.95), step(0.5, UV2.y));
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
}
