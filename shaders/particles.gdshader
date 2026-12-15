// One camera-facing stroke per particle. Keep its motion tied to the
// particle clock so pausing and removing another particle cannot move it.
shader_type spatial;
render_mode skip_vertex_transform, depth_draw_never, specular_disabled, vertex_lighting;
#include "res://shaders/common.gdshaderinc"

uniform vec3 earth : source_color;
uniform vec3 shallows : source_color;
varying vec2 stroke;
varying float water;
varying float stretch;

void vertex() {
	// Custom xyz is velocity in m/s. Remaining fraction is negative for dust.
	float age = 1.0 - abs(INSTANCE_CUSTOM.w);
	water = step(0.0, INSTANCE_CUSTOM.w);
	vec2 velocity = (mat3(VIEW_MATRIX) * INSTANCE_CUSTOM.xyz).xy;
	float speed = length(velocity);
	vec2 along = speed > 0.001 ? velocity / speed : vec2(0.0, 1.0);
	stretch = smoothstep(0.1, 2.7, speed);
	vec2 offset = VERTEX.xy;
	stroke = offset;
	if (water > 0.5) {
		offset *= vec2(0.51, 0.51 + stretch);
		offset = mat2(vec2(along.y, -along.x), along) * offset;
		COLOR.a *= smoothstep(0.0, 0.06, age) * (1.0 - smoothstep(0.54, 1.0, age));
	} else {
		// Advect two soft cloud channels through the expanding silhouette.
		stroke = offset * 0.31 + INSTANCE_CUSTOM.xz * 0.16 + vec2(0.05, -0.18) * age;
		offset.y *= 0.76;
		COLOR.a *= smoothstep(0.0, 0.12, age) * (1.0 - smoothstep(0.14, 1.0, age));
	}
	VERTEX = MODELVIEW_MATRIX[3].xyz + vec3(offset * length(MODEL_MATRIX[0].xyz), 0.0);
	NORMAL = mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec2 dx = dFdx(stroke);
	vec2 dy = dFdy(stroke);
	vec3 tint = srgb_to_lin(COLOR.rgb);
	if (water > 0.5) {
		// A rounded leading bead, taper and two flecks of trailing foam.
		vec2 q = stroke;
		q.x *= 1.0 + stretch * (0.63 - 1.25 * q.y);
		q.y -= 0.16 * stretch;
		float r = length(q);
		float edge = clamp(length(dx) + length(dy), 0.045, 0.31);
		float bead = 1.0 - smoothstep(0.44 - edge, 0.44 + edge, r);
		float fleck = min(length(stroke - vec2(-0.26, -0.59)),
				length(stroke - vec2(0.35, -0.76)) * 1.5);
		float foam = stretch * (1.0 - smoothstep(0.105 - edge, 0.105 + edge, fleck));
		float glint = 1.0 - smoothstep(0.06, 0.16, length(q - vec2(-0.15, 0.18)));
		ALBEDO = mix(shallows, tint, max(glint, 0.21 + 0.67 * smoothstep(-0.3, 0.32, q.y - q.x)));
		ALPHA = COLOR.a * max(bead, foam);
	} else {
		vec2 n = textureGrad(noise_tex, stroke, dx, dy).rg;
		float density = 0.8 + dot(n - 0.5, vec2(0.94, 0.5)) - dot(p, p);
		ALBEDO = mix(earth, tint, smoothstep(0.31, 0.91, n.r - p.y * 0.32));
		ALPHA = COLOR.a * smoothstep(0.0, 0.84, density) * (1.0 - smoothstep(0.62, 1.0, dot(p, p)));
	}
	EMISSION = ALBEDO * hemi(vec3(0.0, 1.0, 0.0));
}
