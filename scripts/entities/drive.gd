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
## Lanes: on a road two or more cells wide (the Road tool lays three) it
## keeps to the right half (`_lane_for`); on a single-width road it stays in the middle and pulls onto
## the verge when something comes the other way.
##
## What is in the way (`_scan`, a few times a second): other vehicles ahead
## in its corridor (it follows at their speed, or waits and then goes round a
## parked one), guests on foot and dinosaurs (it stops, then edges past if
## they do not move).
##
## If the arc would take it into water or a building, or it makes no headway,
## it falls back to following the route line exactly for a few seconds
## (`_rail`), so a vehicle always arrives.
##
## Fences (Matt, 2026-12-13: "Bus can drive through fences", then "No
## vehicles driving through fences anymore"): no vehicle crosses a fence but
## through a gate, and a bus not even there (`gates` false). Routes keep to
## that (`ParkMap.vehicle_route`), an arc that would take its middle over a
## fence falls back to the route line as for a wall, and a route that runs
## into a fence put up since is planned again or, with no way round, ends
## there. A gate is called open as the route comes within `Gates.CALL_AHEAD`
## of it and kept open while the body is in it (`_call_gates`); a vehicle
## stops short of one that is not open yet and waits (`_gate_cap`). With the
## owner at the wheel it stops at a fence or a gate still shut: neither its
## middle nor its nose, tail or corners go over one (`_fence_hits`), and the
## gates ahead of him open as he comes.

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


## After a teleport: stands still, and the next route starts from here.
func halt() -> void:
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
## where it points and stops at water and buildings), but no lanes and no
## looking out, except that it will not run a guest down.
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
		# Somebody on foot just ahead: it stops (back up to go round).
		var d := length * 0.5 + 0.8 + speed * 0.5
		var ahead := map.world_to_cell(Vector3(owner.position.x + sin(heading) * d, 0.0, owner.position.z + cos(heading) * d))
		if ahead != here and map.in_bounds(ahead) and not ParkSim.people_at(map.idx_v(ahead)).is_empty():
			speed = move_toward(speed, 0.0, brake * 2.5 * dt)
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
	owner.position.x += fwd.x * step
	owner.position.z += fwd.y * step
	traveled += step
	return done


## Parking nose first in a garage bay (Garage): drives in and stops with its
## middle on `at`, pointing `face`, the doors `door` meters before `at`. It
## plans the way onto the bay's line, its nose just out of the doors and
## pointing in: the shortest of the four turn-straight-turn ways a car can go
## (Dubins), on the widest turn that fits, kept off buildings, water and
## fences (`_dock_plan`), then follows it and drives straight in. With no way
## that fits from where it is, it backs up a little at a time and looks again,
## as a driver shuffles into a tight space. If that finds none either, it is
## eased in along the line from out in front (the old way, `_on_rails`), so
## it always gets in. True once in. Call `undock` before the next route.
## How much wider than its tightest turn it turns into a bay, widest first.
const DOCK_TURNS: Array[float] = [1.6, 1.3, 1.08]
## Its way in is no longer than this many times the straight line plus
## `DOCK_LOOP` meters (no circling round in front of the doors), or it backs up
## and looks again.
const DOCK_LONGEST := 1.5
const DOCK_LOOP := 6.0
## How far it backs up looking for a way in before it gives up (meters).
const DOCK_BACK := 6.0
var _dock_rail: Array[Vector3] = []
var _dock_backed := 0.0   # meters backed up looking for a way in
var _dock_next := 0.0     # backs this much further before it looks again
var _dock_eased := false


func dock(at: Vector3, face: float, door: float, dt: float, top: float) -> bool:
	var steps := maxi(1, ceili(dt / STEP - 0.01))
	for k in steps:
		if _dock_step(at, face, door, dt / steps, top):
			return true
	return false


func undock() -> void:
	_dock_rail.clear()
	_dock_backed = 0.0
	_dock_next = 0.0
	_dock_eased = false
	_known = 0


func _dock_step(at: Vector3, face: float, door: float, dt: float, top: float) -> bool:
	_known = 0
	waiting_for = NONE
	var line := Vector3(sin(face), 0.0, cos(face))
	if _dock_rail.is_empty():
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
			var way := _dock_plan(at, face, door)
			if not way.is_empty():
				_dock_rail = way
				_from = owner.position
			elif _dock_backed >= DOCK_BACK:
				_dock_eased = true
				_dock_rail = [at - line * maxf(s, length * 0.5 + door + 0.5), at] as Array[Vector3]
				_from = owner.position
			else:
				_dock_next = 0.5
	if not _dock_rail.is_empty():
		reversing = false
		# Others in the way (in its own garage none are looked for: Drive.berth).
		_scan_in -= dt
		if _scan_in <= 0.0:
			_scan_in += 0.1
			_scan(_dock_rail)
		var cap := minf(top, 2.4)
		if _gap < INF:
			cap = minf(cap, maxf(0.0, _gap_speed + sqrt(2.0 * brake * 0.6 * maxf(0.0, _gap - 1.0))))
			if cap < 0.3:
				waiting_for = VEHICLE if _gap_drive != null else PERSON
				speed = move_toward(speed, 0.0, brake * dt)
				return false
		if _on_rails(_dock_rail, dt, cap):
			heading = face
			speed = 0.0
			return true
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


## The way into the bay from where it stands (points along it, ending in the
## bay), or none.
func _dock_plan(at: Vector3, face: float, door: float) -> Array[Vector3]:
	var line := Vector3(sin(face), 0.0, cos(face))
	var entry := at - line * (length * 0.5 + door + 0.3)
	var tight := wheelbase / tan(lock)
	var start := owner.position
	for k in DOCK_TURNS:
		var r := tight * k
		var best: Array[Vector3] = []
		var best_len := start.distance_to(entry) * DOCK_LONGEST + DOCK_LOOP
		for word in ["LSL", "RSR", "LSR", "RSL"]:
			var segs := _dubins(word, start, heading, entry, face, r)
			if segs.is_empty():
				continue
			var total := (segs[0] + segs[1] + segs[2]) * r
			if total >= best_len:
				continue
			var pts := _dubins_points(word, segs, start, heading, r)
			if pts.is_empty() or not _dock_clear(pts):
				continue
			best = pts
			best_len = total
		if not best.is_empty():
			best.append(entry)
			best.append(at)
			return best
	return [] as Array[Vector3]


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


## Whether a way to the doors keeps its middle off buildings (the garage's
## too), water and fences.
func _dock_clear(pts: Array[Vector3]) -> bool:
	var map := Game.map
	var was := map.world_to_cell(owner.position)
	for p in pts:
		var c := map.world_to_cell(p)
		if c == was:
			continue
		if not map.in_bounds(c) or _solid(c) or (berth != null and map.building_at(c) == berth) or (fences and map.vehicle_fenced(was, c, gates)):
			return false
		was = c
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
		# A new route: its first leg starts where we are.
		_from = owner.position
		_best = INF
		_stall = 0.0
	_last = route[n - 1]
	# A look round ten times a game-second, not all vehicles in the same frame.
	_scan_in -= dt
	if _scan_in <= 0.0:
		_scan_in += 0.1
		_call_gates(route)
		_scan(route)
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
		if not passed:
			break
		_from = p
		route.pop_front()
	if route.is_empty():
		return true
	var c0 := map.world_to_cell(pos)
	var on_road := map.is_road(c0)
	var vmax := top if on_road or offroad_factor >= 1.0 else top * offroad_factor
	var remain := _remaining(route, pos)
	if remain < _best - 0.3:
		_best = remain
		_stall = 0.0
	elif held <= 0.0 and _gate_cap(pos) > 0.5:
		_stall += dt
		if _stall > 4.0:
			_stall = 0.0
			_best = remain
			_rail = 3.0
	if _rail > 0.0:
		_rail -= dt
		return _on_rails(route, dt, minf(minf(vmax, 5.0), _gate_cap(pos)))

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
		want_lane = maxf(Game.CELL * 0.75, width * 0.5 + 0.2) - (2.4 if _pass > 0.0 else 0.0)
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
	var to := Vector2(tx - pos.x, tz - pos.z)
	var ld := maxf(to.length(), 0.5)
	var err := wrapf(atan2(to.x, to.y) - heading, -PI, PI)

	# Facing the wrong way and standing: back up with the wheels turned.
	if _reverse > 0.0:
		_reverse -= dt
		if absf(err) < 0.9 or not _clear(pos, -1.0):
			_reverse = 0.0
	elif absf(err) > 2.1 and absf(speed) < 1.0 and _clear(pos, -1.0):
		_reverse = 3.0
	reversing = _reverse > 0.0
	var want_steer := clampf(atan2(2.0 * wheelbase * sin(err), ld), -lock, lock)
	if reversing:
		want_steer = -signf(err) * lock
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
	if _gap < INF and not (_gap_drive != null and _pass > 0.0):
		var safe := _gap_speed + sqrt(2.0 * brake * 0.6 * maxf(0.0, _gap - 1.2))
		if _gap_drive == null and _creep > 0.0:
			safe = maxf(safe, 1.2)   # they are not moving: edge past
		if safe < want:
			want = safe
			blocked = safe < 0.5
	if blocked and absf(speed) < 0.4:
		held += dt
		if _gap_drive != null and held > 1.0 and remain < 9.0 and absf(_gap_drive.speed) < 0.3:
			# Someone is parked where we were going: this is near enough.
			route.clear()
			return true
		waiting_for = VEHICLE if _gap_drive != null else PERSON
		if _gap_drive != null:
			# A parked or working vehicle: go round it. Two that wait for each
			# other: the one made first goes, the other follows.
			var o := _gap_drive
			var first := o.held <= 0.0 or owner.get_instance_id() < o.owner.get_instance_id()
			if held > (1.5 if first else 6.0):
				_pass = 5.0
				held = 0.0
		elif held > 4.0:
			_creep = 4.0
			held = 0.0
	else:
		held = maxf(0.0, held - dt * 2.0)
	if reversing:
		want = -2.5
	speed = move_toward(speed, want, (accel if absf(want) > absf(speed) else brake) * dt)

	yaw_rate = speed * tan(steer) / wheelbase
	heading = wrapf(heading + yaw_rate * dt, -PI, PI)
	var nx := pos.x + sin(heading) * speed * dt
	var nz := pos.z + cos(heading) * speed * dt
	var c1 := map.world_to_cell(Vector3(nx, 0.0, nz))
	if c1 != c0 and ((_solid(c1) and not _solid(c0)) or (fences and map.vehicle_fenced(c0, c1, gates))):
		# The arc would put us in a lake or through a wall or a fence: keep to the line.
		_rail = 2.5
		speed = minf(speed, 2.0)
		return false
	owner.position.x = nx
	owner.position.z = nz
	traveled += speed * dt
	return false


func _roll(dt: float) -> void:
	var map := Game.map
	var pos := owner.position
	var nx := pos.x + sin(heading) * speed * dt
	var nz := pos.z + cos(heading) * speed * dt
	var c1 := map.world_to_cell(Vector3(nx, 0.0, nz))
	if c1 != map.world_to_cell(pos) and _solid(c1):
		speed = 0.0
		return
	if fences:
		# Up against a fence, or a gate still shut: it stops there, as it does
		# at a wall. A vehicle left across one (an old save) may still back off it.
		var was := wrapf(heading - yaw_rate * dt, -PI, PI)
		var hits := _fence_hits(nx, nz, heading)
		if _line_fenced(Vector2(pos.x, pos.z), Vector2(nx, nz), true) or (hits > 0 and hits > _fence_hits(pos.x, pos.z, was)):
			heading = was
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
		if dist > 0.05:
			var diff := wrapf(atan2(to.x, to.z) - heading, -PI, PI)
			var turn := clampf(diff, -3.5 * dt - turned, 3.5 * dt - turned)
			turned += absf(turn)
			heading = wrapf(heading + turn, -PI, PI)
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
			return
		gone += leg
		if gone > Gates.CALL_AHEAD:
			return
		a = b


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


## How many of the six lines from the car's middle (at x, z, facing `h`) to
## its nose and tail, middle and corners, cross a fence or a gate not open:
## 0 when none of it is over one. The ends reach a little past the body, so
## the bumper stops short of the rails.
func _fence_hits(x: float, z: float, h: float) -> int:
	var fwd := Vector2(sin(h), cos(h))
	var right := Vector2(-fwd.y, fwd.x)
	var mid := Vector2(x, z)
	var half_l := length * 0.5 + 0.3
	var half_w := width * 0.5 - 0.15
	var hits := 0
	for end: float in [half_l, -half_l]:
		for side: float in [-half_w, 0.0, half_w]:
			if _line_fenced(mid, mid + fwd * end + right * side, true):
				hits += 1
	return hits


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
func _lane_for(b: Vector3, dir: Vector2) -> float:
	var map := Game.map
	var c := map.world_to_cell(b)
	if not map.is_road(c):
		return 0.0
	if absf(dir.x) > 0.35 and absf(dir.y) > 0.35:
		return 0.0   # a diagonal short cut
	var right := Vector2i(-roundi(dir.y), roundi(dir.x))
	var r := 0
	while r < 2 and map.is_road(c + right * (r + 1)):
		r += 1
	var l := 0
	while l < 2 and map.is_road(c - right * (l + 1)):
		l += 1
	if r + l == 0:
		return 0.0
	# From the road's middle: half-way to its edge, or far enough out to
	# clear our own twin coming the other way (a bus on a road too narrow for
	# two puts its outer wheels on the verge rather than brush the other).
	var middle := float(r - l) * (Game.CELL * 0.5)
	var half := float(l + r + 1) * (Game.CELL * 0.5)
	return middle + maxf(half * 0.5, width * 0.5 + 0.2)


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
	_oncoming = false
	if reversing:
		return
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
	# People on foot: the path cells our nose is about to cross.
	var d := length * 0.5
	var seen := -1
	while d < reach:
		var q := Vector3(pos.x + fwd.x * d, 0.0, pos.z + fwd.y * d)
		var c := map.world_to_cell(q)
		d += 1.5
		if not map.in_bounds(c):
			break
		var ci := map.idx_v(c)
		if ci == seen:
			continue
		seen = ci
		if map.bridge[ci] & ParkMap.BRIDGE_OVER != 0:
			continue   # they are up on the footbridge over the road
		for who in ParkSim.people_at(ci):
			if not is_instance_valid(who):
				continue
			var v: Visitor = who
			if v.hidden:
				continue
			var rel := Vector2(v.position.x - pos.x, v.position.z - pos.z)
			var ahead := rel.dot(fwd)
			if ahead <= 0.0 or absf(rel.dot(right)) > half + 0.4:
				continue
			var gap := ahead - length * 0.5
			if gap < _gap:
				_gap = gap
				_gap_speed = 0.0
				_gap_drive = null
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


## Where something at `at` steps to get off moving vehicle `v`'s line: to the
## side it is on, clear of the vehicle's width and `girth` more. Goats, pigs
## and dinosaurs alike (Matt, 2026-12-13: dinosaurs stepped straight away
## from a vehicle, which could send one ahead of it down the road).
## Vector3.INF when it need not move: the vehicle is past it, or it is
## already off the line.
static func aside(v: Node3D, at: Vector3, girth := 0.0) -> Vector3:
	var off := Vector3(at.x - v.position.x, 0, at.z - v.position.z)
	var fwd := v.global_transform.basis.z.normalized()
	fwd.y = 0.0
	var side := Vector3(fwd.z, 0, -fwd.x)
	if side.dot(off) < 0.0:
		side = -side
	if fwd.dot(off) < -2.0:
		return Vector3.INF          # it is past
	var d: Drive = v.get("drive")
	var clear := (d.width * 0.5 + 4.0 if d != null else 5.0) + girth
	if absf(side.dot(off)) > clear:
		return Vector3.INF          # already off its line
	return at + side * (clear - absf(side.dot(off)) + 2.0)
