class_name StaffWalker
extends Node3D
## A member of staff on foot who walks the paths (guest services, the
## advisers, staff on their way to and from a shift) or, with `off_path`,
## over open ground as well (landscapers): see `route_to`. Subclasses decide
## where to go and what to do there.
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
## A landscaper keeps to the paths when the way along them is at most this
## many times the way over the grass, and this many cells more.
const PATH_DETOUR := 1.5
const PATH_DETOUR_CELLS := 8
## How far round a cell to look for a path on the same side of the fences
## when the nearest path is behind one (cells).
const PATH_NEAR := 16

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"
var health := 1.0            # only the helicopter's gun takes it
## Walks over any open ground of the region he is in (fences, water and
## buildings stop him, as they stop a dinosaur), not only along the paths.
var off_path := false
## His last route went over open ground all the way: no path joins its ends.
var crossed := false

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
	var busy := _busy_in_place()
	if (_resting and not moved and not busy) or step <= 0.0:
		return
	_far = Eased.far(position, FAR)
	_gait.step(step, position, rotation.y)
	_phase = _gait.phase
	_body.rotation.y = _body_yaw(step)
	Person.set_pose(_body, _gait.phase, _gait.stride)
	_resting = not moved and not busy and _gait.stride <= 0.0 and absf(angle_difference(_gait.yaw, rotation.y)) < 0.01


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
## `step`: game-seconds since he was last drawn.
func _body_yaw(_step: float) -> float:
	return _gait.yaw - rotation.y


## Working on the spot (a cleaner sweeping): drawn every frame though he
## does not move, so the body can turn (`_body_yaw`).
func _busy_in_place() -> bool:
	return false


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


## Stepping out of a vehicle's way (`make_way`): where to, and for how much
## longer he stands aside. Not saved: a vehicle that still waits asks again.
var _aside_to := Vector3.INF
var _aside_t := 0.0
## How far a person steps clear of a vehicle's flank (`Drive.aside`), meters.
const ASIDE_ROOM := 0.6
const ASIDE_EXTRA := 0.3
## Seconds he stands aside at most.
const ASIDE_FOR := 5.0


## Out of doors on his own feet, where a vehicle must not drive through him
## (`Drive.people_on_foot`). A commuter on a bus, or getting on or off one, is
## the bus's.
func on_foot() -> bool:
	return visible


## A vehicle held up by him (`Drive._wait_person`) asks him to step out of its
## way (Matt, 2026-12-15: vehicles drove through people). He steps to the
## side he is on, just clear of its width (`Drive.aside`, as goats, pigs and
## dinosaurs do), or to the other side if he cannot stand there or a fence or
## building is between, and stays until it is by or ASIDE_FOR seconds pass.
## Then he goes on with what he was doing (`stepping_aside` holds the rest of
## his tick).
func make_way(d: Drive) -> void:
	if _aside_t > 0.0 or not is_instance_valid(d.owner):
		return
	var map := Game.map
	var c0 := cell()
	for far: bool in [false, true]:
		var to := Drive.aside(d.owner, position, 0.0, ASIDE_ROOM, ASIDE_EXTRA, far)
		if to == Vector3.INF:
			return
		var c1 := map.world_to_cell(to)
		var mid := c0 + (c1 - c0).sign()
		# Onto a path (bollards too) or the road it crosses, never the grass,
		# including when he is already off the path (Matt, 2026-12-13: staff
		# keep to the paths). Stepping further onto the grass used to count
		# as fine once he had left them.
		var keeps := map.is_staff_cell(c1) or map.is_road(c1)
		if c1 == c0 or (keeps and absi(c1.x - c0.x) <= 2 and absi(c1.y - c0.y) <= 2 and map.is_walkable(c1) and map.can_step(c0, mid) and (mid == c1 or map.can_step(mid, c1))):
			_aside_to = to
			_aside_t = ASIDE_FOR
			return


## Called first in his tick: true while he is stepping or standing aside for
## a vehicle (the rest of the tick waits).
func stepping_aside(dt: float) -> bool:
	if _aside_t <= 0.0:
		return false
	_aside_t -= dt
	var to := Vector3(_aside_to.x - position.x, 0.0, _aside_to.z - position.z)
	var dist := to.length()
	if dist > 0.02:
		var step := minf(dist, SPEED * 1.3 * dt)
		position += to / dist * step
		position.y = Game.map.ground_y(position.x, position.z)
		rotation.y = atan2(to.x, to.z)
	return _aside_t > 0.0


## Walks along the route. Returns true once there is nowhere left to go.
func _walk(dt: float, speed := SPEED) -> bool:
	var map := Game.map
	if _route.is_empty():
		return true
	if _version != map.graph_version and not route_to(_goal):
		_route.clear()
		_lost_way()
		return true
	var tgt := _route[0]
	var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
	var dist := to.length()
	var step := speed * dt
	# A moving vehicle there: he waits for it to pass, as anyone at a curb
	# does (`Drive.in_the_way`), unless it is on him already.
	var next := tgt if dist <= step else position + to / maxf(dist, 0.001) * step
	if Drive.in_the_way(next) and not Drive.in_the_way(position):
		return false
	if dist <= step:
		position.x = tgt.x
		position.z = tgt.z
		_route.pop_front()
	else:
		position += to / dist * step
		rotation.y = atan2(to.x, to.z)
	position.y = map.ground_y(position.x, position.z)
	return _route.is_empty()


## The paths changed and the goal can no longer be reached (the route is
## dropped). A subclass forgets what it was going there for.
func _lost_way() -> void:
	pass


## Standing: nothing to simulate. The legs come to rest when he is drawn (a
## step or two, not a snap: `draw_frame`).
func _stand() -> void:
	pass


## Plans a walk to cell `c`. Staff keep to the paths (bollards too) and
## cross a road only where a path does (Matt, 2026-12-13: "Employees should
## stay on paths ... instead of walking on roads and grass"). Off them they
## walk only to reach them where they stand away from any (a door with no
## path, a handover on the grass) and from them to a goal away from any, the
## shortest way that crosses no fence (`_path_way`). Landscapers
## (`off_path`) work on the grass, so they take the paths only when that is
## not much further (`PATH_DETOUR`) and otherwise go straight over open
## ground in their region; those who may (`_may_cross`, the commuters) do so
## too when no path joins the two ends at all (`crossed`).
func route_to(c: Vector2i) -> bool:
	var map := Game.map
	var my := map.world_to_cell(position)
	crossed = false
	if not map.in_bounds(my) or not map.in_bounds(c):
		return false
	var along := _path_way(my, c)
	if off_path or (along.is_empty() and _may_cross()):
		var r := map.region_of(my)
		if r >= 0 and r == map.region_of(c):
			var open := map.dino_path(map.idx_v(my), map.idx_v(c))
			if not open.is_empty() and (along.is_empty() or along.size() > open.size() * PATH_DETOUR + PATH_DETOUR_CELLS):
				crossed = along.is_empty()
				_take_route(open, c)
				return true
	if along.is_empty():
		return false
	_take_route(along, c)
	return true


## Whether he may cross open ground all the way when no path joins the two
## ends of a walk (the commuters: they must get to work and home).
func _may_cross() -> bool:
	return false


## The cells of a walk from `my` to `c` along the staff's paths, with the
## steps onto them from where he stands and off them to `c` when either is
## away from the paths (over open ground, never through a fence; straight to
## the path where he stands where no dinosaur could, as staff always did).
## Empty when no path joins them.
func _path_way(my: Vector2i, c: Vector2i) -> PackedInt64Array:
	var map := Game.map
	var g := map.staff_graph
	var none := PackedInt64Array()
	if g.get_point_count() == 0:
		return none
	var a := my if g.has_point(map.idx_v(my)) else path_near(my)
	var b := c if g.has_point(map.idx_v(c)) else path_near(c)
	if a == ParkMap.NO_CELL or b == ParkMap.NO_CELL:
		return none
	var way := g.get_id_path(map.idx_v(a), map.idx_v(b))
	if way.is_empty():
		return none
	if a != my:
		var lead := map.dino_path(map.idx_v(my), map.idx_v(a))
		if lead.size() > 1:
			lead.resize(lead.size() - 1)
			lead.append_array(way)
			way = lead
	if b != c:
		var tail := map.dino_path(map.idx_v(b), map.idx_v(c))
		if tail.size() > 1:
			way.append_array(tail.slice(1))
		elif maxi(absi(b.x - c.x), absi(b.y - c.y)) <= 2:
			way.append(map.idx_v(c))
		else:
			return none
	return way


## The path cell (staff may use) nearest `c` on the same side of the fences:
## the nearest of all when `c` is in no region, NO_CELL when there is none
## within `PATH_NEAR` cells behind a fence from the nearest.
static func path_near(c: Vector2i) -> Vector2i:
	var map := Game.map
	var g := map.staff_graph
	if g.get_point_count() == 0:
		return ParkMap.NO_CELL
	var near := map.cell_of(g.get_closest_point(Vector2(c)))
	var r := map.region_of(c)
	if r < 0 or map.region_of(near) == r:
		return near
	for k in range(1, PATH_NEAR + 1):
		for d in range(-k, k + 1):
			for o: Vector2i in [Vector2i(d, -k), Vector2i(d, k), Vector2i(-k, d), Vector2i(k, d)]:
				var x := c + o
				if map.in_bounds(x) and g.has_point(map.idx_v(x)) and map.region_of(x) == r:
					return x
	return ParkMap.NO_CELL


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
