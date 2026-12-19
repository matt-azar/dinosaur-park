// Zig 2D HUD stream (src/viewer/shaders/park.vert, park.frag): solid fills,
// atlas artwork and tightened glyph coverage in one ordered canvas mesh.
// UV.x selects the mode without relying on RGBA8 vertex color clamping:
//   UV.x < -1.0 : solid/shade fill (straight RGB + alpha in COLOR)
//   UV.x >= 1.5 : text glyph (atlas UV at UV.x - 2.0, tightened coverage)
//   otherwise   : premultiplied atlas art, icon, minimap or loading plate
shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

uniform sampler2D atlas_tex : filter_linear_mipmap, repeat_disable;

void fragment() {
	if (UV.x < -1.0) {
		COLOR = vec4(COLOR.rgb * COLOR.a, COLOR.a);
	} else if (UV.x >= 1.5) {
		vec2 uv = vec2(UV.x - 2.0, UV.y);
		vec4 ink = texture(atlas_tex, uv, -0.38);
		float a = clamp(1.16 * ink.a - 0.055, 0.0, 1.0);
		COLOR = vec4(a) * COLOR;
	} else {
		COLOR = texture(atlas_tex, UV) * COLOR;
	}
}
