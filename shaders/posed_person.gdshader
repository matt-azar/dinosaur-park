shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/person_surface.gdshaderinc"

// The vertices are already posed. UV2 carries the two packed palette indices.
void vertex() {
	int za = int(UV2.x + 0.5);
	int wa = int(UV2.y + 0.5);
	shirt = texelFetch(palette, ivec2(za & 15, 0), 0).rgb;
	pants = texelFetch(palette, ivec2((za >> 4) & 7, 1), 0).rgb;
	skin = texelFetch(palette, ivec2(wa & 7, 2), 0).rgb;
	hair = texelFetch(palette, ivec2((wa >> 3) & 7, 3), 0).rgb;
	masks = COLOR.rgb;
	hair_mask = COLOR.a;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
