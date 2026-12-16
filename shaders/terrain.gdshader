// Terrain: grass, dirt, sand and rock blended by per-vertex weights (UV =
// dirt, sand; UV2.x = rock), noise breaking up the blend edges and hiding
// the tiling. Paths, roads, zebra crossings and tour track are laid per cell
// (UV2.y = Terrain._way_code): paving with a stone rim, tarmac with curbs,
// edge lines and a center line, gravel with wheel ruts. A grass cell beside
// a road carries a verge code (way 6) so the shoulder meets the curb. The
// shore is wet and cloud shadows drift over.
shader_type spatial;
render_mode cull_back;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/palette.gdshaderinc"

uniform sampler2DArray ground_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 road_paint;
uniform vec3 gravel;
uniform vec3 limestone;
uniform float water_level = 0.0;
uniform float detail = 1.0;
uniform float cell_size = 2.0;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
	// Decode ground.zig's weights before interpolation. The corner noise
	// cancels in red minus blue, even on paving with quarter-strength tint.
	float dry = clamp((COLOR.r - COLOR.b) / 0.16, 0.0, 1.0);
	COLOR.rg = vec2(dry, COLOR.g - 0.05 * dry);
}

// Bits of a neighbor mask: 1 west (-x), 2 east, 4 north (-z), 8 south.
bool has(float mask, float b) {
	return mod(floor(mask / b + 0.001), 2.0) > 0.5;
}

// Distance (in cells) to the nearest edge whose neighbor the way does not
// run on into (`open`); y = 1 when that edge runs along z.
vec2 edge_dist(vec2 f, float joined) {
	vec2 d = vec2(1.0, 0.0);
	if (!has(joined, 1.0) && f.x < d.x) { d = vec2(f.x, 1.0); }
	if (!has(joined, 2.0) && 1.0 - f.x < d.x) { d = vec2(1.0 - f.x, 1.0); }
	if (!has(joined, 4.0) && f.y < d.x) { d = vec2(f.y, 0.0); }
	if (!has(joined, 8.0) && 1.0 - f.y < d.x) { d = vec2(1.0 - f.y, 0.0); }
	return d;
}

// 1 beside each edge listed in `mask` (the same bit order as edge_dist),
// falling off across `reach` cells. Used for the gravel shoulder.
float edge_band(vec2 f, float mask, float reach) {
	float band = 0.0;
	if (has(mask, 1.0)) { band = max(band, 1.0 - smoothstep(0.02, reach, f.x)); }
	if (has(mask, 2.0)) { band = max(band, 1.0 - smoothstep(0.02, reach, 1.0 - f.x)); }
	if (has(mask, 4.0)) { band = max(band, 1.0 - smoothstep(0.02, reach, f.y)); }
	if (has(mask, 8.0)) { band = max(band, 1.0 - smoothstep(0.02, reach, 1.0 - f.y)); }
	return band;
}

// Across (0 on the center line, in cells) and along a way that runs straight
// through the cell or bends round a corner of it; z = 0 for junctions, ends
// of nothing, and ways two or more cells wide.
vec3 run(vec2 f, float joined) {
	bool w = has(joined, 1.0);
	bool e = has(joined, 2.0);
	bool n = has(joined, 4.0);
	bool s = has(joined, 8.0);
	if ((n || s) && !(w || e)) {
		return vec3(f.x - 0.5, f.y, 1.0);
	}
	if ((w || e) && !(n || s)) {
		return vec3(f.y - 0.5, f.x, 1.0);
	}
	if (w != e && n != s) {
		vec2 d = f - vec2(e ? 1.0 : 0.0, s ? 1.0 : 0.0);
		return vec3(length(d) - 0.5, atan(d.y, d.x) * 0.6366, 1.0);
	}
	return vec3(0.0);
}

// Tilt the beds gently in world space so they meet across faces and chunks.
vec3 bed_coords(vec3 p) {
	return vec3(p.x, p.y + 0.12 * p.x - 0.07 * p.z, p.z) * 0.1;
}

void fragment() {
	vec2 p = wpos.xz;
	vec2 uv = p * 0.19;
	vec3 world_dx = dFdx(wpos);
	vec3 world_dy = dFdy(wpos);
	vec2 dx = world_dx.xz * 0.19;
	vec2 dy = world_dy.xz * 0.19;
	float macro = 0.5;
	float patch = 0.5;
	if (detail > 0.5) {
		vec2 nz = texture(noise_tex, p * 0.031).rg;
		macro = nz.r;
		patch = nz.g;
	}
	// Push the vertex weights through noise so the borders are ragged, not straight.
	float jag = (macro - 0.5) * 0.7;
	float w_dirt = smoothstep(0.3, 0.7, UV.x + jag);
	float w_sand = smoothstep(0.3, 0.7, UV.y + jag);
	float w_rock = smoothstep(0.3, 0.7, UV2.x + jag);
	vec3 c = textureGrad(ground_tex, vec3(uv, 0.0), dx, dy).rgb;
	// A second, larger grass sample hides the repeat when seen from far away.
	if (detail > 0.5) {
		c = mix(c, textureGrad(ground_tex, vec3(uv * 0.23 + 0.5, 0.0), dx * 0.23, dy * 0.23).rgb, 0.4);
		c *= mix(0.9, 1.1, smoothstep(0.25, 0.75, patch));
	}
	c = grass_color(c, patch, COLOR.r);
	// Grazed down: the grass thins to trampled dirt in ragged patches.
	float bare = 1.0 - grass_left(p);
	if (bare > 0.02) {
		// Thinned first: duller, drier grass. Then bare earth breaks through
		// in ragged patches (two scales of noise) until little grass is left.
		float ragged = texture(noise_tex, p * 0.11).r * 0.6 + texture(noise_tex, p * 0.43).g * 0.4;
		float k = smoothstep(0.42, 0.78, bare + (ragged - 0.5) * 0.8);
		vec3 dirt = textureGrad(ground_tex, vec3(uv, 1.0), dx, dy).rgb;
		dirt = mix(dirt, vec3(dot(dirt, vec3(0.3, 0.5, 0.2))) * vec3(1.08, 1.0, 0.86), 0.35);
		vec3 thin = mix(c, mix(grass_color(c, patch, 1.0), dirt, 0.12), smoothstep(0.05, 0.55, bare));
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
		// Project along each axis. Favor the face nearest the surface normal
		// so the seams stay sharp even where a cliff rounds into a summit.
		vec3 w = wnrm * wnrm;
		w *= w;
		w /= dot(w, vec3(1.0));
		vec3 b = bed_coords(wpos);
		vec3 bx = bed_coords(world_dx);
		vec3 by = bed_coords(world_dy);
		vec3 stone = textureGrad(ground_tex, vec3(b.zy, 6.0), bx.zy, by.zy).rgb * w.x;
		stone += textureGrad(ground_tex, vec3(b.xz, 6.0), bx.xz, by.xz).rgb * w.y;
		stone += textureGrad(ground_tex, vec3(b.xy, 6.0), bx.xy, by.xy).rgb * w.z;
		c = mix(c, stone, w_rock);
	}
	float rough = 0.95;
	vec3 lit = wnrm;
	float code = floor(UV2.y + 0.5);
	float tint = COLOR.g - 0.5;
	if (code > 0.5) {
		// A bend or a fillet rides above the way code (ParkMap.bend_code).
		float bendc = floor(code / 4096.0 + 0.001);
		code -= bendc * 4096.0;
		float way = floor(code / 256.0 + 0.001);
		float other = floor(mod(code, 256.0) / 16.0 + 0.001);
		float joined = mod(code, 16.0);
		vec2 q = p / cell_size;
		vec2 f = fract(q);
		// Curves: `ea` is how far inside the curved edge of the tarmac we
		// are (cells), `arc_r` the distance from the curve's middle, `arc_t`
		// the way round it (0..1 over the quarter), `arc_out` the direction
		// away from the middle, `verge_r` how far out on the grass beside it.
		float ea = 9.0;
		float arc_r = 0.0;
		float arc_t = 0.0;
		float arc_len = 1.0;
		vec2 arc_out = vec2(0.0);
		float arc_side = 1.0;
		float verge_r = -1.0;
		bool whole = false;
		bool track_arc = false;
		bool track_fillet = false;
		float track_iu = 0.0;
		float track_iv = 0.0;
		if (bendc >= 400.5) {
			// Track bend: 401 + quadrant * 16 + iu * 4 + iv. Fillet: 601 + the same.
			// Span 4, inner radius 1, outer 3, center line at 2. The road block
			// below is left alone so a road bend's pixels stay as they were.
			track_arc = true;
			track_fillet = bendc >= 600.5;
			float b = track_fillet ? bendc - 601.0 : bendc - 401.0;
			float bq = floor(b / 16.0 + 0.001);
			track_iu = floor(mod(b, 16.0) / 4.0 + 0.001);
			track_iv = mod(b, 4.0);
			bool flip_x = mod(bq, 2.0) > 0.5;
			bool flip_z = bq > 1.5;
			vec2 l = vec2((flip_x ? 1.0 - f.x : f.x) + track_iu, (flip_z ? 1.0 - f.y : f.y) + track_iv);
			arc_r = length(l);
			arc_t = atan(l.y, l.x) * 0.6366;
			arc_out = (l / max(arc_r, 0.001)) * vec2(flip_x ? -1.0 : 1.0, flip_z ? -1.0 : 1.0);
		} else if (bendc > 0.5) {
			// Whole bend: 1 + quadrant * 36 + iu * 6 + iv. Fillet: 201 + the same.
			bool fillet = bendc >= 200.5;
			float b = fillet ? bendc - 201.0 : bendc - 1.0;
			float bq = floor(b / 36.0 + 0.001);
			float iu = floor(mod(b, 36.0) / 6.0 + 0.001);
			float iv = mod(b, 6.0);
			bool flip_x = mod(bq, 2.0) > 0.5;
			bool flip_z = bq > 1.5;
			vec2 l = vec2((flip_x ? 1.0 - f.x : f.x) + iu, (flip_z ? 1.0 - f.y : f.y) + iv);
			arc_r = length(l);
			arc_t = atan(l.y, l.x) * 0.6366;
			arc_out = (l / max(arc_r, 0.001)) * vec2(flip_x ? -1.0 : 1.0, flip_z ? -1.0 : 1.0);
			bool dry = wpos.y > water_level + 0.05;
			if (way > 5.5) {
				if (iu + iv < 0.5) {
					// The notch cell: tarmac outside the inner quarter circle.
					if (dry) {
						joined = 0.0;
						if (arc_r >= 1.0) {
							way = 2.0;
							joined = 15.0;
							other = 15.0;
							tint *= 0.25;
							ea = arc_r - 1.0;
							arc_side = -1.0;
						} else {
							verge_r = 1.0 - arc_r;
						}
					}
				} else if (!fillet) {
					// Ground outside a bend: the shoulder follows the curve.
					float bu = flip_x ? 2.0 : 1.0;
					float bv = flip_z ? 8.0 : 4.0;
					if (iu > 4.5 && has(joined, bu)) { joined -= bu; }
					if (iv > 4.5 && has(joined, bv)) { joined -= bv; }
					verge_r = max(arc_r - 5.0, 0.0);
				}
			} else if (fillet) {
				// A road cell beside a notch: no straight curb toward it.
				float bit = iu > 0.5 ? (flip_x ? 2.0 : 1.0) : (flip_z ? 8.0 : 4.0);
				if (dry) {
					if (!has(joined, bit)) { joined += bit; }
					if (arc_r - 1.0 < 0.5) { ea = arc_r - 1.0; arc_side = -1.0; }
				}
			} else {
				// A road cell of a whole bend: tarmac between the two curves.
				joined = 15.0;
				other = 15.0;
				if (arc_r > 5.0) {
					way = 6.0;
					joined = 0.0;
					verge_r = arc_r - 5.0;
				} else {
					whole = true;
					tint *= 0.25;
					if (arc_r - 1.0 < 5.0 - arc_r) { ea = arc_r - 1.0; arc_side = -1.0; }
					else { ea = 5.0 - arc_r; arc_len = 5.0; }
				}
			}
		}
		// About one pixel, in cells, to soften painted edges.
		float aa = max(length(fwidth(q)), 0.004);
		// Ways are laid 4 m to a texture tile (2 cells), lined up with the grid.
		vec2 wuv = p * 0.25;
		vec2 wdx = dx * (0.25 / 0.19);
		vec2 wdy = dy * (0.25 / 0.19);
		vec2 ed = edge_dist(f, joined);
		vec3 r = run(f, joined);
		// A straight diagonal is a ribbon along the center line (other 3 is
		// x - z, other 12 is x + z, UV.x the line constant). It wins over a
		// fillet the stair would otherwise grow. A track bend uses the same
		// quarter-ring as a road, at the track's own radii.
		// other 3 and 12 are also a road's center-line marks. Only a track
		// (way 3) or a bare ribbon cell (way 0) means the diagonal band.
		bool track_diag = (abs(way - 3.0) < 0.5 || way < 0.5) && (abs(other - 3.0) < 0.5 || abs(other - 12.0) < 0.5);
		bool track_done = false;
		if (track_diag || track_arc) {
			vec3 grav = textureGrad(ground_tex, vec3(uv * 1.3, 1.0), dx * 1.3, dy * 1.3).rgb;
			vec3 fine = textureGrad(ground_tex, vec3(uv * 1.7 + 0.3, 2.0), dx * 1.7, dy * 1.7).rgb;
			vec3 gravel_c = mix(grav * 1.3, fine * vec3(0.86, 0.8, 0.7), 0.45);
			bool on_track = false;
			float band = 0.0;
			float fringe = 0.0;
			if (track_diag) {
				float sep = abs(other - 3.0) < 0.5 ? (p.x - p.y) : (p.x + p.y);
				band = abs((sep - UV.x) / 1.41421356 / cell_size);
				on_track = band <= 1.05;
				fringe = 1.0 - smoothstep(0.0, 0.08, 1.05 - band);
			} else if (track_fillet) {
				on_track = arc_r >= 1.0;
				band = abs(arc_r - 2.0);
				fringe = 1.0 - smoothstep(0.0, 0.08, arc_r - 1.0);
			} else {
				on_track = arc_r >= 1.0 && arc_r <= 3.0;
				band = abs(arc_r - 2.0);
				fringe = max(1.0 - smoothstep(0.0, 0.08, arc_r - 1.0), 1.0 - smoothstep(0.0, 0.08, 3.0 - arc_r));
			}
			if (on_track) {
				c = gravel_c;
				float rut = 1.0 - smoothstep(0.05, 0.11 + aa, abs(band - 0.44));
				c = mix(c, grav * vec3(0.8, 0.74, 0.68), rut * 0.8);
				float crown = 1.0 - smoothstep(0.05 + jag * 0.1, 0.13 + jag * 0.1, band);
				c = mix(c, grass * 0.85, crown * 0.6);
				c = mix(c, grass * 0.9, fringe * 0.75);
				// Whole bends and ribbons keep the ground's full tint on the
				// vertex and quarter it here, only on the gravel. A fillet's
				// vertex tint is already quartered, like a straight track.
				if (track_diag || !track_fillet) { tint *= 0.25; }
			} else if (track_diag) {
				// UV.x holds the ribbon's line constant, so the dirt weight
				// read it as bare earth. Outside the band this is grass.
				c = grass;
			}
			track_done = true;
		}
		if (track_done) {
			// The curve or the ribbon already chose gravel or grass.
		} else if (way > 5.5) {
			// Gravel shoulder on the grass beside a road, with a dark seam
			// where it meets the curb. Fades out at the waterline.
			float band = edge_band(f, joined, 0.34 + jag * 0.06);
			float seam = edge_band(f, joined, 0.07);
			if (verge_r > -0.5) {
				band = max(band, 1.0 - smoothstep(0.02, 0.34 + jag * 0.06, verge_r));
				seam = max(seam, 1.0 - smoothstep(0.02, 0.07, verge_r));
			}
			band *= smoothstep(water_level, water_level + 0.45, wpos.y);
			if (band > 0.004) {
				vec3 shoulder = gravel;
				if (detail > 0.5) {
					vec3 dirt = textureGrad(ground_tex, vec3(uv * 1.35, 1.0), dx * 1.35, dy * 1.35).rgb;
					shoulder = mix(dirt, gravel, 0.35);
				}
				c = mix(c, shoulder * (0.82 + 0.36 * macro), band * 0.92);
				c *= 1.0 - 0.45 * seam;
			}
		} else if (way > 3.5 || abs(way - 2.0) < 0.5) {
			// Tarmac, with concrete curbs (block joints every 0.5 m) on open
			// edges and a darker gutter inside them. Markings are wide enough
			// to read from the strategy camera: a 2 m cell is only a few
			// dozen pixels across at a normal zoom.
			c = textureGrad(ground_tex, vec3(wuv, 5.0), wdx, wdy).rgb;
			c *= 0.86 + 0.1 * macro;
			vec2 eo = edge_dist(f, joined + (way > 3.5 ? other : 0.0));
			float along = eo.y > 0.5 ? q.y : q.x;
			bool on_arc = ea < eo.x;
			if (on_arc) {
				eo.x = max(ea, 0.0);
				along = arc_t * 1.5708 * arc_len;
			}
			float curb = 1.0 - smoothstep(0.14 - aa, 0.14 + aa, eo.x);
			float gutter = (1.0 - smoothstep(0.16, 0.28, eo.x)) * (1.0 - curb);
			vec3 stone = textureGrad(ground_tex, vec3(wuv * 2.0, 3.0), wdx * 2.0, wdy * 2.0).rgb;
			vec3 kc = limestone * (0.72 + 0.5 * stone.g);
			float kj = 0.5 - abs(fract(along * 4.0) - 0.5);
			kc *= 1.0 - 0.45 * (1.0 - smoothstep(0.03, 0.03 + aa * 6.0, kj));
			kc *= 1.0 - 0.35 * (1.0 - smoothstep(0.0, aa * 1.5, abs(eo.x - 0.14)));
			c *= 1.0 - 0.28 * gutter;
			c = mix(c, kc, curb);
			vec3 paint = road_paint * (0.9 + 0.1 * stone.r);
			if (way > 3.5) {
				// Zebra crossing: stripes along the road, side by side across it.
				// way 4: the road runs along x, 5: along z (Terrain._way_code).
				// The stripes stop short only where plain road carries on
				// (`joined`), and run on into the rest of a wider crossing.
				bool az = way > 4.5;
				float across = az ? f.x : f.y;
				float along = az ? f.y : f.x;
				float stripe = 1.0 - smoothstep(0.25 - aa * 3.0, 0.25 + aa * 3.0, abs(fract((across - 0.5) * 3.0 + 0.5) - 0.5));
				float ends = 1.0;
				if (has(joined, az ? 4.0 : 1.0)) { ends *= smoothstep(0.08, 0.1, along); }
				if (has(joined, az ? 8.0 : 2.0)) { ends *= 1.0 - smoothstep(0.9, 0.92, along); }
				c = mix(c, paint, stripe * ends * (1.0 - curb) * 0.92);
				rough = 0.62;
			} else {
				rough = 0.68;
				if (whole) {
					// Round a bend: the center line follows the curve.
					float line = 1.0 - smoothstep(0.04, 0.04 + aa * 2.0, abs(arc_r - 3.0));
					float dash = step(abs(fract(arc_t * 4.0) - 0.5), 0.28);
					c = mix(c, road_paint, line * dash);
				} else if (other > 14.5) {
					// Part of a two-lane road with no line of its own.
				} else if (other > 0.5) {
					// A cell the center line of a wide road runs along or through
					// (Terrain._lane_marks): half the dashed line on the side two
					// lanes share, or the whole line through a middle cell.
					float dl = 1.0;
					float al = 0.0;
					bool mid = abs(other - 3.0) < 0.5 || abs(other - 12.0) < 0.5;
					if (abs(other - 3.0) < 0.5) { dl = abs(f.x - 0.5); al = f.y; }
					else if (mid) { dl = abs(f.y - 0.5); al = f.x; }
					else if (has(other, 1.0)) { dl = f.x; al = f.y; }
					else if (has(other, 2.0)) { dl = 1.0 - f.x; al = f.y; }
					else if (has(other, 4.0)) { dl = f.y; al = f.x; }
					else { dl = 1.0 - f.y; al = f.x; }
					// (The middle cell of an odd-width road is straddled by both
					// lanes: no wheel tracks of its own.)
					float track = mid ? 0.0 : 1.0 - smoothstep(0.05, 0.12, abs(abs(dl - 0.5) - 0.22));
					c *= 1.0 - 0.18 * track;
					float line = 1.0 - smoothstep(0.04, 0.04 + aa * 2.0, dl);
					float dash = step(abs(al - 0.5), 0.28);
					c = mix(c, road_paint, line * dash);
				} else if (r.z > 0.5) {
					// Two darker wheel tracks, then a dashed center line
					// (a dash through the middle of each cell).
					float track = 1.0 - smoothstep(0.05, 0.12, abs(abs(r.x) - 0.22));
					c *= 1.0 - 0.18 * track;
					float line = 1.0 - smoothstep(0.04, 0.04 + aa * 2.0, abs(r.x));
					float dash = step(abs(fract(r.y + 0.5) - 0.5), 0.28);
					c = mix(c, road_paint, line * dash);
					bool ns = (has(joined, 4.0) || has(joined, 8.0)) && !(has(joined, 1.0) || has(joined, 2.0));
					bool ew = (has(joined, 1.0) || has(joined, 2.0)) && !(has(joined, 4.0) || has(joined, 8.0));
					if (ns) { lit += vec3(r.x, 0.0, 0.0) * 0.55; }
					else if (ew) { lit += vec3(0.0, 0.0, r.x) * 0.55; }
				}
				// Cream edge lines just inside the curb (0.40 m from the cell edge).
				float el = 1.0 - smoothstep(0.03, 0.03 + aa * 2.0, abs(eo.x - 0.20));
				c = mix(c, road_paint, el * (1.0 - curb));
			}
			// The curb face leans outward so the sun catches it.
			if (eo.x < 0.2) {
				float lip = 1.0 - smoothstep(0.0, 0.14, eo.x);
				if (on_arc) { lit += vec3(arc_out.x * arc_side, 0.45, arc_out.y * arc_side) * lip; }
				else if (eo.y > 0.5) { lit += vec3(f.x < 0.5 ? -1.0 : 1.0, 0.45, 0.0) * lip; }
				else { lit += vec3(0.0, 0.45, f.y < 0.5 ? -1.0 : 1.0) * lip; }
			}
		} else if (way > 2.5) {
			// Tour track: packed gravel, two darker wheel ruts and a grassy
			// crown between them; grass creeps in at the open edges.
			vec3 grav = textureGrad(ground_tex, vec3(uv * 1.3, 1.0), dx * 1.3, dy * 1.3).rgb;
			vec3 fine = textureGrad(ground_tex, vec3(uv * 1.7 + 0.3, 2.0), dx * 1.7, dy * 1.7).rgb;
			c = mix(grav * 1.3, fine * vec3(0.86, 0.8, 0.7), 0.45);
			if (other > 0.5) {
				// Half of a track two cells wide: a rut in this cell, the
				// grassy crown along the edge shared with the other half.
				float ds = other > 7.5 ? 1.0 - f.y : (other > 3.5 ? f.y : (other > 1.5 ? 1.0 - f.x : f.x));
				float rut = 1.0 - smoothstep(0.05, 0.11 + aa, abs(ds - 0.44));
				c = mix(c, grav * vec3(0.8, 0.74, 0.68), rut * 0.8);
				float crown = 1.0 - smoothstep(0.08 + jag * 0.1, 0.2 + jag * 0.1, ds);
				c = mix(c, grass * 0.85, crown * 0.6);
			} else if (r.z > 0.5) {
				float rut = 1.0 - smoothstep(0.04, 0.09 + aa, abs(abs(r.x) - 0.4));
				c = mix(c, grav * vec3(0.8, 0.74, 0.68), rut * 0.8);
				float crown = 1.0 - smoothstep(0.05 + jag * 0.1, 0.13 + jag * 0.1, abs(r.x));
				c = mix(c, grass * 0.85, crown * 0.6);
			}
			float fringe = 1.0 - smoothstep(0.0, 0.07, ed.x + jag * 0.06);
			c = mix(c, grass * 0.9, fringe * 0.75);
		} else {
			// Keep the rim continuous around bends and clear of joined edges.
			c = textureGrad(ground_tex, vec3(wuv, 4.0), wdx, wdy).rgb;
			float edge = 1.0 - smoothstep(0.08 - aa, 0.08 + aa, ed.x);
			c = mix(c, gravel, edge * 0.78);
		}
	}
	c = tex_to_lin(c) * (1.0 + tint * 2.0) * (0.9 + 0.2 * macro);
	// Wet, darker ground just above the water line; dim, blue-green ground below it.
	float wet = 1.0 - smoothstep(water_level, water_level + 0.35, wpos.y);
	c *= 1.0 - 0.3 * wet;
	float deep = clamp((water_level - wpos.y) * 0.35, 0.0, 1.0);
	c = mix(c, c * vec3(0.45, 0.75, 0.8), deep);
	lit = normalize(lit);
	ALBEDO = c * cloud_factor(p);
	// Exposed stone catches cool skylight even on steep, shaded faces.
	EMISSION = ALBEDO * (hemi(lit) + amb_sky * (0.42 * w_rock));
	// Terrain chunks sit at the origin, so object space is world space.
	NORMAL = normalize((VIEW_MATRIX * vec4(lit, 0.0)).xyz);
	ROUGHNESS = mix(rough, 0.45, wet);
	SPECULAR = 0.1 + 0.3 * wet;
}
