// Dinosaur Park 0.4.0 ground and low cover (src/viewer/shaders/park.vert,
// park.frag, ground.glsl), lit the 0.3.1 way: Godot's sun and its shadows
// for the key light, the sky-and-ground hemisphere as emission (hemi()),
// fog, Filmic and the grade in the environment. The surface paint (meadow,
// paths, roads, tracks, curbs, verges, sand, rock, decks) is 0.4.0's, in
// its sRGB paint space, converted to linear albedo at the end.
//
// Surface 0 (ground) and 1 (meadow blades, flowers, stones) share this
// file. Blades are two-sided, hence cull_disabled; host.gd may give the
// ground a cull_back copy.
shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/common.gdshaderinc"

// Zig's land paint tile (land_paint.zig): RG ripple slopes, B brush
// strokes, A stone faces. Data, not color: no source_color.
uniform sampler2D land_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;
uniform sampler2DArray ground_tex : filter_linear_mipmap, repeat_enable;
// hashPoint at each integer point from hash_origin, hash_side wide
// (src/godot/ground_hash.zig). 0: no texture, latticeNoise hashes instead.
uniform sampler2D hash_tex : filter_linear, repeat_disable;
uniform float hash_origin = -256.0;
uniform float hash_side = 0.0;
// Close-up detail (item-180, assets/environment/ground/): layers grass,
// dirt, rock, sand. detail_tex: RGB color multiplier / 2, A height.
// detail_nrm: tangent-space normal, +Y toward the image's top. Data, not
// color. detail_on is 0 until host.gd has loaded both arrays.
uniform sampler2DArray detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray detail_nrm : filter_linear_mipmap, repeat_enable;
uniform float detail_on = 0.0;
// 0 = 0.4.0 Living Paleoart procedural ground, 1 = 0.3.1 Tex.ground() layers.
uniform int ground_style = 0;
// 0 = Low, 1 = Medium, 2 = High/Ultra.
uniform int ground_quality = 2;
// Map cell in meters (Zig camera.details.z, map.cellSize()).
uniform float cell_size = 2.0;
// Simulation seconds (camera.details.x). Below 0: Godot's TIME instead.
uniform float seconds = -1.0;
// Meters at which meadow blades and stones have sunk away
// (0.3.1 Settings.clutter_distance()).
uniform float blade_limit = 70.0;
uniform float clutter_dist = 70.0;
uniform float clutter_share = 1.0;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 paint;
varying vec3 cover;
// Height above water, dryness, road verge code, unused.
varying vec4 land;
varying flat float kind;
varying float worn;
varying flat float clutter_drop;

float clock_seconds(float t) {
	return seconds >= 0.0 ? seconds : t;
}

void vertex() {
	vec4 color = CUSTOM0;
	vec3 world = VERTEX;
	wnrm = NORMAL;
	kind = -1.0;
	cover = vec3(0.0);
	land = vec4(0.0);
	worn = 0.0;
	clutter_drop = 0.0;
	if (color.a <= -16.0) {
		// terrain.curveTag: route and meadow corner weights in one cell.
		kind = -color.a;
		uint data = uint(color.r);
		cover = vec3(float(data & 31u), float((data >> 5u) & 63u), float((data >> 11u) & 63u)) / vec3(31.0, 63.0, 63.0);
		land = vec4(color.b, float(data >> 17u) / 127.0, 0.0, 0.0);
		worn = pasture_at(VERTEX.xz).r;
	} else if (color.a >= 2.0) {
		uint data = uint(color.a) - 2u;
		uint type = data & 7u;
		data >>= 3u;
		kind = float(type);
		if (type == 0u || type == 3u) {
			worn = pasture_at(VERTEX.xz).r;
		}
		if (type == 1u || type == 2u || type == 5u || type == 6u) {
			cover = vec3(float(data), cell_size, 0.0);
		} else {
			cover = vec3(float(data & 31u), float((data >> 5u) & 63u), float((data >> 11u) & 63u)) / vec3(31.0, 63.0, 63.0);
			land = vec4(color.b, color.r, float(data >> 17u), 0.0);
		}
	} else if (color.a == -6.0 || color.a == -7.0 || color.a == -11.0 || color.a == -12.0) {
		kind = color.a;
	}
	vec3 rgb = color.rgb;
	bool blade = color.a == -4.0 || color.a == -5.0;
	if (blade || color.a == -13.0) {
		float dist_m = distance(CAMERA_POSITION_WORLD, VERTEX);
		float seed_h = fract(sin(dot(floor(VERTEX.xz * 4.0), vec2(127.1, 311.7))) * 43758.5453);
		if (clutter_share <= 0.0 || seed_h > clutter_share || dist_m > clutter_dist) {
			clutter_drop = 1.0;
		} else {
			// Blades and stones sink into the meadow at the clutter distance.
			float fade = smoothstep(0.68 * blade_limit, blade_limit, dist_m);
			world.y -= 1.65 * fade;
			if (blade) {
				wnrm = vec3(0.0, 1.0, 0.0);
				vec2 cut = pasture_at(VERTEX.xz);
				float blade_scale = 1.0 - 0.57 * cut.g;
				world.y -= 0.75 * cut.r;
				if (color.a == -4.0) {
					// Zig keeps the clump root in NORMAL, but Godot packs normals
					// to unit length. The tip's own position varies the phase.
					float phase = clock_seconds(TIME) * (6.2831853 / 4096.0);
					vec2 at = VERTEX.xz;
					float wind = sin(dot(at, vec2(0.55, 0.37)) + phase * 1519.0)
							+ 0.48 * sin(dot(at, vec2(1.46, -0.73)) - phase * 2371.0);
					float gust = 1.0 + 0.33 * max(0.0, wind_strength - 0.7);
					world.xz += wind * vec2(0.055, 0.024) * blade_scale * (1.0 - fade) * gust;
				}
				if (rgb.g > rgb.r && rgb.g > rgb.b) {
					// Dry the blades and leave the flower heads intact.
					float lum = dot(rgb, vec3(0.3, 0.5, 0.2));
					rgb = mix(rgb, lum * vec3(1.45, 1.12, 0.58), 0.65 * dry_season);
				}
			}
		}
	}
	paint = rgb;
#ifdef SOLID_GROUND
	if (kind == -6.0) {
		// The title backdrop is one triangle; fold it to a point here so the
		// ground needs no discard (a discard turns off early depth testing for
		// every pixel of the costliest shader, December 20, 2026).
		world = vec3(0.0);
	}
#endif
	VERTEX = world;
	wpos = world;
}

// --- sky.glsl helpers ---------------------------------------------------------

float hashPoint(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloudNoise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t *= t * (3.0 - 2.0 * t);
	return mix(mix(hashPoint(i), hashPoint(i + vec2(1.0, 0.0)), t.x),
			mix(hashPoint(i + vec2(0.0, 1.0)), hashPoint(i + vec2(1.0, 1.0)), t.x), t.y);
}

// cloudNoise as one filtered fetch of the hash lattice: bilinear filtering
// at the smoothstep-shifted coordinate is the same four-corner blend. The
// shadowed sun runs the whole fragment a second time in Compatibility, so
// the hashes cost twice (item-174, December 20, 2026). No mipmaps, so the
// fetch is safe in branches.
float latticeNoise(vec2 p) {
	vec2 c = floor(p) - hash_origin;
	if (hash_side > 0.0 && min(c.x, c.y) >= 0.0 && max(c.x, c.y) < hash_side - 1.0) {
		vec2 t = fract(p);
		t *= t * (3.0 - 2.0 * t);
		return textureLod(hash_tex, (c + t + 0.5) / hash_side, 0.0).r;
	}
	return cloudNoise(p);
}

// --- ground.glsl ---------------------------------------------------------------

// A stroke narrower than a screen pixel loses coverage as well as contrast.
float groundStroke(float d, float radius, float aa) {
	return (1.0 - smoothstep(max(0.0, radius - aa), radius + aa, d)) * min(1.0, radius / aa);
}

// Three curved, tapered leaves share a root (ground.glsl leafFan).
float leafFan(vec2 q, vec2 sweep, float aa) {
	vec2 tile = floor(q);
	float seed = hashPoint(tile);
	vec3 r = fract(seed * vec3(17.13, 47.41, 9.19));
	vec2 local = fract(q) - 0.5 - (r.xy - 0.5) * 0.17;
	vec2 axis = normalize(sweep + vec2(r.z - 0.5, fract(seed * 81.3) - 0.5));
	local = mat2(axis, vec2(-axis.y, axis.x)) * local;
	local.y += 0.16;
	float t = local.y * (1.91 + 0.8 * r.z);
	float x = local.x - (r.x - 0.5) * 0.21 * t * t;
	vec3 u = t * vec3(1.36 + 0.24 * r.z, 1.0, 1.18 + 0.31 * r.y);
	vec3 center = vec3(-0.21, 0.025, 0.19) * u * (1.13 - 0.28 * u);
	vec3 width = vec3(0.044, 0.055, 0.034) * (1.0 - u * u);
	vec3 d = min(width - abs(x - center), u * 0.38);
	float edge = max(d.x, max(d.y, d.z));
	float mask = smoothstep(-aa, aa, edge);
	return mask * (smoothstep(0.10, 0.80, t) - 0.38) * smoothstep(0.22, 0.77, seed);
}

// Native wayCode: bits 1,2,4,8 join west, east, north, south.
vec2 openEdges(vec2 f, int joined) {
	vec4 d = vec4(f.x, 1.0 - f.x, f.y, 1.0 - f.y);
	if ((joined & 1) != 0) d.x = 1.0;
	if ((joined & 2) != 0) d.y = 1.0;
	if ((joined & 4) != 0) d.z = 1.0;
	if ((joined & 8) != 0) d.w = 1.0;
	return min(d.xz, d.yw);
}

// Paths (1), tour tracks (2), roads (5) and crossings (6). Curve holds the
// signed distance inside the route, distance from the center line,
// progress through a quarter turn and curb radius.
vec3 pavedGround(vec3 base, vec2 p, int kind_, vec3 marks, float pixel, float wash, vec4 curve, vec2 arcNormal, vec2 aggregate, inout vec3 normal) {
	float cell = max(1.0, marks.y);
	vec2 q = p / cell;
	vec2 f = fract(q);
	int code = int(marks.x + 0.5);
	int joined = code & 15;
	int other = (code >> 4) & 15;
	vec2 edges = openEdges(f, kind_ == 6 ? (joined | other) : joined);
	float edge = min(curve.x, min(edges.x, edges.y));
	float aa = pixel / cell;
	float rim = groundStroke(edge, kind_ == 1 ? 0.08 : 0.12, aa);
	float lengthwise = edges.x < edges.y ? p.y : p.x;
	if (curve.z >= 0.0 && curve.x < 0.25) {
		lengthwise = curve.z * 1.57079633 * curve.w * cell;
	}
	float blockEnd = groundStroke(0.5 - abs(fract(lengthwise * 2.0) - 0.5), 0.021, 2.0 * pixel);
	float closeUp = 1.0 - smoothstep(0.065, 0.26, pixel);
	if (kind_ == 1) {
		// Six staggered courses of limestone flags every four meters.
		float z = mod(p.y, 2.0);
		int course = int(step(0.5, z)) + int(step(1.5, z));
		int row = course + 3 * int(mod(floor(p.y / 2.0), 2.0));
		float offs = 35.0;
		if (row == 1) offs = 44.0;
		else if (row == 2) offs = 25.0;
		else if (row == 3) offs = 33.0;
		else if (row == 4) offs = 26.0;
		else if (row == 5) offs = 12.0;
		float depth = course == 1 ? 1.0 : 0.5;
		float along = z - (course == 0 ? 0.0 : (course == 1 ? 0.5 : 1.5));
		float x = p.x + offs / 64.0;
		float tint = hashPoint(vec2(floor(x), floor(p.y / 2.0) * 3.0 + float(course))) - 0.5;
		vec2 fromCenter = vec2(fract(x) - 0.5, along - 0.5 * depth);
		vec2 gap = vec2(0.5, 0.5 * depth) - abs(fromCenter);
		float joint = min(gap.x, gap.y);
		float seam = groundStroke(joint, 0.5 / 64.0, pixel);
		float bevel = groundStroke(joint, 0.026, pixel);
		float face = 0.072 * tint + 0.033 * bevel - 0.23 * seam * clamp(0.84 - wash, 0.35, 1.0);
		face += 0.080 * aggregate.x + 0.096 * aggregate.y;
		vec2 toward = gap.x < gap.y ? vec2(sign(fromCenter.x), 0.0) : vec2(0.0, sign(fromCenter.y));
		normal.xz += toward * (0.22 * bevel * (1.0 - rim) * (1.0 - smoothstep(0.006, 0.049, pixel)));
		if (pixel < 0.052) {
			float rowY = along * 12.0 + 0.72 * wash + tint * fract(x) * 1.7;
			float mark = cloudNoise(vec2(2.65 * fract(x) + tint * 71.0, rowY));
			face += 0.039 * (smoothstep(0.32, 0.68, mark) - 0.5) * (1.0 - smoothstep(0.012, 0.052, pixel));
		}
		float cut = groundStroke(abs(edge - 0.08), 0.006, aa);
		vec3 flags = vec3(0.906, 0.925, 0.943) * (1.0 + closeUp * face);
		vec3 border = vec3(0.68, 0.71, 0.73) * (1.0 - 0.21 * blockEnd + 0.17 * aggregate.y);
		return base * mix(flags, border, rim) * (1.0 + 0.054 * wash - 0.12 * cut);
	}

	// Across the route, measured from the lane marking or track crown.
	bool single = (joined & 3) == 0 || (joined & 12) == 0;
	bool marked = other != 0 && other != 15;
	bool north = marked ? other <= 3 : (joined & 3) == 0;
	float across = north ? f.x : f.y;
	float along = north ? f.y : f.x;
	float center = abs(across - 0.5);
	if (marked && other != 3 && other != 12) {
		center = (other & 5) != 0 ? across : 1.0 - across;
	}
	// A one-cell turn follows a quarter circle about the joined corner.
	bool turn = other == 0 && (joined == 5 || joined == 6 || joined == 9 || joined == 10);
	if (curve.y >= 0.0) {
		center = curve.y;
		across = 0.5 + center;
		along = fract(curve.z * 4.0);
		marked = true;
	} else if (turn) {
		vec2 delta = vec2((joined & 1) != 0 ? f.x : 1.0 - f.x, (joined & 4) != 0 ? f.y : 1.0 - f.y);
		center = abs(length(delta) - 0.5);
		across = 0.5 + center;
		along = 0.5 + 0.85 * (delta.x - delta.y);
	}
	if (kind_ == 2) {
		// Gravel tour track: two ruts and a grassy crown.
		float groove = 0.0;
		float grass = 0.0;
		if (marked || single || turn) {
			float grooveD = abs(center + 0.016 * wash - (marked ? 0.44 : 0.32));
			groove = groundStroke(grooveD, 0.070, aa + 0.038);
			grass = groundStroke(center, 0.13 + 0.035 * wash, aa + 0.055);
		}
		float fringe = groundStroke(edge, 0.075 + 0.026 * wash, aa + 0.04);
		base *= 0.94 + 0.16 * wash + 0.42 * aggregate.y + 0.13 * aggregate.x - 0.31 * groove;
		return base * mix(vec3(1.0), vec3(0.64, 0.97, 0.61), max(fringe, grass));
	}

	// A continuous concrete curb, a narrow gutter and warm cream paint.
	float gutter = groundStroke(abs(edge - 0.13), 0.051, aa + 0.015);
	vec3 curb = base * vec3(1.41, 1.38, 1.27) * (1.0 + 0.08 * wash + 0.16 * aggregate.y - 0.26 * blockEnd - 0.17 * gutter);
	vec3 cream = base * vec3(1.78, 1.72, 1.56) * (0.96 + 0.058 * wash);
	base *= vec3(0.55, 0.58, 0.75) * (1.0 + 0.10 * wash + 0.31 * aggregate.y + 0.09 * aggregate.x - 0.19 * gutter);
	// A gently crowned cross section and a raised curb.
	vec2 outward = edges.x < edges.y ? vec2(sign(f.x - 0.5), 0.0) : vec2(0.0, sign(f.y - 0.5));
	if (curve.z >= 0.0 && curve.x <= min(edges.x, edges.y)) outward = arcNormal;
	float lip = 1.0 - smoothstep(0.0, 0.14 + aa, edge);
	normal.xz += outward * (0.52 * lip + (1.0 - lip) * 0.20 * gutter);
	if (!turn && single && other == 0 && kind_ == 5) {
		normal.xz += (north ? vec2(1.0, 0.0) : vec2(0.0, 1.0)) * ((across - 0.5) * 0.39);
	}
	float paintLine;
	if (kind_ == 6) {
		// Zebra crossing.
		bool vertical = ((code >> 8) & 15) == 5;
		float stripe = abs(fract((vertical ? f.x : f.y) * 3.0) - 0.5);
		float run = vertical ? f.y : f.x;
		float ends = 1.0;
		if ((joined & (vertical ? 4 : 1)) != 0) ends *= smoothstep(0.08 - aa, 0.12 + aa, run);
		if ((joined & (vertical ? 8 : 2)) != 0) ends *= smoothstep(0.08 - aa, 0.12 + aa, 1.0 - run);
		paintLine = ends * groundStroke(stripe, 0.25, aa * 3.0);
	} else {
		float dash = 0.0;
		if (marked || turn || (single && other == 0)) {
			dash = groundStroke(center, 0.036, aa) * groundStroke(abs(along - 0.5), 0.28, aa);
			float tire = groundStroke(abs(abs(across - 0.5) - 0.24), 0.067, aa + 0.047);
			base *= 1.0 - 0.10 * tire;
		}
		paintLine = max(dash, groundStroke(abs(edge - 0.19), 0.023, aa));
	}
	vec3 road = mix(base, cream, paintLine);
	return mix(road, curb, rim);
}

// Eight planks per 2 m tile, grain along each plank.
vec3 deckPlanks(vec3 base, vec2 p) {
	float pixel = max(0.001, 0.5 * fwidth(p.y));
	float plank = floor(p.y * 4.0);
	float seed = hashPoint(vec2(plank, 3.0));
	float edge = 0.25 * (0.5 - abs(fract(p.y * 4.0) - 0.5));
	float seam = groundStroke(edge, 0.007, pixel);
	float bevel = groundStroke(edge, 0.020, pixel);
	vec2 timber = p * vec2(0.13, 0.54);
	float stain = textureGrad(land_tex, timber + seed, dFdx(timber), dFdy(timber)).b - 0.5;
	float tone = 0.24 * stain + 0.13 * (seed - 0.5) - 0.23 * seam - 0.09 * bevel;
	if (surface_detail > 0.5) {
		float growth = cloudNoise(vec2(p.x * 1.35, p.y * 18.0 + 31.0 * seed));
		float line = p.y * 54.0 + seed * 71.0 + stain * 1.4 + growth * 0.82;
		float grain = cloudNoise(vec2(p.x * 6.8 + seed, line));
		tone += 0.15 * (growth - 0.5) * (1.0 - smoothstep(0.014, 0.050, pixel));
		tone += 0.27 * (grain - 0.5) * (1.0 - smoothstep(0.005, 0.020, pixel));
	}
	vec3 oak = base * vec3(0.94, 0.99, 1.07);
	return oak * (1.0 + tone * (1.0 - smoothstep(0.04, 0.15, pixel))) * (1.0 - 0.15 * rain_amount);
}

// --- close-up detail textures (item-180) -----------------------------------

// Meters a tile: grass, dirt, rock, sand.
const vec4 DETAIL_TILE = vec4(1.5, 2.0, 4.0, 2.0);
// The detail fades out between these distances (meters).
const float DETAIL_NEAR = 16.0;
const float DETAIL_FAR = 42.0;

// How strongly each layer's color multiplier shows.
const vec4 DETAIL_GAIN = vec4(0.75, 0.8, 0.42, 0.8);
// How strongly each layer's relief bends the normal (rock's cracks softer).
const vec4 DETAIL_BEND = vec4(1.0, 1.0, 0.6, 1.0);

vec4 detailPlane(int layer, vec2 uv, vec2 gx, vec2 gy, out vec2 t) {
	float k = 1.0 / DETAIL_TILE[layer];
	vec3 at = vec3(uv * k, float(layer));
	t = textureGrad(detail_nrm, at, gx * k, gy * k).rg * 2.0 - 1.0;
	return textureGrad(detail_tex, at, gx * k, gy * k);
}

// One layer's color multiplier and height (rgba) and its world normal bend
// (x, z, y). Ground layers are projected from above. Rock is projected on the
// planes that face the surface most (triplanar, skipping planes that hardly
// show), so cliffs are not stretched. Gradients are passed in, so this is
// safe inside branches.
vec4 detailLayer(int layer, vec3 n, vec3 wdx, vec3 wdy, out vec3 bend) {
	vec2 t;
	if (layer != 2) {
		vec4 c = detailPlane(layer, wpos.xz, wdx.xz, wdy.xz, t);
		// Image right is +u (+x), image top is -v (-z).
		bend = vec3(t.x, -t.y, 0.0);
		return c;
	}
	vec3 axes = n * n;
	axes *= axes;
	axes /= max(0.0001, dot(axes, vec3(1.0)));
	vec4 c = vec4(0.0);
	bend = vec3(0.0);
	float used = 0.0;
	if (axes.y > 0.05) {
		c += detailPlane(2, wpos.xz, wdx.xz, wdy.xz, t) * axes.y;
		bend.xy += vec2(t.x, -t.y) * axes.y;
		used += axes.y;
	}
	if (axes.x > 0.05) {
		// Upright in the image is up the cliff.
		c += detailPlane(2, vec2(wpos.z, -wpos.y), vec2(wdx.z, -wdx.y), vec2(wdy.z, -wdy.y), t) * axes.x;
		bend.y += t.x * axes.x;
		bend.z += t.y * axes.x;
		used += axes.x;
	}
	if (axes.z > 0.05) {
		c += detailPlane(2, vec2(wpos.x, -wpos.y), vec2(wdx.x, -wdx.y), vec2(wdy.x, -wdy.y), t) * axes.z;
		bend.x += t.x * axes.z;
		bend.z += t.y * axes.z;
		used += axes.z;
	}
	return c / max(used, 0.0001);
}

// ground.glsl paintedGround. `land_` is height above water, dryness, verge
// code and cell size. Returns the sRGB paint; `normal` (world) is bent by
// the paving, strokes and rock faces; `rocky` gets the exposed stone.
vec3 paintedGround(vec3 base, vec2 p, float material, vec3 cover_, vec4 land_, float distanceM, float quality, float secs, float worn_, inout vec3 normal, out float rocky, out float wetness) {
	int kind_ = int(material + 0.5);
	rocky = 0.0;
	wetness = 0.0;
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	float hx = dFdx(land_.x);
	float hy = dFdy(land_.x);
	float pixel = max(0.001, 0.5 * max(length(dx), length(dy)));
	// World gradients for the detail textures, taken here, outside branches.
	vec3 wdx = dFdx(wpos);
	vec3 wdy = dFdy(wpos);
	float rise = max(0.001, 0.5 * (abs(hx) + abs(hy)));
	// Broad patches of meadow break up the bare field.
	vec2 field = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
	vec2 drift = vec2(latticeNoise(p * 0.17), latticeNoise(p.yx * 0.11 + 9.0)) - 0.5;
	float meadow = latticeNoise(field * vec2(0.139, 0.177) + drift * 0.49);
	float broad = smoothstep(0.24, 0.76, meadow) - 0.5;
	// Mipmapped strokes at the two grass scales.
	mat2 sweep = mat2(vec2(0.171, 0.083), vec2(-0.083, 0.171));
	vec2 uv = p + drift * 0.53;
	vec4 coarse = textureGrad(land_tex, uv * 0.044, dx * 0.044, dy * 0.044) - 0.5;
	vec4 small = textureGrad(land_tex, sweep * uv, sweep * dx, sweep * dy) - 0.5;
	float stroke = 0.75 * coarse.b + 0.19 * coarse.a;
	float bristle = 0.85 * small.b + 0.16 * small.a;
	vec2 aggregate = small.ba;
	if (quality > 0.5) {
		vec2 grit = textureGrad(land_tex, p * 0.51, dx * 0.51, dy * 0.51).ba - 0.5;
		aggregate = 0.60 * aggregate + 0.80 * grit;
		bristle += 0.38 * grit.x;
	}
	float wash = 0.55 * broad + 0.58 * stroke + 0.26 * bristle;

	float verge = land_.z;
	float shoulder = 1.0;
	float coverage = 0.0;
	int pavingKind = kind_;
	vec3 pigment = base;
	vec3 marks = cover_;
	vec2 arcNormal = vec2(0.0);
	vec4 curve = vec4(1.0, -1.0, -1.0, 1.0);
	if (kind_ == 1 || kind_ == 2 || kind_ == 5 || kind_ == 6) {
		coverage = 1.0;
	} else if (kind_ >= 16) {
		// terrain.curveTag: surface (3), joins and markings (8), bend (12).
		int route = kind_ - 16;
		kind_ = route & 7;
		int way = (route >> 3) & 255;
		int bend = route >> 11;
		int other = way >> 4;
		bool diagonal = (kind_ == 0 || kind_ == 2) && (other == 3 || other == 12);
		bool track = diagonal || bend >= 401;
		bool fillet = !diagonal && bend >= (track ? 601 : 201);
		bool paved = kind_ == 5 || kind_ == 2;
		vec2 q = p / land_.w;
		if (diagonal) {
			float sep = other == 3 ? q.x - q.y : q.x + q.y;
			curve.y = abs(sep - float(bend - 1024)) * 0.70710678;
			curve.x = 1.05 - curve.y;
		} else {
			// ground.bendCode groups every cell of a turn about one corner.
			int span = track ? 4 : 6;
			int b = bend - (track ? 401 : 1) - (fillet ? 200 : 0);
			int quadrant = b / (span * span);
			ivec2 offset = ivec2((b / span) % span, b % span);
			vec2 f = fract(q);
			bool flipX = (quadrant & 1) != 0;
			bool flipZ = (quadrant & 2) != 0;
			vec2 local = vec2(offset) + vec2(flipX ? 1.0 - f.x : f.x, flipZ ? 1.0 - f.y : f.y);
			float r = length(local);
			float mid = track ? 2.0 : 3.0;
			curve.x = fillet ? r - 1.0 : mid - 1.0 - abs(r - mid);
			if (!fillet || track) curve.y = abs(r - mid);
			if (!track && r > 0.0) {
				curve.z = atan(local.y, local.x) * 0.63661977;
				curve.w = r > mid ? 5.0 : 1.0;
				vec2 direction = vec2(flipX ? -1.0 : 1.0, flipZ ? -1.0 : 1.0);
				arcNormal = direction * local / r * (r > mid ? 1.0 : -1.0);
			}
			int towardX = flipX ? 2 : 1;
			int towardZ = flipZ ? 8 : 4;
			if (fillet && paved && !track) {
				way |= offset.x > 0 ? towardX : towardZ;
			}
			if (!paved && !track) {
				verge = 0.0;
				if (offset.x == 5) verge = float(way & 15 & ~towardX);
				if (offset.y == 5) verge = float(way & 15 & ~towardZ);
			}
		}
		if (!track) shoulder = max(0.0, -curve.x);
		float aa = pixel / land_.w;
		if (paved || land_.x > 0.05) {
			coverage = smoothstep(-aa, aa, curve.x);
		}
		float bright = fillet && paved ? base.g : mix(1.0, base.g, 0.25);
		pigment = (track ? vec3(162.0, 135.0, 102.0) : vec3(129.0, 124.0, 114.0)) * (bright / 255.0);
		marks = vec3(float(fillet && paved && !track ? way : 255), land_.w, 0.0);
		pavingKind = track ? 2 : 5;
		if (paved) kind_ = 0;
	}
	vec3 paving = vec3(0.0);
	if (coverage > 0.0) {
		vec3 pavedNormal = normal;
		// Wet in the rain (ground.glsl damp).
		paving = pavedGround(pigment, p, pavingKind, marks, pixel, wash, curve, arcNormal, aggregate, pavedNormal) * (1.0 - 0.15 * rain_amount);
		normal = mix(normal, pavedNormal, coverage);
		if (coverage >= 1.0) return paving;
	}
	// Blend pigments after interpolation.
	float brightness = base.g;
	vec3 w = clamp(cover_, 0.0, 1.0);
	// Keep the mesher's exposed ridges, then break up long grassy slopes.
	float jag = 0.45 * wash + 0.20 * coarse.r;
	float highland = smoothstep(6.0, 24.0, land_.x);
	float slope = smoothstep(0.072, 0.25, 1.0 - normal.y);
	float rock = max(w.z, slope * (0.62 + 0.28 * highland));
	float rubble = (jag * 1.62 + 0.25 * coarse.a) * smoothstep(0.0, 0.21, rock);
	float stone = smoothstep(0.23, 0.82, rock + rubble);
	float sand = smoothstep(0.27, 0.73, w.y + jag);
	float wet = 1.0 - smoothstep(-rise, 0.36 + rise, land_.x + 0.09 * wash);
	sand = max(sand, wet);
	// Close-up detail textures, High and up (item-180). Their heights decide
	// the edges near the camera: stone shows through the grass in its cracks.
	float near = 0.0;
	vec4 dmix = vec4(0.5);
	vec3 dbend = vec3(0.0);
	float gain = 0.0;
	if (quality >= 2.0 && detail_on > 0.5 && distanceM < DETAIL_FAR) {
		near = 1.0 - smoothstep(DETAIL_NEAR, DETAIL_FAR, distanceM);
		float trodden = smoothstep(0.30, 0.80, worn_) + smoothstep(0.24, 0.83, w.x + 0.58 * wash) * smoothstep(0.12, 0.68, w.x + jag);
		vec4 weight = vec4(1.0, clamp(trodden, 0.0, 1.0), stone, sand);
		weight.x = (1.0 - weight.y) * (1.0 - stone) * (1.0 - sand);
		weight.y *= (1.0 - stone) * (1.0 - sand);
		vec4 h = vec4(0.5);
		vec4 col[4];
		vec3 bends[4];
		for (int i = 0; i < 4; i++) {
			col[i] = vec4(0.5);
			bends[i] = vec3(0.0);
			if (weight[i] > 0.01) {
				col[i] = detailLayer(i, normal, wdx, wdy, bends[i]);
				h[i] = col[i].a;
			}
		}
		// Height blend: the higher layer wins inside a narrow band.
		vec4 ramp = smoothstep(vec4(0.01), vec4(0.12), weight);
		vec4 lift = weight + h * 0.6 * ramp;
		float top = max(max(lift.x, lift.y), max(lift.z, lift.w)) - 0.18;
		vec4 b = max(lift - top, vec4(0.0)) * ramp;
		b /= max(0.0001, dot(b, vec4(1.0)));
		dmix = col[0] * b.x + col[1] * b.y + col[2] * b.z + col[3] * b.w;
		vec4 bb = b * DETAIL_BEND;
		dbend = bends[0] * bb.x + bends[1] * bb.y + bends[2] * bb.z + bends[3] * bb.w;
		gain = dot(b, DETAIL_GAIN);
		// Move the painted stone and sand edges the same way.
		float edge = 4.0 * near;
		stone = clamp(stone + (h.z - h.x) * edge * stone * (1.0 - stone), 0.0, 1.0);
		sand = clamp(sand + (h.w - mix(h.x, h.y, weight.y)) * edge * sand * (1.0 - sand) * (1.0 - wet), 0.0, 1.0);
	}
	float grass = (1.0 - stone) * (1.0 - sand);
	vec3 leaf = vec3(109.0, 143.0, 69.0) / 255.0;
	vec3 moss = vec3(62.0, 93.0, 58.0) / 255.0;
	vec3 straw = vec3(169.0, 154.0, 91.0) / 255.0;
	vec3 earth = vec3(143.0, 110.0, 78.0) / 255.0;
	// Deep moss in the joints between tufts, straw on the brighter tips.
	float dry = mix(land_.y, 1.0, dry_season * (0.55 + 0.40 * broad));
	float leafTone = 0.50 + 0.39 * broad + 0.40 * stroke + 0.59 * bristle;
	base = mix(moss, leaf, smoothstep(0.00, 0.68, leafTone));
	base = mix(base, mix(leaf, straw, 0.54), smoothstep(0.58, 1.0, leafTone));
	base = mix(base, straw * (base.g / leaf.g), dry);
	vec3 tint = vec3(0.13, 0.14, 0.11) * broad + vec3(0.10, 0.14, 0.12) * stroke + 0.19 * bristle;
	normal.xz += (0.12 * coarse.rg + 0.07 * small.rg) * (1.0 - stone);
	float detail = (1.0 - smoothstep(0.017, 0.075, pixel)) * (1.0 - smoothstep(34.0, 82.0, distanceM));
	if (quality >= 1.0 && detail > 0.0 && grass > 0.0 && w.x < 0.7) {
		vec2 clump = (p + drift) * vec2(2.08, 2.28) + vec2(meadow, broad) * 1.7;
		vec2 lean = vec2(0.71, 0.0) + vec2(0.32, 2.8) * drift;
		float blades = leafFan(clump, lean, pixel * 2.0 + 0.011);
		if (quality >= 2.0) {
			blades += 0.64 * leafFan(mat2(vec2(1.41, -0.76), vec2(0.76, 1.41)) * clump + 4.37, lean, pixel * 3.2 + 0.012);
		}
		tint += vec3(0.33, 0.27, 0.11) * blades * detail;
	}
	// GrazeMarks: thin grass first, then break through to trampled soil (ground.glsl:341-348).
	if (worn_ > 0.02 && grass > 0.0) {
		float ragged = meadow * 0.6 + 0.4 * latticeNoise(field * 0.43);
		float bare = smoothstep(0.42, 0.78, worn_ + (ragged - 0.5) * 0.8);
		vec3 dirt = earth * (0.91 + wash * 0.13 + 0.41 * aggregate.y);
		vec3 thin = mix(base, mix(straw, dirt, 0.12), smoothstep(0.05, 0.55, worn_) * 0.7);
		base = mix(base, mix(thin, dirt, bare), grass);
		tint *= 1.0 - grass * bare * 0.68;
	}
	base *= 1.0 + tint;

	// Moss on the fringe of a wood, litter at its center.
	float forest = smoothstep(0.12, 0.68, w.x + jag);
	vec3 litter = mix(moss, earth * 0.78, smoothstep(0.24, 0.83, w.x + 0.58 * wash));
	if (kind_ == 4) litter = earth;
	litter *= 1.0 + 0.22 * wash + 0.45 * aggregate.y + 0.16 * bristle;
	float leaves = smoothstep(0.13, 0.41, bristle) * smoothstep(0.02, 0.24, coarse.b);
	base = mix(base, mix(litter, straw, 0.51 * leaves), forest);
	vec3 beach = vec3(216.0, 196.0, 154.0) / 255.0 * (0.96 + 0.14 * wash + 0.13 * aggregate.x + 0.11 * aggregate.y);
	// Submerged sand catches the broken light of crossing ripples.
	if (land_.x < 0.0 && sand > 0.0 && quality > 1.5) {
		float sun_k = length(fill_dir);
		vec2 bedUV = p + fill_dir.xz * 0.6 * land_.x;
		float tick = secs / 4096.0;
		vec2 a = textureGrad(land_tex, bedUV * 0.074 + vec2(86.0, 53.0) * tick, dx * 0.074, dy * 0.074).rg;
		vec2 b = textureGrad(land_tex, bedUV * 0.19 + vec2(-107.0, 127.0) * tick, dx * 0.19, dy * 0.19).rg;
		float lens = smoothstep(0.15, 0.58, max(abs(a.x + b.y - 1.0), abs(a.y + b.x - 1.0)));
		beach *= 1.0 + sun_k * (lens - 0.46) * 0.33 * smoothstep(0.0, 0.22, -land_.x);
	}
	base = mix(base, beach, sand);
	if (stone > 0.0) {
		// Strata tilted through the hillside in three dimensions.
		float bed = 0.74 * (land_.x + dot(p, vec2(0.12, -0.07))) + 0.80 * broad + 0.12 * stroke;
		float slab = latticeNoise(vec2(p.x * 0.37 + p.y * 0.26, bed * 1.23));
		if (quality >= 1.0) {
			bed += 0.64 * (latticeNoise(vec2(p.x * 0.17 - p.y * 0.23, bed * 0.43)) - 0.5);
		}
		float aa = rise + 0.19 * pixel;
		float seam = groundStroke(abs(fract(bed) - 0.5), 0.044, aa + 0.018);
		float lip = groundStroke(abs(fract(bed - 0.083) - 0.5), 0.044, aa + 0.022);
		// Softened by about 40% (Matt, 2026-12-20).
		float strata = (0.075 * lip - 0.15 * seam) * smoothstep(0.33, 0.69, 0.24 * meadow + 0.76 * slab);
		// Project the chipped faces across the cliff (triplanar).
		vec3 axes = normal * normal;
		axes *= axes;
		axes /= max(0.0001, dot(axes, vec3(1.0)));
		vec2 tilt = vec2(0.12, -0.07);
		float h = land_.x + dot(p, tilt);
		float alongX = hx + dot(dx, tilt);
		float alongY = hy + dot(dy, tilt);
		vec3 point = vec3(p, h);
		vec3 ds = vec3(dx, alongX);
		vec3 dt = vec3(dy, alongY);
		vec4 face;
		float chip = 0.18 * bristle;
		// The six-tap triplanar rock is High and up (Matt, 2026-12-19).
		if (quality >= 2.0) {
			face = textureGrad(land_tex, 0.022 * p, 0.022 * dx, 0.022 * dy) * axes.y;
			face += textureGrad(land_tex, 0.022 * point.yz, 0.022 * ds.yz, 0.022 * dt.yz) * axes.x;
			face += textureGrad(land_tex, 0.022 * point.xz, 0.022 * ds.xz, 0.022 * dt.xz) * axes.z;
			vec2 skin = textureGrad(land_tex, 0.10 * p, 0.10 * dx, 0.10 * dy).ba * axes.y;
			skin += textureGrad(land_tex, 0.10 * point.yz, 0.10 * ds.yz, 0.10 * dt.yz).ba * axes.x;
			skin += textureGrad(land_tex, 0.10 * point.xz, 0.10 * ds.xz, 0.10 * dt.xz).ba * axes.z;
			chip += dot(skin - 0.5, vec2(0.26, 0.48));
		} else {
			// Low and Medium: one planar sample stands in for all three.
			face = textureGrad(land_tex, 0.022 * p, 0.022 * dx, 0.022 * dy);
		}
		face -= 0.5;
		float ledge = strata * (0.56 + 1.35 * abs(face.a));
		float tone = clamp(0.50 + 0.46 * wash + (slab - 0.5) * 0.55 + 0.86 * face.a + 0.33 * face.b + ledge + chip, 0.0, 1.0);
		vec3 mineral = mix(vec3(81.0, 75.0, 88.0), vec3(181.0, 172.0, 150.0), tone) / 255.0;
		mineral *= 1.0 + ledge + 0.28 * chip;
		normal.y += (0.43 * face.a + 0.37 * face.b + ledge) * stone;
		normal.xz += face.rg * 0.24 * stone;
		base = mix(base, mineral, stone);
	}
	if (verge > 0.5 || shoulder < 1.0) {
		// Gravel feathered into the field beside a road, sealed at the curb.
		vec2 edges = openEdges(fract(p / land_.w), ~int(verge + 0.5));
		float edge = min(shoulder, min(edges.x, edges.y));
		float band = 1.0 - smoothstep(0.02, 0.31 + wash * 0.11, edge);
		vec3 gravel = mix(earth, vec3(140.0, 133.0, 119.0) / 255.0, 0.74);
		float seal = groundStroke(edge, 0.037, pixel / land_.w + 0.019);
		base = mix(base, gravel * (0.94 + 0.17 * wash + 0.47 * aggregate.y - 0.30 * seal), band * (1.0 - wet));
	}
	// Dark wet sand and a cooler submerged bed beneath translucent water.
	// Godot's sun reaches the bed undimmed, so take 0.3.1's deeper
	// blue-green tint (terrain.gdshader) for the light lost in the water.
	if (near > 0.0) {
		// Finer strokes and soft relief on top of the paint. The multiplier
		// goes on the sRGB paint, which roughly doubles its contrast in
		// linear light: the gains were tuned that way (item-180).
		base *= mix(vec3(1.0), dmix.rgb * 2.0, gain * near);
		normal += dbend.xzy * (0.55 * near);
	}
	float depth = clamp(-land_.x * 0.7, 0.0, 1.0);
	vec3 turf = base * brightness * (1.0 - 0.16 * wet) * mix(vec3(1.0), vec3(0.45, 0.68, 0.74), depth);
	rocky = stone * (1.0 - coverage);
	wetness = wet * (1.0 - coverage);
	return mix(turf, paving, coverage);
}

// --- 0.3.1 ground_tex comparison path (0ac406c5:shaders/terrain.gdshader) ---

vec3 _bed_coords_031(vec3 p) {
	return vec3(p.x, p.y + 0.12 * p.x - 0.07 * p.z, p.z) * 0.1;
}

vec3 _grass_color_031(vec3 c, float patch_v, float dryness) {
	const vec3 leaf = vec3(109.0, 143.0, 69.0) / 255.0;
	const vec3 dry_grass = vec3(169.0, 154.0, 91.0) / 255.0;
	float season = dry_season * mix(0.35, 0.75, patch_v);
	return mix(c, dry_grass * (c.g / leaf.g), mix(dryness, 1.0, season));
}

vec3 ground031(vec3 base, vec2 p, float material, vec3 cover_, vec4 land_, float quality, float worn_, inout vec3 normal, out float rocky, out float wetness) {
	int kind_ = int(material + 0.5);
	rocky = 0.0;
	wetness = 0.0;
	vec2 uv = p * 0.19;
	vec3 world_dx = dFdx(wpos);
	vec3 world_dy = dFdy(wpos);
	vec2 dx = world_dx.xz * 0.19;
	vec2 dy = world_dy.xz * 0.19;
	float macro = 0.5;
	float patch_v = 0.5;
	if (quality >= 1.0) {
		vec2 nz = texture(noise_tex, p * 0.031).rg;
		macro = nz.r;
		patch_v = nz.g;
	}
	float jag = (macro - 0.5) * 0.7;
	float w_dirt = smoothstep(0.3, 0.7, cover_.x + jag);
	float w_sand = smoothstep(0.3, 0.7, cover_.y + jag);
	float w_rock = smoothstep(0.3, 0.7, cover_.z + jag);
	vec3 c = textureGrad(ground_tex, vec3(uv, 0.0), dx, dy).rgb;
	if (quality >= 1.0) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 0.23 + 0.5, 0.0), dx * 0.23, dy * 0.23).rgb, 0.4);
		c *= mix(0.9, 1.1, smoothstep(0.25, 0.75, patch_v));
	}
	c = _grass_color_031(c, patch_v, land_.y);
	if (worn_ > 0.02) {
		float ragged = texture(noise_tex, p * 0.11).r * 0.6 + texture(noise_tex, p * 0.43).g * 0.4;
		float k = smoothstep(0.42, 0.78, worn_ + (ragged - 0.5) * 0.8);
		vec3 dirt = textureGrad(ground_tex, vec3(uv, 1.0), dx, dy).rgb;
		dirt = mix(dirt, vec3(dot(dirt, vec3(0.3, 0.5, 0.2))) * vec3(1.08, 1.0, 0.86), 0.35);
		vec3 thin = mix(c, mix(_grass_color_031(c, patch_v, 1.0), dirt, 0.12), smoothstep(0.05, 0.55, worn_));
		c = mix(thin, dirt, k);
	}
	vec3 grass = c;
	if (w_dirt > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv, 1.0), dx, dy).rgb, w_dirt);
	}
	if (w_sand > 0.003) {
		c = mix(c, textureGrad(ground_tex, vec3(uv, 2.0), dx, dy).rgb, w_sand);
	}
	if (w_rock > 0.003) {
		if (quality >= 1.0) {
			vec3 w = normal * normal;
			w *= w;
			w /= max(0.0001, dot(w, vec3(1.0)));
			vec3 b = _bed_coords_031(wpos);
			vec3 bx = _bed_coords_031(world_dx);
			vec3 by = _bed_coords_031(world_dy);
			vec3 stone = textureGrad(ground_tex, vec3(b.zy, 6.0), bx.zy, by.zy).rgb * w.x;
			stone += textureGrad(ground_tex, vec3(b.xz, 6.0), bx.xz, by.xz).rgb * w.y;
			stone += textureGrad(ground_tex, vec3(b.xy, 6.0), bx.xy, by.xy).rgb * w.z;
			c = mix(c, stone, w_rock);
		} else {
			c = mix(c, textureGrad(ground_tex, vec3(uv, 6.0), dx, dy).rgb, w_rock);
		}
	}
	if (kind_ == 1 || kind_ == 2 || kind_ == 5 || kind_ == 6 || kind_ >= 16) {
		float cell = max(1.0, land_.w);
		vec2 q = p / cell;
		vec2 f = fract(q);
		float aa = max(length(fwidth(q)), 0.004);
		vec2 wuv = p * 0.25;
		vec2 wdx = dx * (0.25 / 0.19);
		vec2 wdy = dy * (0.25 / 0.19);
		int route_kind = kind_;
		int code = int(cover_.x + 0.5);
		float coverage = 1.0;
		float edge = 0.5;
		if (kind_ >= 16) {
			int route = kind_ - 16;
			route_kind = route & 7;
			code = (route >> 3) & 255;
			int bend = route >> 11;
			int other_r = code >> 4;
			bool diagonal = (route_kind == 0 || route_kind == 2) && (other_r == 3 || other_r == 12);
			bool track = diagonal || bend >= 401;
			bool fillet = !diagonal && bend >= (track ? 601 : 201);
			if (diagonal) {
				float sep = other_r == 3 ? q.x - q.y : q.x + q.y;
				edge = 1.05 - abs(sep - float(bend - 1024)) * 0.70710678;
			} else {
				int span = track ? 4 : 6;
				int b = bend - (track ? 401 : 1) - (fillet ? 200 : 0);
				int quadrant = b / (span * span);
				ivec2 offset = ivec2((b / span) % span, b % span);
				bool flipX = (quadrant & 1) != 0;
				bool flipZ = (quadrant & 2) != 0;
				vec2 local = vec2(offset) + vec2(flipX ? 1.0 - f.x : f.x, flipZ ? 1.0 - f.y : f.y);
				float r = length(local);
				float mid = track ? 2.0 : 3.0;
				edge = fillet ? r - 1.0 : mid - 1.0 - abs(r - mid);
			}
			coverage = (route_kind == 5 || route_kind == 2 || land_.x > 0.05) ? smoothstep(-aa, aa, edge) : 0.0;
			route_kind = track ? 2 : 5;
		} else {
			int joined = code & 15;
			vec2 oe = openEdges(f, joined);
			edge = min(oe.x, oe.y);
		}
		if (coverage > 0.0) {
			vec3 way_c = c;
			const vec3 gravel = vec3(140.0, 133.0, 119.0) / 255.0;
			const vec3 road_paint = vec3(230.0, 214.0, 178.0) / 255.0;
			if (route_kind == 5 || route_kind == 6) {
				way_c = textureGrad(ground_tex, vec3(wuv, 5.0), wdx, wdy).rgb;
				float curb = 1.0 - smoothstep(0.10 - aa, 0.10 + aa, edge);
				way_c = mix(way_c, gravel * 1.15, curb * 0.85);
				float el = 1.0 - smoothstep(0.03, 0.03 + aa * 2.0, abs(edge - 0.20));
				way_c = mix(way_c, road_paint, el * (1.0 - curb));
			} else if (route_kind == 2) {
				vec3 grav = textureGrad(ground_tex, vec3(uv * 1.3, 1.0), dx * 1.3, dy * 1.3).rgb;
				vec3 fine = textureGrad(ground_tex, vec3(uv * 1.7 + 0.3, 2.0), dx * 1.7, dy * 1.7).rgb;
				way_c = mix(grav * 1.3, fine * vec3(0.86, 0.8, 0.7), 0.45);
				float fringe = 1.0 - smoothstep(0.0, 0.07, edge + jag * 0.06);
				way_c = mix(way_c, grass * 0.9, fringe * 0.75);
			} else {
				way_c = textureGrad(ground_tex, vec3(wuv, 4.0), wdx, wdy).rgb;
				float rim = 1.0 - smoothstep(0.08 - aa, 0.08 + aa, edge);
				way_c = mix(way_c, gravel, rim * 0.78);
			}
			c = mix(c, way_c, coverage);
		}
	}
	float wet = 1.0 - smoothstep(0.0, 0.35, land_.x);
	c *= (0.9 + 0.2 * macro) * (1.0 - 0.3 * wet);
	float deep = clamp(-land_.x * 0.35, 0.0, 1.0);
	c = mix(c, c * vec3(0.45, 0.75, 0.8), deep);
	rocky = w_rock;
	wetness = wet;
	return c;
}

void fragment() {
#ifndef SOLID_GROUND
	if (kind == -6.0 || clutter_drop > 0.5) {
		// Title backdrop at infinity, or clutter culled cleanly per triangle without spikes.
		discard;
	}
#endif
	vec3 n = dot(wnrm, wnrm) > 0.001 ? normalize(wnrm) : vec3(0.0, 1.0, 0.0);
	if (kind == -7.0) {
		// On the title stage the ground recedes smoothly into the dark backdrop.
		vec3 to_eye = CAMERA_POSITION_WORLD - wpos;
		float tilt = to_eye.y / max(0.001, length(to_eye.xz));
		float fog = exp(-11.0 * max(0.0, tilt - 0.05));
		// Three times the floor color under the studio's unit-energy sun reads
		// as 0.3.1's dim stage after the filmic tone map; at 1x the toe
		// crushed it into the backdrop and hid the animal's shadow
		// (Matt, 2026-12-20). The shadow side keeps a quarter of its tint.
		vec3 floor_lin = srgb_to_lin(vec3(57.0, 66.0, 43.0) / 255.0) * 3.0;
		vec3 bg_lin = srgb_to_lin(vec3(10.0, 15.0, 13.0) / 255.0);
		vec3 shadow_lin = vec3(0.345, 0.39, 0.54) * 0.25;
		vec3 title_albedo = floor_lin * (1.0 - fog);
		vec3 title_n = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
		ALBEDO = title_albedo;
		EMISSION = sun_emission(title_albedo, bg_lin * fog + floor_lin * (1.0 - fog) * shadow_lin, title_n, VIEW, VERTEX, 0.92, 0.0,
				0.08 * (1.0 - fog), wpos, sun_shadow(wpos, wnrm, VERTEX.z), VIEW_MATRIX);
		NORMAL = title_n;
		ROUGHNESS = 0.92;
		SPECULAR = 0.08 * (1.0 - fog);
	} else {
		float quality = surface_detail > 0.5 ? float(clamp(ground_quality, 0, 2)) : 0.0;
		vec3 surface = paint;
		float rocky = 0.0;
		float wet = 0.0;
		float rough = 0.92;
		if (kind >= 0.0) {
			vec4 l = vec4(land.xyz, cell_size);
			if (ground_style == 1) {
				surface = ground031(paint, wpos.xz, kind, cover, l, quality, worn, n, rocky, wet);
				rough = 0.95;
			} else {
				float distanceM = length(CAMERA_POSITION_WORLD - wpos);
				surface = paintedGround(paint, wpos.xz, kind, cover, l, distanceM, quality, clock_seconds(TIME), worn, n, rocky, wet);
				// 0.4.0 adds sky fill where the open ground carries rock weight.
				if (kind < 0.5 || abs(kind - 3.0) < 0.5) rocky = max(rocky, cover.z * 0.5);
				if (kind > 0.5 && kind < 6.5 && abs(kind - 3.0) > 0.5 && abs(kind - 4.0) > 0.5) rough = 0.82;
			}
		} else if (kind == -11.0) {
			surface = deckPlanks(paint, wpos.xz);
			rough = 0.8;
		} else if (kind == -12.0) {
			surface = deckPlanks(paint, wpos.zx);
			rough = 0.8;
		}
		n = normalize(n);
		vec3 c = srgb_to_lin(clamp(surface, vec3(0.0), vec3(1.6)));
		vec3 ground_albedo = c * cloud_factor(wpos.xz);
		vec3 view_n = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
		float ground_rough = mix(rough, 0.45, wet);
		float ground_spec = 0.12 + 0.3 * wet;
		ALBEDO = ground_albedo;
		// Exposed stone catches cool skylight even on steep, shaded faces.
		vec3 ground_em = ground_albedo * (hemi(n) + amb_sky * (0.42 * rocky));
		EMISSION = sun_emission(ground_albedo, ground_em, view_n, VIEW, VERTEX, ground_rough, 0.0, ground_spec,
				wpos, sun_shadow(wpos, wnrm, VERTEX.z), VIEW_MATRIX);
		NORMAL = view_n;
		ROUGHNESS = ground_rough;
		SPECULAR = ground_spec;
	}
}
