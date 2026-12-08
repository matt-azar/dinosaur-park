shader_type spatial;
render_mode cull_disabled, shadows_disabled;

// Clear laminated panes catch the sky at grazing angles.
void fragment() {
	float edge = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
	ALBEDO = vec3(0.40, 0.55, 0.57);
	ROUGHNESS = 0.34;
	SPECULAR = 0.30;
	ALPHA = 0.045 + 0.18 * edge;
}
