extends Node
## --demo --speed=4 --buslinetest: bus lines (BusLines; Matt, 2026-12-13, yes to
## "each depot runs its own short loop, guests plan by measured bus times, some
## parties ride to the far end first, nobody queues when a meal or home comes
## first").
##
##  - Lines from depots and stops alone (no park): depots far apart run lines
##    of their own over the stops nearest them, lines meet at a shared stop,
##    depots close together share a line, a depot with no stop of its own and
##    one with a single stop still put their buses on a line, a ride with a
##    change costs the change, measured legs move the timetable, measured
##    waits the wait guests reckon with, and both are saved.
##  - In the park: a line by the landing and one on a path network 90 cells
##    out, joined to the park only by the bus. A guest sent from the landing to
##    the far network plans two legs, rides the first line, changes at the
##    shared stop, rides the second and gets there. A hungry guest with food
##    on his way to the stop still plans the trip (he eats there first), with
##    no food on the way he does not queue for it, on his way out he still does.

const TRIP_LIMIT := 900.0

var main: Node
var _frame := 0
var failures: Array[String] = []
var _made: Array[Node] = []
var _g: Visitor
var _goal := ParkMap.NO_CELL
var _t := 0.0
var _lines_ridden := {}
var _shared: Building
var _wall := 0.0


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("BUSLINE %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _finish() -> void:
	for n in _made:
		if is_instance_valid(n):
			n.free()
	print("BUSLINETEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 10:
		_unit()
	elif _frame == 20:
		_lay_out()
	elif _frame == 30 and not failures.is_empty():
		_finish()
	elif _frame == 30:
		_send()
	elif _frame > 30:
		_watch()


func _stop(c: Vector2i) -> Building:
	var b := Building.new()
	b.origin = c
	_made.append(b)
	return b


func _depot(c: Vector2i, buses: int, fleet: Dictionary) -> Building:
	var d := Building.new()
	d.origin = c
	_made.append(d)
	var vs: Array[Vehicle] = []
	for k in buses:
		var v := Vehicle.new()
		_made.append(v)
		vs.append(v)
	fleet[d] = vs
	return d


## Lines from synthetic depots and stops: no park needed.
func _unit() -> void:
	var bl := BusLines.new()
	var stops := {}
	var fleet := {}
	var d1 := _depot(Vector2i(10, 10), 1, fleet)
	var d2 := _depot(Vector2i(100, 10), 2, fleet)
	var s1 := _stop(Vector2i(12, 14))
	var s2 := _stop(Vector2i(30, 14))
	var s3 := _stop(Vector2i(95, 14))
	var s4 := _stop(Vector2i(110, 14))
	var s5 := _stop(Vector2i(120, 14))
	for s in [s1, s2, s3, s4, s5]:
		stops[s] = (s as Building).origin
	var route := bl.update(stops, fleet)
	_check(bl.lines.size() == 2, "two depots 90 cells apart run two lines (%d)" % bl.lines.size())
	if bl.lines.size() != 2:
		return
	var l1 := bl.line_of_depot(d1)
	var l2 := bl.line_of_depot(d2)
	_check(l1 != null and l2 != null and l1 != l2 and l1.number == 1 and l2.number == 2, "each depot names its line, numbered by place")
	_check(route.size() == 5, "every stop is on a line (%d of 5)" % route.size())
	_check(l1.stops.has(s1) and l1.stops.has(s2) and l2.stops.has(s4) and l2.stops.has(s5), "each stop is on the line of its nearest depot")
	_check(bl.lines_at(s3).size() == 2, "the lines meet at the stop nearest between them (%d lines at it)" % bl.lines_at(s3).size())
	_check(bl.names_at(s3) == "Lines 1 and 2" and bl.names_at(s1) == "Line 1", "the stop inspector names its lines (%s)" % bl.names_at(s3))
	_check(bl.line_of(fleet[d1][0]) == l1 and bl.line_of(fleet[d2][0]) == l2 and bl.line_of(fleet[d2][1]) == l2, "each bus runs its own depot's line")
	_check(is_equal_approx(l2.gap(), l2.lap() / 2.0), "two buses halve the line's gap")
	var across := bl.cost(s1, s5)
	var first := bl.cost(s1, s3)
	_check(across < INF and across > first + BusLines.CHANGE, "a ride across both lines costs the change (weighs %.0f s, to the shared stop %.0f s)" % [across, first])
	# Measured legs move the timetable, and are saved.
	var i := l1.stops.find(s1)
	var nxt := l1.stops[(i + 1) % l1.stops.size()]
	var was := l1.lap()
	var slow := l1.legs[i] + 200.0
	for k in 30:
		bl.learn_leg(l1, s1, nxt, slow)
	_check(l1.lap() > was + 100.0, "a slow measured leg lengthens the lap (%.0f to %.0f s)" % [was, l1.lap()])
	bl._reckon()
	_check(bl.cost(s1, s5) > across + 200.0 * BusLines.RIDE_WEIGHT * 0.9, "and the trips through it")
	# A long measured wait at a stop is what guests reckon with there.
	var w0 := bl.wait_at(l1, i, 1)
	for k in 30:
		bl.learn_wait(l1, s1, 150.0)
	var w1 := bl.wait_at(l1, i, 1)
	_check(is_equal_approx(w0, l1.gap() * 0.5) and w1 > 140.0, "a long measured wait at a stop is what guests reckon with (%.0f to %.0f s)" % [w0, w1])
	var copy := BusLines.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(bl.to_dict())))
	copy.update(stops, fleet)
	_check(absf(copy.line_of_depot(d1).lap() - l1.lap()) < 1.0, "measured legs survive saving (%.0f against %.0f s)" % [copy.line_of_depot(d1).lap(), l1.lap()])
	var cl := copy.line_of_depot(d1)
	_check(absf(copy.wait_at(cl, cl.stops.find(s1), 1) - w1) < 1.0, "and measured waits")
	# A depot near another shares its line, one with no stop of its own lends
	# its bus to the nearest line, and one with a single stop still runs.
	var d3 := _depot(Vector2i(20, 12), 1, fleet)
	var d4 := _depot(Vector2i(300, 300), 1, fleet)
	bl.update(stops, fleet)
	_check(bl.lines.size() == 2 and bl.line_of_depot(d3) == bl.line_of_depot(d1) and bl.line_of_depot(d1).buses.size() == 2, "a depot 10 cells from another adds its bus to that line")
	_check(bl.line_of(fleet[d4][0]) != null, "a depot with no stop near it lends its bus to a line")
	var d5 := _depot(Vector2i(60, 200), 1, fleet)
	var s6 := _stop(Vector2i(60, 196))
	stops[s6] = s6.origin
	bl.update(stops, fleet)
	_check(bl.lines_at(s6).size() >= 1 and bl.line_of(fleet[d5][0]) != null, "a depot with a single stop still runs (a line calls there, its bus drives)")
	var none := BusLines.new()
	var one := {}
	one[s1] = s1.origin
	_check(none.update(one, fleet).is_empty() and not none.running(), "no line runs with one stop")


## In the park: a line by the landing reaching up the main path, and one on a
## far path network that calls at the main path's far stop as well.
func _lay_out() -> void:
	var map := Game.map
	Game.research.unlock_all()
	var ent := map.entrance_cell
	var near := ent
	for k in range(4, 12):
		if map.is_visitor_cell(ent + Vector2i(0, k)):
			near = ent + Vector2i(0, k)
	# The main paths' far stop: well beyond a walk to a stop from the landing
	# (40 to 80 path cells), toward the far network.
	var up := ParkMap.NO_CELL
	var dist := {near: 0}
	var todo: Array[Vector2i] = [near]
	var head := 0
	while head < todo.size():
		var c := todo[head]
		head += 1
		var dc: int = dist[c]
		if dc >= 40 and (up == ParkMap.NO_CELL or c.y > up.y):
			up = c
		if dc >= 80:
			continue
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n := c + o
			if not dist.has(n) and map.is_visitor_cell(n):
				dist[n] = dc + 1
				todo.append(n)
	var a: Building = main._place_with_road("bus_stop", near, true)
	var d1: Building = main._place_with_road("bus_depot", near + Vector2i(8, 2), false)
	var m: Building = main._place_with_road("bus_stop", up, true) if up != ParkMap.NO_CELL else null
	var far := ParkMap.NO_CELL
	for dz in range(0, 40, 2):
		for dx in range(-40, 41, 4):
			var o := Vector2i(ent.x + dx, ent.y + 110 + dz)
			var ok := true
			for k in 22:
				if not map.can_place_path(o + Vector2i(k, 0)) or not map.footprint_ok(o + Vector2i(k, 1), Vector2i(1, 2)) or not map.footprint_ok(o + Vector2i(k, -7), Vector2i(1, 6)):
					ok = false
					break
			if ok:
				far = o
				break
		if far != ParkMap.NO_CELL:
			break
	_check(a != null and d1 != null and m != null and far != ParkMap.NO_CELL, "stops by the landing and up the main path, a depot, land for a far path (%s %s %s %s, path up at %s)" % [a != null, d1 != null, m != null, far, up])
	if failures.size() > 0:
		return
	map.add_paths(main._line(far, far + Vector2i(21, 0)))
	var f1: Building = main._place_with_road("bus_stop", far + Vector2i(2, 1), true)
	var f2: Building = main._place_with_road("bus_stop", far + Vector2i(18, 1), true)
	var d2: Building = main._place_with_road("bus_depot", far + Vector2i(9, -6), false)
	_check(f1 != null and f2 != null and d2 != null, "two stops and a depot on the far path")
	if failures.size() > 0:
		return
	_goal = far + Vector2i(20, 0)
	Game.staff.set_employed("bus_depot", 2)


func _send() -> void:
	var map := Game.map
	var st := Game.staff
	var bl := st.bus
	_check(bl.lines.size() == 2, "the park runs two lines (%d)" % bl.lines.size())
	for s in st.bus_route:
		if bl.lines_at(s).size() == 2:
			_shared = s
	_check(_shared != null, "the lines share a stop")
	var reach := map.visitor_graph.get_id_path(map.idx_v(map.entrance_cell), map.idx_v(_goal))
	_check(reach.is_empty(), "no path joins the far network to the park")
	if failures.size() > 0:
		return
	_g = _guest()
	var planned := _g._route_to_cell(_goal)
	var legs: Array = _g._bus.get("legs", [])
	_check(planned and legs.size() == 2, "a guest sent to the far network plans a ride with a change (%d legs)" % legs.size())
	if legs.size() == 2:
		_check(legs[0][2] == _shared and legs[1][1] == _shared, "he changes at the shared stop")
	# He chose the trip on his own schedule. Give him the test window to
	# finish it. Otherwise a slow first leg can send him home as soon as
	# he steps off the second bus. Both waits and rides keep their limits.
	_g.max_time = TRIP_LIMIT
	# Not when a meal would come first, and on his way out he still rides.
	var hungry := _guest()
	hungry.frozen = true
	hungry.hunger = 0.62
	# With food on his way to the stop he eats there first and still rides;
	# with none (every food place shut for the check) he walks.
	hungry._route_to_cell(_goal)
	var food := hungry._chance_on_way("hunger", null).x
	_check(not hungry._bus.is_empty() and food >= 0.0 and food < 6.6, "a hungry guest with food on his way to the stop still rides (food in %.0f s)" % food)
	var shut: Array[Building] = []
	for b in Game.buildings:
		if not b.broken and ["hunger", "meal"].has(String(b.data.get("serves", ""))):
			b.broken = true
			shut.append(b)
	hungry._route_to_cell(_goal)
	_check(hungry._bus.is_empty(), "a hungry guest with no food on the way does not queue for a long ride")
	for b in shut:
		b.broken = false
	hungry.state = Visitor.S.LEAVE
	hungry._route_to_cell(_goal)
	_check(not hungry._bus.is_empty(), "on his way out he still rides")
	hungry._drop_bus()
	_t = 0.0


func _guest() -> Visitor:
	var g := Visitor.new()
	g.setup(Game.map.entrance_cell, Game.next_visitor_number())
	Game.entities.add_child(g)
	Game.visitors.append(g)
	_calm(g)
	g.state = Visitor.S.WALK
	return g


## Nothing on the party's mind (a thirsty guest rightly heads off for a drink,
## and a need about to press keeps them off a long ride).
func _calm(g: Visitor) -> void:
	var all: Array[Visitor] = [g]
	if g.party != null:
		all = g.party.members
	for m in all:
		if is_instance_valid(m):
			m.hunger = 0.0
			m.thirst = 0.0
			m.bladder = 0.0
			m.energy = 1.0


func _watch() -> void:
	for bus: Vehicle in Game.staff.vehicles:
		if bus.kind != "bus":
			continue
		var p := bus._ease.to if bus._ease.stamp >= 0 else bus.position
		if bus.drive._give > 0.0:
			_check(false, "a bus reduced its driving width at tick %d" % Sim.tick)
			_finish()
			return
		var wall := bus.drive.wall_depth(p)
		if wall > _wall:
			_wall = wall
			if wall > 0.01:
				print("BUSLINE wall %s at %s h %.3f tick %d: %.4f m" % [bus.line_name(), p, bus.drive.heading, Sim.tick, wall])
	_t += Game.sim_dt(get_process_delta_time())
	var g := _g
	if not is_instance_valid(g) or g.dead:
		_check(false, "the guest is still in the park")
		_finish()
		return
	_calm(g)
	if g.state == Visitor.S.RIDE and not g._bus.is_empty():
		_lines_ridden[int(g._bus.get("line", -1))] = true
	var arrived := g.state == Visitor.S.WALK and g._bus.is_empty() and g._goal_cell == _goal \
			and Game.map.world_to_cell(g.position).distance_to(_goal) <= 2.0
	if arrived or _t > TRIP_LIMIT:
		_check(_wall <= 0.01, "all buses kept their driving bodies clear of buildings (%.4f m)" % _wall)
		_check(_lines_ridden.size() == 2, "he rode both lines (%d)" % _lines_ridden.size())
		_check(arrived, "he finished the trip on foot (%.0f s)" % _t)
		_finish()
