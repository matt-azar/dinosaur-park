// The sun and its shadow, drawn by our own shaders in one pass
// (godot/scripts/sun_shadow.gd, docs/handoffs/sun-shadow.md).
//
// Godot 4.7's Compatibility renderer draws a sun that casts shadows in a
// second, additive pass: every lit surface runs its whole fragment() twice.
// With sun_mode.x = 1 Godot's sun lights nothing (its cull mask is 0) and no
// longer casts. sun_shadow.gd renders the sun's depth into one viewport per
// cascade, and sun_apply() adds the sunlight here, shadowed, so that the
// picture matches the two-pass one: the additive pass was tone mapped and
// converted to sRGB on its own and then added to the base pass, so the sum
// is formed in that space, not in linear light (see sun_compose).
//
// sun_mode: x = 1 when we draw the sun (shadows on), 0 when Godot does (Low);
// y = cascades in use (0 = no shadow map); z = 1 for five-tap PCF (High and
// Ultra, as SHADOW_MODE_PCF_5), 0 for one bilinear tap (Medium);
// w = 1 when tone mapping happens in the scene shader (no post pass).
global uniform vec4 sun_mode;
// rgb: the sun's radiance as Godot passes it (linear color x energy x PI),
// a: the light's specular amount.
global uniform vec4 sun_light;
// World-space direction toward the sun (the shadow's held direction).
global uniform vec3 sun_toward;
// x: Filmic white, tone mapped (normalizes the curve); y: exposure.
global uniform vec4 sun_tone;
// Godot's fog, needed to rebuild the two-pass sum: rgb fog light color
// (linear x energy), a: density.
global uniform vec4 sun_fog;
// x: fog height, y: height density, z: sun scatter, w: 1 when fog is on.
global uniform vec4 sun_fog2;
// World to shadow map (uv in xy, depth in z) for each cascade.
global uniform mat4 sun_shadow_m0;
global uniform mat4 sun_shadow_m1;
global uniform mat4 sun_shadow_m2;
global uniform mat4 sun_shadow_m3;
// View depth where each cascade ends.
global uniform vec4 sun_shadow_split;
// Normal offset in meters for each cascade (normal bias x texel size).
global uniform vec4 sun_shadow_nbias;
// x: map size in texels, y: depth bias (normalized depth),
// z, w: fade from and to (view depth).
global uniform vec4 sun_shadow_info;
// PCF tap offset in texels for each cascade (u in xy, v in zw: cascades 0,1
// and 2,3 share the vec4 as pairs: m0 u, m0 v, m1 u, m1 v).
global uniform vec4 sun_shadow_pcf01;
global uniform vec4 sun_shadow_pcf23;
global uniform sampler2D sun_shadow_t0;
global uniform sampler2D sun_shadow_t1;
global uniform sampler2D sun_shadow_t2;
global uniform sampler2D sun_shadow_t3;

// Visual layer 20 (bit 19) marks the shadow casters, and only the cascade
// cameras see it (SunShadow.CASTER_BIT).
const uint SUN_CASTER_BIT = 524288u;

bool sun_caster_pass(uint camera_layers) {
	return (camera_layers & SUN_CASTER_BIT) != 0u;
}

// Godot Compatibility's own conversions (drivers/gles3/shaders/tonemap_inc.glsl).
vec3 sun_g_s2l(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

vec3 sun_g_l2s(vec3 c) {
	return max(vec3(1.055) * pow(max(c, vec3(0.0)), vec3(0.416666667)) - vec3(0.055), vec3(0.0));
}

vec3 sun_g_l2s_inv(vec3 y) {
	return pow((y + vec3(0.055)) / 1.055, vec3(2.4));
}

// Inverse of sun_g_s2l (a monotonic cubic), by Newton's method.
vec3 sun_g_s2l_inv(vec3 y) {
	vec3 x = pow(max(y, vec3(0.0)), vec3(1.0 / 2.2));
	for (int i = 0; i < 3; i++) {
		vec3 f = sun_g_s2l(x) - y;
		vec3 d = x * (x * 0.915918033 + 1.364342222) + 0.012522878;
		x = max(x - f / d, vec3(0.0));
	}
	return x;
}

// Godot's Filmic curve (exposure bias 2 baked in), normalized by sun_tone.x.
vec3 sun_filmic(vec3 c) {
	const float FM_A = 0.88;
	const float FM_B = 0.6;
	const float FM_C = 0.1;
	const float FM_D = 0.2;
	const float FM_E = 0.01;
	const float FM_F = 0.3;
	c = max(c, vec3(0.0));
	return (((c * (FM_A * c + FM_C * FM_B) + FM_D * FM_E) / (c * (FM_A * c + FM_B) + FM_D * FM_F)) - FM_E / FM_F) / sun_tone.x;
}

vec3 sun_filmic_inv(vec3 y) {
	const float FM_A = 0.88;
	const float FM_B = 0.6;
	const float FM_C = 0.1;
	const float FM_D = 0.2;
	const float FM_E = 0.01;
	const float FM_F = 0.3;
	vec3 k = min(y * sun_tone.x + FM_E / FM_F, vec3(0.999));
	vec3 qa = FM_A * (1.0 - k);
	vec3 qb = FM_B * (FM_C - k);
	vec3 qc = FM_D * (FM_E - k * FM_F);
	return max((-qb + sqrt(max(qb * qb - 4.0 * qa * qc, vec3(0.0)))) / (2.0 * qa), vec3(0.0));
}

// Linear light to what one pass writes to the color buffer, and back.
vec3 sun_encode(vec3 c) {
	c *= sun_tone.y;
	if (sun_mode.w > 0.5) {
		c = sun_filmic(c);
	}
	return min(sun_g_l2s(c), vec3(1.0));
}

vec3 sun_decode(vec3 y) {
	vec3 c = sun_g_l2s_inv(min(y, vec3(1.0)));
	if (sun_mode.w > 0.5) {
		c = sun_filmic_inv(c);
	}
	return c / sun_tone.y;
}

// Godot's fog_process (scene.glsl) for a point at `vertex` (view space)
// and `world_y`: rgb its color, a its amount.
vec4 sun_fog_at(vec3 vertex, float world_y, mat4 view_matrix) {
	if (sun_fog2.w < 0.5) {
		return vec4(0.0);
	}
	vec3 color = sun_fog.rgb;
	if (sun_fog2.z > 0.0) {
		vec3 l = normalize((view_matrix * vec4(sun_toward, 0.0)).xyz);
		color += sun_light.rgb * pow(max(dot(normalize(vertex), l), 0.0), 8.0) * sun_fog2.z;
	}
	float amount = 1.0 - exp(min(0.0, -length(vertex) * sun_fog.a));
	if (abs(sun_fog2.y) >= 0.0001) {
		amount = max(amount, 1.0 - exp(min(0.0, (world_y - sun_fog2.x) * sun_fog2.y)));
	}
	return vec4(color, amount);
}

// --- The shadow map ----------------------------------------------------------

// The caster pass: depth of this fragment, meters from the cascade camera / 4096
// (SunShadow.DEPTH_M),
// as 24 bits in three channels. The cascade viewports draw unshaded, so the
// color written is Godot's linear_to_srgb(srgb_to_linear(ALBEDO)): ALBEDO is
// chosen so that every channel lands exactly on its byte.
vec3 sun_caster_albedo(vec3 vertex) {
	float d = clamp(-vertex.z / 4096.0, 0.0, 1.0);
	float v = floor(d * 16777215.0 + 0.5);
	float hi = floor(v / 65536.0);
	float mid = floor((v - hi * 65536.0) / 256.0);
	float lo = v - hi * 65536.0 - mid * 256.0;
	vec3 bytes = vec3(hi, mid, lo) / 255.0;
	return sun_g_s2l_inv(sun_g_l2s_inv(bytes));
}

float sun_depth_at(sampler2D t, ivec2 p) {
	vec3 b = floor(texelFetch(t, p, 0).rgb * 255.0 + 0.5);
	return (b.r * 65536.0 + b.g * 256.0 + b.b) / 16777215.0;
}

// One bilinear depth-compare tap, as hardware PCF on a sampler2DShadow.
float sun_tap(sampler2D t, vec2 uv, float depth) {
	float size = sun_shadow_info.x;
	vec2 st = uv * size - 0.5;
	vec2 base = floor(st);
	vec2 f = st - base;
	ivec2 p = ivec2(base);
	int last = int(size) - 1;
	ivec2 p0 = clamp(p, ivec2(0), ivec2(last));
	ivec2 p1 = clamp(p + ivec2(1), ivec2(0), ivec2(last));
	float bias = sun_shadow_info.y;
	float a = step(depth - bias, sun_depth_at(t, ivec2(p0.x, p0.y)));
	float b = step(depth - bias, sun_depth_at(t, ivec2(p1.x, p0.y)));
	float c = step(depth - bias, sun_depth_at(t, ivec2(p0.x, p1.y)));
	float d = step(depth - bias, sun_depth_at(t, ivec2(p1.x, p1.y)));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float sun_sample(sampler2D t, vec3 c, vec2 pcf) {
	if (c.z >= 1.0 || any(lessThan(c.xy, vec2(0.0))) || any(greaterThan(c.xy, vec2(1.0)))) {
		return 1.0;
	}
	float s = sun_tap(t, c.xy, c.z);
	if (sun_mode.z > 0.5) {
		vec2 du = vec2(pcf.x, 0.0) / sun_shadow_info.x;
		vec2 dv = vec2(0.0, pcf.y) / sun_shadow_info.x;
		s += sun_tap(t, c.xy + du, c.z);
		s += sun_tap(t, c.xy - du, c.z);
		s += sun_tap(t, c.xy + dv, c.z);
		s += sun_tap(t, c.xy - dv, c.z);
		s *= 0.2;
	}
	return s;
}

// 1 in sunlight, 0 in shadow. `world` is the surface point, `geo_n` its
// geometric (vertex) normal in world space, `view_z` its view-space depth
// (VERTEX.z, negative).
float sun_shadow(vec3 world, vec3 geo_n, float view_z) {
	int cascades = int(sun_mode.y + 0.5);
	float depth = -view_z;
	if (cascades == 0 || depth >= sun_shadow_info.w) {
		return 1.0;
	}
	vec3 n = normalize(geo_n);
	vec3 offset = n * (1.0 - max(0.0, dot(sun_toward, -n)));
	float s = 1.0;
	if (cascades == 1) {
		vec4 c = sun_shadow_m0 * vec4(world + offset * sun_shadow_nbias.x, 1.0);
		s = sun_sample(sun_shadow_t0, c.xyz, sun_shadow_pcf01.xy);
	} else if (depth < sun_shadow_split.x) {
		vec4 c = sun_shadow_m0 * vec4(world + offset * sun_shadow_nbias.x, 1.0);
		s = sun_sample(sun_shadow_t0, c.xyz, sun_shadow_pcf01.xy);
	} else if (depth < sun_shadow_split.y) {
		vec4 c = sun_shadow_m1 * vec4(world + offset * sun_shadow_nbias.y, 1.0);
		s = sun_sample(sun_shadow_t1, c.xyz, sun_shadow_pcf01.zw);
	} else if (cascades > 2 && depth < sun_shadow_split.z) {
		vec4 c = sun_shadow_m2 * vec4(world + offset * sun_shadow_nbias.z, 1.0);
		s = sun_sample(sun_shadow_t2, c.xyz, sun_shadow_pcf23.xy);
	} else if (cascades > 2 && depth < sun_shadow_split.w) {
		vec4 c = sun_shadow_m3 * vec4(world + offset * sun_shadow_nbias.w, 1.0);
		s = sun_sample(sun_shadow_t3, c.xyz, sun_shadow_pcf23.zw);
	}
	// Godot fades the shadow out over the last fifth of its reach.
	return mix(s, 1.0, smoothstep(sun_shadow_info.z, sun_shadow_info.w, depth));
}

// --- The sunlight --------------------------------------------------------------

// Godot's light_compute (scene.glsl) for the sun with the default render
// modes (Lambert diffuse, Schlick-GGX specular), no light size. `n` and `v`
// are view space, `albedo` is already linear (Godot's srgb_to_linear).
vec3 sun_radiance(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic, float specular) {
	float ndl = min(dot(n, l), 1.0);
	float cndl = max(ndl, 0.0);
	float cndv = max(dot(n, v), 1e-4);
	vec3 h = normalize(v + l);
	float cndh = clamp(dot(n, h), 0.0, 1.0);
	float cldh = clamp(dot(l, h), 0.0, 1.0);
	// Godot 4.7 builds spatial shaders with Lambert diffuse unless a shader
	// asks for diffuse_burley (measured: Burley was 2-7% too bright at
	// grazing views).
	vec3 diffuse = vec3(0.0);
	if (metallic < 1.0) {
		diffuse = sun_light.rgb * ((1.0 / PI) * cndl);
	}
	float r = clamp(roughness, 0.045, 1.0);
	float a = r * r;
	float dd = cndh * a;
	float k = a / (1.0 - cndh * cndh + dd * dd);
	float D = k * k * (1.0 / PI);
	float G = 0.5 / mix(2.0 * cndl * cndv, cndl + cndv, a);
	float m_h = 1.0 - cldh;
	float ldh5 = m_h * m_h * m_h * m_h * m_h;
	vec3 f0 = mix(vec3(0.16 * specular * specular), albedo, vec3(metallic));
	float f90 = clamp(50.0 * f0.g, 0.0, 1.0);
	vec3 F = f0 + (f90 - f0) * ldh5;
	vec3 spec = cndl * D * F * G * sun_light.rgb * sun_light.a;
	return diffuse * albedo * (1.0 - metallic) + spec;
}

// The emission that makes one pass show what Godot's base pass (emission
// `em`) plus its additive sun pass (`sun` linear, already shadowed) showed.
vec3 sun_compose(vec3 em, vec3 sun, vec3 vertex, float world_y, mat4 view_matrix) {
	vec4 fog = sun_fog_at(vertex, world_y, view_matrix);
	vec3 base = sun_g_s2l(em);
	vec3 a = sun_encode(mix(base, fog.rgb, fog.a));
	vec3 b = sun_encode(sun * (1.0 - fog.a));
	vec3 z = sun_decode(min(a + b, vec3(1.0)));
	float keep = max(1.0 - fog.a, 0.002);
	vec3 y = max((z - fog.rgb * fog.a) / keep, base);
	return sun_g_s2l_inv(y);
}

// Adds the shadowed sun to a fragment's emission. `albedo` and `em` are the
// values written to ALBEDO and EMISSION, `n` the view-space normal written
// to NORMAL, `v` VIEW, `vertex` VERTEX. Returns the new EMISSION.
vec3 sun_emission(vec3 albedo, vec3 em, vec3 n, vec3 v, vec3 vertex, float roughness, float metallic, float specular,
		vec3 world, float shadow, mat4 view_matrix) {
	if (sun_mode.x < 0.5) {
		return em;
	}
	vec3 l = normalize((view_matrix * vec4(sun_toward, 0.0)).xyz);
	vec3 sun = sun_radiance(normalize(n), v, l, sun_g_s2l(albedo), roughness, metallic, specular) * shadow;
	if (max(sun.r, max(sun.g, sun.b)) <= 0.0) {
		return em;
	}
	return sun_compose(em, sun, vertex, world.y, view_matrix);
}
