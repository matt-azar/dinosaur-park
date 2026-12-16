class_name MoveTest
extends Node
## --movetest (with --demo): how things move.
##
## All through the run it watches the demo park's guests and vehicles:
##   - nobody glides: a guest whose drawn position moves has legs that swing
##     (`Visitor.stride`), leaders and followers alike;
##   - no vehicle slides sideways: it goes where it points.
## Meanwhile, on a two-lane road, a single lane and a crossing laid on open
## ground, test cars (a `Drive` on a bare node each) are sent through one
## case after another: passing head-on in two lanes, following a slower car,
## stopping for a guest on a crossing, squeezing past on a single lane, a
## right-angle corner, a goal behind them (they must back up and turn), and
## two buses passing head-on without their bodies touching.
## Prints a line per case and `MOVETEST PASS` or `FAIL`.

var main: Node
var _frame := 0
var _spot := Vector2i.ZERO
var _case := -1
var _t := 0.0
var _cars: Array[Node3D] = []
var _drives: Array[Drive] = []
var _routes: Array = []
var _tops: Array[float] = []
var _done: Array[bool] = []
var _notes := {}
var _fails: Array[String] = []
var _guest: Visitor

# Guests.
var _last := {}          # Visitor -> where it was drawn last frame
var _moving := 0
var _gliding := 0
var _follow_moving := 0
var _follow_gliding := 0
# Park vehicles.
var _vlast := {}
var _rolled := 0
var _slid := 0
var _slip_sum := 0.0

const CASES: Array[String] = ["two lanes", "following", "crossing", "single lane", "corner", "turn round", "two buses", "bend"]


## All cases have been run and their cars cleared.
var _over := false


func _init(m: Node) -> void:
	main = m


func _process(delta: float) -> void:
	_frame += 1
	var dt := Game.sim_dt(delta)
	if _frame == 5:
		_check_wheels()
		_lay_out()
		# Guests walking about to watch (arrivals alone are few in the demo park).
		main.seed_guests(40, _spot, 40)
	if _frame < 10 or dt <= 0.0:
		return
	_watch_guests(dt)
	_watch_vehicles(dt)
	if _frame % 500 == 30:
		# Work for the park's own crews: something breaks down.
		var k := 0
		for b in Game.buildings:
			k += 1
			if not b.broken and b.data.get("kind", "") in ["shop", "rest", "viewing", "attraction"] and (k + _frame / 500) % 3 == 0:
				b.set_broken(true)
	if _case < 0:
		# --movetest=K starts at case K (to look at one in a screenshot).
		_start(clampi(int(main._args.get("movetest", "0")), 0, CASES.size() - 1) if String(main._args.get("movetest", "1")) != "1" else 0)
	_t += dt
	for i in _cars.size():
		if _done[i]:
			_drives[i].idle(dt)
		else:
			var route: Array[Vector3] = _routes[i]
			_done[i] = _drives[i].drive(route, dt, _tops[i])
		var car := _cars[i]
		car.position.y = Game.map.ground_y(car.position.x, car.position.z)
		car.rotation.y = _drives[i].heading
	_check(dt)
	if _over:
		# Every case is over: the guests and the park's own traffic are watched a
		# while longer, until enough followers have walked (guests stop longer
		# to watch a show since 2026-12-11, so fewer are on the move at once).
		if _frame > 2400 and (_follow_moving >= 300 or _frame > 9000):
			_report()
	elif not _done.has(false) or _t > 90.0:
		_finish_case()
		if _case + 1 < CASES.size():
			_start(_case + 1)
		elif _frame > 2400 and (_follow_moving >= 300 or _frame > 9000):
			_report()
		else:
			_clear()
			_over = true


# --- The test ground -------------------------------------------------------------

func _lay_out() -> void:
	var map := Game.map
	_spot = main._dry_spot(-3, 46, -4, 12, 1.0)
	main.terrain.blend_rect(Rect2i(_spot.x - 3, _spot.y - 4, 50, 17), 1.8, 5.0)
	var x0 := _spot.x
	var z0 := _spot.y
	# A two-lane road as the Road tool lays it (four cells wide: rows
	# z0 - 1 to z0 + 2), a path across it, and a single lane (row z0 + 6).
	var road: Array[Vector2i] = []
	for x in range(x0, x0 + 42):
		for dz in range(ParkMap.road_lo(), ParkMap.road_hi()):
			road.append(Vector2i(x, z0 + dz))
		road.append(Vector2i(x, z0 + 6))
	# The road turns south at its east end (a bend: ParkMap.bend_code).
	# The anchor column is x0 + 39, so the piece is x0 + 38 .. x0 + 41.
	for z in range(z0 + 3, z0 + 14):
		for dx in range(ParkMap.road_lo(), ParkMap.road_hi()):
			road.append(Vector2i(x0 + 39 + dx, z))
	map.add_roads(road)
	var path: Array[Vector2i] = []
	for z in range(z0 - 2, z0 + ParkMap.road_hi()):
		path.append(Vector2i(x0 + 20, z))
	map.add_paths(path)
	print("MOVETEST ground at cell (%d, %d)" % [x0, z0])
	for kind: String in ["ranger", "maintenance", "tour", "bus"]:
		var body := Vehicle._model(kind, Vehicle.driver_profile(kind))
		var box := body.mesh.get_aabb()
		print("MOVE size %-12s %.2f m wide, %.2f m long" % [kind, box.size.x, box.size.z])
		body.free()


func _cell(dx: int, dz: int) -> Vector2i:
	return _spot + Vector2i(dx, dz)


func _car(from: Vector2i, to: Vector2i, top: float, facing: float, kind := "ranger") -> Drive:
	var car := Node3D.new()
	main.add_child(car)
	car.add_child(Vehicle._model(kind, Vehicle.driver_profile(kind)))   # to look at
	car.position = Game.map.cell_center(from)
	var d := Drive.new(car)
	if kind == "bus":
		# As Vehicle.setup makes a bus.
		d.wheelbase = 5.0
		d.track = 2.05
		d.length = 8.0
		d.width = 2.8
		d.lock = 0.85
		d.accel = 3.2
		d.brake = 7.0
	d.heading = facing
	d.heeds_animals = false
	var route := Game.map.vehicle_route(from, to)
	if route.size() > 1:
		route.pop_front()
	_cars.append(car)
	_drives.append(d)
	_routes.append(route)
	_tops.append(top)
	_done.append(false)
	return d


func _clear() -> void:
	for i in _cars.size():
		_drives[i].retire()
		_cars[i].queue_free()
	_cars.clear()
	_drives.clear()
	_routes.clear()
	_tops.clear()
	_done.clear()
	if is_instance_valid(_guest):
		Game.visitors.erase(_guest)
		_guest.queue_free()
	_guest = null


func _start(k: int) -> void:
	_clear()
	_case = k
	_t = 0.0
	_notes = {"near": INF, "slip": 0.0, "side": 0.0, "stopped": false, "reversed": false, "gap": INF}
	match k:
		0:  # Head-on along the two-lane road: each in its own lane.
			_car(_cell(1, 0), _cell(39, 0), Vehicle.SPEED, PI * 0.5)
			_car(_cell(39, 0), _cell(1, 0), Vehicle.SPEED, -PI * 0.5)
		1:  # A fast car comes up behind a slow one.
			_car(_cell(10, 0), _cell(39, 0), 3.5, PI * 0.5)
			_car(_cell(1, 0), _cell(39, 0), Vehicle.SPEED, PI * 0.5)
		2:  # A guest stands on the crossing, in the lane.
			_guest = Visitor.new()
			_guest.setup(_cell(20, 1), Game.next_visitor_number(), "Adult")   # in the eastbound lane
			Game.entities.add_child(_guest)
			Game.visitors.append(_guest)
			_guest.position = Game.map.cell_center(_cell(20, 1))
			_guest.frozen = true   # (a guest's step is ParkSim's tick, not a `_process` of its own)
			_car(_cell(1, 0), _cell(39, 0), Vehicle.SPEED, PI * 0.5)
		3:  # Head-on along the single lane: both pull over.
			_car(_cell(1, 6), _cell(39, 6), Vehicle.SPEED, PI * 0.5)
			_car(_cell(39, 6), _cell(1, 6), Vehicle.SPEED, -PI * 0.5)
		4:  # Along the road, then off it at a right angle across the grass.
			var d := _car(_cell(1, 0), _cell(30, 0), Vehicle.SPEED, PI * 0.5)
			var leg: Array[Vector3] = _routes[0]
			# Off the four-cell road onto the grass south of it. The right-hand
			# lane already sits on the southern rows, so the turn starts at the
			# first cell past the tarmac (the old three-cell road left sooner).
			for z in range(ParkMap.road_hi(), 6):
				leg.append(Game.map.cell_center(_cell(30, z)))
			d.lanes = true
		5:  # Facing away from where it has to go.
			_car(_cell(30, 0), _cell(5, 0), Vehicle.SPEED, PI * 0.5)
		6:  # Two buses head-on: bodies 2.8 m across must not touch.
			_car(_cell(1, 0), _cell(39, 0), Vehicle.BUS_SPEED, PI * 0.5, "bus")
			_car(_cell(39, 0), _cell(1, 0), Vehicle.BUS_SPEED, -PI * 0.5, "bus")
		7:  # Head-on round the bend: each keeps to its lane on the curve.
			_car(_cell(20, 0), _cell(39, 11), Vehicle.SPEED, PI * 0.5)
			_car(_cell(39, 11), _cell(20, 0), Vehicle.SPEED, PI)
			_notes["rmin"] = INF
			_notes["rmax"] = 0.0


func _check(dt: float) -> void:
	for i in _cars.size():
		var d := _drives[i]
		if absf(d.speed) > 1.0:
			# Sideways speed: none, unless it had to fall back on the route line.
			_notes["slip"] = maxf(_notes["slip"], 1.0 if d._rail > 0.0 else 0.0)
		if d.reversing:
			_notes["reversed"] = true
	if _case == 7:
		# How far each car is from the middle of the curve while it is in it.
		var mid := Game.map.bend_center(_cell(39, 0))
		for car in _cars:
			var rel := Vector2(car.position.x - mid.x, car.position.z - mid.y)
			if rel.x > 0.0 and rel.y < 0.0 and mid != Vector2.INF:
				_notes["rmin"] = minf(_notes["rmin"], rel.length())
				_notes["rmax"] = maxf(_notes["rmax"], rel.length())
	if _cars.size() == 2:
		var a := _cars[0].position
		var b := _cars[1].position
		var near := Vector2(a.x - b.x, a.z - b.z).length()
		if near < float(_notes["near"]):
			_notes["near"] = near
			_notes["side"] = a.z - b.z
	if _case == 2 and is_instance_valid(_guest) and not _done[0] and not _guest.hidden:
		var gap := _cars[0].position.distance_to(_guest.position)
		if _cars[0].position.x < _guest.position.x:
			_notes["gap"] = minf(_notes["gap"], gap)
			if absf(_drives[0].speed) < 0.3 and gap < 8.0:
				_notes["stopped"] = true
				# Seen to stop: the guest walks on, so the test need not wait.
				_guest.hidden = true


func _finish_case() -> void:
	var arrived := not _done.has(false)
	var ok := arrived and float(_notes["slip"]) == 0.0
	var extra := ""
	match _case:
		0:
			# Driving east, the right-hand lane is the two southern rows.
			# Lane centers on an 8 m road are 4 m apart.
			ok = ok and float(_notes["side"]) > 3.5
			extra = "passed %.1f m apart (bodies 2.1 m across), eastbound %.1f m south of westbound" % [_notes["near"], _notes["side"]]
		1:
			# The one behind follows, then stops behind the other where it parked.
			ok = ok and float(_notes["near"]) > 4.4
			extra = "never closer than %.1f m center to center" % float(_notes["near"])
		2:
			ok = ok and bool(_notes["stopped"]) and float(_notes["gap"]) > 2.3
			extra = "stopped %s, nearest %.1f m from the guest" % [_notes["stopped"], _notes["gap"]]
		3:
			ok = ok and float(_notes["near"]) > 2.3
			extra = "passed %.1f m apart (bodies 2.1 m across)" % float(_notes["near"])
		5:
			ok = ok and bool(_notes["reversed"])
			extra = "backed up %s" % _notes["reversed"]
		7:
			# The tarmac runs from BEND_IN to BEND_OUT cells from the middle of
			# the curve: a body 2.1 m across must stay on it.
			var lo := ParkMap.BEND_IN * Game.CELL + 1.05 - 0.25
			var hi := ParkMap.BEND_OUT * Game.CELL - 1.05 + 0.25
			ok = ok and float(_notes["rmin"]) >= lo and float(_notes["rmax"]) <= hi and float(_notes["near"]) > 2.3
			extra = "passed %.1f m apart, %.1f to %.1f m from the middle of the curve (tarmac %.0f to %.0f m)" % [_notes["near"], _notes["rmin"], _notes["rmax"], ParkMap.BEND_IN * Game.CELL, ParkMap.BEND_OUT * Game.CELL]
		6:
			ok = ok and float(_notes["near"]) > 3.0
			extra = "passed %.1f m apart (bodies 2.8 m across)" % float(_notes["near"])
	print("MOVE %-12s %s  %.0f s, arrived %s, on rails %s  %s" % [CASES[_case], "ok" if ok else "FAIL", _t, arrived, float(_notes["slip"]) > 0.0, extra])
	if not ok:
		_fails.append(CASES[_case])


# --- The park ------------------------------------------------------------------

func _watch_guests(dt: float) -> void:
	for v in Game.visitors:
		if v.hidden or v.dead or not v._drawn or v.rotation.x != 0.0:
			_last.erase(v)
			continue
		var p := v.draw_pos
		if _last.has(v):
			var q: Vector3 = _last[v]
			var speed := Vector2(p.x - q.x, p.z - q.z).length() / dt
			if speed > 0.45 and speed < 20.0:
				var glide := v.stride < 0.08
				_moving += 1
				_gliding += int(glide)
				if v.is_follower():
					_follow_moving += 1
					_follow_gliding += int(glide)
		_last[v] = p


func _watch_vehicles(dt: float) -> void:
	for v in Game.staff.vehicles:
		var p := v.position
		if _vlast.has(v):
			var q: Vector3 = _vlast[v]
			var step := Vector2(p.x - q.x, p.z - q.z)
			var speed := step.length() / dt
			if speed > 1.5 and speed < 30.0 and v.drive._rail <= 0.0:
				var way := Vector2(sin(v.rotation.y), cos(v.rotation.y)) * signf(v.drive.speed)
				var slip := absf(step.normalized().angle_to(way))
				_rolled += 1
				_slip_sum += slip
				_slid += int(slip > 0.3)
		_vlast[v] = p


func _report() -> void:
	var glide := 100.0 * _gliding / maxf(1.0, _moving)
	var fglide := 100.0 * _follow_gliding / maxf(1.0, _follow_moving)
	var slid := 100.0 * _slid / maxf(1.0, _rolled)
	# Followers: under 1% gliding over a hundred samples or more; with fewer
	# (how many families happen to walk past differs by speed) none may glide.
	var follow_ok := (fglide < 1.0) if _follow_moving >= 100 else _follow_gliding == 0
	var guests_ok := _moving > 1000 and follow_ok and glide < 1.0
	var cars_ok := _rolled > 300 and slid < 1.0
	print("MOVE guests       %s  %d moving samples, %.2f%% gliding; followers %d, %.2f%% gliding" % ["ok" if guests_ok else "FAIL", _moving, glide, _follow_moving, fglide])
	print("MOVE park traffic %s  %d rolling samples, mean slip %.3f rad, %.2f%% sliding" % ["ok" if cars_ok else "FAIL", _rolled, _slip_sum / maxf(1.0, _rolled), slid])
	var ok := _fails.is_empty() and guests_ok and cars_ok
	print("MOVETEST %s%s" % ["PASS" if ok else "FAIL", "" if _fails.is_empty() else " (%s)" % ", ".join(_fails)])
	get_tree().quit()


func _check_wheels() -> void:
	for kind: String in ["ranger", "maintenance", "tour", "bus", "old_truck", "medic_buggy", "security_cart"]:
		var wheels := WheelSet.new(kind)
		var quarter := PI * 0.5 * wheels.radius
		# Half of 2.5 turns, then back to the start, then a quarter in reverse.
		for distance: float in [quarter * 10.0, 0.0, -quarter * 2.0]:
			wheels.draw(distance, 0.5)
			var expected := Basis(Vector3.RIGHT, distance * 0.5 / wheels.radius)
			# The headless renderer discards MultiMesh transforms. Check the
			# rotation sent to all four wheels on its own basis vectors.
			if wheels._hubs.size() != 4 or (wheels._roll() * Vector3.UP).distance_to(expected * Vector3.UP) > 0.00001:
				_fails.append("%s wheels at %.2f m" % [kind, distance * 0.5])
		wheels.free()
