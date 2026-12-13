class_name Terrain
extends Node3D
## Height-field terrain. Heights live at the (n+1)^2 cell corners; the n^2
## cells are drawn as smooth-shaded triangles in square chunks so an edit only
## rebuilds the chunks it touches. Each vertex carries a tint and the weights
## of the ground textures the terrain shader blends (see _build_chunk).

signal heights_changed(cell_rect: Rect2i)

const CHUNK := 32
## The version of the native `MapKernel` these scripts were written for
## (`VERSION` in native/src/map_kernel.zig): whoever makes one names this.
const KERNEL := 8
const MIN_H := -6.0
const MAX_H := 72.0
## What cell_surface can answer: bare land, a guest path, tour track, the
## forest floor under a tree, worn ground under a building, a road, a road
## with a path across it (a zebra crossing), or a bridge (drawn by
## ParkVisuals; the ground under it is plain, but paths and roads run on to it).
enum { SURFACE_NONE, SURFACE_PATH, SURFACE_TRACK, SURFACE_TREES, SURFACE_WORN, SURFACE_ROAD, SURFACE_CROSSING, SURFACE_BRIDGE, SURFACE_HOLE }
## How the terrain shader is told what is laid on a cell (UV2.y = way * 256 +
## other * 16 + joined): the kind of way, the neighbors (bits 1 west, 2 east,
## 4 north, 8 south) it runs on into, and for a crossing the path neighbors.
## WAY_CROSSING_Z is a crossing whose stripes run along z. WAY_VERGE is bare
## ground beside a road; `joined` is then the edges that touch the road.
enum { WAY_NONE, WAY_PATH, WAY_ROAD, WAY_TRACK, WAY_CROSSING, WAY_CROSSING_Z, WAY_VERGE }

var n := 0
var cell := 2.0
var heights := PackedFloat32Array()
## Optional: what lies on a cell, func(x: int, z: int) -> int (a SURFACE_* value).
var cell_surface: Callable
## Optional: the bend a cell is part of, func(x: int, z: int) -> int (ParkMap.bend_code).
var cell_bend: Callable
## Optional lock test: func(x: int, z: int) -> bool. Locked corners can't be edited.
var vertex_locked: Callable

## The native map (`MapKernel`, docs/perf/map.md). It is told of every change
## to `heights` as it is made, so every writer ends in `_after_edit` (the
## corners it changed) or `_mark_all_dirty` (all of them): the library's map
## is never behind the script's. A terrain has a map of its own (a preview, a
## test) until `join_world` makes it the park's.
##
## Worker threads (the loading screen raises a new island on one, see
## docs/perf/render-thread.md): `Terrain.new()` and `generate` must stay safe
## off the main thread. They touch no node in the tree, make no mesh,
## material or other rendering-server call, and read nothing of the running
## park (`Game.map`, the world's map): the kernel made here is this terrain's
## own. `join_world`, `_build_chunk` and the brushes are main thread only.
var _kernel: Object = Native.make("MapKernel", KERNEL)
## Goes up whenever the heights change: others that keep a copy (GuestDraw) watch it.
var rev := 0

var _chunks := {}   # Vector2i -> MeshInstance3D
var _tint_noise: FastNoiseLite
var _dirty := {}    # Vector2i -> true
## Mountains (Matt, 2026-12-11: triple their height): the heart of a range of
## hills rises MOUNTAIN m more, give or take MOUNTAIN_CRAG, so peaks reach about
## 55 m where hills used to top out at about 18. Not within MOUNTAIN_FROM cells
## (less on a small island) of the landing place, rising to full height at twice that.
const MOUNTAIN := 35.0
const MOUNTAIN_CRAG := 12.0
const MOUNTAIN_FROM := 55.0
## Cells of island to one drop of rain in the erosion pass (Erosion).
const ERODE_CELLS := 6
## For `--terraintest` only: `generate` runs the rain in GDScript
## (`Erosion.run_gd`), the reference the library's must match to the bit.
var erode_gd := false


## An island: rolling ground, with a few ranges of hills and some low basins
## that hold lakes, inside a ragged coast. The land around the landing place
## at the middle of the south shore is kept gentle so a park can start there.
func generate(cells: int, seed_value: int) -> void:
	n = cells
	cell = Game.CELL
	heights.resize((n + 1) * (n + 1))
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.016
	noise.fractal_octaves = 4
	# Large features: hill country where it is high, lake basins where it is low.
	var relief := FastNoiseLite.new()
	relief.seed = seed_value + 31
	relief.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	relief.frequency = 0.0065
	relief.fractal_octaves = 2
	var crag := FastNoiseLite.new()
	crag.seed = seed_value + 57
	crag.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crag.frequency = 0.045
	crag.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	crag.fractal_octaves = 2
	var coast := FastNoiseLite.new()
	coast.seed = seed_value + 83
	coast.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	coast.frequency = 0.02
	coast.fractal_octaves = 2
	# Ranges (Matt, 2026-12-11: more realistic): ridged noise, its grid bent by
	# a warp so the ridges wander, gives knife-edge crests and spurs in place of
	# round cones. Low coast noise cuts headlands and wide bays.
	var ridge := FastNoiseLite.new()
	ridge.seed = seed_value + 131
	ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	ridge.frequency = 0.009
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge.fractal_octaves = 2
	ridge.fractal_gain = 0.45
	ridge.domain_warp_enabled = true
	ridge.domain_warp_amplitude = 22.0
	ridge.domain_warp_frequency = 0.01
	var bays := FastNoiseLite.new()
	bays.seed = seed_value + 157
	bays.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	bays.frequency = 0.007
	bays.fractal_octaves = 2
	var home := Vector2(n * 0.5, 22.0)
	var bay := n * 0.07
	var from := minf(MOUNTAIN_FROM, n * 0.3)   # a small island has less room
	var mid := n * 0.5
	var erode := PackedFloat32Array()
	erode.resize((n + 1) * (n + 1))
	for z in n + 1:
		for x in n + 1:
			var h := noise.get_noise_2d(x, z) * 8.0 + 2.6
			var home_d := Vector2(x, z).distance_to(home)
			var calm := smoothstep(26.0, 64.0, home_d)
			var r := relief.get_noise_2d(x, z)
			var hill := smoothstep(0.12, 0.6, r) * calm
			var far := smoothstep(from, from * 2.0, home_d)
			if hill > 0.0:
				var rock := crag.get_noise_2d(x, z)
				h += hill * (8.0 + 5.0 * rock) * (1.0 - 0.5 * far)
				# Mountains: the heart of a range climbs on to peaks three times as
				# high (Matt, 2026-12-11), away from where a park starts. The
				# height follows the ridges, so it falls away in spurs and valleys.
				var core := pow(smoothstep(0.15, 0.7, r), 1.3) * far
				if core > 0.0:
					# A broad massif (concave flanks), with ridges and their spurs
					# standing out of it more toward the top.
					var crest := ridge.get_noise_2d(x, z) * 0.5 + 0.5
					h += core * (MOUNTAIN + MOUNTAIN_CRAG) * (0.62 + 0.38 * crest * crest * (0.4 + 0.6 * core) + 0.12 * rock * core)
			h -= smoothstep(0.25, 0.6, -r) * calm * 5.0
			# Island: rounded corners, then the sea cuts headlands and bays into
			# the coast, and the land slopes down into it.
			var ax := absf(x - mid) / mid
			var az := absf(z - mid) / mid
			var round_edge := mid * (1.0 - pow(pow(ax, 3.0) + pow(az, 3.0), 1.0 / 3.0))
			var edge := minf(float(mini(mini(x, z), mini(n - x, n - z))), round_edge)
			edge -= (coast.get_noise_2d(x, z) * 0.5 + 0.5) * bay * calm
			edge += bays.get_noise_2d(x, z) * bay * 1.6 * calm
			# A headland never runs off the map: the land meets the sea before
			# the map's edge (--terraintest found it dry there on 128 and 384 cells).
			edge = minf(edge, float(mini(mini(x, z), mini(n - x, n - z))) * 2.0)
			h = lerpf(-4.0, h, smoothstep(0.0, 14.0, edge))
			heights[_vi(x, z)] = clampf(h, MIN_H, MAX_H)
			erode[_vi(x, z)] = smoothstep(from * 0.8, from * 1.4, home_d)
	# Rain wears the high ground into valleys (only away from the landing).
	if erode_gd:
		Erosion.run_gd(heights, n, erode, n * n / ERODE_CELLS, seed_value, 8.0)
	else:
		Erosion.run(heights, n, erode, n * n / ERODE_CELLS, seed_value, 8.0)
	# One soft pass over the worn ground takes the needles off the crests.
	var worn := heights.duplicate()
	var w1 := n + 1
	for z in range(1, n):
		for x in range(1, n):
			var i := z * w1 + x
			var k := erode[i]
			if k <= 0.0:
				continue
			var avg := (worn[i] * 4.0 + worn[i - 1] + worn[i + 1] + worn[i - w1] + worn[i + w1]) / 8.0
			heights[i] = lerpf(worn[i], avg, k * 0.6)
	for i in heights.size():
		heights[i] = clampf(heights[i], MIN_H, MAX_H)
	# A gentle, dry landing area at the south edge for the park entrance.
	blend_rect(Rect2i(n / 2 - 8, 3, 17, 16), 1.2, 5.0)
	# The chunks are meshed in the first frame (or by main._prebuild), once the
	# map can say what lies on each cell: meshing here as well doubled the work.
	_mark_all_dirty()


## Replaces the whole height field (used when loading a saved park).
func load_heights(cells: int, data: PackedFloat32Array) -> void:
	n = cells
	cell = Game.CELL
	heights = data
	_mark_all_dirty()


func _mark_all_dirty() -> void:
	_kernel.set_heights(heights, n, cell)
	rev += 1
	for cz in ceili(float(n) / CHUNK):
		for cx in ceili(float(n) / CHUNK):
			_dirty[Vector2i(cx, cz)] = true


func _process(_delta: float) -> void:
	if not _dirty.is_empty():
		rebuild_dirty()


func _vi(x: int, z: int) -> int:
	return z * (n + 1) + x


## Height of corner (x, z), clamped to the map.
func vh(x: int, z: int) -> float:
	return heights[_vi(clampi(x, 0, n), clampi(z, 0, n))]


func cell_height(c: Vector2i) -> float:
	return (vh(c.x, c.y) + vh(c.x + 1, c.y) + vh(c.x, c.y + 1) + vh(c.x + 1, c.y + 1)) * 0.25


func cell_slope(c: Vector2i) -> float:
	var a := vh(c.x, c.y)
	var b := vh(c.x + 1, c.y)
	var d := vh(c.x, c.y + 1)
	var e := vh(c.x + 1, c.y + 1)
	return maxf(maxf(a, b), maxf(d, e)) - minf(minf(a, b), minf(d, e))


## Makes this the park's ground: from now on its heights are the native
## world's map, which every kernel reads (native/src/world.zig). main, once.
func join_world() -> void:
	_kernel.use_world()
	if n > 0:
		_kernel.set_heights(heights, n, cell)


## Exact surface height at a world position (matches the rendered triangles).
## Asked about a thousand times a frame in a full park, so the native library
## answers (`MapKernel`, docs/native.md: about a fifth of the time).
## `height_at_gd` is its reference in `--nativetest`, the same to the bit.
func height_at(wx: float, wz: float) -> float:
	return _kernel.height_at(wx, wz)


## `height_at` in GDScript: the reference for tests, not called by the game.
func height_at_gd(wx: float, wz: float) -> float:
	var fx := clampf(wx / cell, 0.0, n - 0.001)
	var fz := clampf(wz / cell, 0.0, n - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := vh(ix, iz)
	var h10 := vh(ix + 1, iz)
	var h01 := vh(ix, iz + 1)
	var h11 := vh(ix + 1, iz + 1)
	if tx >= tz:
		return h00 + (h10 - h00) * tx + (h11 - h10) * tz
	return h00 + (h11 - h01) * tx + (h01 - h00) * tz


## Marches a ray against the height field. Returns the hit point or null.
## (The library's march, `Map.raycast` in native/src/map.zig: steps of 0.75 m
## from where the ray comes under MAX_H, then twelve halvings round the
## crossing. `MapRef.raycast` is the same in GDScript, for the test.)
func raycast(from: Vector3, dir: Vector3, max_dist := 1500.0) -> Variant:
	var hit: Vector3 = _kernel.raycast(from, dir, max_dist)
	if is_nan(hit.x):
		return null
	return hit


## A cell's surface changed. Its neighbors' corners blend with it, so a cell
## on a chunk's edge also redraws the chunk next door.
func mark_cell_dirty(x: int, z: int) -> void:
	# (Six cells: a bend in a road is read off the cells that far away.)
	for oz in [-6, 6]:
		for ox in [-6, 6]:
			_dirty[Vector2i(clampi(x + ox, 0, n - 1) / CHUNK, clampi(z + oz, 0, n - 1) / CHUNK)] = true


func _mark_vertex_rect_dirty(x0: int, z0: int, x1: int, z1: int) -> void:
	for cz in range(maxi(0, z0 - 1) / CHUNK, mini(n - 1, z1) / CHUNK + 1):
		for cx in range(maxi(0, x0 - 1) / CHUNK, mini(n - 1, x1) / CHUNK + 1):
			_dirty[Vector2i(cx, cz)] = true


## Raise, lower or flatten corners around `center` (in corner units).
## True if the ground really moved (by more than a few millimeters anywhere):
## the tool charges only then.
func apply_brush(center: Vector2, radius: float, mode: String, amount: float, target := 0.0) -> bool:
	var x0 := maxi(0, floori(center.x - radius))
	var x1 := mini(n, ceili(center.x + radius))
	var z0 := maxi(0, floori(center.y - radius))
	var z1 := mini(n, ceili(center.y + radius))
	var changed := false
	var moved := false
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(x, z).distance_to(center)
			if d > radius:
				continue
			if vertex_locked.is_valid() and vertex_locked.call(x, z):
				continue
			var w := 1.0 - d / radius
			w = w * w * (3.0 - 2.0 * w)
			var i := _vi(x, z)
			var h := heights[i]
			match mode:
				"raise":
					h += amount * w
				"lower":
					h -= amount * w
				"flatten":
					h = lerpf(h, target, clampf(amount * (0.35 + w), 0.0, 1.0))
			h = clampf(h, MIN_H, MAX_H)
			if not is_equal_approx(h, heights[i]):
				if absf(h - heights[i]) > 0.003:
					moved = true
				heights[i] = h
				changed = true
	if changed:
		_after_edit(x0, z0, x1, z1)
	return moved


## Sets every corner of a cell rectangle to height `h`.
func set_rect_height(origin: Vector2i, size: Vector2i, h: float) -> void:
	for z in range(origin.y, origin.y + size.y + 1):
		for x in range(origin.x, origin.x + size.x + 1):
			if x >= 0 and z >= 0 and x <= n and z <= n:
				heights[_vi(x, z)] = h
	_after_edit(origin.x, origin.y, origin.x + size.x, origin.y + size.y)


## Sets the given corners to `h` (a bridge levels the bank it lands on).
func set_corners(corners: Array[Vector2i], h: float) -> void:
	if corners.is_empty():
		return
	var x0 := n
	var z0 := n
	var x1 := 0
	var z1 := 0
	for v in corners:
		heights[_vi(v.x, v.y)] = h
		x0 = mini(x0, v.x)
		z0 = mini(z0, v.y)
		x1 = maxi(x1, v.x)
		z1 = maxi(z1, v.y)
	_after_edit(x0, z0, x1, z1)


## Sets corners inside `rect` to `h`, blending smoothly over `blend` corners outside it.
func blend_rect(rect: Rect2i, h: float, blend: float) -> void:
	var b := ceili(blend)
	var x0 := maxi(0, rect.position.x - b)
	var z0 := maxi(0, rect.position.y - b)
	var x1 := mini(n, rect.end.x + b)
	var z1 := mini(n, rect.end.y + b)
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var dx := maxi(maxi(rect.position.x - x, x - rect.end.x), 0)
			var dz := maxi(maxi(rect.position.y - z, z - rect.end.y), 0)
			var d := sqrt(float(dx * dx + dz * dz))
			if d > blend:
				continue
			var w := 1.0 - d / blend
			w = w * w * (3.0 - 2.0 * w)
			var i := _vi(x, z)
			heights[i] = lerpf(heights[i], h, w)
	_after_edit(x0, z0, x1, z1)


## Raises corners inside `rect` to at least `h` (never lowers), easing back to
## the ground over `blend` corners outside it. Locked corners are left alone.
## Returns the total height added, in meters summed over corners.
func raise_rect(rect: Rect2i, h: float, blend: float) -> float:
	var b := ceili(blend)
	var x0 := maxi(0, rect.position.x - b)
	var z0 := maxi(0, rect.position.y - b)
	var x1 := mini(n, rect.end.x + b)
	var z1 := mini(n, rect.end.y + b)
	var added := 0.0
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			if vertex_locked.is_valid() and vertex_locked.call(x, z):
				continue
			var dx := maxi(maxi(rect.position.x - x, x - rect.end.x), 0)
			var dz := maxi(maxi(rect.position.y - z, z - rect.end.y), 0)
			var d := sqrt(float(dx * dx + dz * dz))
			if d > blend:
				continue
			var w := 1.0 - d / blend
			w = w * w * (3.0 - 2.0 * w)
			var i := _vi(x, z)
			var nh := maxf(heights[i], lerpf(heights[i], h, w))
			added += nh - heights[i]
			heights[i] = nh
	if added > 0.0:
		_after_edit(x0, z0, x1, z1)
	return added


func _after_edit(x0: int, z0: int, x1: int, z1: int) -> void:
	_kernel.patch_heights(heights, n, cell, x0, z0, x1, z1)
	rev += 1
	_mark_vertex_rect_dirty(x0, z0, x1, z1)
	heights_changed.emit(Rect2i(x0 - 1, z0 - 1, x1 - x0 + 2, z1 - z0 + 2))


func rebuild_dirty() -> void:
	for c: Vector2i in _dirty.keys():
		_build_chunk(c)
	_dirty.clear()


func _build_chunk(c: Vector2i) -> void:
	if _tint_noise == null:
		_tint_noise = FastNoiseLite.new()
		_tint_noise.seed = 5
		_tint_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_tint_noise.frequency = 0.022
		_tint_noise.fractal_octaves = 2
	var x0 := c.x * CHUNK
	var z0 := c.y * CHUNK
	var w := mini(CHUNK, n - x0)
	var d := mini(CHUNK, n - z0)
	# What covers each cell, with a one-cell border so corners can look around.
	var kinds := PackedByteArray()
	var kw := w + 2
	kinds.resize(kw * (d + 2))
	if cell_surface.is_valid():
		for z in d + 2:
			for x in kw:
				var cx := x0 + x - 1
				var cz := z0 + z - 1
				if cx >= 0 and cz >= 0 and cx < n and cz < n:
					kinds[z * kw + x] = cell_surface.call(cx, cz)
	# Per corner: position, smooth normal, tint and how much dirt, sand and rock shows.
	var cw := w + 1
	var count := cw * (d + 1)
	var c_pos := PackedVector3Array()
	var c_nrm := PackedVector3Array()
	var c_col := PackedColorArray()
	var c_uv := PackedVector2Array()
	var c_rock := PackedFloat32Array()
	c_pos.resize(count)
	c_nrm.resize(count)
	c_col.resize(count)
	c_uv.resize(count)
	c_rock.resize(count)
	var wl: float = Game.WATER_LEVEL
	for z in d + 1:
		for x in cw:
			var gx := x0 + x
			var gz := z0 + z
			var h := vh(gx, gz)
			var dx := vh(gx + 1, gz) - vh(gx - 1, gz)
			var dz := vh(gx, gz + 1) - vh(gx, gz - 1)
			var i := z * cw + x
			c_pos[i] = Vector3(gx * cell, h, gz * cell)
			c_nrm[i] = Vector3(-dx, 2.0 * cell, -dz).normalized()
			var steep := sqrt(dx * dx + dz * dz) / (2.0 * cell)
			# Rock shows on steep ground, and more readily the higher it is:
			# grass climbs the gentler slopes of a mountain and gives out near
			# the top (it used to give out at about 20 m whatever the slope).
			c_rock[i] = smoothstep(0.7, 1.15, steep + maxf(0.0, h - 24.0) * 0.035)
			var trees := 0
			for k in 4:
				if kinds[(z + (k >> 1)) * kw + x + (k & 1)] == SURFACE_TREES:
					trees += 1
			var sand := 1.0 - smoothstep(wl + 0.15, wl + 0.75, h)
			c_uv[i] = Vector2(trees * 0.22, sand)
			# Lusher low down, drier and paler up high; every corner a little different.
			# Broad patches of greener and drier grass keep big views from looking flat.
			var dry := clampf(minf(h, 30.0) / 18.0 + _tint_noise.get_noise_2d(gx, gz) * 0.45, 0.0, 1.0)
			var rnd := (_hash01(gx, gz) - 0.5) * 0.1
			var t := Color(0.43, 0.5, 0.43).lerp(Color(0.62, 0.55, 0.46), dry)
			c_col[i] = Color(t.r + rnd, t.g + rnd, t.b + rnd)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var total := w * d * 6
	verts.resize(total)
	normals.resize(total)
	colors.resize(total)
	uv.resize(total)
	uv2.resize(total)
	var o := 0
	var order: Array[int] = [0, 1, cw + 1, 0, cw + 1, cw]
	var nb: Array[int] = [-1, 1, -kw, kw]
	var bends := cell_bend.is_valid()
	for z in d:
		for x in w:
			var ki := (z + 1) * kw + x + 1
			var kind := kinds[ki]
			var base := z * cw + x
			# Paths, roads and track: which way they run on, for edging,
			# curbs, road markings and ruts (see _way_code). Bare ground
			# beside a road gets a verge code so the shoulder can meet the curb.
			var way := 0.0
			var bend := 0
			if kind == SURFACE_PATH or kind == SURFACE_ROAD or kind == SURFACE_CROSSING or kind == SURFACE_TRACK:
				way = _way_code(kind, kinds[ki + nb[0]], kinds[ki + nb[1]], kinds[ki + nb[2]], kinds[ki + nb[3]])
				if kind == SURFACE_ROAD:
					way += 16.0 * _lane_marks(kinds, ki, kw, x0 + x, z0 + z)
					if bends:
						bend = cell_bend.call(x0 + x, z0 + z)
			elif kind == SURFACE_NONE or kind == SURFACE_TREES or kind == SURFACE_WORN:
				way = _verge_code(kinds[ki + nb[0]], kinds[ki + nb[1]], kinds[ki + nb[2]], kinds[ki + nb[3]])
				if bends and way > 0.0:
					bend = cell_bend.call(x0 + x, z0 + z)
			# A bend or a fillet the cell is part of rides above the way code
			# (the shader draws the curve; a whole bend's road cells keep the
			# ground's own tint for the grass outside the curve).
			way += 4096.0 * bend
			var curved := bend > 0 and bend <= 100 and kind == SURFACE_ROAD
			for k in 6:
				# No ground where stairs go down through it (a building stands over the gap).
				var i := base + (0 if kind == SURFACE_HOLE else order[k])
				verts[o] = c_pos[i]
				normals[o] = c_nrm[i]
				var cu := c_uv[i]
				var col := c_col[i]
				var rock := c_rock[i]
				col.a = 1.0
				match kind:
					SURFACE_ROAD, SURFACE_PATH, SURFACE_CROSSING, SURFACE_TRACK:
						if not curved:
							col = Color(0.5 + (col.r - 0.5) * 0.25, 0.5 + (col.g - 0.5) * 0.25, 0.5 + (col.b - 0.5) * 0.25)
						cu = Vector2.ZERO
						rock = 0.0
					SURFACE_WORN:
						cu.x = maxf(cu.x, 0.7)
				colors[o] = col
				uv[o] = cu
				uv2[o] = Vector2(rock, way)
				o += 1
	var mi: MeshInstance3D = _chunks.get(c)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.material_override = Looks.terrain()
		add_child(mi)
		_chunks[c] = mi
		mi.mesh = ArrayMesh.new()
	var mesh := mi.mesh as ArrayMesh
	mesh.clear_surfaces()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The UV2.y code of a path, road, crossing or track cell from what lies on
## its four neighbors (west, east, north, south).
static func _way_code(kind: int, w: int, e: int, nn: int, s: int) -> float:
	var way := WAY_PATH
	match kind:
		SURFACE_ROAD:
			way = WAY_ROAD
		SURFACE_CROSSING:
			way = WAY_CROSSING
		SURFACE_TRACK:
			way = WAY_TRACK
	var joined := 0
	var other := 0
	var bit := 1
	if way == WAY_CROSSING:
		# A zebra crossing stripes along the road, so the code carries the
		# road's axis (WAY_CROSSING: along x, WAY_CROSSING + 1: along z).
		# `joined` holds only the road cells it runs on into along that axis
		# (the stripes stop there); every other path or crossing neighbor,
		# such as the rest of a crossing over a wide path or a road two cells
		# wide, goes in `other` (no curb, the stripes run on).
		var rx := int(w == SURFACE_ROAD) + int(e == SURFACE_ROAD)
		var rz := int(nn == SURFACE_ROAD) + int(s == SURFACE_ROAD)
		var along_z := rz > rx or (rz == rx and int(w == SURFACE_PATH) + int(e == SURFACE_PATH) > int(nn == SURFACE_PATH) + int(s == SURFACE_PATH))
		var ks: Array[int] = [w, e, nn, s]
		for i in 4:
			var k := ks[i]
			if k == SURFACE_ROAD and (i >= 2) == along_z:
				joined |= bit
			elif k == SURFACE_ROAD or k == SURFACE_PATH or k == SURFACE_CROSSING or k == SURFACE_BRIDGE:
				other |= bit
			bit <<= 1
		return float((way + int(along_z)) * 256 + other * 16 + joined)
	for k: int in [w, e, nn, s]:
		if k == SURFACE_BRIDGE or k == SURFACE_CROSSING:
			joined |= bit
		elif way == WAY_PATH and k == SURFACE_PATH:
			joined |= bit
		elif (way == WAY_ROAD or way == WAY_CROSSING) and k == SURFACE_ROAD:
			joined |= bit
		elif way == WAY_TRACK and k == SURFACE_TRACK:
			joined |= bit
		elif way == WAY_CROSSING and k == SURFACE_PATH:
			other |= bit
		bit <<= 1
	if way == WAY_TRACK:
		# One half of a track two cells wide on a straight run: `other` names
		# the side its other half lies on, so the ruts and the grassy crown
		# can be drawn for the pair (the crown along the edge they share).
		match joined:
			7:
				other = 4
			11:
				other = 8
			13:
				other = 1
			14:
				other = 2
	return float(way * 256 + other * 16 + joined)


## Markings for a cell of a road two or more cells wide (the `other` bits of
## a road's way code; 0 on a single-width road, which keeps its own center
## dashes). The center line goes down the middle of the road:
##   one bit (1 west, 2 east, 4 north, 8 south): a road two cells wide; the
##     line runs along that side of the cell, which it shares with the other lane;
##   3 or 12: the middle cell of a road three cells wide; the line runs
##     through the middle of the cell, along z (3) or along x (12);
##   15: part of a wide road with no line of its own (the outer lanes of a
##     three-cell road, the outside of a bend, the end of the road).
func _lane_marks(kinds: PackedByteArray, ki: int, kw: int, cx: int, cz: int) -> int:
	var w := _roadish(kinds[ki - 1])
	var e := _roadish(kinds[ki + 1])
	var nn := _roadish(kinds[ki - kw])
	var s := _roadish(kinds[ki + kw])
	var nw := _roadish(kinds[ki - kw - 1])
	var ne := _roadish(kinds[ki - kw + 1])
	var sw := _roadish(kinds[ki + kw - 1])
	var se := _roadish(kinds[ki + kw + 1])
	var count := int(w) + int(e) + int(nn) + int(s)
	if count == 4:
		var across_z := not _road_at(cx, cz - 2) and not _road_at(cx, cz + 2)
		var across_x := not _road_at(cx - 2, cz) and not _road_at(cx + 2, cz)
		if across_z and across_x:
			return 15
		if across_z and nw and ne and sw and se:
			return 12
		if across_x and nw and ne and sw and se:
			return 3
		return 15 if across_z or across_x else 0
	if count == 3:
		if not nn and sw and se:
			return 15 if _road_at(cx, cz + 2) else 8
		if not s and nw and ne:
			return 15 if _road_at(cx, cz - 2) else 4
		if not w and ne and se:
			return 15 if _road_at(cx + 2, cz) else 2
		if not e and nw and sw:
			return 15 if _road_at(cx - 2, cz) else 1
	elif count == 2:
		if (w and nn and nw) or (w and s and sw) or (e and nn and ne) or (e and s and se):
			return 15
	return 0


## Road (or a crossing) on a cell that may lie outside the chunk being meshed.
func _road_at(cx: int, cz: int) -> bool:
	if cx < 0 or cz < 0 or cx >= n or cz >= n or not cell_surface.is_valid():
		return false
	return _roadish(cell_surface.call(cx, cz))


static func _roadish(k: int) -> bool:
	return k == SURFACE_ROAD or k == SURFACE_CROSSING


## UV2.y for a grass, forest or worn cell. Zero unless a side touches a road
## or a crossing; the bits then name those sides (west, east, north, south).
static func _verge_code(w: int, e: int, nn: int, s: int) -> float:
	var joined := 0
	var bit := 1
	for k: int in [w, e, nn, s]:
		if k == SURFACE_ROAD or k == SURFACE_CROSSING:
			joined |= bit
		bit <<= 1
	if joined == 0:
		return 0.0
	return float(WAY_VERGE * 256 + joined)


static func _hash01(x: int, z: int) -> float:
	var h := (x * 73856093) ^ (z * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return float(h & 0xffff) / 65535.0
