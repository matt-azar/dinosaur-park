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
var _tree_frames: Array[Transform3D] = []
var _far_mesh: QuadMesh
var _rock_chunks := {}   # Vector2i -> MeshInstance3D: the chunk's rocks merged into one mesh
var _far_chunks := {}    # Vector2i -> MultiMeshInstance3D: one quad per tree, sharing the view atlas
var _tree_distance := 400.0
var _lod_distance := 180.0


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	for key: String in ["conifer_a", "conifer_b", "cycad_a", "cycad_b", "broadleaf_a", "broadleaf_b"]:
		var model := ParkArt.mesh(key)
		_tree_meshes.append(model)
		var box := model.get_aabb()
		var span := box.size.length() * 1.035
		_tree_frames.append(Transform3D(Basis.from_scale(Vector3.ONE * span), box.get_center()))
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
	for mi: MeshInstance3D in _fence_chunks.values():
		mi.visibility_range_end = d
	for mi: MeshInstance3D in _rock_chunks.values():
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
			_post(mb, v[i], a if i == 0 else b, 0.26, 3.2, true)
	if gate:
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
	# A tour track bridge is a heavier timber trestle, two cells wide.
	var trk := b & 3 == ParkMap.BRIDGE_TRACK
	var width := Game.CELL * (1.0 if road or trk else 0.9)
	var thick := 0.45 if road else (0.26 if trk else 0.14)
	var down := Vector3(0, thick * 0.5, 0)
	var pts: Array[Vector3] = [p0, mid, p1]
	# Planks run across a footbridge: turn the wood texture to suit.
	mb.swap = not along_z and not road
	mb.mat = Tex.S_CONCRETE if road else Tex.S_WOOD
	var deck_col := _CONCRETE if road else Color(0.56, 0.42, 0.29)
	var stairs := b & ParkMap.BRIDGE_OVER != 0 and map.road[map.idx_v(c)] == 0
	if stairs:
		_stairs(mb, p0, p1, side, fwd, width - 0.3)
	else:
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
		# A road bridge is several cells wide: kerbs, barriers and edge lines
		# only on its outer sides, the centre line down its middle strip.
		var sc := Vector2i(step.y, step.x)
		# (Where the bank is ragged the cell beside may be road on dry land.)
		var joins: Array[bool] = [map.is_road(c - sc), map.is_road(c + sc)]
		_road_bridge(mb, pts, side, fwd, width, thick, joins)
		# A construction joint where the deck meets the bank, so the mesh
		# road ends on a line instead of fading into the painted tarmac.
		mb.mat = Tex.S_PLAIN
		for s: int in [-1, 1]:
			if not map.is_bridge(c + step * s):
				var end := p0 if s < 0 else p1
				var across := side * (width * 0.5 - 0.28)
				mb.add_bar(end - across + Vector3(0, 0.015, 0), end + across + Vector3(0, 0.015, 0), 0.08, 0.02, Color(0.1, 0.1, 0.11))
	else:
		var over := b & ParkMap.BRIDGE_OVER != 0
		var sc := Vector2i(step.y, step.x)
		var joins: Array[bool] = [trk and map.is_track(c - sc), trk and map.is_track(c + sc)]
		_foot_bridge(mb, pts, side, width, thick, over, over and map.road[map.idx_v(c)] == 1, joins)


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


func _road_bridge(mb: MeshBuilder, pts: Array[Vector3], side: Vector3, fwd: Vector3, width: float, thick: float, joins: Array[bool]) -> void:
	var mid := pts[1]
	# Matches the terrain shader: a 0.28 m kerb on a 2 m cell, edge lines
	# centred 0.40 m in from the cell edge, a 0.16 m centre dash through the
	# middle of the cell. The tarmac bar is 0.04 m thick with its top flush
	# with the deck, so the painted road and the deck meet at one height.
	var kerb_w := 0.28
	var half := width * 0.5
	var lo := -half + (0.0 if joins[0] else kerb_w)
	var hi := half - (0.0 if joins[1] else kerb_w)
	var tarmac_w := hi - lo
	var top := Vector3(0, -0.02, 0)
	var off := side * ((lo + hi) * 0.5)
	mb.mat = Tex.S_STONE
	for k in 2:
		mb.add_bar(pts[k] + top + off, pts[k + 1] + top + off, tarmac_w, 0.04, Color(0.28, 0.28, 0.29))
	mb.mat = Tex.S_PLAIN
	var line_y := top + Vector3(0, 0.016, 0)
	var edge_at := half - 0.40
	var white := Color(0.84, 0.82, 0.76)
	for s: float in [-1.0, 1.0]:
		if joins[0 if s < 0.0 else 1]:
			continue
		var o := side * s * edge_at
		for k in 2:
			mb.add_bar(pts[k] + o + line_y, pts[k + 1] + o + line_y, 0.12, 0.012, white)
	if joins[0] == joins[1]:
		var paint := Color(0.93, 0.78, 0.28)
		mb.add_bar(pts[0].lerp(pts[1], 0.44) + line_y, pts[1] + line_y, 0.16, 0.012, paint)
		mb.add_bar(pts[1] + line_y, pts[1].lerp(pts[2], 0.56) + line_y, 0.16, 0.012, paint)
	for s: float in [-1.0, 1.0]:
		if joins[0 if s < 0.0 else 1]:
			continue
		var o := side * s * (half - kerb_w * 0.5)
		mb.mat = Tex.S_CONCRETE
		for k in 2:
			mb.add_bar(pts[k] + o + Vector3(0, 0.05, 0), pts[k + 1] + o + Vector3(0, 0.05, 0), kerb_w, 0.14, _CONCRETE.lightened(0.12))
		# Steel barrier: a post at each end of the cell, a deep rail and a top rail.
		var ob := side * s * (half - 0.08)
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


## `over`: a footbridge over a road, on dry land (no weed on its posts);
## `span`: a cell of it above the road (no posts: deep arched girders carry it).
## `joins`: the sides (-, +) another strip of the same bridge lies on (a
## track bridge): no rail or posts there.
func _foot_bridge(mb: MeshBuilder, pts: Array[Vector3], side: Vector3, width: float, thick: float, over := false, span := false, joins: Array[bool] = [false, false]) -> void:
	var mid := pts[1]
	var wood := Color(0.45, 0.32, 0.2)
	mb.mat = Tex.S_WOOD
	for s: float in [-1.0, 1.0]:
		if joins[0 if s < 0.0 else 1]:
			continue
		var o := side * s * (width * 0.5 - 0.12)
		# A stringer under each edge of the deck.
		var deep := 0.42 if over else 0.24
		for k in 2:
			mb.add_bar(pts[k] + o - Vector3(0, thick + deep * 0.5, 0), pts[k + 1] + o - Vector3(0, thick + deep * 0.5, 0), 0.14 if over else 0.12, deep, wood.darkened(0.2))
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
	if top <= bed or span or (over and top - bed < 0.9):
		return
	var feet: Array[Vector3] = []
	for s: float in [-1.0, 1.0]:
		if joins[0 if s < 0.0 else 1]:
			continue
		var foot := mid + side * s * (width * 0.5 - 0.12)
		feet.append(Vector3(foot.x, bed, foot.z))
		mb.mat = Tex.S_WOOD
		mb.add_cylinder(Transform3D(Basis(), Vector3(foot.x, bed, foot.z)), 0.16, 0.14, top - bed, 6, wood.darkened(0.25), false)
		if not over:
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
		var lists: Array = [[], [], [], [], [], []]
		var all: Array = []
		var variants := PackedByteArray()
		var chunk_bounds := AABB()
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
		far.custom_aabb = chunk_bounds
		far.visible = not all.is_empty()
		far.multimesh.instance_count = all.size()
		for j in all.size():
			far.multimesh.set_instance_transform(j, all[j])
			far.multimesh.set_instance_color(j, Color.WHITE)
			far.multimesh.set_instance_custom_data(j, Color(float(variants[j]) / 5.0, 0, 0, 1))
