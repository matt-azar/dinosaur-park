class_name Clutter
extends Node3D
## Ground detail: grass tufts, small flowers and stones scattered over open
## ground. Each 16x16-cell chunk is one merged mesh (one draw call), built only
## when the camera comes near and rebuilt when what's on its cells changes.
## The grass shader sways tufts in the wind and sinks them into the ground
## towards the edge of the clutter distance, so nothing pops in.

const CHUNK := 16

var map: ParkMap
var terrain: Terrain

var _chunks := {}      # Vector2i -> MeshInstance3D
var _sigs := {}        # Vector2i -> int, a signature of the chunk's cells when built
var _dirty := {}       # Vector2i -> true: terrain under it changed
var _check_t := 0.0
var _density := -1.0


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	terrain.heights_changed.connect(func(r: Rect2i) -> void:
		for cz in range(maxi(0, (r.position.y - 1) / CHUNK), mini(_count(), (r.end.y + 1) / CHUNK + 1)):
			for cx in range(maxi(0, (r.position.x - 1) / CHUNK), mini(_count(), (r.end.x + 1) / CHUNK + 1)):
				_dirty[Vector2i(cx, cz)] = true)
	var changed := func() -> void: _check_t = minf(_check_t, 0.1)
	map.paths_changed.connect(changed)
	map.trees_changed.connect(changed)


func _count() -> int:
	return ceili(float(map.n) / CHUNK)


func _process(delta: float) -> void:
	var dist := Settings.clutter_distance()
	var dens := Settings.clutter_density()
	if dens != _density:
		_density = dens
		for mi: MeshInstance3D in _chunks.values():
			mi.queue_free()
		_chunks.clear()
		_sigs.clear()
		var mat := Looks.grass()
		mat.set_shader_parameter("fade_start", dist * 0.7)
		mat.set_shader_parameter("fade_end", dist)
	if dist <= 0.0:
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = 0.5
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var reach := dist + CHUNK * Game.CELL
	var built := 0
	for cz in _count():
		for cx in _count():
			var c := Vector2i(cx, cz)
			var mid := Vector2((cx + 0.5) * CHUNK * Game.CELL, (cz + 0.5) * CHUNK * Game.CELL)
			var near := mid.distance_to(Vector2(cp.x, cp.z)) < reach
			var mi: MeshInstance3D = _chunks.get(c)
			if mi != null:
				mi.visible = near
			if not near or built >= 3:
				continue
			var sig := _signature(c)
			if mi == null or _dirty.has(c) or _sigs.get(c, -1) != sig:
				_dirty.erase(c)
				_sigs[c] = sig
				_build(c)
				built += 1
	if built >= 3:
		_check_t = 0.05


## Changes whenever a path, track, tree, building or fence-free status changes in the chunk.
func _signature(c: Vector2i) -> int:
	var h := 17
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, map.n)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, map.n)):
			var i := map.idx(x, z)
			h = (h * 31 + map.path[i] + map.track[i] * 2 + map.tree[i] * 4 + (8 if map.bld[i] != null else 0)) & 0x7fffffff
	return h


func _build(c: Vector2i) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var origin := Vector3(c.x * CHUNK * Game.CELL, 0, c.y * CHUNK * Game.CELL)
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, map.n)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, map.n)):
			var cell := Vector2i(x, z)
			var i := map.idx(x, z)
			if map.path[i] == 1 or map.track[i] == 1 or map.bld[i] != null or map.water[i] == 1:
				continue
			var h := terrain.cell_height(cell)
			if h < Game.WATER_LEVEL + 0.3:
				continue
			var steep := terrain.cell_slope(cell) > 2.4
			var count := _density * (0.5 if map.tree[i] == 1 else 1.0)
			var whole := int(count)
			if Terrain._hash01(x * 3 + 1, z * 5 + 2) < count - whole:
				whole += 1
			for k in whole:
				var r1 := Terrain._hash01(x * 13 + k * 7, z * 11 + k * 3)
				var r2 := Terrain._hash01(x * 17 + k * 5, z * 19 + k * 11)
				var r3 := Terrain._hash01(x * 23 + k, z * 29 + k * 13)
				var wx := (x + r1) * Game.CELL
				var wz := (z + r2) * Game.CELL
				var p := Vector3(wx, terrain.height_at(wx, wz), wz) - origin
				var yaw := r3 * TAU
				if steep or r3 < 0.04:
					_stone(verts, normals, colors, p, yaw, 0.18 + r1 * 0.25)
				elif r3 < 0.13 and map.tree[i] == 0:
					_flower(verts, normals, colors, p, yaw, r2)
				else:
					_tuft(verts, normals, colors, p, yaw, 0.45 + r2 * 0.45, r1)
	var mi: MeshInstance3D = _chunks.get(c)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		mi.position = origin
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = Looks.grass()
		add_child(mi)
		_chunks[c] = mi
	var mesh := mi.mesh as ArrayMesh
	mesh.clear_surfaces()
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Three blades leaning out from a point. Alpha in the colour = how much it sways.
func _tuft(v: PackedVector3Array, nr: PackedVector3Array, cl: PackedColorArray, p: Vector3, yaw: float, height: float, tint: float) -> void:
	var base := Color(0.24, 0.4, 0.15).lerp(Color(0.38, 0.5, 0.2), tint)
	var tip := base.lightened(0.25)
	for b in 3:
		var a := yaw + TAU * b / 3.0
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * 0.09
		var top := p + out * 0.22 + Vector3(0, height, 0)
		var nrm := (out + Vector3.UP).normalized()
		v.append_array([p - side, p + side, top])
		nr.append_array([nrm, nrm, nrm])
		cl.append_array([Color(base, 0.0), Color(base, 0.0), Color(tip, 1.0)])


func _flower(v: PackedVector3Array, nr: PackedVector3Array, cl: PackedColorArray, p: Vector3, yaw: float, pick: float) -> void:
	var petals: Array[Color] = [Color(0.95, 0.85, 0.25), Color(0.92, 0.92, 0.95), Color(0.85, 0.35, 0.5), Color(0.6, 0.45, 0.9)]
	var col := petals[int(pick * 4.0) % 4]
	var stem := Color(0.25, 0.42, 0.15)
	var top := p + Vector3(0, 0.45, 0)
	var s := Vector3(cos(yaw), 0, sin(yaw)) * 0.03
	v.append_array([p - s, p + s, top])
	nr.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
	cl.append_array([Color(stem, 0.0), Color(stem, 0.0), Color(stem, 1.0)])
	for k in 4:
		var a := yaw + TAU * k / 4.0
		var d0 := Vector3(cos(a), 0, sin(a)) * 0.14
		var d1 := Vector3(cos(a + PI * 0.5), 0, sin(a + PI * 0.5)) * 0.14
		v.append_array([top, top + d0 + Vector3(0, 0.03, 0), top + d1 + Vector3(0, 0.03, 0)])
		nr.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
		cl.append_array([Color(col.darkened(0.2), 1.0), Color(col, 1.0), Color(col, 1.0)])


func _stone(v: PackedVector3Array, nr: PackedVector3Array, cl: PackedColorArray, p: Vector3, yaw: float, size: float) -> void:
	var col := Color(0.52, 0.5, 0.46).lerp(Color(0.62, 0.6, 0.55), Terrain._hash01(int(p.x * 10.0), int(p.z * 10.0)))
	var top := p + Vector3(0, size * 0.7, 0)
	var ring: Array[Vector3] = []
	for k in 5:
		var a := yaw + TAU * k / 5.0
		ring.append(p + Vector3(cos(a) * size, size * 0.15, sin(a) * size * 0.8))
	for k in 5:
		var a := ring[k]
		var b := ring[(k + 1) % 5]
		var nrm := (b - a).cross(top - a).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		v.append_array([a, b, top])
		nr.append_array([nrm, nrm, nrm])
		var shade := col.darkened(0.12 * float(k % 2))
		cl.append_array([Color(shade, 0.0), Color(shade, 0.0), Color(shade, 0.0)])
