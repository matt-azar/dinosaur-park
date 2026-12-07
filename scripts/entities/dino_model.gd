class_name DinoModel
extends Node3D
## A dinosaur: a model built in Blender by tools/blender/build.py
## (assets/models/<model>.glb with a baked colour and normal map), drawn
## with the creature shader in one draw call and animated here on its
## skeleton: legs (thigh, shin, foot kept level), a four-bone tail, a
## two-bone neck, head and an opening jaw. Models face +Z with feet at y = 0.

const VARIANTS := 3
const DIR := "res://assets/models/"

## Per model: hip height (how far the body sinks to lie down) and how far
## the head dips to graze.
const MODELS := {
	"theropod": {"hip": 2.6, "graze": 0.75},
	"raptor": {"hip": 2.6, "graze": 0.75},
	"tyrannosaur": {"hip": 3.1, "graze": 0.7},
	"spinosaur": {"hip": 2.3, "graze": 0.6},
	"hadrosaur": {"hip": 2.4, "graze": 0.6},
	"ceratopsian": {"hip": 1.9, "graze": 0.3},
	"stegosaur": {"hip": 2.3, "graze": 0.25},
	"sauropod": {"hip": 4.6, "graze": 0.25},
}
## Gait phase by leg tag: bipeds alternate, quadrupeds walk in a lateral sequence.
const PHASES := {"L": 0.0, "R": PI, "hind_L": 0.0, "hind_R": PI, "front_L": PI * 0.5, "front_R": PI * 1.5}

static var _shared := {}  # model -> {"scene", "detail"}; "model:variant" -> material

var _skel: Skeleton3D
var _rest_rot: Array[Quaternion] = []   # each bone's rest rotation (local)
var _grest: Array[Quaternion] = []      # each bone's rest rotation (model space)
var _body := -1
var _tail: Array[int] = []
var _neck1 := -1
var _neck2 := -1
var _head := -1
var _jaw := -1
var _legs: Array = []          # [thigh, shin, foot, phase offset]
var _body_rest := Vector3.ZERO
var _hip := 2.5
var _graze_pitch := 0.5
var _phase := 0.0
var _time := 0.0
var _head_pitch := 0.0
var _head_yaw := 0.0
var _jaw_open := 0.0
var _crouch := 0.0
var _fall := 0.0
var _roar := 0.0
var _dead := false
var _size := 1.0


func build(_species: String, data: Dictionary, variant: int) -> void:
	var model := String(data["model"])
	var info: Dictionary = MODELS.get(model, MODELS["hadrosaur"])
	_hip = info["hip"]
	_graze_pitch = info["graze"]
	_time = randf() * 10.0
	_phase = randf() * TAU
	var shared := _model(model)
	var inst: Node = (shared["scene"] as PackedScene).instantiate()
	add_child(inst)
	_skel = inst.find_children("*", "Skeleton3D", true, false)[0]
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = _material(model, variant, shared)
		mi.extra_cull_margin = 2.0
	for i in _skel.get_bone_count():
		_rest_rot.append(_skel.get_bone_rest(i).basis.get_rotation_quaternion())
		_grest.append(_skel.get_bone_global_rest(i).basis.get_rotation_quaternion())
	_body = _skel.find_bone("body")
	_neck1 = _skel.find_bone("neck1")
	_neck2 = _skel.find_bone("neck2")
	_head = _skel.find_bone("head")
	_jaw = _skel.find_bone("jaw")
	for k in range(1, 5):
		_tail.append(_skel.find_bone("tail%d" % k))
	for i in _skel.get_bone_count():
		var bn := _skel.get_bone_name(i)
		if bn.begins_with("thigh_"):
			var tag := bn.substr(6)
			_legs.append([i, _skel.find_bone("shin_" + tag), _skel.find_bone("foot_" + tag), PHASES.get(tag, 0.0)])
	_body_rest = _skel.get_bone_rest(_body).origin


## The scene and a few measurements for a model, loaded once.
static func _model(model: String) -> Dictionary:
	if _shared.has(model):
		return _shared[model]
	var scene: PackedScene = load(DIR + model + ".glb")
	# The texture's even density: metres of surface per unit of UV, from the mesh.
	var detail := 20.0
	var probe := scene.instantiate()
	var mis := probe.find_children("*", "MeshInstance3D", true, false)
	if not mis.is_empty():
		var mesh := (mis[0] as MeshInstance3D).mesh
		var arr := mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var a3 := 0.0
		var a2 := 0.0
		for t in range(0, idx.size(), 3):
			var i0 := idx[t]
			var i1 := idx[t + 1]
			var i2 := idx[t + 2]
			a3 += (v[i1] - v[i0]).cross(v[i2] - v[i0]).length()
			var e1 := uv[i1] - uv[i0]
			var e2 := uv[i2] - uv[i0]
			a2 += absf(e1.x * e2.y - e1.y * e2.x)
		if a2 > 0.0:
			# About 1.6 scale-texture repeats per metre of hide.
			detail = 1.6 * sqrt(a3 / a2)
	probe.free()
	var s := {"scene": scene, "detail": detail}
	_shared[model] = s
	return s


static func _material(model: String, variant: int, shared: Dictionary) -> ShaderMaterial:
	var key := "%s:%d" % [model, variant]
	if _shared.has(key):
		return _shared[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/creature.gdshader")
	m.set_shader_parameter("albedo_tex", load(DIR + model + "_albedo.png"))
	m.set_shader_parameter("normal_tex", load(DIR + model + "_normal.png"))
	m.set_shader_parameter("scale_tex", Tex.scales()[0])
	m.set_shader_parameter("scale_normal", Tex.scales()[1])
	m.set_shader_parameter("detail_scale", shared["detail"])
	# Variants: the same animal a shade darker or lighter.
	var tints := [Vector3.ONE, Vector3(0.84, 0.82, 0.8), Vector3(1.1, 1.08, 1.04)]
	m.set_shader_parameter("tint", tints[variant % tints.size()])
	_shared[key] = m
	return m


func set_size(s: float) -> void:
	_size = s
	scale = Vector3.ONE * s


## Throws the head up and roars for a moment.
func roar() -> void:
	if not _dead and _roar <= 0.0:
		_roar = 1.8


## Turns bone b by q, a rotation about axes of the model at rest (so +X
## pitches every bone the same way however Blender rolled it).
func _turn(b: int, q: Quaternion, blend := 1.0) -> void:
	if b < 0:
		return
	var g := _grest[b]
	var want := _rest_rot[b] * (g.inverse() * q * g)
	if blend < 1.0:
		want = _skel.get_bone_pose_rotation(b).slerp(want, blend)
	_skel.set_bone_pose_rotation(b, want)


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool) -> void:
	if _dead:
		if _fall < 1.0:
			_fall = minf(1.0, _fall + dt * 1.2)
			var f := _fall * _fall
			rotation.z = PI * 0.5 * f
			position.y = 0.8 * _size * f
			_turn(_jaw, Quaternion(Vector3.RIGHT, 0.25 * f))
		return
	_time += dt
	var moving := speed_factor > 0.05
	var amp := clampf(speed_factor, 0.0, 2.2) * 0.32
	if moving:
		_phase += dt * (3.0 + speed_factor * 2.2)
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var k := 1.0 if moving else minf(1.0, dt * 6.0)
	for leg: Array in _legs:
		var p := _phase + float(leg[3])
		var thigh := 0.0
		var shin := 0.0
		if moving:
			thigh = sin(p) * amp
			# The knee bends while the foot swings forward, lifting it clear.
			shin = maxf(0.0, -cos(p)) * amp * 1.5
		thigh = lerpf(thigh, -0.7, _crouch)
		shin = lerpf(shin, 1.5, _crouch)
		# The foot stays level, then peels off the ground as it lifts.
		var foot := -(thigh + shin) + maxf(0.0, cos(p + 0.6)) * amp * 0.5 * (1.0 - _crouch)
		_turn(leg[0], Quaternion(Vector3.RIGHT, thigh), k)
		_turn(leg[1], Quaternion(Vector3.RIGHT, shin), k)
		_turn(leg[2], Quaternion(Vector3.RIGHT, foot), k)
	var bob := absf(sin(_phase)) * 0.06 * clampf(speed_factor, 0.0, 2.0)
	var breathe := sin(_time * 1.6) * 0.015
	_skel.set_bone_pose_position(_body, _body_rest + Vector3(0, -_hip * 0.45 * _crouch + bob + breathe, 0))
	_turn(_body, Quaternion(Vector3.BACK, sin(_phase) * 0.035 * clampf(speed_factor, 0.0, 1.5)))
	# Head: graze, sleep, roar or look about.
	var roaring := 0.0
	if _roar > 0.0:
		_roar -= dt
		var t := 1.8 - _roar
		roaring = smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(1.3, 1.8, t))
	var want_pitch := 0.0
	var want_jaw := 0.0
	if sleeping:
		want_pitch = _graze_pitch * 0.8
	elif grazing:
		want_pitch = _graze_pitch + sin(_time * 5.0) * 0.06
		want_jaw = (0.5 + 0.5 * sin(_time * 9.0)) * 0.14
	else:
		want_pitch = sin(_phase * 2.0) * 0.04 * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.7) * 0.03
		want_jaw = maxf(0.0, sin(_time * 0.37) - 0.93) * 0.8
	want_pitch = lerpf(want_pitch, -0.45, roaring)
	want_jaw = lerpf(want_jaw, 0.62 + sin(_time * 30.0) * 0.03, roaring)
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * (3.0 + roaring * 6.0)))
	_jaw_open = lerpf(_jaw_open, want_jaw, minf(1.0, dt * 10.0))
	_head_yaw = lerpf(_head_yaw, 0.0 if sleeping else clampf(look_yaw, -0.9, 0.9) * (1.0 - roaring), minf(1.0, dt * 2.5))
	_turn(_neck1, Quaternion.from_euler(Vector3(_head_pitch * 0.45, _head_yaw * 0.35, 0)))
	_turn(_neck2, Quaternion.from_euler(Vector3(_head_pitch * 0.35, _head_yaw * 0.35, 0)))
	_turn(_head, Quaternion.from_euler(Vector3(_head_pitch * 0.2, _head_yaw * 0.3, 0)))
	_turn(_jaw, Quaternion(Vector3.RIGHT, _jaw_open))
	# The tail swings in a travelling wave, lifts to roar and droops asleep.
	var sway := (0.08 + 0.06 * clampf(speed_factor, 0.0, 2.0)) * (1.0 - _crouch)
	for i in _tail.size():
		var yaw := sin(_time * 1.4 + _phase * 0.5 - i * 0.7) * sway * (0.6 + 0.25 * i)
		_turn(_tail[i], Quaternion.from_euler(Vector3(0.09 * _crouch - 0.05 * roaring, yaw, 0)))


func set_dead(instant := false) -> void:
	_dead = true
	if instant:
		_fall = 1.0
		rotation.z = PI * 0.5
		position.y = 0.8 * _size
