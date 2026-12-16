class_name Drive
extends RefCounted
## How a wheeled vehicle gets along its route (jeeps, trucks, buses, tour
## jeeps, the paramedic buggy).
##
## The route is still the pathfinder's line of cell centers, but the vehicle
## is not on rails: it has a heading, a speed and front wheels that turn, and
## it only ever rolls the way it points (a bicycle model). It steers at a
## point some way ahead on the route (pure pursuit), so corners become arcs;
## it slows for bends, for the end of the route and for whatever is in the
## way; it backs up to turn round when its goal is behind it.
##
## Lanes: on a road two or more cells wide (the Road tool lays four, two
## cells a lane) it keeps to the right half (`_lane_for`); on a single-width
## road it stays in the middle and pulls onto the verge when something comes
## the other way.
##
## What is in the way (`_scan`, a few times a second): other vehicles ahead
## in its corridor (it follows at their speed, or waits and then goes round a
## parked one), people on foot and dinosaurs (it stops, then edges past if
## they do not move). People (Matt, 2026-12-15: "Vehicles are still able to
## drive through people and buildings") are guests, staff on foot and the
## owner, anywhere across its width and `PERSON_SIDE` more (`_people_ahead`),
## behind it too while it backs up. After 4 s it edges past whoever is still
## there, at 1.2 m/s (`_creep`), and keeps doing so while people are the thing
## in front: a crowd replaces the person before a fresh wait can finish.
## Guests are drawn stepping out (`part_guests`). Staff are asked to step
## aside after 1 s (`StaffWalker.make_way`). A bus treats someone waiting to
## board it, already at that stop, as the stop (`_pulled_up`).
##
## A bus pulls away and approaches a stop on a short swept way
## (`_plan_turn`), with space for its tail before it starts the turn. Other
## vehicles can return to the line (`_rail`) or plan a turn if held up.
##
## Fences (Matt, 2026-12-13: "Bus can drive through fences", then "No
## vehicles driving through fences anymore"): no vehicle crosses a fence but
## through a gate, and a bus not even there (`gates` false). Routes keep to
## that (`ParkMap.vehicle_route`). A route that runs into a fence put up
## since is planned again or, with no way round, ends
## there. A gate is called open as the route comes within `Gates.CALL_AHEAD`
## of it and kept open while the body is in it (`_call_gates`); a vehicle
## stops short of one that is not open yet and waits (`_gate_cap`). With the
## owner at the wheel it stops at a fence or a gate still shut, and the gates
## ahead of him open as he comes.
##
## Its body (Matt, 2026-12-14, the collision pass: "oriented rectangles"
## for vehicles, "swept movement checks", "vehicle and building: brake
## before contact"): a rectangle from bumper to bumper (`body_shape`, the
## library's `Shape` as for a dinosaur, its flanks counted up to `Dinosaur.SIDE_MOST`
## so it still fits a lane of single cells). Every move, driven, along the
## route line or at the owner's hands, is swept against fences and buildings
## (`ParkMap.body_sweep`, no point of the body moving 0.4 m between two poses
## weighed), so neither its nose, its tail nor a corner swinging round a bend
## goes over one. Driving, it
##   - keeps its whole width off a fence beside its lane where there is room
##     (`_clearance`, a few times a second),
##   - goes through a gate of one or two sections square on, along the line
##     through its middle (`_gate_line`),
##   - brakes to stop short of a fence its arc runs into (`_fence_cap`),
##   - and on a move that would still put its body over one takes the wheels
##     at the nearest angle that keeps it clear (`_steer_clear`), or stops
##     there; held up a while, it backs up, its nose swinging toward the side
##     with room, and comes at it again (`_fenced`).
## Only after `GIVE_AFTER` seconds held up by fences without getting any
## nearer (a way too tight for it, as some park layouts are) does it squeeze
## past: its body counts smaller and smaller against the fences (`_give`,
## `GIVE_RATE` meters a second off each side, its middle still never over a
## fence) until it fits, and grows back once it is on its way. This allowance
## never applies to a bus or to any vehicle at a wall. `squeezed` counts it.

## Every vehicle on the ground, to look out for each other.
static var all: Array[Drive] = []

const NONE := 0
const VEHICLE := 1
const PERSON := 2
const ANIMAL := 3
const GATE := 4
const NO_EDGE := Vector3i(-1, -1, -1)

var owner: Node3D
var wheelbase := 2.55
var track := 1.6
var length := 4.2
## Across the body (the jeep's model is 2.1 m, the bus 2.8 m).
var width := 2.1
var accel := 8.0
var brake := 14.0
## The most the front wheels turn (radians). More than a real jeep's: the
## park's corners are one 2 m cell across.
var lock := 0.8
## Keeps to its side of the road. Off for tour jeeps (the track is one way).
var lanes := true
var offroad_factor := 0.6
## A dinosaur it is driving up to on purpose.
var ignore: Node3D = null
## Trees and rocks stop it as walls do (the old truck in a reserve, which has no roads).
var solid_trees := false
## Stops for dinosaurs in its way (off only for the test cars of --movetest).
var heeds_animals := true
## Never crosses a fence (every vehicle since 2026-12-13; see the head of
## the file) but through a gate (`gates`: all but the bus).
var fences := true
var gates := true
## The building whose garage it is driving into, standing in or backing out
## of (`Garage`): the cells under the bays are not walls to it, and the other
## vehicles of that garage are not in its way (they stand in their own bays).
var berth: Building = null
## Seconds its body has been stopped by a fence on its way (`_fenced`), and
## whether it is backing off one (then it backs up for all of `_reverse`,
## its wheels at `_back_steer`).
var _fenced_t := 0.0
var _backing := false
var _back_steer := 0.0
## Seconds before it may back up to turn round again: backing up just put a
## fence in its body's way.
var _back_wait := 0.0
## The route line was stopped by a fence on its last step (`_on_rails`).
var _rail_blocked := false
## Seconds blocked by fences (or backing off them) since it last got a meter
## nearer its goal (`_lost_best`), and seconds left squeezing past.
var _lost := 0.0
var _lost_best := INF
var _give := 0.0
var _free_t := 0.0   # game-seconds since a fence last held it up
## How fast it may go to stop short of a fence its arc runs into, and how far
## to the side of its line it keeps to hold its whole width off a fence
## (wanted, and eased toward), both found a few times a second (`_probe`).
var _fence_cap := INF
var _shift_want := 0.0
var _fence_shift := 0.0
var _probe := false
## The gate it is going through square on: the middle of its opening and
## the way through (`_gate_line`); INF when none.
var _gate_mid := Vector2.INF
var _gate_n := Vector2.ZERO
## Which way its target lay, radians off its heading, at its last step.
var _err := 0.0
var _shape := PackedFloat64Array()
var _walls_shape := PackedFloat64Array()
var _bus := false
var _repair := false
var _full := PackedFloat64Array()
## Times any vehicle squeezed past a fence it could not get round (tests).
static var squeezed := 0

var heading := 0.0
var speed := 0.0      # meters a second along the heading; negative backing up
var steer := 0.0      # front wheel angle
var yaw_rate := 0.0
var lane := 0.0       # meters right of the route line it is aiming for
var held := 0.0       # seconds it has stood waiting for something in the way
var traveled := 0.0  # meters rolled (wheels, bumps)
var reversing := false
var waiting_for := NONE

var _from := Vector3.ZERO
var _known := 0
var _last := Vector3.INF
var _gap := INF
var _gap_speed := 0.0
# The vehicle ahead, held weakly: two parked side by side can each have the
# other as the last one seen, and a strong pair outlives the game when it
# quits without retire() (Godot then reports leaked RefCounteds at exit).
var _gap_ref: WeakRef = null
var _gap_drive: Drive:
	get:
		return _gap_ref.get_ref() as Drive if _gap_ref != null else null
	set(v):
		_gap_ref = weakref(v) if v != null else null
var _oncoming := false
## The person `_gap` is to (a Visitor, StaffWalker or the Player), held
## weakly, and whether it is a guest (whom it may edge past).
var _gap_person: WeakRef = null
var _gap_guest := false
var _pass := 0.0
var _creep := 0.0
var _rail := 0.0
var _replan_t := 0.0
var _reverse := 0.0
var _best := INF
var _stall := 0.0
var _slot := 0
var _scan_in := 0.0
var _curving := false
## The next gate on the route and where the route crosses it; the last one
## crossed, while the body may still be in it.
var _gate_ahead := NO_EDGE
var _gate_at := Vector3.INF
var _gate_behind := NO_EDGE
var _gate_was := Vector3.INF


func _init(node: Node3D) -> void:
	owner = node
	_bus = node is Vehicle and (node as Vehicle).kind == "bus"
	_repair = node is Vehicle and (node as Vehicle).kind == "maintenance"
	_slot = all.size() % 6
	_scan_in = _slot / 60.0
	all.append(self)


## The owner may step out (or a crew's job be done from the seat) once it
## has all but stopped: every wheeled vehicle he takes over (Vehicle, Medic).
const GET_OUT := 0.6

func can_get_out() -> bool:
	return absf(speed) < GET_OUT


## Call when the vehicle is removed.
func retire() -> void:
	all.erase(self)
	# Two cars waiting on each other hold each other (RefCounted): break it.
	_gap_drive = null
	for d in all:
		if d._gap_drive == self:
			d._gap_drive = null


## After a teleport: stands still, and the next route starts from here. Put
## down with any of its body over a fence (a stop or a station whose spot is
## by one, a fence put up across it), it is set down clear of it (`settle`).
## A detour planned for the old place is dropped (`_clear_way`): finishing it
## from here would back up through whatever now stands there.
func halt() -> void:
	_clear_way()
	_give = 0.0
	settle()
	speed = 0.0
	steer = 0.0
	yaw_rate = 0.0
	lane = 0.0
	held = 0.0
	reversing = false
	_reverse = 0.0
	_rail = 0.0
	_known = 0
	_gate_ahead = NO_EDGE
	_gate_behind = NO_EDGE
	_gate_mid = Vector2.INF
	_fenced_t = 0.0
	_backing = false
	_lost = 0.0
	_lost_best = INF
	_give = 0.0
	_fence_cap = INF
	_fence_shift = 0.0
	_shift_want = 0.0


## Where it stands, its body over a fence: it is set down at the nearest
## pose that is clear, turned as little as will do (at most `SETTLE_REACH`
## meters away, on the same side of every fence, on ground it can drive on).
## Left as it is if none is.
const SETTLE_REACH := 4.0

## With `face` (radians) it is turned toward that way rather than as little
## as will do: the way its route sets out.
func settle(face := NAN) -> void:
	# A parked outpost truck belongs in the bay, inside the footprint.
	_place(face, _body_mode() & ParkMap.BODY_FENCES)


## At a service building with no free garage, pick a clear pose before
## setting out. The road cell can fit a bus only lengthwise.
func park_clear() -> void:
	_place(NAN, _body_mode())


## A single-cell depot spur may fit a parked bus squeezed between
## buildings but leave no room to turn. If the full width does not fit,
## set a new bus down on the first straight road on its line near the
## depot where it can pull clear. Never move a bus already in service.
func park_on_line(depot: Vector2i, stop: Vector2i) -> void:
	var map := Game.map
	var pos := map.cell_center(depot)
	var shape := _full_shape()
	var mode := _body_mode()
	if map.body_fence(pos.x, pos.z, heading, shape, mode) <= 0.01:
		return
	var path := map.vehicle_route(depot, stop, true)
	for i in range(path.size() - 1):
		var cell := map.world_to_cell(path[i])
		if pos.distance_to(path[i]) > 2.5 * length:
			break
		if not map.is_road(cell):
			continue
		var dir := map.world_to_cell(path[i + 1]) - cell
		var h := atan2(dir.x, dir.y)
		for side: int in [0, 1, -1]:
			var c := cell + Vector2i(-dir.y, dir.x) * side
			if not map.in_bounds(c) or not map.in_bounds(c + dir) or not map.is_road(c) or not map.is_road(c + dir):
				continue
			var at := map.cell_center(c)
			if map.body_fence(at.x, at.z, h, shape, mode) > 0.0:
				continue
			if _line_fenced(Vector2(pos.x, pos.z), Vector2(at.x, at.z), true):
				continue
			var end := at + Vector3(sin(h), 0.0, cos(h)) * length
			if map.body_sweep(at.x, at.z, h, end.x, end.z, h, shape, mode) < 1.0:
				continue
			owner.position = at
			heading = h
			return


func _place(face: float, mode: int) -> void:
	if not fences or not is_instance_valid(owner):
		return
	var map := Game.map
	var p := owner.position
	var shape := body_shape()
	if map.body_fence(p.x, p.z, heading, shape, mode) <= 0.01:
		return
	var aim := heading if is_nan(face) else face
	var hs := PackedFloat64Array([heading])
	for k in 9:
		for sgn: float in ([1.0] if k == 0 or k == 8 else [1.0, -1.0]):
			hs.append(wrapf(aim + sgn * k * PI / 8.0, -PI, PI))
	# A turn in place is always allowed on this ground. Check each other
	# point once, including the gates on the way to it, even for a crew.
	var origin := Vector2(p.x, p.z)
	var points := PackedVector2Array([origin])
	var r := 0.5
	while r <= SETTLE_REACH:
		for k in 12:
			var a := TAU * k / 12
			var q := Vector3(p.x + sin(a) * r, p.y, p.z + cos(a) * r)
			var point := Vector2(q.x, q.z)
			var blocked := _solid(map.world_to_cell(q)) or _line_fenced(origin, point, true)
			points.append(Vector2.INF if blocked else point)
		r += 0.5
	var pose := map.nearest_pose(points, hs, shape, mode)
	if not pose.is_empty():
		owner.position = Vector3(pose[0], p.y, pose[1])
		heading = pose[2]


## Rolls to a stop with no route to follow.
func idle(dt: float) -> void:
	speed = move_toward(speed, 0.0, brake * dt)
	steer = move_toward(steer, 0.0, 1.5 * dt)
	yaw_rate = speed * tan(steer) / wheelbase
	held = 0.0
	waiting_for = NONE
	reversing = false
	if absf(speed) > 0.01:
		heading = wrapf(heading + yaw_rate * dt, -PI, PI)
		_roll(dt)


## The owner at the wheel (Player.busy "drive"): `throttle` 1 forward, -1 brake
## and then reverse; `turn` 1 left, -1 right. Same car as `drive` (it rolls only
## where it points and stops at water and buildings), but no
## lanes and no looking out, except that it will not run anyone down: a guest,
## staff or anyone else on foot ahead, or behind as it backs up.
func manual(throttle: float, turn: float, dt: float, top: float) -> void:
	var map := Game.map
	held = 0.0
	waiting_for = NONE
	_known = 0
	var here := map.world_to_cell(owner.position)
	var fast := top * (1.0 if map.is_road(here) else offroad_factor)
	if throttle > 0.0:
		speed = move_toward(speed, fast, (accel if speed >= 0.0 else brake) * dt)
	elif throttle < 0.0:
		speed = move_toward(speed, -fast * 0.4, (brake if speed > 0.0 else accel * 0.6) * dt)
	else:
		speed = move_toward(speed, 0.0, 2.5 * dt)
	if speed > 0.0:
		speed = minf(speed, maxf(fast, speed - brake * dt))
	if absf(speed) > 0.01:
		# Somebody on foot in its way, ahead or (backing) behind, anywhere
		# across its width: it stops short of him (back up or go round). A
		# guest, a member of staff or anyone else on foot.
		_gap = INF
		_gap_person = null
		_gap_guest = false
		var way := signf(speed)
		_people_ahead(owner.position, Vector2(sin(heading), cos(heading)) * way, length * 0.5 + 1.2 + absf(speed) * 0.6)
		if _gap < INF:
			var safe := sqrt(2.0 * brake * 2.5 * maxf(0.0, _gap - 0.4))
			if absf(speed) > safe:
				speed = way * safe
				waiting_for = PERSON
	reversing = speed < -0.1
	if fences and gates:
		_owner_gates()
	# Less lock the faster it goes, so it does not spin on the spot at speed.
	var most := lock / (1.0 + absf(speed) * 0.10)
	steer = move_toward(steer, clampf(turn, -1.0, 1.0) * most, 2.2 * dt)
	yaw_rate = speed * tan(steer) / wheelbase
	if absf(speed) > 0.01:
		heading = wrapf(heading + yaw_rate * dt, -PI, PI)
		_roll(dt)


## Rolls straight along the way it points, forward or back as `to` lies, its
## wheels straight, until it is level with `to`: out of a garage bay (Garage).
## True once there. Nothing is looked out for: the bay is its own.
func straight(to: Vector3, dt: float, top: float) -> bool:
	_known = 0   # the next route starts from wherever this leaves it
	held = 0.0
	waiting_for = NONE
	var fwd := Vector2(sin(heading), cos(heading))
	var along := Vector2(to.x - owner.position.x, to.z - owner.position.z).dot(fwd)
	if absf(along) < 0.05:
		speed = 0.0
		reversing = false
		return true
	var dir := signf(along)
	var want := dir * minf(top, sqrt(2.0 * brake * 0.55 * absf(along)) + 0.4)
	speed = move_toward(speed, want, (accel if absf(want) > absf(speed) else brake) * dt)
	steer = move_toward(steer, 0.0, 2.6 * dt)
	yaw_rate = 0.0
	reversing = speed < -0.1
	var step := speed * dt
	var done := step * dir >= absf(along)
	if done:
		step = along
		speed = 0.0
		reversing = false
	var dest_x := owner.position.x + fwd.x * step
	var dest_z := owner.position.z + fwd.y * step
	# Swept, as every other move is: backing out of a bay used to slide the
	# body through a fence that had gone up across the apron.
	var f := _sweep(owner.position.x, owner.position.z, heading, dest_x, dest_z, heading)
	if f < 1.0:
		owner.position.x += fwd.x * step * f
		owner.position.z += fwd.y * step * f
		traveled += step * f
		speed = 0.0
		reversing = false
		return false
	owner.position.x = dest_x
	owner.position.z = dest_z
	traveled += step
	return done


## Parking nose first in a garage bay (Garage): drives in and stops with its
## middle on `at`, pointing `face`, the doors `door` meters before `at`. It
## plans the way onto the bay's line, its nose just out of the doors and
## pointing in (`_plan_way`: the shortest of the turn-straight-turn ways a car
## can go, on the widest turn that fits, first straight from where it stands,
## else after backing up along an arc, as a driver turns in two or three goes,
## kept off buildings and water and its body off the fences), then follows it
## and drives straight in. With no way that fits from where it is, it backs up
## a little at a time and looks again. If that finds none either, it is eased
## in along the line from out in front (the old way, `_on_rails`), so it gets
## in unless a fence is across even that (`dock_stuck`: it parks where it
## is). True once in. Call `undock` before the next route.
## How much wider than its tightest turn it turns into a bay, widest first.
const DOCK_TURNS: Array[float] = [1.6, 1.3, 1.08]
## Its way in is no longer than this many times the straight line plus
## `DOCK_LOOP` meters (no circling round in front of the doors), or it backs up
## and looks again.
const DOCK_LONGEST := 1.5
const DOCK_LOOP := 6.0
## How far it backs up looking for a way in before it gives up (meters).
const DOCK_BACK := 6.0
var _dock_backed := 0.0   # meters backed up looking for a way in
var _dock_next := 0.0     # backs this much further before it looks again
var _dock_eased := false
## No way into the bay at all, not even along the line (a fence across it):
## it parks where it is instead (Vehicle._dock).
var dock_stuck := false


func dock(at: Vector3, face: float, door: float, dt: float, top: float) -> bool:
	var steps := maxi(1, ceili(dt / STEP - 0.01))
	for k in steps:
		if _dock_step(at, face, door, dt / steps, top):
			return true
	return false


func undock() -> void:
	_clear_way()
	_dock_backed = 0.0
	_dock_next = 0.0
	_dock_eased = false
	dock_stuck = false
	_known = 0


func _dock_step(at: Vector3, face: float, door: float, dt: float, top: float) -> bool:
	_known = 0
	waiting_for = NONE
	var line := Vector3(sin(face), 0.0, cos(face))
	if not _way_going():
		var pos := owner.position
		var s := -Vector2(pos.x - at.x, pos.z - at.z).dot(Vector2(line.x, line.z))
		if s <= 0.04:
			owner.position.x = at.x
			owner.position.z = at.z
			heading = face
			speed = 0.0
			steer = 0.0
			yaw_rate = 0.0
			reversing = false
			return true
		if _dock_next <= 0.0:
			var entry := at - line * (length * 0.5 + door + 0.3)
			if _plan_way(entry, face, [entry, at] as Array[Vector3]):
				pass
			elif _dock_backed >= DOCK_BACK:
				_dock_eased = true
				_way = [at - line * maxf(s, length * 0.5 + door + 0.5), at] as Array[Vector3]
				_from = owner.position
			else:
				_dock_next = 0.5
	if _way_going():
		# Others in the way (in its own garage none are looked for: Drive.berth).
		# Backing counts too: the gap check used to run only on the way in.
		_scan_in -= dt
		if _scan_in <= 0.0:
			_scan_in += 0.1
			_scan(_way)
		# Dock does not go through `_advance`, which is where these run down.
		_pass = maxf(0.0, _pass - dt)
		_creep = maxf(0.0, _creep - dt)
		var r := _way_step(dt, minf(top, 2.4))
		if r > 0:
			heading = face
			speed = 0.0
			return true
		if r < 0:
			# Its body would go over a fence on the way in after all: back up
			# and look again, or, on the last resort, it cannot get in.
			if _dock_eased:
				dock_stuck = true
			else:
				_dock_next = 0.5
		return false
	# Backing up a little to look again: wheels straight.
	reversing = true
	steer = move_toward(steer, 0.0, 2.6 * dt)
	speed = move_toward(speed, -1.4, (accel if speed <= 0.0 else brake) * dt)
	yaw_rate = speed * tan(steer) / wheelbase
	heading = wrapf(heading + yaw_rate * dt, -PI, PI)
	var was := owner.position
	var going := speed
	_roll(dt)
	var moved := owner.position.distance_to(was)
	_dock_backed += moved
	_dock_next -= moved
	if absf(going) > 0.05 and speed == 0.0:
		_dock_backed = DOCK_BACK   # up against something: no further back
		_dock_next = 0.0
	return false


# --- Ways round in tight spots ----------------------------------------------
#
# Into a garage bay, through a narrow gate it could not take in one go, round
# a corner too tight for its body: from where it stands, backing up along an
# arc first if need be (the wheels full over either way, or straight), then
# the shortest turn-straight-turn way (Dubins) to a pose `entry` facing `face`,
# then on along `tail`. Every candidate is weighed against the fences with its
# body all the way (`_way_clear`), shortest first. Followed by `_way_step`.

## How far it may back up first, meters (0: straight from where it stands).
const WAY_BACKS: Array[float] = [0.0, 1.5, 3.0, 4.5, 6.0]
## The most candidates weighed against the fences in one look.
const WAY_CHECKS := 24
## Its way: meters still to back up with the wheels at `_way_steer`, then the
## points to follow on along the line (`_on_rails`).
var _way_back := 0.0
var _way_steer := 0.0
var _way: Array[Vector3] = []
## Short way planned for a wheeled body. x and z are ground coordinates,
## y the heading on reaching them. Only drop the first `_turn_skip` cells
## after the last move succeeds. `_next_turn` is distance remaining before
## a new approach is worth trying, so a stationary bus does not replan.
var _turn := PackedVector3Array()
var _turn_next := 0
var _turn_skip := 0
var _next_turn := INF


func _way_going() -> bool:
	return _way_back > 0.0 or not _way.is_empty() or not _turn.is_empty()


## Drops a detour (`_plan_way`) and the "line was blocked" flag. A new route,
## a teleport or a placement starts from where the vehicle is now: the old
## way would be driven first, backing up with no check for walls or water.
func _clear_way() -> void:
	_turn.clear()
	_turn_skip = 0
	_turn_next = 0
	_way.clear()
	_way_back = 0.0
	_way_steer = 0.0
	_rail_blocked = false


## Plans a way (see above) and starts it: false if none fits.
func _plan_way(entry: Vector3, face: float, tail: Array[Vector3]) -> bool:
	var tight := wheelbase / tan(lock)
	var start := owner.position
	var cands: Array = []
	for bi in WAY_BACKS.size():
		var back := WAY_BACKS[bi]
		var wheels: Array[float] = [0.0]
		if back > 0.0:
			wheels = [lock, -lock, 0.0]
		for s in wheels:
			var e := _arc_end(start, heading, -back, s)
			var p0: Vector3 = e[0]
			var h0: float = e[1]
			var longest := p0.distance_to(entry) * DOCK_LONGEST + DOCK_LOOP
			for ki in DOCK_TURNS.size():
				var r := tight * DOCK_TURNS[ki]
				for word in ["LSL", "RSR", "LSR", "RSL"]:
					var segs := _dubins(word, p0, h0, entry, face, r)
					if segs.is_empty():
						continue
					var total := (segs[0] + segs[1] + segs[2]) * r
					if total >= longest:
						continue
					# Straight from where it stands first, the widest turn first,
					# then the least backing; the shortest of those.
					var cost := (bi * 3 + ki) * 1000.0 + total + back
					cands.append([cost, back, s, word, segs, r, p0, h0])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in mini(cands.size(), WAY_CHECKS):
		var c: Array = cands[i]
		if c[1] > 0.0 and not _arc_clear(start, heading, -c[1], c[2]):
			continue
		var pts := _dubins_points(c[3], c[4], c[6], c[7], c[5])
		if not _way_clear(c[6], c[7], pts) or not _way_clear(entry, face, tail, false):
			continue
		pts.append_array(tail)
		_way_back = c[1]
		_way_steer = c[2]
		_way = pts
		_from = owner.position
		return true
	return false


## The fastest it may go along a way and still stop short of what `_scan`
## found in the way (`top` when the way is clear). The same following gap as
## the ordinary drive.
func _way_speed(top: float) -> float:
	return minf(top, _gap_cap())


## How fast it may go and still stop short of what `_scan` found in the way
## (INF when nothing is, or it is going round a vehicle).
func _gap_cap() -> float:
	if _gap >= INF or (_gap_drive != null and _pass > 0.0):
		return INF
	var safe := _gap_speed + sqrt(2.0 * brake * 0.6 * maxf(0.0, _gap - 1.2))
	if _gap_drive == null and _creep > 0.0:
		safe = maxf(safe, 1.2)   # someone on foot it has waited for: edge past
	return maxf(0.0, safe)


## Stood `held` seconds for someone on foot in its way (`blocker`). After 4 s
## it edges past at 1.2 m/s (`_creep`), guest or staff: a crowd replaces the
## person before a fresh 4 s can finish, and shifting a lane (`_pass`) still
## left him inside the corridor, so the bus never moved. Staff are asked to
## step aside after a second (`StaffWalker.make_way`) and the creep keeps
## going while anyone on foot is still the thing in front. `_pass` is for a
## parked vehicle.
func _wait_person() -> void:
	var who := blocker()
	if _boarding(who):
		# He is waiting for this bus. Going round him (`_pass`) steers away
		# from the stop. The doors open once the bus is close (`_pulled_up`).
		_pass = 0.0
		return
	if who is StaffWalker and held > 1.0:
		(who as StaffWalker).make_way(self)
	if held > 4.0 or _creep > 0.0:
		_creep = maxf(_creep, 2.0)
		if held > 4.0:
			held = 0.0


## True when `who` is waiting to get on this bus at the stop it is driving to
## (a commuter, a guest or the owner). Anyone else in the way is not.
func _boarding(who: Object) -> bool:
	if who == null:
		return false
	var bus := owner as Vehicle
	if bus == null or bus.kind != "bus" or not is_instance_valid(bus._stop):
		return false
	var stop: Building = bus._stop
	var line := -1
	if Game.staff != null:
		var ln: BusLines.Line = Game.staff.bus.line_of(bus)
		if ln != null:
			line = ln.id
	if who is Commuter:
		return (who as Commuter).waiting_at(stop, line)
	if who is Visitor:
		return (who as Visitor).waiting_for_bus(stop, line)
	var pl := Game.player
	return pl != null and who == pl and pl.busy == "bus_wait" and pl.wait_stop == stop


## The bus has stopped short of a passenger who is already at the stop it is
## driving to, close enough that the doors can open (`Vehicle._call_at` still
## takes people on within 14 m of the road cell).
func _pulled_up(route: Array[Vector3], remain: float) -> bool:
	if remain > 14.0 or route.is_empty():
		return false
	var who := blocker()
	if not _boarding(who):
		return false
	var end := route[route.size() - 1]
	var at: Vector3 = who.position
	return Vector2(at.x - end.x, at.z - end.z).length() <= 6.0


## One step along the way: 1 once at its end, -1 if its body is stopped by a
## fence (the way is dropped), 0 on its way. Traffic `_scan` found in the way
## limits the speed, backing included (`_way_speed`).
func _way_step(dt: float, top: float) -> int:
	var cap := _way_speed(top)
	if _gap < INF and cap < 0.3 and not (_gap_drive != null and _pass > 0.0):
		# Close to something in the way: wait, then creep past a guest or go
		# by a vehicle, as the ordinary drive does, so a way cannot sit forever.
		waiting_for = VEHICLE if _gap_drive != null else PERSON
		held += dt
		if _gap_drive != null and held > 1.5:
			_pass = 5.0
			_scan_in = 0.0
			held = 0.0
			return 0   # look past the vehicle before starting to move
		else:
			if _gap_drive == null:
				_wait_person()
			cap = _way_speed(top)
			if cap < 0.3:
				speed = move_toward(speed, 0.0, brake * dt)
				return 0
	else:
		held = maxf(0.0, held - dt * 2.0)
	if not _turn.is_empty():
		return _turn_step(dt, cap)
	if _way_back > 0.0:
		reversing = true
		waiting_for = NONE
		if absf(steer - _way_steer) > 0.02:
			# The wheels go over before it moves, so it backs along the arc planned.
			speed = move_toward(speed, 0.0, brake * dt)
			steer = move_toward(steer, _way_steer, 2.6 * dt)
			yaw_rate = 0.0
			return 0
		speed = move_toward(speed, -minf(1.4, cap), (accel if speed <= 0.0 else brake) * dt)
		var go := minf(-speed * dt, _way_back)
		var pos := owner.position
		var h0 := heading
		var e := _arc_end(pos, h0, -go, steer)
		var to: Vector3 = e[0]
		if _sweep(pos.x, pos.z, h0, to.x, to.z, e[1]) < 1.0:
			_way.clear()
			_way_back = 0.0
			speed = 0.0
			return -1
		owner.position.x = to.x
		owner.position.z = to.z
		heading = e[1]
		yaw_rate = wrapf(e[1] - h0, -PI, PI) / maxf(dt, 0.001)
		traveled -= go
		_way_back -= go
		if _way_back <= 0.001:
			_way_back = 0.0
			speed = 0.0
			_from = owner.position
		return 0
	reversing = false
	if _on_rails(_way, dt, cap):
		return 1
	if _rail_blocked:
		_way.clear()
		return -1
	return 0


## Choose a drivable line before committing the nose to a narrow turn.
## Rejoin the route two lengths ahead. Close to the stop, make room for
## the last bend while there is still a choice of how to approach it.
## A half-meter of progress can make the difference in a single-cell lane.
const APPROACH_LENGTHS := 3.5


func _plan_turn(route: Array[Vector3]) -> bool:
	var pos := owner.position
	var remain := _remaining(route, pos)
	if remain < length * APPROACH_LENGTHS:
		if _repair and berth != null:
			return false
		_next_turn = remain - 0.5
		if remain < length * 0.5:
			return false
		if _turn_to(route, INF):
			return true
		if not _bus or remain < length * 1.5:
			return false
	elif _turn_to(route, length * 2.0):
		return true
	if not _bus:
		return false
	return _turn_to(route, length + 2.0) or _turn_to(route, length * 2.0, true)


func _turn_to(route: Array[Vector3], reach: float, backing := false) -> bool:
	var pos := owner.position
	var prev := pos
	for i in route.size():
		var target := route[i]
		var along := Vector2(target.x - prev.x, target.z - prev.z)
		reach -= along.length()
		prev = target
		var stop := i + 1 == route.size()
		if not stop and reach > 0.0:
			continue
		var face := atan2(along.x, along.y)
		if backing:
			if cos(heading - face) >= 0.0:
				return false
			face += PI
		var room := length + 2.0 * BUMPER if _bus else length * 0.5 + 2.0
		_turn = Game.map.drive_way(pos, heading, target, face, wall_shape(), _body_mode(), wheelbase / tan(lock), room if stop else 0.0)
		if _turn.is_empty():
			return false
		var end := _turn[-1]
		if _line_fenced(Vector2(end.x, end.z), Vector2(target.x, target.z)):
			_turn.clear()
			return false
		_turn_skip = i + 1
		_turn_next = 0
		_scan_in = 0.0
		_reverse = 0.0
		_backing = false
		_rail = 0.0
		return true
	return false


## Traffic must be checked in the direction of the next move, including
## while the driver is still braking for a change of gear.
func _turn_direction() -> float:
	var to := _turn[_turn_next]
	var delta := Vector2(to.x - owner.position.x, to.z - owner.position.z)
	return -1.0 if delta.dot(Vector2(sin(heading), cos(heading))) < 0.0 else 1.0


## The planned chords, one at a time. Moving obstacles or an edited map
## can still stop the vehicle. The actual move is swept again.
func _turn_step(dt: float, cap: float) -> int:
	var pos := owner.position
	var to := _turn[_turn_next]
	var delta := Vector2(to.x - pos.x, to.z - pos.z)
	var d := delta.length()
	var sign_dir := _turn_direction()
	var want := sign_dir * (minf(2.5, cap) if sign_dir < 0.0 else cap)
	if sign_dir * speed < 0.0:
		speed = move_toward(speed, 0.0, brake * dt)
		return 0
	reversing = sign_dir < 0.0
	speed = move_toward(speed, want, (accel if absf(want) > absf(speed) else brake) * dt)
	var go := minf(absf(speed) * dt, d)
	var part := go / d if d > 0.0001 else 1.0
	var turn := wrapf(to.y - heading, -PI, PI)
	var at := Vector3(lerpf(pos.x, to.x, part), pos.y, lerpf(pos.z, to.z, part))
	var h := wrapf(heading + part * turn, -PI, PI)
	if _sweep(pos.x, pos.z, heading, at.x, at.z, h) < 1.0 or _solid(Game.map.world_to_cell(at)):
		speed = 0.0
		return -1
	owner.position = at
	steer = clampf(atan2(turn * wheelbase * sign_dir, d), -lock, lock)
	yaw_rate = part * turn / maxf(0.001, dt)
	heading = h
	traveled += go * sign_dir
	if part == 1.0:
		_turn_next += 1
		_scan_in = 0.0
	return 1 if _turn_next == _turn.size() else 0


## Where it ends up rolling `d` meters (backward below 0) with the wheels at
## `s`: [position, heading].
func _arc_end(p: Vector3, h: float, d: float, s: float) -> Array:
	var k := tan(s) / wheelbase
	if absf(k) < 0.0001:
		return [p + Vector3(sin(h), 0.0, cos(h)) * d, h]
	var h1 := h + k * d
	return [Vector3(p.x + (cos(h) - cos(h1)) / k, p.y, p.z + (sin(h1) - sin(h)) / k), wrapf(h1, -PI, PI)]


## Whether rolling `d` meters with the wheels at `s` from `p` facing `h`
## keeps its middle off walls and water and its body off the fences.
func _arc_clear(p: Vector3, h: float, d: float, s: float) -> bool:
	var map := Game.map
	var n := maxi(1, ceili(absf(d) / 0.5))
	var at := p
	var ha := h
	var was := map.world_to_cell(p)
	for i in range(1, n + 1):
		var e := _arc_end(p, h, d * i / n, s)
		var q: Vector3 = e[0]
		var c := map.world_to_cell(q)
		if c != was:
			if not map.in_bounds(c) or _solid(c) or (fences and map.vehicle_fenced(was, c, gates)):
				return false
			was = c
		if _sweep(at.x, at.z, ha, q.x, q.z, e[1]) < 1.0:
			return false
		at = q
		ha = e[1]
	return true


## One Dubins way of three parts (`word`: L left, R right, S straight) from
## `p0` heading `h0` to `p1` heading `h1` with turns of radius `r`: the three
## parts' lengths in radii, or none.
static func _dubins(word: String, p0: Vector3, h0: float, p1: Vector3, h1: float, r: float) -> Array[float]:
	# In the usual math frame (x, z) with angles from +x toward +z.
	var a0 := PI * 0.5 - h0
	var a1 := PI * 0.5 - h1
	var dx := p1.x - p0.x
	var dz := p1.z - p0.z
	var d := sqrt(dx * dx + dz * dz) / r
	var th := atan2(dz, dx)
	var al := fposmod(a0 - th, TAU)
	var be := fposmod(a1 - th, TAU)
	var sa := sin(al)
	var sb := sin(be)
	var ca := cos(al)
	var cb := cos(be)
	var cab := cos(al - be)
	match word:
		"LSL":
			var p2 := 2.0 + d * d - 2.0 * cab + 2.0 * d * (sa - sb)
			if p2 < 0.0:
				return [] as Array[float]
			var t1 := atan2(cb - ca, d + sa - sb)
			return [fposmod(-al + t1, TAU), sqrt(p2), fposmod(be - t1, TAU)] as Array[float]
		"RSR":
			var p2 := 2.0 + d * d - 2.0 * cab + 2.0 * d * (sb - sa)
			if p2 < 0.0:
				return [] as Array[float]
			var t1 := atan2(ca - cb, d - sa + sb)
			return [fposmod(al - t1, TAU), sqrt(p2), fposmod(-be + t1, TAU)] as Array[float]
		"LSR":
			var p2 := -2.0 + d * d + 2.0 * cab + 2.0 * d * (sa + sb)
			if p2 < 0.0:
				return [] as Array[float]
			var p := sqrt(p2)
			var t2 := atan2(-ca - cb, d + sa + sb) - atan2(-2.0, p)
			return [fposmod(-al + t2, TAU), p, fposmod(-be + t2, TAU)] as Array[float]
		"RSL":
			var p2 := d * d - 2.0 + 2.0 * cab - 2.0 * d * (sa + sb)
			if p2 < 0.0:
				return [] as Array[float]
			var p := sqrt(p2)
			var t2 := atan2(ca + cb, d - sa - sb) - atan2(2.0, p)
			return [fposmod(al - t2, TAU), p, fposmod(be - t2, TAU)] as Array[float]
	return [] as Array[float]


## Points every 0.3 m along a Dubins way (`_dubins`).
static func _dubins_points(word: String, segs: Array[float], p0: Vector3, h0: float, r: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var x := p0.x
	var z := p0.z
	var a := PI * 0.5 - h0
	for i in 3:
		var run := segs[i] * r
		var n := maxi(1, ceili(run / 0.3))
		var step := run / n
		for j in n:
			match word[i]:
				"L":
					var a2 := a + step / r
					x += r * (sin(a2) - sin(a))
					z -= r * (cos(a2) - cos(a))
					a = a2
				"R":
					var a2 := a - step / r
					x -= r * (sin(a2) - sin(a))
					z += r * (cos(a2) - cos(a))
					a = a2
				_:
					x += cos(a) * step
					z += sin(a) * step
			out.append(Vector3(x, p0.y, z))
	return out


## Whether a way from `from` facing `h` along `pts` keeps its middle off
## buildings (a garage's own too: it drives into its bay only along the line)
## and water, and its body off the fences; without `cells` only its body.
func _way_clear(from: Vector3, h: float, pts: Array[Vector3], cells := true) -> bool:
	var map := Game.map
	var was := map.world_to_cell(from)
	var at := from
	for p in pts:
		var c := map.world_to_cell(p)
		if c != was and cells:
			if not map.in_bounds(c) or _solid(c) or (berth != null and map.building_at(c) == berth) or (fences and map.vehicle_fenced(was, c, gates)):
				return false
			was = c
		var d := Vector2(p.x - at.x, p.z - at.z)
		if d.length() > 0.01:
			var h1 := atan2(d.x, d.y)
			if _sweep(at.x, at.z, h, p.x, p.z, h1) < 1.0:
				return false
			at = p
			h = h1
	return true


## The longest step the car is moved in one go. At the faster game speeds a
## frame is several of these: taken whole, a car would see what is in its way
## too late and stop inside it, or brush what it passes.
const STEP := 0.034

## Advances the owner along `route`, dropping the points it has passed.
## True when the route is finished.
func drive(route: Array[Vector3], dt: float, top: float) -> bool:
	var steps := maxi(1, ceili(dt / STEP - 0.01))
	for k in steps:
		if _advance(route, dt / steps, top):
			return true
	return false


func _advance(route: Array[Vector3], dt: float, top: float) -> bool:
	if route.is_empty():
		return true
	var n := route.size()
	if n > _known or route[n - 1] != _last:
		# A new route: the detour for the old one is finished, and its first
		# leg starts where we are (first set down clear of the fences if it
		# stands over one: put there, or a fence built across it).
		_clear_way()
		if absf(speed) < 0.5:
			var a := _ahead(route, owner.position, length)
			settle(atan2(a[0].x - owner.position.x, a[0].z - owner.position.z))
		_from = owner.position
		_best = INF
		_stall = 0.0
		_lost = 0.0
		_lost_best = INF
		_next_turn = INF
		if _bus and not gates:
			_plan_turn(route)
		elif _repair and speed < 0.5 and _gate_mid == Vector2.INF and _remaining(route, _from) > 2.0 * length:
			# A truck that drove nose first down a narrow lane to a job
			# has to back out along it before it can swing round. A new
			# call can also catch it partway through backing out.
			var out := route[mini(n - 1, 2)] - _from
			if out.dot(Vector3(sin(heading), 0.0, cos(heading))) < 0.0:
				_turn_to(route, 2.0 * length, true)
	_last = route[n - 1]
	# A look round ten times a game-second, not all vehicles in the same frame.
	_scan_in -= dt
	if _scan_in <= 0.0:
		_scan_in += 0.1
		_call_gates(route)
		_scan(route)
		_probe = fences
	_free_t += dt
	if _free_t > 2.0:
		_give = maxf(0.0, _give - GIVE_RATE * dt)
	_pass = maxf(0.0, _pass - dt)
	_creep = maxf(0.0, _creep - dt)
	# Fast-forward makes long steps: cut them up so the steering keeps up.
	var steps := clampi(ceili(dt / 0.05), 1, 4)
	var done := false
	for i in steps:
		if _step(route, dt / steps, top):
			done = true
			break
	_known = route.size()
	return done


func _step(route: Array[Vector3], dt: float, top: float) -> bool:
	var map := Game.map
	var pos := owner.position
	if _repair and _rail <= 0.0:
		_replan_t -= dt
	if not _turn.is_empty():
		# Fast-forward can start another chord within the same tick.
		if _scan_in <= 0.0:
			_scan(route)
			_scan_in = 0.1
		# The old route still contains the approach cells already driven.
		# Use distance to the actual stop when a waiting rider blocks it.
		if _bus and _turn_skip == route.size() and absf(speed) < 0.4 and _gap_cap() < 0.5 and _gap_drive == null:
			var stop := Vector2(route[-1].x, route[-1].z)
			var here := Vector2(pos.x, pos.z)
			if _pulled_up(route, here.distance_to(stop)) and not _line_fenced(here, stop):
				_clear_way()
				route.clear()
				speed = 0.0
				return true
		var r := _way_step(dt, minf(minf(top, 4.0), _gate_cap(pos)))
		if r != 0:
			if r > 0:
				for i in mini(_turn_skip, route.size()):
					route.pop_front()
			_clear_way()
			_from = owner.position
			_best = INF
			_stall = 0.0
			if route.is_empty():
				speed = 0.0
				return true
			if _bus and not gates and r > 0 and reversing:
				_plan_turn(route)
		return false
	# Points we have reached, or gone by on our way round a corner.
	while not route.is_empty():
		var p := route[0]
		var seg := Vector2(p.x - _from.x, p.z - _from.z)
		var rel := Vector2(p.x - pos.x, p.z - pos.z)
		var sl := seg.length()
		var final := route.size() == 1
		var passed := false
		if sl < 0.05:
			passed = rel.length() < (0.4 if final else 1.5)
		else:
			passed = rel.dot(seg / sl) <= (0.15 if final else 0.7)
		if passed and fences and rel.length() > 0.5 and _line_fenced(Vector2(pos.x, pos.z), Vector2(p.x, p.z)):
			# Gone by it on the far side of a fence (round a corner too tight
			# for its body): not there yet.
			passed = false
		if not passed:
			break
		_from = p
		route.pop_front()
	if route.is_empty():
		return true
	var c0 := map.world_to_cell(pos)
	if _repair and _lost > 4.0 and not _way_going() and _gate_mid == Vector2.INF and _replan_t <= 0.0:
		# A detour can take a truck past several cells, leaving the
		# old approach behind a row of buildings. Begin at its actual
		# cell even when the way to the obsolete waypoint is still open.
		_replan_t = 3.0
		var fresh := map.vehicle_route(c0, map.world_to_cell(route[-1]))
		if fresh.size() > 1:
			fresh.pop_front()
		if not fresh.is_empty() and fresh != route:
			route.assign(fresh)
			_from = pos
			_next_turn = INF
			_best = INF
			_lost_best = INF
		# If the route is still right but the truck is wedged crosswise,
		# return to the line under the same traffic and sweep checks.
		_rail = 2.5
	var on_road := map.is_road(c0)
	var vmax := top if on_road or offroad_factor >= 1.0 else top * offroad_factor
	var remain := _remaining(route, pos)
	# A repair truck also approaches a fixed building, often through
	# the same single-cell opening as a bus.
	var approach := (_bus and not gates) or (_repair and berth == null and _gate_ahead == NO_EDGE)
	if approach and remain < _next_turn and remain < length * APPROACH_LENGTHS:
		if not _way_going() and _plan_turn(route):
			return false
	if remain < _best - 0.3:
		_best = remain
		_stall = 0.0
	elif held <= 0.0 and _gate_cap(pos) > 0.5:
		_stall += dt
		if _stall > 4.0:
			_stall = 0.0
			_best = remain
			if not _way_going() and _can_turn() and _plan_turn(route):
				return false
			if not _bus:
				_rail = 3.0
	if remain < _lost_best - 1.0:
		_lost_best = remain
		_lost = 0.0
	if _way_going():
		# Its way round a tight spot (`_plan_round`), then the route again.
		_lost += dt
		var r := _way_step(dt, minf(minf(vmax, 3.0), _gate_cap(pos)))
		if r != 0:
			_way.clear()
			_way_back = 0.0
			_from = owner.position
		return false
	if _rail > 0.0:
		_rail -= dt
		var done := _on_rails(route, dt, minf(minf(minf(vmax, 5.0), _gate_cap(pos)), _gap_cap()))
		if _rail_blocked and _near_enough(route):
			return true
		if _rail_blocked and _fenced_t > 1.0:
			# The line itself would take its body over a fence (a bend too
			# tight for it there): a way round in a few goes, or it steers its
			# own way again, backing up first.
			_rail = 0.0
			_fenced_t = 0.0
			if not _plan_round(route, owner.position):
				_back_off(owner.position)
		return done

	# Where to steer: a point ahead on the route, moved over into our lane.
	var look := clampf(2.2 + absf(speed) * 0.4, 2.2, 6.5) + wheelbase * 0.25
	var aim := _ahead(route, pos, look)
	var dir := Vector2(aim[1].x, aim[1].z)
	var want_lane := 0.0
	if lanes:
		want_lane = _lane_for(aim[2], dir)
		if _oncoming and want_lane == 0.0:
			want_lane = width * 0.5 + 0.2   # onto the verge to let it by
	if _pass > 0.0:
		want_lane -= 2.4   # out round whatever is parked in the way
	# Round a bend the road is a curve (ParkMap bends): our lane is a circle
	# about its middle, whichever cells the route line cuts across.
	var curve := _bend_at(route, aim[0]) if on_road else Vector2.INF
	if curve != Vector2.INF and lanes:
		# The right lane's middle is a quarter of the road out from the center line.
		want_lane = maxf(float(ParkMap.ROAD_WIDTH) * Game.CELL * 0.25, width * 0.5 + 0.2) - (2.4 if _pass > 0.0 else 0.0)
	if (curve != Vector2.INF) != _curving:
		# Into or out of the curve: the lane is the same strip of tarmac, but
		# measured from the curve's middle instead of from the route line.
		_curving = not _curving
		if lanes and _pass <= 0.0 and not _oncoming:
			lane = want_lane
	lane = move_toward(lane, want_lane, 2.0 * dt)
	var tx: float = aim[0].x - dir.y * lane
	var tz: float = aim[0].z + dir.x * lane
	if curve != Vector2.INF:
		var out := Vector2(aim[0].x - curve.x, aim[0].z - curve.y)
		var ol := out.length()
		if ol > 0.1:
			out /= ol
			# Which way round: the right-hand lane is the outer one going
			# counterclockwise (seen from above with z down), the inner one clockwise.
			var tang := Vector2(-out.y, out.x)
			var side := 1.0 if tang.dot(dir) < 0.0 else -1.0
			var radius := ParkMap.BEND_MID * Game.CELL + side * lane
			# Steering at a point ahead cuts the curve: aim that much wider.
			radius = sqrt(radius * radius + look * look * 0.25)
			tx = curve.x + out.x * radius
			tz = curve.y + out.y * radius
	if fences:
		if _probe and _line_fenced(Vector2(pos.x, pos.z), Vector2(route[0].x, route[0].z)):
			if not _bus and not _repair:
				_rail = 2.5
				_replan_t = 0.0
				return false
			# A new fence, or the wrong side of a bend. Replan from here
			# before driving toward a point on the far side of the fence.
			speed = 0.0
			var fresh := map.vehicle_route(c0, map.world_to_cell(route[-1]), not gates)
			if fresh.size() > 1:
				fresh.pop_front()
			route.assign(fresh)
			_from = pos
			_best = INF
			_next_turn = INF
			return route.is_empty()
		# Its whole width off a fence beside the lane, where there is room.
		if _probe:
			_shift_want = _clearance(tx, tz, atan2(dir.x, dir.y), Vector2(-dir.y, dir.x))
		_fence_shift = move_toward(_fence_shift, _shift_want, 1.5 * dt)
		tx -= dir.y * _fence_shift
		tz += dir.x * _fence_shift
		# A narrow gate is taken square on, along the line through its middle.
		var g := _gate_line(pos, look)
		if g != Vector2.INF:
			tx = g.x
			tz = g.y
	var to := Vector2(tx - pos.x, tz - pos.z)
	var ld := maxf(to.length(), 0.5)
	var err := wrapf(atan2(to.x, to.y) - heading, -PI, PI)
	_err = err

	# Facing the wrong way and standing: back up with the wheels turned. Off a
	# fence it backs up for all of `_reverse`, its nose swinging toward the
	# side with room (`_back_off`).
	_back_wait = maxf(0.0, _back_wait - dt)
	if _reverse > 0.0:
		_reverse -= dt
		if (absf(err) < 0.9 and not _backing) or not _clear(pos, -1.0):
			_reverse = 0.0
		if _reverse <= 0.0:
			_backing = false
	elif absf(err) > 2.1 and absf(speed) < 1.0 and _back_wait <= 0.0 and _clear(pos, -1.0):
		_reverse = 3.0
	reversing = _reverse > 0.0
	var want_steer := clampf(atan2(2.0 * wheelbase * sin(err), ld), -lock, lock)
	if reversing:
		want_steer = _back_steer if _backing else -signf(err) * lock
	steer = move_toward(steer, want_steer, 2.6 * dt)

	# How fast: slower into bends (the one we are in and the one coming),
	# no faster than we can stop by the end, or behind what is in the way.
	var far := _ahead(route, pos, look + absf(speed) * 1.1 + 2.0)
	var bend := absf(wrapf(atan2(far[1].x, far[1].z) - heading, -PI, PI))
	var corner := maxf(clampf(absf(err) / 0.9, 0.0, 1.0), clampf(bend / 1.3, 0.0, 1.0))
	var want := vmax * lerpf(1.0, 0.3, corner * corner)
	want = minf(want, sqrt(5.0 * wheelbase / maxf(tan(absf(steer)), 0.08)))
	want = maxf(want, minf(vmax, 2.2))
	want = minf(want, sqrt(2.0 * brake * 0.55 * maxf(remain - 0.1, 0.0)))
	if remain > 0.3:
		want = maxf(want, minf(vmax, 0.9))
	if _oncoming and not on_road:
		want = minf(want, 6.0)
	elif _oncoming and want_lane > 0.0 and lane < want_lane - 0.2:
		want = minf(want, 5.0)
	waiting_for = NONE
	var gate_cap := _gate_cap(pos)
	if gate_cap < want:
		want = gate_cap
		if gate_cap < 0.5 and absf(speed) < 0.4:
			waiting_for = GATE
	var blocked := false
	var gap_cap := _gap_cap()
	if gap_cap < want:
		want = gap_cap
		blocked = gap_cap < 0.5
	if blocked and absf(speed) < 0.4:
		held += dt
		if _gap_drive != null and held > 1.0 and remain < 9.0 and absf(_gap_drive.speed) < 0.3:
			# Someone is parked where we were going: this is near enough.
			route.clear()
			return true
		if _gap_drive == null and held > 2.0 and remain < length * 0.5 + 2.0:
			# People stand where we were going (waiting at a bus stop, by a
			# building): this is near enough too.
			route.clear()
			return true
		if _gap_drive == null and _pulled_up(route, remain):
			# Someone waiting to board this bus is standing by the stop, and
			# the gap to him leaves the bus short of where the doors open.
			# Going round him drives away from the stop. This is the stop.
			route.clear()
			speed = 0.0
			return true
		waiting_for = VEHICLE if _gap_drive != null else PERSON
		if _gap_drive != null:
			# A parked or working vehicle: go round it. Two that wait for each
			# other: the one made first goes, the other follows.
			var o := _gap_drive
			var first := o.held <= 0.0 or owner.get_instance_id() < o.owner.get_instance_id()
			if held > (1.5 if first else 6.0):
				_pass = 5.0
				_scan_in = 0.0
				held = 0.0
		else:
			_wait_person()
	elif _gap_drive == null and blocker() != null and _gap < 3.0 and absf(speed) < 0.8:
		# The gap opens and shuts as people walk through. That used to decay
		# `held` and the 4 s never arrived, so a bus stood in a crowd.
		held += dt
		waiting_for = PERSON
		_wait_person()
	elif _creep > 0.0 and _gap_drive == null and blocker() != null and _gap < 3.0:
		_wait_person()
	else:
		held = maxf(0.0, held - dt * 2.0)
	if reversing:
		# Backing up: no faster than it can stop short of someone behind. Held
		# there a while, it stops backing and tries forward.
		want = -minf(2.5, gap_cap)
		if gap_cap < 0.3 and held > 2.0:
			_reverse = 0.0
			_backing = false
			_back_wait = 3.0
			held = 0.0
	elif fences:
		# A fence its arc runs into within its stopping distance: it brakes
		# to stop short of it (and the steering takes it round if it can).
		if _probe:
			_fence_cap = _brake_for_fence(pos)
		want = minf(want, _fence_cap)
	_probe = false
	speed = move_toward(speed, want, (accel if absf(want) > absf(speed) else brake) * dt)

	var h0 := heading
	yaw_rate = speed * tan(steer) / wheelbase
	heading = wrapf(heading + yaw_rate * dt, -PI, PI)
	var nx := pos.x + sin(heading) * speed * dt
	var nz := pos.z + cos(heading) * speed * dt
	var c1 := map.world_to_cell(Vector3(nx, 0.0, nz))
	if c1 != c0 and ((_solid(c1) and not _solid(c0)) or (fences and map.vehicle_fenced(c0, c1, gates))):
		# The arc would put us in a lake or through a wall or a fence.
		heading = h0
		if _bus:
			speed = 0.0
			_back_off(pos)
		else:
			_rail = 2.5
			speed = minf(speed, 2.0)
		return false
	if fences and absf(speed) > 0.001:
		var f := _sweep(pos.x, pos.z, h0, nx, nz, heading)
		if f < 1.0 and _shut_ahead(pos):
			# The shut gate it is waiting on, not a fence to plan around.
			_wait_at_gate(pos, h0, nx, nz, f, dt)
			return false
		if f < 1.0 or _sweep(pos.x, pos.z, h0, nx, nz, heading, false, true) < 1.0:
			# Its nose, tail or a corner would go over a fence (a bus swinging
			# round a bend beside one, a jeep cutting into a gate): the wheels
			# at the nearest angle that keeps its whole width clear, else its
			# body (`body_shape`, the flanks counted only so far), or it stops
			# there.
			# Its whole width is kept clear only by a small turn of the wheels:
			# a swerve the other way (out of a bus stop beside a building, onto
			# the footpath) is worse than brushing it with a flank.
			var s := _steer_clear(pos, h0, dt, steer, true, FULL_TURN)
			if s == INF:
				s = steer if f >= 1.0 else _steer_clear(pos, h0, dt, steer)
			if s == INF:
				_fenced(route, pos, h0, nx, nz, f, dt)
				return _near_enough(route)
			steer = s
			yaw_rate = speed * tan(steer) / wheelbase
			heading = wrapf(h0 + yaw_rate * dt, -PI, PI)
			nx = pos.x + sin(heading) * speed * dt
			nz = pos.z + cos(heading) * speed * dt
	_fenced_t = maxf(0.0, _fenced_t - dt)
	owner.position.x = nx
	owner.position.z = nz
	traveled += speed * dt
	return false


## A move from `pos` facing `h0` to (nx, nz) its body cannot make whole
## (`f` of it can): it goes that far and stops. Held there a while it backs
## up to come at it again (backing into a fence, it stops backing); held up
## by fences `GIVE_AFTER` seconds without getting nearer, it squeezes past.
func _fenced(route: Array[Vector3], pos: Vector3, h0: float, nx: float, nz: float, f: float, dt: float) -> void:
	var turn := wrapf(heading - h0, -PI, PI)
	owner.position.x = lerpf(pos.x, nx, f)
	owner.position.z = lerpf(pos.z, nz, f)
	traveled += speed * dt * f
	heading = wrapf(h0 + turn * f, -PI, PI)
	speed = 0.0
	yaw_rate = 0.0
	waiting_for = NONE
	_fenced_t += dt
	_lost += dt
	if reversing:
		# Backing up into one: forward again, and no backing for a while.
		_reverse = 0.0
		_backing = false
		_back_wait = 2.0
		_fenced_t = 0.0
	elif _fenced_t > 1.0:
		_fenced_t = 0.0
		if not _plan_round(route, owner.position):
			_back_off(owner.position)
	_squeeze_on(dt)


## Held up by a fence this close to the end of its route (the last bend too
## tight for its body, into a station beside a fence): it has arrived.
func _near_enough(route: Array[Vector3]) -> bool:
	if reversing or route.is_empty() or _remaining(route, owner.position) > (14.0 if _bus else length * 0.5 + 2.0):
		return false
	route.clear()
	speed = 0.0
	return true


## A driver already lined up with a gate must hold that line until clear.
func _can_turn() -> bool:
	return not gates if _bus else (_repair or owner is Medic) and _gate_mid == Vector2.INF and _lost > 0.0


## Held up by a fence (`_fenced`, or the route line in `_on_rails`): plans a
## way round in a few goes (`_plan_way`) square through the narrow gate it is
## making for, else onto its route a little further on. False if none fits.
func _plan_round(route: Array[Vector3], pos: Vector3) -> bool:
	if (_bus or _lost > 4.0) and _can_turn() and _plan_turn(route):
		return true
	if _gate_mid != Vector2.INF:
		var at := Vector2(pos.x, pos.z) - _gate_mid
		var sd := at.dot(_gate_n)
		if sd < 0.0 and sd > -(GATE_SQUARE + length) and absf(at.dot(Vector2(-_gate_n.y, _gate_n.x))) < GATE_SQUARE:
			var face := atan2(_gate_n.x, _gate_n.y)
			var into := _gate_mid - _gate_n * (length * 0.5 + 0.8)
			var out := _gate_mid + _gate_n * (length * 0.5 + 1.0)
			if _plan_way(Vector3(into.x, pos.y, into.y), face, [Vector3(out.x, pos.y, out.y)] as Array[Vector3]):
				return true
	if route.is_empty():
		return false
	for d: float in [length + 2.0, length + 5.0, length + 9.0]:
		var a := _ahead(route, pos, d)
		var p: Vector3 = a[0]
		var dir: Vector3 = a[1]
		if _plan_way(Vector3(p.x, pos.y, p.z), atan2(dir.x, dir.z), [] as Array[Vector3]):
			return true
	return false


## Starts backing up off a fence (`_fenced`), if it has room behind: for two
## seconds, the wheels turned so that its nose swings toward the side where
## the fences leave its body more room.
func _back_off(pos: Vector3) -> void:
	if _back_wait > 0.0 or not _clear(pos, -1.0):
		return
	var fwd := Vector2(sin(heading), cos(heading))
	if _sweep(pos.x, pos.z, heading, pos.x - fwd.x, pos.z - fwd.y, heading) < 1.0:
		return
	var right := Vector2(-fwd.y, fwd.x)
	var map := Game.map
	var shape := body_shape()
	var mode := _body_mode()
	var on_right := map.body_fence(pos.x + right.x * 0.5, pos.z + right.y * 0.5, heading, shape, mode)
	var on_left := map.body_fence(pos.x - right.x * 0.5, pos.z - right.y * 0.5, heading, shape, mode)
	# Backing with the wheels to the left (steer above 0) turns its nose right.
	_back_steer = lock if on_right < on_left else -lock
	if on_right == on_left:
		_back_steer = -signf(_err) * lock if _err != 0.0 else lock
	_reverse = 2.0
	_backing = true
	reversing = true


func _roll(dt: float) -> void:
	var map := Game.map
	var pos := owner.position
	var nx := pos.x + sin(heading) * speed * dt
	var nz := pos.z + cos(heading) * speed * dt
	var c1 := map.world_to_cell(Vector3(nx, 0.0, nz))
	if c1 != map.world_to_cell(pos) and _solid(c1):
		heading = wrapf(heading - yaw_rate * dt, -PI, PI)
		yaw_rate = 0.0
		speed = 0.0
		return
	if fences:
		# Up against a fence, or a gate still shut: it rolls up to it and
		# stops there, as it does at a wall, no part of its body over one
		# (swept, so not even a corner swinging round). A vehicle left across
		# one (an old save, a fence put up across it) may still back off it.
		var turn := yaw_rate * dt
		var was := wrapf(heading - turn, -PI, PI)
		# The owner at the wheel used to count only 0.75 m of flank, so a bus
		# could put the rest of its width into a fence. His moves use the
		# whole body. A crew's coast and a bay's reverse stay on the lane body.
		var at_hands := false
		var pilot: Variant = owner.get("pilot")
		if pilot != null and is_instance_valid(pilot):
			at_hands = true
		var f := _sweep(pos.x, pos.z, was, nx, nz, heading, true, at_hands)
		if f < 1.0:
			owner.position.x = lerpf(pos.x, nx, f)
			owner.position.z = lerpf(pos.z, nz, f)
			traveled += speed * dt * f
			heading = wrapf(was + turn * f, -PI, PI)
			speed = 0.0
			yaw_rate = 0.0
			return
	owner.position.x = nx
	owner.position.z = nz
	traveled += speed * dt


## The old way of driving: along the route line itself, the nose turning to
## follow. Used only to get out of trouble.
func _on_rails(route: Array[Vector3], dt: float, top: float) -> bool:
	_replan_t -= dt
	reversing = false
	_reverse = 0.0
	_rail_blocked = false
	speed = move_toward(maxf(speed, 0.0), top, accel * dt)
	var budget := speed * dt
	var turned := 0.0
	while budget > 0.0 and not route.is_empty():
		var tgt := route[0]
		var to := Vector3(tgt.x - owner.position.x, 0, tgt.z - owner.position.z)
		var dist := to.length()
		# The line runs into water or a wall the car is not already in: the
		# route is out of date (a bridge was taken away, something was built).
		# It is planned again from here. Only with no way at all does it go on
		# along the old line, so that a vehicle always arrives. A bus that
		# meets a fence and finds no way round stops there: the route ends.
		var fence := false
		if dist > 0.05 and fences:
			var at := Vector2(owner.position.x, owner.position.z)
			var ahead := at + Vector2(to.x, to.z) / dist * minf(dist, maxf(budget, 1.0))
			fence = _line_fenced(at, ahead)
		if dist > 0.05 and (_replan_t <= 0.0 or fence):
			var c0 := Game.map.world_to_cell(owner.position)
			var ahead := owner.position + to / dist * minf(dist, maxf(budget, 1.0))
			var c1 := Game.map.world_to_cell(ahead)
			if fence or (c1 != c0 and _solid(c1) and not _solid(c0)):
				var fresh: Array[Vector3] = []
				if _replan_t <= 0.0:
					_replan_t = 3.0
					fresh = Game.map.vehicle_route(c0, Game.map.world_to_cell(route[-1]), not gates)
				if fresh.size() > 1:
					fresh.pop_front()
					var c2 := Game.map.world_to_cell(fresh[0])
					if not _solid(c2):
						route.assign(fresh)
						_from = owner.position
						_best = INF
						speed = 0.0
						return false
				if fence:
					route.clear()
					speed = 0.0
					return true
		var h_was := heading
		if dist > 0.05:
			var diff := wrapf(atan2(to.x, to.z) - heading, -PI, PI)
			var turn := clampf(diff, -3.5 * dt - turned, 3.5 * dt - turned)
			turned += absf(turn)
			heading = wrapf(heading + turn, -PI, PI)
		var go := minf(dist, budget)
		var dest := owner.position + (to / dist * go if dist > 0.0 else Vector3.ZERO)
		if _sweep(owner.position.x, owner.position.z, h_was, dest.x, dest.z, heading) < 1.0:
			if _shut_ahead(owner.position):
				# Held by the shut gate it is making for: wait, and do not
				# mark the line blocked (that would plan a way round the gate).
				var gf := _sweep(owner.position.x, owner.position.z, h_was, dest.x, dest.z, h_was)
				if gf < 1.0:
					owner.position = owner.position.lerp(dest, gf)
					traveled += go * gf
				heading = h_was
				speed = 0.0
				steer = 0.0
				yaw_rate = 0.0
				waiting_for = GATE
				return false
			# Along the line its body would go over a fence (a bend too tight
			# for it there): it turns where it stands first if that keeps it
			# clear (this is the way out of trouble, as the line itself is),
			# else goes on along the line without turning its nose yet, else
			# as far as it can, and stops.
			var h_to := heading
			heading = h_was
			if absf(wrapf(h_to - h_was, -PI, PI)) > 0.001 and _sweep(owner.position.x, owner.position.z, h_was, owner.position.x, owner.position.z, h_to) >= 1.0:
				heading = h_to
				break
			var f := _sweep(owner.position.x, owner.position.z, h_was, dest.x, dest.z, h_was)
			if f < 1.0:
				owner.position = owner.position.lerp(dest, f)
				traveled += go * f
				_rail_blocked = true
				_fenced_t += dt
				_lost += dt
				_squeeze_on(dt)
				speed = 0.0
				steer = 0.0
				yaw_rate = 0.0
				return false
		if dist <= budget:
			owner.position.x = tgt.x
			owner.position.z = tgt.z
			budget -= dist
			traveled += dist
			_from = tgt
			route.pop_front()
		else:
			owner.position += to / dist * budget
			traveled += budget
			budget = 0.0
	steer = move_toward(steer, 0.0, 2.0 * dt)
	yaw_rate = 0.0
	lane = 0.0
	return route.is_empty()


## The most the wheels turn from where they are to keep its whole width off
## a fence or a building (`_step`), radians.
const FULL_TURN := 0.3
## Meters added before and behind it: the bumpers stop short of the rails.
const BUMPER := 0.2


## Its body against the fences (map.zig `Shape`): a rectangle from bumper to
## bumper, Dinosaur.SIDE_MOST to each side.
func body_shape() -> PackedFloat64Array:
	if _give == 0.0:
		return wall_shape()
	var half := maxf(length * 0.5 + BUMPER - _give, 0.3)
	var side := maxf(minf(width * 0.5, Dinosaur.SIDE_MOST) - _give, 0.2)
	if _shape.is_empty() or _shape[0] != half or _shape[2] != side:
		_shape = PackedFloat64Array([half, half, side, 0.0, 0.0, 0.0, 0.0])
	return _shape


## What counts as a fence to it (`ParkMap.BODY_...`): every one to the bus
## (no gates). To the rest, every one but a gate that stands open. A shut
## gate holds the whole body, not only the nose (`_gate_cap` used to be the
## only check, and `BODY_GATES` ignored the gate, so a flank or a corner
## went through it). The owner and a crew are the same here.
func _body_mode(_at_wheel := false) -> int:
	var mode := ParkMap.BODY_OPEN if gates else ParkMap.BODY_ALL
	# The garage's own door is open while this driver has a berth there.
	if is_instance_valid(berth):
		return Game.map.body_walls(mode, berth)
	return mode | ParkMap.BODY_WALLS


## The flank allowance for tight fences never changes the wall clearance.
func wall_shape() -> PackedFloat64Array:
	var half := length * 0.5 + BUMPER
	var side := minf(width * 0.5, Dinosaur.SIDE_MOST)
	if _walls_shape.is_empty() or _walls_shape[0] != half or _walls_shape[2] != side:
		_walls_shape = PackedFloat64Array([half, half, side, 0.0, 0.0, 0.0, 0.0])
	return _walls_shape


func wall_depth(at: Vector3) -> float:
	return Game.map.body_fence(at.x, at.z, heading, wall_shape(), _body_mode() | ParkMap.BODY_FENCES)


## The share of a move from (x0, z0) facing h0 to (x1, z1) facing h1 its
## body makes before a fence goes further into it than one did where it set
## out (all of it with `fences` off).
## With `full` its whole width counts, and a margin (`_full_shape`).
func _sweep(x0: float, z0: float, h0: float, x1: float, z1: float, h1: float, at_wheel := false, full := false) -> float:
	if not fences:
		return 1.0
	var mode := _body_mode(at_wheel)
	var shape := _full_shape() if full else body_shape()
	# A truck growing back after a squeeze can still be brushing a fence.
	# The sweep permits its starting depth so it can back out. That depth
	# must never allow a move into a building, even once _give reaches zero.
	var rail := Game.map.body_sweep(x0, z0, h0, x1, z1, h1, shape, mode & ParkMap.BODY_FENCES)
	var walls := wall_shape() if _give > 0.0 else shape
	return minf(rail, Game.map.body_sweep(x0, z0, h0, x1, z1, h1, walls, mode | ParkMap.BODY_FENCES))


## Whether any of its body is over a fence where it stands now (the tests).
func over_fence(at_wheel := false) -> bool:
	return fences and Game.map.body_fence(owner.position.x, owner.position.z, heading, body_shape(), _body_mode(at_wheel)) > 0.0


## The wheels' angle, nearest `want` and at most `most` radians from it, at
## which this step's arc from `pos` facing `h0` keeps its body (with `full`
## its whole width) off the fences and buildings; INF if none.
func _steer_clear(pos: Vector3, h0: float, dt: float, want: float, full := false, most := INF) -> float:
	var map := Game.map
	var c0 := map.world_to_cell(pos)
	var tries: Array[float] = []
	var k := 0.0
	while k <= minf(2.0 * lock, most) + 0.001:
		for s: float in [want + k, want - k]:
			if absf(s) <= lock + 0.001 and not tries.has(s):
				tries.append(s)
		k += 0.1
	for s in tries:
		var h := wrapf(h0 + speed * tan(s) / wheelbase * dt, -PI, PI)
		var nx := pos.x + sin(h) * speed * dt
		var nz := pos.z + cos(h) * speed * dt
		var c1 := map.world_to_cell(Vector3(nx, 0.0, nz))
		if c1 != c0 and _solid(c1) and not _solid(c0):
			continue
		# Its whole width is weighed against where it set out, so a body
		# already brushing a fence still keeps its middle part off it too.
		if _sweep(pos.x, pos.z, h0, nx, nz, h) >= 1.0 and (not full or _sweep(pos.x, pos.z, h0, nx, nz, h, false, true) >= 1.0):
			return s
	return INF


## Seconds held up by fences without getting nearer before it squeezes past,
## and how fast it then counts smaller (meters a second off each side).
const GIVE_AFTER := 8.0
const GIVE_RATE := 0.3


## Held up by fences `GIVE_AFTER` seconds: its body counts a little smaller.
func _squeeze_on(dt: float) -> void:
	_free_t = 0.0
	if _bus or (_lost <= GIVE_AFTER and _give <= 0.0):
		return
	if wall_depth(owner.position) > 0.0:
		_give = 0.0
		return
	if _give <= 0.0:
		squeezed += 1
	_give = minf(_give + GIVE_RATE * dt, length * 0.5)


## Meters its whole width is kept off a fence where there is room
## (`_clearance`), and the furthest it moves over for that.
const CLEAR_MARGIN := 0.15
const CLEAR_MOST := 1.2


## Its body as drawn, its whole width and a margin (`_clearance`).
func _full_shape() -> PackedFloat64Array:
	var half := maxf(length * 0.5 + BUMPER - _give, 0.3)
	var side := maxf(width * 0.5 + CLEAR_MARGIN - _give, 0.2)
	if _full.is_empty() or _full[0] != half or _full[2] != side:
		_full = PackedFloat64Array([half, half, side, 0.0, 0.0, 0.0, 0.0])
	return _full


## How far to the right (`right`, meters; to the left below 0) of the point
## it steers at, (tx, tz) facing `h`, its whole width is clear of the fences:
## the least of a few tries out to CLEAR_MOST each way, 0 when it is clear
## there already or nowhere near is.
func _clearance(tx: float, tz: float, h: float, right: Vector2) -> float:
	var map := Game.map
	var full := _full_shape()
	var mode := _body_mode()
	if map.body_fence(tx, tz, h, full, mode) <= 0.0:
		return 0.0
	var k := 0.3
	while k <= CLEAR_MOST + 0.01:
		for o: float in [k, -k]:
			if map.body_fence(tx + right.x * o, tz + right.y * o, h, full, mode) <= 0.0:
				return o
		k += 0.3
	return 0.0


## How fast it may go and still stop short of a fence its body runs into on
## its present arc, within its stopping distance (INF when none).
func _brake_for_fence(pos: Vector3) -> float:
	var reach := speed * speed / (2.0 * brake * 0.55) + 1.5
	if speed < 0.5:
		return INF
	var turn := clampf(reach * tan(steer) / wheelbase, -1.2, 1.2)
	var mid := heading + turn * 0.5
	var chord := reach * (sin(absf(turn) * 0.5) / (absf(turn) * 0.5) if absf(turn) > 0.01 else 1.0)
	var f := _sweep(pos.x, pos.z, heading, pos.x + sin(mid) * chord, pos.z + cos(mid) * chord, heading + turn)
	if f >= 1.0:
		return INF
	return sqrt(2.0 * brake * 0.55 * maxf(f * reach - 0.4, 0.0)) + 0.6


## The point to steer at on the way through a gate of one or two sections
## (the next on its route, `_gate_ahead`, or the one its body is in): on the
## line square through the middle of its opening, `look` meters past where it
## is, from `GATE_SQUARE` meters before the gate until its tail is through.
## Vector2.INF when there is none (a wide one, a road's, it takes in its lane).
const GATE_SQUARE := 9.0

func _gate_line(pos: Vector3, look: float) -> Vector2:
	if _gate_mid == Vector2.INF:
		return Vector2.INF
	var at := Vector2(pos.x, pos.z) - _gate_mid
	var s := at.dot(_gate_n)
	if s > length * 0.5 + BUMPER + 0.1:
		_gate_mid = Vector2.INF   # its tail through: it may turn
		return Vector2.INF
	if s < -(GATE_SQUARE + length * 0.5) or absf(at.dot(Vector2(-_gate_n.y, _gate_n.x))) > GATE_SQUARE:
		return Vector2.INF
	return _gate_mid + _gate_n * (s + look)


func _solid(c: Vector2i) -> bool:
	if berth != null and Garage.holds(berth, c):
		return false
	if not Game.map.is_drivable(c):   # off the map too
		return true
	if solid_trees:
		var i := Game.map.idx_v(c)
		return Game.map.tree[i] != 0 or Game.map.rock[i] != 0
	return false


## Whether the straight line from `a` to `b` (world x, z) crosses a fence,
## cell by cell: through a gate it may (`gates`), and with `shut` only once
## the gate is open (the owner at the wheel; the others wait short of it).
func _line_fenced(a: Vector2, b: Vector2, shut := false) -> bool:
	var map := Game.map
	var c := map.world_to_cell(Vector3(a.x, 0.0, a.y))
	var steps := ceili(a.distance_to(b) / 0.5)
	for k in range(1, steps + 1):
		var p := a.lerp(b, float(k) / steps)
		var q := map.world_to_cell(Vector3(p.x, 0.0, p.y))
		if q != c:
			if map.vehicle_fenced(c, q, gates):
				return true
			if shut and gates:
				for e in _gates_crossed(c, q):
					if Gates.current == null or not Gates.current.is_open(e):
						return true
			c = q
	return false


## The gates a move from cell `c` to the neighboring cell `q` goes through:
## the edge between them, or across a corner the gates on its four edges.
func _gates_crossed(c: Vector2i, q: Vector2i) -> Array[Vector3i]:
	var map := Game.map
	var out: Array[Vector3i] = []
	if c.x == q.x or c.y == q.y:
		if map.gate_between(c, q):
			out.append(map.edge_between(c, q))
		return out
	var corner := [[c, Vector2i(q.x, c.y)], [Vector2i(q.x, c.y), q], [c, Vector2i(c.x, q.y)], [Vector2i(c.x, q.y), q]]
	for pair: Array in corner:
		if map.gate_between(pair[0], pair[1]):
			out.append(map.edge_between(pair[0], pair[1]))
	return out


## Calls the gates on the route ahead (within Gates.CALL_AHEAD) and the one
## just crossed while the body may still be in it; remembers the next one and
## where the route crosses it, for `_gate_cap`.
func _call_gates(route: Array[Vector3]) -> void:
	var g := Gates.current
	_gate_ahead = NO_EDGE
	_gate_at = Vector3.INF
	if g == null or not gates or route.is_empty():
		return
	var map := Game.map
	var pos := owner.position
	if _gate_behind != NO_EDGE:
		if Vector2(_gate_was.x - pos.x, _gate_was.z - pos.z).length() < length * 0.5 + 2.5:
			g.ask_open(_gate_behind)
		else:
			_gate_behind = NO_EDGE
	var a := Vector2(pos.x, pos.z)
	var c := map.world_to_cell(pos)
	var gone := 0.0
	for p: Vector3 in route:
		var b := Vector2(p.x, p.z)
		var leg := a.distance_to(b)
		var steps := maxi(1, ceili(leg / 0.5))
		for k in range(1, steps + 1):
			var q2 := a.lerp(b, float(k) / steps)
			var q := map.world_to_cell(Vector3(q2.x, 0.0, q2.y))
			if q == c:
				continue
			var crossed := _gates_crossed(c, q)
			c = q
			if crossed.is_empty():
				continue
			for e in crossed:
				g.ask_open(e)
			if gone + leg * float(k) / steps < length * 0.5:
				# Already in it (the nose is through): it is the one behind now.
				_gate_behind = crossed[0]
				_gate_was = Vector3(q2.x, 0.0, q2.y)
				continue
			_gate_ahead = crossed[0]
			_gate_at = Vector3(q2.x, 0.0, q2.y)
			_gate_behind = crossed[0]
			_gate_was = _gate_at
			_square_to(crossed[0], a)
			return
		gone += leg
		if gone > Gates.CALL_AHEAD:
			return
		a = b


## The gate on edge `e` ahead, coming from `from`: the middle of its opening
## and the way through, for `_gate_line`, if it is one or two sections wide.
func _square_to(e: Vector3i, from: Vector2) -> void:
	var map := Game.map
	var run := map.gate_run(e)
	if run.is_empty() or run.size() > 2:
		_gate_mid = Vector2.INF
		return
	var mid := Vector3.ZERO
	for r in run:
		mid += map.edge_midpoint(r)
	mid /= run.size()
	_gate_mid = Vector2(mid.x, mid.z)
	_gate_n = Vector2(0.0, 1.0) if e.z == 0 else Vector2(1.0, 0.0)
	if (_gate_mid - from).dot(_gate_n) < 0.0:
		_gate_n = -_gate_n


## The shut gate it is making for is close enough that the body can be
## against it. Waiting there is not a fence to plan a way round.
func _shut_ahead(pos: Vector3) -> bool:
	if not gates or _gate_ahead == NO_EDGE or Gates.current == null:
		return false
	if Gates.current.is_open(_gate_ahead):
		return false
	return Vector2(_gate_at.x - pos.x, _gate_at.z - pos.z).length() < length + 2.0


## Rolls up to a shut gate and waits. The same stop as `_fenced`, without
## counting the time that starts a detour.
func _wait_at_gate(pos: Vector3, h0: float, nx: float, nz: float, f: float, dt: float) -> void:
	var turn := wrapf(heading - h0, -PI, PI)
	owner.position.x = lerpf(pos.x, nx, f)
	owner.position.z = lerpf(pos.z, nz, f)
	traveled += speed * dt * f
	heading = wrapf(h0 + turn * f, -PI, PI)
	speed = 0.0
	yaw_rate = 0.0
	waiting_for = GATE


## The speed that stops the nose short of the next gate if it is not open
## yet (INF when there is none, or it is open).
func _gate_cap(pos: Vector3) -> float:
	if _gate_ahead == NO_EDGE or Gates.current == null or Gates.current.is_open(_gate_ahead):
		return INF
	var d := Vector2(_gate_at.x - pos.x, _gate_at.z - pos.z).length() - (length * 0.5 + 1.0)
	return sqrt(2.0 * brake * 0.55 * maxf(d, 0.0))


## The owner at the wheel: the gates within a few meters of the line ahead
## of him, and any the body is in, open as he comes.
func _owner_gates() -> void:
	var g := Gates.current
	if g == null:
		return
	var map := Game.map
	var fwd := Vector2(sin(heading), cos(heading)) * (1.0 if speed >= 0.0 else -1.0)
	var mid := Vector2(owner.position.x, owner.position.z)
	var a := mid - fwd * (length * 0.5 + 1.5)
	var b := mid + fwd * (length * 0.5 + 6.0 + absf(speed))
	var c := map.world_to_cell(Vector3(a.x, 0.0, a.y))
	var steps := ceili(a.distance_to(b) / 0.5)
	for k in range(1, steps + 1):
		var p := a.lerp(b, float(k) / steps)
		var q := map.world_to_cell(Vector3(p.x, 0.0, p.y))
		if q != c:
			for e in _gates_crossed(c, q):
				g.ask_open(e)
			c = q


## Room to roll a length forward (`way` 1) or back (-1).
func _clear(pos: Vector3, way: float) -> bool:
	var d := (length * 0.5 + 1.2) * way
	return not _solid(Game.map.world_to_cell(Vector3(pos.x + sin(heading) * d, 0.0, pos.z + cos(heading) * d)))


func _remaining(route: Array[Vector3], pos: Vector3) -> float:
	var left := 0.0
	var px := pos.x
	var pz := pos.z
	for p: Vector3 in route:
		left += Vector2(p.x - px, p.z - pz).length()
		px = p.x
		pz = p.z
	return left


## The point `want` meters further along the route than we are:
## [point, direction of the route there, the end of that leg].
func _ahead(route: Array[Vector3], pos: Vector3, want: float) -> Array:
	var a := _from
	var b := route[0]
	var ab := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var l := ab.length()
	var s := 0.0
	if l > 0.01:
		s = clampf((Vector3(pos.x - a.x, 0.0, pos.z - a.z)).dot(ab) / l, 0.0, l)
	var i := 0
	var dir := ab / l if l > 0.01 else Vector3(sin(heading), 0.0, cos(heading))
	while s + want > l and i + 1 < route.size():
		want -= l - s
		s = 0.0
		a = b
		i += 1
		b = route[i]
		ab = Vector3(b.x - a.x, 0.0, b.z - a.z)
		l = ab.length()
		if l > 0.01:
			dir = ab / l
	# Past the last point the line carries straight on, so the nose holds
	# its course while we brake to it.
	return [Vector3(a.x, 0.0, a.z) + dir * (s + want), dir, b]


## The middle of the bend the point `at` on our route lies in, if the route
## goes on round it and out along the road (Vector2.INF otherwise: a route
## that ends in the bend or leaves the road there is driven as it always was).
func _bend_at(route: Array[Vector3], at: Vector3) -> Vector2:
	var map := Game.map
	var mid := map.bend_center(map.world_to_cell(at))
	if mid == Vector2.INF:
		return mid
	var inside := map.bend_center(map.world_to_cell(owner.position)) == mid
	for i in mini(route.size(), 16):
		var rc := map.world_to_cell(route[i])
		if map.bend_center(rc) == mid:
			inside = true
		elif inside:
			return mid if map.is_road(rc) else Vector2.INF
	return Vector2.INF


## How far right of the route line our lane is on the leg ending at `b`
## (meters). A road is as wide as the road cells side by side across it: we
## take the middle of its right half, whichever of its cells the route runs
## down. 0 on a single-width road and off the road.
## Whether `n`, the next cell across the road from `prev`, is part of the lane
## ahead: road, not across a fence, still road for the length of a bus (two
## cells) while this road goes on, and not the shoulder whose far side is a
## fence. A stub past a fence, a side street, or the cell a pen fence closes
## off stops the walk, so a bus is not put against that fence (it cannot turn
## there, and creeps). Where the road itself ends, the side cells still count:
## dropping the offset on the last cells put the bus on the fence line.
func _lane_cell(prev: Vector2i, n: Vector2i, forward: Vector2i, outward: Vector2i, goes_on: bool) -> bool:
	var map := Game.map
	if not map.is_road(n) or map.fence_between(prev, n) > 0.0:
		return false
	if map.fence_between(n, n + outward) > 0.0:
		return false
	if not goes_on:
		return true
	return map.is_road(n + forward) and map.is_road(n + forward * 2)


## True when a fence is the edge of the road on `side`, just past the last
## cell counted that way (`n` of them).
func _road_edge_fenced(c: Vector2i, side: Vector2i, n: int) -> bool:
	var edge := c + side * n
	return Game.map.fence_between(edge, edge + side) > 0.0


func _lane_for(b: Vector3, dir: Vector2) -> float:
	var map := Game.map
	var c := map.world_to_cell(b)
	if not map.is_road(c):
		return 0.0
	if absf(dir.x) > 0.35 and absf(dir.y) > 0.35:
		return 0.0   # a diagonal short cut
	var right := Vector2i(-roundi(dir.y), roundi(dir.x))
	# Three cells reaches the far side of a four-cell road from either edge.
	# A side cell counts only when the road continues ahead of it: a cross
	# street, or a lane that ends in a fence (the fourth cell past a pen),
	# is not this road's width. Counting it put the bus in that lane and
	# into the fence. On the last cells of the road the road itself stops,
	# so the side cells are still its width.
	var forward := Vector2i(roundi(dir.x), roundi(dir.y))
	var goes_on := map.is_road(c + forward) and map.is_road(c + forward * 2)
	var r := 0
	while r < 3 and _lane_cell(c + right * r, c + right * (r + 1), forward, right, goes_on):
		r += 1
	var l := 0
	while l < 3 and _lane_cell(c - right * l, c - right * (l + 1), forward, -right, goes_on):
		l += 1
	if r + l == 0:
		return 0.0
	# From the road's middle: half-way to its edge, or far enough out to
	# clear our own twin coming the other way (a bus on a road too narrow for
	# two puts its outer wheels on the verge rather than brush the other).
	# Kept inside the tarmac. A fence on the right is not tarmac the body may
	# hang over: 0.35 m off that line, a long bus yaws into it and creeps the
	# length of the fence (the three-cell pen road, driving that side).
	var middle := float(r - l) * (Game.CELL * 0.5)
	var half := float(l + r + 1) * (Game.CELL * 0.5)
	var want := maxf(half * 0.5, width * 0.5 + 0.2)
	var edge := 0.35
	if _road_edge_fenced(c, right, r):
		edge = 1.05
	var room := half - width * 0.5 - edge
	if room > 0.2:
		want = minf(want, room)
	elif edge > 0.5:
		want = minf(want, maxf(room, 0.0))
	return middle + want


## A requested gear change can precede actual motion. Staff responding to
## a stopped driver's request need the same direction as the traffic scan.
func _looking_back() -> bool:
	if _turn_next < _turn.size():
		return _turn_direction() < 0.0
	return _way_back > 0.0 or reversing


func staff_aside(at: Vector3, room: float, extra: float, far: bool) -> Vector3:
	var fwd := Vector3(sin(heading), 0, cos(heading))
	return _aside(owner, at, -fwd if _looking_back() else fwd, 0.0, room, extra, far)


## Looks for what is in the way ahead: the nearest gap, how fast it is moving
## off, and whether anything is coming the other way.
func _scan(route: Array[Vector3]) -> void:
	var map := Game.map
	var pos := owner.position
	var fwd := Vector2(sin(heading), cos(heading))
	var right := Vector2(-fwd.y, fwd.x)
	var half := width * 0.5
	var reach := 4.0 + speed * speed / brake + length
	_gap = INF
	_gap_speed = 0.0
	_gap_drive = null
	_gap_person = null
	_gap_guest = false
	_oncoming = false
	# A way leg backs up with the nose still pointing forward, so look the way
	# it is moving. Backing up to turn round (not on a way) looks behind only
	# for people.
	var along_way := _looking_back()
	if reversing and not _way_going():
		_people_ahead(pos, -fwd, length * 0.5 + 3.0)
		return
	if along_way:
		fwd = -fwd
		right = -right
	for i in range(all.size() - 1, -1, -1):
		var o := all[i]
		if o == self:
			continue
		if not is_instance_valid(o.owner):
			all.remove_at(i)
			continue
		if not o.owner.visible or (berth != null and o.berth == berth):
			continue
		var op := o.owner.position
		var rel := Vector2(op.x - pos.x, op.z - pos.z)
		var ahead := rel.dot(fwd)
		if ahead <= 0.0 or ahead > 40.0:
			continue
		var side := rel.dot(right)
		var facing := fwd.dot(Vector2(sin(o.heading), cos(o.heading)))
		if facing < -0.4 and absf(o.speed) > 0.5:
			# Coming the other way: make room, but only a head-on stops us.
			if absf(side) < 3.4:
				_oncoming = true
			if absf(side) > half or ahead > 6.0:
				continue
		if ahead > reach + o.length * 0.5 or absf(side) > half + o.width * 0.5 + 0.25:
			continue
		var gap := ahead - (length + o.length) * 0.5
		if gap < _gap:
			_gap = gap
			_gap_speed = maxf(0.0, o.speed * facing)
			_gap_drive = o
	# People on foot, anywhere across its width, along the way it will go:
	# round the bend ahead, in its lane, not straight on over the kerb.
	var line := PackedVector2Array()
	if not along_way and not _way_going() and _rail <= 0.0 and not route.is_empty():
		line = _line_ahead(route, pos, minf(reach, _remaining(route, pos) + length * 0.5))
	_people_ahead(pos, fwd, reach, line)
	if not heeds_animals:
		return
	for dn in Game.dinosaurs:
		if dn == ignore or dn.carried or dn.dead:
			continue
		var rel := Vector2(dn.position.x - pos.x, dn.position.z - pos.z)
		var ahead := rel.dot(fwd)
		if ahead <= 0.0 or ahead > reach + 6.0:
			continue
		var girth := dn.size() * maxf(0.8, float(dn.data.get("bulk", 1.0)))
		if absf(rel.dot(right)) > half + girth:
			continue
		var gap := ahead - length * 0.5 - girth
		if gap < _gap:
			_gap = gap
			_gap_speed = 0.0
			_gap_drive = null
			_gap_person = null
			_gap_guest = false


## Meters each side of its width in which someone on foot counts as in its
## way: a guest is drawn across the path from where he is simulated
## (`Crowd`), and staff and the owner have bodies of their own.
const PERSON_SIDE := 0.4
## Half a person's depth, meters: the gap is to the near side of him.
const PERSON_HALF := 0.3
## Meters behind its nose that someone beside it no longer counts as in its
## way: going on does not reach him (someone waiting at a bus stop beside a
## bus that is leaving), and holding still would not get him out of it.
const PERSON_NOSE := 0.5


## The guest grid cells that could contain a person within `wide` of the
## route. A diagonal can slip between point samples even on its centerline.
## Bound each short segment including the ends. Split a long straight run
## to keep the number of cells proportional to its length. `_person_on`
## checks the exact distance and which end is ahead.
static func _people_cells(line: PackedVector2Array, wide: float) -> PackedInt32Array:
	var n := Game.map.n
	var seen := PackedInt32Array()
	for k in line.size() - 1:
		var a := line[k]
		var b := line[k + 1]
		var parts := maxi(1, ceili(a.distance_to(b) / (3.0 * Game.CELL)))
		var start := a
		for j in range(1, parts + 1):
			var end := b if j == parts else a.lerp(b, float(j) / parts)
			var x0 := maxi(0, floori((minf(start.x, end.x) - wide) / Game.CELL))
			var x1 := mini(n - 1, floori((maxf(start.x, end.x) + wide) / Game.CELL))
			var z0 := maxi(0, floori((minf(start.y, end.y) - wide) / Game.CELL))
			var z1 := mini(n - 1, floori((maxf(start.y, end.y) + wide) / Game.CELL))
			for z in range(z0, z1 + 1):
				for x in range(x0, x1 + 1):
					var ci := z * n + x
					if not seen.has(ci):
						seen.append(ci)
			start = end
	return seen


## The nearest person on foot ahead of its middle, within `reach` meters and
## across its width and `PERSON_SIDE` more: guests where the simulation has
## them, staff on foot and the owner. Along `line` (its middle and points on
## its route ahead, `_line_ahead`) when there is one, else straight on along
## `fwd`. Sets `_gap` (from its bumper), `_gap_person` and `_gap_guest` if he
## is nearer than what `_gap` holds. Every cell the strip touches is looked
## in, not only those under its middle (Matt, 2026-12-15: a guest beside the
## middle line was never seen, and staff and the owner not at all).
func _people_ahead(pos: Vector3, fwd: Vector2, reach: float, line := PackedVector2Array()) -> void:
	var map := Game.map
	if line.size() < 2:
		line = PackedVector2Array([Vector2(pos.x, pos.z), Vector2(pos.x + fwd.x * reach, pos.z + fwd.y * reach)])
	var wide := width * 0.5 + PERSON_SIDE
	var front := length * 0.5 + PERSON_HALF
	for ci in _people_cells(line, wide):
		if map.bridge[ci] & ParkMap.BRIDGE_OVER != 0:
			continue   # they are up on the footbridge over the road
		for who in ParkSim.people_at(ci):
			var v: Visitor = who
			if v.hidden or v.bus_walk:
				continue
			_person_on(v, v.position, line, wide, front, true)
	for w: Node3D in people_on_foot():
		if not overhead(w.position):
			_person_on(w, w.position, line, wide, front, false)
	var pl: Player = Game.player
	if pl != null and pl.exposed() and pl.driving == null and not overhead(pl.position):
		_person_on(pl, pl.position, line, wide, front, false)


## Whether someone at `at` is up on a footbridge over a road (vehicles pass
## under him).
static func overhead(at: Vector3) -> bool:
	var map := Game.map
	var c := map.world_to_cell(at)
	return map.in_bounds(c) and map.bridge[map.idx_v(c)] & ParkMap.BRIDGE_OVER != 0


## `who` at `at` against the strip `wide` meters each side of `line`: how
## far along it he is, if he is ahead of its start, and the gap to him.
func _person_on(who: Object, at: Vector3, line: PackedVector2Array, wide: float, front: float, guest: bool) -> void:
	var p := Vector2(at.x, at.z)
	var lo := line[0]
	var hi := line[line.size() - 1]
	var span := 0.0
	for k in line.size() - 1:
		span += line[k].distance_to(line[k + 1])
	# Nowhere near the strip: most people.
	if p.distance_to(lo) > span + wide and p.distance_to(hi) > span + wide:
		return
	var best := INF
	var along := 0.0
	var behind := false
	var run := 0.0
	for k in line.size() - 1:
		var a := line[k]
		var ab := line[k + 1] - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 < 1e-6 else (p - a).dot(ab) / l2
		var raw := t
		t = clampf(t, 0.0, 1.0)
		var d2 := p.distance_squared_to(a + ab * t)
		if d2 < best:
			best = d2
			along = run + sqrt(l2) * t
			behind = k == 0 and raw <= 0.0
		run += sqrt(l2)
	if behind or best > wide * wide or along < front - PERSON_HALF - PERSON_NOSE:
		return
	var gap := along - front
	# During a pass the other vehicle no longer limits speed. It must
	# not hide somebody farther along the lane who still needs room.
	if gap < _gap or (_gap_drive != null and _pass > 0.0):
		_gap = gap
		_gap_speed = 0.0
		_gap_drive = null
		_gap_person = weakref(who)
		_gap_guest = guest


## Its middle, then points `LINE_STEP` meters apart along its route ahead,
## moved over into its lane, out to `reach` meters: the way its body will go
## (`_people_ahead`).
const LINE_STEP := 1.5

func _line_ahead(route: Array[Vector3], pos: Vector3, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(pos.x, pos.z)])
	var d := LINE_STEP
	while true:
		var a := _ahead(route, pos, minf(d, reach))
		var q: Vector3 = a[0]
		var dir: Vector3 = a[1]
		out.append(Vector2(q.x - dir.z * lane, q.z + dir.x * lane))
		if d >= reach:
			break
		d += LINE_STEP
	return out


## Staff on foot to look out for (`Staff.walkers()` and the cleaners), those
## out of doors: one list a tick for every vehicle.
static var _walkers: Array[Node3D] = []
static var _walkers_tick := -1

static func people_on_foot() -> Array[Node3D]:
	if _walkers_tick == Sim.tick:
		return _walkers
	_walkers_tick = Sim.tick
	_walkers.clear()
	if Game.staff == null:
		return _walkers
	var every: Array = Game.staff.walkers()
	every.append_array(Game.staff.cleaners)
	for x: Variant in every:
		var w := Game.live(x) as StaffWalker
		if w != null and w.on_foot():
			_walkers.append(w)
	return _walkers


## Moving vehicles as boxes, one list a tick, for people on foot to keep out
## of (`in_the_way`): [middle, forward, meters ahead, meters behind, half
## width] each.
static var _boxes: Array = []
static var _boxes_tick := -1
## Meters round a moving vehicle that someone on foot keeps clear of, and
## seconds of its speed more ahead of it.
const KEEP_CLEAR := 0.4
const KEEP_AHEAD := 0.6

## Whether `at` is in the way of a moving vehicle: inside its body, a little
## round it or just ahead of it. Staff on foot wait at the curb rather than
## step there (`StaffWalker._walk`; Matt, 2026-12-15: "Vehicles are still
## able to drive through people": they walked into its flank, where a
## vehicle does not look). Vehicles standing still, a vehicle held up by
## him included, are not in the way.
static func in_the_way(at: Vector3) -> bool:
	if _boxes_tick != Sim.tick:
		_boxes_tick = Sim.tick
		_boxes.clear()
		for d in all:
			if is_instance_valid(d.owner) and d.owner.visible and absf(d.speed) > 0.3:
				var p := d.owner.position
				_boxes.append([Vector2(p.x, p.z), Vector2(sin(d.heading), cos(d.heading)),
					d.length * 0.5 + KEEP_CLEAR + maxf(0.0, d.speed) * KEEP_AHEAD,
					d.length * 0.5 + KEEP_CLEAR + maxf(0.0, -d.speed) * KEEP_AHEAD,
					d.width * 0.5 + KEEP_CLEAR])
	for b: Array in _boxes:
		var rel := Vector2(at.x, at.z) - (b[0] as Vector2)
		var fwd: Vector2 = b[1]
		var u := rel.dot(fwd)
		if u < float(b[2]) and u > -float(b[3]) and absf(rel.dot(Vector2(-fwd.y, fwd.x))) < float(b[4]):
			return true
	return false


## The person it is held up by just now (`_gap_person`), or null.
func blocker() -> Object:
	if _gap_person == null:
		return null
	return _gap_person.get_ref()


## Meters guests are drawn clear of a vehicle's body (`part_guests`), beyond
## its flanks and bumpers.
const PART_SIDE := 0.35
const PART_END := 0.5
## Seconds of its speed further ahead that guests are drawn aside.
const PART_AHEAD := 0.5


## Guests whose drawn place would be in a vehicle's body step out of it to
## the nearer side, in the drawing only, as guests ease apart from each other
## (`push_to`; the guest kernel's `index` sets it a tick and this adds to it
## after). The simulation keeps them where they were: a vehicle stops for
## them (`_people_ahead`) and only edges past (`_creep`) once they have
## stood in its way a while, and they are drawn out of its way as it comes.
## Not one walking to a bus door (`bus_walk`), nor one at an exact place in a
## queue (the guest kernel ignores the push there).
static func part_guests() -> void:
	var map := Game.map
	if map == null:
		return
	for d in all:
		if not is_instance_valid(d.owner) or not d.owner.visible:
			continue
		var p := d.owner.position
		var fwd := Vector2(sin(d.heading), cos(d.heading))
		var right := Vector2(-fwd.y, fwd.x)
		var hl := d.length * 0.5 + BUMPER + PART_END
		# Further ahead the faster it goes: a guest is drawn aside before it
		# reaches him, not as it does (the drawing eases over a third of a second).
		var ahead := hl + maxf(0.0, d.speed) * PART_AHEAD
		var behind := hl + maxf(0.0, -d.speed) * PART_AHEAD
		var hw := d.width * 0.5 + PART_SIDE
		var r := maxf(ahead, behind) + 1.0
		var c0 := map.world_to_cell(Vector3(p.x - r, 0.0, p.z - r))
		var c1 := map.world_to_cell(Vector3(p.x + r, 0.0, p.z + r))
		for cz in range(maxi(c0.y, 0), mini(c1.y, map.n - 1) + 1):
			for cx in range(maxi(c0.x, 0), mini(c1.x, map.n - 1) + 1):
				var ci := cz * map.n + cx
				if map.bridge[ci] & ParkMap.BRIDGE_OVER != 0:
					continue
				for who in ParkSim.people_at(ci):
					var v: Visitor = who
					if v.hidden or v.bus_walk:
						continue
					var place := v._place
					var push := v.push_to
					var rel := Vector2(v.position.x + place.x + push.x - p.x, v.position.z + place.y + push.y - p.z)
					var u := rel.dot(fwd)
					var side := rel.dot(right)
					if u >= ahead or u <= -behind or absf(side) >= hw:
						continue
					var way := signf(side)
					if way == 0.0:
						way = 1.0 if v.get_instance_id() & 1 == 0 else -1.0
					v.push_to = push + right * (way * hw - side)


## Where something at `at` steps to get off moving vehicle `v`'s line: to the
## side it is on, clear of the vehicle's width and `girth` more. Goats, pigs
## and dinosaurs alike (Matt, 2026-12-13: dinosaurs stepped straight away
## from a vehicle, which could send one ahead of it down the road), and staff
## on foot (`StaffWalker.make_way`, with less `room` and `extra`: a person
## steps just clear of it).
## `far`: to the other side instead, for when the near one has no room.
## Vector3.INF when it need not move: the vehicle is past it, or it is
## already off the line.
static func aside(v: Node3D, at: Vector3, girth := 0.0, room := 4.0, extra := 2.0, far := false) -> Vector3:
	var fwd := v.global_transform.basis.z.normalized()
	fwd.y = 0.0
	return _aside(v, at, fwd, girth, room, extra, far)


static func _aside(v: Node3D, at: Vector3, fwd: Vector3, girth: float, room: float, extra: float, far: bool) -> Vector3:
	var off := Vector3(at.x - v.position.x, 0, at.z - v.position.z)
	var side := Vector3(fwd.z, 0, -fwd.x)
	if side.dot(off) < 0.0:
		side = -side
	if fwd.dot(off) < -2.0:
		return Vector3.INF          # it is past
	var d: Drive = v.get("drive")
	var clear := (d.width * 0.5 if d != null else 1.0) + room + girth
	var s := absf(side.dot(off))
	if s > clear:
		return Vector3.INF          # already off its line
	if far:
		return at - side * (clear + s + extra)
	return at + side * (clear - s + extra)
