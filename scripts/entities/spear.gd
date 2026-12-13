class_name Spear
extends Node3D
## The owner's spear in a nature reserve (Matt, 2026-12-12, from the survival
## list he approved: "a spear as a quiet weapon"). Made by hand from two wood
## and a length of fiber (`Ailments.make`), one at a time. In his hands when
## `Player.held` is "spear": the left button thrusts (REACH meters, what the
## point finds first), the right one throws it (THROW m/s along his aim,
## falling as it flies). Thrown, it lies where it struck until he picks it up
## (F). It makes no sound an animal hears: no herd bolts from it and no
## hunter comes to it, but what it wounds bleeds and a wounded carnivore
## turns on him as with the rifle. It does THRUST or THROWN of the rifle's
## damage for the place it hits, and a head hit is no sure kill. Livestock
## fall to one hit. The model is fal's (`camp_spear`), lying along +X.

const REACH := 2.9
const THROW := 21.0
const GRAVITY := 9.8
const RANGE := 60.0
const THRUST := 0.45           # of the rifle's damage for the zone
const THROWN := 0.6
const HEAD := 2.2              # the zone a head hit counts as (the rifle's kills outright)
const STOCK_SPREAD := 0.12     # meters round the line within which it takes a goat or a pig
const JAB := 0.28              # real seconds a thrust takes
const PICK_UP := 2.2           # meters from which he takes it up again
const LENGTH := 2.0
const MODEL := "res://assets/environment/camp_spear.res"

var player: Player
var flying := false
var lying := false             # thrown and on the ground
var last := ""                 # what the last thrust or throw did
var _v := Vector3.ZERO
var _gone := 0.0
## Where a thrown spear is on its flight. Not read back from the node, which
## `_point` sets off the line by the model's middle: read back, that offset
## was added again each step and a throw came down after about 7 m in place of 17.
var _flight := Vector3.ZERO
var _jab := -1.0
var _struck := false
var _model: MeshInstance3D
static var _mesh: Mesh


func _ready() -> void:
	top_level = true
	if _mesh == null:
		_mesh = load(MODEL) as Mesh if ResourceLoader.exists(MODEL) else null
		# One straight shaft along +X, or the plain one (a generated mesh came out as two crossed).
		if _mesh == null or _mesh.get_aabb().size.z > 0.4 or _mesh.get_aabb().size.y > 0.4:
			_mesh = _build()
	_model = MeshInstance3D.new()
	_model.mesh = _mesh
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)
	visible = false


func in_hand() -> bool:
	return player != null and player.held == "spear" and int(player.pack.get("spear", 0)) > 0 and Game.has(&"kit") \
			and player.rig != null and player.rig.walking() and player.busy == "" and not player.swimming


func busy() -> bool:
	return _jab >= 0.0


## Where he aims from and along: the camera's line in his own view, else his
## eye and facing with the camera's pitch.
func _aim() -> Array:
	var rig := player.rig
	if rig != null and rig.camera != null and rig.walking():
		var dir := -rig.camera.global_basis.z
		if rig.mode == "first" or rig.close_view:
			return [rig.camera.global_position, dir]
		return [player.eye(), dir]
	var f := player.facing()
	return [player.eye(), Vector3(sin(f), 0, cos(f))]


## Left mouse: a thrust.
func thrust() -> void:
	if busy() or not in_hand():
		return
	_jab = 0.0
	_struck = false
	player.gesture("chop")


## Tests: the thrust lands at once along `dir` from `from`.
func thrust_now(from: Vector3, dir: Vector3) -> bool:
	return _hit(from, dir.normalized(), REACH, THRUST)


## Right mouse: throws it along his aim.
func throw() -> bool:
	if busy() or not in_hand():
		return false
	var aim := _aim()
	var dir: Vector3 = (aim[1] as Vector3).normalized()
	launch((aim[0] as Vector3) + dir * 0.6 + Vector3.UP * 0.1, (dir + Vector3.UP * 0.04).normalized() * THROW)
	player.gesture("chop")
	return true


func launch(from: Vector3, v: Vector3) -> void:
	player.pack["spear"] = 0
	flying = true
	lying = false
	_gone = 0.0
	_v = v
	_flight = from
	global_position = from
	if player.held == "spear":
		player.set_held(player.last_held if player.last_held != "spear" else "axe")


## He takes it up from where it lies.
func take() -> void:
	lying = false
	flying = false
	visible = false
	player.pack["spear"] = 1
	player.say("You", "Spear recovered.")


func near(p: Vector3) -> bool:
	return lying and Vector2(global_position.x - p.x, global_position.z - p.z).length() <= PICK_UP


## Put down at `at` (a load: it lay there).
func lie_at(at: Vector3) -> void:
	flying = false
	lying = true
	visible = true
	at.y = maxf(Game.map.ground_y(at.x, at.z), Game.WATER_LEVEL)
	global_transform = Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3(0, 0, 1), -0.5), at + Vector3(0, 0.45, 0))


func _process(delta: float) -> void:
	if player == null:
		return
	if flying:
		visible = true
		_fly(Game.sim_dt(delta) if Game.speed > 0.0 else 0.0)
		return
	if lying:
		visible = true
		return
	visible = in_hand()
	if not visible:
		_jab = -1.0
		return
	var push := 0.0
	if _jab >= 0.0:
		var was := _jab
		_jab += delta
		push = sin(clampf(_jab / JAB, 0.0, 1.0) * PI)
		if not _struck and was < JAB * 0.5 and _jab >= JAB * 0.5:
			_struck = true
			var aim := _aim()
			if not _hit(player.eye(), (aim[1] as Vector3).normalized(), REACH, THRUST):
				last = ""
		if _jab >= JAB:
			_jab = -1.0
	_hold(push)


func _hold(push: float) -> void:
	var rig := player.rig
	if rig == null or rig.camera == null:
		return
	if rig.mode == "first" or rig.close_view:
		var cam := rig.camera.global_basis
		var fwd := (-cam.z + cam.y * 0.12).normalized()
		_point(rig.camera.global_transform * Vector3(0.32, -0.36, -0.5 - push * 0.7), fwd)
		return
	var f := player.facing()
	var face := Vector3(sin(f), 0, cos(f))
	var right := Vector3(face.z, 0, -face.x)
	var low := -0.45 if player.stance == Player.Stance.CROUCH else (-0.85 if player.stance == Player.Stance.PRONE else 0.0)
	var hand := player.global_position - right * 0.32 + Vector3(0, 1.05 + low, 0) + face * (0.25 + push * 0.8)
	_point(hand, (face + Vector3.UP * (0.55 - push * 0.5)).normalized())


## The model lies along +X with its point at +X: the middle of the shaft at `at`, the point toward `dir`.
func _point(at: Vector3, dir: Vector3) -> void:
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var z := dir.cross(up).normalized()
	var y := z.cross(dir).normalized()
	global_transform = Transform3D(Basis(dir, y, z), at - y * _mid_y())


static func _mid_y() -> float:
	return _mesh.get_aabb().get_center().y if _mesh != null else 0.0


func _fly(sdt: float) -> void:
	var left := sdt
	while left > 0.0 and flying:
		var step := minf(left, 0.02)
		left -= step
		var p := _flight
		var np := p + _v * step + Vector3.DOWN * 0.5 * GRAVITY * step * step
		_flight = np
		_v += Vector3.DOWN * GRAVITY * step
		var seg := np - p
		var length := seg.length()
		var dir := seg / maxf(length, 0.0001)
		_gone += length
		if _hit(p, dir, length, THROWN):
			lie_at(p + dir * minf(length, 0.5))
			return
		if np.y <= maxf(Game.terrain.height_at(np.x, np.z), Game.WATER_LEVEL) or _gone > RANGE or not Game.map.in_bounds(Game.map.world_to_cell(np)):
			# Stuck in the ground, the shaft up and back along its flight.
			flying = false
			lying = true
			np.y = maxf(Game.terrain.height_at(np.x, np.z), Game.WATER_LEVEL)
			_point(np - dir * LENGTH * 0.35, dir)
			return
		_point(np, _v.normalized())


## What the point finds within `reach` of `from` along `dir`: true if an animal.
## The axe's blow lands through here too (`weapon` "axe", Axe.FORCE), so both
## go down the one damage path, `Dinosaur.shot`.
func _hit(from: Vector3, dir: Vector3, reach: float, force: float, weapon := "spear") -> bool:
	# What it meets first (`Strike`): a dinosaur's hit shapes, or a goat or a
	# pig within STOCK_SPREAD of the line, nearer.
	var hit := Strike.ray(from, dir, reach, Strike.DINOS | Strike.STOCK, STOCK_SPREAD)
	var hit_dino: Dinosaur = hit.what as Dinosaur
	var mult := hit.zone
	var stock: Stock = hit.what as Stock
	if stock != null:
		var was := stock.dead
		stock.take_damage(1.0e6, player)
		if stock.dead and not was:
			Survival.note_kill(player, stock.kind, player.position.distance_to(stock.position))
		last = ("Killed the %s." if stock.dead and not was else "Hit the %s.") % stock.kind
		player.say("You", last)
		return true
	if hit_dino == null:
		return false
	var zone := minf(mult, HEAD) if mult >= Rifle.VITAL else mult
	var amount := Rifle.share(hit_dino.weight_kg(), zone) * force * hit_dino.max_health()
	hit_dino.shot(amount, "speared by you" if weapon == "spear" else "killed with your axe", player.position)
	if hit_dino.dead:
		Survival.note_kill(player, hit_dino.species, player.position.distance_to(hit_dino.position))
		last = "Killed %s with the %s." % [hit_dino.display_name, weapon]
	else:
		last = ("Speared %s." if weapon == "spear" else "Axe hit %s.") % hit_dino.display_name
	player.say("You", last)
	return true


## A plain shaft and point if the model is missing.
static func _build() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_WOOD
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(0, 0.02, 0)), Vector3(LENGTH - 0.25, 0.035, 0.035), Color(0.62, 0.46, 0.28))
	mb.mat = Tex.S_METAL
	mb.add_box(Transform3D(Basis.IDENTITY, Vector3(LENGTH * 0.5 - 0.1, 0.02, 0)), Vector3(0.25, 0.05, 0.02), Color(0.25, 0.25, 0.27))
	return mb.commit()
