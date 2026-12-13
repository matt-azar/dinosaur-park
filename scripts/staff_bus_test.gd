extends Node
## --demo --speed=4 --staffbustest: staff keep to the paths and take the park
## bus (Commuter, StaffWalker.route_to; Matt, 2026-12-13: "Employees should
## stay on paths and take buses to their shifts instead of walking on roads
## and grass").
##
##  - Paths: one set down on the grass beside the main path and sent along it
##    walks onto the path at once and stays on it: no step on a road but at a
##    crossing, and on the grass only the few cells to the path.
##  - The bus: a lodge on a path network far from the park, joined to it only
##    by the park bus (as --bustest). One coming in from there to work by the
##    landing walks to the stop, waits, walks to the door, rides drawn in a
##    seat, gets off at the landing's stop and walks on to where he works,
##    on the paths all the way. Sent home he rides back and reaches the lodge.

var main: Node
var _frame := 0
var s := {}
var failures: Array[String] = []
var _c: Commuter
var _lodge: Building
var _door := ParkMap.NO_CELL
var _goal := ParkMap.NO_CELL
var _marker: Node3D
var _phases := {}
var _off_path := {}      # cells stood on, on foot, that are neither path nor the lodge's door
var _road := {}         # road cells among them
var _seen_seated := false
var _hidden_aboard := true


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("STAFFBUS %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _finish() -> void:
	print("STAFFBUSTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


func _process(_delta: float) -> void:
	_frame += 1
	var map := Game.map
	if _frame == 20:
		Game.research.unlock_all()
		_paths_part()
		var ent := map.entrance_cell
		var near := ent
		for k in range(4, 12):
			if map.is_visitor_cell(ent + Vector2i(0, k)):
				near = ent + Vector2i(0, k)
		var a: Building = main._place_with_road("bus_stop", near, true)
		var depot: Building = main._place_with_road("bus_depot", near + Vector2i(8, 2), false)
		# The far network: a straight path of 14 cells on open land, 90 cells in.
		var far := ParkMap.NO_CELL
		for dz in range(0, 40, 2):
			for dx in range(-40, 41, 4):
				var o := Vector2i(ent.x + dx, ent.y + 90 + dz)
				var ok := true
				for k in 14:
					if not map.can_place_path(o + Vector2i(k, 0)) or not map.footprint_ok(o + Vector2i(k, 1), Vector2i(1, 2)) or not map.footprint_ok(o + Vector2i(k, -6), Vector2i(1, 6)):
						ok = false
						break
				if ok:
					far = o
					break
			if far != ParkMap.NO_CELL:
				break
		_check(a != null and depot != null and far != ParkMap.NO_CELL, "a stop by the landing, a depot and land for a far path")
		if a == null or depot == null or far == ParkMap.NO_CELL:
			_finish()
			return
		map.add_paths(main._line(far, far + Vector2i(13, 0)))
		var b: Building = main._place_with_road("bus_stop", far + Vector2i(2, 1), true)
		_lodge = main._place_near("staff_lodge", far + Vector2i(8, -4), 6)
		_check(b != null and _lodge != null, "a stop and an Employee Lodge on the far path")
		if b == null or _lodge == null:
			_finish()
			return
		Game.staff.set_employed("bus_depot", 1)
		# Where he works: a path cell some way up the main path from the landing's stop.
		_goal = near
		for k in range(30, 11, -1):
			if map.is_visitor_cell(ent + Vector2i(0, k)):
				_goal = ent + Vector2i(0, k)
				break
	elif _frame == 30:
		var st := Game.staff
		_check(st.bus_route.size() >= 2, "the bus has a route (%d stops)" % st.bus_route.size())
		var reach := map.staff_graph.get_id_path(map.idx_v(st.stop_walk_cell(st.bus_route[0])), map.idx_v(st.stop_walk_cell(st.bus_route[st.bus_route.size() - 1])))
		_check(reach.is_empty(), "no path joins the far lodge to the park")
		_door = Shifts.door(_lodge)
		_marker = Node3D.new()
		Game.entities.add_child(_marker)
		_marker.position = map.cell_center(_goal)
		_c = Commuter.new()
		_c.setup(NpcProfile.new(Person.TYPE_CLEANER), "Cleaner", map.cell_center(_door), _lodge, _door)
		Game.entities.add_child(_c)
		st.shifts.commuters.append(_c)
		s["trips"] = st.shifts.bus_trips
		_c.relieve(_marker)
		s["leg"] = "in"
		s["t0"] = _frame
	elif _frame > 30 and s.has("leg"):
		_watch()


## The path part: a commuter on the grass a few cells from the main path,
## sent up it, walks onto it and keeps to it.
func _paths_part() -> void:
	var map := Game.map
	var ent := map.entrance_cell
	# A walkable cell off the paths, beside the main path, and a path cell up it.
	var from := ParkMap.NO_CELL
	var to := ParkMap.NO_CELL
	for k in range(6, 30):
		var p := ent + Vector2i(0, k)
		if not map.is_staff_cell(p):
			continue
		for dx: int in [5, -5, 6, -6, 7, -7]:
			var g := p + Vector2i(dx, 0)
			if from == ParkMap.NO_CELL and map.is_walkable(g) and not map.is_staff_cell(g) and not map.is_road(g) and map.region_of(g) == map.region_of(p):
				from = g
		if from != ParkMap.NO_CELL:
			for j in range(k + 40, k + 15, -1):
				if map.is_staff_cell(ent + Vector2i(0, j)):
					to = ent + Vector2i(0, j)
					break
			break
	_check(from != ParkMap.NO_CELL and to != ParkMap.NO_CELL, "a spot on the grass beside the main path, and a way up it")
	if from == ParkMap.NO_CELL or to == ParkMap.NO_CELL:
		return
	var c := Commuter.new()
	c.setup(NpcProfile.new(Person.TYPE_CLEANER), "Cleaner", map.cell_center(from), null, ParkMap.NO_CELL)
	Game.entities.add_child(c)
	var planned := c.route_to(to)
	var off := 0
	var roads := 0
	var path_cells := 0
	for p in c._route:
		var cc := map.world_to_cell(p)
		if map.is_staff_cell(cc):
			path_cells += 1
		else:
			off += 1
			if map.is_road(cc):
				roads += 1
	var gap := maxi(absi(from.x - ent.x), 1)
	_check(planned and not c.crossed, "a way from the grass up the path (%d cells)" % c._route.size())
	_check(off <= gap + 1 and roads == 0, "%d cells of it off the path, none on a road (the path is %d cells away)" % [off, gap])
	_check(path_cells >= 15, "%d cells along the path" % path_cells)
	# Off the path only at the start: once on it he stays on it.
	var on := false
	var left := false
	for p in c._route:
		var on_now := map.is_staff_cell(map.world_to_cell(p))
		if on and not on_now:
			left = true
		on = on or on_now
	_check(not left, "once on the path he keeps to it")
	c.free()


func _watch() -> void:
	var map := Game.map
	var st := Game.staff
	if not is_instance_valid(_c):
		if s["leg"] == "home":
			_check(true, "home at the lodge by bus (%d frames)" % (_frame - int(s["t0"])))
			_check(st.shifts.bus_trips >= int(s["trips"]) + 2, "two rides (%d)" % (st.shifts.bus_trips - int(s["trips"])))
			_report_feet()
			_finish()
		else:
			_check(false, "the commuter vanished on the way in")
			_finish()
		return
	_phases[_c.ride] = true
	if _c.ride == Commuter.Ride.ABOARD:
		_hidden_aboard = _hidden_aboard and not _c.visible
		if not _seen_seated:
			for v in st.vehicles:
				if v.kind == "bus" and v.staff_riders.has(_c):
					v._show_aboard()
					_seen_seated = v._places.has(_c.get_instance_id())
	elif _c.visible and _c.ride != Commuter.Ride.BOARDING:
		# On foot: where he stands (the lodge's door and the stops' sides aside).
		var here := _c.cell()
		if not map.is_staff_cell(here) and here != _door and here.distance_to(_door) > 2.5:
			_off_path[here] = true
			if map.is_road(here):
				_road[here] = true
	if s["leg"] == "in":
		if _c.ride == Commuter.Ride.NONE and _c.cell().distance_to(_goal) <= 1.5 and _c._route.is_empty():
			_check(st.shifts.bus_trips > int(s["trips"]), "he came in by bus (%d frames)" % (_frame - int(s["t0"])))
			for p: int in [Commuter.Ride.TO_STOP, Commuter.Ride.WAIT, Commuter.Ride.BOARDING, Commuter.Ride.ABOARD, Commuter.Ride.ALIGHT]:
				if not _phases.has(p):
					_check(false, "he never was %s" % Commuter.Ride.keys()[p])
			_check(_hidden_aboard, "out of sight aboard (drawn in the bus)")
			_check(_seen_seated, "given a place in the bus")
			s["leg"] = "home"
			s["t0"] = _frame
			_phases.clear()
			_c.head_home()
		elif _frame - int(s["t0"]) > 12000:
			_check(false, "never came in: %s (ride %s, at %s, goal %s)" % [_c.status, Commuter.Ride.keys()[_c.ride], _c.cell(), _goal])
			_report_feet()
			_finish()
	elif _frame - int(s["t0"]) > 12000:
		_check(false, "never got home: %s (ride %s)" % [_c.status, Commuter.Ride.keys()[_c.ride]])
		_report_feet()
		_finish()


func _report_feet() -> void:
	# A few cells of open ground: from the bus's door to the path (it pulls up
	# on the road), and from the far path to the lodge's door.
	_check(_off_path.size() <= 12 and _road.size() <= 6, "on foot off the paths at %d cells (%d of them road)" % [_off_path.size(), _road.size()])
