class_name Clutter
extends Node3D
## Ground detail: grass tufts and flowers (crossed cut-out cards) and stones
## scattered over open ground. Each 16x16-cell chunk is one merged mesh (one draw call), built only
## when the camera comes near and rebuilt when what's on its cells changes.
## The grass shader sways tufts in the wind and sinks them into the ground
## toward the edge of the clutter distance, so nothing pops in.
##
## The work is spread over frames (2026-12-13, the performance pass's
## workstream E). Before, every half second the cells of every chunk near the
## camera were gone through for changes, and up to three chunks were built in
## one frame: in the laptop's benchmark that was 0.8, 1.8 and 4.5 ms a frame
## on Medium, High and Ultra, in steps of 10 to 30 ms. Now a chunk is built a
## few rows of cells a frame within a time budget, the nearest first, and a
## chunk's cells are looked at for changes one chunk at a time: at once where
## something said the ground changed (paths, roads, trees, heights, a
## building set down or taken away), and round the others in turn for what
## says nothing (grass growing, water).

const CHUNK := 16
## Building time a frame, in microseconds: little while the chunk is still
## out where its tufts are sunk in the ground, more where they already show.
const BUDGET := 1000
const BUDGET_SHOWN := 4000
## Frames between two looks at a chunk nothing was said about.
const IDLE_EVERY := 4

static var current: Clutter = null

var map: ParkMap
var terrain: Terrain

var _chunks := {}      # Vector2i -> MeshInstance3D
var _sigs := {}        # Vector2i -> int, a signature of the chunk's cells when built
var _dirty := {}       # Vector2i -> true: terrain under it changed
var _density := -1.0
var _near: Array[Vector2i] = []   # the chunks within reach, the nearest first
var _was_near := {}               # Vector2i -> true: within reach at the last look
var _look_t := 0.0
var _look_eye := Vector2.INF
var _ask := {}                    # Vector2i -> true: its cells are to be looked at soon
var _ask_all := false             # something on the map changed: every near chunk is looked at
var _turn := 0                    # whose turn it is among the near chunks, for the idle look
var _frame := 0
# The chunk being built: its next row of cells, and the arrays so far.
var _job := Vector2i(-1, -1)
var _job_z := 0
var _k := 0            # vertices written
var _v: PackedVector3Array
var _n: PackedVector3Array
var _c: PackedColorArray
var _uv: PackedVector2Array
var _uv2: PackedVector2Array
# What a chunk's arrays start as, by size: normals up, a tuft's picture and
# layer on every card, so a tuft writes only its corners and colors.
var _blank_n: PackedVector3Array
var _blank_uv: PackedVector2Array
var _blank_uv2: PackedVector2Array


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## The cells of `rect` are to be looked at again (a building came or went).
static func ground_changed(rect: Rect2i) -> void:
	if current != null:
		current._touch(rect)


func _touch(r: Rect2i) -> void:
	for cz in range(maxi(0, (r.position.y - 1) / CHUNK), mini(_count(), (r.end.y + 1) / CHUNK + 1)):
		for cx in range(maxi(0, (r.position.x - 1) / CHUNK), mini(_count(), (r.end.x + 1) / CHUNK + 1)):
			_ask[Vector2i(cx, cz)] = true


func setup(m: ParkMap, t: Terrain) -> void:
	map = m
	terrain = t
	terrain.heights_changed.connect(func(r: Rect2i) -> void:
		for cz in range(maxi(0, (r.position.y - 1) / CHUNK), mini(_count(), (r.end.y + 1) / CHUNK + 1)):
			for cx in range(maxi(0, (r.position.x - 1) / CHUNK), mini(_count(), (r.end.x + 1) / CHUNK + 1)):
				_dirty[Vector2i(cx, cz)] = true)
	var changed := func() -> void: _ask_all = true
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
		_job = Vector2i(-1, -1)
		_blank()
		_look_t = 0.0
		var mat := Looks.grass()
		mat.set_shader_parameter("fade_start", dist * 0.7)
		mat.set_shader_parameter("fade_end", dist)
	if dist <= 0.0:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := Vector2(cam.global_position.x, cam.global_position.z)
	_frame += 1
	_look_t -= delta
	if _look_t <= 0.0 or eye.distance_squared_to(_look_eye) > 64.0:
		_look(eye, dist + CHUNK * Game.CELL)
	if _ask_all:
		_ask_all = false
		for c in _near:
			_ask[c] = true
	var start := Time.get_ticks_usec()
	if _job.x < 0:
		_next_job()
	if _job.x >= 0:
		# Where its tufts already stand whole a chunk is wanted at once.
		var shown := _mid(_job).distance_to(eye) < dist * 0.7 + CHUNK * Game.CELL * 0.75
		_work(start + (BUDGET_SHOWN if shown else BUDGET))


func _mid(c: Vector2i) -> Vector2:
	return Vector2((c.x + 0.5) * CHUNK * Game.CELL, (c.y + 0.5) * CHUNK * Game.CELL)


## Which chunks are within `reach` of the camera, the nearest first. Those
## beyond are hidden, and one that has just come within reach is looked at.
func _look(eye: Vector2, reach: float) -> void:
	_look_t = 0.5
	_look_eye = eye
	_near.clear()
	var near_now := {}
	for cz in _count():
		for cx in _count():
			var c := Vector2i(cx, cz)
			var near := _mid(c).distance_to(eye) < reach
			var mi: MeshInstance3D = _chunks.get(c)
			if mi != null:
				mi.visible = near
			if near:
				_near.append(c)
				near_now[c] = true
				if not _was_near.has(c):
					_ask[c] = true
	_was_near = near_now
	_near.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _mid(a).distance_squared_to(eye) < _mid(b).distance_squared_to(eye))


## Picks the chunk to build next: the nearest one that has no grass yet, whose
## ground changed, or whose cells are not what they were when it was built.
## At most two chunks' cells are gone through in a frame.
func _next_job() -> void:
	var looks := 0
	for c in _near:
		if not _chunks.has(c) or _dirty.has(c):
			_start(c)
			return
		if _ask.has(c):
			_ask.erase(c)
			var sig := _signature(c)
			if sig != _sigs.get(c, -1):
				_start(c, sig)
				return
			looks += 1
			if looks >= 2:
				return
	if looks == 0 and not _near.is_empty() and _frame % IDLE_EVERY == 0:
		_turn = (_turn + 1) % _near.size()
		var sig := _signature(_near[_turn])
		if sig != _sigs.get(_near[_turn], -1):
			_start(_near[_turn], sig)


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
		if b.data.get("tend", false) and r.has_point(b.origin):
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
				_cards(p, r2 * TAU, 0.7, 0.75 + r1 * 0.4, Tex.F_TUFT, Rect2(0, 0, 1, 1), 0.7 + r2 * 0.2)


## What a chunk's arrays start as: room for the most a chunk can hold.
func _blank() -> void:
	var room := CHUNK * CHUNK * (int(_density) + 1) * 18
	_blank_n = PackedVector3Array()
	_blank_n.resize(room)
	_blank_n.fill(Vector3.UP)
	_blank_uv2 = PackedVector2Array()
	_blank_uv2.resize(room)
	_blank_uv2.fill(Vector2(Tex.F_TUFT, 0))
	_blank_uv = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)])
	while _blank_uv.size() < room:
		_blank_uv.append_array(_blank_uv)
	_blank_uv.resize(room)


func _start(c: Vector2i, sig := -1) -> void:
	_job = c
	_job_z = c.y * CHUNK
	_dirty.erase(c)
	_ask.erase(c)
	_sigs[c] = sig if sig >= 0 else _signature(c)
	_k = 0
	_v = PackedVector3Array()
	_v.resize(_blank_n.size())
	_c = PackedColorArray()
	_c.resize(_blank_n.size())
	_n = _blank_n.duplicate()
	_uv = _blank_uv.duplicate()
	_uv2 = _blank_uv2.duplicate()


## Builds rows of the chunk under way until the clock reads `until`
## (microseconds), and puts the mesh in place once the last row is done.
func _work(until: int) -> void:
	var z_end := mini((_job.y + 1) * CHUNK, map.n)
	while _job_z < z_end:
		_row(_job, _job_z)
		_job_z += 1
		if Time.get_ticks_usec() >= until:
			return
	_finish(_job)
	_job = Vector2i(-1, -1)


## The whole chunk at once (tests and pictures).
func _build(c: Vector2i) -> void:
	_start(c)
	_work(Time.get_ticks_usec() + 60000000)


## One row of the chunk's cells. This is the inner loop of the whole script
## (a thousand tufts a chunk on Ultra), so what it needs of the map, the
## ground and the grass is read here directly and not through their
## functions: `Terrain.cell_height`, `cell_slope`, `height_at`, `_hash01`
## and `_grass_scale` are what the lines below spell out.
func _row(c: Vector2i, z: int) -> void:
	var origin := Vector3(c.x * CHUNK * Game.CELL, 0, c.y * CHUNK * Game.CELL)
	var path := map.path
	var track := map.track
	var road := map.road
	var bld := map.bld
	var water := map.water
	var bridge := map.bridge
	var tree := map.tree
	var heights := terrain.heights
	var across := terrain.n + 1
	var kernel: Object = terrain._kernel
	var grass := 1.0
	var grass_block := -1
	for x in range(c.x * CHUNK, mini((c.x + 1) * CHUNK, map.n)):
		var i := z * map.n + x
		if path[i] == 1 or track[i] == 1 or road[i] == 1 or bld[i] != null or water[i] == 1 or bridge[i] != 0:
			continue
		var at := z * across + x
		var ha := heights[at]
		var hb := heights[at + 1]
		var hd := heights[at + across]
		var he := heights[at + across + 1]
		if (ha + hb + hd + he) * 0.25 < Game.WATER_LEVEL + 0.3:
			continue
		var steep := maxf(maxf(ha, hb), maxf(hd, he)) - minf(minf(ha, hb), minf(hd, he)) > 2.4
		if x / Grounds.BLOCK != grass_block:
			grass_block = x / Grounds.BLOCK
			grass = _grass_scale(x, z)
		var count := _density * (0.5 if tree[i] != 0 else 1.0) * minf(1.0, 0.35 + 0.65 * grass)
		var whole := int(count)
		var hh := ((x * 3 + 1) * 73856093) ^ ((z * 5 + 2) * 19349663)
		hh = (hh ^ (hh >> 13)) * 1274126177
		if float(hh & 0xffff) / 65535.0 < count - whole:
			whole += 1
		for k in whole:
			hh = ((x * 13 + k * 7) * 73856093) ^ ((z * 11 + k * 3) * 19349663)
			hh = (hh ^ (hh >> 13)) * 1274126177
			var r1 := float(hh & 0xffff) / 65535.0
			hh = ((x * 17 + k * 5) * 73856093) ^ ((z * 19 + k * 11) * 19349663)
			hh = (hh ^ (hh >> 13)) * 1274126177
			var r2 := float(hh & 0xffff) / 65535.0
			hh = ((x * 23 + k) * 73856093) ^ ((z * 29 + k * 13) * 19349663)
			hh = (hh ^ (hh >> 13)) * 1274126177
			var r3 := float(hh & 0xffff) / 65535.0
			var wx := (x + r1) * Game.CELL
			var wz := (z + r2) * Game.CELL
			var p := Vector3(wx, kernel.height_at(wx, wz), wz) - origin
			var yaw := r3 * TAU
			if steep or r3 < 0.04:
				_stone(p, yaw, 0.18 + r1 * 0.25)
			elif r3 < 0.13 and tree[i] == 0 and grass > 0.7:
				_cards(p, yaw, 0.55, 0.55, Tex.F_FLOWERS, Rect2(float(int(r2 * 4.0) % 2) * 0.5, float(int(r2 * 4.0) / 2) * 0.5, 0.5, 0.5), 1.0)
			else:
				_cards(p, yaw, 0.75 + r1 * 0.5, (0.5 + r2 * 0.45) * grass, Tex.F_TUFT, Rect2(0, 0, 1, 1), 0.82 + r1 * 0.3 + (1.0 - grass) * 0.12)


func _finish(c: Vector2i) -> void:
	var origin := Vector3(c.x * CHUNK * Game.CELL, 0, c.y * CHUNK * Game.CELL)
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
	if _k == 0:
		return
	_v.resize(_k)
	_n.resize(_k)
	_c.resize(_k)
	_uv.resize(_k)
	_uv2.resize(_k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Room for `more` vertices beyond those written (weeds come on top of what a
## chunk's arrays were sized for). The new part is as `_blank` leaves it.
func _room(more: int) -> void:
	var size := _v.size()
	if _k + more <= size:
		return
	var grown := _k + maxi(more, 1200)
	_v.resize(grown)
	_c.resize(grown)
	_n.resize(grown)
	_uv.resize(grown)
	_uv2.resize(grown)
	for i in range(size, grown):
		_n[i] = Vector3.UP
		_uv[i] = _blank_uv[i % 6]
		_uv2[i] = Vector2(Tex.F_TUFT, 0)


## Two cards leaning out from a point, back to back (so they show from above as
## well as from the side), each with `uv` of a foliage layer. Their tops sway
## (alpha 1); normals point up so they are lit like the ground.
func _cards(p: Vector3, yaw: float, width: float, height: float, layer: int, uv: Rect2, shade: float) -> void:
	var base := Color(0.5 * shade, 0.5 * shade, 0.5 * shade, 0.0)
	var tip := Color(0.5 * shade, 0.5 * shade, 0.5 * shade, 1.0)
	_room(12)
	for b in 2:
		var a := yaw + PI * b
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * width * 0.5
		var foot := p - out * width * 0.12
		var up := Vector3(0, height * 0.88, 0) + out * height * 0.45
		var k := _k
		_v[k] = foot - side
		_v[k + 1] = foot + side
		_v[k + 2] = foot + side + up
		_v[k + 3] = foot - side
		_v[k + 4] = foot + side + up
		_v[k + 5] = foot - side + up
		_c[k] = base
		_c[k + 1] = base
		_c[k + 2] = tip
		_c[k + 3] = base
		_c[k + 4] = tip
		_c[k + 5] = tip
		if layer != Tex.F_TUFT:
			# (A tuft's picture and layer are what the arrays start as.)
			var l := Vector2(layer, 0)
			_uv[k] = Vector2(uv.position.x, uv.end.y)
			_uv[k + 1] = uv.end
			_uv[k + 2] = Vector2(uv.end.x, uv.position.y)
			_uv[k + 3] = Vector2(uv.position.x, uv.end.y)
			_uv[k + 4] = Vector2(uv.end.x, uv.position.y)
			_uv[k + 5] = uv.position
			for j in 6:
				_uv2[k + j] = l
		_k = k + 6


## A low rounded rock.
func _stone(p: Vector3, yaw: float, size: float) -> void:
	var shade := 0.42 + 0.14 * Terrain._hash01(int(p.x * 10.0), int(p.z * 10.0))
	var col := Color(shade, shade, shade * 0.96, 0.0)
	var l := Vector2(Tex.F_STONE, 0)
	var top := p + Vector3(0, size * 0.7, 0)
	var ring: Array[Vector3] = []
	var ring_n: Array[Vector3] = []
	for k in 6:
		var a := yaw + TAU * k / 6.0
		var d := Vector3(cos(a) * size, size * (0.1 + 0.15 * (k % 2)), sin(a) * size * 0.8)
		ring.append(p + d)
		ring_n.append((d + Vector3(0, size * 0.5, 0)).normalized())
	_room(18)
	for k in 6:
		var j := (k + 1) % 6
		var at := _k
		_v[at] = ring[k]
		_v[at + 1] = ring[j]
		_v[at + 2] = top
		_n[at] = ring_n[k]
		_n[at + 1] = ring_n[j]
		_c[at] = col
		_c[at + 1] = col
		_c[at + 2] = col
		_uv[at] = Vector2(ring[k].x, ring[k].z)
		_uv[at + 1] = Vector2(ring[j].x, ring[j].z)
		_uv[at + 2] = Vector2(top.x, top.z)
		_uv2[at] = l
		_uv2[at + 1] = l
		_uv2[at + 2] = l
		_k = at + 3
