class_name Medic
extends Node3D
## The paramedic from a First Aid Clinic, in a small rapid-response buggy.
## Medical sends them to a guest who has collapsed: they drive there (over any
## dry ground, faster on roads), treat the guest on the spot, and either see
## them back on their feet or, if it is serious, drive them to the clinic.
##
## On the tick (2026-12-12, docs/perf/tick-rest.md): `Medical` steps its
## paramedics in `sim_tick` and draws them between ticks in `draw_frame`
## (`Security` does the same for its carts). With the owner at the wheel the
## buggy is his, frame by frame, in `_process`.

const SPEED := 10.0
const OFFROAD_FACTOR := 0.65
const TREAT_TIME := 8.0

var profile: NpcProfile
var home: Building
var display_name := ""
var case := {}
var phase := ""           # "", "go", "treat", "carry"
var status := "Waiting at the clinic"
var cargo: Visitor = null

var _route: Array[Vector3] = []
var _heading := 0.0
var _timer := 0.0
var _repath := 0.0
var _on_foot := false
var _parked := false
var _sound := false
var _drove := false
## Steering, speed, lanes and looking out for others: see Drive.
var _wheels: WheelSet
var drive: Drive
## The owner at the wheel (as Vehicle).
var pilot: Player = null
var _driver: MeshInstance3D
var _crew: MeshInstance3D
var test_input := Vector2.INF
## Where it was and how it faced at the last two ticks (`rotation.y` is only
## what is drawn, `_heading` is where the simulation has it).
var _ease := Eased.new(self)
var _heading_was := 0.0
var _yaw_shown := 0.0

static var _mesh: ArrayMesh


func setup(clinic: Building) -> void:
	home = clinic
	profile = _new_profile()
	display_name = _title()
	var mi := MeshInstance3D.new()
	mi.mesh = _shared_mesh()
	add_child(mi)
	# The paramedic at the wheel, and on the other seat while the owner drives.
	var plan := Seating.plan("medic")
	var mb := MeshBuilder.new()
	Person.bake(mb, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), profile.variant, profile.look, true, plan["reach"])
	_driver = MeshInstance3D.new()
	_driver.mesh = mb.commit()
	add_child(_driver)
	_crew = MeshInstance3D.new()
	_crew.mesh = Seating.mesh("medic", {}, [], profile)
	_crew.visible = false
	add_child(_crew)
	drive = Drive.new(self)
	_wheels = WheelSet.new(_art_key())
	mi.add_child(_wheels)
	drive.wheelbase = 1.9
	drive.track = 1.3
	drive.length = 3.0
	drive.width = 1.5
	drive.accel = 6.0
	drive.offroad_factor = OFFROAD_FACTOR
	position = Game.map.cell_center(_park_cell())
	drive.park_clear()
	_heading = drive.heading
	_ease.reset()


# What the Security Post's cart (SecurityCart) does differently.

## A new crew (a change of shift, see Shifts).
func set_driver(p: NpcProfile) -> void:
	profile = p
	display_name = _title()
	var plan := Seating.plan("medic")
	var mb := MeshBuilder.new()
	Person.bake(mb, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), p.variant, p.look, true, plan["reach"])
	_driver.mesh = mb.commit()
	_crew.mesh = Seating.mesh("medic", {}, [], profile)


func _new_profile() -> NpcProfile:
	return NpcProfile.new(Person.TYPE_DRIVER if randf() < 0.5 else Person.TYPE_CLEANER)


func _title() -> String:
	return "Paramedic %s" % profile.first_name


## What the owner calls the person at the wheel.
func crew_word() -> String:
	return "paramedic"


func _art_key() -> String:
	return "medic_buggy"


func _shared_mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = _make_mesh()
	return _mesh


func display_title() -> String:
	return display_name


func is_free() -> bool:
	return case.is_empty()


func lines() -> Array[String]:
	return [status, "From the %s" % home.display_name() if is_instance_valid(home) else ""]


func assign(c: Dictionary) -> void:
	if pilot != null:
		pilot.say("Paramedic", "Boss, a guest needs me! Hand her back, quick (stop, then %s)." % Keys.short("use"))
	case = c
	phase = "go"
	_route.clear()
	_repath = 0.0
	_parked = false


## Called before it is removed (its clinic was demolished).
func dismiss() -> void:
	if pilot != null:
		pilot.leave_controls()
	drive.retire()
	if cargo != null and is_instance_valid(cargo) and not cargo.dead:
		cargo.to_hospital(false)
	cargo = null
	Audio.detach_loop(self)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func _ready() -> void:
	set_process(pilot != null)


## One tick of the crew's work. Nothing while the owner drives it.
func sim_tick(tick: float) -> void:
	if pilot != null:
		return
	_wheels.previous = drive.traveled
	var dt := tick * Player.work_boost(self)
	_heading_was = _heading
	_work(dt)
	if not _drove:
		drive.idle(dt)
		_heading = drive.heading
	_drove = false
	position.y = Game.map.road_y(position.x, position.z)
	if cargo != null and is_instance_valid(cargo):
		cargo.position = position
	_ease.ticked()
	_engine(not _route.is_empty())


## Drawn between its last two ticks.
func draw_frame(_delta: float, alpha: float) -> void:
	if pilot != null:
		return
	_ease.draw(alpha)
	_wheels.draw(drive.traveled, alpha if _ease.stamp == Sim.tick else 1.0)
	var yaw := lerp_angle(_heading_was, _heading, alpha) if alpha < 1.0 and _ease.stamp == Sim.tick else _heading
	if yaw != _yaw_shown:
		_yaw_shown = yaw
		rotation.y = yaw


## The owner at the wheel, in real time whatever the game's speed.
func _process(delta: float) -> void:
	if pilot == null:
		set_process(false)
		return
	var keys := pilot.steering() if test_input == Vector2.INF else Vector3(test_input.x, test_input.y, 0.0)
	drive.manual(keys.x, keys.y, minf(delta, 0.1), top_speed())
	_wheels.draw(drive.traveled)
	_heading = drive.heading
	_drove = false
	position.y = Game.map.road_y(position.x, position.z)
	_yaw_shown = _heading
	rotation.y = _heading
	if cargo != null and is_instance_valid(cargo):
		cargo.position = position
	_engine(absf(drive.speed) > 0.3)


## The engine is heard while it moves.
func _engine(moving: bool) -> void:
	if moving != _sound:
		_sound = moving
		if moving:
			Audio.attach_loop(self, "engine_jeep", -3.0, 1.15)
		else:
			Audio.detach_loop(self)


# The owner at the wheel: the calls every vehicle he takes over shares
# (Player.take_controls).

func can_take() -> bool:
	return pilot == null


func busy_with() -> String:
	return status if not case.is_empty() else ""


func take_over(pl: Player) -> String:
	var doing := busy_with()
	pilot = pl
	_took_over()
	if doing != "":
		return "Boss, a guest is waiting on me: I'm %s. ... If you insist. She's yours, but be quick." % (doing.left(1).to_lower() + doing.substr(1))
	return "The buggy's all yours, boss."


## The owner has the wheel: his seat, and the buggy is his frame by frame.
func _took_over() -> void:
	_driver.visible = false
	_crew.visible = true
	_parked = false
	_ease.reset()
	_yaw_shown = _heading
	rotation.y = _heading
	set_process(true)


func hand_back() -> void:
	pilot = null
	_driver.visible = true
	_crew.visible = false
	_ease.reset()
	_heading_was = _heading
	OwnerJobs.resume(self)
	_repath = 0.0
	_parked = false
	if not _route.is_empty():
		_go_to(Game.map.world_to_cell(_route[_route.size() - 1]))


func can_get_out() -> bool:
	return drive.can_get_out()


func driver_eye() -> Vector3:
	return global_transform * Seating.eye("medic", Seating.plan("medic")["driver"])


func top_speed() -> float:
	return SPEED * 1.8   # the owner's top speed, half as fast again as it was


func _treat(on_foot: bool) -> void:
	_route.clear()
	_on_foot = on_foot
	phase = "treat"
	_timer = TREAT_TIME
	Game.medical.reached(case, self)


func _work(dt: float) -> void:
	if case.is_empty():
		status = "Waiting at the clinic"
		if not _parked:
			if _route.is_empty() and not _go_to(_park_cell()):
				_parked = true
			if _drive(dt, SPEED * 0.7):
				_parked = true
		return
	if not is_instance_valid(case["guest"]) or (case["guest"] as Visitor).dead:
		_finish()
		return
	var v: Visitor = Game.live(case["guest"])
	if cargo == null and (v.emergency == "" or bool(case.get("done", false))):
		_finish()
		return
	match phase:
		"go":
			status = "Racing to %s" % v.display_name
			var flat := Vector2(v.position.x - position.x, v.position.z - position.z).length()
			if flat < 4.0:
				_treat(false)
				return
			_repath -= dt
			if _repath <= 0.0 or _route.is_empty():
				_repath = 2.0
				if not _go_to(Game.map.world_to_cell(v.position)):
					# The paramedic runs the rest of the way. Leave the buggy
					# here, even if the next cell beside the guest is clear.
					drive.halt()
					_treat(true)
					return
			_drive(dt, SPEED)
		"treat":
			status = "Treating %s" % v.display_name
			_timer -= dt
			if _timer <= 0.0:
				# With no road back from the guest, give aid on the spot,
				# just as when the route is cut during the trip home.
				if bool(case["critical"]) and not _on_foot:
					cargo = v
					v.carry_off("Being driven to the %s" % home.display_name())
					phase = "carry"
					_go_to(_park_cell())
				else:
					Game.medical.treated_on_spot(case)
					_finish()
		"carry":
			status = "Driving %s to the clinic" % v.display_name
			var park := _park_cell()
			if _route.is_empty() and park != ParkMap.NO_CELL and cell().distance_squared_to(park) > 9 and not _go_to(park):
				# No way back to the clinic (the road was cut, or it is gone): he
				# does what he can where he stands.
				cargo = null
				v.position = position
				Game.medical.treated_on_spot(case)
				_finish()
			elif _route.is_empty() or _drive(dt, SPEED):
				cargo = null
				Game.medical.delivered(case, false)
				_finish()


func _finish() -> void:
	case = {}
	phase = ""
	cargo = null
	_route.clear()
	_parked = false


## Its building has been moved: standing idle, it drives to its new place.
func home_moved() -> void:
	if pilot == null and is_free():
		_route.clear()
		_parked = false


func _park_cell() -> Vector2i:
	if not is_instance_valid(home):
		return cell()
	var cells := Game.map.access_cells(home, "road")
	if cells.is_empty():
		cells = Game.map.access_cells(home, "dino")
	if cells.is_empty():
		return Game.map.nearest_walkable(home.origin + Vector2i(-1, 0), 6)
	return cells[0]


func _go_to(c: Vector2i) -> bool:
	_route = Game.map.vehicle_route(cell(), c)
	if _route.size() > 1:
		_route.pop_front()
	return not _route.is_empty()


## Advances along the route. True when it is finished. Drives like the other
## vehicles (see Drive): arcs through corners, its own lane, room for others.
func _drive(dt: float, speed: float) -> bool:
	var done := drive.drive(_route, dt, speed)
	_heading = drive.heading
	_drove = true
	return done


## The paramedics' buggy: an imported model like the rest of the fleet (cream
## and sage green, crosses on the bonnet and sides, a stretcher on the deck).
static func _make_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.add_art("medic_buggy", Transform3D.IDENTITY)
	return mb.commit()
