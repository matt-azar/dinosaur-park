class_name Vehicle
extends Node3D
## A jeep. Ranger jeeps take jobs from Staff (tranquilize and return an
## escaped dinosaur, treat a sick one); maintenance trucks repair fences and
## fix broken-down buildings. Tour jeeps carry guests
## around the safari track from their station. Jeeps drive over any dry land
## and pass through fences (rangers use the gates).

const SPEED := 11.0
## Jeeps and trucks are slower off the road (and so keep to it where they can).
const OFFROAD_FACTOR := 0.6
const TOUR_SPEED := 4.5
const TOUR_SEATS := 6
const BUS_SPEED := 9.0
const BUS_SEATS := 16
const BUS_DWELL := 6.0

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
	position.y = Game.map.ground_y(position.x, position.z)
	rotation.y = _heading
	if carrying != null and is_instance_valid(carrying):
		carrying.position = position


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
func _drive(dt: float, speed: float) -> bool:
	if kind != "tour" and not Game.map.is_road(cell()):
		speed *= OFFROAD_FACTOR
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
# One mesh per kind, in the shared world material: bodies swept from their
# side profiles (_shell), wheels with tyres, rims and hubs (_wheel) under
# mudguards (_arch), glass, lamps, and liveries painted with the sign atlases
# (MeshBuilder.add_decal). Vehicles face +Z with their wheels on y = 0; the
# driver sits on the left (+X).

const _RUBBER := Color(0.1, 0.1, 0.11)
const _TRIM := Color(0.15, 0.15, 0.16)
const _STEEL := Color(0.62, 0.63, 0.65)
const _GLASS := Color(0.5, 0.66, 0.8)
const _HEAD := Color(1.0, 0.97, 0.84)
const _TAIL := Color(0.85, 0.12, 0.08)
const _AMBER := Color(1.0, 0.6, 0.1)
const _SEAT := Color(0.36, 0.25, 0.17)


static func _make_mesh(k: String) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	match k:
		"bus":
			_bus(mb)
		"maintenance":
			_truck(mb)
		"tour":
			_safari(mb)
		_:
			_jeep(mb)
	return mb.commit()


static func _at(p: Vector3) -> Transform3D:
	return Transform3D(Basis(), p)


## A body section swept across the vehicle from its side profile: `pts` are
## (half-width, y, z), in order round a convex outline.
static func _shell(mb: MeshBuilder, pts: Array[Vector3], col: Color) -> void:
	var n := pts.size()
	var mid := Vector2.ZERO
	for p in pts:
		mid += Vector2(p.y, p.z) / n
	for s: float in [-1.0, 1.0]:
		var o := Vector3(s * pts[0].x, pts[0].y, pts[0].z)
		for i in range(1, n - 1):
			mb.tri(o, Vector3(s * pts[i].x, pts[i].y, pts[i].z), Vector3(s * pts[i + 1].x, pts[i + 1].y, pts[i + 1].z), col, Vector3(s, 0, 0))
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var e := Vector2((a.y + b.y) * 0.5, (a.z + b.z) * 0.5) - mid
		mb.quad(Vector3(-a.x, a.y, a.z), Vector3(a.x, a.y, a.z), Vector3(b.x, b.y, b.z), Vector3(-b.x, b.y, b.z), col, Vector3(0, e.x, e.y))


## A wheel centred at `c`, its outer face towards `side` (+1 or -1 on X): a
## tyre with a sidewall, a dished rim and a hub.
static func _wheel(mb: MeshBuilder, c: Vector3, r: float, w: float, side: float, rim: Color) -> void:
	var b := Basis(Vector3.BACK, -PI * 0.5 * side)
	var out := Vector3(side, 0, 0)
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(Transform3D(b, c - out * w * 0.5), r, r, w, 12, _RUBBER, false)
	var face := c + out * w * 0.5
	var back := c - out * w * 0.5
	var ri := r * 0.6
	for i in 12:
		var a0 := TAU * i / 12.0
		var a1 := TAU * (i + 1) / 12.0
		var d0 := Vector3(0, sin(a0), cos(a0))
		var d1 := Vector3(0, sin(a1), cos(a1))
		mb.quad(face + d0 * r, face + d1 * r, face + d1 * ri, face + d0 * ri, Color(0.17, 0.17, 0.18), out)
		mb.tri(back, back + d0 * r, back + d1 * r, _RUBBER, -out)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(Transform3D(b, face - out * 0.08), ri, ri * 0.86, 0.06, 8, rim)
	mb.add_cylinder(Transform3D(b, face - out * 0.03), r * 0.2, r * 0.13, 0.07, 6, rim.lightened(0.25))
	mb.mat = keep


## A mudguard arching over a wheel at `c` (radius r, width w) on `side`.
static func _arch(mb: MeshBuilder, c: Vector3, r: float, w: float, side: float, col: Color) -> void:
	var x0 := Vector3(c.x - side * (w * 0.5 + 0.04), c.y, c.z)
	var x1 := Vector3(c.x + side * (w * 0.5 + 0.07), c.y, c.z)
	var ro := r + 0.14
	var ri := r + 0.06
	for i in 5:
		var a0 := PI * (0.06 + 0.88 * i / 5.0)
		var a1 := PI * (0.06 + 0.88 * (i + 1) / 5.0)
		var d0 := Vector3(0, sin(a0), -cos(a0))
		var d1 := Vector3(0, sin(a1), -cos(a1))
		mb.quad(x0 + d0 * ro, x1 + d0 * ro, x1 + d1 * ro, x0 + d1 * ro, col, d0 + d1)
		mb.quad(x1 + d0 * ri, x1 + d0 * ro, x1 + d1 * ro, x1 + d1 * ri, col, Vector3(side, 0, 0))


## Four wheels under mudguards, at z = front and z = rear.
static func _wheels(mb: MeshBuilder, wx: float, front: float, rear: float, r: float, w: float, rim: Color, guard: Color) -> void:
	for s: float in [-1.0, 1.0]:
		for z: float in [front, rear]:
			var c := Vector3(s * wx, r, z)
			_wheel(mb, c, r, w, s, rim)
			mb.mat = Tex.S_PLAIN
			_arch(mb, c, r, w, s, guard)


## The same picture on both flanks, `x` out from the middle.
static func _side_decals(mb: MeshBuilder, x: float, y: float, z: float, w: float, h: float, col: Color, icon: int) -> void:
	mb.add_decal(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x + 0.012, y, z)), w, h, col, icon)
	mb.add_decal(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-x - 0.012, y, z)), w, h, col, icon)


## A round lamp at `p` looking along +Z (`dir` 1) or -Z (`dir` -1).
static func _lamp(mb: MeshBuilder, p: Vector3, r: float, col: Color, dir: float) -> void:
	var keep := mb.mat
	var b := Basis(Vector3.RIGHT, PI * 0.5 * dir)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(Transform3D(b, p), r * 1.2, r * 1.2, 0.05, 8, _TRIM)
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(Transform3D(b, p), r, r * 0.9, 0.08, 8, col)
	mb.mat = keep


## A seat: cushion top at `top`, `w` wide, centred at z, its back behind.
static func _seat(mb: MeshBuilder, x: float, top: float, z: float, w: float, col: Color) -> void:
	mb.add_box(_at(Vector3(x, top - 0.08, z)), Vector3(w, 0.16, 0.5), col)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(x, top + 0.26, z - 0.27)), Vector3(w, 0.55, 0.12), col.darkened(0.1))


## A driver sitting on a seat whose cushion top is at `seat` (height, z).
static func _driver(mb: MeshBuilder, type: int, x: float, seat: Vector2, look: Vector4i) -> void:
	Person.bake(mb, _at(Vector3(x, seat.x - 0.9, seat.y + 0.05)), type, look, true, 0.5)


## A steering wheel, `p` its centre, tilted towards the driver.
static func _steering(mb: MeshBuilder, p: Vector3) -> void:
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, -1.0), p), 0.17, 0.17, 0.04, 8, _TRIM)
	mb.add_beam(p, p + Vector3(0, -0.12, 0.25), 0.05, 0.05, _TRIM)


## Ranger jeep: an open-topped four-by-four in olive green with a sand band,
## a roll cage carrying a canvas top and a roof rack, a bull bar, a covered
## spare on the tailgate and the park's footprint on the doors and bonnet.
static func _jeep(mb: MeshBuilder) -> void:
	var body := Color(0.3, 0.41, 0.26)
	var sand := Color(0.8, 0.72, 0.53)
	var canvas := Color(0.72, 0.64, 0.46)
	mb.mat = Tex.S_METAL
	# Floor pan and sills, bonnet, and the tub's sides and tail.
	_shell(mb, [Vector3(0.84, 0.48, -1.74), Vector3(0.86, 0.86, -1.76), Vector3(0.86, 0.86, 1.8), Vector3(0.8, 0.5, 1.8)], body.darkened(0.15))
	_shell(mb, [Vector3(0.85, 0.86, 0.62), Vector3(0.85, 1.2, 0.62), Vector3(0.82, 1.17, 1.62), Vector3(0.79, 1.04, 1.83), Vector3(0.79, 0.86, 1.83)], body)
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.83, 1.04, -0.57)), Vector3(0.06, 0.36, 2.38), body)
	mb.add_box(_at(Vector3(0, 1.04, -1.73)), Vector3(1.6, 0.36, 0.06), body)
	# The sand band along the flanks and the badges on the doors and bonnet.
	mb.mat = Tex.S_PLAIN
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.87, 0.93, 0.03)), Vector3(0.03, 0.08, 3.5), sand)
	_side_decals(mb, 0.86, 1.05, 0.1, 0.34, 0.26, body.darkened(0.25), Tex.SIGN_TRACK)
	_side_decals(mb, 0.86, 1.06, -1.15, 0.8, 0.2, body, Tex.SIGN_TEXT)
	mb.add_decal(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5 + 0.03), Vector3(0, 1.205, 1.15)), 0.5, 0.5, body, Tex.SIGN_TRACK)
	# Seats, the dashboard and the driver.
	_seat(mb, 0.4, 1.12, 0.05, 0.56, _SEAT)
	_seat(mb, -0.4, 1.12, 0.05, 0.56, _SEAT)
	_seat(mb, 0, 1.12, -1.15, 1.5, _SEAT)
	mb.add_box(_at(Vector3(0, 1.26, 0.6)), Vector3(1.62, 0.14, 0.18), _TRIM)
	_steering(mb, Vector3(0.4, 1.42, 0.45))
	_driver(mb, Person.TYPE_RANGER, 0.4, Vector2(1.12, 0.05), Vector4i(1, 0, 1, 2))
	# Windscreen in its frame, a light bar on top, mirrors.
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.8, 1.2, 0.72), Vector3(s * 0.78, 1.86, 0.58), 0.06, 0.06, body.darkened(0.2))
		mb.add_beam(Vector3(s * 0.83, 1.22, 0.7), Vector3(s * 1.0, 1.32, 0.66), 0.04, 0.04, _TRIM)
		mb.add_box(_at(Vector3(s * 1.02, 1.36, 0.66)), Vector3(0.06, 0.16, 0.2), _TRIM)
	mb.add_beam(Vector3(-0.8, 1.86, 0.58), Vector3(0.8, 1.86, 0.58), 0.07, 0.07, body.darkened(0.2))
	mb.mat = Tex.S_GLASS
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0, 1.53, 0.65)), Vector3(1.5, 0.6, 0.02), _GLASS)
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(Vector3(0, 1.94, 0.56)), Vector3(0.9, 0.08, 0.16), _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.34, 2.03, 0.56)), Vector3(0.18, 0.1, 0.12), _AMBER)
	# Roll cage: a hoop behind the front seats and one at the tail, joined
	# along the top, with a canvas top over the back and a rack on it.
	mb.mat = Tex.S_METAL
	for z: float in [-0.35, -1.66]:
		for s: float in [-1.0, 1.0]:
			mb.add_beam(Vector3(s * 0.79, 1.2, z), Vector3(s * 0.76, 2.0, z), 0.07, 0.07, _TRIM)
		mb.add_beam(Vector3(-0.76, 2.0, z), Vector3(0.76, 2.0, z), 0.07, 0.07, _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.77, 1.86, 0.58), Vector3(s * 0.76, 2.0, -0.35), 0.06, 0.06, _TRIM)
		mb.add_beam(Vector3(s * 0.76, 2.0, -0.35), Vector3(s * 0.76, 2.0, -1.66), 0.06, 0.06, _TRIM)
	mb.mat = Tex.S_STRIPE
	mb.add_box(_at(Vector3(0, 2.05, -1.0)), Vector3(1.6, 0.06, 1.42), canvas)
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.62, 2.16, -0.4), Vector3(s * 0.62, 2.16, -1.62), 0.05, 0.05, _TRIM)
	mb.add_box(_at(Vector3(0.25, 2.22, -1.2)), Vector3(0.3, 0.3, 0.42), Color(0.34, 0.4, 0.22))
	mb.add_box(_at(Vector3(-0.2, 2.18, -0.8)), Vector3(0.62, 0.2, 0.5), Color(0.25, 0.3, 0.2))
	# Grille, lamps, bull bar, bumpers.
	mb.add_box(_at(Vector3(0, 0.98, 1.835)), Vector3(0.7, 0.28, 0.03), _TRIM)
	mb.mat = Tex.S_PLAIN
	for i in 5:
		mb.add_box(_at(Vector3(-0.24 + i * 0.12, 0.98, 1.85)), Vector3(0.05, 0.26, 0.03), body.darkened(0.3))
	for s: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(s * 0.56, 1.0, 1.82), 0.1, _HEAD, 1.0)
		mb.add_box(_at(Vector3(s * 0.7, 1.0, -1.77)), Vector3(0.14, 0.2, 0.04), _TAIL)
	mb.mat = Tex.S_METAL
	mb.add_box(_at(Vector3(0, 0.62, 1.9)), Vector3(1.76, 0.18, 0.16), _TRIM)
	mb.add_box(_at(Vector3(0, 0.62, -1.82)), Vector3(1.7, 0.16, 0.14), _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.42, 0.7, 1.98), Vector3(s * 0.42, 1.2, 1.98), 0.07, 0.07, _STEEL)
	mb.add_beam(Vector3(-0.5, 1.2, 1.98), Vector3(0.5, 1.2, 1.98), 0.07, 0.07, _STEEL)
	mb.add_beam(Vector3(-0.42, 0.95, 1.99), Vector3(0.42, 0.95, 1.99), 0.06, 0.06, _STEEL)
	# Spare wheel on the tailgate under a canvas cover with the badge.
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 1.08, -1.76)), 0.36, 0.34, 0.22, 10, canvas.darkened(0.1))
	mb.add_decal(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.08, -1.99)), 0.36, 0.36, body.darkened(0.2), Tex.SIGN_TRACK)
	_wheels(mb, 0.8, 1.18, -1.15, 0.42, 0.3, _STEEL, body.darkened(0.35))


## Maintenance truck: an orange pickup with a white roof, open side windows
## (the mechanic shows at the wheel), a dropside bed with toolboxes, fence
## rails and cones, a ladder on a rack, a beacon bar and hazard chevrons.
static func _truck(mb: MeshBuilder) -> void:
	var body := Color(0.92, 0.5, 0.12)
	var white := Color(0.92, 0.91, 0.88)
	var grey := Color(0.52, 0.54, 0.57)
	mb.mat = Tex.S_METAL
	# Chassis and cab, to the waistline.
	_shell(mb, [Vector3(0.84, 0.52, -2.3), Vector3(0.86, 0.98, -2.3), Vector3(0.86, 0.98, 2.3), Vector3(0.82, 0.55, 2.3)], _TRIM)
	_shell(mb, [Vector3(0.9, 0.98, 0.3), Vector3(0.9, 1.48, 0.3), Vector3(0.9, 1.48, 1.58), Vector3(0.86, 1.4, 2.26), Vector3(0.84, 1.2, 2.34), Vector3(0.84, 0.98, 2.34)], body)
	# The cab's upper half: back wall, roof, pillars and windscreen.
	mb.add_box(_at(Vector3(0, 1.84, 0.33)), Vector3(1.8, 0.72, 0.06), body)
	mb.add_box(_at(Vector3(0, 2.22, 0.73)), Vector3(1.8, 0.07, 0.94), white)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.87, 1.48, 1.58), Vector3(s * 0.87, 2.2, 1.18), 0.07, 0.07, body)
		mb.add_beam(Vector3(s * 0.88, 1.5, 1.5), Vector3(s * 1.04, 1.6, 1.5), 0.04, 0.04, _TRIM)
		mb.add_box(_at(Vector3(s * 1.06, 1.68, 1.5)), Vector3(0.05, 0.22, 0.16), _TRIM)
	mb.mat = Tex.S_GLASS
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, 1.86, 1.4)), Vector3(1.64, 0.76, 0.02), _GLASS)
	mb.add_box(_at(Vector3(0, 1.9, 0.3)), Vector3(1.2, 0.36, 0.02), _GLASS)
	# Beacon bar.
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(Vector3(0, 2.3, 0.6)), Vector3(1.1, 0.08, 0.2), _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.42, 2.39, 0.6)), Vector3(0.22, 0.12, 0.16), _AMBER)
	mb.add_box(_at(Vector3(0, 2.38, 0.6)), Vector3(0.36, 0.1, 0.12), white)
	# Livery: a white band, the wrench on the doors, fleet lettering.
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.915, 1.14, 0.0)), Vector3(0.03, 0.07, 4.5), white)
	_side_decals(mb, 0.9, 1.3, 0.95, 0.34, 0.28, body, Tex.SIGN_WRENCH)
	_side_decals(mb, 0.89, 1.3, -1.05, 1.0, 0.22, grey, Tex.SIGN_TEXT)
	# Inside: seat, dash, wheel and the mechanic.
	_seat(mb, 0, 1.3, 0.72, 1.6, _TRIM.lightened(0.2))
	mb.add_box(_at(Vector3(0, 1.56, 1.52)), Vector3(1.7, 0.14, 0.18), _TRIM)
	_steering(mb, Vector3(0.42, 1.68, 1.33))
	_driver(mb, Person.TYPE_MECHANIC, 0.42, Vector2(1.3, 0.72), Vector4i(2, 1, 3, 0))
	# Dropside bed: floor, sides, tailgate with chevrons.
	mb.mat = Tex.S_METAL
	mb.add_box(_at(Vector3(0, 1.04, -0.98)), Vector3(1.76, 0.1, 2.6), grey.darkened(0.2))
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.86, 1.28, -0.98)), Vector3(0.06, 0.42, 2.6), grey)
	mb.add_box(_at(Vector3(0, 1.28, -2.26)), Vector3(1.66, 0.42, 0.06), grey)
	mb.add_decal(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 1.28, -2.3)), 1.5, 0.36, Color(0.95, 0.78, 0.15), Tex.SIGN_HAZARD)
	# Load: toolboxes behind the cab, a bundle of fence rails, cones, a reel.
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.6, 1.34, 0.0)), Vector3(0.44, 0.5, 0.5), Color(0.82, 0.12, 0.1) if s > 0.0 else grey.darkened(0.3))
	for i in 3:
		var y := 1.16 + (i % 2) * 0.08
		mb.add_beam(Vector3(-0.32 + i * 0.12, y, -0.4), Vector3(-0.32 + i * 0.12, y, -2.15), 0.1, 0.1, Color(0.55, 0.58, 0.6))
	mb.mat = Tex.S_PLAIN
	for z: float in [-1.6, -1.95]:
		mb.add_cylinder(_at(Vector3(0.48, 1.09, z)), 0.14, 0.02, 0.4, 6, Color(1.0, 0.45, 0.08))
	mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0.16, 1.4, -0.75)), 0.25, 0.25, 0.32, 8, Color(0.2, 0.36, 0.2))
	# Ladder rack over the bed, a ladder on it.
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.84, 1.5, -2.2), Vector3(s * 0.84, 2.36, -2.2), 0.05, 0.05, _STEEL)
		mb.add_beam(Vector3(s * 0.84, 2.36, -2.2), Vector3(s * 0.84, 2.36, 0.5), 0.05, 0.05, _STEEL)
	mb.add_beam(Vector3(-0.84, 2.36, -2.2), Vector3(0.84, 2.36, -2.2), 0.05, 0.05, _STEEL)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.22, 2.43, 0.7), Vector3(s * 0.22, 2.43, -2.3), 0.05, 0.07, Color(0.82, 0.84, 0.86))
	for i in 5:
		var z := 0.4 - i * 0.62
		mb.add_beam(Vector3(-0.22, 2.43, z), Vector3(0.22, 2.43, z), 0.035, 0.035, Color(0.82, 0.84, 0.86))
	# Front and back.
	mb.add_box(_at(Vector3(0, 1.12, 2.35)), Vector3(1.0, 0.3, 0.03), _TRIM)
	mb.mat = Tex.S_PLAIN
	for i in 4:
		mb.add_box(_at(Vector3(0, 1.0 + i * 0.08, 2.365)), Vector3(0.96, 0.025, 0.02), _STEEL)
	for s: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(s * 0.64, 1.18, 2.33), 0.11, _HEAD, 1.0)
		mb.add_box(_at(Vector3(s * 0.66, 0.95, 2.36)), Vector3(0.14, 0.07, 0.03), _AMBER)
		mb.add_box(_at(Vector3(s * 0.74, 0.86, -2.33)), Vector3(0.16, 0.2, 0.05), _TAIL)
	mb.mat = Tex.S_METAL
	mb.add_box(_at(Vector3(0, 0.66, 2.42)), Vector3(1.8, 0.2, 0.16), _STEEL.darkened(0.2))
	mb.add_box(_at(Vector3(0, 0.66, -2.36)), Vector3(1.74, 0.18, 0.14), _TRIM)
	_wheels(mb, 0.84, 1.48, -1.38, 0.45, 0.32, _STEEL.lightened(0.1), _TRIM)


## Safari truck: open sides, three rows of seats stepping up towards the
## back under a striped canvas canopy, teal with a cream band, a long-necked
## dinosaur on each flank, the driver at the front.
static func _safari(mb: MeshBuilder) -> void:
	var body := Color(0.13, 0.46, 0.46)
	var cream := Color(0.93, 0.89, 0.76)
	mb.mat = Tex.S_METAL
	_shell(mb, [Vector3(0.92, 0.52, -2.5), Vector3(0.95, 1.02, -2.52), Vector3(0.95, 1.02, 2.5), Vector3(0.9, 0.55, 2.5)], body.darkened(0.25))
	_shell(mb, [Vector3(0.94, 1.02, 1.02), Vector3(0.94, 1.42, 1.02), Vector3(0.9, 1.38, 2.22), Vector3(0.86, 1.22, 2.5), Vector3(0.86, 1.02, 2.5)], body)
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.92, 1.24, -0.74)), Vector3(0.06, 0.44, 3.56), body)
	mb.add_box(_at(Vector3(0, 1.24, -2.5)), Vector3(1.8, 0.44, 0.06), body)
	# Cream band, the dinosaur and lettering on the flanks, badge on the bonnet.
	mb.mat = Tex.S_PLAIN
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.965, 1.08, 0.0)), Vector3(0.03, 0.08, 4.96), cream)
		mb.add_box(_at(Vector3(s * 0.96, 0.62, -0.05)), Vector3(0.18, 0.05, 1.5), _TRIM)
	_side_decals(mb, 0.95, 1.26, -1.4, 0.44, 0.4, body, Tex.SIGN_DINO)
	_side_decals(mb, 0.95, 1.28, -0.45, 1.0, 0.26, body, Tex.SIGN_TEXT)
	mb.add_decal(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5 + 0.03), Vector3(0, 1.405, 1.7)), 0.56, 0.56, body, Tex.SIGN_TRACK)
	# Seats stepping up, the driver at the front left.
	_seat(mb, 0.0, 1.36, 0.55, 1.7, _SEAT)
	mb.add_box(_at(Vector3(0, 1.12, -0.5)), Vector3(1.78, 0.2, 0.8), body.darkened(0.3))
	_seat(mb, 0.0, 1.56, -0.5, 1.7, _SEAT)
	mb.add_box(_at(Vector3(0, 1.22, -1.6)), Vector3(1.78, 0.4, 0.8), body.darkened(0.3))
	_seat(mb, 0.0, 1.76, -1.6, 1.7, _SEAT)
	mb.add_box(_at(Vector3(0, 1.5, 1.08)), Vector3(1.8, 0.16, 0.2), _TRIM)
	_steering(mb, Vector3(0.42, 1.66, 0.92))
	_driver(mb, Person.TYPE_DRIVER, 0.42, Vector2(1.36, 0.55), Vector4i(0, 0, 2, 1))
	# Windscreen.
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.88, 1.42, 1.12), Vector3(s * 0.88, 2.05, 1.0), 0.06, 0.06, _TRIM)
	mb.add_beam(Vector3(-0.88, 2.05, 1.0), Vector3(0.88, 2.05, 1.0), 0.06, 0.06, _TRIM)
	mb.mat = Tex.S_GLASS
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.19), Vector3(0, 1.74, 1.06)), Vector3(1.7, 0.58, 0.02), _GLASS)
	# Canopy on six posts, with grab rails along the open sides.
	mb.mat = Tex.S_METAL
	for z: float in [0.95, -0.95, -2.42]:
		for s: float in [-1.0, 1.0]:
			mb.add_beam(Vector3(s * 0.9, 1.44, z), Vector3(s * 0.9, 2.62, z), 0.07, 0.07, _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.9, 1.85, 0.95), Vector3(s * 0.9, 1.85, -2.42), 0.05, 0.05, _STEEL)
	mb.mat = Tex.S_CANVAS
	mb.add_box(_at(Vector3(0, 2.66, -0.72)), Vector3(2.02, 0.07, 3.76), body.lightened(0.05))
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 1.0, 2.56, -0.72)), Vector3(0.03, 0.16, 3.76), body.lightened(0.05))
	# Front: grille, lamps, bull bar with spotlights; spare at the back.
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(Vector3(0, 1.12, 2.52)), Vector3(0.84, 0.3, 0.03), _TRIM)
	for i in 6:
		mb.add_box(_at(Vector3(-0.3 + i * 0.12, 1.12, 2.535)), Vector3(0.05, 0.28, 0.02), body.darkened(0.4))
	for s: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(s * 0.64, 1.16, 2.5), 0.11, _HEAD, 1.0)
		_lamp(mb, Vector3(s * 0.32, 1.5, 2.72), 0.08, _HEAD, 1.0)
		mb.add_box(_at(Vector3(s * 0.76, 1.0, -2.54)), Vector3(0.14, 0.2, 0.04), _TAIL)
	mb.mat = Tex.S_METAL
	mb.add_box(_at(Vector3(0, 0.66, 2.6)), Vector3(1.9, 0.2, 0.16), _TRIM)
	mb.add_box(_at(Vector3(0, 0.66, -2.56)), Vector3(1.84, 0.18, 0.14), _TRIM)
	for s: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(s * 0.5, 0.74, 2.68), Vector3(s * 0.5, 1.44, 2.68), 0.07, 0.07, _STEEL)
	mb.add_beam(Vector3(-0.58, 1.44, 2.68), Vector3(0.58, 1.44, 2.68), 0.07, 0.07, _STEEL)
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 1.16, -2.53)), 0.4, 0.4, 0.24, 12, _RUBBER)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 1.16, -2.7)), 0.22, 0.2, 0.06, 8, _STEEL)
	_wheels(mb, 0.86, 1.6, -1.55, 0.46, 0.32, cream, body.darkened(0.4))


## Park bus: a rounded single-decker in blue and cream with an orange
## stripe, a long window band, a destination board, doors on the right
## (-X) and the park's footprint on the flanks.
static func _bus(mb: MeshBuilder) -> void:
	var blue := Color(0.18, 0.42, 0.72)
	var cream := Color(0.93, 0.9, 0.8)
	var stripe := Color(0.95, 0.55, 0.12)
	mb.mat = Tex.S_METAL
	_shell(mb, [Vector3(1.1, 0.42, -3.78), Vector3(1.12, 1.42, -3.8), Vector3(1.12, 1.42, 3.82), Vector3(1.1, 0.62, 3.86), Vector3(1.08, 0.42, 3.8)], blue)
	_shell(mb, [Vector3(1.12, 1.42, -3.8), Vector3(1.06, 2.86, -3.74), Vector3(1.0, 2.98, -3.58), Vector3(1.0, 2.98, 3.36), Vector3(1.06, 2.76, 3.64), Vector3(1.12, 1.42, 3.82)], cream)
	# Roof: air conditioning and a hatch.
	mb.add_box(_at(Vector3(0, 3.08, -1.6)), Vector3(1.4, 0.2, 1.7), _STEEL.lightened(0.15))
	mb.add_box(_at(Vector3(0, 3.02, 1.4)), Vector3(0.7, 0.08, 0.7), _STEEL)
	# Window band with pillars, a stripe under it, the lower-side badge.
	mb.mat = Tex.S_GLASS
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 1.1, 2.1, -0.36)), Vector3(0.03, 0.86, 6.2), _GLASS)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(0, 2.05, 3.75)), Vector3(2.0, 1.1, 0.03), _GLASS)
	mb.add_box(_at(Vector3(0, 2.2, -3.8)), Vector3(1.7, 0.8, 0.03), _GLASS)
	mb.mat = Tex.S_PLAIN
	for s: float in [-1.0, 1.0]:
		for i in 6:
			mb.add_box(_at(Vector3(s * 1.115, 2.1, -3.2 + i * 1.12)), Vector3(0.03, 0.86, 0.1), _TRIM)
		mb.add_box(_at(Vector3(s * 1.13, 1.48, 0.01)), Vector3(0.03, 0.1, 7.6), stripe)
	_side_decals(mb, 1.12, 0.95, -0.9, 0.5, 0.5, blue, Tex.SIGN_TRACK)
	_side_decals(mb, 1.12, 0.95, -2.3, 1.6, 0.32, blue, Tex.SIGN_TEXT)
	# Destination board over the windscreen.
	mb.add_box(_at(Vector3(0, 2.72, 3.65)), Vector3(1.6, 0.26, 0.04), _TRIM)
	mb.add_decal(_at(Vector3(0, 2.72, 3.675)), 1.3, 0.24, _TRIM, Tex.SIGN_TEXT)
	mb.add_decal(_at(Vector3(0.68, 2.72, 3.675)), 0.22, 0.22, _TRIM, Tex.SIGN_BUS)
	# Doors on the right (-X): glazed leaves in dark frames.
	for z: float in [2.9, 0.05]:
		mb.add_box(_at(Vector3(-1.12, 1.5, z)), Vector3(0.04, 2.0, 1.0), _TRIM)
		mb.mat = Tex.S_GLASS
		mb.add_box(_at(Vector3(-1.13, 1.6, z - 0.24)), Vector3(0.03, 1.6, 0.4), _GLASS)
		mb.add_box(_at(Vector3(-1.13, 1.6, z + 0.24)), Vector3(0.03, 1.6, 0.4), _GLASS)
		mb.mat = Tex.S_PLAIN
	# Lamps, grille, bumpers, mirrors.
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * 0.78, 0.98, 3.85)), Vector3(0.34, 0.18, 0.04), _HEAD)
		mb.add_box(_at(Vector3(s * 0.98, 0.98, 3.84)), Vector3(0.08, 0.16, 0.04), _AMBER)
		mb.add_box(_at(Vector3(s * 0.88, 1.0, -3.82)), Vector3(0.22, 0.36, 0.04), _TAIL)
		mb.add_beam(Vector3(s * 1.08, 2.5, 3.6), Vector3(s * 1.3, 2.5, 3.9), 0.04, 0.04, _TRIM)
		mb.add_box(_at(Vector3(s * 1.3, 2.3, 3.9)), Vector3(0.08, 0.36, 0.2), _TRIM)
	mb.add_box(_at(Vector3(0, 1.0, 3.86)), Vector3(1.0, 0.2, 0.03), _TRIM)
	mb.add_box(_at(Vector3(0, 0.75, -3.81)), Vector3(0.32, 0.16, 0.03), cream)
	mb.mat = Tex.S_STRIPE
	mb.add_box(_at(Vector3(0, 1.0, -3.81)), Vector3(1.2, 0.36, 0.03), _TRIM.lightened(0.1))
	mb.mat = Tex.S_METAL
	mb.add_box(_at(Vector3(0, 0.55, 3.9)), Vector3(2.24, 0.26, 0.14), _TRIM)
	mb.add_box(_at(Vector3(0, 0.55, -3.86)), Vector3(2.24, 0.26, 0.14), _TRIM)
	_wheels(mb, 0.98, 2.55, -2.35, 0.5, 0.34, _STEEL.lightened(0.1), _TRIM)
