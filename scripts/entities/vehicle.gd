class_name Vehicle
extends Node3D
## A jeep. Ranger jeeps take jobs from Staff (tranquilize and return an
## escaped dinosaur, treat a sick one); maintenance trucks repair fences and
## fix broken-down buildings. Tour jeeps carry guests
## around the safari track from their station. Jeeps drive over any dry land
## and pass through fences (rangers use the gates).
##
## The route is still the pathfinding polyline. Speed eases up and down, the
## nose steers toward a point ahead of the bumper, and the body (a child of
## this node) pitches with the slope and leans in corners. Riders and cargo
## stay on the node, so they are not swung around by that lean.

const SPEED := 11.0
## Jeeps and trucks are slower off the road (and so keep to it where they can).
const OFFROAD_FACTOR := 0.6
const TOUR_SPEED := 4.5
const TOUR_SEATS := 6
const BUS_SPEED := 9.0
const BUS_SEATS := 16
const BUS_DWELL := 6.0

var profile: NpcProfile
var kind := "ranger"
var home: Building
var job := {}            # {"type": "repair"|"tranq"|"treat", "target": ..., "manual": bool}
var phase := ""
var status := "Idle"
var carrying: Dinosaur = null
var riders: Array[Visitor] = []
## The Player is on this tour jeep (they are not one of the riders).
var player_aboard := false

var _route: Array[Vector3] = []
var _heading := 0.0
var _timer := 0.0
var _repath := 0.0
var _parked := false
var _tour_start := ParkMap.NO_CELL
var _stop_i := -1        # bus: index in Staff.bus_route of the stop it is heading for
var _stop: Building = null
var _speed := 0.0
var _speed_prev := 0.0
var _yaw_rate := 0.0
var _pitch := 0.0
var _roll := 0.0
var _body: MeshInstance3D

static var _meshes := {}


func setup(k: String, station: Building) -> void:
	kind = k
	home = station
	profile = driver_profile(k)
	_body = _model(k, profile)
	add_child(_body)
	position = Game.map.cell_center(_park_cell())
	phase = "wait" if k == "tour" else ""


## World-space eye of the reserved passenger seat, including suspension travel.
func passenger_mount() -> Transform3D:
	var eye := RideModels.SHUTTLE_EYE if kind == "bus" else RideModels.SAFARI_EYE
	return _body.global_transform * Transform3D(Basis(), eye)


func passenger_eye() -> Vector3:
	return passenger_mount().origin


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
			if kind == "bus":
				v.leave_bus(cell())
			else:
				v.finish_tour(Game.map.entrance_cell)
	riders.clear()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta) * Player.work_boost(self)   # faster for a while after a chat with the owner
	if dt <= 0.0:
		return
	if kind == "tour":
		_process_tour(dt)
	elif kind == "bus":
		_process_bus(dt)
	else:
		_process_ranger(dt)
	if _route.is_empty():
		_speed = move_toward(_speed, 0.0, _brake_rate() * dt)
		_yaw_rate = lerpf(_yaw_rate, 0.0, clampf(dt * 5.0, 0.0, 1.0))
	_pose(dt)
	if carrying != null and is_instance_valid(carrying):
		carrying.position = position
	if kind == "tour" or kind == "bus":
		for v in riders:
			if is_instance_valid(v):
				v.position = position


# --- Driving -----------------------------------------------------------------

func _park_cell() -> Vector2i:
	var kind_wanted := "track" if kind == "tour" else "dino"
	# Staff vehicles park on a road beside their building if there is one.
	var cells := Game.map.access_cells(home, "road") if kind != "tour" else ([] as Array[Vector2i])
	if cells.is_empty():
		cells = Game.map.access_cells(home, kind_wanted)
	if cells.is_empty():
		return Game.map.nearest_walkable(home.origin + Vector2i(-1, 0), 6)
	return cells[home.get_instance_id() % cells.size()] if kind != "tour" else cells[0]


func _go_to(c: Vector2i) -> bool:
	_route = Game.map.vehicle_route(cell(), c)
	if _route.size() > 1:
		_route.pop_front()
	return not _route.is_empty()


## Advances along the route. Returns true when the route is finished.
## The position stays on the polyline; speed and heading are what changed.
func _drive(dt: float, speed: float) -> bool:
	# A point we are already standing on must be dropped even with no speed,
	# or braking to a stop leaves the route one step long and the vehicle never arrives.
	while not _route.is_empty():
		var here := _route[0]
		if Vector2(here.x - position.x, here.z - position.z).length() > 0.08:
			break
		position.x = here.x
		position.z = here.z
		_route.pop_front()
	if _route.is_empty():
		return true
	var offroad := kind != "tour" and not Game.map.is_road(cell())
	if offroad:
		speed *= OFFROAD_FACTOR
	var aim := _aim_point()
	var flat := Vector2(aim.x - position.x, aim.z - position.z)
	var err := 0.0
	if flat.length() > 0.05:
		err = wrapf(atan2(flat.x, flat.y) - _heading, -PI, PI)
	var remain := _route_left()
	var corner := clampf(absf(err) / 1.15, 0.0, 1.0)
	var top := speed * lerpf(1.0, 0.42, corner * corner)
	var stop_v := sqrt(maxf(0.0, 2.0 * _brake_rate() * remain))
	top = minf(top, stop_v)
	if remain > 2.0:
		top = maxf(top, minf(speed * 0.34, stop_v))
	var rate := (_accel_rate() if top >= _speed else _brake_rate()) * (0.65 if offroad else 1.0)
	_speed = move_toward(_speed, top, rate * dt)
	if _speed < 1.1 and absf(err) > 0.01:
		# At a crawl the wheels can be turned before the vehicle rolls.
		_heading += err
		_yaw_rate = 0.0
	else:
		var max_yaw := clampf(0.45 + _speed * 0.7 / _wheelbase(), 0.45, 2.8)
		var yaw := clampf(err, -max_yaw * dt, max_yaw * dt)
		_heading += yaw
		_yaw_rate = yaw / maxf(dt, 0.001)
	var budget := _speed * dt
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
			budget = 0.0
	return _route.is_empty()


func _accel_rate() -> float:
	match kind:
		"bus":
			return 4.5
		"maintenance":
			return 5.5
		"tour":
			return 3.5
		_:
			return 8.0


func _brake_rate() -> float:
	match kind:
		"bus":
			return 8.0
		"maintenance":
			return 10.0
		_:
			return 14.0


## Distance between the axles. The mesh lengths are in tools/environment/prepare.py.
func _wheelbase() -> float:
	match kind:
		"bus":
			return 5.0
		"tour":
			return 3.3
		"maintenance":
			return 3.0
		_:
			return 2.55


func _track() -> float:
	return 2.05 if kind == "bus" else 1.6


## A point ahead along the route, so the nose starts turning before the corner.
func _aim_point() -> Vector3:
	var want := 1.8 + _speed * 0.25
	var prev := position
	for p: Vector3 in _route:
		var step := Vector2(p.x - prev.x, p.z - prev.z)
		var d := step.length()
		if d >= want and d > 0.001:
			var t := want / d
			return Vector3(prev.x + (p.x - prev.x) * t, 0.0, prev.z + (p.z - prev.z) * t)
		want -= d
		prev = p
	return prev


func _route_left() -> float:
	var left := 0.0
	var prev := position
	for p: Vector3 in _route:
		left += Vector2(p.x - prev.x, p.z - prev.z).length()
		prev = p
	return left


## Drops the speed after a teleport, so the body does not keep a lean it no longer earned.
func _halt() -> void:
	_speed = 0.0
	_speed_prev = 0.0
	_yaw_rate = 0.0


## Sits the body on the ground under the wheels, plus a little dive, squat and lean.
func _pose(dt: float) -> void:
	var map := Game.map
	var fwd := Vector3(sin(_heading), 0.0, cos(_heading))
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var wb := _wheelbase()
	var tr := _track()
	var fl := position + fwd * (wb * 0.5) - right * (tr * 0.5)
	var fr := position + fwd * (wb * 0.5) + right * (tr * 0.5)
	var bl := position - fwd * (wb * 0.5) - right * (tr * 0.5)
	var br := position - fwd * (wb * 0.5) + right * (tr * 0.5)
	var yfl := map.ground_y(fl.x, fl.z)
	var yfr := map.ground_y(fr.x, fr.z)
	var ybl := map.ground_y(bl.x, bl.z)
	var ybr := map.ground_y(br.x, br.z)
	position.y = (yfl + yfr + ybl + ybr) * 0.25
	var pitch_t := atan2((ybl + ybr) - (yfl + yfr), wb * 2.0)
	var roll_t := atan2((yfr + ybr) - (yfl + ybl), tr * 2.0)
	var accel := (_speed - _speed_prev) / maxf(dt, 0.001)
	_speed_prev = _speed
	pitch_t -= clampf(accel, -9.0, 9.0) * 0.007
	roll_t -= clampf(_yaw_rate * _speed, -18.0, 18.0) * 0.0045
	pitch_t = clampf(pitch_t, -0.42, 0.42)
	roll_t = clampf(roll_t, -0.28, 0.28)
	var k := 1.0 - exp(-10.0 * dt)
	_pitch = lerpf(_pitch, pitch_t, k)
	_roll = lerpf(_roll, roll_t, k)
	if _body != null:
		_body.rotation = Vector3(_pitch, 0.0, _roll)
	rotation.y = _heading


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
			if gone or (map.edge_hp(e) >= map.edge_max_hp(e) and not map.damaged.has(e)):
				_finish()
				return
			status = "Repairing a fence"
			if phase == "go":
				if _route.is_empty() and _flat_dist(map.edge_midpoint(e)) > 5.0:
					var cs := map.edge_cells(e)
					var dest := map.nearest_walkable(cs[0], 12)
					if dest == ParkMap.NO_CELL:
						dest = map.nearest_walkable(cs[1], 12)
					if dest == ParkMap.NO_CELL or not _go_to(dest):
						# Out in a lake, or nowhere to drive to: the crew goes out
						# by boat from where they are.
						phase = "work"
						_timer = 8.0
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
						_halt()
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
		var aboard := 0
		for v in riders:
			if is_instance_valid(v):
				aboard += v.party_size()
		status = "On tour with %d guests" % aboard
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
			if player_aboard:
				player_aboard = false
				if Game.player != null and Game.player.riding == self:
					Game.player.dismount(drop)
					Game.player.say("Guide", "Thanks for riding with us!")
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
			_halt()
	if not home.tour_open:
		status = "No track: join tour track to this station"
		return
	status = "Boarding (%d waiting)" % home.queue.size()
	if home.queue.is_empty() and not player_aboard:
		_timer = 0.0
		return
	_timer += dt
	var waiting := 0
	for v in home.queue:
		if is_instance_valid(v):
			waiting += v.party_size()
	if waiting >= TOUR_SEATS or _timer > 10.0 or (player_aboard and _timer > 4.0):
		# Whole parties only: a party that won't fit waits for the next jeep.
		var seats := 0
		while not home.queue.is_empty():
			var v: Visitor = home.queue[0]
			if not is_instance_valid(v) or v.dead:
				home.queue.pop_front()
				continue
			if seats > 0 and seats + v.party_size() > TOUR_SEATS:
				break
			home.queue.pop_front()
			v.board_tour(home)
			riders.append(v)
			seats += v.party_size()
		_route.clear()
		for c in map.tour_route(_tour_start):
			_route.append(map.cell_center(c))
		phase = "drive"


# --- Bus ----------------------------------------------------------------------

func _process_bus(dt: float) -> void:
	var route := Game.staff.bus_route
	for v in riders:
		if is_instance_valid(v):
			v.position = position
	if route.size() < 2:
		status = "No route: build two Bus Stops beside paths and roads"
		if not riders.is_empty() and _route.is_empty():
			for v in riders:
				if is_instance_valid(v) and not v.dead:
					v.leave_bus(cell())
			riders.clear()
		if _route.is_empty() and Game.player != null and Game.player.riding == self:
			Game.player.dismount(cell())
		if not _route.is_empty():
			_drive(dt, BUS_SPEED)
		elif phase != "parked":
			phase = "parked"
			_go_to(_park_cell())
		return
	if phase == "dwell":
		_timer -= dt
		status = "At the stop (%d aboard)" % riders.size()
		if _timer <= 0.0:
			_next_stop(route)
		return
	if phase != "drive" or not is_instance_valid(_stop) or not route.has(_stop):
		_next_stop(route)
		return
	status = "Driving to the next stop (%d aboard)" % riders.size()
	if _drive(dt, BUS_SPEED):
		_call_at(_stop)


func _next_stop(route: Array[Building]) -> void:
	if is_instance_valid(_stop) and route.has(_stop):
		_stop_i = (route.find(_stop) + 1) % route.size()
	else:
		# Starting (or the route changed): buses spread evenly round the loop,
		# so they don't run nose to tail with long gaps between them.
		var buses: Array[Vehicle] = []
		for v in Game.staff.vehicles:
			if v.kind == "bus":
				buses.append(v)
		var k := maxi(0, buses.find(self))
		_stop_i = (k * route.size() / maxi(1, buses.size())) % route.size()
	_stop = route[_stop_i]
	phase = "drive"
	if not _go_to(Game.staff.stop_road_cell(_stop)):
		# Already there, or no way to drive there: treat it as reached.
		_call_at(_stop)


## Sets down whoever is getting off here and takes on whoever is waiting.
func _call_at(stop: Building) -> void:
	phase = "dwell"
	_timer = BUS_DWELL
	var walk := Game.staff.stop_walk_cell(stop)
	for i in range(riders.size() - 1, -1, -1):
		var v := riders[i]
		if not is_instance_valid(v) or v.dead:
			riders.remove_at(i)
		elif v.bus_to() == stop:
			riders.remove_at(i)
			v.leave_bus(walk)
	var seats := 0
	for v in riders:
		if is_instance_valid(v):
			seats += v.party_size()
	var pl := Game.player
	if pl != null and pl.busy == "bus_wait" and pl.wait_stop == stop:
		pl.board_bus(self)
	var waiting := stop.queue.duplicate()
	for v: Visitor in waiting:
		if is_instance_valid(v) and not v.dead and v.waiting_for_bus(stop):
			if seats + v.party_size() > BUS_SEATS:
				continue
			stop.queue.erase(v)
			v.board_bus()
			riders.append(v)
			seats += v.party_size()


## The stop the bus is driving to, or standing at while it dwells.
func current_stop() -> Building:
	return _stop if is_instance_valid(_stop) else null


# --- Mesh --------------------------------------------------------------------
# The chassis is shared between vehicles. Each driver has their own seated mesh.

static func driver_profile(k: String) -> NpcProfile:
	var type := Person.TYPE_DRIVER
	if k == "ranger":
		type = Person.TYPE_RANGER
	elif k == "maintenance":
		type = Person.TYPE_MECHANIC
	return NpcProfile.new(type)


static func _model(k: String, driver: NpcProfile) -> MeshInstance3D:
	if not _meshes.has(k):
		if k in ["bus", "tour"]:
			_meshes[k] = RideModels.vehicle(k == "bus")
		else:
			var shell := MeshBuilder.new()
			shell.add_art(k, Transform3D.IDENTITY)
			_meshes[k] = shell.commit()
	var body := MeshInstance3D.new()
	body.mesh = _meshes[k]
	var seat := Vector3(0.40, 1.12, 0.05)
	var offset := Vector3(0, -0.9, 0.05)
	var reach := 0.5
	if k in ["bus", "tour"]:
		seat = RideModels.SHUTTLE_DRIVER if k == "bus" else RideModels.SAFARI_DRIVER
		offset = Vector3(0, -0.87, -0.01)
		reach = 0.90
	elif k == "maintenance":
		seat = Vector3(0.42, 1.30, 0.72)
	var mb := MeshBuilder.new()
	Person.bake(mb, Transform3D(Basis(), seat + offset), driver.variant, driver.look, true, reach)
	var person := MeshInstance3D.new()
	person.mesh = mb.commit()
	body.add_child(person)
	return body
