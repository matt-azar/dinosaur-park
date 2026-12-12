class_name OwnerBody
extends Node3D
## The owner as drawn on foot, in every park (Matt, 2026-12-11: "real crouching
## and prone positions and better movement animations ... it's the only person
## model in the park"). A fal model (`assets/people/owner.glb`, made by
## `tools/people/owner.py`) bound to the skeleton of Quaternius's Universal
## Animation Library (CC0), with its clips and three made on the same
## skeleton (prone, crawl, the rifle at the shoulder).
##
## No AnimationTree: the pose is blended here each frame from the clips'
## tracks (`_lay`, about 60 bones, a few clips at once), so every clip keeps
## its own clock where it should and the stepping clips share one:
##   - The stepping clips (walk, jog, sprint, crouch_walk, crawl, swim) run on
##     one cycle (`_cycle`, 0..1), each offset so the left heel strikes at 0
##     (`STRIKE`), advanced by the ground really covered over the blended
##     stride (`PACE` x the clip's length). The feet do not skate at any speed.
##   - Standing, crouched, lying and swimming are blended by eased weights, as
##     are standing still and moving, so a change of stance is a movement.
##   - Over that: the rifle at the shoulder in the upper body while he sights
##     in, the spine pitched to where he aims and kicked by the shot
##     (`_aim_spine`), and one action at a time (`play`: the axe's blow, eating,
##     picking up, a flinch, getting up after sleeping).
##   - Last, each foot is set on the ground under it and the hips come down for
##     the lower one (`_feet`, two-bone legs), and the head turns toward where
##     the camera looks.
## Drawing only: nothing here feeds the simulation. `Player` calls `update`
## each frame and the rifle and the axe ask where his hands and back are.

## In wilderness clothes in a nature reserve, in a park owner's clothes in a
## park (Matt, 2026-12-12: the animated owner everywhere). Both are bound to
## the same skeleton and carry the same clips.
const MODEL := "res://assets/people/owner.glb"
## How much smaller his hands are drawn than the model has them.
const HAND_SCALE := 0.9
const MODEL_PARK := "res://assets/people/owner_park.glb"
## Where the left heel strikes in each stepping clip (share of its length).
const STRIKE := {"walk": 0.0, "jog": 0.95, "sprint": 0.85, "crouch_walk": 0.0, "crawl": 0.25, "swim": 0.85}
## The stepping clips' own ground speeds, m/s (tools/people/owner_speeds.gd).
## Up to this speed he walks, the walk clip alone, its cycle quickened to the
## ground covered (Matt, 2026-12-12: at the plain pace he looked like a runner).
## Past it the jog comes in. A little over Player.WALK_SPEED.
const WALK_UP_TO := 1.75
const PACE := {"walk": 0.92, "jog": 3.01, "sprint": 4.42, "crouch_walk": 0.70, "crawl": 0.40, "swim": 0.62}
## Actions: clip, where in it to start, real seconds, the legs too.
const ACTIONS := {
	"chop": ["chop", 0.717, 0.72, true],      # the strike (0.17 s into the clip) lands with Axe's blow
	"eat": ["eat", 0.0, 1.3, false],
	"drink": ["eat", 0.0, 1.0, false],
	"interact": ["interact", 0.0, 1.4, false],
	"pick_up": ["pick_up", 0.0, 0.83, true],
	"hit": ["hit", 0.0, 0.33, false],
	"get_up": ["get_up", 0.0, 1.5, true],
}
const FOOT_MOST := 0.42      # meters a foot is lifted or the hips lowered at most
const SWIM_LIFT := 0.24      # swimming, he lies this much higher than the player's point

var player: Player
var skel: Skeleton3D
var mesh: MeshInstance3D
var crouch_k := 0.0
var prone_k := 0.0
var swim_k := 0.0
var sleep_k := 0.0
var move_k := 0.0
var air_k := 0.0     # off the ground in a jump: knees tucked, feet not reaching for the ground
var aim_k := 0.0
var mud := 0.0
var force_aim := -1.0   # pictures (--ownerlook): sighting in without the mouse
## In a vehicle (Matt, 2026-12-12: the old crowd figure sat at the wheel):
## `Player` sets these each frame. `seat` is the cushion in the world, its
## basis the vehicle's; `wheel` how far ahead the wheel is, below 0 for a
## passenger, whose hands stay in his lap.
var seated := false
var seat := Transform3D.IDENTITY
var wheel := -1.0
## The pelvis over the cushion, and the steering wheel from the cushion
## (up, then ahead by WHEEL_AHEAD plus a share of `wheel`) and its grips
## either side.
const SEAT_HIPS := 0.13
const WHEEL_UP := 0.40
const WHEEL_AHEAD := 0.25
const WHEEL_SHARE := 0.25
const WHEEL_GRIP := 0.17

static var _scenes := {}   # model path -> PackedScene
var _mat: ShaderMaterial
var _anims := {}       # clip -> Animation
var _tracks := {}      # clip -> [rotation tracks, their bones, position tracks, their bones]
var _upper := PackedByteArray()
var _rest_rot: Array[Quaternion] = []
var _rest_pos: Array[Vector3] = []
var _a_rot: Array[Quaternion] = []
var _a_pos: Array[Vector3] = []
var _b_rot: Array[Quaternion] = []
var _b_pos: Array[Vector3] = []
var _posed := PackedByteArray()    # bones with a position track in some clip
var _cycle := 0.0
var _idle_t := 0.0
var _act := ""
var _act_t := 0.0
var _yaw := 0.0
var _look := 0.0
var _foot := [0.0, 0.0]
var _hips := 0.0
var _sling_butt := Vector3.ZERO   # the slung rifle's butt in the pelvis's frame
var _sling_top := Vector3.ZERO    # a point up its barrel in spine_03's frame
var _sling_out := Vector3.BACK    # out from his back, in spine_03's frame
## Where the slung rifle touches his back, in his own space standing at
## ease (+Z ahead, +X his left): the butt by his right hip, the barrel over
## his left shoulder blade. The bore lies a few centimeters out from the
## cloth because the stock and scope are under and over it.
const SLING_BUTT := Vector3(-0.16, 0.86, -0.18)
const SLING_TOP := Vector3(0.12, 1.42, -0.20)
var _bone := {}        # name -> index, for the few looked up by name


static func available() -> bool:
	return ResourceLoader.exists(model_path())


static func model_path() -> String:
	return MODEL if Game.reserve else MODEL_PARK


## Last in the frame, after everything has moved him (`process_priority`):
## the rifle and the axe follow his hands and back here, or they trail a
## frame behind (Matt, 2026-12-11: running, the slung rifle hung in the air
## behind him). Drawing only, so running last changes nothing in the game.
func _process(_delta: float) -> void:
	if player == null or not visible or not is_inside_tree():
		return
	var r := player.rifle
	if r != null and r.visible and r.on_body > 0:
		r.global_transform = rifle_in_hands() * r.work() if r.on_body == 2 else rifle_slung()
	var a := player.axe
	if a != null and a.visible and a.on_body:
		a.global_transform = axe_in_hand()


func _ready() -> void:
	process_priority = 100
	var path := model_path()
	if not _scenes.has(path):
		_scenes[path] = load(path)
	var model := (_scenes[path] as PackedScene).instantiate()
	add_child(model)
	skel = model.find_child("Skeleton3D", true, false) as Skeleton3D
	mesh = model.find_child("Owner", true, false) as MeshInstance3D
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/owner.gdshader")
	var stem := path.get_basename()   # its pictures were taken out of the GLB on import
	_mat.set_shader_parameter("albedo_tex", load(stem + "_0.jpg"))
	_mat.set_shader_parameter("normal_tex", load(stem + "_1.png"))
	_mat.set_shader_parameter("orm_tex", load(stem + "_2.jpg"))
	mesh.material_override = _mat
	var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var n := skel.get_bone_count()
	_posed.resize(n)
	for clip in ap.get_animation_list():
		var a := ap.get_animation(clip)
		var rt := PackedInt32Array()
		var rb := PackedInt32Array()
		var pt := PackedInt32Array()
		var pb := PackedInt32Array()
		for i in a.get_track_count():
			var b := skel.find_bone(String(a.track_get_path(i).get_concatenated_subnames()))
			if b < 0:
				continue
			if a.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				rt.append(i)
				rb.append(b)
			elif a.track_get_type(i) == Animation.TYPE_POSITION_3D:
				pt.append(i)
				pb.append(b)
				_posed[b] = 1
		_anims[clip] = a
		_tracks[clip] = [rt, rb, pt, pb]
	ap.queue_free()
	for nm in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "thigh_l", "calf_l", "foot_l",
			"thigh_r", "calf_r", "foot_r", "hand_l", "hand_r", "index_01_r", "pinky_01_r", "middle_01_r",
			"upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r"]:
		_bone[nm] = skel.find_bone(nm)
	_upper.resize(n)
	for b in n:
		_rest_rot.append(skel.get_bone_rest(b).basis.get_rotation_quaternion())
		_rest_pos.append(skel.get_bone_rest(b).origin)
		var p := b
		while p >= 0:
			if p == _bone["spine_01"]:
				_upper[b] = 1
				break
			p = skel.get_bone_parent(p)
	_a_rot = _rest_rot.duplicate()
	_a_pos = _rest_pos.duplicate()
	_b_rot = _rest_rot.duplicate()
	_b_pos = _rest_pos.duplicate()
	# Where the slung rifle sits on his back, kept in his chest's frame so it
	# goes with him (crouched, lying, running).
	_lay(_a_rot, _a_pos, "idle", 0.0, 1.0, 1.0)
	_write()
	# The model's hands came out large (Matt, 2026-12-12): scaled at the
	# wrist, the fingers go with them. The clips set no scale, so it holds.
	for nm in ["hand_l", "hand_r"]:
		skel.set_bone_pose_scale(_bone[nm], Vector3.ONE * HAND_SCALE)
	# The butt rides on his right buttock and the barrel lies over his left
	# shoulder blade, each held by its own bone, so the rifle stays on his
	# back however the spine bends between them (Matt, 2026-12-11: running,
	# it hung off his back in the air when only the chest held it).
	_sling_butt = skel.get_bone_global_pose(_bone["pelvis"]).affine_inverse() * SLING_BUTT
	var chest := skel.get_bone_global_pose(_bone["spine_03"])
	_sling_top = chest.affine_inverse() * SLING_TOP
	_sling_out = chest.basis.inverse() * Vector3(0, 0, -1)


## One action, from its start (see ACTIONS). A new one takes over.
func play(action: String) -> void:
	if ACTIONS.has(action):
		_act = action
		_act_t = 0.0


func acting(action: String) -> bool:
	return _act == action


# --- Each frame -----------------------------------------------------------------

func update(delta: float) -> void:
	var p := player
	if p == null or delta <= 0.0:
		return
	if seated:
		_idle_t += delta
		if is_visible_in_tree():
			_pose_seated()
		return
	var sleeping := p.busy == "camp"
	if sleep_k > 0.5 and not sleeping:
		sleep_k = 0.0
		play("get_up")
	crouch_k = move_toward(crouch_k, 1.0 if p.stance == Player.Stance.CROUCH else 0.0, delta * 4.0)
	prone_k = move_toward(prone_k, 1.0 if p.stance == Player.Stance.PRONE else 0.0, delta * 2.2)
	swim_k = p.swim_share()
	sleep_k = move_toward(sleep_k, 1.0 if sleeping else 0.0, delta * 1.2)
	var pace := p.walk_pace() if p.busy in ["", "deck", "inside"] else 0.0
	move_k = move_toward(move_k, smoothstep(0.06, 0.45, pace), delta * 5.0)
	air_k = move_toward(air_k, 1.0 if p.leap > 0.03 else 0.0, delta * (9.0 if p.leap > 0.03 else 6.0))
	var sighting := p.rifle != null and p.armed() and p.stance != Player.Stance.PRONE
	aim_k = p.rifle.aim_k if sighting else move_toward(aim_k, 0.0, delta * 5.0)
	if force_aim >= 0.0:
		aim_k = force_aim
	var wet := p.water_depth()
	mud = clampf(mud + delta * ((0.08 if prone_k > 0.5 and pace > 0.1 else 0.0) + (0.15 if wet > 0.05 and not p.swimming else 0.0)) - delta / 600.0, 0.0, 1.0)
	if p.swimming:
		mud = maxf(0.0, mud - delta * 0.2)
	_idle_t += delta
	if _act != "":
		_act_t += delta
		if _act_t >= float(ACTIONS[_act][2]):
			_act = ""
	# Turned to where he aims while sighting in (the player's heading is the way he walks).
	var want_yaw := 0.0
	if aim_k > 0.05 and p.rig != null and force_aim < 0.0:
		want_yaw = wrapf(p.rig.yaw + PI - p.heading, -PI, PI)
	_yaw = lerp_angle(_yaw, want_yaw, 1.0 - exp(-delta * 14.0))
	# Whole, not only the yaw: a seat in a vehicle may have moved and tilted him.
	transform = Transform3D(Basis(Vector3.UP, _yaw), Vector3(0, swim_k * SWIM_LIFT, 0))
	if not is_visible_in_tree():
		return
	_mat.set_shader_parameter("mud", mud)
	_pose(delta, pace)


func _pose(delta: float, pace: float) -> void:
	# Stepping: one cycle for all the stepping clips, by ground covered.
	var w_jog := clampf((pace - WALK_UP_TO) / (PACE["jog"] - WALK_UP_TO), 0.0, 1.0)
	var w_sprint := clampf((pace - PACE["jog"]) / (PACE["sprint"] - PACE["jog"]), 0.0, 1.0)
	var d_stand := lerpf(_stride("walk"), _stride("jog"), w_jog) if w_sprint <= 0.0 else lerpf(_stride("jog"), _stride("sprint"), w_sprint)
	var d := lerpf(lerpf(lerpf(d_stand, _stride("crouch_walk"), crouch_k), _stride("crawl"), prone_k), _stride("swim"), swim_k)
	_cycle = fposmod(_cycle + pace / d * delta, 1.0)
	var go := move_k * (1.0 - sleep_k)
	# Standing still (each idle on its own clock).
	if go < 0.999:
		_lay(_a_rot, _a_pos, "idle", _loop_t("idle", _idle_t), 1.0, 1.0)
		_lay(_a_rot, _a_pos, "crouch_idle", _loop_t("crouch_idle", _idle_t), crouch_k, crouch_k)
		_lay(_a_rot, _a_pos, "prone", 0.0, prone_k, prone_k)
		_lay(_a_rot, _a_pos, "tread", _loop_t("tread", _idle_t), swim_k, swim_k)
		_lay(_a_rot, _a_pos, "get_up", 0.0, sleep_k, sleep_k)
	# On the move.
	if go > 0.001:
		var to_rot := _a_rot if go >= 0.999 else _b_rot
		var to_pos := _a_pos if go >= 0.999 else _b_pos
		if w_sprint > 0.0:
			_lay(to_rot, to_pos, "jog", _step_t("jog"), 1.0, 1.0)
			_lay(to_rot, to_pos, "sprint", _step_t("sprint"), w_sprint, w_sprint)
		else:
			_lay(to_rot, to_pos, "walk", _step_t("walk"), 1.0, 1.0)
			_lay(to_rot, to_pos, "jog", _step_t("jog"), w_jog, w_jog)
		_lay(to_rot, to_pos, "crouch_walk", _step_t("crouch_walk"), crouch_k, crouch_k)
		_lay(to_rot, to_pos, "crawl", _step_t("crawl"), prone_k, prone_k)
		_lay(to_rot, to_pos, "swim", _step_t("swim"), swim_k, swim_k)
		if go < 0.999:
			for b in _a_rot.size():
				_a_rot[b] = _a_rot[b].slerp(_b_rot[b], go)
				if _posed[b] == 1:
					_a_pos[b] = _a_pos[b].lerp(_b_pos[b], go)
	# In the air: the legs part way to the crouch.
	if air_k > 0.001:
		_lay(_a_rot, _a_pos, "crouch_idle", _loop_t("crouch_idle", _idle_t), air_k * 0.45, 0.0)
	# The rifle at the shoulder in the upper body.
	var aim := aim_k * (1.0 - prone_k) * (1.0 - swim_k) * (1.0 - sleep_k)
	if aim > 0.001:
		_lay(_a_rot, _a_pos, "rifle", _loop_t("rifle", _idle_t), 0.0, aim)
	# One action over the rest.
	if _act != "":
		var spec: Array = ACTIONS[_act]
		var clip: String = spec[0]
		var span: float = spec[2]
		var w := smoothstep(0.0, 0.12, _act_t) * (1.0 - smoothstep(span - 0.22, span, _act_t))
		if _act == "get_up":
			w = 1.0 - smoothstep(span - 0.3, span, _act_t)
		var a: Animation = _anims[clip]
		var t := float(spec[1]) + _act_t
		t = fposmod(t, a.length) if a.loop_mode != Animation.LOOP_NONE else minf(t, a.length)
		var legs := w * (1.0 - move_k) if bool(spec[3]) else 0.0
		_lay(_a_rot, _a_pos, clip, t, legs, w)
	_write()
	_aim_spine()
	_turn_head(delta)
	_feet(delta)


## Sitting in a vehicle: the sitting clip, the pelvis set on the cushion and,
## at the wheel, both hands on it (two-bone arms).
func _pose_seated() -> void:
	_lay(_a_rot, _a_pos, "sit", _loop_t("sit", _idle_t), 1.0, 1.0)
	_write()
	var b := seat.basis.orthonormalized()
	global_transform = Transform3D(b, seat.origin)
	var pelvis := skel.global_transform * skel.get_bone_global_pose(_bone["pelvis"]).origin
	global_position += seat.origin + b.y * SEAT_HIPS - pelvis
	if wheel < 0.0:
		return
	var to_skel := skel.global_transform.affine_inverse()
	var mid := seat.origin + b.y * WHEEL_UP + b.z * (WHEEL_AHEAD + wheel * WHEEL_SHARE)
	# His left is +X in his own space.
	for side: String in ["l", "r"]:
		var grip := mid + b.x * (WHEEL_GRIP if side == "l" else -WHEEL_GRIP)
		var hand: int = _bone["hand_" + side]
		_two_bone(_bone["upperarm_" + side], _bone["lowerarm_" + side], hand, to_skel * grip)
		# The hand along the forearm, palm in toward the rim.
		var fore := skel.get_bone_global_pose(_bone["lowerarm_" + side]).basis
		_set_global(hand, fore)


func _stride(clip: String) -> float:
	return float(PACE[clip]) * (_anims[clip] as Animation).length


func _step_t(clip: String) -> float:
	var a: Animation = _anims[clip]
	return fposmod(_cycle + float(STRIKE[clip]), 1.0) * a.length


func _loop_t(clip: String, t: float) -> float:
	return fposmod(t, (_anims[clip] as Animation).length)


## One clip at time `t` over the pose in `rot` / `pos`, by `low` for the hips
## and legs and `up` for the spine and above (a bone the clip has no track
## for keeps what it had).
func _lay(rot: Array[Quaternion], pos: Array[Vector3], clip: String, t: float, low: float, up: float) -> void:
	if low <= 0.001 and up <= 0.001:
		return
	var a: Animation = _anims[clip]
	var tr: Array = _tracks[clip]
	var rt: PackedInt32Array = tr[0]
	var rb: PackedInt32Array = tr[1]
	for i in rt.size():
		var b := rb[i]
		var w := up if _upper[b] == 1 else low
		if w <= 0.001:
			continue
		var q := a.rotation_track_interpolate(rt[i], t)
		rot[b] = q if w >= 0.999 else rot[b].slerp(q, w)
	var pt: PackedInt32Array = tr[2]
	var pb: PackedInt32Array = tr[3]
	for i in pt.size():
		var b := pb[i]
		var w := up if _upper[b] == 1 else low
		if w <= 0.001:
			continue
		var v := a.position_track_interpolate(pt[i], t)
		pos[b] = v if w >= 0.999 else pos[b].lerp(v, w)


func _write() -> void:
	for b in _a_rot.size():
		skel.set_bone_pose_rotation(b, _a_rot[b])
		if _posed[b] == 1:
			skel.set_bone_pose_position(b, _a_pos[b])


# --- Over the clips --------------------------------------------------------------

## Sights in: the spine bends up or down to where the camera looks, and kicks with a shot.
func _aim_spine() -> void:
	var p := player
	if p.rig == null or p.rig.camera == null or p.rifle == null:
		return
	var w := aim_k * (1.0 - swim_k) * (1.0 - sleep_k)
	var lying := prone_k * float(p.armed())
	if w <= 0.01 and lying <= 0.01:
		return
	var fwd := -p.rig.camera.global_basis.z
	var pitch := clampf(asin(clampf(fwd.y, -1.0, 1.0)), -0.9, 0.9) * maxf(w, lying * 0.5) + p.rifle.kick() * 5.0 * maxf(w, lying)
	for nm in ["spine_01", "spine_02", "spine_03"]:
		_rotate_global(_bone[nm], Basis(Vector3.RIGHT, -pitch / 3.0))


## Standing about, his head turns toward where the camera looks.
func _turn_head(delta: float) -> void:
	var p := player
	var want := 0.0
	if p.rig != null and aim_k < 0.2 and sleep_k < 0.1 and _act == "":
		want = clampf(wrapf(p.rig.yaw + PI - p.heading - _yaw, -PI, PI), -1.1, 1.1) * (1.0 - 0.6 * move_k) * (1.0 - prone_k * 0.5)
		if absf(wrapf(p.rig.yaw + PI - p.heading - _yaw, -PI, PI)) > 2.2:
			want = 0.0   # looking back at him: he keeps looking ahead
	_look = lerpf(_look, want, 1.0 - exp(-delta * 4.0))
	if absf(_look) < 0.01:
		return
	_rotate_global(_bone["neck_01"], Basis(Vector3.UP, _look * 0.4))
	_rotate_global(_bone["Head"], Basis(Vector3.UP, _look * 0.6))


## Each foot on the ground under it, the hips lowered for the lower one.
func _feet(delta: float) -> void:
	var p := player
	var on_land := p.busy in ["", "sit", "bus_wait"] and not p.swimming and p.water_depth() < 0.05 and p.deck == null and not p.under_deck
	# In a viewing building each foot goes on the tread or floor under it.
	var climbing := p.busy == "deck" and p.walkway != null
	on_land = on_land or climbing
	var k := (1.0 - prone_k) * (1.0 - sleep_k) * (1.0 - swim_k) * (1.0 - air_k) * (1.0 if on_land else 0.0)
	var to_world := skel.global_transform
	var base := global_position.y
	var feet := [_bone["foot_l"], _bone["foot_r"]]
	var want := [0.0, 0.0]
	if k > 0.01:
		for i in 2:
			var at := to_world * skel.get_bone_global_pose(feet[i]).origin
			var floor_y := p.walkway.tread_at(at, p.position.y) if climbing else Game.map.ground_y(at.x, at.z)
			want[i] = clampf(floor_y - base, -FOOT_MOST, FOOT_MOST) * k
	var ease := 1.0 - exp(-delta * 18.0)
	for i in 2:
		_foot[i] = lerpf(_foot[i], want[i], ease)
	_hips = minf(0.0, minf(_foot[0], _foot[1]))
	if absf(_foot[0]) < 0.005 and absf(_foot[1]) < 0.005:
		return
	var pelvis: int = _bone["pelvis"]
	skel.set_bone_pose_position(pelvis, skel.get_bone_pose_position(pelvis) + Vector3(0, _hips, 0))
	var legs := [["thigh_l", "calf_l", "foot_l"], ["thigh_r", "calf_r", "foot_r"]]
	var n := skel.global_basis.inverse() * Vector3.UP if climbing else _ground_normal()
	n = n.normalized()
	for i in 2:
		var leg: Array = legs[i]
		var f: int = _bone[leg[2]]
		var lift := float(_foot[i]) - _hips
		var gf := skel.get_bone_global_pose(f)
		var target := gf.origin + Vector3(0, lift, 0)
		_two_bone(_bone[leg[0]], _bone[leg[1]], f, target)
		# The sole follows the slope.
		var tilt := Basis(Quaternion(Vector3.UP, n).slerp(Quaternion.IDENTITY, 1.0 - k * 0.7))
		_set_global(f, tilt * gf.basis)


func _ground_normal() -> Vector3:
	var at := global_position
	var e := 0.4
	var hx := Game.map.ground_y(at.x + e, at.z) - Game.map.ground_y(at.x - e, at.z)
	var hz := Game.map.ground_y(at.x, at.z + e) - Game.map.ground_y(at.x, at.z - e)
	var n := Vector3(-hx, 2.0 * e, -hz).normalized()
	return (skel.global_basis.inverse() * n).normalized()


## Thigh and calf turned so the ankle reaches `target` (skeleton space), the knee bending the way it was.
func _two_bone(thigh: int, calf: int, foot: int, target: Vector3) -> void:
	var a := skel.get_bone_global_pose(thigh).origin
	var b := skel.get_bone_global_pose(calf).origin
	var c := skel.get_bone_global_pose(foot).origin
	var la := a.distance_to(b)
	var lb := b.distance_to(c)
	var to := target - a
	var d := clampf(to.length(), 0.05, (la + lb) * 0.999)
	var dir := to.normalized()
	var line := (c - a).normalized()
	var bend := (b - a) - line * (b - a).dot(line)
	if bend.length_squared() < 1e-6:
		bend = Vector3(0, 0, 1)
	bend = (bend - dir * bend.dot(dir))
	if bend.length_squared() < 1e-8:
		return
	bend = bend.normalized()
	var x := (la * la - lb * lb + d * d) / (2.0 * d)
	var knee := a + dir * x + bend * sqrt(maxf(la * la - x * x, 0.0))
	_swing_bone(thigh, b - a, knee - a)
	var b2 := skel.get_bone_global_pose(calf).origin
	var c2 := skel.get_bone_global_pose(foot).origin
	_swing_bone(calf, c2 - b2, target - b2)


func _swing_bone(bone: int, from: Vector3, to: Vector3) -> void:
	if from.length_squared() < 1e-8 or to.length_squared() < 1e-8:
		return
	var f := from.normalized()
	var t := to.normalized()
	if f.dot(t) > 0.99999:
		return
	_rotate_global(bone, Basis(Quaternion(f, t)))


## Turns a bone in skeleton space about its own origin.
func _rotate_global(bone: int, by: Basis) -> void:
	_set_global(bone, by * skel.get_bone_global_pose(bone).basis)


func _set_global(bone: int, basis: Basis) -> void:
	var parent := skel.get_bone_parent(bone)
	var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	skel.set_bone_pose_rotation(bone, (pb.inverse() * basis).orthonormalized().get_rotation_quaternion())


# --- What he holds -----------------------------------------------------------------

func bone_world(name: String) -> Transform3D:
	var b: int = _bone[name] if _bone.has(name) else skel.find_bone(name)
	return skel.global_transform * skel.get_bone_global_pose(b)


## The rifle in his hands: the right hand at the grip, the left under the
## fore-end (the rifle's origin is the butt on the line of the bore).
func rifle_in_hands() -> Transform3D:
	var hr := bone_world("hand_r").origin
	var hl := bone_world("hand_l").origin
	var along := (hl - hr).normalized()
	var up := global_basis.y
	up = (up - along * up.dot(along)).normalized()
	return Transform3D(Basis.looking_at(-along, up), hr - along * 0.24 + up * 0.05)


## The rifle slung across his back, wherever his back is.
func rifle_slung() -> Transform3D:
	var chest := bone_world("spine_03")
	var butt := bone_world("pelvis") * _sling_butt
	var top := chest * _sling_top
	var along := (top - butt).normalized()
	# The scope faces out from his back.
	var out := (chest.basis * _sling_out).normalized()
	return Transform3D(Basis.looking_at(-along, out), butt)


## The axe in his right fist: the handle across the fist from the little
## finger to the thumb side, the edge the way his knuckles face.
func axe_in_hand() -> Transform3D:
	var hand := bone_world("hand_r")
	var up := (bone_world("index_01_r").origin - bone_world("pinky_01_r").origin).normalized()
	var edge := hand.basis.y.normalized()
	edge = (edge - up * edge.dot(up)).normalized()
	var fist := (hand.origin + bone_world("middle_01_r").origin) * 0.5
	return Transform3D(Basis(up.cross(edge), up, edge), fist - up * 0.12)
