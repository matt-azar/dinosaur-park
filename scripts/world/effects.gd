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

var _mm: MultiMesh
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()     # seconds left
var _span := PackedFloat32Array()     # total lifetime
var _size := PackedFloat32Array()
var _grow := PackedFloat32Array()     # size gained per second
var _grav := PackedFloat32Array()
var _col := PackedColorArray()
var _count := 0
var _fountain_t := 0.0

var _birds: MultiMeshInstance3D
var _flocks: Array[Dictionary] = []


func _ready() -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = _puff_mesh()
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
	_grav.resize(MAX_PARTICLES)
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
				_rng.randf_range(0.9, 1.5), 0.35 * scale_k, 0.9 * scale_k, -0.4, Color(0.62, 0.54, 0.42, 0.45))


## Droplets thrown up where an animal drinks or something lands in water.
func splash(p: Vector3, scale_k: float) -> void:
	if not enabled():
		return
	for k in 4:
		var dir := Vector3(_rng.randf_range(-1, 1), 0.0, _rng.randf_range(-1, 1)).normalized()
		_spawn(p, dir * _rng.randf_range(0.5, 1.4) * scale_k + Vector3(0, _rng.randf_range(1.8, 3.2) * sqrt(scale_k), 0),
				_rng.randf_range(0.5, 0.8), 0.1 * scale_k, 0.0, 9.0, Color(0.8, 0.9, 1.0, 0.75))


func _spawn(p: Vector3, v: Vector3, life: float, size: float, grow: float, grav: float, col: Color) -> void:
	if _count >= MAX_PARTICLES:
		return
	var i := _count
	_count += 1
	_pos[i] = p
	_vel[i] = v
	_life[i] = life
	_span[i] = life
	_size[i] = size
	_grow[i] = grow
	_grav[i] = grav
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
			_grav[i] = _grav[_count]
			_col[i] = _col[_count]
			continue
		_vel[i] = _vel[i] * (1.0 - 1.5 * dt * (1.0 if _grav[i] <= 0.0 else 0.1)) + Vector3(0, -_grav[i] * dt, 0)
		_pos[i] += _vel[i] * dt
		_size[i] += _grow[i] * dt
		i += 1
	if _mm.instance_count != _count:
		_mm.instance_count = _count
	if _count == 0:
		return
	# Buffer: 12 floats of transform + 4 of color per instance.
	var buf := PackedFloat32Array()
	buf.resize(_count * 16)
	var o := 0
	for k in _count:
		var s := _size[k]
		var p := _pos[k]
		var c := _col[k]
		var fade := clampf(_life[k] / _span[k] * 1.6, 0.0, 1.0)
		buf[o] = s
		buf[o + 3] = p.x
		buf[o + 5] = s
		buf[o + 7] = p.y
		buf[o + 10] = s
		buf[o + 11] = p.z
		buf[o + 12] = c.r
		buf[o + 13] = c.g
		buf[o + 14] = c.b
		buf[o + 15] = c.a * fade
		o += 16
	_mm.buffer = buf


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
			_spawn(top, Vector3(cos(a) * 0.7 * out, _rng.randf_range(1.6, 2.1) * out, sin(a) * 0.6 * out), 0.6, 0.07 * out, 0.0, 9.0, Color(0.85, 0.93, 1.0, 0.7))


# --- Birds -------------------------------------------------------------------

## The bird everything that flies here is drawn with: a slim body and two
## wings whose tips (alpha 0) the shader flaps.
static func bird_mesh(body := Color(0.35, 0.32, 0.3, 1.0), wing := Color(0.45, 0.42, 0.4, 0.0)) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.tri(Vector3(0, 0, 0.5), Vector3(0.12, 0, 0), Vector3(0, 0, -0.45), body, Vector3.UP)
	mb.tri(Vector3(0, 0, 0.5), Vector3(-0.12, 0, 0), Vector3(0, 0, -0.45), body, Vector3.UP)
	var m := mb.commit()
	# Wings are separate so their outer vertices can carry the flap marker.
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var nrms := PackedVector3Array()
	for sx: float in [-1.0, 1.0]:
		verts.append_array([Vector3(0, 0, 0.18), Vector3(0, 0, -0.12), Vector3(sx * 0.95, 0.05, -0.05)])
		cols.append_array([Color(wing, 1.0), Color(wing, 1.0), wing])
		nrms.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrms
	arrays[Mesh.ARRAY_COLOR] = cols
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, Looks.birds())
	m.surface_set_material(1, Looks.birds())
	return m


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


## A small octahedron, white so the per-particle color shows through.
func _puff_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var w := Color(1, 1, 1, 1)
	var pts: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1)]
	for k in 4:
		var a := pts[k]
		var b := pts[(k + 1) % 4]
		mb.tri(a, b, Vector3.UP, w, (a + b + Vector3.UP))
		mb.tri(a, b, Vector3.DOWN, w, (a + b + Vector3.DOWN))
	var m := mb.commit()
	m.surface_set_material(0, Looks.soft())
	return m
