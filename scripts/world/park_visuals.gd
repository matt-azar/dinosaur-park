class_name ParkVisuals
extends Node3D
## Draws the map's fences (one merged mesh) and trees (MultiMeshes split into
## chunks so distant forest can be culled). Both are rebuilt lazily, at most
## once per frame, when the map changes.

const TREE_CHUNK := 32

var map: ParkMap
var terrain: Terrain

var _fence_mesh := ArrayMesh.new()
var _tree_meshes: Array[ArrayMesh] = []
var _tree_chunks := {}   # Vector3i(cx, cz, kind) -> MultiMeshInstance3D
var _tree_distance := 400.0
var _fence_dirty := true
var _trees_dirty := true


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	var fence_mi := MeshInstance3D.new()
	fence_mi.mesh = _fence_mesh
	add_child(fence_mi)
	_tree_meshes = [_conifer_mesh(), _cycad_mesh()]
	for tm in _tree_meshes:
		tm.surface_set_material(0, Looks.tree())
	map.fences_changed.connect(func() -> void: _fence_dirty = true)
	map.trees_changed.connect(func() -> void: _trees_dirty = true)
	terrain.heights_changed.connect(func(_r: Rect2i) -> void:
		_fence_dirty = true
		_trees_dirty = true)


## Trees further than this from the camera are not drawn.
func set_tree_distance(d: float) -> void:
	_tree_distance = d
	for mmi: MultiMeshInstance3D in _tree_chunks.values():
		mmi.visibility_range_end = d


func _process(_delta: float) -> void:
	if _fence_dirty:
		_fence_dirty = false
		_rebuild_fences()
	if _trees_dirty:
		_trees_dirty = false
		_rebuild_trees()


func _corner(v: Vector2i) -> Vector3:
	return Vector3(v.x * Game.CELL, terrain.vh(v.x, v.y), v.y * Game.CELL)


func _rebuild_fences() -> void:
	var mb := MeshBuilder.new()
	var post_col := Color(0.24, 0.26, 0.29)
	var rail_col := Color(0.6, 0.63, 0.66)
	var hurt_col := Color(0.85, 0.3, 0.15)
	var gate_col := Color(0.9, 0.7, 0.2)
	var posts := {}
	for e in map.all_fence_edges():
		var v := map.edge_vertices(e)
		var a := _corner(v[0])
		var b := _corner(v[1])
		var hp := map.edge_hp(e) / ParkMap.FENCE_HP
		var gate := map.is_gate(e)
		var rc := rail_col if hp > 0.99 else rail_col.lerp(hurt_col, 1.0 - hp)
		if gate:
			rc = gate_col
		for i in 2:
			if gate or not posts.has(v[i]):
				posts[v[i]] = true
				var p := a if i == 0 else b
				var ph := 4.4 if gate else 3.4
				mb.add_box(Transform3D(Basis(), p + Vector3(0, ph * 0.5 - 0.2, 0)), Vector3(0.28, ph, 0.28), gate_col.darkened(0.3) if gate else post_col)
		if gate:
			mb.add_beam(a + Vector3(0, 4.0, 0), b + Vector3(0, 4.0, 0), 0.2, 0.3, gate_col)
		for h: float in [0.8, 1.7, 2.6]:
			mb.add_beam(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.1, 0.14, rc)
	# Stumps where a fence was destroyed and is waiting for repair.
	for e: Vector3i in map.broken:
		var v := map.edge_vertices(e)
		for i in 2:
			mb.add_box(Transform3D(Basis(Vector3.FORWARD, 0.5), _corner(v[i]) + Vector3(0, 0.4, 0)), Vector3(0.28, 1.2, 0.28), hurt_col.darkened(0.3))
	mb.commit(_fence_mesh)


func _rebuild_trees() -> void:
	var lists := {}
	var half := TREE_CHUNK * Game.CELL * 0.5
	for i in map.n * map.n:
		if map.tree[i] == 0:
			continue
		var c := map.cell_of(i)
		var r := Terrain._hash01(c.x * 7 + 3, c.y * 13 + 5)
		var key := Vector3i(c.x / TREE_CHUNK, c.y / TREE_CHUNK, 0 if r < 0.7 else 1)
		var jx := (Terrain._hash01(c.x, c.y * 3) - 0.5) * 1.0
		var jz := (Terrain._hash01(c.x * 5, c.y) - 0.5) * 1.0
		var x := (c.x + 0.5) * Game.CELL + jx
		var z := (c.y + 0.5) * Game.CELL + jz
		var s := 0.8 + r * 0.6
		var basis := Basis(Vector3.UP, r * TAU * 3.0).scaled(Vector3.ONE * s)
		var origin := Vector3(key.x * TREE_CHUNK * Game.CELL + half, 0, key.y * TREE_CHUNK * Game.CELL + half)
		if not lists.has(key):
			lists[key] = []
		lists[key].append(Transform3D(basis, Vector3(x, terrain.height_at(x, z) - 0.1, z) - origin))
	for key: Vector3i in _tree_chunks:
		if not lists.has(key):
			(_tree_chunks[key] as MultiMeshInstance3D).multimesh.instance_count = 0
	for key: Vector3i in lists:
		var mmi: MultiMeshInstance3D = _tree_chunks.get(key)
		if mmi == null:
			mmi = MultiMeshInstance3D.new()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = _tree_meshes[key.z]
			mmi.multimesh = mm
			mmi.position = Vector3(key.x * TREE_CHUNK * Game.CELL + half, 0, key.y * TREE_CHUNK * Game.CELL + half)
			mmi.visibility_range_end = _tree_distance
			add_child(mmi)
			_tree_chunks[key] = mmi
		var list: Array = lists[key]
		mmi.multimesh.instance_count = list.size()
		for j in list.size():
			mmi.multimesh.set_instance_transform(j, list[j])


func _conifer_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.add_cylinder(Transform3D(), 0.22, 0.16, 1.8, 5, Color(0.4, 0.28, 0.18), false)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, 1.3, 0)), 1.6, 0.0, 2.8, 6, Color(0.18, 0.38, 0.2))
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, 2.8, 0)), 1.15, 0.0, 2.4, 6, Color(0.22, 0.45, 0.23))
	return mb.commit()


func _cycad_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var trunk := Color(0.45, 0.36, 0.22)
	var leaf := Color(0.32, 0.55, 0.22)
	mb.add_cylinder(Transform3D(), 0.35, 0.28, 1.6, 6, trunk, false)
	var top := Vector3(0, 1.6, 0)
	for i in 7:
		var a := TAU * i / 7.0
		var tip := top + Vector3(cos(a) * 2.0, -0.5, sin(a) * 2.0)
		var mid := top + Vector3(cos(a) * 1.0, 0.45, sin(a) * 1.0)
		mb.add_beam(top, mid, 0.5, 0.06, leaf)
		mb.add_beam(mid, tip, 0.4, 0.06, leaf.darkened(0.08))
	return mb.commit()
