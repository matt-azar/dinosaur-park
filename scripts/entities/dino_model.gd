class_name DinoModel
extends Node3D
## A low-poly dinosaur built from boxes and tapered cylinders. The torso sits
## on a pivot at the hips; the head-and-neck and the tail hang off it on their
## own pivots so they can turn, dip and sway; legs swing on pivots too.
## Meshes are built once per species and colour variant and shared by every
## animal that uses them. Models face +Z.

const VARIANTS := 3

static var _cache := {}  # "species:variant" -> parts dictionary

var _body_pivot: Node3D
var _head_pivot: Node3D
var _tail_pivot: Node3D
var _legs: Array[Node3D] = []
var _leg_offsets: Array[float] = []
var _hip := 2.5
var _graze_pitch := 0.5
var _phase := 0.0
var _time := 0.0
var _head_pitch := 0.0
var _head_yaw := 0.0
var _crouch := 0.0
var _fall := 0.0
var _dead := false
var _size := 1.0


func build(species: String, data: Dictionary, variant: int) -> void:
	var key := "%s:%d" % [species, variant]
	if not _cache.has(key):
		_cache[key] = _make_parts(data, variant)
	var parts: Dictionary = _cache[key]
	_hip = parts["hip"]
	_graze_pitch = parts["graze"]
	_time = randf() * 10.0
	_body_pivot = Node3D.new()
	_body_pivot.position = Vector3(0, _hip, 0)
	add_child(_body_pivot)
	_add_mesh(_body_pivot, parts["body"], Vector3(0, -_hip, 0))
	var head: Array = parts["head"]
	_head_pivot = Node3D.new()
	_head_pivot.position = (head[0] as Vector3) - Vector3(0, _hip, 0)
	_body_pivot.add_child(_head_pivot)
	_add_mesh(_head_pivot, head[1], Vector3.ZERO)
	var tail: Array = parts["tail"]
	_tail_pivot = Node3D.new()
	_tail_pivot.position = (tail[0] as Vector3) - Vector3(0, _hip, 0)
	_body_pivot.add_child(_tail_pivot)
	_add_mesh(_tail_pivot, tail[1], Vector3.ZERO)
	for leg: Array in parts["legs"]:
		var pivot := Node3D.new()
		pivot.position = leg[0]
		add_child(pivot)
		_add_mesh(pivot, leg[1], Vector3.ZERO)
		_legs.append(pivot)
		_leg_offsets.append(leg[2])


func _add_mesh(parent: Node3D, mesh: ArrayMesh, at: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	parent.add_child(mi)


func set_size(s: float) -> void:
	_size = s
	scale = Vector3.ONE * s


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool) -> void:
	if _dead:
		if _fall < 1.0:
			_fall = minf(1.0, _fall + dt * 1.2)
			var k := _fall * _fall
			rotation.z = PI * 0.5 * k
			position.y = 0.8 * _size * k
		return
	_time += dt
	if speed_factor > 0.05:
		_phase += dt * (3.0 + speed_factor * 2.2)
		var amp := clampf(speed_factor, 0.0, 2.2) * 0.3
		for i in _legs.size():
			_legs[i].rotation.x = sin(_phase + _leg_offsets[i]) * amp
	else:
		var k := minf(1.0, dt * 6.0)
		var rest := 1.25 if sleeping else 0.0
		for leg in _legs:
			leg.rotation.x = lerpf(leg.rotation.x, rest, k)
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var bob := absf(sin(_phase)) * 0.05 * clampf(speed_factor, 0.0, 2.0)
	_body_pivot.position.y = _hip * (1.0 - 0.55 * _crouch) + bob
	var want_pitch := 0.0
	if sleeping:
		want_pitch = _graze_pitch * 0.8
	elif grazing:
		want_pitch = _graze_pitch + sin(_time * 5.0) * 0.06
	else:
		want_pitch = sin(_phase) * 0.04 * clampf(speed_factor, 0.0, 1.5)
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * 3.0))
	_head_yaw = lerpf(_head_yaw, 0.0 if sleeping else clampf(look_yaw, -0.9, 0.9), minf(1.0, dt * 2.5))
	_head_pivot.rotation = Vector3(_head_pitch, _head_yaw, 0)
	var sway := 0.12 + 0.1 * clampf(speed_factor, 0.0, 2.0)
	_tail_pivot.rotation.y = 0.0 if sleeping else sin(_time * 1.4 + _phase * 0.5) * sway


func set_dead(instant := false) -> void:
	_dead = true
	if instant:
		_fall = 1.0
		rotation.z = PI * 0.5
		position.y = 0.8 * _size


# --- Mesh templates ----------------------------------------------------------

static func _xf(pos: Vector3, pitch_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)), pos)


## A cylinder transform: local +Y tilted by `pitch_deg` about X (positive tips it towards +Z).
static func _cyl(pos: Vector3, pitch_deg: float, roll_deg := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.BACK, deg_to_rad(roll_deg)) * Basis(Vector3.RIGHT, deg_to_rad(pitch_deg)), pos)


static func _make_parts(data: Dictionary, variant: int) -> Dictionary:
	var c1: Color = data["color"]
	var c2: Color = data["color2"]
	match variant:
		1:
			c1 = c1.darkened(0.14)
			c2 = c2.darkened(0.08)
		2:
			c1 = c1.lightened(0.1)
	match String(data["model"]):
		"theropod":
			return _theropod(c1, c2, false)
		"raptor":
			return _theropod(c1, c2, true)
		"ceratopsian":
			return _ceratopsian(c1, c2)
		"stegosaur":
			return _stegosaur(c1, c2)
		"sauropod":
			return _sauropod(c1, c2)
	return _hadrosaur(c1, c2)


static func _leg_mesh(length: float, thick: float, col: Color) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.add_box(_xf(Vector3(0, -length * 0.3, 0)), Vector3(thick * 1.25, length * 0.6, thick * 1.4), col)
	mb.add_box(_xf(Vector3(0, -length * 0.75, 0)), Vector3(thick * 0.85, length * 0.5, thick * 0.9), col.darkened(0.05))
	mb.add_box(_xf(Vector3(0, -length + 0.08, thick * 0.35)), Vector3(thick * 1.1, 0.16, thick * 1.6), col.darkened(0.3))
	return mb.commit()


static func _tail_mesh(pitch_deg: float, r: float, length: float, col: Color) -> MeshBuilder:
	var mb := MeshBuilder.new()
	mb.add_cylinder(_cyl(Vector3.ZERO, pitch_deg), r, r * 0.08, length, 6, col)
	return mb


static func _hadrosaur(c1: Color, c2: Color) -> Dictionary:
	var dark := c1.darkened(0.3)
	var eye := Color(0.06, 0.06, 0.06)
	var body := MeshBuilder.new()
	body.add_box(_xf(Vector3(0, 2.6, 0.1), -4), Vector3(1.5, 1.6, 3.4), c1)
	body.add_box(_xf(Vector3(0, 2.0, 0.2), -4), Vector3(1.3, 0.5, 3.0), c2)
	body.add_box(_xf(Vector3(0, 3.45, 0.2), -4), Vector3(0.5, 0.2, 2.8), dark)
	var hp := Vector3(0, 2.9, 1.6)
	var head := MeshBuilder.new()
	head.add_box(_xf(Vector3(0, 3.1, 2.15) - hp, -30), Vector3(0.62, 0.72, 1.5), c1)
	head.add_box(_xf(Vector3(0, 3.6, 3.05) - hp, -5), Vector3(0.6, 0.62, 1.2), c1)
	head.add_box(_xf(Vector3(0, 3.42, 3.8) - hp), Vector3(0.72, 0.26, 0.6), c2)
	for sx: float in [-1.0, 1.0]:
		head.add_box(_xf(Vector3(sx * 0.31, 3.75, 3.25) - hp), Vector3(0.04, 0.12, 0.12), eye)
	var hind := _leg_mesh(2.4, 0.55, c1)
	var front := _leg_mesh(2.05, 0.3, c1)
	return {
		"hip": 2.4, "graze": 0.6,
		"body": body.commit(),
		"head": [hp, head.commit()],
		"tail": [Vector3(0, 2.75, -1.4), _tail_mesh(-100, 0.7, 4.6, c1).commit()],
		"legs": [
			[Vector3(-0.62, 2.4, -0.4), hind, 0.0],
			[Vector3(0.62, 2.4, -0.4), hind, PI],
			[Vector3(-0.48, 2.1, 1.3), front, PI],
			[Vector3(0.48, 2.1, 1.3), front, 0.0],
		],
	}


static func _theropod(c1: Color, c2: Color, raptor: bool) -> Dictionary:
	var dark := c1.darkened(0.35)
	var eye := Color(0.9, 0.7, 0.1)
	var wide := 0.8 if raptor else 1.0
	var body := MeshBuilder.new()
	body.add_box(_xf(Vector3(0, 2.8, 0.2), 10), Vector3(1.3 * wide, 1.5 * wide, 3.0), c1)
	body.add_box(_xf(Vector3(0, 2.2 + (0.15 if raptor else 0.0), 0.4), 10), Vector3(1.1 * wide, 0.5, 2.6), c1.lerp(c2, 0.5) if raptor else c2)
	for k in 4:
		body.add_box(_xf(Vector3(0, 3.5 - k * 0.1 - (0.14 if raptor else 0.0), -0.7 + k * 0.6), 10), Vector3(1.34 * wide, 0.12, 0.25), c2 if raptor else dark)
	for sx: float in [-1.0, 1.0]:
		if raptor:
			# Longer, feathered arms.
			body.add_box(_xf(Vector3(sx * 0.6, 2.5, 1.5), 55), Vector3(0.16, 1.5, 0.2), c1)
			body.add_box(_xf(Vector3(sx * 0.66, 2.45, 1.35), 55), Vector3(0.06, 1.3, 0.6), c2)
		else:
			body.add_box(_xf(Vector3(sx * 0.55, 2.55, 1.4), 40), Vector3(0.18, 0.85, 0.2), c1)
	var hp := Vector3(0, 3.1, 1.5)
	var head := MeshBuilder.new()
	head.add_box(_xf(Vector3(0, 3.35, 1.85) - hp, -40), Vector3(0.7 * wide, 0.9 * wide, 1.2), c1)
	head.add_box(_xf(Vector3(0, 3.78, 2.75) - hp, 5), Vector3(0.8 * wide, 0.8 * wide, 1.6), c1)
	head.add_box(_xf(Vector3(0, 3.22 + (0.08 if raptor else 0.0), 2.8) - hp), Vector3(0.66 * wide, 0.3, 1.35), c2 if not raptor else c1.lightened(0.2))
	head.add_box(_xf(Vector3(0, 3.4 + (0.05 if raptor else 0.0), 2.85) - hp), Vector3(0.7 * wide, 0.08, 1.25), Color(0.95, 0.93, 0.85))
	for sx: float in [-1.0, 1.0]:
		head.add_box(_xf(Vector3(sx * 0.41 * wide, 3.98 - (0.06 if raptor else 0.0), 2.45) - hp), Vector3(0.04, 0.12, 0.14), eye)
		if not raptor:
			head.add_box(_xf(Vector3(sx * 0.22, 4.24, 2.6) - hp), Vector3(0.12, 0.22, 0.45), Color(0.72, 0.3, 0.2))
	if raptor:
		head.add_box(_xf(Vector3(0, 4.2, 2.3) - hp, -20), Vector3(0.08, 0.3, 1.1), c2)  # feather crest
	var tail := _tail_mesh(-97, 0.65 * wide, 5.2, c1)
	if raptor:
		tail.add_box(_xf(Vector3(0, -0.55, -4.4)), Vector3(0.9, 0.06, 1.4), c2)  # tail fan
	var leg := _leg_mesh(2.6, 0.6 * wide, c1)
	return {
		"hip": 2.6, "graze": 0.75,
		"body": body.commit(),
		"head": [hp, head.commit()],
		"tail": [Vector3(0, 2.95, -1.1), tail.commit()],
		"legs": [
			[Vector3(-0.55 * wide, 2.6, -0.1), leg, 0.0],
			[Vector3(0.55 * wide, 2.6, -0.1), leg, PI],
		],
	}


static func _ceratopsian(c1: Color, c2: Color) -> Dictionary:
	var ivory := Color(0.93, 0.9, 0.8)
	var eye := Color(0.06, 0.06, 0.06)
	var body := MeshBuilder.new()
	body.add_box(_xf(Vector3(0, 2.1, 0.0)), Vector3(2.0, 1.9, 3.6), c1)
	body.add_box(_xf(Vector3(0, 1.3, 0.0)), Vector3(1.8, 0.5, 3.2), c1.lightened(0.18))
	body.add_box(_xf(Vector3(0, 3.1, -0.2)), Vector3(1.2, 0.25, 2.6), c1.darkened(0.2))
	var hp := Vector3(0, 2.2, 1.7)
	var head := MeshBuilder.new()
	head.add_box(_xf(Vector3(0, 0.0, 0.9), 12), Vector3(1.0, 0.95, 1.7), c1)             # skull
	head.add_box(_xf(Vector3(0, -0.3, 1.85), 12), Vector3(0.5, 0.55, 0.5), ivory.darkened(0.25))  # beak
	head.add_box(_xf(Vector3(0, 0.8, 0.05), -25), Vector3(2.3, 1.8, 0.22), c1.darkened(0.12))  # frill
	head.add_box(_xf(Vector3(0, 0.82, 0.18), -25), Vector3(1.7, 1.25, 0.1), c2)          # frill pattern
	for sx: float in [-1.0, 1.0]:
		head.add_cylinder(_cyl(Vector3(sx * 0.33, 0.4, 0.75), 55), 0.14, 0.0, 1.5, 5, ivory)   # brow horns
		head.add_box(_xf(Vector3(sx * 0.51, 0.12, 1.0)), Vector3(0.04, 0.12, 0.12), eye)
	head.add_cylinder(_cyl(Vector3(0, 0.3, 1.55), 25), 0.13, 0.0, 0.55, 5, ivory)       # nose horn
	var hind := _leg_mesh(1.9, 0.55, c1)
	var front := _leg_mesh(1.8, 0.5, c1)
	return {
		"hip": 1.9, "graze": 0.3,
		"body": body.commit(),
		"head": [hp, head.commit()],
		"tail": [Vector3(0, 2.2, -1.7), _tail_mesh(-102, 0.6, 2.9, c1).commit()],
		"legs": [
			[Vector3(-0.75, 1.9, -1.1), hind, 0.0],
			[Vector3(0.75, 1.9, -1.1), hind, PI],
			[Vector3(-0.7, 1.8, 1.1), front, PI],
			[Vector3(0.7, 1.8, 1.1), front, 0.0],
		],
	}


static func _stegosaur(c1: Color, c2: Color) -> Dictionary:
	var eye := Color(0.06, 0.06, 0.06)
	var body := MeshBuilder.new()
	body.add_box(_xf(Vector3(0, 2.2, 0.0), 8), Vector3(1.7, 2.0, 3.4), c1)
	body.add_box(_xf(Vector3(0, 1.35, 0.1), 8), Vector3(1.5, 0.5, 3.0), c1.lightened(0.2))
	for k in 7:
		var z := -1.5 + k * 0.5
		var s := 0.65 + 0.55 * sin(PI * (k + 0.5) / 7.0)
		var y := 3.45 - z * 0.14
		var side := -0.14 if k % 2 == 0 else 0.14
		body.add_box(Transform3D(Basis(Vector3.RIGHT, PI * 0.25), Vector3(side, y, z)), Vector3(0.08, s, s), c2)
	var hp := Vector3(0, 2.0, 1.6)
	var head := MeshBuilder.new()
	head.add_box(_xf(Vector3(0, -0.2, 0.6), 25), Vector3(0.5, 0.55, 1.4), c1)
	head.add_box(_xf(Vector3(0, -0.55, 1.5), 10), Vector3(0.42, 0.4, 0.85), c1)
	for sx: float in [-1.0, 1.0]:
		head.add_box(_xf(Vector3(sx * 0.22, -0.45, 1.55)), Vector3(0.04, 0.1, 0.1), eye)
	var tail := _tail_mesh(-95, 0.6, 3.7, c1)
	for k in 2:
		var z := -2.9 - k * 0.45
		for sx: float in [-1.0, 1.0]:
			tail.add_cylinder(_cyl(Vector3(sx * 0.08, -0.26 - k * 0.04, z), 0.0, -sx * 65.0), 0.08, 0.0, 0.85, 4, Color(0.93, 0.9, 0.8))
	for k in 3:
		var z := -0.5 - k * 0.6
		var s := 0.6 - k * 0.14
		tail.add_box(Transform3D(Basis(Vector3.RIGHT, PI * 0.25), Vector3(0.0, 0.35 - k * 0.1, z)), Vector3(0.07, s, s), c2)
	var hind := _leg_mesh(2.3, 0.55, c1)
	var front := _leg_mesh(1.55, 0.42, c1)
	return {
		"hip": 2.3, "graze": 0.25,
		"body": body.commit(),
		"head": [hp, head.commit()],
		"tail": [Vector3(0, 2.5, -1.6), tail.commit()],
		"legs": [
			[Vector3(-0.7, 2.3, -0.9), hind, 0.0],
			[Vector3(0.7, 2.3, -0.9), hind, PI],
			[Vector3(-0.6, 1.55, 1.2), front, PI],
			[Vector3(0.6, 1.55, 1.2), front, 0.0],
		],
	}


static func _sauropod(c1: Color, c2: Color) -> Dictionary:
	var eye := Color(0.06, 0.06, 0.06)
	var body := MeshBuilder.new()
	body.add_box(_xf(Vector3(0, 5.0, 0.0), -12), Vector3(3.0, 3.0, 6.0), c1)
	body.add_box(_xf(Vector3(0, 3.75, 0.1), -12), Vector3(2.6, 0.7, 5.4), c2)
	body.add_box(_xf(Vector3(0, 6.55, 0.2), -12), Vector3(1.4, 0.3, 5.0), c1.darkened(0.2))
	var hp := Vector3(0, 6.0, 2.7)
	var head := MeshBuilder.new()
	head.add_cylinder(_cyl(Vector3(0, -0.4, 0), 28), 0.95, 0.45, 7.2, 6, c1)
	head.add_box(_xf(Vector3(0, 6.2, 3.9), 8), Vector3(0.85, 0.75, 1.5), c1)
	head.add_box(_xf(Vector3(0, 6.7, 3.6)), Vector3(0.5, 0.45, 0.6), c1.darkened(0.15))
	head.add_box(_xf(Vector3(0, 5.95, 4.55), 8), Vector3(0.7, 0.3, 0.5), c2)
	for sx: float in [-1.0, 1.0]:
		head.add_box(_xf(Vector3(sx * 0.44, 6.35, 4.1)), Vector3(0.04, 0.14, 0.14), eye)
	var front := _leg_mesh(5.2, 0.85, c1)
	var hind := _leg_mesh(4.4, 0.9, c1)
	return {
		"hip": 4.6, "graze": 0.12,
		"body": body.commit(),
		"head": [hp, head.commit()],
		"tail": [Vector3(0, 5.0, -2.8), _tail_mesh(-106, 1.0, 8.5, c1).commit()],
		"legs": [
			[Vector3(-1.1, 4.4, -2.0), hind, 0.0],
			[Vector3(1.1, 4.4, -2.0), hind, PI],
			[Vector3(-1.1, 5.2, 2.0), front, PI],
			[Vector3(1.1, 5.2, 2.0), front, 0.0],
		],
	}
