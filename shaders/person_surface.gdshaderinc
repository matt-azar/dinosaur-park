uniform sampler2D palette : filter_nearest, repeat_disable;
uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D skin_mask : filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wpos;
varying vec3 wnrm;
varying vec3 masks;
varying flat vec3 shirt;
varying flat vec3 pants;
varying flat vec3 skin;
varying flat vec3 hair;
varying float hair_mask;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float light = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, shirt * (0.40 + light), masks.r * 0.72);
	c = mix(c, pants * (0.40 + light), masks.g * 0.63);
	vec2 complexion = texture(skin_mask, UV).rg;
	c = mix(c, hair * (0.35 + light), hair_mask * 0.60);
	c = mix(c, skin * (complexion.g * 1.55), complexion.r);
	ALBEDO = (OUTPUT_IS_SRGB ? c : srgb_to_lin(c)) * cloud_factor(wpos.xz);
	EMISSION = ALBEDO * hemi(normalize(wnrm));
	ROUGHNESS = 0.82;
	SPECULAR = 0.25;
}
