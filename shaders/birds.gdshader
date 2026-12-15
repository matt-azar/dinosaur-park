// The flock shares one mesh. Alpha zero marks the wings.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

vec2 turn(vec2 v, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

void vertex() {
	if (COLOR.a < 0.5) {
		// Several beats between glides. The wrist follows the shoulder
		// late and folds farther on recovery, shortening the upstroke.
		float phase = float(INSTANCE_ID) * 1.7;
		float beat = TIME * 13.0 + phase;
		float flap = smoothstep(-0.55, 0.25, sin(TIME * 1.65 + phase));
		float arm = flap * (0.48 * sin(beat) + 0.05);
		float wrist = -0.09 + flap * (0.52 * sin(beat - 0.85) - 0.15);
		float side = sign(VERTEX.x);
		vec2 p = vec2(abs(VERTEX.x), VERTEX.y);
		vec2 shoulder = vec2(0.045, 0.034);
		vec2 joint = vec2(0.49, 0.082);
		bool outer = p.x > joint.x;
		if (outer) {
			p = joint + turn(p - joint, wrist - arm);
		}
		p = shoulder + turn(p - shoulder, arm);
		VERTEX.xy = vec2(side * p.x, p.y);
		NORMAL.xy = turn(NORMAL.xy, side * (outer ? wrist : arm));
	}
}

void fragment() {
	ALBEDO = OUTPUT_IS_SRGB ? COLOR.rgb : srgb_to_lin(COLOR.rgb);
	EMISSION = ALBEDO * hemi((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	ROUGHNESS = 0.9;
	SPECULAR = 0.1;
}
