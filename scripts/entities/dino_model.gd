class_name DinoModel
extends Node3D

## The glances in animate() draw from their own random numbers: the simulation's must not depend on
## what is drawn (a --nodraw balance run gives the same results as one that draws). build() runs with
## or without drawing and keeps the global RNG, as several tests are tuned to that sequence.
static var _rng := RandomNumberGenerator.new()

## Skinned species assets face +Z with their feet at ground level. Imported
## walk/run cycles drive the legs on the simulation clock. The upper body
## responds independently to gaze, feeding, calls, sleep and death.

enum Attention { NEUTRAL, WATCH, INVESTIGATE, BROWSE, SWIM }

const VARIANTS := 3
## Hide warmth per model (multiplies the variant tint).
const WARMTH := {
	"hadrosaur": Vector3(1.08, 1.0, 0.82), "sauropod": Vector3(1.07, 1.0, 0.84),
	"ceratopsian": Vector3(1.04, 1.0, 0.9), "stegosaur": Vector3(1.05, 1.0, 0.86),
}
const DIR := "res://assets/models/"

## Head dip while grazing, in radians.
const GRAZE_PITCH := {
	"theropod": 0.75, "raptor": 0.75, "tyrannosaur": 0.7, "spinosaur": 0.6,
	"hadrosaur": 0.6, "ceratopsian": 0.3, "stegosaur": 0.25, "sauropod": 0.25,
	"crocodilian": 0.12, "ankylosaur": 0.2, "thescelosaur": 0.65, "pterosaur": 0.7,
}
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
var _walk: Animation
var _run: Animation
var _leg_tracks: Array = []  # [bone, walk track, run track, sleep angle, is a thigh]
var _leg_slides: Array = []  # [bone, walk track, run track, rest position]: the legs' stretch
var _walk_cadence := 1.0
var _body_rest := Vector3.ZERO
var _hip := 2.5
var _head_y := 2.0
var _graze_pitch := 0.5
var _phase := 0.0
var _stride := 0.0  # 0 standing as modeled .. 1 walking
var _time := 0.0
var _head_pitch := 0.0
var _head_yaw := 0.0
var _jaw_open := 0.0
var _crouch := 0.0
var _fall := 0.0
var _roar := 0.0
var _fish: MeshInstance3D
var _contact := 0.0
var _dead := false
var _size := 1.0
var _biped := true
var _arms: Array[int] = []        # arm_* and forearm_* bones, if any
var _body_kids: Array[int] = []   # bones parented to the body (breathing counter-scale)
var _neck_yaw := 0.0              # the neck follows the head's turn more slowly
var _glance := Vector2.ZERO       # idle look-about target (yaw, pitch)
var _glance_t := 0.0
var _tilt := 0.0
var _lean := 0.0
## How fast the animal is turning (radians a second, positive to its left),
## set by Dinosaur each frame: it banks into the turn and its head leads.
var turn_rate := 0.0
var _bank := 0.0


func build(_species: String, data: Dictionary, variant: int) -> void:
	var model := String(data["model"])
	_graze_pitch = GRAZE_PITCH.get(model, 0.6)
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
		if bn.begins_with("thigh_front"):
			_biped = false
		elif bn.begins_with("arm_") or bn.begins_with("forearm_"):
			_arms.append(i)
		if _skel.get_bone_parent(i) == _body and i != _body:
			_body_kids.append(i)
	var player := inst.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	_walk = player.get_animation("walk")
	_run = player.get_animation("run")
	for track in _walk.get_track_count():
		var path := _walk.track_get_path(track)
		var bone_name := String(path.get_subname(0))
		if _walk.track_get_type(track) == Animation.TYPE_POSITION_3D:
			var slid := _skel.find_bone(bone_name)
			_leg_slides.append([slid, track, _run.find_track(path, Animation.TYPE_POSITION_3D), _skel.get_bone_rest(slid).origin])
		if _walk.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var tuck := 1.5 if bone_name.begins_with("shin_") else -0.7
		if bone_name.begins_with("foot_"):
			tuck = -0.8
		_leg_tracks.append([_skel.find_bone(bone_name), track, _run.find_track(path, Animation.TYPE_ROTATION_3D), tuck, bone_name.begins_with("thigh_")])
	var tag := "L" if _biped else "hind_L"
	var hip_y := _skel.get_bone_global_rest(_skel.find_bone("thigh_" + tag)).origin.y
	_hip = hip_y
	_head_y = _skel.get_bone_global_rest(_head).origin.y
	# During stance the planted foot travels twice the leg's swing radius.
	var walk_stride := 2.0 * hip_y * sin(0.36) / 0.63
	_walk_cadence = float(data["walk_speed"]) / (float(data["scale"]) * walk_stride)
	_body_rest = _skel.get_bone_rest(_body).origin
	_glance_t = randf() * 3.0


## The scene and a few measurements for a model, loaded once.
static func _model(model: String) -> Dictionary:
	if _shared.has(model):
		return _shared[model]
	var scene: PackedScene = load(DIR + model + ".glb")
	# The texture's even density: meters of surface per unit of UV, from the mesh.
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
			# About 1.6 scale-texture repeats per meter of hide.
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
	m.set_shader_parameter("orm_tex", load(DIR + model + "_orm.png"))
	m.set_shader_parameter("albedo_tex", load(DIR + model + "_albedo.png"))
	m.set_shader_parameter("normal_tex", load(DIR + model + "_normal.png"))
	m.set_shader_parameter("scale_tex", Tex.scales()[0])
	m.set_shader_parameter("scale_normal", Tex.scales()[1])
	m.set_shader_parameter("detail_scale", shared["detail"])
	# Variants: the same animal a shade darker or lighter.
	var tints := [Vector3.ONE, Vector3(0.84, 0.82, 0.8), Vector3(1.1, 1.08, 1.04)]
	var tint: Vector3 = tints[variant % tints.size()]
	# The herbivores' khaki hides gray out in the haze at game distance:
	# warm them (red up, blue down) so they read as tan, like the hunters.
	tint *= WARMTH.get(model, Vector3.ONE) as Vector3
	m.set_shader_parameter("tint", tint)
	_shared[key] = m
	return m


## Height of the head above the ground as it stands, meters.
func head_height() -> float:
	return _head_y * _size


## Slows the walk cycle for a model drawn `k` times the size its species data
## says (the Titan), so its feet still hold the ground.
func stride_scale(k: float) -> void:
	_walk_cadence /= k


## Gives this one animal its own copy of the hide, tinted (the others share a
## material per variant), with room round it for a much bigger model
## and its scale pattern `finer` times as fine.
func own_hide(tint: Vector3, margin: float, finer := 3.0) -> void:
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var m := (mi.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		m.set_shader_parameter("tint", tint)
		# The scales would grow with the model: keep them nearer their size.
		m.set_shader_parameter("detail_scale", float(m.get_shader_parameter("detail_scale")) * finer)
		mi.material_override = m
		mi.extra_cull_margin = margin


## Footfalls so far: goes up by one each time a foot comes down.
func step_count() -> int:
	return floori(_phase / PI)


func set_size(s: float) -> void:
	_size = s
	scale = Vector3.ONE * s


## Throws the head up and roars for a moment.
func roar() -> void:
	if not _dead and _roar <= 0.0:
		_roar = 1.8


## A short, open-mouthed call that keeps the head turned toward a companion.
func contact_call() -> void:
	_contact = 1.0


## Turns bone b by q, a rotation about axes of the model at rest (so +X
## pitches every bone the same way however Blender rolled it).
func _turn(b: int, q: Quaternion) -> void:
	if b < 0:
		return
	var g := _grest[b]
	var want := _rest_rot[b] * (g.inverse() * q * g)
	_skel.set_bone_pose_rotation(b, want)


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool, attention := Attention.NEUTRAL, look_pitch := 0.0) -> void:
	if Game.no_draw:
		return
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
	var sf := clampf(speed_factor, 0.0, 2.2)
	var running := smoothstep(1.0, 1.8, sf)
	if moving:
		_phase += TAU * dt * _walk_cadence * sf / lerpf(1.0, 2.4, running)
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var awake := 1.0 - _crouch
	# Running bipeds lean into the stride, body level, tail out behind.
	_lean = lerpf(_lean, clampf(speed_factor - 1.0, 0.0, 1.0) * (0.07 if _biped else 0.03), minf(1.0, dt * 3.0))
	var cycle := fposmod(_phase / TAU, 1.0)
	var body_pitch := _lean + cos(_phase * 2.0) * 0.012 * sf
	# The legs follow the clips exactly while the animal moves (a pose that
	# trails behind lifts planted feet and makes the two legs differ) and
	# ease between the stride and the stance it was modeled in.
	# (a big animal takes longer over its first and last step)
	_stride = move_toward(_stride, 1.0 if moving else 0.0, dt * clampf(9.0 / maxf(_hip * _size, 0.5), 1.6, 5.0))
	var striding := smoothstep(0.0, 1.0, _stride)
	for leg: Array in _leg_tracks:
		var pose := _walk.rotation_track_interpolate(leg[1], cycle * _walk.length)
		if running > 0.0:
			pose = pose.slerp(_run.rotation_track_interpolate(leg[2], cycle * _run.length), running)
		if leg[4]:
			# The legs hang from the body bone: take its pitch back out, or a
			# leaning runner drives its leading foot into the ground.
			pose = Quaternion(Vector3.RIGHT, -body_pitch) * pose
		pose = Quaternion.IDENTITY.slerp(pose, striding).slerp(Quaternion(Vector3.RIGHT, leg[3]), _crouch)
		if attention == Attention.SWIM:
			pose = Quaternion(Vector3.RIGHT, leg[3] * 0.22 + sin(_time * 2.2 + leg[0]) * 0.09)
		_skel.set_bone_pose_rotation(leg[0], pose)
	# The clips also slide knees and ankles along their bones: both legs of a
	# pair walk at one length whatever pose each was modeled in, and a planted
	# foot stays on the ground (see tools/rigging/rig.py, stride).
	for leg: Array in _leg_slides:
		var at := _walk.position_track_interpolate(leg[1], cycle * _walk.length)
		if running > 0.0 and int(leg[2]) >= 0:
			at = at.lerp(_run.position_track_interpolate(leg[2], cycle * _run.length), running)
		_skel.set_bone_pose_position(leg[0], (leg[3] as Vector3).lerp(at, striding * (1.0 - _crouch)))
	# Weight: the body drops onto each planted foot and rides over it, and
	# rolls and sways a little toward the leg that carries it; at rest it
	# shifts slowly from foot to foot.
	var s2 := sin(_phase)
	var bob := (absf(s2) - 0.6) * 0.07 * clampf(speed_factor, 0.0, 2.0) * (_hip / 2.6)
	var sway := s2 * (0.05 if _biped else 0.025) * clampf(speed_factor, 0.0, 1.5) * (_hip / 2.6)
	var idle := (1.0 - clampf(speed_factor * 3.0, 0.0, 1.0)) * awake
	var shift := sin(_time * 0.37) * 0.6 + sin(_time * 0.23 + 1.0) * 0.4
	sway += shift * 0.025 * idle * (_hip / 2.6)
	# Breathing: the chest swells (the body bone scales a little, its child
	# bones scale back so legs and neck keep their size), slower and deeper
	# asleep.
	var br := sin(_time * lerpf(1.5, 0.9, _crouch) * (2.6 / maxf(_hip, 1.5)) ** 0.5)
	var breathe := 1.0 + br * lerpf(0.009, 0.014, _crouch)
	_skel.set_bone_pose_scale(_body, Vector3.ONE * breathe)
	for c in _body_kids:
		_skel.set_bone_pose_scale(c, Vector3.ONE / breathe)
	_skel.set_bone_pose_position(_body, _body_rest + Vector3(sway, -_hip * 0.45 * _crouch + bob + br * 0.01, 0))
	var roll := s2 * 0.04 * clampf(speed_factor, 0.0, 1.5) + shift * 0.015 * idle
	# Leaning into a turn, more the faster it goes.
	_bank = lerpf(_bank, clampf(-turn_rate * 0.1 * clampf(speed_factor, 0.0, 2.0), -0.16, 0.16), minf(1.0, dt * 4.0))
	roll += _bank
	var hips_yaw := cos(_phase) * (0.05 if _biped else 0.025) * clampf(speed_factor, 0.0, 1.5)
	_turn(_body, Quaternion.from_euler(Vector3(body_pitch, hips_yaw, roll)))
	# Head: graze, sleep, roar or look about.
	var roaring := 0.0
	if _roar > 0.0:
		_roar -= dt
		var t := 1.8 - _roar
		roaring = smoothstep(0.0, 0.35, t) * (1.0 - smoothstep(1.3, 1.8, t))
	# Idle animals glance about: a new spot every few seconds, the head
	# snapping there quickly and holding.
	_glance_t -= dt
	if _glance_t <= 0.0:
		_glance_t = _rng.randf_range(1.5, 5.0)
		_glance = Vector2(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.12, 0.2)) if _rng.randf() < 0.75 else Vector2.ZERO
	var want_pitch := 0.0
	var want_jaw := 0.0
	var want_yaw := clampf(look_yaw, -0.9, 0.9)
	if sleeping:
		want_pitch = _graze_pitch * 0.8
		want_yaw = 0.0
	elif attention == Attention.INVESTIGATE:
		# Nose down, sweeping slowly from side to side, mouth shut.
		want_pitch = _graze_pitch * (0.7 + 0.14 * sin(_time * 2.0))
		want_yaw = 0.45 * sin(_time * 1.6)
	elif attention == Attention.WATCH:
		want_pitch = -0.22
		if absf(look_yaw) < 0.01:
			want_yaw = 0.72 * sin(_time * 0.8)
	elif attention == Attention.BROWSE:
		want_pitch = -0.1 + sin(_time * 2.5) * 0.09
		want_jaw = (0.5 + 0.5 * sin(_time * 6.0)) * 0.18
	elif grazing:
		want_pitch = _graze_pitch + sin(_time * 5.0) * 0.06
		want_jaw = (0.5 + 0.5 * sin(_time * 9.0)) * 0.14
		want_yaw = sin(_time * 0.6) * 0.15
	else:
		# The head stays steady while walking: counter the body's pitch.
		want_pitch = sin(_phase * 2.0) * 0.02 * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.7) * 0.03 - body_pitch * 0.8
		want_jaw = maxf(0.0, sin(_time * 0.37) - 0.93) * 0.8
		if absf(look_yaw) < 0.01 and not moving:
			want_yaw = _glance.x
			want_pitch += _glance.y
		elif absf(look_yaw) < 0.01:
			# Walking: it looks where it is turning to before the body gets there.
			want_yaw = clampf(turn_rate * 0.45, -0.5, 0.5)
	if not sleeping and not grazing and attention != Attention.INVESTIGATE and attention != Attention.BROWSE:
		# Looking at something above or below it (positive: down).
		want_pitch += look_pitch
	if _contact > 0.0:
		_contact = maxf(0.0, _contact - dt)
		if not sleeping:
			var call_open := sin(PI * _contact)
			want_pitch -= 0.16 * call_open
			want_jaw += 0.32 * call_open
	want_pitch = lerpf(want_pitch, -0.45, roaring)
	want_jaw = lerpf(want_jaw, 0.62 + sin(_time * 30.0) * 0.03, roaring)
	want_yaw = want_yaw * (1.0 - roaring) + sin(_time * 7.0) * 0.06 * roaring
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * (3.0 + roaring * 6.0)))
	_jaw_open = lerpf(_jaw_open, want_jaw, minf(1.0, dt * 10.0))
	_head_yaw = lerpf(_head_yaw, want_yaw, minf(1.0, dt * 4.0))
	_neck_yaw = lerpf(_neck_yaw, _head_yaw, minf(1.0, dt * 1.6))
	_tilt = lerpf(_tilt, -_head_yaw * 0.25 - roll * 0.8, minf(1.0, dt * 3.0))
	# The neck carries most of a slow turn, the head leads a quick one; both
	# cancel some of the body's sway so the head stays on target.
	_turn(_neck1, Quaternion.from_euler(Vector3(_head_pitch * 0.45, _neck_yaw * 0.4 - hips_yaw * 0.6, 0)))
	_turn(_neck2, Quaternion.from_euler(Vector3(_head_pitch * 0.35, _neck_yaw * 0.35 - hips_yaw * 0.4, 0)))
	_turn(_head, Quaternion.from_euler(Vector3(_head_pitch * 0.2, _head_yaw - _neck_yaw * 0.75, _tilt)))
	_turn(_jaw, Quaternion(Vector3.RIGHT, _jaw_open))
	# The tail swings in a wave traveling back from the hips (countering
	# their turn as the animal walks), rises behind a running animal and to
	# roar, and droops asleep.
	var wag := (0.07 + 0.06 * clampf(speed_factor, 0.0, 2.0)) * awake
	for i in _tail.size():
		var lag := i * 0.7
		var yaw := sin(_time * 1.3 - lag) * wag * (0.6 + 0.25 * i) * (1.0 - 0.6 * clampf(speed_factor, 0.0, 1.0))
		yaw += -cos(_phase - lag * 0.6) * (0.05 if _biped else 0.035) * clampf(speed_factor, 0.0, 1.5) * (0.7 + 0.3 * i)
		if attention == Attention.SWIM:
			yaw += sin(_time * 2.7 - lag) * (0.12 + i * 0.035)
		var pitch := 0.09 * _crouch - 0.05 * roaring - _lean * (0.6 if i == 0 else 0.15)
		pitch += sin(_phase * 2.0 - lag) * 0.015 * sf + br * 0.006 * idle
		_turn(_tail[i], Quaternion.from_euler(Vector3(pitch, yaw, 0)))
	# Arms (the carnivores): held tucked, swinging a little against the stride.
	for i in _arms.size():
		var side := 1.0 if _skel.get_bone_name(_arms[i]).ends_with("_L") else -1.0
		var a := (-sin(_phase) * 0.12 * side * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.9 + i) * 0.03) * awake + 0.25 * _crouch
		_turn(_arms[i], Quaternion(Vector3.RIGHT, a))


## Where a bullet can strike it (Rifle), in world space, as it stands posed
## now: [center, radius, damage factor] balls along the bones. The head is
## vital (Rifle.VITAL), the chest before the hips (Rifle.CHEST), the tail
## counts for little. `g` is the animal's girth (`Dinosaur.girth`).
func hit_balls(g: float) -> Array:
	if _skel == null or _body < 0:
		return []
	var t := _skel.global_transform
	var body := t * _skel.get_bone_global_pose(_body).origin
	var neck := t * _skel.get_bone_global_pose(_neck1).origin if _neck1 >= 0 else body
	var head := t * _skel.get_bone_global_pose(_head).origin if _head >= 0 else neck
	var down := Vector3.DOWN * g * 0.25
	var out := [
		[body + down, g * 0.95, Rifle.BODY],
		[body.lerp(neck, 0.55) + down, g * 0.85, Rifle.CHEST],
		[neck.lerp(head, 0.5), maxf(0.18, g * 0.4), Rifle.NECK],
		[head, maxf(0.16, g * 0.38), Rifle.VITAL],
	]
	for k in mini(2, _tail.size()):
		out.append([t * _skel.get_bone_global_pose(_tail[k]).origin, g * (0.6 - 0.2 * k), Rifle.TAIL])
	return out


func set_dead(instant := false) -> void:
	fishing_pose(-1.0)
	_dead = true
	if instant:
		_fall = 1.0
		rotation.z = PI * 0.5
		position.y = 0.8 * _size


## A silver fish flashes at the jaw as the animal lifts its catch.
func fishing_pose(remaining: float) -> void:
	if remaining < 0.0 or remaining > 1.1:
		if _fish != null:
			_fish.hide()
		return
	if _fish == null:
		_fish = MeshInstance3D.new()
		var body := SphereMesh.new()
		body.radius = 0.15
		body.height = 0.30
		body.radial_segments = 8
		body.rings = 4
		_fish.mesh = body
		var skin := StandardMaterial3D.new()
		skin.albedo_color = Color(0.56, 0.72, 0.73)
		_fish.material_override = skin
		_skel.add_child(_fish)
		_fish.scale = Vector3(3.4, 1, 0.8)
		var tail := MeshInstance3D.new()
		var fin := PrismMesh.new()
		fin.size = Vector3(0.08, 0.30, 0.08)
		tail.mesh = fin
		tail.material_override = skin
		tail.position.x = -0.15
		_fish.add_child(tail)
	_fish.show()
	_fish.position = _skel.get_bone_global_pose(_jaw).origin + Vector3(0, -0.08, 0.35)
	_fish.rotation.z = sin(remaining * 24.0) * 0.28
