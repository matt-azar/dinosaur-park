class_name ParkVisuals
extends Node3D
## Draws the map's fences and trees (three kinds, as MultiMeshes) in square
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
## Buildings that are not near the camera, drawn together (scripts/world/building_draw.gd).
var buildings: BuildingDraw
## Staff on foot, drawn together (scripts/world/person_batch.gd).
var people: PersonBatch


## The tree models, two silhouettes a kind: the last pair are the giants
## (ParkMap.TREE_GIANT). The distant atlas has their views in this order
## (tools/landscape/forest.py KEYS, `shaders/tree.gdshader`).
const TREE_KEYS: Array[String] = ["conifer_a", "conifer_b", "cycad_a", "cycad_b", "broadleaf_a", "broadleaf_b", "giant_a", "giant_b"]
const GIANT_KIND := 3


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
	_far_mesh = QuadMesh.new()
	_far_mesh.material = Looks.tree_far()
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
const _GATE := Color(0.93, 0.72, 0.16)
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


## A post standing at fence corner `v` (top `height` above `p`), on a
## concrete foot on land or a pier in water, with a cap.
func _post(mb: MeshBuilder, v: Vector2i, p: Vector3, width: float, height: float, timber: bool) -> void:
	_pier(mb, v, p, width)
	if p.y <= Game.WATER_LEVEL + 0.01 and terrain.vh(v.x, v.y) < p.y - 0.05:
		p.y += 0.15
	else:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), p + Vector3(0, 0.04, 0)), Vector3(width + 0.16, 0.28, width + 0.16), _CONCRETE, MeshBuilder.NO_BOTTOM)
	var size := Vector3(width, height, width)
	mb.add_art("fence_post" if timber else "high_post", Transform3D(Basis.from_scale(size), p))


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
	# One pass: the plain parts into the chunk's own mesh, the imported posts
	# and panels at their distant level into the far mesh, and each of them
	# noted for drawing piece by piece while the camera is near.
	var mb := MeshBuilder.new()
	mb.far = true
	mb.log_art = true
	_fill_fence_chunk(mb, edges, bridges, stumps)
	mb.commit(mi.mesh as ArrayMesh, MeshBuilder.PLAIN)
	mb.commit((_fence_far[c] as MeshInstance3D).mesh as ArrayMesh, MeshBuilder.ART)
	_fence_art[c] = _fence_runs(c, mb.art_log)
	if _fence_near.has(c):
		_fill_fence_pieces()
	_levels_dirty = true


## A chunk's imported posts and panels (`_fence_far`: at their distant level,
## a tenth of the triangles, merged into one mesh) are drawn that way from
## anywhere but close by. Close by they are the pieces of four MultiMeshes a
## level (`_fence_pieces`), told apart in blocks of `BLOCK` cells: a block
## within `_fence_full_r` of the camera is drawn at full detail, the rest of a
## chunk that has such a block at the distant level, and the chunk's merged
## mesh is hidden meanwhile. So the 2,900 triangles of a full section are spent
## only where they show (2026-12-12; before, the whole 64 m chunk was merged at
## full detail and drawn so within about 55 m, and again for its shadow).
## Measured on the showcase, Medium: see docs/perf/rendering.md.
const BLOCK := 8
## Full detail nearer than this, by the Model detail setting.
const FENCE_FULL_R: Array[float] = [12.0, 24.0, 34.0, 50.0]
const FENCE_PARTS: Array[String] = ["fence_post", "fence_panel", "high_post", "high_panel"]
## The size each part is always drawn at (`_post`, `_panel`: a panel's length
## is the cell's on level ground), baked into the pieces' meshes so that an
## instance's transform is a turn and a place, and normals stay true.
const FENCE_PART_SIZE: Array[Vector3] = [Vector3(0.26, 3.2, 0.26), Vector3(Game.CELL, 2.05, 0.14), Vector3(0.4, 5.9, 0.4), Vector3(Game.CELL, 4.4, 0.2)]
const LEVEL_SLACK := 3.0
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
		for part in FENCE_PARTS.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = _piece_mesh(part, level == 1)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.custom_aabb = AABB(Vector3(-40, -30, -40), Vector3(big + 80, 160, big + 80))
			mmi.visible = false
			add_child(mmi)
			_fence_pieces.append(mmi)


## A fence part at the size it is drawn, whole (`full`) or at its distant level.
func _piece_mesh(part: int, full: bool) -> ArrayMesh:
	var model := ParkArt.mesh(FENCE_PARTS[part])
	var arrays := model.surface_get_arrays(0)
	if not full and model.has_meta("batch_lod"):
		arrays = MeshLod.compact(arrays, model.get_meta("batch_lod"))
	var size := FENCE_PART_SIZE[part]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in points.size():
		points[i] = points[i] * size
		normals[i] = (normals[i] / size).normalized()
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, model.surface_get_material(0))
	return mesh


## The pieces of chunk `c` as rows of a MultiMesh buffer (a 3 x 4 transform and
## a color each), by block and part.
func _fence_runs(c: Vector2i, pieces: Array) -> Dictionary:
	var runs := {}
	var per := CHUNK / BLOCK
	for piece: Array in pieces:
		var part := FENCE_PARTS.find(String(piece[0]))
		if part < 0:
			continue
		var xf: Transform3D = piece[1]
		var tint: Color = piece[2]
		var size := FENCE_PART_SIZE[part]
		var bx := clampi(floori(xf.origin.x / Game.CELL) - c.x * CHUNK, 0, CHUNK - 1) / BLOCK
		var bz := clampi(floori(xf.origin.z / Game.CELL) - c.y * CHUNK, 0, CHUNK - 1) / BLOCK
		var key := (bz * per + bx) * 4 + part
		var x := xf.basis.x / size.x
		var y := xf.basis.y / size.y
		var z := xf.basis.z / size.z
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
		if map.edge_kind(e) == ParkMap.FENCE_HIGH:
			_high_fence(mb, e, a, b, hp, map.is_gate(e), posts)
		else:
			_basic_fence(mb, e, a, b, hp, map.is_gate(e), posts)
	for b in bridges:
		_bridge_cell(mb, b)
	mb.mat = Tex.S_METAL
	for e: Vector3i in stumps:
		var high := int(map.broken.get(e, 0)) == ParkMap.FENCE_HIGH
		var v := map.edge_vertices(e)
		for i in 2:
			mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.5), _corner(v[i]) + Vector3(0, 0.4, 0)), Vector3(0.44, 1.8, 0.44) if high else Vector3(0.28, 1.2, 0.28), _HURT.darkened(0.3))


## An ordinary section: stained timber posts on concrete feet (piers in
## water), three galvanized rails and two wires between them. A rail
## reddens as the section is damaged.
func _basic_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	for i in 2:
		if not posts.has(v[i]):
			posts[v[i]] = true
			_post(mb, v[i], a if i == 0 else b, 0.26, 3.2, true)
	if gate:
		# His own gate in a reserve is a model of its own that swings (Camp.show_gates): only the posts here.
		if not map.hand_gates.has(e):
			_gate(mb, a, b, 3.2, 0.26, false)
		return
	var hurt := 1.0 - hp if hp < 0.99 else 0.0
	_panel(mb, "fence_panel", a, b, 0.6, 2.05, 0.14, hurt)


## A high-security section: a concrete plinth, tall steel posts, five heavy
## rails, a black-and-yellow hazard band and two wires over the top. About
## twice the triangles of an ordinary one.
func _high_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	var hurt := 1.0 - hp if hp < 0.99 else 0.0
	if not gate:
		mb.mat = Tex.S_CONCRETE
		mb.add_beam(a + Vector3(0, 0.05, 0), b + Vector3(0, 0.05, 0), 0.5, 0.9, _CONCRETE)
	for i in 2:
		if not posts.has(v[i]):
			posts[v[i]] = true
			_post(mb, v[i], a if i == 0 else b, 0.4, 5.9, false)
	if gate:
		_gate(mb, a, b, 5.9, 0.4, true)
		return
	_panel(mb, "high_panel", a, b, 0.58, 4.4, 0.2, hurt)
	_hazard_band(mb, a, b, 5.3, 0.16, 0.26)
	mb.mat = Tex.S_PLAIN
	for h: float in [5.62, 5.86]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.035, 0.035, _WIRE.lerp(_HURT, hurt))


## The local X axis spans the entire edge, including its rise on sloping ground.
func _panel(mb: MeshBuilder, key: String, a: Vector3, b: Vector3, bottom: float, height: float, depth: float, damage: float) -> void:
	var span := b - a
	var basis := Basis(span, Vector3.UP * height, span.cross(Vector3.UP).normalized() * depth)
	var xf := Transform3D(basis, (a + b) * 0.5 + Vector3.UP * bottom)
	mb.add_art(key, xf, Color.WHITE.lerp(_HURT, damage))


## A yellow bar from a to b at height `h` with black chevrons painted on both faces.
func _hazard_band(mb: MeshBuilder, a: Vector3, b: Vector3, h: float, w: float, tall: float) -> void:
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


## A gate where a road or track crosses a fence: taller posts, a lintel
## with a hazard band, and a braced steel leaf, all in safety yellow.
func _gate(mb: MeshBuilder, a: Vector3, b: Vector3, height: float, post_w: float, high: bool) -> void:
	var top := height + (0.9 if high else 1.0)
	mb.mat = Tex.S_METAL
	for p: Vector3 in [a, b]:
		mb.add_box(Transform3D(Basis(), p + Vector3(0, top * 0.5, 0)), Vector3(post_w + 0.08, top, post_w + 0.08), _GATE.darkened(0.4), MeshBuilder.NO_BOTTOM)
	_hazard_band(mb, a, b, top - 0.3, post_w * 0.7, 0.42)
	var dir := (b - a).normalized()
	var l0 := a + dir * (post_w * 0.5 + 0.06)
	var l1 := b - dir * (post_w * 0.5 + 0.06)
	var low := Vector3(0, 0.3, 0)
	var high_y := Vector3(0, top - 0.75, 0)
	var t := 0.1 if high else 0.08
	mb.mat = Tex.S_METAL
	mb.add_bar(l0 + low, l1 + low, t, t, _GATE)
	mb.add_bar(l0 + high_y, l1 + high_y, t, t, _GATE)
	mb.add_bar(l0 + (low + high_y) * 0.5, l1 + (low + high_y) * 0.5, t, t, _GATE)
	for p: Vector3 in [l0, l1, (l0 + l1) * 0.5]:
		mb.add_bar(p + low, p + high_y, t, t, _GATE.darkened(0.1))
	mb.add_bar(l0 + low, l1 + high_y, t * 0.8, t * 0.8, _GATE.darkened(0.15))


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
		_road_bridge(mb, lo, hi, thick, joins)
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


## The road on a bridge cell whose deck runs from `lo` to `hi` across.
## Matches the terrain shader: a 0.28 m curb on a 2 m cell, edge lines
## centered 0.40 m in from the cell edge, a 0.16 m center dash through the
## middle of the cell. Tarmac and paint are pieces of one surface side by
## side (never one laid on another), so nothing flickers, and it is flush
## with the painted road on the bank.
func _road_bridge(mb: MeshBuilder, lo: float, hi: float, thick: float, joins: Array[bool]) -> void:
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
	if joins[0] == joins[1]:
		cuts.append([-0.08, 0.08, 2])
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
		for _k in TREE_KEYS.size():
			lists.append([])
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
				var grow := 0.8 + r * 0.6
				if planted == ParkMap.TREE_GIANT:
					kind = GIANT_KIND
					grow = 0.92 + r * 0.2
				var basis := Basis(Vector3.UP, r * TAU * 3.0).scaled(Vector3.ONE * grow)
				var xf := Transform3D(basis, Vector3(x, terrain.height_at(x, z) - 0.1, z) - origin)
				var variant := int(Terrain._hash01(cx + 83, cz + 47) >= 0.5)
				var model_index := kind * 2 + variant
				lists[model_index].append(xf)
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
