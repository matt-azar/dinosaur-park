class_name StaffWalker
extends Node3D
## A member of staff on foot who walks the guest paths (guest services, the
## advisers) or, with `off_path`, straight over open ground as well
## (landscapers). Subclasses decide where to go and what to do there.

const SPEED := 1.6

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"
var health := 1.0            # only the helicopter's gun takes it
## Walks over any open ground of the region he is in (fences, water and
## buildings stop him, as they stop a dinosaur), not only along the paths.
var off_path := false

var _route: Array[Vector3] = []
var _goal := ParkMap.NO_CELL
var _version := -1
var _body: MultiMeshInstance3D
var _phase := 0.0
var _gait := Gait.new()


func _make_body(person: NpcProfile) -> void:
	profile = person
	_body = Person.single(profile.variant, profile.look)
	add_child(_body)


func _start_at_home() -> void:
	var start := home_cell()
	position = Game.map.cell_center(start if start != ParkMap.NO_CELL else home.origin)


## The cell at the building's door: on a path where it touches one, else (for
## staff who leave the paths) any open ground beside it.
func home_cell() -> Vector2i:
	var cells := Game.map.access_cells(home, "staff")
	if cells.is_empty() and off_path:
		cells = Game.map.access_cells(home, "walk")
	return cells[0] if not cells.is_empty() else ParkMap.NO_CELL


## Walks along the route. Returns true once there is nowhere left to go.
func _walk(dt: float, speed := SPEED) -> bool:
	var map := Game.map
	if _route.is_empty():
		return true
	if _version != map.graph_version and not route_to(_goal):
		_route.clear()
		return true
	var tgt := _route[0]
	var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
	var dist := to.length()
	var step := speed * dt
	if dist <= step:
		position.x = tgt.x
		position.z = tgt.z
		_route.pop_front()
	else:
		position += to / dist * step
		rotation.y = atan2(to.x, to.z)
	position.y = map.ground_y(position.x, position.z)
	_stride(dt)
	return _route.is_empty()


## Standing: the legs come to rest (a step or two, not a snap).
func _stand() -> void:
	_stride(Game.sim_dt(get_process_delta_time()))


## Walks the legs by the ground covered since the last frame and turns the
## body round to the way it is going (see Gait).
func _stride(dt: float) -> void:
	_gait.step(dt, position, rotation.y)
	_phase = _gait.phase
	_body.rotation.y = _gait.yaw - rotation.y
	Person.set_pose(_body, _gait.phase, _gait.stride)


## Plans a walk to cell `c`: along the paths (bollards too), or for `off_path` staff
## the shortest way over open ground when both ends are in one region (so
## never through a fence), and the paths (footbridges too) otherwise.
func route_to(c: Vector2i) -> bool:
	var map := Game.map
	var g := map.staff_graph   # staff pass "employees only" bollards
	var my := map.world_to_cell(position)
	if not map.in_bounds(my) or not map.in_bounds(c):
		return false
	var from_id := map.idx_v(my)
	if off_path:
		var r := map.region_of(my)
		if r >= 0 and r == map.region_of(c):
			var open := map.dino_graph.get_id_path(from_id, map.idx_v(c))
			if not open.is_empty():
				_take_route(open, c)
				return true
		if not g.has_point(from_id):
			return false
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
	_take_route(ids, c)
	return true


func _take_route(ids: PackedInt64Array, c: Vector2i) -> void:
	var map := Game.map
	_route.clear()
	for id in ids:
		_route.append(map.cell_center(map.cell_of(int(id))))
	_goal = c
	_version = map.graph_version


## Heads back to the building's door (if not there already).
func go_home() -> void:
	if not is_instance_valid(home):
		return
	var c := home_cell()
	if c != ParkMap.NO_CELL and Game.map.world_to_cell(position) != c:
		route_to(c)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


## The helicopter's gun on him (Matt, 2026-12-09): see `Staff.lost`.
func shot(amount: float) -> void:
	health -= amount / Game.SHOT_HP
	if health <= 0.0 and Game.staff != null:
		Game.staff.lost(self)
