// Terrain: grass, dirt, sand, rock, paving and tarmac textures blended by
// per-vertex weights (UV = dirt, sand; UV2 = rock, paving; 1 - COLOR.a = road). Noise breaks up the blend
// edges and hides the tiling; the shore is wet and cloud shadows drift over.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2DArray ground_tex : filter_linear_mipmap, repeat_enable;
uniform float water_level = 0.0;
uniform float detail = 1.0;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 uv = p * 0.19;
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	float macro = 0.5;
	float patch = 0.5;
	if (detail > 0.5) {
		vec2 nz = texture(noise_tex, p * 0.031).rg;
		macro = nz.r;
		patch = nz.g;
	}
	// Push the vertex weights through noise so the borders are ragged, not straight.
	float jag = (macro - 0.5) * 0.7;
	float w_dirt = smoothstep(0.3, 0.7, UV.x + jag);
	float w_sand = smoothstep(0.3, 0.7, UV.y + jag);
	float w_rock = smoothstep(0.3, 0.7, UV2.x + jag);
	float w_path = UV2.y;
	vec3 c = textureGrad(ground_tex, vec3(uv, 0.0), dx, dy).rgb;
	// A second, larger grass sample hides the repeat when seen from far away.
	if (detail > 0.5) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 0.23 + 0.5, 0.0), dx * 0.23, dy * 0.23).rgb, 0.4);
		c *= mix(vec3(0.8, 0.9, 0.78), vec3(1.2, 1.1, 0.96), smoothstep(0.25, 0.75, patch));
	}
	if (w_dirt > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv, 1.0), dx, dy).rgb, w_dirt);
	}
	if (w_sand > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv, 2.0), dx, dy).rgb, w_sand);
	}
	if (w_rock > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 0.6, 3.0), dx * 0.6, dy * 0.6).rgb, w_rock);
	}
	if (w_path > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 1.3, 4.0), dx * 1.3, dy * 1.3).rgb, w_path);
	}
	float w_road = 1.0 - COLOR.a;
	if (w_road > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 0.8, 5.0), dx * 0.8, dy * 0.8).rgb, w_road);
	}
	c = tex_to_lin(c) * COLOR.rgb * 2.0 * (0.9 + 0.2 * macro);
	// Wet, darker ground just above the water line; dim, blue-green ground below it.
	float wet = 1.0 - smoothstep(water_level, water_level + 0.35, wpos.y);
	c *= 1.0 - 0.3 * wet;
	float deep = clamp((water_level - wpos.y) * 0.35, 0.0, 1.0);
	c = mix(c, c * vec3(0.45, 0.75, 0.8), deep);
	ALBEDO = c * cloud_factor(p);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = mix(0.95, 0.45, wet);
	SPECULAR = 0.1 + 0.3 * wet;
}
