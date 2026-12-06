class_name Terrain
extends Node3D
## Height-field terrain. Heights live at the (n+1)^2 cell corners; the n^2
## cells are drawn as flat-shaded, vertex-coloured triangles in square chunks
## so an edit only rebuilds the chunks it touches.

signal heights_changed(cell_rect: Rect2i)

const CHUNK := 32
const MIN_H := -6.0
const MAX_H := 24.0

var n := 0
var cell := 2.0
var heights := PackedFloat32Array()
## Optional per-cell colour override: func(x: int, z: int) -> Variant (Color or null).
var color_override: Callable
## Optional lock test: func(x: int, z: int) -> bool. Locked corners can't be edited.
var vertex_locked: Callable

var _chunks := {}   # Vector2i -> MeshInstance3D
var _dirty := {}    # Vector2i -> true


func generate(cells: int, seed_value: int) -> void:
	n = cells
	cell = Game.CELL
	heights.resize((n + 1) * (n + 1))
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.016
	noise.fractal_octaves = 4
	for z in n + 1:
		for x in n + 1:
			var h := noise.get_noise_2d(x, z) * 8.0 + 2.6
			# Island: slope down into the sea near the map edge.
			var edge := float(mini(mini(x, z), mini(n - x, n - z)))
			h = lerpf(-4.0, h, smoothstep(0.0, 14.0, edge))
			heights[_vi(x, z)] = clampf(h, MIN_H, MAX_H)
	# A gentle, dry landing area at the south edge for the park entrance.
	blend_rect(Rect2i(n / 2 - 8, 3, 17, 16), 1.2, 5.0)
	_mark_all_dirty()
	rebuild_dirty()


## Replaces the whole height field (used when loading a saved park).
func load_heights(cells: int, data: PackedFloat32Array) -> void:
	n = cells
	cell = Game.CELL
	heights = data
	_mark_all_dirty()
	rebuild_dirty()


func _mark_all_dirty() -> void:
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


## Exact surface height at a world position (matches the rendered triangles).
func height_at(wx: float, wz: float) -> float:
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
func raycast(from: Vector3, dir: Vector3, max_dist := 1500.0) -> Variant:
	var t := 0.0
	if dir.y < 0.0 and from.y > MAX_H:
		t = (from.y - MAX_H) / -dir.y
	var prev := t
	var step := 0.75
	while t < max_dist:
		var p := from + dir * t
		if p.y < height_at(p.x, p.z):
			var lo := prev
			var hi := t
			for i in 12:
				var mid := (lo + hi) * 0.5
				var q := from + dir * mid
				if q.y < height_at(q.x, q.z):
					hi = mid
				else:
					lo = mid
			return from + dir * hi
		if dir.y >= 0.0 and p.y > MAX_H:
			return null
		prev = t
		t += step
	return null


func mark_cell_dirty(x: int, z: int) -> void:
	_dirty[Vector2i(clampi(x, 0, n - 1) / CHUNK, clampi(z, 0, n - 1) / CHUNK)] = true


func _mark_vertex_rect_dirty(x0: int, z0: int, x1: int, z1: int) -> void:
	for cz in range(maxi(0, z0 - 1) / CHUNK, mini(n - 1, z1) / CHUNK + 1):
		for cx in range(maxi(0, x0 - 1) / CHUNK, mini(n - 1, x1) / CHUNK + 1):
			_dirty[Vector2i(cx, cz)] = true


## Raise, lower or flatten corners around `center` (in corner units).
func apply_brush(center: Vector2, radius: float, mode: String, amount: float, target := 0.0) -> void:
	var x0 := maxi(0, floori(center.x - radius))
	var x1 := mini(n, ceili(center.x + radius))
	var z0 := maxi(0, floori(center.y - radius))
	var z1 := mini(n, ceili(center.y + radius))
	var changed := false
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
				heights[i] = h
				changed = true
	if changed:
		_after_edit(x0, z0, x1, z1)


## Sets every corner of a cell rectangle to height `h`.
func set_rect_height(origin: Vector2i, size: Vector2i, h: float) -> void:
	for z in range(origin.y, origin.y + size.y + 1):
		for x in range(origin.x, origin.x + size.x + 1):
			if x >= 0 and z >= 0 and x <= n and z <= n:
				heights[_vi(x, z)] = h
	_after_edit(origin.x, origin.y, origin.x + size.x, origin.y + size.y)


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


func _after_edit(x0: int, z0: int, x1: int, z1: int) -> void:
	_mark_vertex_rect_dirty(x0, z0, x1, z1)
	heights_changed.emit(Rect2i(x0 - 1, z0 - 1, x1 - x0 + 2, z1 - z0 + 2))


func rebuild_dirty() -> void:
	for c: Vector2i in _dirty.keys():
		_build_chunk(c)
	_dirty.clear()


func _build_chunk(c: Vector2i) -> void:
	var mb := MeshBuilder.new()
	var x0 := c.x * CHUNK
	var z0 := c.y * CHUNK
	for z in range(z0, mini(z0 + CHUNK, n)):
		for x in range(x0, mini(x0 + CHUNK, n)):
			var p00 := Vector3(x * cell, vh(x, z), z * cell)
			var p10 := Vector3((x + 1) * cell, vh(x + 1, z), z * cell)
			var p01 := Vector3(x * cell, vh(x, z + 1), (z + 1) * cell)
			var p11 := Vector3((x + 1) * cell, vh(x + 1, z + 1), (z + 1) * cell)
			var col := _cell_color(x, z)
			mb.tri(p00, p10, p11, col, Vector3.UP)
			mb.tri(p00, p11, p01, col.darkened(0.035), Vector3.UP)
	var mi: MeshInstance3D = _chunks.get(c)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.material_override = Looks.terrain()
		add_child(mi)
		_chunks[c] = mi
		mi.mesh = ArrayMesh.new()
	mb.commit(mi.mesh)


func _cell_color(x: int, z: int) -> Color:
	if color_override.is_valid():
		var ov: Variant = color_override.call(x, z)
		if ov != null:
			return ov
	var c := Vector2i(x, z)
	var h := cell_height(c)
	var slope := cell_slope(c)
	var rnd := _hash01(x, z)
	var col: Color
	if h < Game.WATER_LEVEL - 1.0:
		col = Color(0.45, 0.42, 0.33)
	elif h < Game.WATER_LEVEL + 0.25:
		col = Color(0.78, 0.71, 0.5)
	elif slope > 2.4:
		col = Color(0.52, 0.48, 0.42)
	elif h > 10.0:
		col = Color(0.46, 0.52, 0.34)
	else:
		col = Color(0.3, 0.46, 0.21).lerp(Color(0.4, 0.5, 0.25), clampf(h / 10.0, 0.0, 1.0))
	return col.lightened((rnd - 0.5) * 0.07) if rnd > 0.5 else col.darkened((0.5 - rnd) * 0.07)


static func _hash01(x: int, z: int) -> float:
	var h := (x * 73856093) ^ (z * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return float(h & 0xffff) / 65535.0
