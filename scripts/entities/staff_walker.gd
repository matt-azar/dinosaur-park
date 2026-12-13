class_name StaffWalker
extends Node3D
## A member of staff on foot who walks the guest paths (guest services, the
## advisers) or, with `off_path`, straight over open ground as well
## (landscapers). Subclasses decide where to go and what to do there.
##
## On the tick (docs/perf/tick-rest.md): a subclass's `sim_tick(dt)` walks the
## route and decides. The Staff system calls it once a tick for everyone on
## foot, then `ticked`. `draw_frame` puts the node between its last two places
## and walks the legs by the ground covered: every frame near the camera,
## every fourth further off than `FAR`, and not at all while he stands still.
## The node's own `rotation.y` is the way he faces as simulated (it turns at
## once, as it always did): the body under it turns round smoothly (`Gait`).

const SPEED := 1.6
## Further than this from the camera he is drawn afresh every fourth frame (meters).
const FAR := 130.0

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
## Drawn between ticks (see `draw_frame`).
var _ease := Eased.new(self)
var _resting := false    # drawn standing still: nothing more to draw until he moves or turns
var _far := false        # far from the camera when last drawn
var _draw_dt := 0.0      # game time since he was last drawn
var _unseen := false   # not drawn last frame (see `unseen`)
var _slot := 0           # which of four frames he is drawn in when far off

static var _made := 0


func _make_body(person: NpcProfile) -> void:
	profile = person
	_body = Person.single(profile.variant, profile.look)
	add_child(_body)
	_slot = _made
	_made += 1


## After his tick (the Staff system): where he stands now and the way he faces
## are his simulated place.
func ticked() -> void:
	_ease.ticked(rotation.y)


## Drawn `alpha` of the way from the tick before to this one, the legs walked
## by the ground covered in the `dt` game-seconds since the last frame.
func draw_frame(dt: float, alpha: float) -> void:
	if unseen(_body):
		# Out of the camera's view: nothing of him is drawn, so nothing is posed.
		_unseen = true
		return
	_draw_dt += dt
	if _far and (Eased.frame + _slot) & 3 != 0:
		return
	var moved := _ease.draw(alpha)
	var step := _draw_dt
	_draw_dt = 0.0
	if _unseen:
		_unseen = false
		_resting = false
		_gait.forget()
	if (_resting and not moved) or step <= 0.0:
		return
	_far = Eased.far(position, FAR)
	_gait.step(step, position, rotation.y)
	_phase = _gait.phase
	_body.rotation.y = _body_yaw()
	Person.set_pose(_body, _gait.phase, _gait.stride)
	_resting = not moved and _gait.stride <= 0.0 and absf(angle_difference(_gait.yaw, rotation.y)) < 0.01


## True when nothing of a walker's body is drawn this frame: hidden, or one of
## the bodies PersonBatch draws together (workstream E) that it has found to
## be out of the camera's view. A body it has not taken on (the title, a
## lineup) always counts as seen.
static func unseen(body: Node3D) -> bool:
	var b := body as PersonBody
	if b == null:
		return false
	return b.slot < 0 and (b.roll >= 0 or not b.is_visible_in_tree())


## The body's turn under the node: round to the way the legs are going.
func _body_yaw() -> float:
	return _gait.yaw - rotation.y


func _start_at_home() -> void:
	var start := home_cell()
	position = Game.map.cell_center(start if start != ParkMap.NO_CELL else home.origin)


## The cell at the building's door: on a path where it touches one, else (for
## staff who leave the paths) any open ground beside it.
func home_cell() -> Vector2i:
	var c := Shifts.access(home, "staff")
	if c == ParkMap.NO_CELL and off_path:
		c = Shifts.access(home, "walk")
	return c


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
	return _route.is_empty()


## Standing: nothing to simulate. The legs come to rest when he is drawn (a
## step or two, not a snap: `draw_frame`).
func _stand() -> void:
	pass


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
