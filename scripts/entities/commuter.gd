class_name Commuter
extends StaffWalker
## An employee off duty (see Shifts): on his way in to relieve the one at work,
## on his way back to where he sleeps, or out in the park on his own time
## (a meal, a drink, the shops, a decoration, a stroll). Drawing and a few
## dollars at the venues only: the work is done by the one on duty.
##
## On foot he keeps to the paths like the rest of the staff (`route_to`), and
## a long way goes by the park bus where one runs (Matt, 2026-12-13:
## "Employees should stay on paths and take buses to their shifts instead of
## walking on roads and grass"). As a guest would (`Visitor._plan_bus`), he
## weighs the walk against the walks to and from the stops, the wait and the
## ride (`_plan_bus`), walks to the stop, waits beside it, walks to the bus's
## door and rides with the guests (drawn in his seat, `Vehicle.staff_riders`),
## and walks on from the stop nearest where he is going. Only where no path
## and no bus joins the two ends does he cross open ground (`crossed`).

const WALK := 1.8
## A walk longer than this many cells sends him to the bus (a guest's, `Visitor.BUS_WALK`).
const BUS_WALK := 60
## The furthest he walks to or from a stop (cells; a guest walks 30).
const STOP_WALK := 40
## Game-seconds at a stop before he walks instead, and aboard before he gets
## off wherever the doors next open (as a guest).
const BUS_PATIENCE := 120.0
const BUS_RIDE_PATIENCE := 300.0

enum Go { TO_WORK, TO_BED, OUTING, AT_OUTING }
## His part of a trip by bus (NONE: on foot).
enum Ride { NONE, TO_STOP, WAIT, BOARDING, ABOARD, ALIGHT }

var go := Go.TO_BED
var ride := Ride.NONE
## What he does, for his name and the inspector ("Cleaner", "Ranger"...).
var job := ""
## TO_WORK: the employee he relieves (a walker, a Cleaner, a Vehicle or a cart).
var worker: Node3D = null
## Where he sleeps: an Employee Lodge or a Resort Hotel, null for the mainland.
var bed: Building = null
var bed_cell := ParkMap.NO_CELL
## OUTING / AT_OUTING: where he is going on his own time (null: a stroll).
var venue: Building = null
var stroll_cell := ParkMap.NO_CELL
var stay := 0.0
var _retarget := 0.0
var _routed := false
## The trip by bus: {"from": stop, "to": stop} (Buildings, read with `Game.live`).
var _trip := {}
## The bus he is getting on, riding or has just left (read with `Game.live`).
var _on: Object = null
## Game-seconds waiting at the stop or aboard; while getting off, until he steps down.
var _ride_t := 0.0
## Where he steps down from the bus.
var _alight_at := Vector3.ZERO
## This way is walked: he gave up waiting, or has ridden already.
var _no_bus := false


func setup(person: NpcProfile, what: String, at: Vector3, sleeps: Building, sleep_cell: Vector2i) -> void:
	job = what
	_make_body(person)
	display_name = "%s %s" % [what, person.first_name]
	position = at
	position.y = Game.map.ground_y(at.x, at.z)
	bed = sleeps
	bed_cell = sleep_cell
	home = sleeps


## Where he lives, for the inspector.
func lives() -> String:
	return "Lives at the %s" % bed.display_name() if is_instance_valid(bed) else "Comes over from the mainland"


## Off to work: walks (or rides) to `w` (or to its building's door, for a vehicle).
func relieve(w: Node3D) -> void:
	worker = w
	go = Go.TO_WORK
	_retarget = 0.0
	_new_leg()


func head_home() -> void:
	go = Go.TO_BED
	worker = null
	venue = null
	_new_leg()


func go_out(b: Building, c: Vector2i) -> void:
	go = Go.OUTING
	venue = b
	stroll_cell = c
	_new_leg()


## A new way to go. On his way to a stop or waiting at it he leaves it; on
## the bus he rides on to his stop and plans the rest from there.
func _new_leg() -> void:
	_routed = false
	_no_bus = false
	if ride == Ride.TO_STOP or ride == Ride.WAIT:
		_end_ride()
	if ride == Ride.NONE:
		visible = true


func _may_cross() -> bool:
	return true


## Once a tick (Shifts, with everyone on foot: docs/perf/tick-rest.md). What
## he is doing is put into words when it changes, not every tick.
func sim_tick(dt: float) -> void:
	if ride != Ride.NONE:
		_ride_tick(dt)
		if ride != Ride.NONE:
			return
	match go:
		Go.TO_WORK:
			if not is_instance_valid(worker):
				head_home()
				return
			if not _routed:
				_routed = true
				_retarget = 2.0
				status = _purpose()
				var to := Shifts.meet_cell(worker)
				if to == ParkMap.NO_CELL or not _plan_trip(to):
					_route.clear()
				if ride != Ride.NONE:
					return
			_retarget -= dt
			if _retarget <= 0.0:
				_retarget = 2.0
				status = _purpose()
				var c := Shifts.meet_cell(worker)
				if c != ParkMap.NO_CELL and cell() != c and (_route.is_empty() or _off_goal(c)):
					if not route_to(c):
						_route.clear()
			_walk(dt, WALK)
		Go.TO_BED:
			if not _routed:
				_routed = true
				status = _purpose()
				if bed_cell == ParkMap.NO_CELL or not _plan_trip(bed_cell):
					_route.clear()
				if ride != Ride.NONE:
					return
			if _walk(dt, WALK):
				_gone()
		Go.OUTING:
			if venue != null and not is_instance_valid(venue):
				head_home()
				return
			if not _routed:
				_routed = true
				var c := stroll_cell
				if venue != null:
					c = Shifts.door(venue)
				status = _purpose()
				if c == ParkMap.NO_CELL or not _plan_trip(c):
					head_home()
					return
				if ride != Ride.NONE:
					return
			if _walk(dt, WALK):
				_arrive()
		Go.AT_OUTING:
			stay -= dt
			if stay <= 0.0:
				head_home()


## What he is on his way to do, for the inspector.
func _purpose() -> String:
	match go:
		Go.TO_WORK:
			return "On his way in to take over from %s" % Shifts.name_of(worker) if is_instance_valid(worker) else "On his way in"
		Go.TO_BED:
			return "Off duty, on his way back to %s" % ("the boat for the mainland" if not is_instance_valid(bed) else "the %s" % bed.display_name())
		Go.OUTING:
			if venue != null and is_instance_valid(venue):
				return "Off duty, on his way to the %s" % venue.display_name()
			return "Off duty, taking a walk around the park"
	return status


## Whether the one he is to relieve, now at cell `c`, has gone too far from
## where his route ends for it to do: far off a few cells make no difference
## (an eighth of the cells still to walk), close by every cell does. A way
## over open ground takes about a millisecond to find, and before 2026-12-12
## everyone on his way in found his again every two seconds.
func _off_goal(c: Vector2i) -> bool:
	return maxi(absi(c.x - _goal.x), absi(c.y - _goal.y)) > _route.size() / 8


## At the venue: inside for a meal (out of sight), at the counter or looking
## about otherwise; pays the posted price like anyone.
func _arrive() -> void:
	go = Go.AT_OUTING
	if venue == null or not is_instance_valid(venue):
		stay = Game.staff.rng.randf_range(10.0, 20.0)
		status = "Off duty, watching the park go by"
		return
	var serves := String(venue.data.get("serves", ""))
	stay = float(Shifts.STAYS.get(serves, 16.0)) * Game.staff.rng.randf_range(0.8, 1.3)
	if venue.broken:
		stay = 2.0
		return
	if Visitor.SPEND_CATEGORIES.has(serves) and serves != "room" and venue.price > 0:
		venue.revenue += venue.price
		venue.income_today += venue.price
		venue.customers += 1
		Game.earn(venue.price, String(Visitor.SPEND_CATEGORIES[serves]))
	if Interior.has_room(venue) and serves in ["meal", "souvenir", "museum"]:
		visible = false
	status = "Off duty, at the %s" % venue.display_name()
	var to := venue.position - position
	rotation.y = atan2(to.x, to.z)


func _gone() -> void:
	if Game.staff != null and Game.staff.shifts != null:
		Game.staff.shifts.dropped(self)
	if Game.selected == self:
		Game.select(null)
	queue_free()


# --- By bus -------------------------------------------------------------------

## Plans the way to `c`: on foot along the paths, or by bus when that saves a
## long walk, or when only open ground would get him there on foot. The route
## then leads to the stop.
func _plan_trip(c: Vector2i) -> bool:
	_trip = {}
	var walked := route_to(c)
	var st := Game.staff
	if _no_bus or st == null or st.bus_route.size() < 2:
		return walked
	var walk_len := _route.size() if walked and not crossed else -1
	if walk_len >= 0 and walk_len <= BUS_WALK:
		return true
	var plan := _plan_bus(c, walk_len)
	if plan.is_empty():
		return walked
	var from: Building = plan["from"]
	var stand := st.stop_walk_cell(from)
	if not route_to(stand):
		return walked and route_to(c)
	# He waits beside the stop, a little apart from anyone else there.
	var a := st.rng.randf() * TAU
	var at := Game.map.cell_center(stand) + Vector3(sin(a), 0.0, cos(a)) * 0.6
	at.y = Game.map.ground_y(at.x, at.z)
	_route.append(at)
	_trip = plan
	ride = Ride.TO_STOP
	status = _purpose() + ": walking to the bus stop"
	return true


## The best pair of stops for a trip to `goal`, if the bus beats walking
## `walk_len` cells (-1: not on the paths at all); {} if none will do. As a
## guest reckons it (`Visitor._plan_bus`), in cells of walking: the walks to
## and from the three stops nearest each end, the wait for the next bus (longer
## behind a queue it can't take) and the ride round the loop in its order.
func _plan_bus(goal: Vector2i, walk_len: int) -> Dictionary:
	var map := Game.map
	var st := Game.staff
	var route: Array[Building] = []
	for x: Variant in st.bus_route:
		var b := Game.live(x) as Building
		if b != null and st.stop_walk_cell(b) != ParkMap.NO_CELL:
			route.append(b)
	if route.size() < 2:
		return {}
	var start := cell()
	if not map.staff_graph.has_point(map.idx_v(start)):
		start = path_near(start)
	var end := goal
	if not map.staff_graph.has_point(map.idx_v(end)):
		end = path_near(end)
	if start == ParkMap.NO_CELL or end == ParkMap.NO_CELL:
		return {}
	var froms := _stops_near(route, start, true)
	var tos := _stops_near(route, end, false)
	if froms.is_empty() or tos.is_empty():
		return {}
	var legs: Array[float] = []
	var loop := 0.0
	for i in route.size():
		var p := Vector2(st.stop_walk_cell(route[i]))
		var q := Vector2(st.stop_walk_cell(route[(i + 1) % route.size()]))
		legs.append(p.distance_to(q) * Visitor.BUS_CELL + Visitor.BUS_STOP_COST)
		loop += legs[-1]
	var buses := 0
	for v in st.vehicles:
		if v.kind == "bus":
			buses += 1
	if buses == 0:
		return {}
	var headway := loop / float(buses)
	var best := {}
	var best_cost := INF
	for k in froms.size():
		var from: Building = froms[k][0]
		var queued := 1
		for x: Variant in from.queue:
			var q := Game.live(x) as Visitor
			if q != null:
				queued += q.party_size()
		var wait := headway * (0.5 + floorf(float(queued) / Vehicle.BUS_ROOM))
		var i0 := route.find(from)
		for m in tos.size():
			var to: Building = tos[m][0]
			if to == from:
				continue
			var ride_cost := 0.0
			var i := i0
			while route[i] != to:
				ride_cost += legs[i]
				i = (i + 1) % route.size()
			var cost := float(froms[k][1]) + float(tos[m][1]) + wait + ride_cost
			if cost < best_cost:
				best_cost = cost
				best = {"from": from, "to": to}
	if best.is_empty() or (walk_len >= 0 and best_cost >= walk_len * 1.05):
		return {}
	return best


## The three stops nearest `at` as the crow flies that are at most
## `STOP_WALK` cells along the paths from it (to it, if not `out`), each with
## that walk: [[stop, cells], ...].
func _stops_near(route: Array[Building], at: Vector2i, out: bool) -> Array:
	var st := Game.staff
	var by: Array = []
	for b in route:
		by.append([Vector2(st.stop_walk_cell(b)).distance_squared_to(Vector2(at)), b])
	by.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var g := Game.map.staff_graph
	var found: Array = []
	for k in mini(3, by.size()):
		var b: Building = by[k][1]
		var s := st.stop_walk_cell(b)
		var ia := Game.map.idx_v(at if out else s)
		var ib := Game.map.idx_v(s if out else at)
		if not g.has_point(ia) or not g.has_point(ib):
			continue
		var n := 0 if ia == ib else g.get_id_path(ia, ib).size()
		if (n > 0 or ia == ib) and n <= STOP_WALK:
			found.append([b, n])
	return found


## His part of the trip by bus, once a tick.
func _ride_tick(dt: float) -> void:
	var st := Game.staff
	match ride:
		Ride.TO_STOP, Ride.WAIT:
			var from := _stop("from")
			var to := _stop("to")
			if from == null or to == null or not st.bus_route.has(from) or not st.bus_route.has(to):
				_give_up_bus()
				return
			if ride == Ride.TO_STOP:
				if _walk(dt, WALK):
					ride = Ride.WAIT
					_ride_t = 0.0
					status = _purpose() + ": waiting for the bus"
					var rc := st.stop_road_cell(from)
					if rc != ParkMap.NO_CELL:
						var look := Game.map.cell_center(rc) - position
						rotation.y = atan2(look.x, look.z)
				return
			_ride_t += dt
			if _ride_t > BUS_PATIENCE:
				_give_up_bus()
		Ride.BOARDING:
			var bus := Game.live(_on) as Vehicle
			if bus == null:
				_give_up_bus()
				return
			_version = Game.map.graph_version   # the way to the door is the bus's, not the map's
			if _walk(dt, Vehicle.DOOR_PACE):
				_seat(bus)
		Ride.ABOARD:
			var bus := Game.live(_on) as Vehicle
			if bus == null:
				leave_bus(position, 0.0)   # (the bus lets everyone off when it goes: a safeguard)
				return
			position = bus.position
			_ride_t += dt
		Ride.ALIGHT:
			_ride_t -= dt
			if _ride_t > 0.0:
				return
			position = _alight_at
			position.y = Game.map.ground_y(position.x, position.z)
			_ease.reset(rotation.y)
			_end_ride()
			visible = true
			# The rest of the way on foot: planned afresh from here by what he is doing.
			_no_bus = true
			_routed = false
			_retarget = 0.0
			if st != null and st.shifts != null:
				st.shifts.bus_trips += 1


## A stop of the trip ("from" or "to"), null if there is none or it has gone.
func _stop(key: String) -> Building:
	return Game.live(_trip.get(key)) as Building


func _end_ride() -> void:
	ride = Ride.NONE
	_trip = {}
	_on = null
	_ride_t = 0.0


## Stops waiting (or the stop has gone) and walks instead, from where he is.
func _give_up_bus() -> void:
	_end_ride()
	_route.clear()
	visible = true
	_no_bus = true
	_routed = false
	_retarget = 0.0


## The stop he rides to (for the bus), or null.
func bus_to() -> Building:
	return _stop("to")


## Waiting at `stop` for the bus.
func waiting_at(stop: Building) -> bool:
	return ride == Ride.WAIT and _stop("from") == stop


## Aboard a bus that will not bring him where he meant to go: his stop is gone
## or off the route, or the ride has gone on far too long (the owner at the
## wheel going elsewhere). He gets off wherever the doors next open.
func bus_stranded() -> bool:
	var to := _stop("to")
	if to == null or Game.staff == null or not Game.staff.bus_route.has(to):
		return true
	return ride == Ride.ABOARD and _ride_t > BUS_RIDE_PATIENCE


## Waiting, getting on, aboard or getting off: where he is is the bus's
## business (no handover where he stands, see Shifts).
func on_bus() -> bool:
	return ride == Ride.WAIT or ride == Ride.BOARDING or ride == Ride.ABOARD or ride == Ride.ALIGHT


## The bus has stopped for him: he walks along `way` (in the world) to its door.
func board(bus: Vehicle, way: Array[Vector3]) -> void:
	ride = Ride.BOARDING
	_on = bus
	_route = way
	_goal = Game.map.world_to_cell(way[way.size() - 1]) if not way.is_empty() else cell()
	_version = Game.map.graph_version
	status = _purpose() + ": getting on the bus"


## Aboard at once (the owner at the wheel, or he took too long to the door).
func board_now(bus: Vehicle) -> void:
	_on = bus
	_route.clear()
	_seat(bus)


func _seat(bus: Vehicle) -> void:
	ride = Ride.ABOARD
	_ride_t = 0.0
	visible = false
	position = bus.position
	status = _purpose() + ": on the park bus"
	bus.staff_seated(self)


## Gets off: out of sight for `delay` game-seconds (on his way down the aisle),
## then standing at `at`, from where he walks on.
func leave_bus(at: Vector3, delay: float) -> void:
	if ride == Ride.BOARDING:
		delay = 0.0
		at = position   # (never got on: he steps back from the door)
	ride = Ride.ALIGHT
	_ride_t = delay
	_alight_at = at
	_route.clear()
	visible = false
	status = _purpose() + ": getting off the bus"
