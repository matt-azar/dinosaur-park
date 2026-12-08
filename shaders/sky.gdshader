// The sky: a dome around the camera with a colour gradient, the sun and its
// glow, and two drifting layers of cloud that thicken with the weather.
shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled;

global uniform vec2 cloud_offset;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 top_col : source_color = vec3(0.2, 0.42, 0.8);
uniform vec3 horizon_col : source_color = vec3(0.7, 0.82, 0.92);
uniform vec3 cloud_lit : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_dark : source_color = vec3(0.6, 0.65, 0.72);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_glow = 1.0;   // 0 in the twilight at the day's change
uniform float cover = 0.4;
varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	vec3 d = normalize(dir);
	float up = max(d.y, 0.0);
	vec3 c = mix(horizon_col, top_col, pow(up, 0.55));
	float s = max(dot(d, sun_dir), 0.0);
	vec3 sun_c = sun_col * sun_glow;
	c += sun_c * (pow(s, 6.0) * 0.18 + pow(s, 60.0) * 0.35);
	// Clouds lie on a flat layer overhead; they fade into the haze at the horizon.
	vec2 uv = d.xz / (d.y + 0.12);
	float n = texture(noise_tex, uv * 0.11 + cloud_offset * 2.0).r * 0.65
			+ texture(noise_tex, uv * 0.31 + cloud_offset * 3.1 + 0.4).r * 0.35;
	float lo = 1.0 - cover;
	float cl = smoothstep(lo - 0.14, lo + 0.2, n);
	// Thicker parts are shaded underneath; edges near the sun light up.
	float shade = smoothstep(lo, lo + 0.45, n);
	vec3 cc = mix(cloud_lit, cloud_dark, shade * 0.75) + sun_c * pow(s, 8.0) * 0.3 * (1.0 - shade);
	c = mix(c, cc, cl * smoothstep(0.0, 0.22, d.y));
	c += sun_c * smoothstep(0.9993, 0.9998, s) * (1.0 - cl) * 2.0;
	// Below the horizon: haze fading to a dark sea colour.
	c = mix(c, horizon_col * 0.75, smoothstep(0.0, -0.25, d.y));
	ALBEDO = c;
}
