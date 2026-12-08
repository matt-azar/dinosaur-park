class_name Clutter
extends Node3D
## Ground detail: ferns, shrubs, grass blades, flowers and three textured rock meshes
## scattered over open ground. Each 16x16-cell chunk is one merged mesh (one draw call), built only
## when the camera comes near and rebuilt when what's on its cells changes.
## The grass shader sways tufts in the wind and sinks them into the ground
## towards the edge of the clutter distance, so nothing pops in.

const CHUNK := 16
enum Plant { FERN, SHRUB, GRASS, FLOWERS, FINE_GRASS = 7 }
enum Rock { RIVER, BASALT, SANDSTONE }
var _rocks: Array[Array] = []

var map: ParkMap
var terrain: Terrain

var _chunks := {}      # Vector2i -> MeshInstance3D
var _sigs := {}        # Vector2i -> int, a signature of the chunk's cells when built
var _dirty := {}       # Vector2i -> true: terrain under it changed
var _check_t := 0.0
var _density := -1.0
# The chunk being built.
var _v: PackedVector3Array
var _n: PackedVector3Array
var _c: PackedColorArray
var _uv: PackedVector2Array
var _indices: PackedInt32Array


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	var rock_mesh := load("res://assets/environment/ground_rocks.res") as ArrayMesh
	for surface in rock_mesh.get_surface_count():
		_rocks.append(rock_mesh.surface_get_arrays(surface))
	terrain.heights_changed.connect(func(r: Rect2i) -> void:
		for cz in range(maxi(0, (r.position.y - 1) / CHUNK), mini(_count(), (r.end.y + 1) / CHUNK + 1)):
			for cx in range(maxi(0, (r.position.x - 1) / CHUNK), mini(_count(), (r.end.x + 1) / CHUNK + 1)):
				_dirty[Vector2i(cx, cz)] = true)
	var changed := func() -> void: _check_t = minf(_check_t, 0.1)
	map.paths_changed.connect(changed)
	map.roads_changed.connect(changed)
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


## Tracks changes in vegetation, ground access and landscaping inside this chunk.
func _signature(c: Vector2i) -> int:
	var h := 17
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, map.n)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, map.n)):
			var i := map.idx(x, z)
			h = (h * 31 + map.path[i] + map.track[i] * 2 + map.tree[i] * 4 + (8 if map.bld[i] != null else 0) + map.road[i] * 16 + map.bridge[i] * 32 + map.water[i] * 128) & 0x7fffffff
	h = (h * 31 + _grass_signature(c)) & 0x7fffffff
	return h


# --- Grass length (landscapers) ------------------------------------------------
# Grounds keeps how long the grass has grown on each 4 x 4 block. Tufts on a
# freshly cut block are short and sparse, and grow taller and denser over the
# days until a landscaper mows them again; a garden nobody tends gets weeds.
# Chunks are rebuilt when a block's stage (or a garden's state) changes.

## The stages of the chunk's grass blocks and gardens, hashed.
func _grass_signature(c: Vector2i) -> int:
	if Game.staff == null:
		return 0
	var g := Game.staff.grounds
	var h := 7
	var b0 := c * (CHUNK / Grounds.BLOCK)
	for bz in range(b0.y, mini(b0.y + CHUNK / Grounds.BLOCK, g.n)):
		for bx in range(b0.x, mini(b0.x + CHUNK / Grounds.BLOCK, g.n)):
			h = h * 5 + g.stage(bz * g.n + bx)
	for gb in _gardens(c):
		h = h * 3 + (1 if g.care(gb) < 0.35 else 0)
	return h & 0x7fffffff


## How tall (and how many) tufts grow on a cell: 0.45 just cut .. 1.15 long.
func _grass_scale(x: int, z: int) -> float:
	if Game.staff == null:
		return 1.0
	var g := Game.staff.grounds
	var stage := float(g.stage(g.block_of(Vector2i(x, z)))) / float(Grounds.STAGES - 1)
	return lerpf(0.45, 1.15, stage)


## Gardens with a cell in chunk `c`.
func _gardens(c: Vector2i) -> Array[Building]:
	var out: Array[Building] = []
	var r := Rect2i(c * CHUNK, Vector2i(CHUNK, CHUNK))
	for b in Game.buildings:
		if b.data.get("kind", "") == "decor" and r.has_point(b.origin):
			out.append(b)
	return out


## Tall weeds round the edge of a neglected garden.
func _weeds(c: Vector2i, origin: Vector3) -> void:
	if Game.staff == null:
		return
	for b in _gardens(c):
		if Game.staff.grounds.care(b) >= 0.35:
			continue
		for cell in b.cells():
			for j in 3:
				var r1 := Terrain._hash01(cell.x * 7 + j * 3, cell.y * 13 + j)
				var r2 := Terrain._hash01(cell.x * 11 + j, cell.y * 5 + j * 7)
				# Along the beds' edges, not over the fountain in the middle.
				var wx := (cell.x + (0.08 + r1 * 0.2 if j % 2 == 0 else 0.72 + r1 * 0.2)) * Game.CELL
				var wz := (cell.y + r2) * Game.CELL
				var p := Vector3(wx, terrain.height_at(wx, wz), wz) - origin
				_cards(p, r2 * TAU, 0.7, 0.75 + r1 * 0.4, Plant.GRASS, 0.7 + r2 * 0.2)


func _build(c: Vector2i) -> void:
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()
	_uv = PackedVector2Array()
	_indices = PackedInt32Array()
	var origin := Vector3(c.x * CHUNK * Game.CELL, 0, c.y * CHUNK * Game.CELL)
	for z in range(c.y * CHUNK, mini((c.y + 1) * CHUNK, map.n)):
		for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, map.n)):
			var cell := Vector2i(x, z)
			var i := map.idx(x, z)
			if map.path[i] == 1 or map.track[i] == 1 or map.road[i] == 1 or map.bld[i] != null or map.water[i] == 1 or map.bridge[i] != 0:
				continue
			var h := terrain.cell_height(cell)
			if h < Game.WATER_LEVEL + 0.3:
				continue
			var steep := terrain.cell_slope(cell) > 2.4
			var grass := _grass_scale(x, z)
			var beneath_tree := map.tree[i] == 1
			var shore := h < Game.WATER_LEVEL + 1.15
			var patch := Terrain._hash01(x / 3 + 57, z / 3 + 21)
			var count := _density * (0.5 if beneath_tree else 1.0) * minf(1.0, 0.35 + 0.65 * grass)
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
				var yaw := Terrain._hash01(z + 37 * k, x + 69) * TAU
				if steep or (shore and r3 < 0.13):
					if not steep or r3 < 0.22:
						var rock := Rock.RIVER if shore else (Rock.BASALT if patch < 0.48 else Rock.SANDSTONE)
						_stone(p, yaw, 0.26 + 0.34 * r2, rock)
					continue
				if beneath_tree and patch > 0.40 and r3 < 0.30:
					_cards(p, yaw, 0.52 + r1 * 0.32, 0.32 + r2 * 0.19, Plant.FERN, 0.9)
				elif beneath_tree and patch > 0.66 and r3 > 0.9:
					_cards(p, yaw, 0.42 + r1 * 0.28, 0.32 + r2 * 0.20, Plant.SHRUB, 0.88)
				elif not beneath_tree and grass > 0.9 and patch > 0.72 and r3 > 0.94:
					_cards(p, yaw, 0.40, 0.36 * grass, Plant.FLOWERS, 0.9)
				else:
					var blade := Plant.FINE_GRASS if r3 < 0.46 else Plant.GRASS
					_cards(p, yaw, 0.48 + 0.35 * r1, (0.23 + 0.23 * r2) * grass, blade, 0.9 + 0.1 * r1)

	_weeds(c, origin)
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
	if _v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Crossed, slightly leaning cutouts read from the path and from above.
## All plants and rocks use the same atlas and one surface per chunk.
func _cards(p: Vector3, yaw: float, width: float, height: float, tile: int, shade: float) -> void:
	var base := Color(shade, shade, shade, 0.0)
	var tip := Color(shade, shade, shade, 1.0)
	var uv := Rect2(float(tile % 4) * 0.25, float(tile / 4) * 0.5, 0.25, 0.5)
	var count := 3 if tile == Plant.FERN or tile == Plant.SHRUB else 2
	for b in count:
		var a := yaw + PI * b / count
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * width * 0.5
		var foot := p - out * width * 0.14 - Vector3.UP * height * 0.03
		var up := Vector3.UP * height + out * width * 0.28
		var first := _v.size()
		_v.append_array([foot - side, foot + side, foot + side + up, foot - side + up])
		_n.append_array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
		_c.append_array([base, base, tip, tip])
		_uv.append_array([Vector2(uv.position.x, uv.end.y), uv.end, Vector2(uv.end.x, uv.position.y), uv.position])
		_indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])


func _stone(p: Vector3, yaw: float, diameter: float, variant: int) -> void:
	var arrays := _rocks[variant]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tex: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var basis := Basis(Vector3.UP, yaw)
	var origin := p - Vector3.UP * (diameter * 0.20)
	var offset := _v.size()
	for i in verts.size():
		_v.append(origin + (basis * verts[i]) * diameter)
		_n.append(basis * normals[i])
		_c.append(Color(0.92, 0.92, 0.92, 0.0))
	_uv.append_array(tex)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		_indices.append(offset + index)
