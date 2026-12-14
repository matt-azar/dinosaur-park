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
const KERNEL := 11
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
var _dirty := {}    # Vector2i -> true
## The tint's noise at each corner (`tint_grid`), and the chunks whose corners are in it.
var _tint := PackedFloat32Array()
var _tint_done := {}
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


## The landing place on an island of `cells` cells, in the middle of its south
## shore: where a park begins (its first entrance), the old outpost is
## measured from, and the paramedics take the owner when a park has nowhere
## else. `generate` keeps the land round it gentle (no hills, no bays), but
## not flat (`level_landing`). The one place it is defined.
static func landing(cells: int) -> Vector2i:
	return Vector2i(cells / 2, 7)


## Meters above the sea that a cell must stand for the landing to be on it.
const LANDING_DRY := 0.3


## The landing on this island's ground: `landing`, or where the shore is when
## the sea covers it there. A new park's ground is not leveled (Matt,
## 2026-12-13), so the sea often comes a few cells past it, many at an inlet.
## On a leveled island it is `landing` itself.
func landing_cell() -> Vector2i:
	return shore_landing(heights, n)


## `landing_cell` on a height field of its own (the title's island preview).
## Inland from `landing` to the first cell LANDING_DRY above the sea, up to
## the middle of the island; `landing` if the sea reaches that far.
static func shore_landing(hs: PackedFloat32Array, cells: int) -> Vector2i:
	var at := landing(cells)
	var w := cells + 1
	if hs.size() != w * w:
		return at
	while at.y < cells / 2:
		var i := at.y * w + at.x
		if (hs[i] + hs[i + 1] + hs[i + w] + hs[i + w + 1]) * 0.25 > Game.WATER_LEVEL + LANDING_DRY:
			return at
		at.y += 1
	return landing(cells)


## An island: rolling ground, with a few ranges of hills and some low basins
## that hold lakes, inside a ragged coast. The land around the landing place
## at the middle of the south shore is kept gentle so a park can start there,
## but its own shape: no flat square (`level_landing`).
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
	# No flat square at the landing (Matt, 2026-12-13: the player has the
	# terrain tools): parks built by script level it themselves, `level_landing`.
	# The chunks are meshed in the first frame (or by main._prebuild), once the
	# map can say what lies on each cell: meshing here as well doubled the work.
	_mark_all_dirty()


## A level, dry square at the landing, 1.2 m up, easing into the ground round
## it. Not part of a new island (Matt, 2026-12-13: "Stop generating islands
## with a flat square at the bottom. The player has terrain development
## tools"): only parks laid out by script at the landing call it, before the
## trees (main._levels_landing). The island is then the one `generate` made
## before that day, to the bit.
func level_landing() -> void:
	var land := landing(n)
	blend_rect(Rect2i(land.x - 8, land.y - 4, 17, 16), 1.2, 5.0)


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
	var x0 := c.x * CHUNK
	var z0 := c.y * CHUNK
	var w := mini(CHUNK, n - x0)
	var d := mini(CHUNK, n - z0)
	# The library makes the arrays (native/src/ground.zig, docs/perf/map.md):
	# what lies on each cell and the bends of roads come from its copy of the
	# map, and every value is the one the GDScript made (`MapRef.ground_chunk`,
	# the reference `--nativetest` compares it with, chunk by chunk).
	var options := (1 if cell_surface.is_valid() else 0) | (2 if cell_bend.is_valid() else 0)
	if _kernel.ground_chunk(n, cell, x0, z0, w, d, tint_grid(c), Game.WATER_LEVEL, options) == 0:
		push_error("Terrain: the ground of chunk %s could not be made" % c)
		return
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
	arrays[Mesh.ARRAY_VERTEX] = _kernel.ground_verts()
	arrays[Mesh.ARRAY_NORMAL] = _kernel.ground_normals()
	arrays[Mesh.ARRAY_COLOR] = _kernel.ground_colors()
	arrays[Mesh.ARRAY_TEX_UV] = _kernel.ground_uv()
	arrays[Mesh.ARRAY_TEX_UV2] = _kernel.ground_uv2()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The tint's noise at every corner ((n + 1) squared): lusher low down,
## drier and paler up high, in broad patches. It is the engine's noise and
## does not change with the ground, so each corner is asked once, a chunk's
## corners the first time that chunk is meshed (`c`; all of them without
## one). The noise is read in no other way: `MapRef` makes the same grid.
func tint_grid(c := Vector2i(-1, -1)) -> PackedFloat32Array:
	if _tint.size() != (n + 1) * (n + 1):
		_tint.resize((n + 1) * (n + 1))
		_tint_done.clear()
	if c.x < 0:
		for cz in ceili(float(n) / CHUNK):
			for cx in ceili(float(n) / CHUNK):
				tint_grid(Vector2i(cx, cz))
		return _tint
	if _tint_done.has(c):
		return _tint
	_tint_done[c] = true
	var noise := tint_noise()
	var w1 := n + 1
	for z in range(c.y * CHUNK, mini(n, c.y * CHUNK + CHUNK) + 1):
		for x in range(c.x * CHUNK, mini(n, c.x * CHUNK + CHUNK) + 1):
			_tint[z * w1 + x] = noise.get_noise_2d(x, z)
	return _tint


## The noise of the ground's tint (the same on every island).
static func tint_noise() -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.022
	noise.fractal_octaves = 2
	return noise


static func _hash01(x: int, z: int) -> float:
	var h := (x * 73856093) ^ (z * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return float(h & 0xffff) / 65535.0
