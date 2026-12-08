class_name StaffWalker
extends Node3D
## A member of staff on foot who walks the guest paths (gardeners, guest
## services). Subclasses decide where to go and what to do there.

const SPEED := 1.6

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"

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
	var cells := Game.map.access_cells(home, "visitor")
	var start := cells[0] if not cells.is_empty() else home.origin
	position = Game.map.cell_center(start)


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


## Plans a walk along the guest paths to cell `c`.
func route_to(c: Vector2i) -> bool:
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
	_goal = c
	_version = map.graph_version
	return true


## Heads back to the building's door (if not there already).
func go_home() -> void:
	if not is_instance_valid(home):
		return
	var cells := Game.map.access_cells(home, "visitor")
	if not cells.is_empty() and Game.map.world_to_cell(position) != cells[0]:
		route_to(cells[0])


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)
