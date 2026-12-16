class_name ParkVisuals
extends Node3D
## Draws the map's fences and trees in square
## chunks of ParkMap.VIS_CHUNK cells, so distant ones are culled and a change
## only rebuilds the chunks the map marked dirty. Rebuilt at most once a frame.

const CHUNK := ParkMap.VIS_CHUNK

var map: ParkMap
var terrain: Terrain

var _fence_chunks := {}  # Vector2i -> MeshInstance3D: the chunk's plain parts (feet, piers, wires, gates, bridges)
var _tree_meshes: Array[ArrayMesh] = []
var _tree_chunks := {}   # Vector3i(cx, cz, kind) -> MultiMeshInstance3D
var _tree_frames: Array[Transform3D] = []
var _far_mesh: QuadMesh
var _rock_chunks := {}   # Vector2i -> MeshInstance3D: the chunk's rocks merged into one mesh
var _far_chunks := {}    # Vector2i -> MultiMeshInstance3D: one quad per tree, sharing the view atlas
var _tree_distance := 400.0
var _lod_distance := 180.0
var _tree_rows := {}     # Vector2i -> [Array (by kind) of Transform3D, Array (by kind) of Vector2(turn, size), AABB]: what the chunk's MultiMeshes hold
var _tree_merged := {}   # Vector2i -> [MeshInstance3D at the simple level, MeshInstance3D whole]: the chunk's ordinary trees merged (mesh null: not made)
var _merge_ok := {}      # Vector2i -> [bool, bool]: the merged meshes hold the chunk's trees as they stand
var _tree_state := {}    # Vector2i -> how the chunk is drawn now: FROM_MULTIMESH, FROM_SIMPLE or FROM_WHOLE (missing: to be set)
var _merge_next: Array[Vector3i] = []   # (chunk, whole) merged meshes wanted, the most needed first
var _merge_ms := Vector2.ZERO           # the last merged mesh's time to make and the longest so far (ms)
var _merge_task := -1                   # the worker making one (WorkerThreadPool task), -1: none
var _merge_job: MergeJob = null
var _tree_levels_at: Array[float] = []  # the merged whole meshes' levels of detail (errors in meters)
var _tree_layers: Array[int] = []       # by kind: its texture's layer in `_tree_stack`
var _tree_kernel: Object
var _tree_model_f := PackedFloat32Array()   # TreeKernel's models (see _make_tree_parts)
var _tree_model_i := PackedInt32Array()
var _tree_masks := PackedInt32Array()
var _tree_format := 0                   # the merged surfaces' format, as the engine names it
var _tree_wide_from := 65536            # vertices from which the engine's index is 32-bit
var _merge_r := 40.0
var _trees_eye := Vector3.INF
var _trees_dirty := true
var _tree_stack: LayerStack
var _tree_mat: ShaderMaterial
## Merged trees are drawn only with a renderer, and not with --nomergetrees
## (to compare before and after on a real machine).
var _merging := DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--nomergetrees")
## Buildings that are not near the camera, drawn together (scripts/world/building_draw.gd).
var buildings: BuildingDraw
## Staff on foot, drawn together (scripts/world/person_batch.gd).
var people: PersonBatch


## The distant atlas follows this order (tools/landscape/forest.py).
## Keep the third silhouette in the middle of each pair so the outer
## thirds of the cell hash keep their old trees.
const TREE_KEYS: Array[String] = [
	"conifer_a", "conifer_c", "conifer_b",
	"cycad_a", "cycad_b",
	"broadleaf_a", "broadleaf_c", "broadleaf_b",
	"giant_a", "giant_c", "giant_b",
]
## Only ordinary trees merge. TreeKernel packs the layer in three bits.
const MERGED_KINDS := 8
## First model of each family, then the end of the last family.
const TREE_START: Array[int] = [0, 3, 5, MERGED_KINDS, 11]


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	for key: String in TREE_KEYS:
		var model := ParkArt.mesh(key)
		_tree_meshes.append(model)
		var box := model.get_aabb()
		var span := box.size.length() * 1.035
		_tree_frames.append(Transform3D(Basis.from_scale(Vector3.ONE * span), box.get_center()))
	buildings = BuildingDraw.new()
	buildings.name = "BuildingDraw"
	add_child(buildings)
	people = PersonBatch.new()
	people.name = "PersonBatch"
	add_child(people)
	_make_fence_pieces()
	if _merging:
		# The merged trees' texture layers are read back and scaled now,
		# while the park loads, not in its first frames (36 ms on the showcase).
		_make_tree_parts()
	_far_mesh = QuadMesh.new()
	var far_material := Looks.tree_far()
	far_material.set_shader_parameter("tree_count", float(TREE_KEYS.size()))
	_far_mesh.material = far_material
	# Fences and trees stand on the ground: both follow a terrain edit.
	terrain.heights_changed.connect(func(r: Rect2i) -> void:
		for cz in range(maxi(0, r.position.y - 1) / CHUNK, r.end.y / CHUNK + 1):
			for cx in range(maxi(0, r.position.x - 1) / CHUNK, r.end.x / CHUNK + 1):
				map.tree_dirty[Vector2i(cx, cz)] = true
				map.fence_dirty[Vector2i(cx, cz)] = true)


## Trees and fences further than this from the camera are not drawn.
func set_tree_distance(d: float) -> void:
	_tree_distance = d
	# Full trees near the camera, simple ones from there to the render distance.
	_lod_distance = clampf(d * 0.45, 130.0, 400.0)
	for mmi: MultiMeshInstance3D in _tree_chunks.values():
		mmi.visibility_range_end = _lod_distance
	for pair: Array in _tree_merged.values():
		for mi: MeshInstance3D in pair:
			mi.visibility_range_end = _lod_distance
	_trees_dirty = true
	for mmi: MultiMeshInstance3D in _far_chunks.values():
		mmi.visibility_range_begin = _lod_distance
		mmi.visibility_range_end = d
	for c: Vector2i in _fence_chunks:
		_fence_ranges(c)
	for mi: MeshInstance3D in _rock_chunks.values():
		mi.visibility_range_end = d
	buildings.apply_settings()
	_fence_full_r = FENCE_FULL_R[clampi(Settings.models, 0, 3)]
	_levels_dirty = true
	if is_inside_tree():
		get_viewport().mesh_lod_threshold = Settings.lod_pixels()


func _process(_delta: float) -> void:
	if map.fence_dirty_all or not map.fence_dirty.is_empty():
		_rebuild_fences()
	if map.tree_dirty_all or not map.tree_dirty.is_empty():
		_rebuild_trees()
	_tree_levels()
	_fence_levels()
	_shade_t -= 1
	if _shade_t <= 0:
		_shade_t = 10
		_fence_shadows()


## How far from the camera a chunk of fence still casts shadows, by the
## Shadows setting (off, low, medium, high). A chunk of fence is tens of
## thousands of triangles and the fences were over half of the shadow pass
## (measured on a Day 51 park: 1.1 of 1.9 million triangles), so on the lower
## settings only those near the camera cast. 50 m is as far as shadows reach
## in walk mode, so nothing is lost there.
const FENCE_SHADOW_REACH: Array[float] = [0.0, 50.0, 130.0, 1.0e9]
var _shade_t := 0


func _fence_shadows() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var reach := FENCE_SHADOW_REACH[clampi(Settings.shadows, 0, 3)]
	var side := CHUNK * Game.CELL
	var dy := maxf(0.0, eye.y - 12.0)   # fences stand between sea level and the hilltops
	for c: Vector2i in _fence_chunks:
		var mi: MeshInstance3D = _fence_chunks[c]
		# Distance from the camera to the chunk's square on the ground.
		var dx := maxf(0.0, maxf(c.x * side - eye.x, eye.x - (c.x + 1) * side))
		var dz := maxf(0.0, maxf(c.y * side - eye.z, eye.z - (c.y + 1) * side))
		var want := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if dx * dx + dz * dz + dy * dy < reach * reach else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.cast_shadow != want:
			mi.cast_shadow = want
			(_fence_far[c] as MeshInstance3D).cast_shadow = want


func _all_chunks() -> Array:
	var out: Array = []
	for cz in map.n / CHUNK + 1:
		for cx in map.n / CHUNK + 1:
			out.append(Vector2i(cx, cz))
	return out


## Where a fence stands at a corner: on the ground, or on the water surface
## where the ground is under water (a concrete pier carries it up from the
## bed, `_pier`).
func _corner(v: Vector2i) -> Vector3:
	return Vector3(v.x * Game.CELL, maxf(terrain.vh(v.x, v.y), Game.WATER_LEVEL), v.y * Game.CELL)


const _WIRE := Color(0.45, 0.47, 0.5)
const _HURT := Color(0.85, 0.3, 0.15)
const _GATE := Palette.HAZARD
const _CONCRETE := Color(0.68, 0.67, 0.63)
const _STEEL := Color(0.47, 0.49, 0.52)
const _DARK := Color(0.16, 0.16, 0.17)
const _WEED := Color(0.27, 0.31, 0.22)


## A concrete pier from the bed up to just above the water under a fence
## post standing in water, green-stained where the water laps it.
func _pier(mb: MeshBuilder, v: Vector2i, p: Vector3, width: float) -> void:
	var bed := terrain.vh(v.x, v.y)
	if bed >= p.y - 0.05:
		return
	var top := p.y + 0.15
	var w := width + 0.14
	mb.mat = Tex.S_CONCRETE
	mb.add_box(Transform3D(Basis(), Vector3(p.x, (bed + top) * 0.5 - 0.1, p.z)), Vector3(w, top - bed + 0.2, w), _CONCRETE.darkened(0.12), MeshBuilder.NO_BOTTOM)
	mb.mat = Tex.S_PLAIN
	mb.add_box(Transform3D(Basis(), Vector3(p.x, p.y - 0.12, p.z)), Vector3(w + 0.03, 0.34, w + 0.03), _WEED, MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)


## A post standing at fence corner `v`, on a
## concrete foot on land or a pier in water, with a cap.
func _post(mb: MeshBuilder, v: Vector2i, p: Vector3, width: float, timber: bool) -> void:
	_pier(mb, v, p, width)
	if p.y <= Game.WATER_LEVEL + 0.01 and terrain.vh(v.x, v.y) < p.y - 0.05:
		p.y += 0.15
	else:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), p + Vector3(0, 0.04, 0)), Vector3(width + 0.16, 0.28, width + 0.16), _CONCRETE, MeshBuilder.NO_BOTTOM)
	_piece(mb, BASIC_POST if timber else HIGH_POST, Transform3D(Basis(), p))


func _rebuild_fences() -> void:
	var todo: Array = _all_chunks() if map.fence_dirty_all else map.fence_dirty.keys()
	map.fence_dirty_all = false
	map.fence_dirty.clear()
	# Stumps where a fence was destroyed and is waiting for repair, by chunk.
	var stumps := {}
	for e: Vector3i in map.broken:
		var key := Vector2i(e.x / CHUNK, e.y / CHUNK)
		if not stumps.has(key):
			stumps[key] = []
		stumps[key].append(e)
	for c: Vector2i in todo:
		_build_fence_chunk(c, stumps.get(c, []))


func _build_fence_chunk(c: Vector2i, stumps: Array) -> void:
	var edges: Array[Vector3i] = []
	var n := map.n
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, n + 1)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, n + 1)):
			if x < n and map.fence_h[z * n + x] > 0.0:
				edges.append(Vector3i(x, z, 0))
			if z < n and map.fence_v[z * (n + 1) + x] > 0.0:
				edges.append(Vector3i(x, z, 1))
	var bridges: Array[Vector2i] = []
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, n)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, n)):
			if map.bridge[z * n + x] != 0:
				bridges.append(Vector2i(x, z))
	var mi: MeshInstance3D = _fence_chunks.get(c)
	if edges.is_empty() and stumps.is_empty() and bridges.is_empty():
		if mi != null:
			mi.queue_free()
			_fence_chunks.erase(c)
			_fence_far[c].queue_free()
			_fence_far.erase(c)
			_fence_art.erase(c)
			if _fence_near.erase(c):
				_fill_fence_pieces()
		return
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		add_child(mi)
		_fence_chunks[c] = mi
		var far_mi := MeshInstance3D.new()
		far_mi.mesh = ArrayMesh.new()
		far_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(far_mi)
		_fence_far[c] = far_mi
	_fence_ranges(c)
	# One pass: the plain parts into the chunk's own mesh, the posts
	# and panels at their distant level into the far mesh, and each of them
	# noted for drawing piece by piece while the camera is near.
	var mb := MeshBuilder.new()
	mb.far = true
	_fill_fence_chunk(mb, edges, bridges, stumps)
	mb.commit(mi.mesh as ArrayMesh, MeshBuilder.PLAIN)
	mb.commit((_fence_far[c] as MeshInstance3D).mesh as ArrayMesh, MeshBuilder.ART)
	_fence_art[c] = _fence_runs(c, mb.art_log)
	if _fence_near.has(c):
		_fill_fence_pieces()
	_levels_dirty = true


## A chunk's posts and panels (`_fence_far`: at their distant level,
## merged into one mesh) are drawn that way from
## anywhere but close by. Close by they are the pieces of four MultiMeshes a
## level (`_fence_pieces`), told apart in blocks of `BLOCK` cells: a block
## within `_fence_full_r` of the camera is drawn at full detail, the rest of a
## chunk that has such a block at the distant level, and the chunk's merged
## mesh is hidden meanwhile. So the bolts and collar lips are drawn
## only where they show (2026-12-12; before, the whole 64 m chunk was merged at
## full detail and drawn so within about 55 m, and again for its shadow).
## Measured on the showcase, Medium: see docs/perf/rendering.md.
const BLOCK := 8
## Full detail nearer than this, by the Model detail setting.
const FENCE_FULL_R: Array[float] = [12.0, 24.0, 34.0, 50.0]
enum { BASIC_POST, BASIC_PANEL, HIGH_POST, HIGH_PANEL }
const LEVEL_SLACK := 3.0
var _distant_parts: Array[Array] = []
var _fence_far := {}     # Vector2i -> MeshInstance3D: the chunk's posts and panels at their distant level
var _fence_art := {}     # Vector2i -> {block * 4 + part: PackedFloat32Array}: the same as MultiMesh rows
var _fence_near := {}    # Vector2i -> PackedByteArray: a near chunk's blocks, 1 where at full detail
var _fence_pieces: Array[MultiMeshInstance3D] = []   # [level * 4 + part]: level 0 distant, 1 full
var _fence_full_r := 24.0
var _levels_eye := Vector3.INF
var _levels_dirty := true


func _fence_ranges(c: Vector2i) -> void:
	(_fence_chunks[c] as MeshInstance3D).visibility_range_end = _tree_distance
	(_fence_far[c] as MeshInstance3D).visibility_range_end = _tree_distance


func _make_fence_pieces() -> void:
	var big := map.n * Game.CELL
	for level in 2:
		for part in 4:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = _piece_mesh(part, level == 1)
			if level == 0:
				var arrays := mm.mesh.surface_get_arrays(0)
				arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(range(mm.mesh.surface_get_array_len(0)))
				_distant_parts.append(arrays)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.custom_aabb = AABB(Vector3(-40, -30, -40), Vector3(big + 80, 160, big + 80))
			mmi.visible = false
			add_child(mmi)
			_fence_pieces.append(mmi)


## Map the four long faces of each rail
## so the grain follows even the diagonal gate braces on Low.
static func fence_bar(mb: MeshBuilder, a: Vector3, b: Vector3, depth: float, width: float, color: Color) -> void:
	var along := b - a
	var across := Vector3.BACK.cross(along).normalized() * width
	var start := mb.verts.size()
	mb.mat = Tex.S_PLAIN
	mb.add_box(Transform3D(Basis(along, across, Vector3.BACK * depth), (a + b) * 0.5), Vector3.ONE, color)
	for i in range(start, mb.verts.size()):
		if absf(mb.normals[i].dot(along.normalized())) > 0.5:
			continue
		var p := mb.verts[i] - a
		var u := p.dot(along) / along.length_squared()
		var v := p.dot(across) / across.length_squared() if absf(mb.normals[i].z) > 0.5 else p.z / depth
		mb.uvs[i] = Vector2(Tex.S_JOINERY + (u - 0.5) * 0.96, 0.5 + v * 0.96)


## Bolt heads on both sides of a plate, built once into the shared mesh.
static func fence_bolts(mb: MeshBuilder, x: float, y: float, depth: float, post := false) -> void:
	mb.mat = Tex.S_PLAIN
	for i in (4 if post else 2):
		var turn := Basis(Vector3.UP, i * PI * 0.5 if post else i * PI)
		var xf := Transform3D(turn * Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, y, 0) + turn.z * (depth * 0.5 - 0.001))
		mb.add_cylinder(xf, 0.048, 0.045, 0.006, 6, Palette.CHARCOAL)
		mb.add_cylinder(xf, 0.035, 0.027, 0.018, 6, Palette.LIMESTONE)


## Match the two kits' silhouettes at both levels. Only the near copies
## need bolt heads and the raised lips on the collars.
func _piece_mesh(part: int, full: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var high := part == HIGH_POST or part == HIGH_PANEL
	var timber := Palette.STAINED_TIMBER.lerp(Palette.SAND, 0.25)
	var rail := Palette.SLATE.lerp(Palette.SKY_MID, 0.35) if high else timber
	const COUNT := 5
	var height := 4.4 if high else 2.05
	var thick := 0.16 if high else 0.19
	var post := part == HIGH_POST or part == BASIC_POST
	var width := 0.4 if high else 0.26
	var collar := width + 0.02
	if post:
		var top := 5.9 if high else 3.2
		fence_bar(mb, Vector3.ZERO, Vector3.UP * (top - 0.05), width, width, Palette.ENAMEL if high else timber.darkened(0.18))
		mb.add_box(Transform3D(Basis(), Vector3.UP * (top - 0.055)), Vector3(collar, 0.11, collar), Palette.SLATE)
		mb.add_box(Transform3D(Basis(), Vector3.UP * 0.32), Vector3(collar, 0.34, collar), Palette.SLATE)
	elif high:
		for sign_x: float in [-1.0, 1.0]:
			var p := Vector3(0.86 * sign_x, 0.08, 0.055 * sign_x)
			fence_bar(mb, p, Vector3(-p.x, height - 0.08, p.z), 0.085, 0.12, rail)
	for i in COUNT:
		var y := lerpf(thick * 0.5, height - thick * 0.5, float(i) / (COUNT - 1))
		if post:
			y += 0.58 if high else 0.6
			var xf := Transform3D(Basis(), Vector3.UP * y)
			mb.add_box(xf, Vector3(collar, thick + 0.04, collar), _STEEL)
			if full:
				mb.add_box(xf, Vector3(collar + 0.01, thick - 0.02, collar + 0.01), Palette.SLATE)
				fence_bolts(mb, 0.0, y, collar + 0.01, true)
		else:
			var end := Game.CELL * 0.5 - width * 0.25
			fence_bar(mb, Vector3(-end, y, 0), Vector3(end, y, 0), 0.2 if high else 0.14, thick, rail.lightened(0.03 * (i % 3)))
	var mesh := mb.commit()
	mesh.surface_set_material(0, Looks.architecture())
	return mesh


## Feed the exact same distant geometry to the chunk and its MultiMesh.
func _piece(mb: MeshBuilder, part: int, xf: Transform3D, tint := Color.WHITE) -> void:
	mb.art_log.append([part, xf, tint])
	var arrays := _distant_parts[part]
	mb.add_textured(Looks.architecture(), arrays, xf, arrays[Mesh.ARRAY_INDEX], 0.0, tint)


## The pieces of chunk `c` as rows of a MultiMesh buffer (a 3 x 4 transform and
## a color each), by block and part.
func _fence_runs(c: Vector2i, pieces: Array) -> Dictionary:
	var runs := {}
	var per := CHUNK / BLOCK
	for piece: Array in pieces:
		var part: int = piece[0]
		var xf: Transform3D = piece[1]
		var tint: Color = piece[2]
		var bx := clampi(floori(xf.origin.x / Game.CELL) - c.x * CHUNK, 0, CHUNK - 1) / BLOCK
		var bz := clampi(floori(xf.origin.z / Game.CELL) - c.y * CHUNK, 0, CHUNK - 1) / BLOCK
		var key := (bz * per + bx) * 4 + part
		var x := xf.basis.x
		var y := xf.basis.y
		var z := xf.basis.z
		var rows: PackedFloat32Array = runs.get(key, PackedFloat32Array())
		rows.append_array([
			x.x, y.x, z.x, xf.origin.x, x.y, y.y, z.y, xf.origin.y, x.z, y.z, z.z, xf.origin.z,
			tint.r, tint.g, tint.b, 1.0])
		runs[key] = rows
	return runs


## Which chunks have their pieces drawn one by one and which blocks of those
## at full detail: looked at again once the camera has moved a meter.
func _fence_levels() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	if not _levels_dirty and eye.distance_squared_to(_levels_eye) < 1.0:
		return
	_levels_eye = eye
	_levels_dirty = false
	var side := CHUNK * Game.CELL
	var bside := BLOCK * Game.CELL
	var per := CHUNK / BLOCK
	# Fences stand on the ground: a camera high over them is that much further off.
	var span := map.n * Game.CELL
	var dy := maxf(0.0, eye.y - terrain.height_at(clampf(eye.x, 0.0, span), clampf(eye.z, 0.0, span)) - 6.0)
	var changed := false
	for c: Vector2i in _fence_art:
		var was: bool = _fence_near.has(c)
		var reach := _fence_full_r + LEVEL_SLACK * (2.0 if was else 1.0)
		var cx := maxf(0.0, maxf(c.x * side - eye.x, eye.x - (c.x + 1) * side))
		var cz := maxf(0.0, maxf(c.y * side - eye.z, eye.z - (c.y + 1) * side))
		var near := cx * cx + cz * cz + dy * dy < reach * reach and not (_fence_art[c] as Dictionary).is_empty()
		if near:
			var old: PackedByteArray = _fence_near[c] if was else PackedByteArray()
			var fresh := PackedByteArray()
			fresh.resize(per * per)
			for bz in per:
				for bx in per:
					var k := bz * per + bx
					var r := _fence_full_r + (LEVEL_SLACK if was and old[k] == 1 else 0.0)
					var x0 := c.x * side + bx * bside
					var z0 := c.y * side + bz * bside
					var ex := maxf(0.0, maxf(x0 - eye.x, eye.x - x0 - bside))
					var ez := maxf(0.0, maxf(z0 - eye.z, eye.z - z0 - bside))
					fresh[k] = 1 if ex * ex + ez * ez + dy * dy < r * r else 0
			if not was or fresh != old:
				changed = true
			_fence_near[c] = fresh
		elif was:
			_fence_near.erase(c)
			changed = true
		if near != was:
			(_fence_far[c] as MeshInstance3D).visible = not near
	if changed:
		_fill_fence_pieces()


func _fill_fence_pieces() -> void:
	var bufs: Array[PackedFloat32Array] = []
	for i in _fence_pieces.size():
		bufs.append(PackedFloat32Array())
	for c: Vector2i in _fence_near:
		var levels: PackedByteArray = _fence_near[c]
		var runs: Dictionary = _fence_art.get(c, {})
		for key: int in runs:
			var at := levels[key >> 2] * 4 + (key & 3)
			var rows := bufs[at]
			rows.append_array(runs[key])
			bufs[at] = rows
	for i in _fence_pieces.size():
		var mmi := _fence_pieces[i]
		var count := bufs[i].size() / 16
		mmi.visible = count > 0
		if count > 0:
			var mm := mmi.multimesh
			if mm.instance_count != count:
				mm.instance_count = count
			mm.buffer = bufs[i]


## [chunks drawn piece by piece, chunks with fence, pieces whole, pieces distant], for `--rendercount`.
func fence_counts() -> Array[int]:
	var out: Array[int] = [_fence_near.size(), _fence_art.size(), 0, 0]
	for i in _fence_pieces.size():
		if _fence_pieces[i].visible:
			out[2 if i >= 4 else 3] += _fence_pieces[i].multimesh.instance_count
	return out


func _fill_fence_chunk(mb: MeshBuilder, edges: Array[Vector3i], bridges: Array[Vector2i], stumps: Array) -> void:
	var posts := {}
	for e in edges:
		var v := map.edge_vertices(e)
		var a := _corner(v[0])
		var b := _corner(v[1])
		var hp := map.edge_hp(e) / map.edge_max_hp(e)
		var gate := map.is_gate(e)
		if gate:
			# Inside a run of gates there is no post: the leaves part there (Gates).
			for i in 2:
				if map.is_standing_gate(map.edge_along(e, -1 if i == 0 else 1)):
					posts[v[i]] = true
		if map.edge_kind(e) == ParkMap.FENCE_HIGH:
			_high_fence(mb, e, a, b, hp, gate, posts)
		else:
			_basic_fence(mb, e, a, b, hp, gate, posts)
	for b in bridges:
		_bridge_cell(mb, b)
	mb.mat = Tex.S_METAL
	for e: Vector3i in stumps:
		var high := int(map.broken.get(e, 0)) == ParkMap.FENCE_HIGH
		var v := map.edge_vertices(e)
		for i in 2:
			mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.5), _corner(v[i]) + Vector3(0, 0.4, 0)), Vector3(0.44, 1.8, 0.44) if high else Vector3(0.28, 1.2, 0.28), _HURT.darkened(0.3))


## An ordinary section: stained timber posts on concrete feet (piers in
## water), five slats between them. A rail
## reddens as the section is damaged.
func _basic_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	for i in 2:
		if not posts.has(v[i]):
			posts[v[i]] = true
			_post(mb, v[i], a if i == 0 else b, 0.26, true)
	if gate:
		# His own gate in a reserve swings between plain posts (Gates draws the leaf).
		if not (Game.reserve and map.hand_gates.has(e)):
			_gate(mb, e, a, b, 3.2, 0.26, false)
		return
	var hurt := 1.0 - hp if hp < 0.99 else 0.0
	_panel(mb, BASIC_PANEL, a, b, 0.6, hurt)


## A high-security section: a concrete plinth, tall steel posts, five heavy
## rails, an ochre hazard band and two wires over the top.
func _high_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	var hurt := 1.0 - hp if hp < 0.99 else 0.0
	if not gate:
		mb.mat = Tex.S_CONCRETE
		mb.add_beam(a + Vector3(0, 0.05, 0), b + Vector3(0, 0.05, 0), 0.5, 0.9, _CONCRETE)
	for i in 2:
		if not posts.has(v[i]):
			posts[v[i]] = true
			_post(mb, v[i], a if i == 0 else b, 0.4, false)
	if gate:
		_gate(mb, e, a, b, 5.9, 0.4, true)
		return
	_panel(mb, HIGH_PANEL, a, b, 0.58, hurt)
	hazard_band(mb, a, b, 5.3, 0.16, 0.19)
	mb.mat = Tex.S_PLAIN
	for h: float in [5.62, 5.86]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.035, 0.035, _WIRE.lerp(_HURT, hurt))


## The local X axis spans the entire edge, including its rise on sloping ground.
func _panel(mb: MeshBuilder, part: int, a: Vector3, b: Vector3, bottom: float, damage: float) -> void:
	var span := b - a
	var basis := Basis(span / Game.CELL, Vector3.UP, span.cross(Vector3.UP).normalized())
	var xf := Transform3D(basis, (a + b) * 0.5 + Vector3.UP * bottom)
	_piece(mb, part, xf, Color.WHITE.lerp(_HURT, damage))


## An ochre bar from a to b at height `h` with ink chevrons painted on both faces.
static func hazard_band(mb: MeshBuilder, a: Vector3, b: Vector3, h: float, w: float, tall: float) -> void:
	var up := Vector3(0, h, 0)
	mb.mat = Tex.S_PLAIN
	mb.add_bar(a + up, b + up, w, tall, _GATE)
	var dir := (b - a).normalized()
	var nrm := dir.cross(Vector3.UP).normalized()
	var mid := (a + b) * 0.5 + up
	var length := a.distance_to(b)
	for s: float in [1.0, -1.0]:
		var basis := Basis(dir * s, (nrm * s).cross(dir * s), nrm * s)
		mb.add_decal(Transform3D(basis, mid + nrm * s * (w * 0.5 + 0.006)), length, tall, _GATE, Tex.SIGN_HAZARD)


## The frame of a gate (one built, or where a road or track crosses a
## fence): tall posts at the ends of its run (none between its sections, where
## the leaves part), a lintel with a hazard band across, and a steel guide
## rail on the ground for the leaves. The leaves themselves slide (`Gates`).
func _gate(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, height: float, post_w: float, high: bool) -> void:
	var top := height + (0.9 if high else 1.0)
	mb.mat = Tex.S_METAL
	var ends := [not map.is_standing_gate(map.edge_along(e, -1)), not map.is_standing_gate(map.edge_along(e, 1))]
	for i in 2:
		if ends[i]:
			var p: Vector3 = a if i == 0 else b
			var width := post_w + 0.08
			mb.add_box(Transform3D(Basis(), p + Vector3.UP * (top * 0.5)), Vector3(width, top, width), Palette.SEA_TRIM, MeshBuilder.NO_BOTTOM)
			for y: float in [0.32, top - 0.3]:
				mb.add_box(Transform3D(Basis(), p + Vector3.UP * y), Vector3(width + 0.04, 0.38, width + 0.04), _STEEL)
			mb.add_box(Transform3D(Basis(), p + Vector3.UP * 1.55), Vector3(width + 0.02, 0.12, width + 0.02), _GATE)
	hazard_band(mb, a, b, top - 0.3, post_w * 0.7, 0.29)
	# The rail the leaves run on, along the front of the fence and on under
	# the sections they slide behind.
	var dir := (b - a).normalized()
	var out := dir.cross(Vector3.UP).normalized() * (0.4 if high else 0.3)
	var reach := dir * Game.CELL * 0.98
	var r0 := a + out - (reach if ends[0] else Vector3.ZERO)
	var r1 := b + out + (reach if ends[1] else Vector3.ZERO)
	r0.y = map.ground_y(r0.x, r0.z)
	r1.y = map.ground_y(r1.x, r1.z)
	mb.add_bar(r0 + Vector3(0, 0.03, 0), r1 + Vector3(0, 0.03, 0), 0.12, 0.06, _WIRE.darkened(0.35))


## One cell of bridge: deck, edging, rails and supports. Footbridges are
## timber: a planked deck on stringers, handrails on posts, round piles with
## a cross-brace. Road bridges are concrete: a slab with a tarmac top, curbs,
## the center line, a steel barrier, and a pier under each cell.
## Everything that runs along the deck is drawn through `_bp`, so where the
## deck comes down on a bank its end follows the ground right across.
var _bc_pts: Array[Vector3] = []
var _bc_bank: Array[bool] = [false, false, false]
var _bc_side := Vector3.ZERO
var _bc_fwd := Vector3.ZERO


## A point on the deck of the cell being drawn: at its start, middle or end
## (`k` 0..2), `lat` meters to the side of its middle line.
func _bp(k: int, lat: float) -> Vector3:
	var p := _bc_pts[k] + _bc_side * lat
	if _bc_bank[k]:
		var lim := Game.CELL * 0.5 - 0.01
		var q := _bc_pts[k] + _bc_side * clampf(lat, -lim, lim) + _bc_fwd * (0.01 if k == 0 else -0.01)
		p.y = map.ground_y(q.x, q.z)
	return p


## A piece of the cell's deck between `lat0` and `lat1`, from fraction `t0`
## to `t1` of its half `k` (0 or 1): its top `top` above the deck, `thick`
## deep (0: the top face alone).
func _patch(mb: MeshBuilder, k: int, t0: float, t1: float, lat0: float, lat1: float, top: float, thick: float, col: Color, bottom := false) -> void:
	var up := Vector3(0, top, 0)
	var s0 := _bp(k, lat0)
	var s1 := _bp(k, lat1)
	var e0 := _bp(k + 1, lat0)
	var e1 := _bp(k + 1, lat1)
	var a0 := s0.lerp(e0, t0) + up
	var a1 := s1.lerp(e1, t0) + up
	var b0 := s0.lerp(e0, t1) + up
	var b1 := s1.lerp(e1, t1) + up
	mb.quad(a0, b0, b1, a1, col, Vector3.UP)
	if thick <= 0.0:
		return
	var dn := Vector3(0, thick, 0)
	mb.quad(a0, a0 - dn, b0 - dn, b0, col, -_bc_side)
	mb.quad(a1, a1 - dn, b1 - dn, b1, col, _bc_side)
	if bottom:
		mb.quad(a0 - dn, b0 - dn, b1 - dn, a1 - dn, col, Vector3.DOWN)


## The same over the whole length of the cell.
func _strip(mb: MeshBuilder, lat0: float, lat1: float, top: float, thick: float, col: Color, bottom := false) -> void:
	for k in 2:
		_patch(mb, k, 0.0, 1.0, lat0, lat1, top, thick, col, bottom)


func _bridge_cell(mb: MeshBuilder, c: Vector2i) -> void:
	var ci := map.idx_v(c)
	var b := map.bridge[ci]
	var road := b & 3 == ParkMap.BRIDGE_ROAD
	var along_z := b & ParkMap.BRIDGE_ALONG_Z != 0
	var fwd := Vector3(0, 0, 1) if along_z else Vector3(1, 0, 0)
	var side := Vector3(1, 0, 0) if along_z else Vector3(0, 0, 1)
	var step := Vector2i(0, 1) if along_z else Vector2i(1, 0)
	var sc := Vector2i(step.y, step.x)
	var mid := Vector3((c.x + 0.5) * Game.CELL, 0, (c.y + 0.5) * Game.CELL)
	var half := Game.CELL * 0.5
	var p0 := mid - fwd * half
	var p1 := mid + fwd * half
	var inset := fwd * 0.01
	p0.y = map.ground_y(p0.x + inset.x, p0.z + inset.z)
	p1.y = map.ground_y(p1.x - inset.x, p1.z - inset.z)
	mid.y = map.deck[ci]
	_bc_pts = [p0, mid, p1]
	_bc_side = side
	_bc_fwd = fwd
	_bc_bank = [not map.is_bridge(c - step), false, not map.is_bridge(c + step)]
	# A tour track bridge is a heavier timber trestle, two cells wide.
	var trk := b & 3 == ParkMap.BRIDGE_TRACK
	var over := b & ParkMap.BRIDGE_OVER != 0
	var thick := 0.45 if road else (0.26 if trk else 0.14)
	# The sides (-, +) another strip of the same bridge lies on: no curb,
	# rail or posts there, and the deck runs on unbroken.
	var joins: Array[bool] = [false, false]
	for e in 2:
		var o := c + sc * (-1 if e == 0 else 1)
		if road:
			# (An old park's ragged bridge may have road on dry land beside it.)
			joins[e] = map.is_road(o)
		elif trk:
			joins[e] = map.is_track(o)
		else:
			joins[e] = map.in_bounds(o) and map.bridge[map.idx_v(o)] == b and (map.road[map.idx_v(o)] == 1) == (map.road[ci] == 1)
	var edge := 0.0 if road or trk else Game.CELL * 0.05
	var lo := -half + (0.0 if joins[0] else edge)
	var hi := half - (0.0 if joins[1] else edge)
	# Planks run across a footbridge: turn the wood texture to suit.
	mb.swap = not along_z and not road
	mb.mat = Tex.S_CONCRETE if road else Tex.S_WOOD
	var deck_col := _CONCRETE if road else Color(0.56, 0.42, 0.29)
	var stairs := over and map.road[ci] == 0
	if stairs:
		var s_lo := lo + (0.0 if joins[0] else 0.15)
		var s_hi := hi - (0.0 if joins[1] else 0.15)
		var off := side * ((s_lo + s_hi) * 0.5)
		_stairs(mb, p0 + off, p1 + off, side, fwd, s_hi - s_lo)
	else:
		# The tarmac lies on a road bridge's slab.
		_strip(mb, lo, hi, -0.03 if road else 0.0, thick, deck_col, true)
	mb.swap = false
	# Abutments where the bridge meets the bank.
	for k: int in [0, 2]:
		if not _bc_bank[k]:
			continue
		var end := _bc_pts[k]
		var s := -1.0 if k == 0 else 1.0
		var a_lo := lo - (0.0 if joins[0] else 0.2)
		var a_hi := hi + (0.0 if joins[1] else 0.2)
		var top_y := minf(_bp(k, lo).y, _bp(k, hi).y) - thick
		var bed := terrain.height_at(end.x, end.z) - 0.6
		if top_y > bed:
			mb.mat = Tex.S_STONE
			mb.add_box(Transform3D(Basis(), Vector3(end.x, (top_y + bed) * 0.5, end.z) + side * ((a_lo + a_hi) * 0.5) - fwd * s * 0.1), (side * (a_hi - a_lo) + fwd * 0.5).abs() + Vector3(0, top_y - bed, 0), Color(0.55, 0.54, 0.5), MeshBuilder.NO_BOTTOM)
	if road:
		_road_bridge(mb, lo, hi, thick, joins, _bridge_lane_mark(c, sc))
	else:
		_foot_bridge(mb, lo, hi, thick, over, over and map.road[ci] == 1, joins)


## One cell of a flight of stairs from `p0` to `p1` (the ends of the cell on
## the line people walk): timber treads with riser boards between the
## stringers and handrails `_foot_bridge` adds. Each tread is level at the
## line's height over its middle, so feet are never more than half a rise off.
const STAIR_STEPS := 8
func _stairs(mb: MeshBuilder, p0: Vector3, p1: Vector3, side: Vector3, fwd: Vector3, width: float) -> void:
	var rise := absf(p1.y - p0.y) / STAIR_STEPS
	var tread := Game.CELL / STAIR_STEPS
	var up := 1.0 if p1.y >= p0.y else -1.0
	var wood := Color(0.56, 0.42, 0.29)
	mb.mat = Tex.S_WOOD
	for k in STAIR_STEPS:
		var m := p0.lerp(p1, (k + 0.5) / STAIR_STEPS)
		mb.add_box(Transform3D(Basis(), m - Vector3(0, 0.03, 0)), (side * width + fwd * (tread + 0.03)).abs() + Vector3(0, 0.06, 0), wood, MeshBuilder.NO_BOTTOM)
		# The riser under this tread's downhill edge.
		var low := m - fwd * (up * tread * 0.5)
		mb.add_box(Transform3D(Basis(), low - Vector3(0, 0.06 + rise * 0.5, 0)), (side * width + fwd * 0.03).abs() + Vector3(0, rise, 0), wood.darkened(0.22), MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)


## Where this deck cell's center line sits, matching Terrain's lane marks.
## 0 single cell, 1 middle of an odd span, 2 none, 3 the positive edge, 4 the negative.
func _bridge_lane_mark(c: Vector2i, across: Vector2i) -> int:
	var neg := 0
	while neg < 8 and map.is_road(c - across * (neg + 1)):
		neg += 1
	var pos := 0
	while pos < 8 and map.is_road(c + across * (pos + 1)):
		pos += 1
	var span := neg + pos + 1
	if span <= 1:
		return 0
	if span % 2 == 1:
		return 1 if neg == span / 2 else 2
	if neg == span / 2 - 1:
		return 3
	if neg == span / 2:
		return 4
	return 2


## The road on a bridge cell whose deck runs from `lo` to `hi` across.
## Matches the terrain shader: a 0.28 m curb on a 2 m cell, edge lines
## centered 0.40 m in from the cell edge, a 0.16 m center dash on the edge
## the two lanes share (or through the middle of an odd-width cell). Tarmac
## and paint are pieces of one surface side by side (never one laid on
## another), so nothing flickers, and it is flush with the painted road on
## the bank. `mark` is 0 a single cell, 1 the middle of an odd span, 2 no
## line, 3 the positive edge, 4 the negative edge.
func _road_bridge(mb: MeshBuilder, lo: float, hi: float, thick: float, joins: Array[bool], mark: int) -> void:
	var mid := _bc_pts[1]
	var side := _bc_side
	var fwd := _bc_fwd
	var curb_w := 0.28
	var half := Game.CELL * 0.5
	var t_lo := lo + (0.0 if joins[0] else curb_w)
	var t_hi := hi - (0.0 if joins[1] else curb_w)
	var tarmac := Color(0.28, 0.28, 0.29)
	var white := Color(0.84, 0.82, 0.76)
	var paint := Color(0.93, 0.78, 0.28)
	# Bands across the road: [from, to, kind] with kind 0 tarmac, 1 an edge
	# line, 2 the center line's dashes.
	var cuts: Array = []
	if not joins[0]:
		cuts.append([-half + 0.34, -half + 0.46, 1])
	if mark == 0 or mark == 1:
		cuts.append([-0.08, 0.08, 2])
	elif mark == 3:
		cuts.append([half - 0.08, half, 2])
	elif mark == 4:
		cuts.append([-half, -half + 0.08, 2])
	if not joins[1]:
		cuts.append([half - 0.46, half - 0.34, 1])
	var at := t_lo
	for cut: Array in cuts:
		mb.mat = Tex.S_STONE
		_strip(mb, at, float(cut[0]), 0.0, 0.0, tarmac)
		if int(cut[2]) == 1:
			mb.mat = Tex.S_PLAIN
			_strip(mb, float(cut[0]), float(cut[1]), 0.0, 0.0, white)
		else:
			# A dash over the middle 56% of the cell, tarmac before and after.
			for k in 2:
				var d0 := 0.44 if k == 0 else 0.0
				var d1 := 1.0 if k == 0 else 0.56
				mb.mat = Tex.S_PLAIN
				_patch(mb, k, d0, d1, float(cut[0]), float(cut[1]), 0.0, 0.0, paint)
				mb.mat = Tex.S_STONE
				if k == 0:
					_patch(mb, k, 0.0, d0, float(cut[0]), float(cut[1]), 0.0, 0.0, tarmac)
				else:
					_patch(mb, k, d1, 1.0, float(cut[0]), float(cut[1]), 0.0, 0.0, tarmac)
		at = float(cut[1])
	mb.mat = Tex.S_STONE
	_strip(mb, at, t_hi, 0.0, 0.0, tarmac)
	for e in 2:
		if joins[e]:
			continue
		var s := -1.0 if e == 0 else 1.0
		mb.mat = Tex.S_CONCRETE
		_strip(mb, minf(s * half, s * (half - curb_w)), maxf(s * half, s * (half - curb_w)), 0.12, 0.15, _CONCRETE.lightened(0.12))
		# Steel barrier: a post at each end of the cell, a deep rail and a top rail.
		var ob := s * (half - 0.08)
		mb.mat = Tex.S_METAL
		_strip(mb, ob - 0.025, ob + 0.025, 0.70, 0.3, Color(0.68, 0.7, 0.72), true)
		_strip(mb, ob - 0.035, ob + 0.035, 0.935, 0.07, Color(0.6, 0.62, 0.64), true)
		mb.add_box(Transform3D(Basis(), _bp(0, ob - s * 0.05) + Vector3(0, 0.5, 0)), Vector3(0.1, 0.84, 0.1), _STEEL, MeshBuilder.NO_BOTTOM)
	# A construction joint where the deck meets the bank, so the mesh road
	# ends on a line instead of fading into the painted tarmac.
	mb.mat = Tex.S_PLAIN
	for k: int in [0, 2]:
		if _bc_bank[k]:
			var up := Vector3(0, 0.015, 0)
			mb.add_bar(_bp(k, t_lo) + up, _bp(k, t_hi) + up, 0.08, 0.02, Color(0.1, 0.1, 0.11))
	# A pier: a cross-head under the deck on a column down to the bed.
	var bed := terrain.height_at(mid.x, mid.z) - 0.3
	var under := mid.y - thick - 0.03
	if under > bed + 0.4:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), Vector3(mid.x, under - 0.2, mid.z)), (side * (Game.CELL - 0.2) + fwd * 0.6).abs() + Vector3(0, 0.4, 0), _CONCRETE.darkened(0.08), MeshBuilder.NO_TOP)
		mb.add_box(Transform3D(Basis(), Vector3(mid.x, (under - 0.4 + bed) * 0.5, mid.z)), (side * 1.0 + fwd * 0.5).abs() + Vector3(0, under - 0.4 - bed, 0), _CONCRETE.darkened(0.15), MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)
		if bed < Game.WATER_LEVEL - 0.25:
			mb.mat = Tex.S_PLAIN
			mb.add_box(Transform3D(Basis(), Vector3(mid.x, Game.WATER_LEVEL - 0.1, mid.z)), (side * 1.04 + fwd * 0.54).abs() + Vector3(0, 0.3, 0), _WEED, MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)


## The timber under and beside a footbridge or track bridge cell whose deck
## runs from `lo` to `hi` across.
## `over`: a footbridge over a road, on dry land (no weed on its posts);
## `span`: a cell of it above the road (no posts: deep arched girders carry it).
## `joins`: the sides (-, +) another strip of the same bridge lies on (a
## track bridge, a wide footbridge): no rail or posts there.
func _foot_bridge(mb: MeshBuilder, lo: float, hi: float, thick: float, over := false, span := false, joins: Array[bool] = [false, false]) -> void:
	var mid := _bc_pts[1]
	var side := _bc_side
	var wood := Color(0.45, 0.32, 0.2)
	mb.mat = Tex.S_WOOD
	for e in 2:
		if joins[e]:
			continue
		var s := -1.0 if e == 0 else 1.0
		var rim := lo if e == 0 else hi
		# A stringer under each edge of the deck.
		var o := rim - s * 0.07
		var deep := 0.42 if over else 0.24
		var sw := 0.07 if over else 0.06
		_strip(mb, o - sw, o + sw, -thick, deep, wood.darkened(0.2), true)
		# Handrail: posts at the cell's end and middle, a top rail with a
		# flat cap and a mid rail.
		var oh := rim - s * 0.05
		_strip(mb, oh - 0.06, oh + 0.06, 1.03, 0.06, wood.lightened(0.08), true)
		_strip(mb, oh - 0.025, oh + 0.025, 0.54, 0.08, wood, true)
		for k in 2:
			mb.add_box(Transform3D(Basis(), _bp(k, oh) + Vector3(0, 0.48, 0)), Vector3(0.1, 0.96, 0.1), wood.darkened(0.12), MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	# Round piles under both edges at the middle of the cell, braced across.
	var bed := terrain.height_at(mid.x, mid.z) - 0.3
	var top := mid.y - thick - 0.24
	if top <= bed or span or (top - bed < 0.9 and (over or bed > Game.WATER_LEVEL - 0.3)):
		return
	var feet: Array[Vector3] = []
	for e in 2:
		if joins[e]:
			continue
		var foot := mid + side * ((lo + 0.07) if e == 0 else (hi - 0.07))
		feet.append(Vector3(foot.x, bed, foot.z))
		mb.mat = Tex.S_WOOD
		mb.add_cylinder(Transform3D(Basis(), Vector3(foot.x, bed, foot.z)), 0.16, 0.14, top - bed, 6, wood.darkened(0.25), false)
		if not over and bed < Game.WATER_LEVEL - 0.25:
			mb.mat = Tex.S_PLAIN
			mb.add_cylinder(Transform3D(Basis(), Vector3(foot.x, Game.WATER_LEVEL - 0.25, foot.z)), 0.175, 0.175, 0.3, 6, _WEED, false)
	if feet.size() < 2:
		return
	mb.mat = Tex.S_WOOD
	mb.add_bar(Vector3(feet[0].x, top - 0.05, feet[0].z), Vector3(feet[1].x, top - 0.05, feet[1].z), 0.12, 0.18, wood.darkened(0.2))
	if top - bed > 1.2:
		mb.add_bar(Vector3(feet[0].x, bed + 0.4, feet[0].z), Vector3(feet[1].x, top - 0.2, feet[1].z), 0.08, 0.1, wood.darkened(0.3))


## The rocks of chunk `c` (ParkMap.rock), merged into one mesh. They share the
## trees' dirty marks: a rock set down, cleared or lifted by a terrain edit.
func _rebuild_rocks(c: Vector2i) -> void:
	var n := map.n
	var mb: MeshBuilder = null
	for cz in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, n)):
		for cx in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, n)):
			var v := map.rock[cz * n + cx]
			if v == 0:
				continue
			if mb == null:
				mb = MeshBuilder.new()
			var cell := Vector2i(cx, cz)
			Rocks.add(mb, v, cell, rock_base(terrain, cell))
	var mi: MeshInstance3D = _rock_chunks.get(c)
	if mb == null:
		if mi != null:
			mi.visible = false
		return
	if mi == null:
		mi = MeshInstance3D.new()
		mi.visibility_range_end = _tree_distance
		add_child(mi)
		_rock_chunks[c] = mi
	mi.mesh = mb.commit()
	mi.visible = true


## Where the tree of a cell stands (x, z): up to half a meter off the middle.
static func tree_spot(cx: int, cz: int) -> Vector2:
	return Vector2((cx + 0.5) * Game.CELL + Terrain._hash01(cx, cz * 3) - 0.5, (cz + 0.5) * Game.CELL + Terrain._hash01(cx * 5, cz) - 0.5)


## Where the rock of a cell stands: near the middle, on the ground (or the bed of a lake).
static func rock_base(t: Terrain, c: Vector2i) -> Vector3:
	var x := (c.x + 0.5) * Game.CELL + (Terrain._hash01(c.x * 3 + 2, c.y) - 0.5) * 0.6
	var z := (c.y + 0.5) * Game.CELL + (Terrain._hash01(c.x, c.y * 7 + 4) - 0.5) * 0.6
	return Vector3(x, t.height_at(x, z), z)


func _rebuild_trees() -> void:
	var todo: Array = _all_chunks() if map.tree_dirty_all else map.tree_dirty.keys()
	map.tree_dirty_all = false
	map.tree_dirty.clear()
	var half := CHUNK * Game.CELL * 0.5
	var n := map.n
	for c: Vector2i in todo:
		var origin := Vector3(c.x * CHUNK * Game.CELL + half, 0, c.y * CHUNK * Game.CELL + half)
		_rebuild_rocks(c)
		var lists: Array = []
		var spins: Array = []
		for _k in TREE_KEYS.size():
			lists.append([])
			spins.append([])
		var all: Array = []
		var variants := PackedByteArray()
		var chunk_bounds := AABB()
		for cz in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, n)):
			for cx in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, n)):
				var planted := map.tree[cz * n + cx]
				if planted == 0:
					continue
				var r := Terrain._hash01(cx * 7 + 3, cz * 13 + 5)
				# Trees of a kind grow in stands: the mix shifts from place to place.
				var stand := Terrain._hash01(cx / 9 + 11, cz / 9 + 5)
				var kind := 0
				if r > 0.82:
					kind = 1
				elif Terrain._hash01(cx * 3 + 1, cz * 7 + 2) < 0.15 + 0.6 * stand:
					kind = 2
				var at := tree_spot(cx, cz)
				var x := at.x
				var z := at.y
				var pick := Terrain._hash01(cx + 83, cz + 47)
				var grow := 0.8 + r * 0.6
				if planted == ParkMap.TREE_GIANT:
					kind = 3
					grow = 0.92 + r * 0.2
				var first := TREE_START[kind]
				var end := TREE_START[kind + 1]
				# The hash can equal 1. Keep that cell in the same family.
				var model_index := mini(first + int(pick * (end - first)), end - 1)
				var basis := Basis(Vector3.UP, r * TAU * 3.0).scaled(Vector3.ONE * grow)
				var xf := Transform3D(basis, Vector3(x, terrain.height_at(x, z) - 0.1, z) - origin)
				lists[model_index].append(xf)
				spins[model_index].append(Vector2(r * TAU * 3.0, grow))
				var frame := xf * _tree_frames[model_index]
				var bounds := AABB(frame.origin - Vector3.ONE * frame.basis.x.length() * 0.5,
					Vector3.ONE * frame.basis.x.length())
				chunk_bounds = bounds if all.is_empty() else chunk_bounds.merge(bounds)
				all.append(frame)
				variants.append(model_index)
		for kind in _tree_meshes.size():
			var key := Vector3i(c.x, c.y, kind)
			var list: Array = lists[kind]
			var mmi: MultiMeshInstance3D = _tree_chunks.get(key)
			if mmi == null:
				if list.is_empty():
					continue
				mmi = MultiMeshInstance3D.new()
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = _tree_meshes[kind]
				mmi.multimesh = mm
				mmi.position = origin
				mmi.visibility_range_end = _lod_distance
				add_child(mmi)
				_tree_chunks[key] = mmi
			mmi.custom_aabb = chunk_bounds
			mmi.visible = not list.is_empty()
			mmi.multimesh.instance_count = list.size()
			for j in list.size():
				mmi.multimesh.set_instance_transform(j, list[j])
		# The merged mesh no longer holds the trees as they stand: the
		# MultiMeshes draw them until it is made again (_tree_levels).
		if _merge_ok.has(c):
			_merge_ok[c] = [false, false]
		_tree_state.erase(c)
		_trees_dirty = true
		if all.is_empty():
			_tree_rows.erase(c)
			if _tree_merged.has(c):
				for mi: MeshInstance3D in _tree_merged[c]:
					mi.queue_free()
				_tree_merged.erase(c)
				_merge_ok.erase(c)
		else:
			_tree_rows[c] = [lists, spins, chunk_bounds]
		var far: MultiMeshInstance3D = _far_chunks.get(c)
		if far == null:
			if all.is_empty():
				continue
			far = MultiMeshInstance3D.new()
			var fm := MultiMesh.new()
			fm.transform_format = MultiMesh.TRANSFORM_3D
			# (Without instance colors the Compatibility renderer hands the shader
			# the custom data as the color, which blacks the trees out.)
			fm.use_colors = true
			fm.use_custom_data = true
			fm.mesh = _far_mesh
			far.multimesh = fm
			far.position = origin
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.visibility_range_begin = _lod_distance
			far.visibility_range_end = _tree_distance
			add_child(far)
			_far_chunks[c] = far
		far.custom_aabb = chunk_bounds
		far.visible = not all.is_empty()
		far.multimesh.instance_count = all.size()
		for j in all.size():
			far.multimesh.set_instance_transform(j, all[j])
			far.multimesh.set_instance_color(j, Color.WHITE)
			far.multimesh.set_instance_custom_data(j, Color(float(variants[j]) / float(TREE_KEYS.size() - 1), 0, 0, 1))


# --- Near trees merged by chunk (2026-12-13, the performance pass's workstream E) ---
#
# A near chunk's trees were a MultiMesh a model: up to six draw calls a chunk
# for the ordinary trees (62 to 126 on the showcase at Medium), and as many
# again in the depth and shadow passes. Now a chunk's ordinary trees are one
# mesh, with their textures as the layers of one array
# (`foliage_merged.gdshader`): one draw call a chunk, and the same picture.
# Giant trees keep their MultiMeshes (few, tall, their own large textures).
#
# The engine draws a chunk's trees whole or at their simple level (the
# model's one stored level of detail, about a fifth of the triangles), chosen
# for the whole chunk by the depth of its box. A merged mesh is made in one
# of two forms to match:
#
#   chunk box nearer than `_merge_r`   WHOLE: every tree whole, with the simple level
#                                      as the mesh's own level of detail, so the
#                                      engine switches it as it switched the MultiMeshes
#   further, to the near trees' end    SIMPLE: the simple level alone (a fifth of the memory)
#   further still                      the camera-facing far trees, as before
#
# `_merge_r` is where the engine switches the ordinary trees to their simple
# level anyway (Godot's mesh LOD: an error of `e` meters at depth `d` is
# e * height / (2 tan(fov / 2) d) pixels, against Settings.lod_pixels), with
# room for the edges of a wide screen. Merged meshes are made when first
# wanted, one a frame, the nearest first. Until then, and after the chunk's
# trees change until it is made again, the chunk's MultiMeshes draw it. A
# merged mesh well out of its range is let go, so only the few chunks round
# the camera hold whole trees.

enum { FROM_MULTIMESH, FROM_SIMPLE, FROM_WHOLE }

## Pixels a side of a tree's texture in the merged meshes (ours).
const TREE_LAYER_PX := 512
## The merged surfaces' custom channel: CUSTOM0, four floats (the root, and
## the layer, size and turn packed in one: TreeKernel's `pack`). Godot 4.7's
## Compatibility renderer passes a shader only bytes / 4 values of a channel,
## so four half floats arrive as two and four bytes as one.
const TREE_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
## Bytes of attribute data a merged vertex: its UV and CUSTOM0.
const TREE_ATTR := 24
## Ints a model slot takes in TreeKernel's header (native/src/tree_kernel.zig, SLOT).
const TREE_SLOT := 7
## Meters a chunk's box must be past `_merge_r` to leave its whole form,
## so a chunk on the line does not switch back and forth.
const TREE_SLACK := 4.0
## How much nearer than straight ahead a tree at the edge of a wide screen
## may come before its simple level shows more error than the setting allows.
const TREE_EDGE := 1.4


## The ordinary trees' models for TreeKernel: two slots per ordinary
## tree, first whole (with its simple level's index list, in the same vertex
## numbers) and then each at its simple level alone; the levels of detail of
## the whole meshes; each texture's layer; the material; the surface format.
func _make_tree_parts() -> void:
	_tree_stack = LayerStack.new(TREE_LAYER_PX, true)
	_tree_mat = ShaderMaterial.new()
	_tree_mat.shader = load("res://shaders/foliage_merged.gdshader")
	_tree_mat.set_shader_parameter("albedo_tex", _tree_stack.texture)
	_tree_mat.set_shader_parameter("noise_tex", Tex.clouds())
	_tree_kernel = Native.make("TreeKernel", 2)
	var slots: Array = []        # [points, normals, uvs, own index, simple index]
	var errors: Array[float] = []
	for k in MERGED_KINDS:
		var model := _tree_meshes[k]
		var whole := model.surface_get_arrays(0)
		var lod := MeshLod.coarsest(model, 0)
		if lod.is_empty():
			lod = whole[Mesh.ARRAY_INDEX]
		slots.append([whole[Mesh.ARRAY_VERTEX], whole[Mesh.ARRAY_NORMAL], whole[Mesh.ARRAY_TEX_UV], whole[Mesh.ARRAY_INDEX], lod])
		var mat := model.surface_get_material(0) as ShaderMaterial
		_tree_layers.append(_tree_stack.layer(mat.get_shader_parameter("albedo_tex")))
		errors.append(MeshLod.coarsest_error(model, 0))
	for k in MERGED_KINDS:
		var simple := MeshLod.far_copy(_tree_meshes[k]).surface_get_arrays(0)
		slots.append([simple[Mesh.ARRAY_VERTEX], simple[Mesh.ARRAY_NORMAL], simple[Mesh.ARRAY_TEX_UV], simple[Mesh.ARRAY_INDEX], simple[Mesh.ARRAY_INDEX]])
	# The whole meshes' levels: one at each simple level's error, those within
	# 15% of each other as one (the cycads near 0.027 m, the rest near 0.058),
	# so each kind turns simple where its own MultiMesh did, or a little nearer.
	var sorted := errors.duplicate()
	sorted.sort()
	_tree_levels_at.clear()
	for e: float in sorted:
		if not _tree_levels_at.is_empty() and e <= _tree_levels_at[-1] * 1.15:
			_tree_levels_at[-1] = e
		else:
			_tree_levels_at.append(e)
	# Packed for the kernel (native/src/tree_kernel.zig: `build`).
	_tree_model_f = PackedFloat32Array()
	_tree_model_i = PackedInt32Array()
	_tree_masks = PackedInt32Array()
	_tree_model_i.resize(slots.size() * TREE_SLOT)
	var vertex := 0
	for s in slots.size():
		var slot: Array = slots[s]
		var pv: PackedVector3Array = slot[0]
		var pn: PackedVector3Array = slot[1]
		var puv: PackedVector2Array = slot[2]
		var row := PackedFloat32Array()
		row.resize(pv.size() * 8)
		for i in pv.size():
			var p := pv[i]
			var n := pn[i]
			var t := puv[i]
			row[i * 8] = p.x
			row[i * 8 + 1] = p.y
			row[i * 8 + 2] = p.z
			row[i * 8 + 3] = n.x
			row[i * 8 + 4] = n.y
			row[i * 8 + 5] = n.z
			row[i * 8 + 6] = t.x
			row[i * 8 + 7] = t.y
		_tree_model_f.append_array(row)
		_tree_model_i[s * TREE_SLOT] = vertex
		_tree_model_i[s * TREE_SLOT + 1] = pv.size()
		_tree_model_i[s * TREE_SLOT + 6] = _tree_layers[s % MERGED_KINDS]
		vertex += pv.size()
		var mask := 0
		if s < MERGED_KINDS:
			for l in _tree_levels_at.size():
				if errors[s] <= _tree_levels_at[l]:
					mask |= 1 << l
		_tree_masks.append(mask)
	for s in slots.size():
		var own: PackedInt32Array = slots[s][3]
		var simple: PackedInt32Array = slots[s][4]
		_tree_model_i[s * TREE_SLOT + 2] = _tree_model_i.size()
		_tree_model_i[s * TREE_SLOT + 3] = own.size()
		_tree_model_i.append_array(own)
		_tree_model_i[s * TREE_SLOT + 4] = _tree_model_i.size()
		_tree_model_i[s * TREE_SLOT + 5] = simple.size()
		_tree_model_i.append_array(simple)
	# The surface's format and where the index widens, as the engine has them.
	var probe := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	probe.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, TREE_FLAGS)
	_tree_format = int(RenderingServer.mesh_get_surface(probe.get_rid(), 0).get("format", 0))
	_tree_wide_from = 1 << 20
	for count in [65535, 65536, 65537]:
		if RenderingServer.mesh_surface_get_format_index_stride(_tree_format, count) == 4:
			_tree_wide_from = mini(_tree_wide_from, count)


## The largest error of the ordinary trees' simple levels, in meters.
var _tree_err := -1.0
func _tree_error() -> float:
	if _tree_err < 0.0:
		_tree_err = 0.0
		for k in MERGED_KINDS:
			_tree_err = maxf(_tree_err, MeshLod.coarsest_error(_tree_meshes[k], 0))
	return _tree_err


## How each chunk is drawn, and one merged mesh made, a frame.
func _tree_levels() -> void:
	if not _merging:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _merge_task >= 0 and WorkerThreadPool.is_task_completed(_merge_task):
		WorkerThreadPool.wait_for_task_completion(_merge_task)
		_merge_task = -1
		_merge_finish(_merge_job)
		_merge_job = null
	if _merge_task < 0:
		if _tree_kernel == null:
			_make_tree_parts()
		while not _merge_next.is_empty():
			var w: Vector3i = _merge_next.pop_front()
			var c := Vector2i(w.x, w.y)
			if _tree_rows.has(c) and not _merge_ok.get(c, [false, false])[w.z]:
				_merge_start(c, w.z == 1)
				break
	var eye := cam.global_position
	if not _trees_dirty and eye.distance_squared_to(_trees_eye) < 1.0:
		return
	_trees_eye = eye
	_trees_dirty = false
	var vp := get_viewport()
	var height := float((vp as Window).size.y if vp is Window else (vp as SubViewport).size.y)
	var r := _tree_error() * height / (2.0 * tan(deg_to_rad(cam.fov) * 0.5) * Settings.lod_pixels()) * TREE_EDGE
	_merge_r = r
	var side := CHUNK * Game.CELL
	var half := side * 0.5
	var want: Array = []
	for c: Vector2i in _tree_rows:
		var box: AABB = _tree_rows[c][2]
		box.position += Vector3(c.x * side + half, 0, c.y * side + half)
		var gap := sqrt(BuildingDraw._gap2(box, eye))
		var state: int = _tree_state.get(c, FROM_MULTIMESH)
		var close := gap < (r + TREE_SLACK if state == FROM_WHOLE else r)
		var ok: Array = _merge_ok.get(c, [false, false])
		var now := FROM_MULTIMESH
		if close:
			if ok[1]:
				now = FROM_WHOLE
			else:
				want.append([gap - 1.0e6, Vector3i(c.x, c.y, 1)])
		elif gap < _lod_distance + side:
			if ok[0]:
				now = FROM_SIMPLE
			else:
				want.append([gap, Vector3i(c.x, c.y, 0)])
		# Merged meshes well out of their range are let go, the memory with them.
		if ok[1] and gap > r + half:
			_drop(c, 1)
		if ok[0] and gap > _lod_distance + 2.0 * side:
			_drop(c, 0)
		if _tree_state.get(c, -1) != now:
			_tree_state[c] = now
			_tree_show(c, now)
	want.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_merge_next.clear()
	for w: Array in want:
		_merge_next.append(w[1])


func _drop(c: Vector2i, whole: int) -> void:
	(_tree_merged[c][whole] as MeshInstance3D).mesh = null
	_merge_ok[c][whole] = false


func _tree_show(c: Vector2i, how: int) -> void:
	for k in MERGED_KINDS:
		var mmi: MultiMeshInstance3D = _tree_chunks.get(Vector3i(c.x, c.y, k))
		if mmi != null:
			mmi.visible = how == FROM_MULTIMESH and mmi.multimesh.instance_count > 0
	if _tree_merged.has(c):
		(_tree_merged[c][0] as MeshInstance3D).visible = how == FROM_SIMPLE
		(_tree_merged[c][1] as MeshInstance3D).visible = how == FROM_WHOLE


## The chunk's ordinary trees as one mesh, made on a worker thread: whole,
## with their simple levels as the mesh's levels of detail, or the simple
## level alone. The worker builds the arrays and the engine's vertex data
## (`RenderingServer.mesh_create_surface_data_from_arrays`, which only
## computes); the main thread hands that to the graphics card. It reads no
## file and touches no node, so it keeps the loading screen's rule
## (docs/perf/render-thread.md). A chunk's rows are replaced, never changed,
## when its trees change, so a mesh made from old rows is thrown away.
func _merge_start(c: Vector2i, whole: bool) -> void:
	var job := MergeJob.new()
	job.c = c
	job.whole = whole
	job.rows = _tree_rows[c]
	_merge_job = job
	_merge_task = WorkerThreadPool.add_task(_merge_work.bind(job), false, "Merging trees")


class MergeJob:
	var c: Vector2i
	var whole: bool
	var rows: Array
	var surface := {}     # the engine's surface (empty: no ordinary trees)
	var verts := 0
	var ms := 0.0


func _merge_work(job: MergeJob) -> void:
	var t0 := Time.get_ticks_usec()
	var packed := tree_input(job.rows, job.whole)
	var trees: PackedFloat32Array = packed[0]
	var vertices: int = packed[1]
	var levels := _tree_levels_at.size() if job.whole else 0
	var stride := 4 if vertices >= _tree_wide_from else 2
	var out: PackedByteArray = _tree_kernel.build(_tree_model_f, _tree_model_i, _tree_masks, trees, levels, stride)
	job.surface = tree_surface(out, levels, stride)
	job.verts = vertices
	job.ms = (Time.get_ticks_usec() - t0) / 1000.0


## What TreeKernel.build takes for the chunk's ordinary trees: a row of 14
## floats a tree (its slot, the rows of its basis, its origin, its turn) and
## the vertex count.
func tree_input(rows: Array, whole: bool) -> Array:
	var lists: Array = rows[0]
	var spins: Array = rows[1]
	var trees := PackedFloat32Array()
	var vertices := 0
	for k in MERGED_KINDS:
		var list: Array = lists[k]
		var slot := k if whole else MERGED_KINDS + k
		var per := _tree_model_i[slot * TREE_SLOT + 1]
		var spin_list: Array = spins[k]
		for j in list.size():
			var xf: Transform3D = list[j]
			var spin: Vector2 = spin_list[j]
			var b := xf.basis
			var o := xf.origin
			trees.append_array(PackedFloat32Array([slot, b.x.x, b.y.x, b.z.x, b.x.y, b.y.y, b.z.y, b.x.z, b.y.z, b.z.z, o.x, o.y, o.z, fposmod(spin.x, TAU)]))
			vertices += per
	return [trees, vertices]


## TreeKernel.build's answer as the engine's surface ({}: no trees).
func tree_surface(out: PackedByteArray, levels: int, stride: int) -> Dictionary:
	if out.size() < (8 + levels) * 4:
		return {}
	var head := out.slice(0, (8 + levels) * 4)
	var ints := head.to_int32_array()
	var floats := head.to_float32_array()
	var vc := ints[0]
	var ic := ints[1]
	if vc == 0:
		return {}
	var at := head.size()
	var surface := {
		"primitive": Mesh.PRIMITIVE_TRIANGLES,
		"format": _tree_format,
		"vertex_count": vc,
		"index_count": ic,
		"aabb": AABB(Vector3(floats[2], floats[3], floats[4]), Vector3(floats[5] - floats[2], floats[6] - floats[3], floats[7] - floats[4])),
		"uv_scale": Vector4.ZERO,
	}
	surface["vertex_data"] = out.slice(at, at + vc * 20)
	at += vc * 20
	surface["attribute_data"] = out.slice(at, at + vc * TREE_ATTR)
	at += vc * TREE_ATTR
	surface["index_data"] = out.slice(at, at + ic * stride)
	at += ic * stride
	if levels > 0:
		var lods: Array = []
		for l in levels:
			var n := ints[8 + l]
			lods.append({"edge_length": _tree_levels_at[l], "index_data": out.slice(at, at + n * stride)})
			at += n * stride
		surface["lods"] = lods
	return surface


## The worker's mesh into the picture (main thread).
func _merge_finish(job: MergeJob) -> void:
	var c := job.c
	if not is_same(_tree_rows.get(c), job.rows):
		return   # its trees changed meanwhile: it is wanted again
	var t0 := Time.get_ticks_usec()
	var span := CHUNK * Game.CELL
	var half := span * 0.5
	if not _tree_merged.has(c):
		var pair: Array = []
		for _k in 2:
			var made := MeshInstance3D.new()
			made.position = Vector3(c.x * span + half, 0, c.y * span + half)
			made.visibility_range_end = _lod_distance
			made.visible = false
			add_child(made)
			pair.append(made)
		_tree_merged[c] = pair
		_merge_ok[c] = [false, false]
	var mi: MeshInstance3D = _tree_merged[c][int(job.whole)]
	_merge_ok[c][int(job.whole)] = true
	_tree_state.erase(c)
	_trees_dirty = true
	if job.surface.is_empty():
		mi.mesh = null
		return
	# The worker's bytes go to the engine as they are. The mesh resource
	# itself holds no copy of the surface (its own list stays empty), so the
	# vertex count is kept beside it.
	var mesh := ArrayMesh.new()
	RenderingServer.mesh_add_surface(mesh.get_rid(), job.surface)
	RenderingServer.mesh_surface_set_material(mesh.get_rid(), 0, _tree_mat.get_rid())
	mesh.set_meta("verts", job.verts)
	mi.mesh = mesh
	mi.custom_aabb = job.rows[2]
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	_merge_ms = Vector2(ms, maxf(ms, _merge_ms.y))


func _exit_tree() -> void:
	if _merge_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_merge_task)
		_merge_task = -1


## Chunks with trees; merged meshes at the simple level made and drawn now;
## whole ones made and drawn now; their vertices; for --rendercount.
func tree_counts() -> Array[int]:
	var out: Array[int] = [_tree_rows.size(), 0, 0, 0, 0, 0]
	for c: Vector2i in _tree_merged:
		for w in 2:
			var mi: MeshInstance3D = _tree_merged[c][w]
			if mi.mesh != null:
				out[1 + w * 2] += 1
				out[2 + w * 2] += int(mi.visible)
				out[5] += int(mi.mesh.get_meta("verts", 0))
	return out
