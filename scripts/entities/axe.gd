class_name Axe
extends Node3D
## The owner's felling axe in a nature reserve (Matt, 2026-12-11: "Give him
## an axe, let him chop down trees"). In his hands when `Player.held` is
## "axe" (Q). Left mouse swings it (`swing`): up over his shoulder, down, and
## the blow lands (`Camp.chop`) on the tree or fence section in front of him
## within `REACH`. Built in code: a hickory handle and a steel head. The
## swing is drawing in real time; what it hits is the game's.

const REACH := 2.4             # meters to what it can hit
## Matt, 2026-12-12: "Make the axe do some damage to animals". A blow that
## finds an animal within REACH along his aim hurts it instead of chopping:
## FORCE of the rifle's damage for the place hit (the spear's thrust is 0.45),
## by the spear's own melee (`Spear._hit`, so `Dinosaur.shot`: it bleeds, a
## wounded carnivore turns on him, livestock fall to one blow). Quiet. Ours.
const FORCE := 0.4
const RAISE := 0.28            # real seconds up
const STRIKE := 0.14           # and down
const RECOVER := 0.3
const LENGTH := 0.85           # handle, meters
## Angles of the handle from straight up toward his front: raised, struck, at rest.
const UP := -0.7
const DOWN := 1.75
const REST := 2.7

var player: Player
var swings := 0
var _t := -1.0                 # real seconds into a swing, -1 when still
var _target := {}
var _model: MeshInstance3D
const MODEL := "res://assets/environment/axe.res"
static var _mesh: ArrayMesh


## In his hand on the animated owner this frame: OwnerBody puts it there
## again once he has moved.
var on_body := false


func _ready() -> void:
	top_level = true
	if _mesh == null:
		# The fal model (tools/environment/camp_props.py), or the code-built one if it is missing.
		_mesh = load(MODEL) as ArrayMesh if ResourceLoader.exists(MODEL) else _build()
	_model = MeshInstance3D.new()
	_model.mesh = _mesh
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)


func busy() -> bool:
	return _t >= 0.0


## Left mouse: one swing. Whatever is in reach as it begins takes the blow.
func swing() -> void:
	if busy() or player == null:
		return
	_target = Camp.chop_target(player)
	_t = 0.0
	swings += 1
	player.gesture("chop")


## Tests: the blow at once.
func strike_now() -> String:
	return Camp.chop(player, Camp.chop_target(player))


## The blow on an animal in front of him, if one is in reach: true if it hit.
func hit_animal() -> bool:
	if player == null or player.spear == null:
		return false
	var aim := player.spear._aim()
	return player.spear._hit(player.eye(), (aim[1] as Vector3).normalized(), REACH, FORCE, "axe")


func _process(delta: float) -> void:
	var on := player != null and player.held == "axe" and Game.has(&"kit") and player.rig != null \
			and player.rig.walking() and player.busy == "" and not player.swimming
	visible = on
	if not on:
		_t = -1.0
		return
	var angle := REST
	if _t >= 0.0:
		var was := _t
		_t += delta
		if _t < RAISE:
			angle = lerpf(REST, UP, smoothstep(0.0, RAISE, _t))
		elif _t < RAISE + STRIKE:
			angle = lerpf(UP, DOWN, (_t - RAISE) / STRIKE)
		else:
			angle = lerpf(DOWN, REST, smoothstep(RAISE + STRIKE, RAISE + STRIKE + RECOVER, _t))
		if was < RAISE + STRIKE and _t >= RAISE + STRIKE and not hit_animal() and not _target.is_empty():
			Camp.chop(player, _target)
		if _t >= RAISE + STRIKE + RECOVER:
			_t = -1.0
	_hold(angle)


func _hold(angle: float) -> void:
	on_body = false
	var rig := player.rig
	if rig == null or rig.camera == null:
		return
	if rig.mode == "first" or rig.close_view:
		var cam := rig.camera.global_basis
		var d := cam * Vector3(0, cos(angle), -sin(angle)).normalized()
		var x := -cam.x
		global_transform = Transform3D(Basis(x, d, x.cross(d)), rig.camera.global_transform * Vector3(0.3, -0.42, -0.45))
		return
	if player.body != null and player.body.visible:
		global_transform = player.body.axe_in_hand()   # the swing is the body's (OwnerBody "chop")
		on_body = true
		return
	var face := Basis(Vector3.UP, player.heading)
	var low := -0.45 if player.stance == Player.Stance.CROUCH else (-0.75 if player.stance == Player.Stance.PRONE else 0.0)
	var d := face * Vector3(0, cos(angle), sin(angle))
	var x := face * Vector3(1, 0, 0)   # (so the head's edge leads the swing)
	# His right hand hangs at about 0.85 m: the end of the grip shows a little past it.
	var hand := player.global_position + face * Vector3(-0.3, 0.87 + low, 0.02)
	global_transform = Transform3D(Basis(x, d, x.cross(d)), hand - d * 0.08)


## The handle runs up local +Y from the grip, the edge of the head toward +Z.
static func _build() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_WOOD
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, LENGTH * 0.5, 0)), Vector3(0.035, LENGTH, 0.045), Color(0.62, 0.46, 0.28))
	mb.mat = Tex.S_METAL
	var steel := Color(0.5, 0.52, 0.55)
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, LENGTH - 0.05, 0.05)), Vector3(0.04, 0.09, 0.16), steel)
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, LENGTH - 0.05, 0.15)), Vector3(0.02, 0.16, 0.05), steel.lightened(0.25))
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, LENGTH - 0.05, -0.05)), Vector3(0.05, 0.07, 0.05), steel.darkened(0.2))
	return mb.commit()
