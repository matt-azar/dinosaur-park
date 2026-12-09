class_name Cleaner
extends Node3D
## A cleaner from a Cleaning Hut. Walks the paths to the worst litter (any
## scrap that shows, wherever it lies: nearer and worse first), sweeps it up,
## and moves on. With the paths clean he walks a round among the guests
## (`_patrol`) so as to be near the next thing dropped (Matt, 2026-12-09).

const SPEED := 1.7
const SWEEP_RATE := 0.6   # litter removed per second at the swept tile
## Litter on a tile from which he sweeps it: just under what LitterRenderer
## draws (0.15, one stray drop), so nothing that shows is ever left.
const SWEEP_FROM := 0.14

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"
var health := 1.0            # only the helicopter's gun takes it
var target := ParkMap.NO_CELL
var swept := 0.0          # total litter picked up

var _route: Array[Vector3] = []
var _version := -1
var _sweeping := 0.0
var _think := 0.0
var _phase := 0.0
var _gait := Gait.new()
var _body: MultiMeshInstance3D
var _stride := 0.0
var _rng := RandomNumberGenerator.new()


func setup(hut: Building) -> void:
	home = hut
	_rng.seed = hash(hut.origin) + Game.staff.cleaners.size() * 7919 if Game.staff != null else hash(hut.origin)
	profile = NpcProfile.new(Person.TYPE_CLEANER)
	_body = Person.single(profile.variant, profile.look)
	display_name = "Cleaner %s" % profile.first_name
	add_child(_body)
	var cells := Game.map.access_cells(hut, "visitor")
	var start := cells[0] if not cells.is_empty() else hut.origin
	position = Game.map.cell_center(start)


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta) * Player.work_boost(self)   # faster for a while after a chat with the owner
	if dt <= 0.0:
		return
	var map := Game.map
	if _sweeping > 0.0:
		_sweeping -= dt
		swept += map.sweep(target, SWEEP_RATE * dt)
		_body.rotation.y += dt * 2.0
		_step(dt)
		if _sweeping <= 0.0 or map.litter_near(target) < 0.05:
			_sweeping = 0.0
			target = ParkMap.NO_CELL
		return
	_think -= dt
	if target == ParkMap.NO_CELL and _think <= 0.0:
		_think = 1.5
		_pick_target()
	if _route.is_empty():
		_step(dt)
		if target != ParkMap.NO_CELL:
			_sweeping = 3.0
			status = "Sweeping"
		return
	if _version != map.graph_version:
		if target == ParkMap.NO_CELL or not _route_to(target):
			_route.clear()
			target = ParkMap.NO_CELL
			return
	var tgt := _route[0]
	var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
	var dist := to.length()
	var step := SPEED * dt
	if dist <= step:
		position.x = tgt.x
		position.z = tgt.z
		_route.pop_front()
	else:
		position += to / dist * step
		rotation.y = atan2(to.x, to.z)
	position.y = Game.map.ground_y(position.x, position.z)
	_step(dt)


## Legs by the ground covered (see Gait); the body turns round to its heading.
func _step(dt: float) -> void:
	_gait.step(dt, position, rotation.y)
	_phase = _gait.phase
	if _sweeping <= 0.0:
		_body.rotation.y = _gait.yaw - rotation.y
	Person.set_pose(_body, _gait.phase, _gait.stride)


## The most littered path tile, discounted by distance and skipping tiles
## another cleaner is already heading for.
func _pick_target() -> void:
	var map := Game.map
	var my := map.world_to_cell(position)
	var best := ParkMap.NO_CELL
	var best_score := -INF
	var taken: Dictionary = Game.staff.cleaner_targets(self) if Game.staff != null else {}
	for id in map.visitor_graph.get_point_ids():
		var amount := map.litter[id]
		if amount < SWEEP_FROM:
			continue
		var c := map.cell_of(id)
		if taken.has(c):
			continue
		var score := amount - Vector2(c - my).length() * 0.015
		if score > best_score:
			best_score = score
			best = c
	if best != ParkMap.NO_CELL and _route_to(best):
		target = best
		status = "Heading to litter"
		return
	target = ParkMap.NO_CELL
	status = "Paths are clean"
	if _route.is_empty():
		_patrol()


## Nothing to sweep: a walk to where some guest is (litter starts where the
## guests are), or back to the hut when the park is empty.
func _patrol() -> void:
	var map := Game.map
	var n := Game.visitors.size()
	for k in 4:
		if n == 0:
			break
		var v: Visitor = Game.visitors[_rng.randi() % n]
		if not is_instance_valid(v) or v.hidden:
			continue
		var c := map.world_to_cell(v.position)
		if map.in_bounds(c) and map.visitor_graph.has_point(map.idx_v(c)) and _route_to(c):
			return
	var home_cells: Array[Vector2i] = []
	if is_instance_valid(home):
		home_cells = map.access_cells(home, "visitor")
	if not home_cells.is_empty() and map.world_to_cell(position) != home_cells[0]:
		_route_to(home_cells[0])


func _route_to(c: Vector2i) -> bool:
	var map := Game.map
	var g := map.visitor_graph
	var my := map.world_to_cell(position)
	if not map.in_bounds(my) or not map.in_bounds(c):
		return false
	var from_id := map.idx_v(my)
	if not g.has_point(from_id):
		if g.get_point_count() == 0:
			return false
		from_id = g.get_closest_point(Vector2(my))
	var to_id := map.idx_v(c)
	if not g.has_point(to_id):
		return false
	var ids := g.get_id_path(from_id, to_id)
	if ids.is_empty():
		return false
	_route.clear()
	for id in ids:
		_route.append(map.cell_center(map.cell_of(int(id))))
	_version = map.graph_version
	return true


## The helicopter's gun on him (Matt, 2026-12-09): see `Staff.lost`.
func shot(amount: float) -> void:
	health -= amount / Game.SHOT_HP
	if health <= 0.0 and Game.staff != null:
		Game.staff.lost(self)
