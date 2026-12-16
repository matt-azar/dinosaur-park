class_name Vehicle
extends Node3D
## A jeep. Ranger jeeps take jobs from Staff (tranquilize and return an
## escaped dinosaur, treat a sick one); maintenance trucks repair fences and
## fix broken-down buildings. Tour jeeps carry guests
## around the safari track from their station. Jeeps drive over any dry land
## and pass through fences (rangers use the gates). A bus never crosses a
## fence, whoever drives it (`Drive.fences`, see `_go_to`).
##
## The route is the pathfinding polyline; `Drive` takes the vehicle along it
## the way a car goes (it rolls only where it points, steers through corners
## in arcs, keeps to its lane, slows and stops for what is in the way, backs
## up to turn round). The body (a child of this node) is sprung: it pitches
## with the slope, dives, squats and leans. Riders and cargo stay on the
## node, so they are not swung around by that lean.
##
## Vehicles step on the simulation's tick (`sim_tick`, called by `Fleet` in
## Sim's "vehicles" slot) and are drawn between ticks (`draw_frame`): see "On
## the tick" below and docs/perf/tick-rest.md. With the owner at the wheel a
## vehicle is his, frame by frame (`_process`).

const SPEED := 11.0
const CATCH_REACH := 7.0     # meters from a wild goat or pig at which rangers can take it
const SPAY_TIME := 10.0       # game-seconds a ranger takes to spay or neuter a dinosaur (ours)
## Jeeps and trucks are slower off the road (and so keep to it where they can).
const OFFROAD_FACTOR := 0.6
const TOUR_SPEED := 4.5
const TOUR_SEATS := 6
## Matt, 2026-12-13: "slightly faster" (it was 9 m/s).
const BUS_SPEED := 10.5
const BUS_SEATS := 16
## Guests a bus takes in all: its seats and those standing in the aisle.
const BUS_ROOM := 22
## Least seconds at a stop with the doors open (6 until 2026-12-13).
const BUS_DWELL := 4.0
## The old station's truck across open country (m/s, about 40 km/h).
const OLD_TRUCK_SPEED := 11.0

var profile: NpcProfile
var kind := "ranger"
var home: Building
var caught: Array = []   # a wild goat or pig in the back (its `Stock.to_row`), on its way to an exhibit
var job := {}            # {"type": "repair"|"tranq"|"treat"|"spay", "target": ..., "manual": bool}
var phase := ""
var status := "Idle"
var carrying: Dinosaur = null
var riders: Array[Visitor] = []
## Staff riding the bus to or from a shift, or off duty (`Commuter`, Matt,
## 2026-12-13). Untyped: one freed at a changeover is let go (`Game.live`).
var staff_riders: Array = []
## Those of them walking from the stop to the door: the bus waits for them.
var _staff_boarding: Array = []
var _staff_wait := 0.0
## The Player is on this tour jeep (they are not one of the riders).
var player_aboard := false
## The owner at the wheel (see "The owner at the wheel").
var pilot: Player = null
## --drivetest: (throttle, turn) in place of the keys.
var test_input := Vector2.INF
var _eye := Vector3(0.4, 1.7, 0.1)
## Who is aboard, drawn (see Seating): the driver at the wheel, the driver in
## the crew seat while the owner drives, and the guests in their places.
var _driver: MeshInstance3D
var _crew: MeshInstance3D
var _people: Node3D   # the passengers, a MultiMesh a person type (Seating.draw)
var _places := {}
var _aboard_key := -1
## Passengers on their way to or from their places at a stop (see "Bus doors").
var _doors: Array[Dictionary] = []
var _door_parties := {}
var _boarding := {}
var _door_clock := 0.0
var _door_leaves: Array[MeshInstance3D] = []
var door_open := 0.0
## Tests and pictures: keep the doors open (`--seats=bus,N,doors,open`).
var hold_door := false
var _still := 0.0

var _route: Array[Vector3] = []
var _heading := 0.0
var _timer := 0.0
var _repath := 0.0
var _parked := false
## Its bay in its building's garage (`Garage`): the one it is driving into or
## stands in (-1: none). `_berthed`: standing in it, or backing out of it.
var _bay := -1
var _berthed := false
var _docking := false     # driving the last bit into its bay (Drive.dock)
var _tour_start := ParkMap.NO_CELL
var _new_bus := false   # new at the depot, until the first drive
var _stop_i := -1        # bus: index in its line's stops of the stop it is heading for
var _stop: Building = null
var _leg_t := 0.0        # bus: game-seconds since it left `_leg_from` (BusLines.learn_leg)
var _leg_from: Building = null
var _held := 0.0          # seconds held at this stop to keep apart from the bus ahead
var _called := false     # bus: the doors opened at `_stop` (it was reached)
var _speed := 0.0
var _speed_prev := 0.0
var _yaw_rate := 0.0
var _pitch := 0.0
var _roll := 0.0
var _pitch_v := 0.0
var _roll_v := 0.0
var _drove := false
## Steering, speed, lanes and looking out for others: see Drive.
var _wheels: WheelSet
var drive: Drive
var _body: MeshInstance3D
## Drawn between ticks (see "On the tick"): the node between its last two
## simulated places, and the heading and the body's lean of the tick before.
var _ease := Eased.new(self)
var _heading_was := 0.0
var _pitch_was := 0.0
var _roll_was := 0.0
var _heading_now := 0.0  # the heading the springs last stepped at
var _pose_tick := -1     # the last tick its heading or lean changed
var _posed := false      # the node shows the pose it came to rest in
var _calm := false       # the springs are at rest on the ground under it
var _rest := 0           # ticks it has stood calm

var _door_dt := 0.0      # game time since the passengers at the door were last drawn
var _door_wait := 0      # frames since then

static var _meshes := {}
## Every vehicle in the park, the old truck of a reserve too, in the order made.
static var all: Array[Vehicle] = []
## How near the camera a bus or tour jeep shows who is aboard (meters).
const VIEW_NEAR := Seating.SHOW_REACH * 1.2


func setup(k: String, station: Building) -> void:
	kind = k
	home = station
	profile = driver_profile(k)
	_body = _model(k, profile)
	add_child(_body)
	_driver = _body.get_child(0)
	drive = Drive.new(self)
	_wheels = WheelSet.new(k)
	_body.add_child(_wheels)
	drive.wheelbase = _wheelbase()
	drive.track = _track()
	drive.accel = _accel_rate()
	drive.brake = _brake_rate()
	match k:
		"bus":
			drive.length = 8.0
			drive.width = 2.8
			drive.lock = 0.85
			drive.gates = false   # a bus full of guests stays out of the exhibits
		"tour":
			drive.length = 5.6
			drive.width = 2.3
			drive.lock = 0.9
			drive.lanes = false
		"maintenance":
			drive.length = 4.9
			drive.width = 2.2
	if k == "old_truck":
		# The old station's truck (Outpost): nobody's, no home, a little slower.
		drive.length = 4.4
		drive.solid_trees = true
		_eye = Seating.eye(k, Seating.plan(k)["driver"])
		_driver.visible = false   # he sits at the wheel himself (Player._seated)
		return
	phase = "wait" if k == "tour" else ""
	_eye = Seating.eye(k, Seating.plan(k)["driver"])
	var bay := _garage_bay()
	if bay >= 0:
		_put_in_bay(bay)   # a new crew, or a park loaded: it starts in the garage
	else:
		position = Game.map.cell_center(_park_cell())
		drive.park_clear()
		_new_bus = kind == "bus"
		_heading = drive.heading


## Puts it standing at p facing heading h (the old truck, when it is placed or loaded).
func park_at(p: Vector3, h: float) -> void:
	position = p
	drive.heading = h
	_heading = h
	_halt()
	_pose(1.0 / 60.0)
	_pitch = 0.0
	_roll = 0.0
	_pitch_v = 0.0
	_roll_v = 0.0
	_show_pose()
	_ease.reset()


## World-space eye of the reserved passenger seat, including suspension travel.
func passenger_mount() -> Transform3D:
	return _body.global_transform * Transform3D(Basis(), Seating.eye(kind, Seating.plan(kind)["crew"]))


func passenger_eye() -> Vector3:
	return passenger_mount().origin


func has_job() -> bool:
	return not job.is_empty()


func assign(j: Dictionary) -> void:
	if pilot != null:
		pilot.say("Driver", "Boss, a job has come in. Hand her back when you can (stop, then %s)." % Keys.short("use"))
	# A job on the way home cancels a reserved bay. A truck already
	# in the doorway still needs it while backing out.
	if _bay >= 0 and not _berthed and not _docking and pilot == null:
		_unberth()
	job = j
	phase = "go"
	_route.clear()
	_repath = 0.0
	_parked = false


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


## Called before the jeep is removed: lets go of passengers and cargo.
func dismiss() -> void:
	if pilot != null:
		pilot.leave_controls()
	drive.retire()
	if carrying != null and is_instance_valid(carrying):
		carrying.place_at(Game.map.nearest_walkable(cell()))
	carrying = null
	if not caught.is_empty() and Game.livestock != null:
		var back := Game.map.nearest_walkable(cell())
		if back != ParkMap.NO_CELL:
			Game.livestock.put(caught, back)
		caught = []
	_clear_doors()
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			if kind == "bus":
				v.leave_bus(cell())
			else:
				v.finish_tour(Game.map.entrance_cell)
	riders.clear()
	_staff_off_all(position)


# --- On the tick ---------------------------------------------------------------
# A vehicle steps on the simulation's tick and is drawn between ticks
# (docs/perf/tick-rest.md). During a tick the node stands where the simulation
# has it, so `Drive` and everything that reads `position` see the truth. When
# the frame is drawn the node is put between its last two places (`Eased`),
# turned between its last two headings and leaned between the springs' last
# two states. With the owner at the wheel it is his, frame by frame and in
# real time (`_process`): the tick leaves it alone.

func _enter_tree() -> void:
	if not all.has(self):
		all.append(self)


func _ready() -> void:
	# The fleet moves and draws crew vehicles, even when the owner rides along.
	set_process(pilot != null)


func _exit_tree() -> void:
	all.erase(self)


## The system: every vehicle's tick, then every vehicle drawn (Sim slot
## "vehicles", registered by Staff when the park is built). The seating
## previews disable the node to hold it still.
class Fleet extends RefCounted:
	func sim_tick(dt: float) -> void:
		var i := 0
		while i < Vehicle.all.size():
			var v := Vehicle.all[i]
			i += 1
			if v.can_process() and not v.is_queued_for_deletion() and v.drive != null:
				v.sim_tick(dt)

	func draw_frame(delta: float, alpha: float) -> void:
		for v in Vehicle.all:
			if v.can_process() and v.drive != null:
				v.draw_frame(delta, alpha)


## The owner at the wheel: driven by the keys, in real time (paused too).
func _process(delta: float) -> void:
	if pilot == null:
		return
	_show_aboard()
	if kind == "bus":
		_show_door(delta)
		_owner_stop(minf(delta, 0.1))
		if not _doors.is_empty():
			# In real time while the owner drives (he drives paused too).
			_tick_doors(minf(delta, 0.1))
	_manual(minf(delta, 0.1))


## One tick of its crew's work: the job, the round or the tour, then the
## springs and what it carries.
func sim_tick(dt: float) -> void:
	if pilot != null:
		return
	_wheels.previous = drive.traveled
	if kind == "bus" and not _doors.is_empty():
		_door_step(dt)
	if kind == "old_truck":
		# Nobody at the wheel: it rolls to a stop where he left it.
		if absf(drive.speed) > 0.01 or absf(_pitch_v) + absf(_roll_v) > 0.001:
			drive.idle(dt)
			_heading = drive.heading
			_speed = drive.speed
			_yaw_rate = drive.yaw_rate
			_settle(dt)
		_ease.ticked()
		return
	var step := dt * Player.work_boost(self)   # faster for a while after a chat with the owner
	if kind == "tour":
		_process_tour(step)
	elif kind == "bus":
		_process_bus(step)
	else:
		_process_ranger(step)
	if not _drove:
		# Nothing to drive to this tick: roll to a stop.
		drive.idle(step)
		_heading = drive.heading
		_speed = drive.speed
		_yaw_rate = drive.yaw_rate
	_drove = false
	_settle(step)
	_carry_along()
	_ease.ticked()


## Drawn `alpha` of the way from the tick before to this one. Changes only
## what is seen: the node's place and turn, the body's lean, who sits aboard,
## the door's leaves and the passengers walking on and off.
func draw_frame(delta: float, alpha: float) -> void:
	if pilot != null:
		return   # posed where he drives it (`_manual`)
	if kind == "bus" or kind == "tour":
		# Who sits aboard is seen only from near (`Seating.SHOW_REACH`): from
		# further off they are not made again each time somebody gets on or off
		# (a full bus's passengers take tens of milliseconds to make), and the
		# passengers walking at the door are drawn afresh a few times a second.
		var near := not Eased.far(position, VIEW_NEAR)
		if kind == "bus":
			_show_door(delta)
			if _doors.is_empty():
				_door_dt = 0.0
			else:
				_door_dt += Game.sim_dt(delta)
				_door_wait += 1
				if near or _door_wait >= 4:
					_door_show(_door_dt, alpha)
					_door_dt = 0.0
					_door_wait = 0
		if near and (Sim.ticks_frame > 0 or _aboard_key < 0):
			_show_aboard()
	_ease.draw(alpha)
	_wheels.draw(drive.traveled, alpha if _ease.stamp == Sim.tick else 1.0)
	if _pose_tick == Sim.tick and alpha < 1.0:
		_posed = false
		_body.rotation = Vector3(lerpf(_pitch_was, _pitch, alpha), 0.0, lerpf(_roll_was, _roll, alpha))
		rotation.y = lerp_angle(_heading_was, _heading, alpha)
	elif not _posed:
		_show_pose()


# --- Who is aboard ------------------------------------------------------------

## Keeps the people drawn in step with who is really aboard: the guests in
## their places (rebuilt only when somebody gets on or off) and the driver at
## the wheel, or in the crew seat while the owner drives.
func _show_aboard() -> void:
	if kind == "old_truck":
		return   # he sits at the wheel himself (Player._seated): no driver is drawn
	var owner_drives := pilot != null
	if _driver.visible == owner_drives:
		_driver.visible = not owner_drives
		if owner_drives and _crew == null:
			_crew = MeshInstance3D.new()
			_crew.mesh = Seating.mesh(kind, {}, [], profile)
			_body.add_child(_crew)
		if _crew != null:
			_crew.visible = owner_drives
	if kind != "bus" and kind != "tour":
		return
	# Those still walking to their seats are drawn by the crowd until they sit.
	var k := (Seating.key(riders) * 31 + _boarding.size()) % 2147483647
	var seated: Array = []
	for x: Variant in staff_riders:
		var c := Game.live(x) as Commuter
		if c != null:
			var sitting := not _staff_boarding.has(c)
			k = (k * 31 + int(c.get_instance_id() % 1000003) + (7 if sitting else 0)) % 2147483647
			if sitting:
				seated.append(c)
	if k == _aboard_key:
		return
	_aboard_key = k
	_assign_places()
	if _people == null:
		_people = Node3D.new()
		_people.name = "Riders"
		_body.add_child(_people)
	Seating.draw(_people, kind, _places, riders, _boarding, seated)


## Gives everyone aboard a place: the guests (`Seating.assign`), then the
## staff riding along in the places left, keeping those they have.
func _assign_places() -> void:
	var keep := {}
	for x: Variant in staff_riders:
		var c := Game.live(x)
		if c != null:
			keep[c.get_instance_id()] = true
	Seating.assign(kind, _places, riders, keep)
	if not keep.is_empty():
		Seating.assign_staff(kind, _places, staff_riders)


## People aboard: the guests, counting everyone in each party, and the staff riding along.
func aboard() -> int:
	var n := 0
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			n += v.party_size()
	return n + _staff_count()


## Staff aboard the bus or walking to its door.
func _staff_count() -> int:
	var n := 0
	for x: Variant in staff_riders:
		if Game.live(x) != null:
			n += 1
	return n


## Where a guest aboard is sitting or standing, in the world (their feet).
func place_of(v: Visitor) -> Vector3:
	if not _places.has(v.get_instance_id()):
		return position
	var p := Seating.plan(kind)
	var seats: Array[Vector3] = p["seats"]
	var at: int = _places[v.get_instance_id()]
	var local := seats[at] + (p["sit"] as Vector3) if at < seats.size() else (p["stand"] as Array[Vector3])[at - seats.size()]
	return _body.global_transform * local


# --- The owner at the wheel ------------------------------------------------------

## What it is in the middle of ("" when it has nothing on).
func busy_with() -> String:
	match kind:
		"tour":
			return status if phase == "drive" else ""
		"bus":
			return status if phase in ["drive", "dwell"] else ""
	return status if not job.is_empty() or carrying != null else ""


## Whether the owner can take the wheel: whenever he is not already at it
## (Player.take_controls, the calls every vehicle he takes over shares).
func can_take() -> bool:
	return pilot == null


## What the owner calls the one at the wheel.
func crew_word() -> String:
	return "driver"


## The owner takes the wheel (the driver moves over and rides along). Returns
## what the driver has to say about it.
func take_over(pl: Player) -> String:
	var doing := busy_with()
	pilot = pl
	_new_bus = false
	set_process(true)
	_parked = false
	_berthed = false   # he drives it out of the garage himself (its bay is still its own: Drive.berth)
	_docking = false
	drive.undock()
	_ease.reset()   # his from where it is drawn
	_show_aboard()
	# Never over a fence at the owner's hands, even one getting out of a pen;
	# through a gate as it opens for him (not the bus).
	drive.fences = true
	drive.gates = kind != "bus"
	drive.offroad_factor = 1.0 if kind == "tour" else OFFROAD_FACTOR
	if kind == "old_truck":
		drive.offroad_factor = 1.0   # there are no roads on a reserve's island
		return ""
	if doing != "":
		return "Er, boss, I'm in the middle of something: %s. ... All right, you're the boss. She's yours." % (doing.left(1).to_lower() + doing.substr(1))
	return "She's all yours, boss."


## The owner gets out: the driver takes it from wherever it was left and goes
## on with what it was doing.
func hand_back() -> void:
	pilot = null
	set_process(false)
	_ease.reset()
	_calm = false
	_show_aboard()
	if kind == "old_truck":
		return
	OwnerJobs.resume(self)
	_repath = 0.0
	_parked = false
	if Garage.bays(home) > 0 and Game.map.building_at(cell()) == home:
		# Left in the garage: the driver puts it in its bay straight.
		var bay := _garage_bay(true)
		if bay >= 0:
			_put_in_bay(bay)
	elif not _berthed:
		_unberth()
	if not _route.is_empty():
		var map := Game.map
		if kind in ["tour", "bus"]:
			# Back to where it left its round, then on along it.
			var lead := map.vehicle_route(cell(), map.world_to_cell(_route[0]), not drive.gates)
			if lead.size() > 1:
				lead.pop_front()
			lead.append_array(_route)
			_route = lead
		else:
			_go_to(map.world_to_cell(_route[_route.size() - 1]))
	elif kind == "bus" and phase == "parked":
		phase = ""


func can_get_out() -> bool:
	return drive.can_get_out()


## The owner's eyes: the driver's seat (the driver has moved to the crew seat).
func driver_eye() -> Vector3:
	return _body.global_transform * _eye


## Where he looks out from in first person. The old truck's windows are painted
## on (grimy, not see-through), so its view is from over the hood.
const HOOD_EYE := Vector3(0.0, 1.78, 0.95)

func view_eye() -> Vector3:
	if kind == "old_truck":
		return _body.global_transform * HOOD_EYE
	return driver_eye()


## With the owner driving: half as fast again as it was (Matt, 2026-12-08).
## The crews' own speeds (SPEED, TOUR_SPEED, BUS_SPEED) are unchanged.
func top_speed() -> float:
	match kind:
		"tour":
			return 13.5
		"bus":
			return 16.5
		"old_truck":
			return OLD_TRUCK_SPEED
	return 21.0


## Driven by the owner, in real time (paused too): W / S, A / D.
func _manual(dt: float) -> void:
	var keys := pilot.steering() if test_input == Vector2.INF else Vector3(test_input.x, test_input.y, 0.0)
	drive.manual(keys.x, keys.y, dt, top_speed())
	_wheels.draw(drive.traveled)
	_heading = drive.heading
	_speed = drive.speed
	_yaw_rate = drive.yaw_rate
	_drove = false
	_pose(dt)
	_carry_along()


func _carry_along() -> void:
	if carrying != null and is_instance_valid(carrying):
		carrying.position = position
		_ease.rider = carrying
	else:
		_ease.rider = null
	if kind == "tour" or kind == "bus":
		for v in riders:
			if is_instance_valid(v):
				v.position = position


# --- Driving -----------------------------------------------------------------

## Its building has been moved: one standing idle drives to its new place.
## One out on a job, a tour or the bus round comes back there by itself.
func home_moved() -> void:
	if pilot != null:
		return
	if kind == "bus":
		if phase == "parked":
			phase = ""
	elif _berthed:
		# Moved with the building: in its bay at the new place, or (with a job,
		# or no way into the garage there) off from where it stands.
		var bay := _garage_bay() if job.is_empty() else -1
		if bay >= 0:
			_put_in_bay(bay)
		else:
			_unberth()
			_route.clear()
			_parked = false
	elif kind != "tour" and job.is_empty():
		_route.clear()
		_parked = false


# --- The garage ----------------------------------------------------------------
# A building with a garage (Garage) keeps its vehicles in bays inside its own
# footprint: one with nothing to do drives in nose first, and backs straight
# out when a job comes in. Where nothing can drive up to the doors, it parks
# outside as it always did (`_park_cell`).

## A free bay of its home's garage that it can drive into (-1: none, or no
## garage). Its own bay if it has one still free. `any`: a bay even if the
## way in is blocked (it is in the garage already).
func _garage_bay(any := false) -> int:
	var n := Garage.bays(home)
	if n == 0:
		return -1
	var taken := {}
	for v in all:
		if v != self and is_instance_valid(v) and v.home == home and v._bay >= 0:
			taken[v._bay] = true
	var order: Array[int] = []
	if _bay >= 0 and _bay < n:
		order.append(_bay)
	for k in n:
		if k != _bay:
			order.append(k)
	for k in order:
		if not taken.has(k) and (any or Garage.usable(home, k, drive.length)):
			return k
	return -1


## Stands it in bay `k`, pointing in.
func _put_in_bay(k: int) -> void:
	_bay = k
	_berthed = true
	_parked = true
	_docking = false
	drive.undock()
	_route.clear()
	drive.berth = home
	park_at(Garage.spot(home, k), Garage.heading_in(home))


func _unberth() -> void:
	_bay = -1
	_berthed = false
	_docking = false
	drive.undock()
	drive.berth = null


## Plans the way home: to where it lines up in front of a free bay of its
## garage (then `_dock` drives it in), or to its parking place outside. False
## if there is no way.
func _head_home() -> bool:
	_docking = false
	drive.undock()
	var bay := _garage_bay()
	if bay < 0 or not Game.map.vehicle_reaches(cell(), Game.map.world_to_cell(Garage.line_up(home, bay, drive.length))):
		_unberth()
		return _go_to(_park_cell())
	_bay = bay
	drive.berth = home
	_go_to(Game.map.world_to_cell(Garage.line_up(home, bay, drive.length)))
	return true


## How near (meters) to where it lines up it starts to turn in.
const DOCK_FROM := 6.0

## On its way home: whether to start the last bit, into the bay.
func _dock_now() -> bool:
	if _bay < 0:
		return false
	if _route.is_empty():
		return true
	return _flat_dist(Garage.line_up(home, _bay, drive.length)) < DOCK_FROM and _route.size() <= 2


## The last bit home: nose first into its bay (Drive.dock). True once in.
## With the way in blocked since, it parks where it is instead.
func _dock(dt: float) -> bool:
	if not Garage.usable(home, _bay, drive.length) and Game.map.building_at(cell()) != home:
		_unberth()
		return true
	var done := drive.dock(Garage.spot(home, _bay), Garage.heading_in(home), Garage.depth(home, _bay), dt, 3.0)
	if drive.dock_stuck:
		# A fence across the way in: it parks where it is.
		_unberth()
		return true
	_heading = drive.heading
	_speed = drive.speed
	_yaw_rate = drive.yaw_rate
	_drove = true
	if done:
		_berthed = true
		_docking = false
		drive.undock()
	return done


## A job has come in: it backs straight out of its bay until its nose is
## clear of the doors, then goes. With something built in front of the doors
## since, the crew brings it out to its parking place outside.
func _leave_bay(dt: float) -> void:
	status = "Setting out"
	if not Garage.usable(home, _bay, drive.length):
		var p := Game.map.cell_center(_park_cell())
		position = Vector3(p.x, Game.map.ground_y(p.x, p.z), p.z)
		_unberth()
		_halt()
		_ease.reset()
		_route.clear()
		return
	var out := drive.straight(Garage.apron(home, _bay, drive.length), dt, 3.0)
	_heading = drive.heading
	_speed = drive.speed
	_yaw_rate = 0.0
	_drove = true
	if out:
		_unberth()
		_route.clear()   # the job's way is planned from here


func _park_cell() -> Vector2i:
	var kind_wanted := "track" if kind == "tour" else "dino"
	# Staff vehicles park on a road beside their building if there is one.
	var cells := Game.map.access_cells(home, "road") if kind != "tour" else ([] as Array[Vector2i])
	if cells.is_empty():
		cells = Game.map.access_cells(home, kind_wanted)
	if cells.is_empty():
		return Game.map.nearest_walkable(home.origin + Vector2i(-1, 0), 6)
	# Which of them: by where the building stands (not by an instance id, which
	# differs from run to run).
	return cells[posmod(home.origin.x * 7 + home.origin.y * 13, cells.size())] if kind != "tour" else cells[0]


## Plans the way to cell `c`; false if there is none (or it is here). No
## vehicle crosses a fence but through a gate, and a bus not even there: with
## no way round, it does not go. Only a bus shut in an exhibit (its depot
## built inside one, a fence put up round it, or a save from before buses
## kept off fences) leaves through a gate the way the other vehicles would,
## on this one route.
func _go_to(c: Vector2i) -> bool:
	var map := Game.map
	var bus := kind == "bus"
	drive.fences = true
	drive.gates = not bus
	_route = map.vehicle_route(cell(), c, bus)
	if _route.is_empty() and bus and map.is_exhibit(map.region_of(cell())):
		drive.gates = true
		_route = map.vehicle_route(cell(), c)
		if _route.is_empty() and _shut_in():
			drive.gates = false
			_route = map.vehicle_route(cell(), c, true)
	if _route.size() > 1:
		_route.pop_front()
	return not _route.is_empty()


## Advances along the route. Returns true when the route is finished.
## `Drive` does the driving: steering, lanes, speed, and what is in the way.
func _drive(dt: float, speed: float) -> bool:
	_new_bus = false
	if kind == "tour":
		drive.offroad_factor = 1.0
	var done := drive.drive(_route, dt, speed)
	_heading = drive.heading
	_speed = drive.speed
	_yaw_rate = drive.yaw_rate
	_drove = true
	return done


func _accel_rate() -> float:
	match kind:
		"bus":
			return 3.2
		"maintenance":
			return 4.0
		"tour":
			return 2.6
		_:
			return 5.0


func _brake_rate() -> float:
	match kind:
		"bus":
			return 7.0
		"maintenance":
			return 8.5
		_:
			return 10.0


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


## Drops the speed after a teleport, so the body does not keep a lean it no longer earned.
func _halt() -> void:
	_new_bus = false
	drive.halt()
	if kind != "old_truck" and not _berthed:
		drive.park_clear()
	_heading = drive.heading
	_speed = 0.0
	_speed_prev = 0.0
	_yaw_rate = 0.0
	_calm = false   # the ground under it is new


## Sits it on the ground under the wheels and steps the springs (simulated,
## once a tick; `_show_pose` or `draw_frame` shows the result). The body is
## sprung: it dives under braking, squats pulling away, leans out of corners
## and rocks back after each, and jolts over rough ground off the road.
## One that stands with its springs at rest is left alone, but for a look at
## the ground under it about once a game-second (the land may be raised).
func _settle(dt: float) -> void:
	if _calm and _speed == 0.0 and _speed_prev == 0.0:
		_rest += 1
		if _rest & 15 != 0:
			return
	else:
		_rest = 0
	_heading_was = _heading_now
	_pitch_was = _pitch
	_roll_was = _roll
	var map := Game.map
	var fwd := Vector3(sin(_heading), 0.0, cos(_heading))
	var right := Vector3(fwd.z, 0.0, -fwd.x)
	var wb := drive.wheelbase
	var tr := drive.track
	var fl := position + fwd * (wb * 0.5) - right * (tr * 0.5)
	var fr := position + fwd * (wb * 0.5) + right * (tr * 0.5)
	var bl := position - fwd * (wb * 0.5) - right * (tr * 0.5)
	var br := position - fwd * (wb * 0.5) + right * (tr * 0.5)
	var yfl := map.road_y(fl.x, fl.z)
	var yfr := map.road_y(fr.x, fr.z)
	var ybl := map.road_y(bl.x, bl.z)
	var ybr := map.road_y(br.x, br.z)
	position.y = (yfl + yfr + ybl + ybr) * 0.25
	var pitch_t := atan2((ybl + ybr) - (yfl + yfr), wb * 2.0)
	var roll_t := atan2((yfr + ybr) - (yfl + ybl), tr * 2.0)
	var accel := (_speed - _speed_prev) / maxf(dt, 0.001)
	_speed_prev = _speed
	var soft := 0.7 if kind == "bus" else 1.0   # a long bus rocks less
	pitch_t -= clampf(accel, -12.0, 12.0) * 0.0075 * soft
	roll_t -= clampf(_yaw_rate * _speed, -9.0, 9.0) * 0.012 * soft
	if kind != "tour" and absf(_speed) > 0.5 and not map.is_road(cell()):
		# Rough ground: each wheel finds its own bumps as the meters go by.
		var d := drive.traveled
		var rough := minf(absf(_speed) / 6.0, 1.0) * 0.022
		pitch_t += (sin(d * 1.9) + 0.6 * sin(d * 4.3 + 1.0)) * rough
		roll_t += (sin(d * 1.3 + 2.0) + 0.6 * sin(d * 3.7)) * rough
	pitch_t = clampf(pitch_t, -0.42, 0.42)
	roll_t = clampf(roll_t, -0.28, 0.28)
	# Springs and dampers (a little under-damped, so it settles with one rock).
	# Cut into short steps: a tick is long.
	var steps := clampi(ceili(dt / 0.02), 1, 8)
	var h := dt / steps
	for i in steps:
		_pitch_v += ((pitch_t - _pitch) * 90.0 - _pitch_v * 11.0) * h
		_roll_v += ((roll_t - _roll) * 90.0 - _roll_v * 11.0) * h
		_pitch += _pitch_v * h
		_roll += _roll_v * h
	_heading_now = _heading
	_calm = absf(_pitch_v) + absf(_roll_v) < 0.0004 and absf(pitch_t - _pitch) + absf(roll_t - _roll) < 0.0004
	_pose_tick = Sim.tick
	_posed = false


## Shows the pose as simulated, with nothing eased toward it: the body's lean
## and the way it points.
func _show_pose() -> void:
	_posed = true
	_pose_tick = -1
	_heading_now = _heading
	if _body != null:
		_body.rotation = Vector3(_pitch, 0.0, _roll)
	rotation.y = _heading


## Simulates and shows in one go (the owner at the wheel, a vehicle put somewhere).
func _pose(dt: float) -> void:
	_calm = false
	_settle(dt)
	_show_pose()


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()


# --- Ranger work -------------------------------------------------------------

func _finish() -> void:
	job = {}
	phase = ""
	_route.clear()


## Fenced in where no gate leads out (a fence put up round it, a gate taken
## away behind it, a save from before vehicles kept to gates): the crew is
## brought out with it to its parking place, as no vehicle drives over a
## fence. True if it was moved.
func _shut_in() -> bool:
	var map := Game.map
	var park := _park_cell()
	if park == ParkMap.NO_CELL or map.vehicle_reaches(cell(), park):
		return false
	var p := map.cell_center(park)
	position = Vector3(p.x, map.ground_y(p.x, p.z), p.z)
	_halt()
	_ease.reset()
	return true


## Where a crew parks to work on building `b`, best first (Matt, 2026-12-15:
## vehicles drove through buildings): on the road or path it faces where
## there is one, else any ground beside it, and of those where its body has
## the most room (fewest built cells round it), then the nearest. Not the
## gap behind a row of stalls a truck cannot turn into.
func _work_cells(b: Building) -> Array[Vector2i]:
	var map := Game.map
	var cells: Array[Vector2i] = []
	for kind: String in ["road", "staff", "dino"]:
		cells = map.access_cells(b, kind).duplicate()
		if not cells.is_empty():
			break
	var here := cell()
	var score := {}
	for c in cells:
		var built := 0
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var o := c + Vector2i(dx, dz)
				if map.in_bounds(o) and map.building_at(o) != null:
					built += 1
		score[c] = built * 10000 + (c - here).length_squared()
	cells.sort_custom(func(a: Vector2i, c: Vector2i) -> bool: return int(score[a]) < int(score[c]))
	return cells


func _process_ranger(dt: float) -> void:
	var map := Game.map
	if _docking and not job.is_empty():
		# Called out on its way in: already in the doorway it backs out again,
		# straight; otherwise it goes from where it is.
		_docking = false
		drive.undock()
		_route.clear()
		if map.building_at(cell()) == home:
			_berthed = true
		else:
			_unberth()
	if _berthed and not job.is_empty():
		_leave_bay(dt)
		return
	if job.is_empty():
		status = "Idle"
		if not _parked:
			if _docking:
				if _dock(dt):
					_parked = true
				return
			if _route.is_empty() and not _head_home():
				_shut_in()
			# A swept turn can consume the last several road points at once.
			# Finish at the bay, never at the end of the road approach.
			if _dock_now() or _drive(dt, SPEED * 0.6):
				if _bay < 0:
					_parked = true
				else:
					drive.undock()   # discard any remaining road maneuver
					_route.clear()
					_docking = true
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
					Jobs.mend(e)
					_finish()
		"fix":
			var b: Building = Game.live(job["target"])
			if not is_instance_valid(b) or not b.broken:
				_finish()
				return
			status = "Fixing the %s" % b.display_name()
			if phase == "go":
				if _route.is_empty() and _flat_dist(b.center()) > maxf(b.size.x, b.size.y) * Game.CELL:
					var near := _work_cells(b)
					if near.is_empty() or not _go_to(near[0]):
						# No way to drive there, or it is there already: work from
						# beside it, where the crew can get closest. Never put down
						# inside it (Matt, 2026-12-15: vehicles in buildings).
						var at := near[0] if not near.is_empty() else map.nearest_walkable(map.world_to_cell(b.center()), 12)
						if at != ParkMap.NO_CELL and cell() != at:
							var c := map.cell_center(at)
							position = Vector3(c.x, position.y, c.z)
							_halt()
				if _drive(dt, SPEED):
					phase = "work"
					_timer = 6.0
			else:
				_timer -= dt
				if _timer <= 0.0:
					Jobs.fix(b, false)
					_finish()
		"treat", "spay":
			# A spay or neuter is a treatment that takes longer (2026-12-13).
			var spay: bool = job["type"] == "spay"
			var d: Dinosaur = Game.live(job["target"])
			if not is_instance_valid(d) or d.dead or ((d.sterile or not d.spay_wanted) if spay else not d.sick):
				_finish()
				return
			status = ("%s %s" % ["Neutering" if d.male else "Spaying", d.display_name]) if spay else "Treating %s" % d.display_name
			if phase == "go":
				if _chase(d, dt, 9.0):
					phase = "work"
					_timer = SPAY_TIME if spay else 4.0
			else:
				_timer -= dt
				if _timer <= 0.0:
					if spay:
						Jobs.spay(d, false)
					else:
						Jobs.treat(d, false)
					_finish()
		"tranq":
			var d: Dinosaur = Game.live(job["target"])
			if not is_instance_valid(d) or d.dead:
				_finish()
				return
			_process_tranq(d, dt)
		"catch":
			_process_catch(dt)


## Wild livestock for the carnivores: drives out to a goat or pig living
## outside any exhibit, takes it aboard and lets it out in the exhibit the
## job names. Free: the animal costs nothing and neither does the trip.
func _process_catch(dt: float) -> void:
	var stock := Game.livestock
	if phase == "deliver":
		status = "Taking a wild %s to an exhibit" % String(Stock.KINDS[String(caught[0])]["name"]).to_lower()
		if _drive(dt, SPEED):
			_let_out(job["target"])
		return
	var t: Variant = job["target"]
	if not (t is Stock) or not is_instance_valid(t) or not stock.is_wild(t):
		_finish()
		return
	var a: Stock = t
	status = "Catching %s" % a.display_name
	if phase == "go":
		if _flat_dist(a.position) < CATCH_REACH:
			_route.clear()
			phase = "work"
			_timer = 3.0
			return
		if not _route_after(a.cell(), dt, 1.5):
			_finish()
			return
		_drive(dt, SPEED)
	else:
		_timer -= dt
		if _timer > 0.0:
			return
		if _flat_dist(a.position) > CATCH_REACH * 2.0:
			phase = "go"
			return
		var dest := stock.exhibit_cell(catch_region(), position)
		if dest == ParkMap.NO_CELL:
			_finish()
			return
		caught = a.to_row()
		a.remove()
		job["target"] = dest
		phase = "deliver"
		if not _go_to(dest):
			_let_out(dest)


## The exhibit a catch is for, as it is numbered now (-1 if it is gone).
func catch_region() -> int:
	if not job.has("home"):
		return int(job.get("region", -1))
	var r := Game.map.region_of(job["home"])
	return r if r >= 0 and Game.map.is_exhibit(r) else -1


## Called off a catch for something more pressing: an animal already aboard
## goes free where the jeep stands, and the jeep is idle.
func drop_catch() -> void:
	if not caught.is_empty():
		var back := Game.map.nearest_walkable(cell())
		if back != ParkMap.NO_CELL:
			Game.livestock.put(caught, back)
		caught = []
	_finish()


func _let_out(c: Vector2i) -> void:
	var a := Game.livestock.put(caught, c)
	caught = []
	Game.post("Rangers let %s, caught wild, out in the %s." % [a.display_name, Game.map.exhibit_name(a.region)], "good", true)
	if Game.staff != null:
		Game.staff.caught += 1
	_finish()


## Drives toward a moving animal. Returns true once within `reach` meters.
func _chase(d: Dinosaur, dt: float, reach: float) -> bool:
	drive.ignore = d
	if _flat_dist(d.position) < reach:
		_route.clear()
		return true
	if not _route_after(d.cell(), dt, 1.0):
		return false
	_drive(dt, SPEED)
	return false


## Keeps a route to an animal now at cell `c`, looked at every `every`
## game-seconds: a new one when there is none, or when the animal has gone
## too far from where this one ends. Far off a few cells make no difference
## (an eighth of the cells still to go), close by every cell does. False: no
## way there. A route across the island takes milliseconds to find, and a
## grazing goat hardly moves: before 2026-12-12 it was found again every time.
func _route_after(c: Vector2i, dt: float, every: float) -> bool:
	_repath -= dt
	if not _route.is_empty():
		if _repath > 0.0:
			return true
		_repath = every
		var end := Game.map.world_to_cell(_route[_route.size() - 1])
		if maxi(absi(end.x - c.x), absi(end.y - c.y)) <= _route.size() / 8:
			return true
	_repath = every
	return _go_to(c)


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
				Jobs.dart(d, self, false)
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
					d.dart(Jobs.TOP_UP)
			elif not map.vehicle_reaches(cell(), d.home_cell):
				# No gate into its enclosure: the jeep can't take it home
				# (Matt, 2026-12-13), so it is kept asleep where it lies.
				status = "Guarding %s: its enclosure has no gate" % d.display_name
				if d.state != Dinosaur.State.SLEEP:
					phase = "go"
				elif d.sleep_left < 20.0:
					d.dart(Jobs.TOP_UP)
			else:
				phase = "pickup"
		"pickup":
			status = "Collecting %s" % d.display_name
			if d.state != Dinosaur.State.SLEEP:
				phase = "go"
			elif _chase(d, dt, 5.0):
				Jobs.pick_up(d, self)
				phase = "deliver"
				if not _go_to(d.home_cell):
					_deliver(d)
		"deliver":
			status = "Returning %s" % d.display_name
			if _drive(dt, SPEED):
				_deliver(d)


func _deliver(d: Dinosaur) -> void:
	Jobs.set_down(d, d.home_cell, self, false)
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
			# Check the station before the next parties board, even when
			# a full queue can put the jeep straight back on its way.
			_repath = 0.0
		return
	# Waiting at the station.
	_repath -= dt
	if _repath <= 0.0:
		_repath = 1.0
		var starts := map.access_cells(home, "track")
		_tour_start = ParkMap.NO_CELL if starts.is_empty() else starts[0]
		var track := map.tour_route(_tour_start) if _tour_start != ParkMap.NO_CELL else ([] as Array[Vector2i])
		home.tour_open = track.size() >= 6 and not map.access_cells(home, "visitor").is_empty()
		if _tour_start != ParkMap.NO_CELL and _flat_dist(map.cell_center(_tour_start)) > 1.0:
			position = map.cell_center(_tour_start)
			if home.tour_open:
				# The station can be a single cell wide. Park lengthwise
				# down the outgoing track, not across it after the last bend.
				var along := track[1] - track[0]
				drive.heading = atan2(along.x, along.y)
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
				home.remove_queued(0)
				continue
			if seats > 0 and seats + v.party_size() > TOUR_SEATS:
				break
			home.remove_queued(0)
			v.board_tour(home)
			riders.append(v)
			seats += v.party_size()
		_route.clear()
		for c in map.tour_route(_tour_start):
			_route.append(map.track_point(c))   # down the middle of a wide track
		phase = "drive"


# --- Bus ----------------------------------------------------------------------

func _process_bus(dt: float) -> void:
	# Its line (BusLines): the stops it calls at, in order.
	var line := Game.staff.bus.line_of(self)
	var route: Array[Building] = line.stops if line != null else ([] as Array[Building])
	for v in riders:
		if is_instance_valid(v):
			v.position = position
	if route.size() < 2:
		status = "No route: build two Bus Stops beside paths and roads"
		if not riders.is_empty() and _route.is_empty():
			_clear_doors()
			for v in riders:
				if is_instance_valid(v) and not v.dead:
					v.leave_bus(cell())
			riders.clear()
		if not staff_riders.is_empty() and _route.is_empty():
			_staff_off_all(_door_point(DOOR_OUT))
		if _route.is_empty() and Game.player != null and Game.player.riding == self:
			Game.player.dismount(cell())
		if not _route.is_empty():
			_drive(dt, BUS_SPEED)
		elif phase != "parked":
			phase = "parked"
			_go_to(_park_cell())
		_leg_from = null
		return
	_leg_t += dt
	if phase == "dwell":
		_timer -= dt
		status = "At the stop (%s, %d aboard)" % [line_name(), aboard()]
		var waiting := _staff_getting_on()
		if waiting:
			# Staff walking to the door: the bus waits, up to DOOR_LIMIT.
			_staff_wait += dt
			if _staff_wait > DOOR_LIMIT:
				for x: Variant in _staff_boarding.duplicate():
					var c := Game.live(x) as Commuter
					if c != null:
						c.board_now(self)
				waiting = false
		if _timer <= 0.0 and _doors.is_empty() and not waiting:
			# Too close behind another bus of the line: wait a little (BusLines.SPACING).
			if pilot == null and _held < BusLines.HOLD_MOST and is_instance_valid(_stop) and line.too_close(_stop):
				_held += dt
				status = "At the stop (%s, %d aboard, keeping its distance from the bus ahead)" % [line_name(), aboard()]
				return
			_next_stop(route, line, true)
		return
	if phase != "drive" or not is_instance_valid(_stop) or not route.has(_stop):
		_next_stop(route, line, false)
		return
	status = "Driving to the next stop (%s, %d aboard%s)" % [line_name(), aboard(), ", some standing" if aboard() > BUS_SEATS else ""]
	if _drive(dt, BUS_SPEED):
		var at := Game.map.cell_center(Game.staff.stop_road_cell(_stop))
		if Vector2(at.x - position.x, at.z - position.z).length() > 14.0 and _go_to(Game.staff.stop_road_cell(_stop)):
			return   # left somewhere else (by the owner): drive to the stop first
		_call_at(_stop)


## "Line 2" (BusLines), or "Park bus" off any line.
func line_name() -> String:
	var line := Game.staff.bus.line_of(self) if Game.staff != null else null
	return "Line %d" % line.number if line != null else "Park bus"


## Leaves the stop it is at (`left`: after calling there) for the next on its
## line. A leg driven from the stop it last left to the one after it, with
## nobody else at the wheel, is what the line's planners go by (BusLines).
func _next_stop(route: Array[Building], line: BusLines.Line, left: bool) -> void:
	if left and pilot == null and _called and is_instance_valid(_leg_from) and is_instance_valid(_stop) \
			and route.has(_leg_from) and route[(route.find(_leg_from) + 1) % route.size()] == _stop:
		Game.staff.bus.learn_leg(line, _leg_from, _stop, _leg_t)
	if left and is_instance_valid(_stop) and _called:
		_leg_from = _stop
		line.left_at[_stop] = Sim.tick
	else:
		_leg_from = null
	_leg_t = 0.0
	_called = false
	if is_instance_valid(_stop) and route.has(_stop):
		_stop_i = (route.find(_stop) + 1) % route.size()
	else:
		# Starting (or the line changed): its buses spread evenly round the
		# loop, so they don't run nose to tail with long gaps between them.
		var k := maxi(0, line.buses.find(self))
		_stop_i = (k * route.size() / maxi(1, line.buses.size())) % route.size()
	_stop = route[_stop_i]
	if _new_bus:
		# A stop by the depot: leave space to turn onto the next leg.
		var road := Game.staff.stop_road_cell(_stop)
		if position.distance_to(Game.map.cell_center(road)) < drive.length:
			road = Game.staff.stop_road_cell(route[(_stop_i + 1) % route.size()])
		_new_bus = false
		drive.park_on_line(_park_cell(), road)
		_heading = drive.heading
	phase = "drive"
	if not _go_to(Game.staff.stop_road_cell(_stop)):
		# Already there, or no way to drive there: treat it as reached.
		_call_at(_stop)


## Sets down whoever is getting off here and takes on whoever is waiting. They
## walk: out of their seats, down the aisle and out of the door, then the new
## passengers in by the door and along the aisle to their places (`_tick_doors`);
## the bus waits for them.
func _call_at(stop: Building) -> void:
	_clear_doors()
	phase = "dwell"
	var at := Game.map.cell_center(Game.staff.stop_road_cell(stop))
	var dist := Vector2(at.x - position.x, at.z - position.z).length()
	if pilot == null and dist > 14.0:
		# No way there (the road is cut, or the stop is on land of its own):
		# nobody gets on or off from afar. It goes on to the next stop.
		_timer = 2.0
		status = "Cannot reach the %s" % stop.display_name()
		return
	_called = true
	_held = 0.0
	var line := Game.staff.bus.line_of(self)
	var lid := line.id if line != null else -1
	_timer = BUS_DWELL if pilot == null else DOOR_SWING + 1.0
	_door_clock = 0.0
	var walk := Game.staff.stop_walk_cell(stop)
	var off: Array[Visitor] = []
	for i in range(riders.size() - 1, -1, -1):
		var v := riders[i]
		if not is_instance_valid(v) or v.dead:
			riders.remove_at(i)
		elif v.bus_to() == stop or v.bus_stranded() or (line != null and not line.stops.has(v.bus_to())):
			riders.remove_at(i)
			off.append(v)
	var clear_at := _walk_off(off, walk)
	# Staff getting off step down after the doors have opened (Commuter).
	var staff_off := 0
	for i in range(staff_riders.size() - 1, -1, -1):
		var c := Game.live(staff_riders[i]) as Commuter
		if c == null:
			staff_riders.remove_at(i)
		elif c.bus_to() == stop or c.bus_stranded() or (line != null and not line.stops.has(c.bus_to())):
			staff_riders.remove_at(i)
			_staff_boarding.erase(c)
			c.leave_bus(_door_point(STAFF_OUT), 0.0 if pilot != null else DOOR_SWING + staff_off * DOOR_GAP)
			staff_off += 1
	var seats := _staff_count()
	for v in riders:
		if is_instance_valid(v):
			seats += v.party_size()
	# How much room a bus of this line has here: what guests reckon with.
	if line != null and pilot == null:
		Game.staff.bus.learn_room(line, stop, maxi(0, BUS_ROOM - seats))
	var pl := Game.player
	if pl != null and pl.busy == "bus_wait" and pl.wait_stop == stop:
		pl.board_bus(self)
	var on: Array[Visitor] = []
	var waiting := stop.queue.duplicate()
	for v: Visitor in waiting:
		if is_instance_valid(v) and not v.dead and v.waiting_for_bus(stop, lid):
			if seats + v.party_size() > BUS_ROOM:
				continue
			stop.unqueue(v)
			v.board_bus()
			riders.append(v)
			on.append(v)
			seats += v.party_size()
	# Staff waiting there get on after the guests, walking to the door.
	_staff_wait = 0.0
	if Game.staff.shifts != null:
		for c in Game.staff.shifts.waiting_at(stop, lid):
			if seats + 1 > BUS_ROOM:
				break
			staff_riders.append(c)
			seats += 1
			if pilot != null:
				c.board_now(self)
			else:
				_staff_boarding.append(c)
				c.board(self, _staff_way_in(c.position))
	# The places of those getting off are free for those getting on.
	_assign_places()
	_walk_on(on, clear_at)
	_aboard_key = -1


## Everyone gets off here, by the path cell `cell`, and walks on from there
## (the owner's doing, away from their stops: `OwnerJobs`).
func let_off_here(cell: Vector2i) -> void:
	_clear_doors()
	phase = "dwell"
	_timer = BUS_DWELL if pilot == null else DOOR_SWING + 1.0
	_door_clock = 0.0
	var off: Array[Visitor] = []
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			off.append(v)
	riders.clear()
	_walk_off(off, cell)
	_staff_off_all(_door_point(STAFF_OUT), DOOR_SWING)
	_aboard_key = -1


# --- Staff aboard (Commuter) --------------------------------------------------
# Staff on their way to or from a shift ride with the guests (Matt,
# 2026-12-13). Their walk to the door is their own (they are people on foot
# with a way to walk, `Commuter.board`); aboard they are drawn in a seat with
# the guests (`Seating.assign_staff`); getting off they step down at the door
# once it has opened (`Commuter.leave_bus`).

## Where staff stand when they step down: beside the door, clear of the guests.
const STAFF_OUT := Vector3(-1.9, 0.0, 2.3)


## A point of the bus's space in the world as simulated (no lean), on the ground.
func _door_point(at: Vector3) -> Vector3:
	var p: Vector3 = Transform3D(Basis(Vector3.UP, _heading), position) * Vector3(at.x, 0.0, at.z)
	p.y = Game.map.ground_y(p.x, p.z)
	return p


## The way from `from` (in the world) to the door: round the bus if need be.
func _staff_way_in(from: Vector3) -> Array[Vector3]:
	var here := Transform3D(Basis(Vector3.UP, _heading), position).affine_inverse()
	var local: Vector3 = here * from
	local.y = 0.0
	var pts := _way_round(local)
	pts.append(DOOR_OUT)
	var way: Array[Vector3] = []
	for p in pts:
		way.append(_door_point(p))
	return way


## A member of staff has reached the door and taken his place.
func staff_seated(c: Commuter) -> void:
	_staff_boarding.erase(c)
	if not staff_riders.has(c):
		staff_riders.append(c)
	_aboard_key = -1


## Whether staff are still on their way to the door (those who gave up are let go).
func _staff_getting_on() -> bool:
	for i in range(_staff_boarding.size() - 1, -1, -1):
		var c := Game.live(_staff_boarding[i]) as Commuter
		if c == null or c.ride != Commuter.Ride.BOARDING:
			_staff_boarding.remove_at(i)
	_prune_staff()
	return not _staff_boarding.is_empty()


## Forgets staff who are gone or no longer riding.
func _prune_staff() -> void:
	for i in range(staff_riders.size() - 1, -1, -1):
		var c := Game.live(staff_riders[i]) as Commuter
		if c == null or c.ride == Commuter.Ride.NONE or c.ride == Commuter.Ride.ALIGHT:
			staff_riders.remove_at(i)
			_aboard_key = -1


## Everyone of the staff gets off, at `at` (the bus is going, or has nowhere to go).
func _staff_off_all(at: Vector3, delay := 0.0) -> void:
	for x: Variant in staff_riders:
		var c := Game.live(x) as Commuter
		if c != null:
			c.leave_bus(at, delay)
	staff_riders.clear()
	_staff_boarding.clear()
	_aboard_key = -1


# --- Bus doors ---------------------------------------------------------------------
# Getting on and off is walked (Matt, 2026-12-09). The simulation still has a
# riding party at the bus's own position; what is drawn of each passenger moves
# in the bus's space along a few points (seat, aisle, door, step, ground), one
# passenger through the door at a time. A party getting off leaves the bus in
# the simulation (`Visitor.leave_bus`) when its last member is on the ground; a
# party getting on is aboard at once and joins the seated mesh when all of it
# has reached its places.
#
# On the tick (2026-12-12) the two halves are apart. The simulation keeps only
# times: the door clock, when each passenger sets off ("start") and how long
# his way takes ("took", from where the simulation has him), so the bus leaves
# at the same tick whatever is drawn (`_door_step`). The drawing walks each one
# along his way from where he is drawn, in that time (`_door_show`).

## The door is opposite the driver, between the front bench and the first row.
const DOOR := Vector3(-0.77, Seating.BUS_FLOOR, 1.63)
const DOOR_STEP := Vector3(-1.16, 0.5, 1.63)
const DOOR_OUT := Vector3(-1.8, 0.0, 1.63)
## Seconds between two passengers setting off, and how fast they walk aboard
## (Matt, 2026-12-13: board and get off more quickly, still walking all the
## way; it was 0.4 s and 1.6 m/s).
const DOOR_GAP := 0.25
const DOOR_PACE := 2.2
## Seconds the door takes to swing, how far it swings, and how near a stop's
## road cell the owner must pull up for it to open.
const DOOR_SWING := 0.6
const DOOR_ANGLE := 1.45
const STOP_NEAR := 14.0
## A passenger stands this far in front of his seat before sitting down.
const SEAT_STAND := 0.3
## The doors never hold the bus longer than this.
const DOOR_LIMIT := 45.0
## Game-seconds a passenger who stands still is drawn afresh: his legs come to
## rest and he turns to face the way he should in that time.
const DOOR_SETTLE := 1.6


## Where a place is entered from on foot, in the bus's space.
func _place_stand(at: int) -> Vector3:
	var p := Seating.plan(kind)
	var seats: Array[Vector3] = p["seats"]
	if at < seats.size():
		return Vector3(seats[at].x, Seating.BUS_FLOOR, seats[at].z + SEAT_STAND)
	return (p["stand"] as Array[Vector3])[at - seats.size()]


## Those getting off stand up at once and file out, nearest the door first.
## Returns the time on the door clock when the doorway is clear again.
func _walk_off(leads: Array[Visitor], cell: Vector2i) -> float:
	var all: Array[Dictionary] = []
	for lead in leads:
		var group: Array[Visitor] = [lead]
		var n := 0
		for m in Seating.members(group):
			if not _places.has(m.get_instance_id()):
				continue
			var from := _place_stand(_places[m.get_instance_id()])
			var aisle := Vector3(Seating.BUS_AISLE, from.y, from.z)
			# Clear of the door, in a loose group, until the party is together.
			var wait := Vector3(DOOR_OUT.x - 0.75 - 0.55 * (n % 2), 0.0, DOOR_OUT.z - 0.7 - 0.6 * (n / 2) - 0.35 * (all.size() % 3))
			var pts: Array[Vector3] = [aisle, Vector3(aisle.x, aisle.y, DOOR.z), DOOR, DOOR_STEP, DOOR_OUT, wait]
			all.append({"v": m, "lead": lead.get_instance_id(), "on": false, "pts": pts, "from": from, "took": _way_length(from, pts) / DOOR_PACE, "done": false})
			m.bus_walk = true
			n += 1
		if n == 0:
			lead.leave_bus(cell)
		else:
			_door_parties[lead.get_instance_id()] = {"lead": lead, "on": false, "left": n, "cell": cell}
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["from"] as Vector3).z > (b["from"] as Vector3).z)
	var clear_at := 0.0
	for k in all.size():
		var w := all[k]
		w["start"] = DOOR_SWING + k * DOOR_GAP
		var at: Vector3 = w["from"]
		clear_at = maxf(clear_at, DOOR_SWING + k * DOOR_GAP + (absf(at.x - Seating.BUS_AISLE) + absf(DOOR.z - at.z) + 2.2) / DOOR_PACE)
		_doors.append(w)
	return clear_at


## Those getting on follow, the ones who sit furthest back first.
func _walk_on(leads: Array[Visitor], clear_at: float) -> void:
	var all: Array[Dictionary] = []
	# The bus's space as simulated (the body's lean is only drawn).
	var here := Transform3D(Basis(Vector3.UP, _heading), position).affine_inverse()
	for lead in leads:
		var group: Array[Visitor] = [lead]
		var n := 0
		for m in Seating.members(group):
			if not _places.has(m.get_instance_id()) or not m._drawn:
				continue   # no place, or not on screen: simply aboard
			var to := _place_stand(_places[m.get_instance_id()])
			var aisle := Vector3(Seating.BUS_AISLE, to.y, to.z)
			var pts: Array[Vector3] = [DOOR_OUT, DOOR_STEP, DOOR, Vector3(aisle.x, aisle.y, DOOR.z), aisle, to]
			# How long his way takes: from where the simulation has him, round the bus if need be.
			var from: Vector3 = here * m.position
			from.y = 0.0
			all.append({"v": m, "lead": lead.get_instance_id(), "on": true, "pts": pts, "from": from, "took": _way_length(from, _way_round(from) + pts) / DOOR_PACE, "done": false})
			m.bus_walk = true
			_boarding[m.get_instance_id()] = true
			n += 1
		if n > 0:
			_door_parties[lead.get_instance_id()] = {"lead": lead, "on": true, "left": n}
	# Window seats before aisle seats in a row, so nobody climbs over anybody.
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector3 = (a["pts"] as Array[Vector3])[5]
		var pb: Vector3 = (b["pts"] as Array[Vector3])[5]
		return pa.z < pb.z if absf(pa.z - pb.z) > 0.05 else absf(pa.x) > absf(pb.x))
	for k in all.size():
		all[k]["start"] = maxf(clear_at, DOOR_SWING) + k * DOOR_GAP
		_doors.append(all[k])


## The points that take someone standing at `from` (the bus's space) round the
## bus to its door side: none if he is there already.
func _way_round(from: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	if from.x > -1.35:
		var end := 4.8 if from.z > 0.3 else -4.7
		if absf(from.z) < absf(end):
			pts.append(Vector3(maxf(from.x, 1.75), 0.0, end))
		pts.append(Vector3(DOOR_OUT.x, 0.0, end))
	return pts


## Meters from `from` along `pts`.
func _way_length(from: Vector3, pts: Array[Vector3]) -> float:
	var d := 0.0
	var at := from
	for p in pts:
		d += at.distance_to(p)
		at = p
	return d


## A point of the bus's space in the world; below the floor it comes down to the ground.
func _door_world(at: Vector3) -> Vector3:
	var p: Vector3 = _body.global_transform * at
	var f := clampf(at.y / Seating.BUS_FLOOR, 0.0, 1.0)
	if f < 1.0:
		p.y = lerpf(Game.map.ground_y(p.x, p.z), p.y, f)
	return p


## Both halves at once: the owner at the wheel (real time, frame by frame) and tests.
func _tick_doors(dt: float) -> void:
	_door_step(dt)
	_door_show(dt, 1.0)


## The simulated half (once a tick): the door clock, who has reached the end
## of his way, and the parties that are all through.
func _door_step(dt: float) -> void:
	if dt <= 0.0 or _doors.is_empty():
		return
	_door_clock += dt
	if (pilot != null and absf(drive.speed) > 0.5) or _door_clock > DOOR_LIMIT:
		_clear_doors()   # the owner drove off, or something held them up
		return
	var finished: Array[int] = []
	for w in _doors:
		var v: Visitor = w["v"]
		var party: Dictionary = _door_parties.get(w["lead"], {})
		if not is_instance_valid(v) or v.dead or party.is_empty() or not is_instance_valid(party["lead"]):
			if not w["done"]:
				w["done"] = true
				if not party.is_empty():
					party["left"] -= 1
		elif w["done"] or _door_clock < float(w["start"]) + float(w["took"]):
			continue   # at his place, or still on his way
		else:
			w["done"] = true
			party["left"] -= 1
		if not party.is_empty() and int(party["left"]) <= 0 and not finished.has(w["lead"]):
			finished.append(w["lead"])
	for id in finished:
		_door_party_done(id, true)
	if _doors.is_empty():
		_timer = maxf(_timer, 1.2)   # the doors close, then it pulls away


## The drawn half (every frame): each passenger where he is on his way, with
## the door clock `alpha` of the way from the tick before to this one. `dt` is
## the game time the frame took (his legs go by how far he is moved in it).
func _door_show(dt: float, alpha: float) -> void:
	if dt <= 0.0 or _doors.is_empty():
		return
	var clock := _door_clock - (1.0 - alpha) * Sim.TICK
	var basis := _body.global_transform.basis
	var ahead := atan2(basis.z.x, basis.z.z)
	for w in _doors:
		var v: Visitor = w["v"]
		var party: Dictionary = _door_parties.get(w["lead"], {})
		if not is_instance_valid(v) or v.dead or party.is_empty() or not is_instance_valid(party["lead"]):
			continue
		var pts: Array[Vector3] = w["pts"]
		var gone := clock - float(w["start"])
		var took: float = w["took"]
		if gone < 0.0 or gone >= took:
			# Standing: drawn until his legs and the way he faces have settled,
			# then left as he is (most of those at a door are standing).
			var still: float = w.get("still", 0.0)
			if still > DOOR_SETTLE:
				continue
			w["still"] = still + dt
			if gone >= took:
				v.present_step(_door_world(pts[pts.size() - 1]), dt, ahead if w["on"] else NAN)
			elif w["on"]:
				v.present_step(v.draw_pos, dt)   # still waiting at the stop
			else:
				v.present_step(_door_world(w["from"]), dt, ahead)   # standing at his seat
		else:
			w["still"] = 0.0
			if not w.has("way"):
				# His way as drawn: from where he is drawn, round the bus if need be.
				var from: Vector3 = w["from"]
				var way: Array[Vector3] = []
				if w["on"]:
					from = _body.global_transform.affine_inverse() * v.draw_pos
					from.y = 0.0
					way = _way_round(from)
				way.append_array(pts)
				w["way_from"] = from
				w["way"] = way
				w["way_length"] = _way_length(from, way)
			var way: Array[Vector3] = w["way"]
			var at: Vector3 = w["way_from"]
			var left := float(w["way_length"]) * gone / took
			for p in way:
				var d := at.distance_to(p)
				if d > left:
					at = at.lerp(p, left / d)
					break
				left -= d
				at = p
			v.present_step(_door_world(at), dt)


## The whole party is on the ground, or at its places.
func _door_party_done(id: int, walked: bool) -> void:
	var party: Dictionary = _door_parties[id]
	_door_parties.erase(id)
	var lead: Visitor = party["lead"]
	var got_off: bool = not party["on"] and is_instance_valid(lead) and not lead.dead
	if got_off:
		lead.leave_bus(party["cell"])
	for i in range(_doors.size() - 1, -1, -1):
		var w := _doors[i]
		if w["lead"] != id:
			continue
		_doors.remove_at(i)
		var v: Visitor = w["v"]
		if not is_instance_valid(v):
			continue
		v.bus_walk = false
		_boarding.erase(v.get_instance_id())
		if got_off:
			# Walks from the door to where the simulation has put the party.
			v.hidden = false
			v.position = lead.position
			v.rejoin = walked
			if not walked:
				v._drawn = false
	_aboard_key = -1


## Everyone still on the way is put where they were going.
func _clear_doors() -> void:
	for id: int in _door_parties.keys():
		_door_party_done(id, false)
	for w in _doors:
		if is_instance_valid(w["v"]):
			(w["v"] as Visitor).bus_walk = false
	_doors.clear()
	_boarding.clear()


## The door's two leaves swing out when the bus has stopped to let people off
## and on, and shut again before it pulls away (`door_open`: 0 shut .. 1 open).
func _show_door(delta := 1.0 / 60.0) -> void:
	if _door_leaves.is_empty():
		for end: float in [-1.0, 1.0]:
			var leaf := MeshInstance3D.new()
			leaf.mesh = RideModels.shuttle_leaf(end)
			leaf.position = RideModels.door_hinge(end)
			leaf.visibility_range_end = Seating.SHOW_REACH * 2.0
			_body.add_child(leaf)
			_door_leaves.append(leaf)
	var want := hold_door or (absf(drive.speed) < 0.5 and (not _doors.is_empty() or not _staff_boarding.is_empty() or (phase == "dwell" and _timer > DOOR_SWING + 0.2)))
	# In real time while the owner drives, like the passengers.
	var dt := minf(delta, 0.1) if pilot != null else Game.sim_dt(delta)
	var open := move_toward(door_open, 1.0 if want else 0.0, dt / DOOR_SWING)
	if open == door_open:
		return   # as it stands
	door_open = open
	var t := door_open * door_open * (3.0 - 2.0 * door_open)
	_door_leaves[0].rotation.y = -DOOR_ANGLE * t
	_door_leaves[1].rotation.y = DOOR_ANGLE * t


## The owner at the wheel: the doors open by themselves once he has stopped at
## a Bus Stop where somebody wants to get off or can get on (Matt, 2026-12-09).
func _owner_stop(dt: float) -> void:
	if phase == "dwell":
		_timer -= dt
		if _timer <= 0.0 and _doors.is_empty():
			phase = "drive"
		return
	if absf(drive.speed) > 0.3 or not _doors.is_empty() or Game.staff == null:
		_still = 0.0
		return
	_still += dt
	if _still < 0.5:
		return
	var stop := stop_here()
	if stop != null and exchange_at(stop) != Vector2i.ZERO:
		_still = 0.0
		_stop = stop
		var line := Game.staff.bus.line_of(self)
		_stop_i = line.stops.find(stop) if line != null else -1
		_call_at(stop)


## The Bus Stop on the route the bus is standing at, or null.
func stop_here() -> Building:
	var best: Building = null
	var best_d := STOP_NEAR
	for stop in Game.staff.bus_route:
		var rc := Game.staff.stop_road_cell(stop)
		if rc == ParkMap.NO_CELL:
			continue
		var at := Game.map.cell_center(rc)
		var d := Vector2(at.x - position.x, at.z - position.z).length()
		if d < best_d:
			best_d = d
			best = stop
	return best


## (people who would get off, people who would get on) if the doors opened at `stop`.
func exchange_at(stop: Building) -> Vector2i:
	var line := Game.staff.bus.line_of(self)
	var lid := line.id if line != null else -1
	var off := 0
	var seats := 0
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			if v.bus_to() == stop or v.bus_stranded() or (line != null and not line.stops.has(v.bus_to())):
				off += v.party_size()
			else:
				seats += v.party_size()
	for x: Variant in staff_riders:
		var c := Game.live(x) as Commuter
		if c != null:
			if c.bus_to() == stop or c.bus_stranded() or (line != null and not line.stops.has(c.bus_to())):
				off += 1
			else:
				seats += 1
	var on := 0
	for v: Visitor in stop.queue:
		if is_instance_valid(v) and not v.dead and v.waiting_for_bus(stop, lid) and seats + on + v.party_size() <= BUS_ROOM:
			on += v.party_size()
	if Game.staff.shifts != null:
		on += mini(Game.staff.shifts.waiting_at(stop, lid).size(), maxi(0, BUS_ROOM - seats - on))
	return Vector2i(off, on)


## The stop the bus is driving to, or standing at while it dwells.
func current_stop() -> Building:
	return _stop if is_instance_valid(_stop) else null


# --- Mesh --------------------------------------------------------------------
# The chassis is shared between vehicles. Each driver has their own seated mesh.

## A new driver at the wheel (a change of shift, see Shifts).
func set_driver(p: NpcProfile) -> void:
	profile = p
	var plan := Seating.plan(kind)
	var mb := MeshBuilder.new()
	Person.bake(mb, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), p.variant, p.look, true, plan["reach"])
	_driver.mesh = mb.commit()
	if _crew != null:
		_crew.mesh = Seating.mesh(kind, {}, [], profile)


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
			# The old truck's picture came out pale: taken down toward its faded green.
			shell.add_art(k, Transform3D.IDENTITY, Color(0.74, 0.8, 0.7) if k == "old_truck" else Color.WHITE)
			_meshes[k] = shell.commit()
	var body := MeshInstance3D.new()
	body.mesh = _meshes[k]
	var plan := Seating.plan(k)
	var mb := MeshBuilder.new()
	Person.bake(mb, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), driver.variant, driver.look, true, plan["reach"])
	var person := MeshInstance3D.new()
	person.mesh = mb.commit()
	body.add_child(person)
	return body
