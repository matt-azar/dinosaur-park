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

## Its body against the fences (Matt, 2026-12-14: a Brachiosaurus's nose went
## 10.8 m through a fence and its tail 4.4 m), in meters at size 1, by its
## middle and heading: [trunk ahead, trunk behind, trunk to each side, head
## ahead, head to each side, tail behind, tail to each side, the neck's
## joint ahead, the tail's joint behind]. The trunk takes the legs and arms,
## the head the neck, jaw and head. Neck and tail bend at their joints (the
## bones `neck1` and `tail1`) to keep off a fence (Dinosaur.BODY_BEND), and
## the drawing bends them the same way (`fence_bend` in `animate`). Measured
## from the skinned mesh posed standing, walking, running and grazing, 3%
## added. `--demo --containtest` checks the poses stay inside.
const BODY := {
	"hadrosaur": [3.6, 1.75, 1.15, 4.65, 0.6, 6.65, 0.9, 1.97, 1.75],
	"raptor": [2.1, 1.35, 1.5, 3.5, 3.85, 7.6, 0.95, 1.36, 1.67],
	"thescelosaur": [1.15, 0.75, 0.55, 1.9, 0.35, 2.35, 0.35, 0.68, 0.64],
	"crocodilian": [3.8, 1.55, 1.6, 5.35, 0.8, 7.05, 1.25, 2.54, 0.6],
	"stegosaur": [2.85, 1.35, 1.0, 4.0, 0.6, 5.0, 1.4, 1.63, 1.11],
	"theropod": [2.1, 1.45, 0.9, 4.25, 0.65, 6.4, 1.4, 1.33, 1.94],
	"ankylosaur": [3.05, 1.25, 1.25, 3.8, 0.75, 3.95, 0.8, 1.87, 1.05],
	"ceratopsian": [3.4, 1.7, 1.3, 5.4, 1.8, 3.85, 0.65, 1.57, 1.22],
	"pterosaur": [2.9, 1.2, 1.2, 4.5, 0.65, 1.05, 0.7, 1.46, 0.31],
	"sauropod": [5.75, 2.25, 1.4, 11.3, 1.2, 7.85, 1.1, 3.16, 1.93],
	"spinosaur": [3.1, 1.2, 1.25, 6.85, 0.75, 8.05, 1.1, 2.34, 1.79],
	"tyrannosaur": [3.45, 2.15, 1.85, 6.45, 0.9, 5.4, 0.95, 2.16, 1.82],
}

## Head dip while grazing, in radians.
const GRAZE_PITCH := {
	"theropod": 0.75, "raptor": 0.75, "tyrannosaur": 0.7, "spinosaur": 0.6,
	"hadrosaur": 0.6, "ceratopsian": 0.3, "stegosaur": 0.25, "sauropod": 0.25,
	"crocodilian": 0.12, "ankylosaur": 0.2, "thescelosaur": 0.65, "pterosaur": 0.7,
}
## Planted stride multiplier, extra stance per side and lateral sway.
## The latter two are fractions of hip height. Same clips for every animal.
const GAITS := {
	"tyrannosaur": Vector3(1.00, 0.015, 0.023),
	"hadrosaur": Vector3(0.88, 0.012, 0.014),
	"raptor": Vector3(1.01, 0.0, 0.012),
	"thescelosaur": Vector3(0.98, 0.005, 0.016),
	"crocodilian": Vector3(0.84, 0.025, 0.025),
	"stegosaur": Vector3(0.78, 0.018, 0.016),
	"theropod": Vector3(0.99, 0.010, 0.018),
	"ankylosaur": Vector3(0.86, 0.022, 0.018),
	"ceratopsian": Vector3(0.90, 0.016, 0.013),
	"pterosaur": Vector3(0.92, 0.008, 0.014),
	"sauropod": Vector3(0.87, 0.014, 0.012),
	"spinosaur": Vector3(0.98, 0.012, 0.021),
}
static var _shared := {}  # model -> {"scene", "detail"}; "model:variant" -> material

## Drawing only. The hunter clears its route and resets its chase clock
## while dealing continuous damage. Give that interval discrete bites.
enum Hunt { NONE, STALK, RUSH, BITE, KILL, FEED }
# Only the two open-mouth meshes can take a wide hinge motion.
# Seconds per bite, gape, sideways pull and neck curl in radians.
const HUNT_STYLE := {
	"raptor": Vector4(0.59, 0.15, 0.18, 0.22),
	"theropod": Vector4(0.84, 0.16, 0.15, 0.19),
	"tyrannosaur": Vector4(1.12, 0.44, 0.12, 0.17),
	"spinosaur": Vector4(0.92, 0.31, 0.15, 0.14),
	"crocodilian": Vector4(1.03, 0.12, 0.28, 0.035),
	"pterosaur": Vector4(0.69, 0.09, 0.07, 0.26),
}
var _grip := 0.0
var _style := Vector4.ZERO
var _hunt := Hunt.NONE
var _hunt_s := 0.0
var _curl := 0.0

var _skel: Skeleton3D
var _rest_rot: Array[Quaternion] = []   # each bone's rest rotation (local)
var _grest: Array[Quaternion] = []      # each bone's rest rotation (model space)
var _body := -1
var _tail: Array[int] = []
var _hits: Array = []   # [bone, the prism's transform in bone space, zone, sides, widest side, lines, grid] (`_fit_hits`)
var _neck1 := -1
var _neck2 := -1
var _head := -1
var _jaw := -1
var _walk: Animation
var _run: Animation
var _leg_tracks: Array = []  # [bone, walk track, run track, sleep angle, is a thigh]
var _leg_slides: Array = []  # [bone, walk track, run track, rest position]: the legs' stretch
var _gait: Vector3
var _feet: DinoFeet
## How much foot placement applies (0..1). It fades in and out over
## `CONTACT_FADE` seconds at the near range and when lying down, so the hips
## and feet never jump in one frame. `_floor` keeps the ground while it fades out.
var _planted := 0.0
var _floor := Callable()
const CONTACT_FADE := 0.4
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
## Hit by a bullet (Matt, 2026-12-12: dinosaurs react to being shot): a jolt
## that fades in about half a second, the body jerking up and away from the
## side it was hit on, the head thrown up with the mouth open (`flinch`).
var _flinch := 0.0
var _flinch_k := 0.0
var _flinch_side := 0.0
## 0..1: how badly it favors a leg (Dinosaur.lame): the body dips and rolls
## onto the good side on every other step.
var limp := 0.0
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
# Drawing only. Pitch from speeding up or braking, yaw from the turn.
var _pace := 0.0
var _neck_lag := Vector2.ZERO
var _tail_lag := Vector2.ZERO
## Keeps its neck and tail off the fences (Dinosaur sets it; nothing for the
## giant): called with 1 (neck) or 2 (tail) and the angle, about its joint,
## the drawing would put it at, it answers the angle to draw: from the bend
## the library keeps it at as far toward that as is clear (ParkMap.body_bend).
var bend_of := Callable()
## The extra yaw at the neck's and the tail's joints that keeps them off a
## fence, radians, eased toward what `bend_of` asks for at FENCE_TURN.
var _fence := Vector2.ZERO
const FENCE_TURN := 12.0
## How much each neck bone's yaw swings the nose about the neck's joint
## (neck1, neck2, head): by how far each lies from the nose.
var _neck_w := Vector3(1.0, 0.75, 0.5)


func build(_species: String, data: Dictionary, variant: int) -> void:
	var model := String(data["model"])
	_style = HUNT_STYLE.get(model, Vector4.ZERO)
	_grip = -0.18 if model == "tyrannosaur" or model == "spinosaur" else 0.0
	_graze_pitch = GRAZE_PITCH.get(model, 0.6)
	_time = randf() * 10.0
	_phase = randf() * TAU
	var shared := _model(model)
	_hits = shared["hits"]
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
	_gait = GAITS[model]
	for leg: Array in _leg_tracks:
		if leg[4]:
			var bone: int = leg[0]
			var at := _skel.get_bone_rest(bone).origin
			at.x += _hip * _gait.y * (1.0 if _skel.get_bone_name(bone).ends_with("_L") else -1.0)
			_skel.set_bone_pose_position(bone, at)
	_head_y = _skel.get_bone_global_rest(_head).origin.y
	_neck_w = _neck_weights(model)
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
	var hits := _read_hits(model, probe)
	probe.free()
	var s := {"scene": scene, "detail": detail, "hits": hits}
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


## A bullet strikes it: strength 0..1, side -1 (hit on its left) .. 1 (right).
func flinch(strength: float, side: float) -> void:
	if _dead:
		return
	_flinch = 1.0
	_flinch_k = clampf(maxf(strength, _flinch_k * _flinch), 0.0, 1.0)
	_flinch_side = clampf(side, -1.0, 1.0)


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


## `_neck_w`: neck1 swings the nose about the neck's joint fully, neck2 and
## the head by the share of the neck's length (joint to nose, BODY) ahead of
## them, from the bones' places at rest along the body.
func _neck_weights(model: String) -> Vector3:
	var b: Array = BODY[model]
	if _neck1 < 0 or _neck2 < 0 or _head < 0 or _body < 0:
		return Vector3(1.0, 0.75, 0.5)
	var mid := _skel.get_bone_global_rest(_body).origin
	var n1 := _skel.get_bone_global_rest(_neck1).origin - mid
	var n2 := _skel.get_bone_global_rest(_neck2).origin - mid
	var hd := _skel.get_bone_global_rest(_head).origin - mid
	var fwd := Vector3(n1.x, 0.0, n1.z).normalized()
	var unit := n1.dot(fwd)
	if unit <= 0.0:
		return Vector3(1.0, 0.75, 0.5)
	# Meters at size 1 to the skeleton's units, by the neck's joint.
	var nose := float(b[3]) / float(b[7]) * unit
	var whole := nose - unit
	return Vector3(1.0, clampf((nose - n2.dot(fwd)) / whole, 0.0, 1.0), clampf((nose - hd.dot(fwd)) / whole, 0.0, 1.0))


func _hunt_stage(d: Dinosaur, swimming: bool) -> Hunt:
	if d.state == Dinosaur.State.AMBUSH:
		return Hunt.RUSH
	if d.state == Dinosaur.State.HUNT:
		if d.stalking:
			return Hunt.STALK
		# Finish closing even if the prey slips out on the next tick.
		if _hunt == Hunt.BITE and _hunt_s < _style.x * 0.45:
			return Hunt.BITE
		if d._hunt_t == 0.0 and d._menace_t <= 0.0 and (swimming or d._route.is_empty()) \
				and is_instance_valid(d._target) and d._flat_dist(d._target.position) < d.rush_reach():
			return Hunt.BITE
		return Hunt.RUSH
	if d.state == Dinosaur.State.TO_FOOD or d.state == Dinosaur.State.EAT:
		if d._food_kind == "carcass" or d._food_kind == "goat":
			if _hunt == Hunt.BITE or _hunt == Hunt.RUSH or (_hunt == Hunt.KILL and _hunt_s < _style.x):
				return Hunt.KILL
			if d.state == Dinosaur.State.EAT:
				return Hunt.FEED
	return Hunt.NONE


## Pitch, gape, yaw and extra bend at the root of the neck. Counter
## that bend at the skull so a low stalk keeps the eyes level.
func _hunt_pose(yaw: float, pitch: float) -> Vector4:
	var dip := _graze_pitch * 1.22
	var t := _hunt_s / _style.x
	var aim := clampf(pitch, -0.15, dip * 0.55)
	match _hunt:
		Hunt.STALK:
			return Vector4(0.28 * dip, 0.0, yaw, _style.w)
		Hunt.RUSH:
			return Vector4(aim - 0.12, _style.y * 0.32, yaw, _style.w * 0.45)
		Hunt.BITE:
			var phase := fposmod(t, 1.0)
			var open := smoothstep(0.0, 0.17, phase) * (1.0 - smoothstep(0.23, 0.36, phase))
			var strike := smoothstep(0.13, 0.34, phase) * (1.0 - smoothstep(0.48, 0.85, phase))
			var pull := smoothstep(0.34, 0.56, phase) * (1.0 - smoothstep(0.58, 0.95, phase))
			return Vector4(aim - 0.24 * open + (dip * 0.86 - aim) * strike, _style.y * open + _grip * strike,
					yaw + _style.z * pull, _style.w * (strike - open) * 0.45)
		Hunt.KILL:
			var wrench := sin(t * TAU) * (1.0 - smoothstep(0.55, 1.0, t))
			return Vector4(dip * (0.84 - 0.5 * sin(t * PI)), _grip, _style.z * 1.6 * wrench, 0.0)
	# Take hold low, pull up to one side, swallow and reach down again.
	var phase := fposmod(t * 0.5, 1.0)
	var grip := smoothstep(0.0, 0.12, phase) * (1.0 - smoothstep(0.15, 0.25, phase))
	var lift := smoothstep(0.26, 0.51, phase) * (1.0 - smoothstep(0.68, 1.0, phase))
	var chew := sin(PI * smoothstep(0.53, 0.72, phase))
	return Vector4(dip * (1.0 - lift * 0.72) - 0.12 * lift, _style.y * (0.44 * grip + 0.22 * chew) + _grip * lift,
			_style.z * lift * cos(floorf(t * 0.5) * PI), _style.w * (1.0 - lift) * 0.85)


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool, attention := Attention.NEUTRAL, look_pitch := 0.0, floor_y := Callable()) -> void:
	if Game.no_draw:
		return
	if _dead:
		_feet = null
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
		# Limit the bob and sway, but never the ground distance covered by the legs.
		# With no foot placement the unmodified clips need their baked stride.
		var stride := _gait.x if floor_y.is_valid() else 1.0
		_phase += TAU * dt * _walk_cadence * speed_factor / (stride * lerpf(1.0, 2.4, running))
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var awake := 1.0 - _crouch
	# Running bipeds lean into the stride, body level, tail out behind.
	_lean = lerpf(_lean, clampf(speed_factor - 1.0, 0.0, 1.0) * (0.07 if _biped else 0.03), minf(1.0, dt * 3.0))
	var cycle := fposmod(_phase / TAU, 1.0)
	var body_pitch := _lean + cos(_phase * 2.0) * 0.012 * sf
	# A jolt from a hit: fast up, slow back (`flinch`).
	var jolt := 0.0
	if _flinch > 0.0:
		_flinch = maxf(0.0, _flinch - dt * 2.0)
		var ft := 1.0 - _flinch
		jolt = smoothstep(0.0, 0.08, ft) * (1.0 - smoothstep(0.08, 1.0, ft)) * _flinch_k
		body_pitch -= 0.16 * jolt
	# Start with the clips at the current phase (a pose that
	# trails behind lifts planted feet and makes the two legs differ) and
	# ease between the stride and the stance it was modeled in.
	# (a big animal takes longer over its first and last step)
	# (and half as fast again over the last one: the legs settle into the
	# stance rather than snapping to it when the clock stops)
	_stride = move_toward(_stride, 1.0 if moving else 0.0, dt * clampf(9.0 / maxf(_hip * _size, 0.5), 1.6, 5.0) * (1.0 if moving else 0.5))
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
	# Favoring a leg: on the bad leg's step the body drops and rolls away from it.
	var hitch := maxf(0.0, sin(_phase)) * limp * clampf(sf, 0.0, 1.5) if moving else 0.0
	bob -= 0.06 * hitch * (_hip / 2.6)
	var sway := s2 * _gait.z * _hip * clampf(speed_factor, 0.0, 1.5)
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
	roll += 0.09 * hitch - 0.14 * jolt * _flinch_side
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
	var curl := 0.0
	if _style.x > 0.0:
		var hunter := get_parent() as Dinosaur
		var stage := _hunt_stage(hunter, attention == Attention.SWIM) if hunter != null else Hunt.NONE
		if stage != _hunt:
			_hunt = stage
			_hunt_s = 0.0
		_hunt_s += dt
	if _hunt != Hunt.NONE:
		var pose := _hunt_pose(want_yaw, look_pitch)
		want_pitch = pose.x
		want_jaw = pose.y
		want_yaw = pose.z
		curl = pose.w
	elif sleeping:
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
	if _hunt == Hunt.NONE and not sleeping and not grazing and attention != Attention.INVESTIGATE and attention != Attention.BROWSE:
		# Looking at something above or below it (positive: down).
		want_pitch += look_pitch
	if _contact > 0.0:
		_contact = maxf(0.0, _contact - dt)
		if not sleeping:
			var call_open := sin(PI * _contact)
			want_pitch -= 0.16 * call_open
			want_jaw += 0.32 * call_open
	want_pitch = lerpf(want_pitch, -0.45, roaring)
	want_pitch -= 0.5 * jolt
	want_jaw += 0.4 * jolt
	want_jaw = lerpf(want_jaw, 0.62 + sin(_time * 30.0) * 0.03, roaring)
	want_yaw = want_yaw * (1.0 - roaring) + sin(_time * 7.0) * 0.06 * roaring
	var hunting := _hunt != Hunt.NONE
	_curl = lerpf(_curl, curl, minf(1.0, dt * 12.0))
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * ((14.0 if hunting else 3.0) + roaring * 6.0 + jolt * 20.0)))
	_jaw_open = lerpf(_jaw_open, want_jaw, minf(1.0, dt * (24.0 if hunting else 10.0)))
	_head_yaw = lerpf(_head_yaw, want_yaw, minf(1.0, dt * (14.0 if hunting else 4.0)))
	_neck_yaw = lerpf(_neck_yaw, _head_yaw, minf(1.0, dt * 1.6))
	_tilt = lerpf(_tilt, -_head_yaw * 0.25 - roll * 0.8, minf(1.0, dt * 3.0))
	# A turn reaches the shoulders first and the tail later. Once the pace
	# settles, the extra pitch dies away, even at a sustained run.
	_pace = lerpf(_pace, sf, 1.0 - exp(-5.0 * dt))
	var impulse := Vector2(clampf(_pace - sf, -1.0, 1.0) * 0.055, clampf(-turn_rate * 0.08, -0.12, 0.12))
	if sleeping or attention == Attention.SWIM:
		impulse = Vector2.ZERO
	_neck_lag = _neck_lag.lerp(impulse, 1.0 - exp(-11.0 * dt))
	_tail_lag = _tail_lag.lerp(_neck_lag, 1.0 - exp(-5.0 * dt))
	# The neck carries most of a slow turn, the head leads a quick one; both
	# cancel some of the body's sway so the head stays on target.
	var y1 := _neck_yaw * 0.4 - hips_yaw * 0.6 + _neck_lag.y
	var y2 := _neck_yaw * 0.35 - hips_yaw * 0.4
	var y3 := _head_yaw - _neck_yaw * 0.75 - _neck_lag.y
	# The tail swings in a wave traveling back from the hips (countering
	# their turn as the animal walks), rises behind a running animal and to
	# roar, and droops asleep.
	var wag := (0.07 + 0.06 * clampf(speed_factor, 0.0, 2.0)) * awake
	var tail_yaw: Array[float] = []
	var tail_pitch: Array[float] = []
	var tail_at := hips_yaw
	for i in _tail.size():
		var lag := i * 0.7
		var yaw := sin(_time * 1.3 - lag) * wag * (0.6 + 0.25 * i) * (1.0 - 0.6 * clampf(speed_factor, 0.0, 1.0))
		yaw += -cos(_phase - lag * 0.6) * (0.05 if _biped else 0.035) * clampf(speed_factor, 0.0, 1.5) * (0.7 + 0.3 * i)
		if attention == Attention.SWIM:
			yaw += sin(_time * 2.7 - lag) * (0.12 + i * 0.035)
		var pitch := 0.09 * _crouch - 0.05 * roaring - _lean * (0.6 if i == 0 else 0.15)
		pitch += sin(_phase * 2.0 - lag) * 0.015 * sf + br * 0.006 * idle
		yaw += _tail_lag.y * 0.65
		pitch += _tail_lag.x * 0.4
		tail_yaw.append(yaw)
		tail_pitch.append(pitch)
		tail_at += yaw * float(_tail.size() - i) / _tail.size()
	# Near a fence the neck and tail bend at their joints just enough to keep
	# off it: the angle the bones above would put the nose (and the tail's
	# tip) at, about the joint, against the nearest the fences allow.
	var want := Vector2.ZERO
	if bend_of.is_valid():
		var neck_at := hips_yaw + y1 + y2 * _neck_w.y + y3 * _neck_w.z
		want = Vector2(float(bend_of.call(1, neck_at)) - neck_at, float(bend_of.call(2, tail_at)) - tail_at)
	_fence = _fence.move_toward(want, dt * FENCE_TURN)
	_turn(_neck1, Quaternion.from_euler(Vector3(_head_pitch * 0.45 + _curl + _neck_lag.x, y1 + _fence.x, 0)))
	_turn(_neck2, Quaternion.from_euler(Vector3(_head_pitch * 0.35, y2, 0)))
	_turn(_head, Quaternion.from_euler(Vector3(_head_pitch * 0.2 - _curl - _neck_lag.x, y3, _tilt)))
	_turn(_jaw, Quaternion(Vector3.RIGHT, _jaw_open))
	for i in _tail.size():
		_turn(_tail[i], Quaternion.from_euler(Vector3(tail_pitch[i], tail_yaw[i] + (_fence.y if i == 0 else 0.0), 0)))
	# Arms (the carnivores): held tucked, swinging a little against the stride.
	for i in _arms.size():
		var side := 1.0 if _skel.get_bone_name(_arms[i]).ends_with("_L") else -1.0
		var a := (-sin(_phase) * 0.12 * side * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.9 + i) * 0.03) * awake + 0.25 * _crouch
		_turn(_arms[i], Quaternion(Vector3.RIGHT, a))
	if floor_y.is_valid():
		_floor = floor_y
	var contact := 1.0 if floor_y.is_valid() and _crouch < 0.01 and not sleeping else 0.0
	_planted = move_toward(_planted, contact, dt / CONTACT_FADE)
	if _planted > 0.0 and _floor.is_valid():
		if _feet == null:
			_feet = DinoFeet.new(_skel)
		_feet.plant(_skel, _floor, _phase / TAU, running, striding, _hip, smoothstep(0.0, 1.0, _planted))
	else:
		_feet = null
		_floor = Callable()


## Where a bullet can strike it (Rifle), in world space, as it stands posed
## now: a shape per slice of each bone (`_fit_hits`), as [middle, outer radius,
## zone, Transform3D, outline sides, the picture's edge for drawing (only with
## `lines`), the picture]. The zone is the damage factor (Rifle.VITAL the head).
func hit_shapes(lines := false) -> Array:
	if _skel == null or _hits.is_empty():
		return []
	var t := _skel.global_transform
	var out := []
	for h: Array in _hits:
		if lines and (h[5] as PackedVector2Array).is_empty():
			h[5] = grid_lines(h[6])
		var shape: Transform3D = t * _skel.get_bone_global_pose(h[0]) * (h[1] as Transform3D)
		var r := sqrt(shape.basis.x.length_squared() + shape.basis.y.length_squared() * float(h[4]) * float(h[4]))
		out.append([shape.origin, r, h[2], shape, h[3], h[5], h[6]])
	return out


## Where a ray first strikes the animal as it is posed now: [distance, zone],
## or an empty array for a miss. The zone is that of the first shape the ray
## enters, except that the head wins wherever the ray reaches it before leaving
## that first shape: the head overlaps the neck and the jaw, and a shot that
## goes into the skull is a head shot (Matt, 2026-12-12: "the head is the most
## important by far").
func ray_hit(from: Vector3, dir: Vector3, reach: float) -> Array:
	var first := reach
	var first_out := -1.0
	var zone := -1.0
	var head := -1.0
	for ball: Array in hit_shapes():
		var c: Vector3 = ball[0]
		var r: float = ball[1]
		var along := (c - from).dot(dir)
		if along < -r or along > reach + r or (from + dir * along).distance_squared_to(c) > r * r:
			continue
		var span := ray_span(from, dir, ball[3], ball[4], ball[6])
		if span.x < 0.0 or span.x >= reach:
			continue
		if float(ball[2]) >= Rifle.VITAL and (head < 0.0 or span.x < head):
			head = span.x
		if span.x < first:
			first = span.x
			first_out = span.y
			zone = ball[2]
	if zone < 0.0:
		return []
	if head >= 0.0 and head <= first_out:
		zone = Rifle.VITAL
	return [first, zone]


## Where a ray enters and leaves a hit shape, as distances along it, or
## (-1, -1) for a miss. A shape is a prism under its transform: along x from
## -1 to 1 (its slice of the bone), and across (y, z) first the many-sided outline
## whose side `k` lies `sides[k]` out from the middle in the direction
## `HIT_DIRS[k]`, then the slice's own picture (`grid`).
static func ray_span(from: Vector3, dir: Vector3, shape: Transform3D, sides: PackedFloat32Array, grid := []) -> Vector2:
	var inv := shape.affine_inverse()
	var o := inv * from
	var d := inv.basis * dir
	var t0 := 0.0
	var t1 := INF
	if absf(d.x) < 1e-9:
		if absf(o.x) > 1.0:
			return Vector2(-1, -1)
	else:
		var e0 := (-1.0 - o.x) / d.x
		var e1 := (1.0 - o.x) / d.x
		t0 = maxf(t0, minf(e0, e1))
		t1 = minf(t1, maxf(e0, e1))
	for k in sides.size():
		var n: Vector2 = HIT_DIRS[k]
		var gap := sides[k] - (n.x * o.y + n.y * o.z)
		var rate := n.x * d.y + n.y * d.z
		if absf(rate) < 1e-9:
			if gap < 0.0:
				return Vector2(-1, -1)
		elif rate > 0.0:
			t1 = minf(t1, gap / rate)
		else:
			t0 = maxf(t0, gap / rate)
		if t0 > t1:
			return Vector2(-1, -1)
	if grid.is_empty():
		return Vector2(t0, t1)
	# Inside the outline, the slice's own picture: the cells of a grid across it
	# that the model fills, so the air between two horns, two rows of plates or
	# under a wing is not struck. The line is walked across it half a cell at a time.
	var n: int = grid[0]
	var du: float = grid[3]
	var dv: float = grid[4]
	var bits: PackedByteArray = grid[5]
	var gu := (o.y + d.y * t0 - float(grid[1])) / du
	var gv := (o.z + d.z * t0 - float(grid[2])) / dv
	var su := d.y * (t1 - t0) / du
	var sv := d.z * (t1 - t0) / dv
	var steps := clampi(ceili(maxf(absf(su), absf(sv)) * 2.0), 1, 4 * n)
	var first := -1.0
	var last := -1.0
	for i in steps + 1:
		var f := float(i) / steps
		var cu := int(floor(gu + su * f))
		var cv := int(floor(gv + sv * f))
		if cu < 0 or cv < 0 or cu >= n or cv >= n or bits[cv * n + cu] == 0:
			continue
		last = t0 + (t1 - t0) * f
		if first < 0.0:
			first = last
	if first < 0.0:
		return Vector2(-1, -1)
	return Vector2(first, last)


## Fits the hit shapes to a model's own mesh, once per model (Matt,
## 2026-12-12: "make sure they're tightly tied to the models", "the head is the
## most important by far"). Every vertex belongs to the bone that weighs on it
## most. A bone's vertices, in that bone's own space as the skin binds them, are
## parted into the pieces the mesh's triangles join and each piece is cut into
## slices along its longest line. Each slice is a prism: as long as the slice,
## so the slices leave no gap between them, and across it a picture of the
## slice's own points, a grid of cells filled where the model is (`_slices`),
## so a boxy skull, a tall sail, two rows of plates and a round belly are each
## fitted as they are and the air between horns is left out. The shapes ride on the bones as posed, so
## they follow the walk, the run, grazing, lying down, swimming and the fall of
## a dead animal. `hit_shapes` gives each as [middle, outer radius, zone,
## Transform3D, sides, lines, grid], `ray_hit` is the test the rifle uses,
## `--hitballs` draws them over the animals, `--hittest` measures them against
## the mesh and `--bakehits` writes them to the files a load reads.
const HIT_SIDES := 12
const HIT_KEEP := 1.0      # share of a slice's points inside each side of its outline: all of them
const HIT_SLICES := 16     # most slices to a bone
const HEAD_SLICES := 16
const HIT_PIECE := 120     # a piece of a bone with fewer points than this joins the bone's largest
const HIT_PIECE_SLICES := 4
const HITS_PATH := "res://assets/models/%s.hits"
const HITS_VERSION := 2
## The top of the neck counts as the head (Matt, 2026-12-12: "for a lot of the
## dinosaurs, the top of the neck should count as the head. It's currently too
## hard to get headshots"): a neck slice whose middle lies within HEAD_NECK of
## the skull's length of the head bone, but at least NECK_TOP and at most
## NECK_MOST of the neck's length, is `Rifle.VITAL`. So a Brachiosaurus's top
## third (about 2.6 m of its 7.8 at the model's size) and a raptor's top half.
## Our reading of "top": the end by the head.
const NECK_TOP := 0.34
const NECK_MOST := 0.55
const HEAD_NECK := 0.8
const HIT_GRID := 24       # most cells across a slice's picture
const HIT_PER_CELL := 16   # points of a slice to a cell across, so the skin's ring has no gaps
static var HIT_DIRS: Array[Vector2] = _hit_dirs()


static func _hit_dirs() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for k in HIT_SIDES:
		out.append(Vector2.from_angle(TAU * k / HIT_SIDES))
	return out


static func _fit_hits(probe: Node) -> Array:
	var sks := probe.find_children("*", "Skeleton3D", true, false)
	var mis := probe.find_children("*", "MeshInstance3D", true, false)
	if sks.is_empty() or mis.is_empty():
		return []
	var sk := sks[0] as Skeleton3D
	var mi := mis[0] as MeshInstance3D
	if mi.skin == null:
		return []
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var index: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var per := bones.size() / maxi(verts.size(), 1)
	var skin := mi.skin
	var to_bone := {}   # skin index -> [skeleton bone, bind]
	for i in skin.get_bind_count():
		var b := skin.get_bind_bone(i)
		if b < 0:
			b = sk.find_bone(skin.get_bind_name(i))
		to_bone[i] = [b, skin.get_bind_pose(i)]
	# Each vertex's bone, and the vertices that share a place (the mesh is cut
	# along its picture's seams) as one.
	var owner := PackedInt32Array()
	var root := PackedInt32Array()
	owner.resize(verts.size())
	root.resize(verts.size())
	var place := {}
	for v in verts.size():
		var top := 0
		for j in range(1, per):
			if weights[v * per + j] > weights[v * per + top]:
				top = j
		owner[v] = bones[v * per + top]
		var key := Vector3i(verts[v] * 20000.0)
		if place.has(key) and owner[place[key]] == owner[v]:
			root[v] = place[key]
		else:
			place[key] = v
			root[v] = v
	# Pieces: vertices of one bone joined by the mesh's own triangles. A bone
	# may weigh on parts that do not touch (a thigh and the plates above it):
	# each is fitted by itself, or the shapes would span the air between them.
	for f in range(0, index.size() - 2, 3):
		for e in 3:
			var a := index[f + e]
			var b := index[f + (e + 1) % 3]
			if owner[a] != owner[b]:
				continue
			while root[a] != a:
				root[a] = root[root[a]]
				a = root[a]
			while root[b] != b:
				root[b] = root[root[b]]
				b = root[b]
			if a != b:
				root[b] = a
	# The top of the neck is a piece of its own, fitted as head (`NECK_TOP`):
	# its key is the vertex's piece plus the vertex count.
	var nv := verts.size()
	var top := neck_top(sk, mi)
	var top_at := Vector3(top.y, top.z, top.w)
	var groups := {}    # piece -> PackedVector3Array in its bone's space
	var key := PackedInt32Array()   # each vertex's piece
	key.resize(nv)
	for v in verts.size():
		var a := v
		while root[a] != a:
			a = root[a]
		root[v] = a
		key[v] = a
		if not to_bone.has(owner[v]):
			continue
		if top.x > 0.0 and verts[v].distance_to(top_at) < top.x and _zone_of(sk.get_bone_name(to_bone[owner[v]][0])) == Rifle.NECK:
			a += nv
			key[v] = a
		if not groups.has(a):
			groups[a] = PackedVector3Array()
		groups[a].append((to_bone[owner[v]][1] as Transform3D) * verts[v])
	# The middle of every edge and face that lies in one piece too, so a slice
	# with few vertices still knows how far it reaches every way.
	for f in range(0, index.size() - 2, 3):
		var i0 := index[f]
		var i1 := index[f + 1]
		var i2 := index[f + 2]
		var piece := key[i0]
		if key[i1] != piece or key[i2] != piece or not groups.has(piece):
			continue
		var bind: Transform3D = to_bone[owner[i0]][1]
		var p0 := bind * verts[i0]
		var p1 := bind * verts[i1]
		var p2 := bind * verts[i2]
		var g: PackedVector3Array = groups[piece]
		g.append((p0 + p1) * 0.5)
		g.append((p1 + p2) * 0.5)
		g.append((p2 + p0) * 0.5)
		g.append((p0 + p1 + p2) / 3.0)
		groups[piece] = g
	# A bone's small pieces (a claw, a tooth, a sliver along a seam) go in with its largest.
	var largest := {}   # bone (plus 100000 for a neck's top) -> piece
	for piece: int in groups:
		var b: int = to_bone[owner[piece % nv]][0] + (100000 if piece >= nv else 0)
		if not largest.has(b) or (groups[piece] as PackedVector3Array).size() > (groups[largest[b]] as PackedVector3Array).size():
			largest[b] = piece
	for piece: int in groups.keys():
		var b: int = to_bone[owner[piece % nv]][0] + (100000 if piece >= nv else 0)
		var pts: PackedVector3Array = groups[piece]
		if piece != largest[b] and pts.size() < HIT_PIECE:
			var g: PackedVector3Array = groups[largest[b]]
			g.append_array(pts)
			groups[largest[b]] = g
			groups.erase(piece)
	var body := sk.find_bone("body")
	var body_z := sk.get_bone_global_rest(body).origin.z if body >= 0 else 0.0
	var out := []
	for piece: int in groups:
		var b: int = to_bone[owner[piece % nv]][0]
		var zone := Rifle.VITAL if piece >= nv else _zone_of(sk.get_bone_name(b))
		if zone < 0.0:
			continue
		var pts: PackedVector3Array = groups[piece]
		if pts.size() < 8:
			continue
		var head := zone == Rifle.VITAL
		var most := HEAD_SLICES if head else HIT_SLICES
		if piece != largest[b + (100000 if piece >= nv else 0)]:
			most = HIT_PIECE_SLICES
		for ball: Array in _slices(pts, most):
			var z := zone
			if b == body:
				# The body's front half is the chest (heart and lungs), the rest belly and hips.
				var at := sk.get_bone_global_rest(b) * (ball[0] as Transform3D).origin
				z = Rifle.CHEST if at.z > body_z else Rifle.BODY
			out.append([b, ball[0], z, ball[1], ball[2], ball[3], ball[4]])
	return out


## (reach, head bone's place x, y, z) in the model's rest space for
## `NECK_TOP`, or reach 0 for a model without a neck or head. `--hittest` uses
## it too, to count what it sees of the top of the neck as head.
static func neck_top(sk: Skeleton3D, mi: MeshInstance3D) -> Vector4:
	var hb := sk.find_bone("head")
	if hb < 0 or mi.skin == null:
		return Vector4.ZERO
	var head := sk.get_bone_global_rest(hb).origin
	# The neck's length: from its first bone to the head, bone by bone.
	var chain: Array[Vector3] = []
	var b := sk.get_bone_parent(hb)
	while b >= 0 and sk.get_bone_name(b).begins_with("neck"):
		chain.push_front(sk.get_bone_global_rest(b).origin)
		b = sk.get_bone_parent(b)
	if chain.is_empty():
		return Vector4.ZERO
	chain.append(head)
	var neck := 0.0
	for i in range(1, chain.size()):
		neck += chain[i].distance_to(chain[i - 1])
	# The skull's length: the furthest point the head bone carries from it.
	var bind := -1
	for i in mi.skin.get_bind_count():
		if mi.skin.get_bind_bone(i) == hb or (mi.skin.get_bind_bone(i) < 0 and mi.skin.get_bind_name(i) == "head"):
			bind = i
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / maxi(verts.size(), 1)
	var skull := 0.0
	for v in verts.size():
		var top := 0
		for j in range(1, per):
			if weights[v * per + j] > weights[v * per + top]:
				top = j
		if bones[v * per + top] == bind:
			skull = maxf(skull, verts[v].distance_to(head))
	return Vector4(clampf(skull * HEAD_NECK, neck * NECK_TOP, neck * NECK_MOST), head.x, head.y, head.z)


static func _zone_of(bone: String) -> float:
	if bone == "head" or bone == "jaw":
		return Rifle.VITAL
	if bone.begins_with("neck"):
		return Rifle.NECK
	if bone == "body":
		return Rifle.BODY
	if bone.begins_with("tail"):
		return Rifle.TAIL
	if bone.begins_with("thigh") or bone.begins_with("shin") or bone.begins_with("foot") or bone.begins_with("arm") or bone.begins_with("forearm"):
		return Rifle.LIMB
	return -1.0


## Prisms along a cloud of points: cut along its longest line into slices
## about a quarter as long as the cloud is thick. Each: [transform (x along the
## line, half the slice long; y and z across, in the cloud's own units), how far
## out each of the `HIT_SIDES` sides lies, the furthest of them, an empty array
## (the picture's edge, made when drawn), the picture: cells a side, where it
## starts in (y, z), a cell's size each way, the cells].
static func _slices(pts: PackedVector3Array, most: int) -> Array:
	var mid := Vector3.ZERO
	for p in pts:
		mid += p
	mid /= pts.size()
	var cov := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	for p in pts:
		var d := p - mid
		cov.x += d * d.x
		cov.y += d * d.y
		cov.z += d * d.z
	# The longest line: power iteration on the spread.
	var axis := Vector3(1, 0.7, 0.4).normalized()
	for _i in 32:
		var nx := cov * axis
		if nx.length_squared() < 1e-12:
			break
		axis = nx.normalized()
	var u0 := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var v0 := axis.cross(u0)
	var along := PackedFloat32Array()
	var pu := PackedFloat32Array()
	var pv := PackedFloat32Array()
	var side := PackedFloat32Array()
	for p in pts:
		var d := p - mid
		along.append(d.dot(axis))
		pu.append(d.dot(u0))
		pv.append(d.dot(v0))
		side.append(Vector2(d.dot(u0), d.dot(v0)).length())
	var lo := _quantile(along, 0.002)
	var hi := _quantile(along, 0.998)
	var thick := _quantile(side, 0.75) * 2.0
	var n := clampi(roundi(4.0 * (hi - lo) / maxf(thick, 0.001)), 1, most)
	var step := (hi - lo) / n
	var out := []
	for k in n:
		var a0 := lo + step * k
		var a1 := a0 + step
		var su := PackedFloat32Array()
		var sv := PackedFloat32Array()
		var mu := 0.0
		var mv := 0.0
		for i in pts.size():
			# The first and last slices take the few points beyond the ends too.
			if (along[i] >= a0 or k == 0) and (along[i] < a1 or k == n - 1):
				su.append(pu[i])
				sv.append(pv[i])
				mu += pu[i]
				mv += pv[i]
		if su.size() < 6:
			continue
		mu /= su.size()
		mv /= su.size()
		var sides := PackedFloat32Array()
		var widest := 0.0
		var proj := PackedFloat32Array()
		proj.resize(su.size())
		for j in HIT_SIDES:
			var dir: Vector2 = HIT_DIRS[j]
			for i in su.size():
				proj[i] = (su[i] - mu) * dir.x + (sv[i] - mv) * dir.y
			var h := maxf(_quantile(proj, HIT_KEEP), 0.004)
			sides.append(h)
			widest = maxf(widest, h)
		# A many-sided outline's corner lies further out than its sides.
		widest /= cos(PI / HIT_SIDES)
		var half := maxf(step * 0.5, 0.004)
		var center := mid + axis * (a0 + step * 0.5) + u0 * mu + v0 * mv
		# The slice's picture: a grid across it, a cell filled where the model is.
		# The points lie on the skin, so the cells they fall in ring the slice,
		# and what cannot be reached from outside the ring is inside it.
		var umin := INF
		var umax := -INF
		var vmin := INF
		var vmax := -INF
		for i in su.size():
			umin = minf(umin, su[i])
			umax = maxf(umax, su[i])
			vmin = minf(vmin, sv[i])
			vmax = maxf(vmax, sv[i])
		var gn := clampi(su.size() / HIT_PER_CELL, 6, HIT_GRID)
		var du := maxf((umax - umin) / gn, 0.002)
		var dv := maxf((vmax - vmin) / gn, 0.002)
		var gm := gn + 2
		var cells := PackedByteArray()
		cells.resize(gm * gm)
		for i in su.size():
			var cu := clampi(int((su[i] - umin) / du), 0, gn - 1) + 1
			var cv := clampi(int((sv[i] - vmin) / dv), 0, gn - 1) + 1
			cells[cv * gm + cu] = 1
		var todo := PackedInt32Array([0])
		cells[0] = 2
		while not todo.is_empty():
			var c := todo[todo.size() - 1]
			todo.resize(todo.size() - 1)
			var cx := c % gm
			var cy := c / gm
			if cx > 0 and cells[c - 1] == 0:
				cells[c - 1] = 2
				todo.append(c - 1)
			if cx < gm - 1 and cells[c + 1] == 0:
				cells[c + 1] = 2
				todo.append(c + 1)
			if cy > 0 and cells[c - gm] == 0:
				cells[c - gm] = 2
				todo.append(c - gm)
			if cy < gm - 1 and cells[c + gm] == 0:
				cells[c + gm] = 2
				todo.append(c + gm)
		var bits := PackedByteArray()
		bits.resize(gn * gn)
		for cy in gn:
			for cx in gn:
				if cells[(cy + 1) * gm + cx + 1] != 2:
					bits[cy * gn + cx] = 1
		out.append([Transform3D(Basis(axis * half, u0, v0), center), sides, widest, PackedVector2Array(), [gn, umin - mu, vmin - mv, du, dv, bits]])
	return out


## The edge of a slice's picture (`grid`: cells across, where it starts, a
## cell's size, the cells), as pairs of points, for drawing.
static func grid_lines(grid: Array) -> PackedVector2Array:
	var n: int = grid[0]
	var at := Vector2(grid[1], grid[2])
	var du: float = grid[3]
	var dv: float = grid[4]
	var bits: PackedByteArray = grid[5]
	var lines := PackedVector2Array()
	for cy in n:
		for cx in n:
			if bits[cy * n + cx] == 0:
				continue
			var a := at + Vector2(cx * du, cy * dv)
			if cx == 0 or bits[cy * n + cx - 1] == 0:
				lines.append(a)
				lines.append(a + Vector2(0, dv))
			if cx == n - 1 or bits[cy * n + cx + 1] == 0:
				lines.append(a + Vector2(du, 0))
				lines.append(a + Vector2(du, dv))
			if cy == 0 or bits[(cy - 1) * n + cx] == 0:
				lines.append(a)
				lines.append(a + Vector2(du, 0))
			if cy == n - 1 or bits[(cy + 1) * n + cx] == 0:
				lines.append(a + Vector2(0, dv))
				lines.append(a + Vector2(du, dv))
	return lines


## The hit shapes of a model: read from `assets/models/<model>.hits` when that
## was fitted to this very mesh (`--bakehits` writes them: fitting takes about
## half a second a species, too long for every load), else fitted now.
static func _read_hits(model: String, probe: Node) -> Array:
	var sks := probe.find_children("*", "Skeleton3D", true, false)
	var mis := probe.find_children("*", "MeshInstance3D", true, false)
	if sks.is_empty() or mis.is_empty():
		return []
	var sk := sks[0] as Skeleton3D
	var count := ((mis[0] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var path := HITS_PATH % model
	if FileAccess.file_exists(path):
		var f := FileAccess.open_compressed(path, FileAccess.READ)
		if f != null:
			var d: Variant = f.get_var()
			if d is Dictionary and int(d.get("verts", -1)) == count and int(d.get("version", 0)) == HITS_VERSION:
				var out := []
				for h: Array in d["shapes"]:
					var b := sk.find_bone(h[0])
					if b >= 0:
						out.append([b, h[1], h[2], h[3], h[4], PackedVector2Array(), h[5]])
				return out
	return _fit_hits(probe)


## Fits every model's hit shapes and writes them beside the models (`--bakehits`).
## Run it after a model's mesh or skin changes: a file fitted to another mesh is
## not used.
static func bake_hits() -> void:
	for sp: String in Game.SPECIES:
		var model: String = Game.SPECIES[sp]["model"]
		var scene: PackedScene = load("res://assets/models/%s.glb" % model)
		var probe := scene.instantiate()
		var sk := probe.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var count := ((probe.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var shapes := []
		for h: Array in _fit_hits(probe):
			shapes.append([sk.get_bone_name(h[0]), h[1], h[2], h[3], h[4], h[6]])
		var f := FileAccess.open_compressed(HITS_PATH % model, FileAccess.WRITE)
		f.store_var({"version": HITS_VERSION, "verts": count, "shapes": shapes})
		f.close()
		print("BAKEHITS %s: %d shapes, %d bytes" % [model, shapes.size(), FileAccess.get_file_as_bytes(HITS_PATH % model).size()])
		probe.free()


static func _quantile(v: PackedFloat32Array, q: float) -> float:
	if v.is_empty():
		return 0.0
	var s := v.duplicate()
	s.sort()
	return s[clampi(int(q * (s.size() - 1)), 0, s.size() - 1)]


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
