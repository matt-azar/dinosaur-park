// Dinosaur hide: the painted vertex colours, broken up by a scale texture
// with a bump map, a soft sheen, and a faint rim of sky light.
// Vertex alpha says what a surface is: 1 scaly hide, 0.6 horn / claw /
// tooth / beak (smoother, faintly textured), 0.25 wet mouth, 0 glossy eye.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D scale_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D scale_normal : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = srgb_to_lin(COLOR.rgb);
	float kind = COLOR.a;
	float hide = smoothstep(0.8, 0.95, kind);
	float horn = smoothstep(0.4, 0.5, kind) * (1.0 - hide);
	float eye = 1.0 - smoothstep(0.08, 0.15, kind);
	float wet = (1.0 - hide - horn - eye);
	float rough = mix(0.7, 0.42, horn);
	rough = mix(rough, 0.3, wet);
	rough = mix(rough, 0.06, eye);
	if (surface_detail > 0.5) {
		float d = texture(scale_tex, UV).r;
		float blotch = texture(noise_tex, UV * 0.11).r;
		float amt = hide + horn * 0.25;
		c *= mix(1.0, d * 2.0 * (0.82 + 0.36 * blotch), amt);
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), texture(scale_normal, UV).rgb, amt);
		NORMAL_MAP_DEPTH = 0.9;
		rough = mix(rough, 0.5 + (0.5 - d) * 0.5, hide);
	}
	float cf = cloud_factor(wpos.xz);
	vec3 n = normalize(wnrm);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
	ALBEDO = c * cf;
	EMISSION = ALBEDO * hemi(n) + amb_sky * rim * 0.22 * (0.5 + 0.5 * n.y) * (1.0 - eye);
	ROUGHNESS = rough;
	SPECULAR = mix(0.45, 0.9, eye + wet * 0.5);
}
