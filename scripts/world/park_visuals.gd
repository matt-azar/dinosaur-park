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
## where the ground is under water (the posts go on down to the bed, `_piles`).
func _corner(v: Vector2i) -> Vector3:
	return Vector3(v.x * Game.CELL, maxf(terrain.vh(v.x, v.y), Game.WATER_LEVEL), v.y * Game.CELL)


## Posts carried down from the water surface to the bed at a corner under water.
func _pile(mb: MeshBuilder, v: Vector2i, p: Vector3, width: float, col: Color) -> void:
	var bed := terrain.vh(v.x, v.y)
	if bed < p.y - 0.05:
		mb.add_box(Transform3D(Basis(), Vector3(p.x, (bed + p.y) * 0.5 - 0.1, p.z)), Vector3(width, p.y - bed + 0.2, width), col)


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
	mb.mat = Tex.S_METAL
	var post_col := Color(0.42, 0.44, 0.47)
	var rail_col := Color(0.6, 0.63, 0.66)
	var hurt_col := Color(0.85, 0.3, 0.15)
	var gate_col := Color(0.9, 0.7, 0.2)
	var concrete := Color(0.66, 0.65, 0.62)
	var hazard := Color(0.95, 0.78, 0.15)
	var posts := {}
	for e in edges:
		var v := map.edge_vertices(e)
		var a := _corner(v[0])
		var b := _corner(v[1])
		var hp := map.edge_hp(e) / map.edge_max_hp(e)
		var gate := map.is_gate(e)
		if map.edge_kind(e) == ParkMap.FENCE_HIGH:
			_high_fence(mb, e, a, b, hp, gate, posts)
			continue
		var rc := rail_col if hp > 0.99 else rail_col.lerp(hurt_col, 1.0 - hp)
		if gate:
			rc = gate_col
		for i in 2:
			if gate or not posts.has(v[i]):
				posts[v[i]] = true
				var p := a if i == 0 else b
				var ph := 4.4 if gate else 3.4
				mb.add_box(Transform3D(Basis(), p + Vector3(0, ph * 0.5 - 0.2, 0)), Vector3(0.28, ph, 0.28), gate_col.darkened(0.3) if gate else post_col)
				_pile(mb, v[i], p, 0.28, post_col)
		if gate:
			mb.add_beam(a + Vector3(0, 4.0, 0), b + Vector3(0, 4.0, 0), 0.2, 0.3, gate_col)
		for h: float in [0.8, 1.7, 2.6]:
			mb.add_beam(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.1, 0.14, rc)
	for b in bridges:
		_bridge_cell(mb, b)
	mb.mat = Tex.S_METAL
	for e: Vector3i in stumps:
		var high := int(map.broken.get(e, 0)) == ParkMap.FENCE_HIGH
		var v := map.edge_vertices(e)
		for i in 2:
			mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.5), _corner(v[i]) + Vector3(0, 0.4, 0)), Vector3(0.44, 1.8, 0.44) if high else Vector3(0.28, 1.2, 0.28), hurt_col.darkened(0.3))
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		mi.visibility_range_end = _tree_distance
		add_child(mi)
		_fence_chunks[c] = mi
	mb.commit(mi.mesh as ArrayMesh)


## One cell of bridge: deck, side rails and piles down to the bed. Footbridges
## are timber with a hand rail; road bridges concrete with a steel barrier.
func _bridge_cell(mb: MeshBuilder, c: Vector2i) -> void:
	var b := map.bridge[map.idx_v(c)]
	var road := b & 3 == ParkMap.BRIDGE_ROAD
	var along_z := b & ParkMap.BRIDGE_ALONG_Z != 0
	var fwd := Vector3(0, 0, 1) if along_z else Vector3(1, 0, 0)
	var side := Vector3(1, 0, 0) if along_z else Vector3(0, 0, 1)
	var mid := Vector3((c.x + 0.5) * Game.CELL, 0, (c.y + 0.5) * Game.CELL)
	var half := Game.CELL * 0.5
	var p0 := mid - fwd * half
	var p1 := mid + fwd * half
	var inset := fwd * 0.01
	p0.y = map.ground_y(p0.x + inset.x, p0.z + inset.z)
	p1.y = map.ground_y(p1.x - inset.x, p1.z - inset.z)
	mid.y = map.deck[map.idx_v(c)]
	var width := Game.CELL * (1.0 if road else 0.9)
	var thick := 0.45 if road else 0.25
	var down := Vector3(0, thick * 0.5, 0)
	mb.mat = Tex.S_STONE if road else Tex.S_WOOD
	var deck_col := Color(0.62, 0.61, 0.58) if road else Color(0.55, 0.4, 0.27)
	mb.add_beam(p0 - down, mid - down, width, thick, deck_col)
	mb.add_beam(mid - down, p1 - down, width, thick, deck_col)
	# Piles at the middle of the cell, under each side, down into the lake bed.
	var pile_col := deck_col.darkened(0.25)
	for s: float in [-1.0, 1.0]:
		var foot := mid + side * s * width * 0.38
		var bed := terrain.height_at(foot.x, foot.z) - 0.3
		var top := mid.y - thick
		if top > bed:
			mb.add_box(Transform3D(Basis(), Vector3(foot.x, (top + bed) * 0.5, foot.z)), Vector3(0.35, top - bed, 0.35), pile_col)
	# Rails along both edges.
	mb.mat = Tex.S_METAL if road else Tex.S_WOOD
	var rail_col := Color(0.6, 0.63, 0.66) if road else Color(0.45, 0.32, 0.2)
	for s: float in [-1.0, 1.0]:
		var o := side * s * (width * 0.5 - 0.06)
		var heights: Array[float] = [0.5, 1.0]
		if road:
			heights = [0.45, 0.8]
		for h: float in heights:
			var up := Vector3(0, h, 0)
			mb.add_beam(p0 + o + up, mid + o + up, 0.08, 0.1 if road else 0.08, rail_col)
			mb.add_beam(mid + o + up, p1 + o + up, 0.08, 0.1 if road else 0.08, rail_col)
		var post_h := 0.9 if road else 1.05
		mb.add_box(Transform3D(Basis(), mid + o + Vector3(0, post_h * 0.5, 0)), Vector3(0.12, post_h, 0.12), rail_col.darkened(0.2))


## A high-security section: a concrete footing, tall steel posts, five heavy
## rails and a yellow hazard band. About twice the triangles of a basic one.
func _high_fence(mb: MeshBuilder, e: Vector3i, a: Vector3, b: Vector3, hp: float, gate: bool, posts: Dictionary) -> void:
	var v := map.edge_vertices(e)
	var rail := Color(0.5, 0.53, 0.56).lerp(Color(0.85, 0.3, 0.15), 1.0 - hp) if hp < 0.99 else Color(0.5, 0.53, 0.56)
	var gate_col := Color(0.9, 0.7, 0.2)
	if gate:
		rail = gate_col
	mb.mat = Tex.S_STONE
	mb.add_beam(a + Vector3(0, 0.15, 0), b + Vector3(0, 0.15, 0), 0.5, 0.7, Color(0.66, 0.65, 0.62))
	mb.mat = Tex.S_METAL
	for i in 2:
		if gate or not posts.has(v[i]):
			posts[v[i]] = true
			var p := a if i == 0 else b
			var ph := 6.4 if gate else 5.6
			mb.add_box(Transform3D(Basis(), p + Vector3(0, ph * 0.5 - 0.2, 0)), Vector3(0.42, ph, 0.42), gate_col.darkened(0.3) if gate else Color(0.33, 0.35, 0.38))
			mb.add_box(Transform3D(Basis(), p + Vector3(0, ph - 0.15, 0)), Vector3(0.56, 0.2, 0.56), Color(0.25, 0.26, 0.28))
			_pile(mb, v[i], p, 0.42, Color(0.33, 0.35, 0.38))
	if gate:
		mb.add_beam(a + Vector3(0, 6.0, 0), b + Vector3(0, 6.0, 0), 0.26, 0.36, gate_col)
	for h: float in [0.9, 1.9, 2.9, 3.9, 4.9]:
		mb.add_beam(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.14, 0.2, rail)
	mb.mat = Tex.S_STRIPE
	mb.add_beam(a + Vector3(0, 5.35, 0), b + Vector3(0, 5.35, 0), 0.16, 0.22, Color(0.95, 0.78, 0.15))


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
