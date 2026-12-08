class_name Cleaner
extends Node3D
## A cleaner from a Cleaning Hut. Walks the paths to the worst litter nearby,
## sweeps it up, and moves on; goes back to the hut when the paths are clean.

const SPEED := 1.7
const SWEEP_RATE := 0.6   # litter removed per second at the swept tile

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"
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


func setup(hut: Building) -> void:
	home = hut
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
	var best_score := 0.0
	var taken: Dictionary = Game.staff.cleaner_targets(self) if Game.staff != null else {}
	for id in map.visitor_graph.get_point_ids():
		var amount := map.litter[id]
		if amount < 0.25:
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
