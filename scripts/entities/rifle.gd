class_name Rifle
extends Node3D
## The owner's rifle in a nature reserve (Matt, 2026-12-11: "a bolt action
## sniper rifle with a working scope. Right click to sight in, left click to
## fire"). It is his whenever he walks a reserve on foot (`Player.armed`).
##
## Holding the right mouse button brings the scope to his eye (`sighting`,
## `aim_k` eases in): the view narrows to `power` times (the wheel sets 4 to
## 12) and sways with his breathing, less crouched and least prone
## (`sway()`, which CameraRig adds to the view, so the sway is real). The left
## mouse button fires; from the hip the shot goes off wide (`HIP_SPREAD`). Each
## shot is a bullet in flight (`_bullets`, game time): it leaves at
## `MUZZLE_SPEED`, falls under gravity (the scope is zeroed at `ZERO` meters,
## so beyond that he aims high), and strikes the first thing alive along its
## path, the ground or the water. A dinosaur is hit in one of the shapes
## `DinoModel.hit_shapes` fits to its mesh and moves with its bones (`DinoModel.ray_hit`). A head shot kills any animal
## outright (Matt, 2026-12-11). Elsewhere a hit takes `share(weight, zone)` of
## its health: the zone's share (`CHEST`, `NECK`, `BODY`, `TAIL`, `LIMB`) for an animal
## of up to `REF_MASS`, less for a heavier one by its weight to the `TOUGH`
## power, so a chest shot drops a raptor, an Allosaurus takes about four, a
## Tyrannosaurus six and a Brachiosaurus eleven, and hits further back two
## and a half times as many. Any hit kills a goat or a pig. After a shot the bolt is worked (`BOLT_TIME`), and after
## `MAG` rounds he reloads (`RELOAD_TIME`, by itself when the magazine
## is empty) from his spare rounds (`spare`), which come only from the supply
## crates of the abandoned outpost (Matt, 2026-12-12; `Outpost`).
##
## A shot is heard: herbivores and livestock within `HEARD` run from him,
## and a grown carnivore within `CARNIVORE_HEARS` that is hungry comes to see
## (`Dinosaur.heard_shot`). A wounded carnivore turns on him (`Dinosaur.shot`).
## The figures are ours, not Matt's.
##
## Iron sights (Matt, 2026-12-12: "build a fal model for a bolt action rifle
## with iron sights. Make it the new survival mode rifle and archive the scoped
## version"): the model is `rifle_iron` (fal), with its notched rear sight and
## front post laid over again in code (`_with_sights`: a 1,200-triangle mesh
## smears small parts) on the line `SIGHT_Y` over the bore. Sighting in brings
## the rifle itself up to his eye, in either view, with the bead in the notch
## on the middle of the screen: the view narrows only `IRON_POWER` and the
## wheel does nothing. The bullet goes along the line of sight and drops the
## same.
##
## The scope is archived, not deleted: `SCOPED` true brings back the scoped
## model (`assets/environment/rifle.res`), the 4x-12x wheel and the Hud's scope.

const MAG := 5
const BOLT_TIME := 1.15        # real seconds to work the bolt
const RELOAD_TIME := 3.0       # real seconds to fill the magazine
const MUZZLE_SPEED := 820.0    # meters a second
const GRAVITY := 9.8
const ZERO := 100.0            # meters at which the bullet crosses the line of the scope
const REACH := 700.0           # meters a bullet is followed
const DAMAGE := 130.0          # health a hit takes from the giant (Moby, `Titan`)
const VITAL := 100.0           # the zone of the head: kills outright
const CHEST := 1.0             # heart and lungs: the share of its health a hit takes up to REF_MASS
const NECK := 0.5
const BODY := 0.4              # belly and hips
const TAIL := 0.15
const LIMB := 0.25             # legs and arms
const REF_MASS := 100.0        # kg up to which a chest shot kills
const TOUGH := 0.4             # how much a heavier animal takes, as weight ratio to this power
const HIP_SPREAD := 0.05       # radians a shot from the hip goes off by, at most (Matt, 2026-12-12: much worse than aimed; it was 0.035)
const MOVE_SPREAD := 2.5       # times as wide on the move
const SHOT_BLOOM := 0.6        # a shot widens the next from the hip by this share, settling while the bolt is worked
const SCOPE_SPREAD := 0.0006   # radians through the scope
const POWERS := [4.0, 6.0, 8.0, 10.0, 12.0]
const HEARD := 140.0           # meters at which herbivores and livestock hear a shot
const CARNIVORE_HEARS := 70.0
const STRIKE_SCARE := 25.0     # meters round the strike at which livestock bolts
## Where the scope and the bore lie on the model (tools/environment/rifle.py):
## the origin is the butt on the line of the bore, the muzzle 1.12 m along +Z.
const LENGTH := 1.12
const SCOPE_UP := 0.06
# Iron sights (ours): the line of sight over the bore, how far behind his eye
# the butt sits with his cheek on the stock, how little the view narrows, and
# how far a shot goes off held at the eye (more than the scope: no glass).
const SIGHT_Y := 0.034
const EYE_BACK := 0.04
const IRON_POWER := 1.35
const IRON_SPREAD := 0.0012
# Where the model's own sights stand (from the fitted mesh of rifle_iron).
const REAR_Z := 0.665
const FRONT_Z := 1.095
const BARREL_TOP_REAR := 0.0105
const BARREL_TOP_FRONT := 0.0115
## Where the barrel's axis lies on the fitted model (cross-sections near the
## muzzle; Matt, 2026-12-12: the sights were not over the bore): the fitter put
## the origin at the middle of the bounding box, which the bolt handle pulls
## to one side, and at the muzzle vertices' median height, which the front
## sight pulls up. `_with_sights` moves the model so the bore is the origin's line.
const BORE_SHIFT := Vector3(-0.0156, 0.0235, 0.0)
## The archived scoped rifle (Matt, 2026-12-12): false is iron sights only.
const SCOPED := false
const MODEL := "res://assets/environment/rifle_iron.res"
const SCOPE_MODEL := "res://assets/environment/rifle.res"

var rounds := MAG
## Rounds he carries beside the magazine (Outpost: supply crates, START_SPARE at first).
var spare := Outpost.START_SPARE
## Tranquilizer darts (a mission gives some, Missions "darts"): 4 loads one
## instead of a round, 1 goes back to rounds. A dart flies slower and drops
## more, is quiet, and puts an animal to sleep (Dinosaur.dart). One at a time,
## each loaded by hand. The figures are ours.
const DART_SPEED := 110.0
const DART_ZERO := 30.0
const DART_REACH := 160.0
const DART_LOAD := 2.5         # real seconds to load the next dart
var ammo := "round"            # "round" or "dart"
var darts := 0                 # darts he has left
var darts_max := 0             # 0: none this game (no dart slot)
var sighting := false
var aim_k := 0.0
var power := 8.0
var shots := 0
var hits := 0
var kills := 0
## What the last shot did ("" until a shot lands), and how long to show it.
var last := ""
var last_t := 0.0
## Tests: aim from here along `test_dir` instead of the camera.
var test_from := Vector3.INF
var test_dir := Vector3.ZERO
var test_steady := false   # no spread
var test_scope := false    # pictures: the scope up without the mouse
var test_bolt := 0.0       # pictures: the bolt held this far from done (seconds left)
var test_reload := 0.0     # pictures: a reload held this far from done

var player: Player
var _model: MeshInstance3D
var _bolt := 0.0
var _reload := 0.0
var _bolt_sound := 0.0
var _kick := 0.0
var _bullets: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _breath := 0.0
# Holding his breath on the scope (Ctrl held, since Shift crouches): the sway all
# but stops for up to BREATH_HOLD real seconds, then he gasps a moment.
const BREATH_HOLD := 5.0
const BREATH_BACK := 3.0
var lungs := 1.0           # breath he can still hold, 0..1
var holding := false
var _gasp := 0.0
# A hit marker in the middle of the view (real seconds left; a kill shows red).
var mark_t := 0.0
var mark_kill := false
var mark_head := false
const MARK_TIME := 0.35
const MARK_KILL_TIME := 0.7

## Working the rifle (Matt, 2026-12-12: "time the movements and sounds
## associated with reloading so that they act as an indication to the player
## that he can shoot again"): after a shot the rifle cants over while the bolt
## is lifted and drawn (`bolt_open` at OPEN_AT) and run home (`bolt_close` at
## CLOSE_AT, its lock click 0.14 s in, as the rifle settles and it can fire).
## A reload lowers and tips it, opens the bolt, presses each round in with a
## click (`round_in`, ROUND_FIRST then every ROUND_GAP), closes the bolt at
## the end and brings the rifle back up. `work()` is the movement, in the
## rifle's own space. The figures are ours.
const OPEN_AT := 0.3
const CLOSE_AT := BOLT_TIME - 0.16
const R_OPEN_AT := 0.25
const ROUND_FIRST := 0.7
const ROUND_GAP := 0.36
const R_CLOSE_AT := RELOAD_TIME - 0.16
var _reload_n := 0

static var _mesh: Mesh = null
static var _sighted: Mesh = null


## Where on the animated owner it was put this frame (0 not on him, 1 slung,
## 2 in his hands): OwnerBody puts it there again once he has moved.
var on_body := 0


func _ready() -> void:
	top_level = true
	# Placed after the camera has moved and swayed (CameraRig is 1), so the
	# iron sights stay on the middle of the view.
	process_priority = 2
	_rng.seed = 2026121101
	if _mesh == null:
		_mesh = load(SCOPE_MODEL if SCOPED else MODEL) as Mesh
	_model = MeshInstance3D.new()
	_model.mesh = _mesh if SCOPED else _with_sights()
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)


## The recoil still in his shoulder (radians of the view's kick), for OwnerBody.
func kick() -> float:
	return _kick


## The mouse held to the eye, and the view as narrow as the scope's power.
func scoped() -> bool:
	return aim_k > 0.85 and not iron()


## The rifle at his eye, through the scope or over the iron sights.
func at_eye() -> bool:
	return aim_k > 0.85


## Iron sights (the scoped rifle is archived, `SCOPED`).
static func iron() -> bool:
	return not SCOPED


## The magnification the view narrows by at the eye.
func magnification() -> float:
	return IRON_POWER if iron() else power


## Degrees of the camera's view for the share `aim_k` of the way to the scope.
func fov(base: float) -> float:
	return lerpf(base, base / magnification(), aim_k * aim_k)


## The wheel while sighting: the scope's power up or down.
func zoom(up: bool) -> void:
	if iron():
		return
	var i := POWERS.find(power)
	i = clampi(i + (1 if up else -1), 0, POWERS.size() - 1)
	power = POWERS[i]


## How far the view wanders while he holds the scope up, radians (yaw, pitch):
## his breathing and his pulse, least lying down.
func sway() -> Vector2:
	if aim_k <= 0.0 or player == null:
		return Vector2.ZERO
	var amp: float = [0.0035, 0.002, 0.0007][player.stance]
	if player.moving:
		amp *= 3.0
	if holding:
		amp *= 0.12
	elif _gasp > 0.0:
		amp *= 2.5
	var t := _breath
	return Vector2(sin(t * 0.9) * 0.6 + sin(t * 2.3) * 0.25, sin(t * 1.3 + 0.7) * 0.8 + sin(t * 3.1) * 0.2) * amp * aim_k + Vector2(0, _kick)


## Whether a shot can go now: a round in the chamber, the bolt closed.
func ready_to_fire() -> bool:
	if ammo == "dart":
		return darts > 0 and _bolt <= 0.0 and _reload <= 0.0
	return rounds > 0 and _bolt <= 0.0 and _reload <= 0.0


func status() -> String:
	if _reload > 0.0:
		return "Reloading"
	if _bolt > 0.0:
		return "Loading" if ammo == "dart" else "Working the bolt"
	if ammo == "dart":
		return "Dart %d" % darts if darts > 0 else "No darts"
	return "%d of %d" % [rounds, spare]   # loaded, and spare beside it (Outpost)


## Rounds or darts (keys 1 and 4): the other is chambered.
func set_ammo(kind: String) -> void:
	if kind == ammo or (kind == "dart" and darts_max <= 0):
		return
	ammo = kind
	if _reload <= 0.0:
		_bolt = DART_LOAD if kind == "dart" else BOLT_TIME
		_bolt_sound = 0.35
	if kind == "dart" and darts <= 0:
		_tell("No darts left.")


## A fresh magazine (by itself when the last round is gone).
func reload() -> bool:
	if ammo == "dart" or _reload > 0.0 or rounds == MAG:
		return false
	if spare <= 0:
		_tell("No rounds left. Supply crates stand by the old station's buildings.")
		return false
	_reload = RELOAD_TIME
	_reload_n = mini(MAG - rounds, spare)
	return true


func _process(delta: float) -> void:
	var on := player != null and player.armed()
	# The axe or building in his hands: the rifle stays slung on his back.
	var slung := player != null and not on and Game.reserve and player.held != "rifle" and player.rig != null \
			and player.rig.walking() and player.rig.mode == "third" and not player.rig.close_view and player.busy == "" and not player.swimming
	visible = (on and not scoped()) or slung
	if slung:
		_sling()
	_breath += delta
	mark_t = maxf(0.0, mark_t - delta)
	_gasp = maxf(0.0, _gasp - delta)
	var want_hold := sighting and _gasp <= 0.0 and lungs > 0.0 and Input.is_key_pressed(KEY_CTRL) and player != null and not player.keys_taken()
	if want_hold:
		lungs = maxf(0.0, lungs - delta / BREATH_HOLD)
		if lungs <= 0.0:
			_gasp = 1.5
			want_hold = false
	else:
		lungs = minf(1.0, lungs + delta / BREATH_BACK)
	holding = want_hold
	_kick = move_toward(_kick, 0.0, delta * 0.12)
	last_t = maxf(0.0, last_t - delta)
	if test_bolt > 0.0:
		_bolt = test_bolt + delta
	if test_reload > 0.0:
		_reload = test_reload + delta
		_reload_n = 4
	if _bolt > 0.0:
		var was := _bolt
		_bolt -= delta
		if ammo == "dart":
			_bolt_sound -= delta
			if _bolt_sound <= 0.0 and _bolt_sound > -delta * 1.5:
				Audio.at("rifle_bolt", global_position, -4.0)
		else:
			_cue(BOLT_TIME - was, BOLT_TIME - _bolt, OPEN_AT, "bolt_open")
			_cue(BOLT_TIME - was, BOLT_TIME - _bolt, CLOSE_AT, "bolt_close")
	if _reload > 0.0:
		var was := _reload
		_reload -= delta
		var e0 := RELOAD_TIME - was
		var e1 := RELOAD_TIME - _reload
		_cue(e0, e1, R_OPEN_AT, "bolt_open")
		for i in _reload_n:
			_cue(e0, e1, ROUND_FIRST + ROUND_GAP * i, "round_in", 1.0 + 0.03 * i)
		_cue(e0, e1, R_CLOSE_AT, "bolt_close")
		if _reload <= 0.0:
			var got := mini(MAG - rounds, spare)
			rounds += got
			spare -= got
	if not on:
		sighting = false
		aim_k = move_toward(aim_k, 0.0, delta * 6.0)
	else:
		var rig := player.rig
		var want := test_scope
		if rig != null and not rig.cursor_free() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not player.keys_taken():
			want = want or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		sighting = want and _reload <= 0.0
		aim_k = move_toward(aim_k, 1.0 if sighting else 0.0, delta * 4.5)
		if ammo == "round" and rounds <= 0 and _reload <= 0.0 and _bolt <= 0.0 and spare > 0:
			reload()
		_hold()
	var dt := Game.sim_dt(delta)
	if dt > 0.0 and not _bullets.is_empty():
		_fly(dt)


## Plays `sound` once when the time worked passes `at` this frame.
func _cue(was: float, now: float, at: float, sound: String, pitch := 1.0) -> void:
	if was < at and now >= at:
		Audio.at(sound, global_position, 0.0, pitch * _rng.randf_range(0.97, 1.03))


## The rifle's movement while the bolt is worked or it is reloaded, in its own
## space (+Z the muzzle): it cants over, the bolt's tug and push, and in a
## reload it comes down and tips up with a jolt for each round.
func work() -> Transform3D:
	var roll := 0.0
	var pitch := 0.0
	var at := Vector3.ZERO
	if _reload > 0.0:
		var e := RELOAD_TIME - _reload
		var k := smoothstep(0.0, 0.3, e) * (1.0 - smoothstep(R_CLOSE_AT + 0.02, RELOAD_TIME, e))
		roll = 0.55 * k
		pitch = 0.22 * k
		at = Vector3(0.0, -0.09 * k, -0.03 * k)
		var jolts := [R_OPEN_AT] as Array[float]
		for i in _reload_n:
			jolts.append(ROUND_FIRST + ROUND_GAP * i)
		for t: float in jolts:
			if e > t:
				at.y -= 0.009 * exp(-(e - t) / 0.05)
		if e > R_CLOSE_AT:
			at.z += 0.012 * exp(-(e - R_CLOSE_AT) / 0.06)
	elif _bolt > 0.0 and ammo == "round":
		var e := BOLT_TIME - _bolt
		var k := smoothstep(0.2, OPEN_AT + 0.06, e) * (1.0 - smoothstep(CLOSE_AT + 0.06, BOLT_TIME, e))
		roll = 0.3 * k
		pitch = 0.05 * k
		at = Vector3(0.0, -0.018 * k, 0.0)
		if e > OPEN_AT:
			at.z -= 0.022 * exp(-(e - OPEN_AT) / 0.07)   # the bolt drawn back
		if e > CLOSE_AT:
			at.z += 0.012 * exp(-(e - CLOSE_AT) / 0.05)  # and run home
	if roll == 0.0 and at == Vector3.ZERO:
		return Transform3D.IDENTITY
	return Transform3D(Basis(Vector3(0, 0, 1), roll) * Basis(Vector3(1, 0, 0), -pitch), at)


## Where the rifle is drawn: in front of his own view, or in his hands.
func _hold() -> void:
	on_body = 0
	var rig := player.rig
	if rig == null or rig.camera == null:
		return
	var cam := rig.camera
	var irons := iron() and (rig.mode == "first" or rig.close_view or aim_k > 0.5)
	if rig.mode == "first" or rig.close_view or irons:
		# Right of the view and below it, the muzzle ahead, coming up to the eye
		# (with iron sights: the sights on the middle of the view, the stock at his cheek).
		var to := Vector3(0.0, -SIGHT_Y, EYE_BACK) if iron() else Vector3(0.0, -SCOPE_UP, 0.02)
		var at := Vector3(lerpf(0.16, to.x, aim_k), lerpf(-0.2, to.y, aim_k), lerpf(0.05, to.z, aim_k))
		var b := cam.global_basis * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -0.04 * (1.0 - aim_k) - _kick * 4.0)
		global_transform = Transform3D(b, cam.global_transform * at) * work()
		return
	# Third person (Matt, 2026-12-11): slung across his back, the butt at
	# his right hip, the muzzle up past his left shoulder. Lying down, or
	# bringing it up to sight in, it is in his hands in front of him.
	if player.body != null and player.body.visible:
		# The animated owner: in his hands lying down or sighting in, slung otherwise.
		if player.stance == Player.Stance.PRONE or aim_k > 0.02 or sighting or player.body.aim_k > 0.05:
			global_transform = player.body.rifle_in_hands() * work()
			on_body = 2
		else:
			global_transform = player.body.rifle_slung()
			on_body = 1
		return
	var face := Basis(Vector3.UP, player.heading)
	var base := player.global_position
	if player.stance == Player.Stance.PRONE:
		global_transform = Transform3D(face, base + face * Vector3(0.15, 0.18, 0.6)) * work()
	elif aim_k > 0.02 or sighting:
		var hip := 0.45 if player.stance == Player.Stance.CROUCH else 0.92
		global_transform = Transform3D(face * _port_arms(), base + face * Vector3(-0.18, hip, 0.2)) * work()
	else:
		var low := -0.5 if player.stance == Player.Stance.CROUCH else 0.0
		global_transform = Transform3D(face * _slung(), base + face * Vector3(-0.2, 0.78 + low, -0.2))


func _sling() -> void:
	on_body = 0
	if player.body != null and player.body.visible:
		global_transform = player.body.rifle_slung()
		on_body = 1
		return
	var face := Basis(Vector3.UP, player.heading)
	var low := -0.5 if player.stance == Player.Stance.CROUCH else (-0.62 if player.stance == Player.Stance.PRONE else 0.0)
	global_transform = Transform3D(face * _slung(), player.global_position + face * Vector3(-0.2, 0.78 + low, -0.2))


## Slung on his back: the butt at his right hip, the muzzle up past his left
## shoulder, the scope outward behind him (his own space, facing +Z).
static func _slung() -> Basis:
	var along := Vector3(0.4, 0.9, -0.04).normalized()
	return Basis.looking_at(-along, Vector3(0, 0, -1))


## Carried across the chest: the butt at his right hip, the muzzle up past
## his left shoulder, the scope outward (his own space, facing +Z).
static func _port_arms() -> Basis:
	var along := Vector3(0.42, 0.8, 0.28).normalized()
	return Basis.looking_at(-along, Vector3(0, 0, 1))


## The line of the shot: from his eye along the view (the camera's forward
## through the scope, from the hip toward what lies under the middle of the
## view). [from, dir]
func aim_ray() -> Array:
	if test_from != Vector3.INF and test_dir != Vector3.ZERO:
		return [test_from, test_dir.normalized()]
	var cam := player.rig.camera
	var dir := -cam.global_basis.z
	var eye := player.eye()
	if player.rig.mode == "first" or at_eye():
		return [cam.global_position if at_eye() else eye, dir]
	# From behind: the middle of the view is beyond him.
	var far := cam.global_position + dir * _ground_along(cam.global_position, dir)
	return [eye, (far - eye).normalized()]


func _ground_along(from: Vector3, dir: Vector3) -> float:
	var t := 2.0
	while t < 400.0:
		var p := from + dir * t
		if p.y <= maxf(Game.terrain.height_at(p.x, p.z), Game.WATER_LEVEL):
			return t
		t += 2.0
	return 400.0


## How far a shot would go off now, radians at most: tight at the eye, wide
## from the hip (wider still on the move and just after a shot). The Hud's
## hip crosshair is drawn this wide.
func spread_now() -> float:
	var spread := SCOPE_SPREAD if scoped() else IRON_SPREAD if at_eye() else lerpf(HIP_SPREAD, IRON_SPREAD, aim_k)
	if player != null and player.moving:
		spread *= MOVE_SPREAD
	if not at_eye():
		spread *= 1.0 + SHOT_BLOOM * clampf(_bolt / BOLT_TIME, 0.0, 1.0)
	return spread


## The left mouse button. True if a shot went off.
func fire() -> bool:
	if player == null or not player.armed() or not ready_to_fire():
		if player != null and player.armed() and ammo == "round" and rounds <= 0 and _reload <= 0.0:
			reload()
		return false
	var dart := ammo == "dart"
	var speed := DART_SPEED if dart else MUZZLE_SPEED
	var zero := DART_ZERO if dart else ZERO
	var ray := aim_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var spread := 0.0 if test_steady else spread_now()
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(dir).normalized()
	var a := _rng.randf() * TAU
	var r := sqrt(_rng.randf()) * spread
	dir = (dir + side * cos(a) * r + up * sin(a) * r).normalized()
	# Zeroed at ZERO meters: it leaves a hair above the line and falls back through it there.
	var t0 := zero / speed
	dir = (dir + up * (0.5 * GRAVITY * t0 * t0 / zero)).normalized()
	_bullets.append({"p": from + dir * 0.6, "v": dir * speed, "gone": 0.6, "dart": dart})
	shots += 1
	_bolt_sound = 0.35
	if dart:
		# A dart is quiet: a pop, nothing hears it.
		darts -= 1
		_bolt = DART_LOAD
		_kick = 0.01
		Audio.at("rifle", player.eye(), -16.0, _rng.randf_range(1.7, 1.8))
		return true
	rounds -= 1
	_bolt = BOLT_TIME
	_kick = 0.02 if at_eye() else 0.035
	Audio.at("rifle", player.eye(), 0.0, _rng.randf_range(0.96, 1.04))
	if Game.fx != null:
		var muzzle := global_transform * Vector3(0, 0, LENGTH)
		Game.fx.dust(muzzle if visible else from + dir * 1.5, 0.25)
	_heard(player.position)
	return true


## The shot is heard round where he stands.
func _heard(at: Vector3) -> void:
	if Game.livestock != null:
		Game.livestock.scare(at, HEARD * 0.7)
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		var dist := Vector2(d.position.x - at.x, d.position.z - at.z).length()
		if dist < HEARD:
			d.heard_shot(at, dist)


## Bullets in the air, a step at a time so none passes through anything.
func _fly(dt: float) -> void:
	var keep: Array[Dictionary] = []
	for b in _bullets:
		var p: Vector3 = b["p"]
		var v: Vector3 = b["v"]
		var left := dt
		var done := false
		var dart: bool = b.get("dart", false)
		while left > 0.0 and not done:
			var step := minf(left, 0.02)
			left -= step
			var np := p + v * step + Vector3.DOWN * 0.5 * GRAVITY * step * step
			v += Vector3.DOWN * GRAVITY * step
			done = _segment(p, np, dart)
			p = np
			b["gone"] = float(b["gone"]) + v.length() * step
			if float(b["gone"]) > (DART_REACH if dart else REACH) or not Game.map.in_bounds(Game.map.world_to_cell(p)):
				done = true
		if not done:
			b["p"] = p
			b["v"] = v
			keep.append(b)
	_bullets = keep


## One leg of a bullet's flight from `a` to `b`: true if it struck something.
func _segment(a: Vector3, b: Vector3, dart := false) -> bool:
	var seg := b - a
	var length := seg.length()
	if length < 0.001:
		return false
	var dir := seg / length
	# The ground or the water, sampled each meter.
	var ground := -1.0
	var t := 0.0
	while t <= length:
		var q := a + dir * t
		if q.y <= maxf(Game.terrain.height_at(q.x, q.z), Game.WATER_LEVEL):
			ground = t
			break
		t += 1.0
	var reach := ground if ground >= 0.0 else length
	var hit_dino: Dinosaur = null
	var hit_mult := 1.0
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.visible or d.model == null:
			continue
		var c := d.position
		var size := d.girth() + d.model.head_height() * 2.0 + 4.0
		var near := clampf((c - a).dot(dir), 0.0, reach)
		if (a + dir * near).distance_squared_to(c) > size * size:
			continue
		if d.flight != null and d.flight.active and not d.model.visible:
			# In the air the gliding model is drawn: a ball round its body.
			var along := (c - a).dot(dir)
			if along > 0.0 and along < reach and (a + dir * along).distance_to(c) < 2.2:
				reach = along
				hit_dino = d
				hit_mult = BODY
			continue
		var struck: Array = d.model.ray_hit(a, dir, reach)
		if not struck.is_empty():
			reach = struck[0]
			hit_dino = d
			hit_mult = struck[1]
	var stock: Stock = Game.livestock.pick(a, dir, reach, 0.05, true) if Game.livestock != null else null
	if stock != null:
		reach = (stock.position - a).dot(dir)
		hit_dino = null
	var big := Game.titan.ray_hit(a, dir, reach) if Game.titan != null else -1.0
	if big >= 0.0 and big < reach:
		reach = big
		hit_dino = null
		stock = null
	var at := a + dir * reach
	if dart:
		if hit_dino != null:
			hits += 1
			hit_dino.dart(player.position if player != null else at)
			_mark(false)
			_tell("Darted %s." % hit_dino.display_name)
		elif stock != null:
			_tell("The dart hit a %s." % stock.kind)
			if Game.livestock != null:
				Game.livestock.scare(at, STRIKE_SCARE)
		elif big >= 0.0:
			_tell("The dart did nothing to %s." % Titan.NAME)
		elif ground < 0.0:
			return false
		if Game.fx != null and hit_dino == null:
			Game.fx.dust(at, 0.15)
		return true
	if hit_dino != null:
		_strike_dino(hit_dino, hit_mult, at)
	elif stock != null:
		var was := stock.dead
		stock.take_damage(1.0e6, player)
		hits += 1
		if stock.dead and not was:
			_tell("Killed the %s." % stock.kind)
		_mark(stock.dead)
		if stock.dead and not was:
			kills += 1
			Survival.note_kill(player, stock.kind, player.position.distance_to(stock.position) if player != null else 0.0)
	elif big >= 0.0:
		Game.titan.take_damage(DAMAGE, self)
		hits += 1
		_mark(false)
	elif ground < 0.0:
		return false
	if Game.fx != null:
		if at.y <= Game.WATER_LEVEL + 0.05 and hit_dino == null and stock == null:
			Game.fx.splash(Vector3(at.x, Game.WATER_LEVEL, at.z), 0.4)
		else:
			Game.fx.dust(at, 0.35)
	if Game.livestock != null:
		Game.livestock.scare(at, STRIKE_SCARE)
	return true


func _strike_dino(d: Dinosaur, mult: float, _at: Vector3) -> void:
	hits += 1
	var amount := d.max_health() * (d.health + 1.0) if mult >= VITAL or one_shot(d, mult) \
			else share(d.weight_kg(), mult) * d.max_health()
	d.shot(amount, "shot by you", player.position if player != null else Vector3.INF, mult >= LIMB and mult < BODY)
	_mark(d.dead, mult >= VITAL)
	if d.dead:
		kills += 1
		Survival.note_kill(player, d.species, player.position.distance_to(d.position) if player != null else 0.0)
		_tell("Killed %s%s." % [d.display_name, " with a head shot" if mult >= VITAL else ""])
	# A hit that does not kill says nothing on the screen (Matt, 2026-12-12:
	# "remove the text on the screen saying you hit the dinosaur"): the hit
	# marker and its sound tell it.


## Matt, 2026-12-12: "make deinonychus and anything smaller than him to be a
## one-shot kill anywhere except the legs", "or the tail": a hit in the body,
## chest, neck or head kills any Deinonychus, and any other animal no heavier
## than a grown one of ordinary build (75 kg: the young of bigger kinds).
static func one_shot(d: Dinosaur, zone: float) -> bool:
	if zone < BODY:
		return false
	return d.species == "deinonychus" or d.weight_kg() <= float(Game.SPECIES["deinonychus"]["mass"])


## The share of its health a hit in `zone` takes from an animal of `kg`.
static func share(kg: float, zone: float) -> float:
	return zone / pow(maxf(1.0, kg / REF_MASS), TOUGH)


func _tell(text: String) -> void:
	last = text
	last_t = 3.0


## The hit marker and its sound (Matt, 2026-12-12: "show a hitmarker and a
## quick thudding/clunking sound (like in FPS games). Make it satisfying"):
## heard at his ear however far the animal, a heavier one for a kill.
func _mark(kill: bool, head := false) -> void:
	mark_t = MARK_KILL_TIME if kill else MARK_TIME
	mark_kill = kill
	mark_head = head
	if player != null:
		Audio.at("hit_kill" if kill else "hit_flesh", player.eye(), 0.0, _rng.randf_range(0.96, 1.04))


func in_flight() -> int:
	return _bullets.size()


## The model with its sights laid over again in code (made once): a U-notch
## rear leaf and a post with a brass bead, on the line `SIGHT_Y` over the bore
## where the model's own stand, crisp where the reduced mesh smeared them.
static func _with_sights() -> Mesh:
	if _sighted != null or _mesh == null:
		return _sighted if _sighted != null else _mesh
	var m := ArrayMesh.new()
	var arrays := _mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] += BORE_SHIFT
	arrays[Mesh.ARRAY_VERTEX] = verts
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, _mesh.surface_get_material(0))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dark := Color(0.05, 0.05, 0.055)
	var top := BARREL_TOP_REAR
	# Rear leaf: a base on the barrel and two cheeks either side of a U notch.
	_box(st, Vector3(-0.008, top - 0.004, REAR_Z - 0.006), Vector3(0.008, top + 0.003, REAR_Z + 0.01), dark)
	_box(st, Vector3(-0.008, top + 0.003, REAR_Z), Vector3(-0.003, SIGHT_Y + 0.004, REAR_Z + 0.003), dark)
	_box(st, Vector3(0.003, top + 0.003, REAR_Z), Vector3(0.008, SIGHT_Y + 0.004, REAR_Z + 0.003), dark)
	_box(st, Vector3(-0.003, top + 0.003, REAR_Z), Vector3(0.003, SIGHT_Y - 0.0055, REAR_Z + 0.003), dark)
	# Front: a ramp on the muzzle, a thin post and a brass bead on it.
	var ftop := BARREL_TOP_FRONT
	_box(st, Vector3(-0.006, ftop - 0.004, FRONT_Z - 0.03), Vector3(0.006, ftop + 0.006, FRONT_Z + 0.004), dark)
	_box(st, Vector3(-0.0015, ftop + 0.006, FRONT_Z - 0.004), Vector3(0.0015, SIGHT_Y, FRONT_Z), dark)
	_box(st, Vector3(-0.0025, SIGHT_Y - 0.0025, FRONT_Z - 0.005), Vector3(0.0025, SIGHT_Y + 0.0025, FRONT_Z), Color(0.85, 0.66, 0.3))
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.45
	mat.metallic = 0.5
	# The environment's ambient light is off: a little of their own so they read in shade.
	mat.emission_enabled = true
	mat.emission = Color(0.1, 0.1, 0.11)
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit().surface_get_arrays(0))
	m.surface_set_material(1, mat)
	_sighted = m
	return m


static func _box(st: SurfaceTool, a: Vector3, b: Vector3, col: Color) -> void:
	var p := [Vector3(a.x, a.y, a.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z),
			Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)]
	# Faces wound to face outward (Godot: clockwise from the front).
	for f: Array in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [3, 7, 6, 2], [0, 4, 7, 3], [1, 2, 6, 5]]:
		st.set_smooth_group(-1)
		st.set_color(col)
		for k: int in [f[0], f[1], f[2], f[0], f[2], f[3]]:
			st.add_vertex(p[k])
