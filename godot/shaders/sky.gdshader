// The sky: a dome around the camera. A painted gradient (warm horizon, pale
// mid, teal-blue zenith), the sun and its glow, and big soft cumulus that
// thicken with the weather. Colors come from main._update_sky.
shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled;

global uniform vec2 cloud_offset;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 top_col : source_color = vec3(0.310, 0.478, 0.639);
uniform vec3 mid_col : source_color = vec3(0.616, 0.722, 0.784);
uniform vec3 horizon_col : source_color = vec3(0.925, 0.863, 0.737);
uniform vec3 cloud_lit : source_color = vec3(0.965, 0.918, 0.824);
uniform vec3 cloud_dark : source_color = vec3(0.616, 0.604, 0.702);
uniform vec3 sun_col : source_color = vec3(1.0, 0.941, 0.847);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float sun_glow = 1.0;   // 0 in the twilight at the day's change
uniform float cover = 0.4;
// Sheet lightning (camera.environment.w, 0..1): lights the cloud bank, at
// night too (src/viewer/shaders/sky.glsl cloudLayer).
uniform float flash = 0.0;
varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	vec3 d = normalize(dir);
	float up = max(d.y, 0.0);
	float h = pow(up, 0.46);
	vec3 c = mix(horizon_col, mid_col, smoothstep(0.0, 0.34, h));
	c = mix(c, top_col, smoothstep(0.18, 0.88, h));
	float s = max(dot(d, sun_dir), 0.0);
	vec3 sun_c = sun_col * sun_glow * (1.0 - smoothstep(0.45, 0.95, cover));
	c += sun_c * (pow(s, 6.0) * 0.18 + pow(s, 60.0) * 0.35);
	// Clouds lie on a flat layer overhead; they fade into the haze at the horizon.
	// Look a little higher in the same bank to see how much cloud shades
	// this point. The two samples drift together so the crowns stay attached.
	vec2 uv = d.xz * (0.15 / (up + 0.16));
	vec2 drift = cloud_offset * 1.4;
	float n = texture(noise_tex, uv + drift).r;
	float above = texture(noise_tex, uv * 0.88 + drift).r;
	float lo = 1.0 - cover;
	float cl = smoothstep(lo - 0.08, lo + 0.07, n);
	// Keep relief in a closed cloud deck even when every ray hits cloud.
	float base = max(lo, 0.36);
	float shade = smoothstep(base - 0.02, base + 0.17, above);
	vec3 cc = mix(cloud_lit, cloud_dark, shade * 0.85) + sun_c * pow(s, 8.0) * 0.35 * (1.0 - shade);
	// The viewer adds the flash to display colors: do the same here.
	cc = pow(pow(max(cc, vec3(0.0)), vec3(1.0 / 2.2)) + vec3(0.25, 0.28, 0.33) * flash, vec3(2.2));
	c = mix(c, cc, cl * smoothstep(0.0, 0.18, d.y));
	c += sun_c * smoothstep(0.9993, 0.9998, s) * (1.0 - cl) * 2.0;
	// Below the horizon: haze fading to a darker band of the horizon color.
	c = mix(c, horizon_col * 0.72, smoothstep(0.0, 0.25, -d.y));
	ALBEDO = c;
}
