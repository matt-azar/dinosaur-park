class_name Goat
extends Node3D
## A goat let out by a Livestock Feeder (`Livestock`): it grazes near the
## feeder, runs when a hunter comes for it, and once killed lies as a carcass
## with `meat` kilograms on it until that is eaten or it spoils.
## Scenery to everything but meat-eaters: not selectable, not saved.

const MEAT := 45.0        # kilograms a meat-eater gets from one goat
const HP := 40.0
const WALK := 1.0
const RUN := 5.0          # slower than every meat-eater's run, so a chase ends
const ROAM := 6           # cells from the feeder it grazes in
const SPOIL_DAYS := 0.5   # how long a carcass lies
const SHOW_REACH := 150.0

var feeder: Building
var home := Vector2i.ZERO
var dead := false
var health := 1.0
var meat := MEAT
var display_name := "a goat"

var _heading := 0.0
var _speed := 0.0
var _goal := Vector3.INF
var _wait := 1.0
var _phase := 0.0
var _look_t := 0.0
var _hunter: Dinosaur
var _side := 1.0
var _dead_time := 0.0
var _coat := 0
var _pose := -1
var _mi: MeshInstance3D

static var _meshes: Array[ArrayMesh] = []


func setup(from: Building, c: Vector2i) -> void:
	feeder = from
	home = c
	position = Game.map.cell_center(c)
	position.y = Game.map.road_y(position.x, position.z)
	_heading = randf() * TAU
	rotation.y = _heading
	_side = 1.0 if randf() < 0.5 else -1.0
	_coat = randi() % 2
	_mi = MeshInstance3D.new()
	_mi.material_override = MeshBuilder.shared_material()
	_mi.visibility_range_end = SHOW_REACH
	add_child(_mi)
	_set_pose(0)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func take_damage(amount: float, _attacker: Node) -> void:
	if dead:
		return
	health -= amount / HP
	if health <= 0.0:
		dead = true
		health = 0.0
		_speed = 0.0
		_set_pose(0)
		# Lies on its side.
		_mi.rotation.z = PI * 0.5
		_mi.position.y = 0.16


func remove() -> void:
	if Game.livestock != null:
		Game.livestock.goats.erase(self)
	queue_free()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	if dead:
		_dead_time += dt
		if meat <= 0.05 or _dead_time > Game.DAY_LENGTH * SPOIL_DAYS:
			remove()
		return
	var map := Game.map
	var here := cell()
	if not map.in_bounds(here) or not map.is_walkable(here):
		remove()
		return
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 0.3
		_hunter = _find_hunter()
	var want := 0.0
	var dir := Vector3.ZERO
	if _hunter != null:
		var away := Vector3(position.x - _hunter.position.x, 0, position.z - _hunter.position.z)
		if away.length() < 0.1:
			away = Vector3(sin(_heading), 0, cos(_heading))
		dir = away.normalized()
		want = RUN
		_goal = Vector3.INF
	elif _goal != Vector3.INF:
		var to := Vector3(_goal.x - position.x, 0, _goal.z - position.z)
		if to.length() < 0.4:
			_goal = Vector3.INF
			_wait = randf_range(3.0, 10.0)
		else:
			dir = to.normalized()
			want = WALK
	else:
		_wait -= dt
		if _wait <= 0.0:
			_pick_goal()
			_wait = 2.0
	_speed = move_toward(_speed, want, 8.0 * dt)
	if _speed > 0.01 and dir != Vector3.ZERO:
		var moved := false
		# Blocked by a fence, water or a building: turn along it.
		for turn: float in [0.0, 1.0, -1.0, 2.1, -2.1]:
			var d := dir.rotated(Vector3.UP, turn * _side)
			var np := position + d * _speed * dt
			var c1 := map.world_to_cell(np)
			if c1 == here or (map.can_step(here, c1) and map.region_of(c1) == map.region_of(here)):
				position = np
				var diff := wrapf(atan2(d.x, d.z) - _heading, -PI, PI)
				_heading += clampf(diff, -9.0 * dt, 9.0 * dt)
				moved = true
				break
		if not moved:
			_speed = 0.0
			_goal = Vector3.INF
			_side = -_side
	position.y = map.road_y(position.x, position.z)
	rotation.y = _heading
	if _speed > 0.05:
		_phase += _speed * dt / (0.9 if _speed > 2.0 else 0.5)
		_set_pose(1 + (int(_phase) & 1))
		_mi.position.y = absf(sin(_phase * PI)) * 0.07 if _speed > 2.0 else 0.0
	else:
		_set_pose(0)
		_mi.position.y = 0.0


## The nearest dinosaur that is hunting this goat and near enough to notice.
func _find_hunter() -> Dinosaur:
	var best: Dinosaur = null
	var best_d := 18.0 * 18.0
	for d in Game.dinosaurs:
		if d.dead or d.state != Dinosaur.State.HUNT or d._target != self:
			continue
		var dist := position.distance_squared_to(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	return best


func _pick_goal() -> void:
	var map := Game.map
	var here := cell()
	var r := map.region_of(here)
	for k in 4:
		var c := home + Vector2i(randi_range(-ROAM, ROAM), randi_range(-ROAM, ROAM))
		if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == r:
			_goal = map.cell_center(c) + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6))
			return


func _set_pose(p: int) -> void:
	if p == _pose:
		return
	_pose = p
	if _meshes.is_empty():
		for coat in 2:
			for pose in 3:
				_meshes.append(_build(coat, pose))
	_mi.mesh = _meshes[_coat * 3 + p]


## One goat, facing +Z, feet on the ground: about 0.7 m at the shoulder.
## `pose` 0 stands, 1 and 2 are the two halves of a stride.
static func _build(coat: int, pose: int) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_PLAIN
	var hair := Color(0.86, 0.83, 0.76) if coat == 0 else Color(0.44, 0.35, 0.27)
	var dark := hair.darkened(0.45)
	var horn := Color(0.3, 0.27, 0.22)
	mb.add_sphere(Transform3D(Basis(), Vector3(0, 0.56, 0)), Vector3(0.19, 0.2, 0.42), 8, 5, hair)
	# Neck, head, muzzle, beard, ears, horns, tail.
	mb.add_bar(Vector3(0, 0.62, 0.3), Vector3(0, 0.86, 0.47), 0.13, 0.16, hair)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, 0.9, 0.55)), Vector3(0.14, 0.15, 0.24), hair)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, 0.85, 0.68)), Vector3(0.1, 0.1, 0.1), dark)
	mb.add_bar(Vector3(0, 0.8, 0.62), Vector3(0, 0.7, 0.6), 0.04, 0.05, dark)
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(sx * 0.06, 0.95, 0.47), Vector3(sx * 0.16, 0.93, 0.44), 0.07, 0.03, dark)
		mb.add_bar(Vector3(sx * 0.045, 0.97, 0.48), Vector3(sx * 0.07, 1.12, 0.36), 0.035, 0.035, horn)
	mb.add_bar(Vector3(0, 0.66, -0.4), Vector3(0, 0.74, -0.47), 0.05, 0.05, dark)
	# Legs: front left and hind right swing together.
	var swing := 0.0 if pose == 0 else (0.45 if pose == 1 else -0.45)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var a := swing * sx * sz
			var hip := Vector3(sx * 0.11, 0.46, sz * 0.27)
			var foot := hip + Vector3(0, -0.46 * cos(a), 0.46 * sin(a))
			if absf(a) > 0.01 and a * sz > 0.0:
				foot.y += 0.05
			mb.add_bar(hip, foot, 0.07, 0.07, hair if foot.y > 0.2 else dark)
			mb.add_bar(foot + Vector3(0, 0.07, 0), foot, 0.065, 0.065, horn)
	return mb.commit()
