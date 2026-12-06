class_name Vehicle
extends Node3D
## A jeep. Ranger jeeps take jobs from Staff (tranquilize and return an
## escaped dinosaur, treat a sick one); maintenance trucks repair fences and
## fix broken-down buildings. Tour jeeps carry guests
## around the safari track from their station. Jeeps drive over any dry land
## and pass through fences (rangers use the gates).

const SPEED := 11.0
const TOUR_SPEED := 4.5
const TOUR_SEATS := 4

var kind := "ranger"
var home: Building
var job := {}            # {"type": "repair"|"tranq"|"treat", "target": ..., "manual": bool}
var phase := ""
var status := "Idle"
var carrying: Dinosaur = null
var riders: Array[Visitor] = []

var _route: Array[Vector3] = []
var _heading := 0.0
var _timer := 0.0
var _repath := 0.0
var _parked := false
var _tour_start := ParkMap.NO_CELL

static var _meshes := {}


func setup(k: String, station: Building) -> void:
	kind = k
	home = station
	if not _meshes.has(k):
		_meshes[k] = _make_mesh(k)
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[k]
	add_child(mi)
	position = Game.map.cell_center(_park_cell())
	phase = "wait" if k == "tour" else ""


func has_job() -> bool:
	return not job.is_empty()


func assign(j: Dictionary) -> void:
	job = j
	phase = "go"
	_route.clear()
	_repath = 0.0
	_parked = false


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


## Called before the jeep is removed: lets go of passengers and cargo.
func dismiss() -> void:
	if carrying != null and is_instance_valid(carrying):
		carrying.place_at(Game.map.nearest_walkable(cell()))
	carrying = null
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			v.finish_tour(Game.map.entrance_cell)
	riders.clear()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	if kind == "tour":
		_process_tour(dt)
	else:
		_process_ranger(dt)
	position.y = Game.terrain.height_at(position.x, position.z)
	rotation.y = _heading
	if carrying != null and is_instance_valid(carrying):
		carrying.position = position


# --- Driving -----------------------------------------------------------------

func _park_cell() -> Vector2i:
	var kind_wanted := "track" if kind == "tour" else "dino"
	var cells := Game.map.access_cells(home, kind_wanted)
	if cells.is_empty():
		return Game.map.nearest_walkable(home.origin + Vector2i(-1, 0), 6)
	return cells[home.get_instance_id() % cells.size()] if kind != "tour" else cells[0]


func _go_to(c: Vector2i) -> bool:
	_route = Game.map.vehicle_route(cell(), c)
	if _route.size() > 1:
		_route.pop_front()
	return not _route.is_empty()


## Advances along the route. Returns true when the route is finished.
func _drive(dt: float, speed: float) -> bool:
	var budget := speed * dt
	while budget > 0.0 and not _route.is_empty():
		var tgt := _route[0]
		var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
		var dist := to.length()
		if dist <= budget:
			position.x = tgt.x
			position.z = tgt.z
			budget -= dist
			_route.pop_front()
		else:
			position += to / dist * budget
			var diff := wrapf(atan2(to.x, to.z) - _heading, -PI, PI)
			_heading += clampf(diff, -6.0 * dt, 6.0 * dt)
			budget = 0.0
	return _route.is_empty()


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()


# --- Ranger work -------------------------------------------------------------

func _finish() -> void:
	job = {}
	phase = ""
	_route.clear()


func _process_ranger(dt: float) -> void:
	var map := Game.map
	if job.is_empty():
		status = "Idle"
		if not _parked:
			if _route.is_empty():
				_go_to(_park_cell())
			if _drive(dt, SPEED * 0.6):
				_parked = true
		return
	match String(job["type"]):
		"repair":
			var e: Vector3i = job["target"]
			var gone := map.edge_hp(e) <= 0.0 and not map.broken.has(e)
			if gone or (map.edge_hp(e) >= ParkMap.FENCE_HP and not map.damaged.has(e)):
				_finish()
				return
			status = "Repairing a fence"
			if phase == "go":
				if _route.is_empty() and _flat_dist(map.edge_midpoint(e)) > 5.0:
					var cs := map.edge_cells(e)
					var dest := map.nearest_walkable(cs[0])
					if dest == ParkMap.NO_CELL:
						dest = map.nearest_walkable(cs[1])
					if dest == ParkMap.NO_CELL or not _go_to(dest):
						_finish()
						return
				if _drive(dt, SPEED):
					phase = "work"
					_timer = 4.0
			else:
				_timer -= dt
				if _timer <= 0.0:
					Game.charge(Game.REPAIR_COST, "Staff work")
					map.repair_fence(e)
					_finish()
		"fix":
			var b: Building = job["target"]
			if not is_instance_valid(b) or not b.broken:
				_finish()
				return
			status = "Fixing the %s" % b.display_name()
			if phase == "go":
				if _route.is_empty() and _flat_dist(b.center()) > maxf(b.size.x, b.size.y) * Game.CELL:
					var near := map.access_cells(b, "dino")
					if near.is_empty() or not _go_to(near[0]):
						# Nowhere to park beside it: work from where the jeep can get closest.
						position = Vector3(b.center().x, position.y, b.center().z)
				if _drive(dt, SPEED):
					phase = "work"
					_timer = 6.0
			else:
				_timer -= dt
				if _timer <= 0.0:
					Game.charge(Game.FIX_COST, "Staff work")
					b.set_broken(false)
					Game.post("Mechanics fixed the %s." % b.display_name(), "good")
					_finish()
		"treat":
			var d: Dinosaur = job["target"]
			if not is_instance_valid(d) or d.dead or not d.sick:
				_finish()
				return
			status = "Treating %s" % d.display_name
			if phase == "go":
				if _chase(d, dt, 9.0):
					phase = "work"
					_timer = 4.0
			else:
				_timer -= dt
				if _timer <= 0.0:
					d.cure()
					Game.charge(Game.TREAT_COST, "Staff work")
					Game.post("%s has been treated." % d.display_name, "good")
					_finish()
		"tranq":
			var d: Dinosaur = job["target"]
			if not is_instance_valid(d) or d.dead:
				_finish()
				return
			_process_tranq(d, dt)


## Drives towards a moving animal. Returns true once within `reach` metres.
func _chase(d: Dinosaur, dt: float, reach: float) -> bool:
	if _flat_dist(d.position) < reach:
		_route.clear()
		return true
	_repath -= dt
	if _repath <= 0.0 or _route.is_empty():
		_repath = 1.0
		if not _go_to(d.cell()):
			return false
	_drive(dt, SPEED)
	return false


func _process_tranq(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	match phase:
		"go":
			status = "Chasing %s" % d.display_name
			if d.state == Dinosaur.State.SLEEP:
				phase = "decide"
			elif _chase(d, dt, 14.0):
				phase = "aim"
				_timer = 1.5
		"aim":
			_timer -= dt
			if _timer <= 0.0:
				d.tranquilize(90.0)
				Game.charge(Game.TRANQ_COST, "Staff work")
				Game.post("%s has been tranquilized." % d.display_name, "good")
				phase = "decide"
		"decide":
			if bool(job.get("manual", false)) or not d.loose:
				_finish()
			elif d.home_cell == ParkMap.NO_CELL:
				Game.post("%s has no enclosure to go back to. Select it and use Move." % d.display_name, "warn")
				_finish()
			elif map.is_region_public(map.region_of(d.home_cell)):
				status = "Guarding %s until its enclosure is repaired" % d.display_name
				if d.state != Dinosaur.State.SLEEP:
					phase = "go"
				elif d.sleep_left < 20.0:
					d.tranquilize(60.0)
			else:
				phase = "pickup"
		"pickup":
			status = "Collecting %s" % d.display_name
			if d.state != Dinosaur.State.SLEEP:
				phase = "go"
			elif _chase(d, dt, 5.0):
				d.carried = true
				d.visible = false
				carrying = d
				phase = "deliver"
				if not _go_to(d.home_cell):
					_deliver(d)
		"deliver":
			status = "Returning %s" % d.display_name
			if _drive(dt, SPEED):
				_deliver(d)


func _deliver(d: Dinosaur) -> void:
	d.place_at(d.home_cell)
	carrying = null
	Game.post("Rangers returned %s to its enclosure." % d.display_name, "good")
	if Game.staff != null:
		Game.staff.returned += 1
	_finish()


# --- Safari tour -------------------------------------------------------------

func _process_tour(dt: float) -> void:
	var map := Game.map
	if phase == "drive":
		status = "On tour with %d guests" % riders.size()
		var done := _drive(dt, TOUR_SPEED)
		for v in riders:
			if is_instance_valid(v):
				v.position = position
		if done:
			var drops := map.access_cells(home, "visitor")
			var drop := map.entrance_cell if drops.is_empty() else drops[0]
			for v in riders:
				if is_instance_valid(v) and not v.dead:
					v.finish_tour(drop)
			riders.clear()
			phase = "wait"
			_timer = 0.0
		return
	# Waiting at the station.
	_repath -= dt
	if _repath <= 0.0:
		_repath = 1.0
		var starts := map.access_cells(home, "track")
		_tour_start = ParkMap.NO_CELL if starts.is_empty() else starts[0]
		home.tour_open = _tour_start != ParkMap.NO_CELL and map.tour_route(_tour_start).size() >= 6 and not map.access_cells(home, "visitor").is_empty()
		if _tour_start != ParkMap.NO_CELL and _flat_dist(map.cell_center(_tour_start)) > 1.0:
			position = map.cell_center(_tour_start)
	if not home.tour_open:
		status = "No track: join tour track to this station"
		return
	status = "Boarding (%d waiting)" % home.queue.size()
	if home.queue.is_empty():
		_timer = 0.0
		return
	_timer += dt
	if home.queue.size() >= TOUR_SEATS or _timer > 10.0:
		while riders.size() < TOUR_SEATS and not home.queue.is_empty():
			var v: Visitor = home.queue.pop_front()
			if is_instance_valid(v) and not v.dead:
				v.board_tour(home)
				riders.append(v)
		_route.clear()
		for c in map.tour_route(_tour_start):
			_route.append(map.cell_center(c))
		phase = "drive"


# --- Mesh --------------------------------------------------------------------

static func _make_mesh(k: String) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var body := Color(0.25, 0.42, 0.25) if k == "ranger" else (Color(0.9, 0.5, 0.12) if k == "maintenance" else Color(0.9, 0.7, 0.2))
	var dark := Color(0.12, 0.12, 0.13)
	var long := 3.2 if k == "ranger" else 4.2
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.85, 0)), Vector3(1.7, 0.7, long), body)
	mb.add_box(Transform3D(Basis(), Vector3(0, 1.3, long * 0.3)), Vector3(1.6, 0.25, long * 0.35), body.darkened(0.1))
	if k == "maintenance":
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.55, 0.5)), Vector3(1.6, 0.75, 1.1), body.lightened(0.1))
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.45, -0.75)), Vector3(1.5, 0.5, 1.4), Color(0.5, 0.52, 0.55))
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.95, -0.75)), Vector3(1.3, 0.1, 1.2), Color(0.35, 0.36, 0.38))
		mb.add_box(Transform3D(Basis(), Vector3(0, 2.0, 0.5)), Vector3(0.6, 0.12, 0.25), Color(0.95, 0.75, 0.1))
	elif k == "ranger":
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.55, -0.3)), Vector3(1.6, 0.75, 1.5), body.lightened(0.1))
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.6, 0.47)), Vector3(1.4, 0.5, 0.05), Color(0.6, 0.75, 0.85))
		mb.add_box(Transform3D(Basis(), Vector3(0, 2.0, -0.3)), Vector3(0.5, 0.12, 0.25), Color(0.9, 0.5, 0.1))
	else:
		# Open-topped, with a canopy and two rows of seats.
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				mb.add_box(Transform3D(Basis(), Vector3(sx * 0.78, 1.75, -0.4 + sz * 1.2)), Vector3(0.08, 1.1, 0.08), dark)
		mb.add_box(Transform3D(Basis(), Vector3(0, 2.32, -0.4)), Vector3(1.8, 0.08, 2.7), Color(0.2, 0.5, 0.3))
		for sz: float in [-0.9, 0.3]:
			mb.add_box(Transform3D(Basis(), Vector3(0, 1.4, sz)), Vector3(1.5, 0.4, 0.5), Color(0.5, 0.3, 0.2))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_box(Transform3D(Basis(), Vector3(sx * 0.85, 0.42, sz * long * 0.32)), Vector3(0.32, 0.84, 0.84), dark)
	return mb.commit()
