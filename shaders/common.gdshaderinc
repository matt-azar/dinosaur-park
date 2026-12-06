// Shared helpers for the game's shaders. The global uniforms are declared in
// project.godot ([shader_globals]) and driven by main.gd each frame.
global uniform float wind_strength;
global uniform float cloud_shadow;
global uniform vec2 cloud_offset;

// Mesh colours are authored in sRGB; lighting wants linear.
vec3 srgb_to_lin(vec3 c) {
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), u.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), u.x), u.y);
}

// 1 in sunlight, less under a drifting cloud shadow.
float cloud_factor(vec2 xz) {
	if (cloud_shadow <= 0.001) {
		return 1.0;
	}
	vec2 p = xz * 0.005 + cloud_offset;
	float n = vnoise(p) * 0.65 + vnoise(p * 2.3 + 7.0) * 0.35;
	return 1.0 - cloud_shadow * smoothstep(0.52, 0.7, n);
}
