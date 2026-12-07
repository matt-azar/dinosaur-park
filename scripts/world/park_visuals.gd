class_name ParkVisuals
extends Node3D
## Draws the map's fences and trees (three kinds, as MultiMeshes) in square
## chunks of ParkMap.VIS_CHUNK cells, so distant ones are culled and a change
## only rebuilds the chunks the map marked dirty. Rebuilt at most once a frame.

const CHUNK := ParkMap.VIS_CHUNK

var map: ParkMap
var terrain: Terrain

var _fence_chunks := {}  # Vector2i -> MeshInstance3D
var _tree_meshes: Array[ArrayMesh] = []
var _tree_chunks := {}   # Vector3i(cx, cz, kind) -> MultiMeshInstance3D
var _far_mesh: ArrayMesh
var _far_chunks := {}    # Vector2i -> MultiMeshInstance3D: every kind, as simple shapes
var _tree_distance := 400.0
var _lod_distance := 180.0


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	_tree_meshes = [_conifer_mesh(), _cycad_mesh(), _broadleaf_mesh()]
	for tm in _tree_meshes:
		tm.surface_set_material(0, Looks.tree())
	_far_mesh = _far_tree_mesh()
	_far_mesh.surface_set_material(0, Looks.tree_far())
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
	for mi: MeshInstance3D in _fence_chunks.values():
		mi.visibility_range_end = d


func _process(_delta: float) -> void:
	if map.fence_dirty_all or not map.fence_dirty.is_empty():
		_rebuild_fences()
	if map.tree_dirty_all or not map.tree_dirty.is_empty():
		_rebuild_trees()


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


const _TIMBER := Color(0.55, 0.42, 0.29)
const _RAIL := Color(0.66, 0.68, 0.7)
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
func _post(mb: MeshBuilder, v: Vector2i, p: Vector3, width: float, height: float, col: Color, timber: bool) -> void:
	_pier(mb, v, p, width)
	if p.y <= Game.WATER_LEVEL + 0.01 and terrain.vh(v.x, v.y) < p.y - 0.05:
		p.y += 0.15
	else:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), p + Vector3(0, 0.04, 0)), Vector3(width + 0.16, 0.28, width + 0.16), _CONCRETE, MeshBuilder.NO_BOTTOM)
	mb.mat = Tex.S_WOOD if timber else Tex.S_METAL
	mb.add_box(Transform3D(Basis(), p + Vector3(0, height * 0.5, 0)), Vector3(width, height, width), col, MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	mb.mat = Tex.S_METAL
	mb.add_box(Transform3D(Basis(), p + Vector3(0, height + 0.05, 0)), Vector3(width + 0.07, 0.1, width + 0.07), _DARK, MeshBuilder.NO_BOTTOM)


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
		return
	var mb := MeshBuilder.new()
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
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		mi.visibility_range_end = _tree_distance
		add_child(mi)
		_fence_chunks[c] = mi
	mb.commit(mi.mesh as ArrayMesh)


## An ordinary section: stained timber posts on concrete feet (piers in
## water), three galvanised rails and two wires between them. A rail
## reddens as the section is damaged.
func _basic_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	for i in 2:
		if not posts.has(v[i]):
			posts[v[i]] = true
			_post(mb, v[i], a if i == 0 else b, 0.26, 3.2, _TIMBER, true)
	if gate:
		_gate(mb, a, b, 3.2, 0.26, false)
		return
	var hurt := 1.0 - hp if hp < 0.99 else 0.0
	mb.mat = Tex.S_METAL
	for h: float in [0.75, 1.65, 2.55]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.08, 0.13, _RAIL.lerp(_HURT, hurt))
	mb.mat = Tex.S_PLAIN
	for h: float in [1.2, 2.1]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.03, 0.03, _WIRE.lerp(_HURT, hurt))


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
			_post(mb, v[i], a if i == 0 else b, 0.4, 5.9, _STEEL, false)
	if gate:
		_gate(mb, a, b, 5.9, 0.4, true)
		return
	var rail := Color(0.5, 0.53, 0.56).lerp(_HURT, hurt)
	mb.mat = Tex.S_METAL
	for h: float in [1.0, 1.95, 2.9, 3.85, 4.8]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.14, 0.2, rail)
	_hazard_band(mb, a, b, 5.3, 0.16, 0.26)
	mb.mat = Tex.S_PLAIN
	for h: float in [5.62, 5.86]:
		var up := Vector3(0, h, 0)
		mb.add_bar(a + up, b + up, 0.035, 0.035, _WIRE.lerp(_HURT, hurt))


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
## a cross-brace. Road bridges are concrete: a slab with a tarmac top, kerbs,
## the centre line, a steel barrier, and a pier under each cell.
func _bridge_cell(mb: MeshBuilder, c: Vector2i) -> void:
	var b := map.bridge[map.idx_v(c)]
	var road := b & 3 == ParkMap.BRIDGE_ROAD
	var along_z := b & ParkMap.BRIDGE_ALONG_Z != 0
	var fwd := Vector3(0, 0, 1) if along_z else Vector3(1, 0, 0)
	var side := Vector3(1, 0, 0) if along_z else Vector3(0, 0, 1)
	var step := Vector2i(0, 1) if along_z else Vector2i(1, 0)
	var mid := Vector3((c.x + 0.5) * Game.CELL, 0, (c.y + 0.5) * Game.CELL)
	var half := Game.CELL * 0.5
	var p0 := mid - fwd * half
	var p1 := mid + fwd * half
	var inset := fwd * 0.01
	p0.y = map.ground_y(p0.x + inset.x, p0.z + inset.z)
	p1.y = map.ground_y(p1.x - inset.x, p1.z - inset.z)
	mid.y = map.deck[map.idx_v(c)]
	var width := Game.CELL * (1.0 if road else 0.9)
	var thick := 0.45 if road else 0.14
	var down := Vector3(0, thick * 0.5, 0)
	var pts: Array[Vector3] = [p0, mid, p1]
	# Planks run across a footbridge: turn the wood texture to suit.
	mb.swap = not along_z and not road
	mb.mat = Tex.S_CONCRETE if road else Tex.S_WOOD
	var deck_col := _CONCRETE if road else Color(0.56, 0.42, 0.29)
	for k in 2:
		mb.add_beam(pts[k] - down, pts[k + 1] - down, width, thick, deck_col)
	mb.swap = false
	# Abutments where the bridge meets the bank.
	for s: int in [-1, 1]:
		if not map.is_bridge(c + step * s):
			var end := p0 if s < 0 else p1
			var bed := terrain.height_at(end.x, end.z) - 0.6
			mb.mat = Tex.S_STONE
			mb.add_box(Transform3D(Basis(), Vector3(end.x, (end.y - thick + bed) * 0.5, end.z) - fwd * s * 0.1), (side * (width + 0.4) + fwd * 0.5).abs() + Vector3(0, end.y - thick - bed, 0), Color(0.55, 0.54, 0.5), MeshBuilder.NO_BOTTOM)
	if road:
		_road_bridge(mb, pts, side, fwd, width, thick)
	else:
		_foot_bridge(mb, pts, side, width, thick)


func _road_bridge(mb: MeshBuilder, pts: Array[Vector3], side: Vector3, fwd: Vector3, width: float, thick: float) -> void:
	var mid := pts[1]
	var lift := Vector3(0, 0.012, 0)
	# Tarmac between the kerbs, and the dashed centre line.
	mb.mat = Tex.S_STONE
	for k in 2:
		mb.add_bar(pts[k] - Vector3(0, 0.02, 0) + lift, pts[k + 1] - Vector3(0, 0.02, 0) + lift, width - 0.5, 0.04, Color(0.27, 0.27, 0.28))
	mb.mat = Tex.S_PLAIN
	var paint := Color(0.9, 0.78, 0.35)
	mb.add_bar(pts[0].lerp(pts[1], 0.0) + lift * 2.0, pts[0].lerp(pts[1], 0.5) + lift * 2.0, 0.08, 0.02, paint)
	mb.add_bar(pts[1].lerp(pts[2], 0.5) + lift * 2.0, pts[2] + lift * 2.0, 0.08, 0.02, paint)
	for s: float in [-1.0, 1.0]:
		var o := side * s * (width * 0.5 - 0.15)
		mb.mat = Tex.S_CONCRETE
		for k in 2:
			mb.add_bar(pts[k] + o + Vector3(0, 0.07, 0), pts[k + 1] + o + Vector3(0, 0.07, 0), 0.3, 0.18, _CONCRETE.lightened(0.05))
		# Steel barrier: a post at each end of the cell, a deep rail and a top rail.
		var ob := side * s * (width * 0.5 - 0.1)
		mb.mat = Tex.S_METAL
		for k in 2:
			mb.add_bar(pts[k] + ob + Vector3(0, 0.55, 0), pts[k + 1] + ob + Vector3(0, 0.55, 0), 0.05, 0.3, Color(0.68, 0.7, 0.72))
			mb.add_bar(pts[k] + ob + Vector3(0, 0.9, 0), pts[k + 1] + ob + Vector3(0, 0.9, 0), 0.07, 0.07, Color(0.6, 0.62, 0.64))
		mb.add_box(Transform3D(Basis(), pts[0] + ob - side * s * 0.05 + Vector3(0, 0.5, 0)), Vector3(0.1, 0.84, 0.1), _STEEL, MeshBuilder.NO_BOTTOM)
	# A pier: a cross-head under the deck on a column down to the bed.
	var bed := terrain.height_at(mid.x, mid.z) - 0.3
	var under := mid.y - thick
	if under > bed:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), Vector3(mid.x, under - 0.2, mid.z)), (side * (width - 0.2) + fwd * 0.6).abs() + Vector3(0, 0.4, 0), _CONCRETE.darkened(0.08), MeshBuilder.NO_TOP)
		if under - 0.4 > bed:
			mb.add_box(Transform3D(Basis(), Vector3(mid.x, (under - 0.4 + bed) * 0.5, mid.z)), (side * 1.0 + fwd * 0.5).abs() + Vector3(0, under - 0.4 - bed, 0), _CONCRETE.darkened(0.15), MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)
			mb.mat = Tex.S_PLAIN
			mb.add_box(Transform3D(Basis(), Vector3(mid.x, Game.WATER_LEVEL - 0.1, mid.z)), (side * 1.04 + fwd * 0.54).abs() + Vector3(0, 0.3, 0), _WEED, MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)


func _foot_bridge(mb: MeshBuilder, pts: Array[Vector3], side: Vector3, width: float, thick: float) -> void:
	var mid := pts[1]
	var wood := Color(0.45, 0.32, 0.2)
	mb.mat = Tex.S_WOOD
	for s: float in [-1.0, 1.0]:
		var o := side * s * (width * 0.5 - 0.12)
		# A stringer under each edge of the deck.
		for k in 2:
			mb.add_bar(pts[k] + o - Vector3(0, thick + 0.12, 0), pts[k + 1] + o - Vector3(0, thick + 0.12, 0), 0.12, 0.24, wood.darkened(0.2))
		# Handrail: posts at the cell's end and middle, a top rail with a
		# flat cap and a mid rail.
		var oh := side * s * (width * 0.5 - 0.05)
		for k in 2:
			mb.add_bar(pts[k] + oh + Vector3(0, 1.0, 0), pts[k + 1] + oh + Vector3(0, 1.0, 0), 0.12, 0.06, wood.lightened(0.08))
			mb.add_bar(pts[k] + oh + Vector3(0, 0.5, 0), pts[k + 1] + oh + Vector3(0, 0.5, 0), 0.05, 0.08, wood)
		for k in 2:
			mb.add_box(Transform3D(Basis(), pts[k] + oh + Vector3(0, 0.48, 0)), Vector3(0.1, 0.96, 0.1), wood.darkened(0.12), MeshBuilder.NO_BOTTOM | MeshBuilder.NO_TOP)
	# Round piles under both edges at the middle of the cell, braced across.
	var bed := terrain.height_at(mid.x, mid.z) - 0.3
	var top := mid.y - thick - 0.24
	if top <= bed:
		return
	var feet: Array[Vector3] = []
	for s: float in [-1.0, 1.0]:
		var foot := mid + side * s * (width * 0.5 - 0.12)
		feet.append(Vector3(foot.x, bed, foot.z))
		mb.mat = Tex.S_WOOD
		mb.add_cylinder(Transform3D(Basis(), Vector3(foot.x, bed, foot.z)), 0.16, 0.14, top - bed, 6, wood.darkened(0.25), false)
		mb.mat = Tex.S_PLAIN
		mb.add_cylinder(Transform3D(Basis(), Vector3(foot.x, Game.WATER_LEVEL - 0.25, foot.z)), 0.175, 0.175, 0.3, 6, _WEED, false)
	mb.mat = Tex.S_WOOD
	mb.add_bar(Vector3(feet[0].x, top - 0.05, feet[0].z), Vector3(feet[1].x, top - 0.05, feet[1].z), 0.12, 0.18, wood.darkened(0.2))
	if top - bed > 1.2:
		mb.add_bar(Vector3(feet[0].x, bed + 0.4, feet[0].z), Vector3(feet[1].x, top - 0.2, feet[1].z), 0.08, 0.1, wood.darkened(0.3))


func _rebuild_trees() -> void:
	var todo: Array = _all_chunks() if map.tree_dirty_all else map.tree_dirty.keys()
	map.tree_dirty_all = false
	map.tree_dirty.clear()
	var half := CHUNK * Game.CELL * 0.5
	var n := map.n
	for c: Vector2i in todo:
		var origin := Vector3(c.x * CHUNK * Game.CELL + half, 0, c.y * CHUNK * Game.CELL + half)
		var lists: Array = [[], [], []]
		var all: Array = []
		var all_kinds := PackedByteArray()
		for cz in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, n)):
			for cx in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, n)):
				if map.tree[cz * n + cx] == 0:
					continue
				var r := Terrain._hash01(cx * 7 + 3, cz * 13 + 5)
				# Trees of a kind grow in stands: the mix shifts from place to place.
				var stand := Terrain._hash01(cx / 9 + 11, cz / 9 + 5)
				var kind := 0
				if r > 0.82:
					kind = 1
				elif Terrain._hash01(cx * 3 + 1, cz * 7 + 2) < 0.15 + 0.6 * stand:
					kind = 2
				var x := (cx + 0.5) * Game.CELL + Terrain._hash01(cx, cz * 3) - 0.5
				var z := (cz + 0.5) * Game.CELL + Terrain._hash01(cx * 5, cz) - 0.5
				var basis := Basis(Vector3.UP, r * TAU * 3.0).scaled(Vector3.ONE * (0.8 + r * 0.6))
				var xf := Transform3D(basis, Vector3(x, terrain.height_at(x, z) - 0.1, z) - origin)
				lists[kind].append(xf)
				all.append(xf)
				all_kinds.append(kind)
		for kind in 3:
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
			# (Without instance colours the Compatibility renderer hands the shader
			# the custom data as the colour, which blacks the trees out.)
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
		far.visible = not all.is_empty()
		far.multimesh.instance_count = all.size()
		for j in all.size():
			far.multimesh.set_instance_transform(j, all[j])
			far.multimesh.set_instance_color(j, Color.WHITE)
			far.multimesh.set_instance_custom_data(j, Color(all_kinds[j], 0, 0, 0))


# --- Tree models ---------------------------------------------------------------
# Trunks are smooth tubes of bark; foliage is cut-out cards from Tex.foliage.
# A vertex colour is a tint (0.5 = as painted) and its alpha picks the texture.

class TreeBuilder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	## Which kind of tree the triangles added next belong to (far-away mesh only).
	var kind := 0.0

	static func tint(k: float, layer: int, warm := 0.0) -> Color:
		return Color(0.5 * k + warm, 0.5 * k, 0.5 * k - warm, layer / 8.0)

	func tri(p: Array[Vector3], nr: Array[Vector3], uv: Array[Vector2], col: Color) -> void:
		verts.append_array(p)
		normals.append_array(nr)
		uvs.append_array(uv)
		colors.append_array([col, col, col])
		var k := Vector2(kind, 0)
		uv2s.append_array([k, k, k])

	## A quad a-b-c-d (a, b along the bottom edge of the texture; c, d the top).
	func card(a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, col: Color, uv := Rect2(0, 0, 1, 1)) -> void:
		var u0 := uv.position.x
		var u1 := uv.end.x
		var v0 := uv.position.y
		var v1 := uv.end.y
		tri([a, b, c], [na, nb, nc], [Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0)], col)
		tri([a, c, d], [na, nc, nd], [Vector2(u0, v1), Vector2(u1, v0), Vector2(u0, v0)], col)

	## A bark tube through `points` with a radius at each.
	func trunk(points: Array[Vector3], radii: Array[float], segs: int, shade: float) -> void:
		var col := tint(shade, Tex.F_BARK)
		var length := 0.0
		for i in points.size() - 1:
			var p0 := points[i]
			var p1 := points[i + 1]
			var l1 := length + p0.distance_to(p1)
			for j in segs:
				var a0 := TAU * j / segs
				var a1 := TAU * (j + 1) / segs
				var d0 := Vector3(cos(a0), 0, sin(a0))
				var d1 := Vector3(cos(a1), 0, sin(a1))
				var u0 := float(j) / segs * 2.0
				var u1 := float(j + 1) / segs * 2.0
				tri([p0 + d0 * radii[i], p1 + d1 * radii[i + 1], p0 + d1 * radii[i]], [d0, d1, d1],
					[Vector2(u0, length * 0.5), Vector2(u1, l1 * 0.5), Vector2(u1, length * 0.5)], col)
				tri([p0 + d0 * radii[i], p1 + d0 * radii[i + 1], p1 + d1 * radii[i + 1]], [d0, d0, d1],
					[Vector2(u0, length * 0.5), Vector2(u0, l1 * 0.5), Vector2(u1, l1 * 0.5)], col)
			length = l1

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


## A fir: tiers of drooping boughs, each a cone of needles with a ragged hem.
func _conifer_mesh() -> ArrayMesh:
	var tb := TreeBuilder.new()
	tb.trunk([Vector3(0, -0.2, 0), Vector3(0, 2.2, 0), Vector3(0, 4.6, 0)], [0.26, 0.17, 0.05], 6, 0.9)
	var tiers := [[0.9, 3.1, 1.95], [1.9, 4.0, 1.6], [2.9, 4.8, 1.25], [3.8, 5.5, 0.9], [4.6, 6.2, 0.55]]
	var segs := 8
	for t in tiers.size():
		var y0: float = tiers[t][0]
		var y1: float = tiers[t][1]
		var r: float = tiers[t][2]
		var tip := Vector3(0, y1, 0)
		var col := TreeBuilder.tint(0.8 + 0.1 * t, Tex.F_NEEDLES)
		for j in segs:
			var a0 := TAU * (j + t * 0.37) / segs
			var a1 := TAU * (j + 1 + t * 0.37) / segs
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var n0 := (d0 + Vector3(0, 0.75, 0)).normalized()
			var n1 := (d1 + Vector3(0, 0.75, 0)).normalized()
			var u0 := float(j) / segs * 2.0
			var u1 := float(j + 1) / segs * 2.0
			tb.tri([d0 * r + Vector3(0, y0, 0), d1 * r + Vector3(0, y0, 0), tip], [n0, n1, (n0 + n1).normalized()],
				[Vector2(u0, 1), Vector2(u1, 1), Vector2((u0 + u1) * 0.5, 0)], col)
	return tb.commit()


## A cycad: a stout trunk under a crown of arching, feathery fronds.
func _cycad_mesh() -> ArrayMesh:
	var tb := TreeBuilder.new()
	tb.trunk([Vector3(0, -0.2, 0), Vector3(0, 0.9, 0), Vector3(0, 1.8, 0)], [0.4, 0.34, 0.24], 7, 1.0)
	var top := Vector3(0, 1.7, 0)
	for ring in 2:
		var count := 9 if ring == 0 else 6
		var reach := 2.4 if ring == 0 else 1.7
		var rise := 0.5 if ring == 0 else 1.3
		var droop := 1.3 if ring == 0 else 0.5
		var col := TreeBuilder.tint(0.78 + 0.14 * ring, Tex.F_FROND)
		for i in count:
			var a := TAU * (i + ring * 0.5) / count
			var out := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-out.z, 0, out.x) * 0.55
			# The frond arcs up and out, then droops: three bends along its length.
			var prev := top
			var prev_n := (Vector3.UP - out * 0.5).normalized()
			for k in 3:
				var t := (k + 1) / 3.0
				var p := top + out * reach * t + Vector3(0, rise * sin(t * PI * 0.8) * 1.6 - droop * t * t, 0)
				var nr := ((p - prev).cross(side)).normalized()
				if nr.y < 0.0:
					nr = -nr
				var w0 := 1.0 if k > 0 else 0.5
				var w1 := 1.0 if k < 2 else 0.6
				tb.card(prev - side * w0, prev + side * w0, p + side * w1, p - side * w1, prev_n, prev_n, nr, nr, col,
					Rect2(0, 1.0 - t, 1, 1.0 / 3.0))
				prev = p
				prev_n = nr
	return tb.commit()


## A broadleaf tree: a leaning trunk and a crown of overlapping leaf clumps,
## lit as one round mass.
func _broadleaf_mesh() -> ArrayMesh:
	var tb := TreeBuilder.new()
	tb.trunk([Vector3(0, -0.2, 0), Vector3(0.08, 1.4, 0.05), Vector3(0.22, 2.8, 0.1), Vector3(0.3, 4.0, 0.12)], [0.3, 0.22, 0.16, 0.06], 6, 0.85)
	var centre := Vector3(0.25, 4.1, 0.1)
	# Clumps as [offset, half-width axis, half-height axis, brightness]: one
	# on top facing the sky, four leaning out like an umbrella, one underneath
	# and two upright through the middle, so the crown has depth from any side.
	var clumps := [
		[Vector3(0, 1.0, 0), Vector3(1.5, 0, 0.2), Vector3(-0.2, 0.1, 1.5), 1.14],
		[Vector3(0, -0.7, 0), Vector3(1.9, 0, 0), Vector3(0, -0.1, 1.9), 0.74],
		[Vector3(0, 0.1, 0), Vector3(2.1, 0, 0.4), Vector3(0, 1.6, 0), 0.9],
		[Vector3(0, 0.1, 0), Vector3(-0.4, 0, 2.1), Vector3(0, 1.6, 0), 0.9],
	]
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x)
		clumps.append([out * 0.95 + Vector3(0, 0.15, 0), side * 1.65, (Vector3.UP * 0.75 - out * 0.66) * 1.6, 0.92 + 0.07 * k])
	for cl: Array in clumps:
		var mid: Vector3 = centre + (cl[0] as Vector3)
		var ax: Vector3 = cl[1]
		var ay: Vector3 = cl[2]
		var pts: Array[Vector3] = [mid - ax - ay, mid + ax - ay, mid + ax + ay, mid - ax + ay]
		var nr: Array[Vector3] = []
		for p in pts:
			nr.append((p - centre + Vector3(0, 1.2, 0)).normalized())
		tb.card(pts[0], pts[1], pts[2], pts[3], nr[0], nr[1], nr[2], nr[3], TreeBuilder.tint(float(cl[3]), Tex.F_LEAVES, 0.02))
	return tb.commit()


## The far-away mesh: one simple tree of each kind (about ten triangles each),
## tagged by kind so the shader draws the right one per instance.
func _far_tree_mesh() -> ArrayMesh:
	var tb := TreeBuilder.new()
	# Fir: two cones of needles.
	tb.kind = 0.0
	var tiers := [[0.5, 4.3, 1.95], [2.7, 6.2, 1.2]]
	for t in tiers.size():
		var y0: float = tiers[t][0]
		var r: float = tiers[t][2]
		var tip := Vector3(0, float(tiers[t][1]), 0)
		var col := TreeBuilder.tint(0.82 + 0.14 * t, Tex.F_NEEDLES)
		for j in 4:
			var a0 := TAU * (j + t * 0.5) / 4.0
			var a1 := TAU * (j + 1 + t * 0.5) / 4.0
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var n0 := (d0 + Vector3(0, 0.75, 0)).normalized()
			var n1 := (d1 + Vector3(0, 0.75, 0)).normalized()
			tb.tri([d0 * r + Vector3(0, y0, 0), d1 * r + Vector3(0, y0, 0), tip], [n0, n1, (n0 + n1).normalized()],
				[Vector2(j * 0.5, 1), Vector2(j * 0.5 + 0.5, 1), Vector2(j * 0.5 + 0.25, 0)], col)
	# Cycad: a short trunk and five fronds, one card each.
	tb.kind = 1.0
	tb.trunk([Vector3(0, -0.2, 0), Vector3(0, 1.8, 0)], [0.4, 0.26], 3, 1.0)
	var top := Vector3(0, 1.7, 0)
	for i in 5:
		var a := TAU * i / 5.0
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * 0.6
		var end := top + out * 2.3 + Vector3(0, 0.25, 0)
		var nr := (Vector3.UP + out * 0.4).normalized()
		tb.card(top - side * 0.5, top + side * 0.5, end + side, end - side, nr, nr, nr, nr, TreeBuilder.tint(0.86, Tex.F_FROND))
	# Broadleaf: a trunk, two upright leaf cards crossed and one on top.
	tb.kind = 2.0
	tb.trunk([Vector3(0, -0.2, 0), Vector3(0.3, 4.0, 0.12)], [0.3, 0.1], 3, 0.85)
	var centre := Vector3(0.25, 4.1, 0.1)
	var clumps := [
		[Vector3(0, 1.0, 0), Vector3(1.6, 0, 0.2), Vector3(-0.2, 0.1, 1.6), 1.14],
		[Vector3(0, 0.1, 0), Vector3(2.1, 0, 0.4), Vector3(0, 1.6, 0), 0.9],
		[Vector3(0, 0.1, 0), Vector3(-0.4, 0, 2.1), Vector3(0, 1.6, 0), 0.9],
	]
	for cl: Array in clumps:
		var mid: Vector3 = centre + (cl[0] as Vector3)
		var ax: Vector3 = cl[1]
		var ay: Vector3 = cl[2]
		var pts: Array[Vector3] = [mid - ax - ay, mid + ax - ay, mid + ax + ay, mid - ax + ay]
		var nr: Array[Vector3] = []
		for p in pts:
			nr.append((p - centre + Vector3(0, 1.2, 0)).normalized())
		tb.card(pts[0], pts[1], pts[2], pts[3], nr[0], nr[1], nr[2], nr[3], TreeBuilder.tint(float(cl[3]), Tex.F_LEAVES, 0.02))
	return tb.commit()
