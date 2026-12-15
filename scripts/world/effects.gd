class_name Effects
extends Node3D

## Drawing only, so its own random numbers: the simulation's must not depend on what is drawn
## (a --nodraw balance run gives the same results as one that draws).
static var _rng := RandomNumberGenerator.new()

## Small touches of life: dust (wallows, sparring, felled trees, gunfire; none
## from running, Matt 2026-12-12), splashes when
## they drink, spray from garden fountains, and a few flocks of birds circling
## overhead. Particles are simulated here and drawn with one MultiMesh, birds
## with another: two draw calls in all. Turned off by the "Effects" setting.

const MAX_PARTICLES := 500
const GRAVITY := 9.8

var _mm: MultiMesh
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()     # seconds left
var _span := PackedFloat32Array()     # total lifetime
var _size := PackedFloat32Array()
var _grow := PackedFloat32Array()     # size gained per second
var _buffer := PackedFloat32Array()
var _col := PackedColorArray()
var _count := 0
var _fountain_t := 0.0

var _birds: MultiMeshInstance3D
var _flocks: Array[Dictionary] = []


func _ready() -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/particles.gdshader")
	mat.set_shader_parameter("noise_tex", Tex.clouds())
	mat.set_shader_parameter("earth", Palette.PACKED_EARTH)
	mat.set_shader_parameter("shallows", Palette.SHALLOWS)
	# Water and the particle batch cover the whole island. Their centers
	# cannot tell the renderer which is in front at the splash site.
	mat.render_priority = 1
	quad.material = mat
	_mm.mesh = quad
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var big := Game.map_cells * Game.CELL
	mmi.custom_aabb = AABB(Vector3(-50, -20, -50), Vector3(big + 100, 140, big + 100))
	add_child(mmi)
	# (Packed arrays are values, so each is resized by name.)
	_pos.resize(MAX_PARTICLES)
	_vel.resize(MAX_PARTICLES)
	_life.resize(MAX_PARTICLES)
	_span.resize(MAX_PARTICLES)
	_size.resize(MAX_PARTICLES)
	_grow.resize(MAX_PARTICLES)
	_col.resize(MAX_PARTICLES)
	_make_birds()


func enabled() -> bool:
	return Settings.effects > 0


# --- Emitters ----------------------------------------------------------------

## A puff of dust at `p`, scaled to the animal.
func dust(p: Vector3, scale_k: float) -> void:
	if not enabled():
		return
	for k in 2:
		var dir := Vector3(_rng.randf_range(-1, 1), 0.4, _rng.randf_range(-1, 1)).normalized()
		_spawn(p + dir * 0.3 * scale_k, dir * _rng.randf_range(0.6, 1.4) * scale_k + Vector3(0, 0.4, 0),
				_rng.randf_range(0.9, 1.5), 0.35 * scale_k, 0.9 * scale_k, Color(Palette.SAND, 0.66))


## Droplets thrown up where an animal drinks or something lands in water.
func splash(p: Vector3, scale_k: float) -> void:
	if not enabled():
		return
	for k in 4:
		var dir := Vector3(_rng.randf_range(-1, 1), 0.0, _rng.randf_range(-1, 1)).normalized()
		_spawn(p, dir * _rng.randf_range(0.5, 1.4) * scale_k + Vector3(0, _rng.randf_range(1.8, 3.2) * sqrt(scale_k), 0),
				_rng.randf_range(0.5, 0.8), 0.1 * scale_k, 0.0, Color(Palette.FOAM, 0.88))


func _spawn(p: Vector3, v: Vector3, life: float, size: float, grow: float, col: Color) -> void:
	if _count >= MAX_PARTICLES:
		return
	var i := _count
	_count += 1
	_pos[i] = p
	_vel[i] = v
	# Spray falls back to the bowl. A splash disappears on reentry, even
	# for a small animal whose arc is shorter than the usual fade.
	if grow == 0.0:
		life = minf(life, 2.0 * v.y / GRAVITY)
	_life[i] = life
	_span[i] = life
	_size[i] = size
	_grow[i] = grow
	_col[i] = col


# --- Update ------------------------------------------------------------------

func _process(delta: float) -> void:
	var on := enabled()
	_birds.visible = on
	if not on:
		_count = 0
		_mm.instance_count = 0
		return
	var dt := delta if Game.speed > 0.0 else 0.0
	_update_fountains(dt)
	_update_birds(dt)
	# Integrate drag and gravity over the frame so the arc and its fade
	# agree even on a slow frame.
	var drag := exp(-2.0 * dt)
	var fall := Vector3.DOWN * GRAVITY * dt
	var i := 0
	while i < _count:
		_life[i] -= dt
		if _life[i] <= 0.0:
			_count -= 1
			_pos[i] = _pos[_count]
			_vel[i] = _vel[_count]
			_life[i] = _life[_count]
			_span[i] = _span[_count]
			_size[i] = _size[_count]
			_grow[i] = _grow[_count]
			_col[i] = _col[_count]
			continue
		if _grow[i] > 0.0:
			# Dust loses speed as it spreads, then hangs in the air.
			_pos[i] += _vel[i] * (0.5 * (1.0 - drag))
			_vel[i] *= drag
			_size[i] += _grow[i] * dt
		else:
			_pos[i] += (_vel[i] + 0.5 * fall) * dt
			_vel[i] += fall
		i += 1
	if _mm.instance_count != _count:
		_mm.instance_count = _count
		_buffer.resize(_count * 20)
	if _count == 0:
		return
	# Buffer: 12 floats of transform + 4 of color + velocity and signed remaining fraction.
	var o := 0
	for k in _count:
		var s := _size[k]
		var p := _pos[k]
		var c := _col[k]
		var v := _vel[k]
		_buffer[o] = s
		_buffer[o + 3] = p.x
		_buffer[o + 5] = s
		_buffer[o + 7] = p.y
		_buffer[o + 10] = s
		_buffer[o + 11] = p.z
		_buffer[o + 12] = c.r
		_buffer[o + 13] = c.g
		_buffer[o + 14] = c.b
		_buffer[o + 15] = c.a
		_buffer[o + 16] = v.x
		_buffer[o + 17] = v.y
		_buffer[o + 18] = v.z
		_buffer[o + 19] = _life[k] / _span[k] * (-1.0 if _grow[k] > 0.0 else 1.0)
		o += 20
	_mm.buffer = _buffer


## The top bowl of the Fountain Garden's fountain, in the model's own space.
const GRAND_FOUNTAIN := 2.9   # the height of the Grand Garden's fountain top
const FOUNTAIN := Vector3(-0.04, 1.02, 0.03)

## Garden fountains near the camera throw up a little spray.
func _update_fountains(dt: float) -> void:
	_fountain_t -= dt
	if _fountain_t > 0.0:
		return
	_fountain_t = 0.12
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for b in Game.buildings:
		if not (b.type == "garden" or b.type == "grand_garden") or b.center().distance_to(cam.global_position) > 160.0:
			continue
		var grand: bool = b.type == "grand_garden"
		var top := b.center() + (Vector3(0, GRAND_FOUNTAIN, 0) if grand else b.global_transform.basis * Vector3(FOUNTAIN.x, FOUNTAIN.y, FOUNTAIN.z))
		for k in (4 if grand else 2):
			var a := _rng.randf() * TAU
			var out := 1.5 if grand else 1.0
			_spawn(top, Vector3(cos(a) * 0.7 * out, _rng.randf_range(1.6, 2.1) * out, sin(a) * 0.6 * out), 0.6, 0.07 * out, 0.0, Color(Palette.FOAM, 0.8))


# --- Birds -------------------------------------------------------------------

## Island gull, facing +Z. One surface for the whole flock. Livestock also
## supplies its own darker colors if the vulture asset is missing.
static func bird_mesh(body := Palette.CREAM_PLASTER, wing := Palette.SLATE) -> ArrayMesh:
	var mb := MeshBuilder.new()
	body.a = 1.0
	wing.a = 1.0
	# Cross sections from rump to bill: forward, height, half width, half depth.
	var sections: Array[Vector4] = [
		Vector4(-0.30, 0.01, 0.032, 0.026), Vector4(-0.12, 0, 0.083, 0.067),
		Vector4(0.08, 0, 0.098, 0.091), Vector4(0.19, 0.012, 0.074, 0.078),
		Vector4(0.245, 0.049, 0.053, 0.053), Vector4(0.31, 0.065, 0.062, 0.065),
		Vector4(0.365, 0.061, 0.044, 0.045), Vector4(0.38, 0.05, 0.026, 0.022),
		Vector4(0.46, 0.044, 0.012, 0.013), Vector4(0.48, 0.032, 0, 0),
	]
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	for i in sections.size():
		var s := sections[i]
		var slope := sections[mini(i + 1, sections.size() - 1)] - sections[maxi(i - 1, 0)]
		for j in 8:
			var x := sin(j * TAU / 8)
			var y := cos(j * TAU / 8)
			points.append(Vector3(x * s.z, s.y + y * s.w, s.x))
			var dz := -(x * x * slope.z + y * (slope.y + y * slope.w)) / slope.x
			normals.append(Vector3(x, y, dz).normalized())
	for i in sections.size() - 1:
		for j in 8:
			var a := i * 8 + j
			var b := i * 8 + (j + 1) % 8
			var color := body
			if i >= 7:
				color = Palette.OCHRE_LIGHT if j < 2 or j > 5 else Palette.HIDE_OCHRE
			elif i < 3 and (j == 0 or j == 7):
				color = wing.lerp(body, 0.28)
			elif i < 4 and (j == 1 or j == 6):
				color = body.lerp(wing, 0.22)
			mb.smooth_tri(points[a], points[b], points[a + 8], normals[a], normals[b], normals[a + 8], color)
			if i < sections.size() - 2:
				mb.smooth_tri(points[b], points[b + 8], points[a + 8], normals[b], normals[b + 8], normals[a + 8], color)
	for j in 8:
		mb.tri(points[j], points[(j + 1) % 8], Vector3(0, 0.01, -0.30), body, Vector3.FORWARD)
	for side: float in [-1.0, 1.0]:
		var eye := Vector3(side * 0.059, 0.074, 0.319)
		var up := Vector3(-side * 0.004, 0.011, 0)
		var along := Vector3(-side * 0.004, 0, 0.012)
		for j in 6:
			var angle := TAU * j / 6.0
			var a := eye + up * cos(angle) + along * sin(angle)
			var b := eye + up * cos(angle + TAU / 6) + along * sin(angle + TAU / 6)
			mb.tri(eye, a, b, Palette.INK, Vector3.RIGHT * side)
		# Spread tail with a shallow notch down the middle.
		for i in 3:
			var a := Vector3(side * i * 0.044, 0.005, -0.44 - i * 0.018)
			var b := Vector3(side * (i + 1) * 0.044, 0.005, a.z - 0.018)
			var root := Vector3(0, 0.016, -0.19)
			mb.tri(root, a, b, body.lerp(wing, 0.12 * i), Vector3.UP)
		_bird_wing(mb, side, body, wing)
	var mesh := mb.commit()
	mesh.surface_set_material(0, Looks.birds())
	return mesh


## A raised leading edge, a pale bar across the coverts and swept, split
## primaries. Zero alpha marks the moving vertices for the bird shader.
static func _bird_wing(mb: MeshBuilder, side: float, body: Color, wing: Color) -> void:
	# Span, height, leading edge and trailing edge in meters before scaling.
	var sections: Array[Vector4] = [
		Vector4(0.045, 0.034, 0.135, -0.14), Vector4(0.27, 0.055, 0.10, -0.19),
		Vector4(0.49, 0.082, 0.17, -0.115), Vector4(0.66, 0.06, 0.105, -0.135),
		Vector4(0.81, 0.032, -0.01, -0.18), Vector4(0.95, 0.012, -0.18, -0.21),
	]
	var dark := wing.lerp(Palette.INK, 0.59)
	var rows := PackedVector3Array()
	for s in sections:
		var front := Vector3(side * s.x, s.y, s.z)
		# Thin the section toward the tip as the chord narrows.
		var chord := s.z - s.w
		var back := Vector3(side * s.x, s.y - chord * 0.16, s.w)
		rows.append(front)
		rows.append(front.lerp(back, 0.39) + Vector3.UP * (chord * 0.11))
		rows.append(front.lerp(back, 0.55) + Vector3.UP * (chord * 0.08))
		rows.append(back)
	for i in sections.size() - 1:
		var a := i * 4
		var mantle := wing.lerp(body, 0.32) if i < 3 else wing
		var bar := wing.lerp(body, 0.56) if i < 3 else dark
		var flight := wing if i < 2 else dark.lerp(wing, 0.35 if i == 2 else 0.0)
		mb.quad(rows[a], rows[a + 4], rows[a + 5], rows[a + 1], Color(mantle, 0), Vector3.UP)
		mb.quad(rows[a + 1], rows[a + 5], rows[a + 6], rows[a + 2], Color(bar, 0), Vector3.UP)
		mb.quad(rows[a + 2], rows[a + 6], rows[a + 7], rows[a + 3], Color(flight, 0), Vector3.UP)
		for j in 3:
			var start := rows[a + 3].lerp(rows[a + 7], j / 3.0)
			var end := rows[a + 3].lerp(rows[a + 7], (j + 1) / 3.0)
			var sweep := Vector3(side * 0.052, -0.009, -0.055) if i >= 2 else Vector3(side * 0.008, -0.006, -0.019)
			var tip := start.lerp(end, 0.55) + sweep * (0.45 if i == 4 else 1.0)
			var feather := flight.lerp(body, 0.11 * (j % 2))
			mb.quad(start, end, tip, tip + (start - end) * 0.66, Color(feather, 0), Vector3.UP)


func _make_birds() -> void:
	var m := bird_mesh()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = m
	var size := Game.map_cells * Game.CELL
	for f in 4:
		var n := _rng.randi_range(4, 7)
		_flocks.append({
			"c": Vector3(_rng.randf_range(0.2, 0.8) * size, _rng.randf_range(28.0, 45.0), _rng.randf_range(0.2, 0.8) * size),
			"r": _rng.randf_range(25.0, 60.0), "a": _rng.randf() * TAU, "w": _rng.randf_range(0.12, 0.22) * (1.0 if _rng.randf() < 0.5 else -1.0),
			"drift": Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized() * 1.5, "n": n,
		})
	var total := 0
	for f in _flocks:
		total += int(f["n"])
	mm.instance_count = total
	_birds = MultiMeshInstance3D.new()
	_birds.multimesh = mm
	_birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_birds.custom_aabb = AABB(Vector3(-100, 0, -100), Vector3(size + 200, 120, size + 200))
	add_child(_birds)


func _update_birds(dt: float) -> void:
	var mm := _birds.multimesh
	var size := Game.map_cells * Game.CELL
	var k := 0
	for f in _flocks:
		f["a"] = float(f["a"]) + float(f["w"]) * dt
		var c: Vector3 = f["c"] + (f["drift"] as Vector3) * dt
		if c.x < 0.1 * size or c.x > 0.9 * size or c.z < 0.1 * size or c.z > 0.9 * size:
			f["drift"] = -(f["drift"] as Vector3)
		f["c"] = c
		var a: float = f["a"]
		var r: float = f["r"]
		for j in int(f["n"]):
			var aj := a - j * 0.06 * signf(float(f["w"]))
			var off := Vector3(cos(aj) * (r + (j % 3) * 2.5), sin(aj * 2.0 + j) * 1.5 + j % 2, sin(aj) * (r + (j % 3) * 2.5))
			var fwd := Vector3(-sin(aj), 0, cos(aj)) * signf(float(f["w"]))
			var basis := Basis.looking_at(-fwd, Vector3.UP).scaled(Vector3.ONE * 0.75)
			mm.set_instance_transform(k, Transform3D(basis, c + off))
			k += 1
