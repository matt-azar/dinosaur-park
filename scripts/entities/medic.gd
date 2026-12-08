class_name Medic
extends Node3D
## The paramedic from a First Aid Clinic, in a small rapid-response buggy.
## Medical sends them to a guest who has collapsed: they drive there (over any
## dry ground, faster on roads), treat the guest on the spot, and either see
## them back on their feet or, if it is serious, drive them to the clinic.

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
var _parked := false
var _sound := false
var _drove := false
## Steering, speed, lanes and looking out for others: see Drive.
var drive: Drive
## The owner at the wheel (as Vehicle).
var pilot: Player = null
var _driver: MeshInstance3D
var _crew: MeshInstance3D
var test_input := Vector2.INF

static var _mesh: ArrayMesh


func setup(clinic: Building) -> void:
	home = clinic
	profile = NpcProfile.new(Person.TYPE_DRIVER if randf() < 0.5 else Person.TYPE_CLEANER)
	display_name = "Paramedic %s" % profile.first_name
	if _mesh == null:
		_mesh = _make_mesh()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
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
	drive.wheelbase = 1.9
	drive.track = 1.3
	drive.length = 3.0
	drive.width = 1.5
	drive.accel = 6.0
	drive.offroad_factor = OFFROAD_FACTOR
	position = Game.map.cell_center(_park_cell())


func display_title() -> String:
	return display_name


func is_free() -> bool:
	return case.is_empty()


func lines() -> Array[String]:
	return [status, "From the %s" % home.display_name() if is_instance_valid(home) else ""]


func assign(c: Dictionary) -> void:
	if pilot != null:
		pilot.say("Paramedic", "Boss, a guest needs me! Hand her back, quick (stop, then E).")
	case = c
	phase = "go"
	_route.clear()
	_repath = 0.0
	_parked = false


## Called before it is removed (its clinic was demolished).
func dismiss() -> void:
	if pilot != null:
		pilot.end_drive()
	drive.retire()
	if cargo != null and is_instance_valid(cargo) and not cargo.dead:
		cargo.to_hospital(false)
	cargo = null
	Audio.detach_loop(self)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta) * Player.work_boost(self)
	if dt <= 0.0 and pilot == null:
		return
	var moving := not _route.is_empty()
	if pilot != null:
		var throttle := 0.0
		var turn := 0.0
		if test_input != Vector2.INF:
			throttle = test_input.x
			turn = test_input.y
		elif pilot.rig != null and pilot.rig.walking() and not get_viewport().gui_get_focus_owner() is LineEdit:
			throttle = float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN))
			turn = float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)) - float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT))
		drive.manual(throttle, turn, minf(delta, 0.1), top_speed())
		_heading = drive.heading
		moving = absf(drive.speed) > 0.3
	else:
		_work(dt)
		if not _drove:
			drive.idle(dt)
			_heading = drive.heading
	_drove = false
	position.y = Game.map.road_y(position.x, position.z)
	rotation.y = _heading
	if cargo != null and is_instance_valid(cargo):
		cargo.position = position
	if moving != _sound:
		_sound = moving
		if moving:
			Audio.attach_loop(self, "engine_jeep", -3.0, 1.15)
		else:
			Audio.detach_loop(self)


# The owner at the wheel: the same calls as Vehicle.

func busy_with() -> String:
	return status if not case.is_empty() else ""


func take_over(pl: Player) -> String:
	var doing := busy_with()
	pilot = pl
	_driver.visible = false
	_crew.visible = true
	_parked = false
	if doing != "":
		return "Boss, a guest is waiting on me: I'm %s. ... If you insist. She's yours, but be quick." % (doing.left(1).to_lower() + doing.substr(1))
	return "The buggy's all yours, boss."


func hand_back() -> void:
	pilot = null
	_driver.visible = true
	_crew.visible = false
	OwnerJobs.resume(self)
	_repath = 0.0
	_parked = false
	if not _route.is_empty():
		_go_to(Game.map.world_to_cell(_route[_route.size() - 1]))


func can_get_out() -> bool:
	return absf(drive.speed) < 0.6


func driver_eye() -> Vector3:
	return global_transform * Seating.eye("medic", Seating.plan("medic")["driver"])


func top_speed() -> float:
	return SPEED * 1.8   # the owner's top speed, half as fast again as it was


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
	var v: Visitor = case["guest"]
	if cargo == null and (v.emergency == "" or bool(case.get("done", false))):
		_finish()
		return
	match phase:
		"go":
			status = "Racing to %s" % v.display_name
			var flat := Vector2(v.position.x - position.x, v.position.z - position.z).length()
			if flat < 4.0:
				_route.clear()
				phase = "treat"
				_timer = TREAT_TIME
				Game.medical.reached(case, self)
				return
			_repath -= dt
			if _repath <= 0.0 or _route.is_empty():
				_repath = 2.0
				if not _go_to(Game.map.world_to_cell(v.position)):
					# Nowhere to drive to: the paramedic runs the rest of the way.
					position = Vector3(v.position.x, position.y, v.position.z) + Vector3(2.0, 0, 0)
					drive.halt()
			_drive(dt, SPEED)
		"treat":
			status = "Treating %s" % v.display_name
			_timer -= dt
			if _timer <= 0.0:
				if bool(case["critical"]):
					cargo = v
					v.carry_off("Being driven to the %s" % home.display_name())
					phase = "carry"
					_go_to(_park_cell())
				else:
					Game.medical.treated_on_spot(case)
					_finish()
		"carry":
			status = "Driving %s to the clinic" % v.display_name
			if _route.is_empty() or _drive(dt, SPEED):
				cargo = null
				Game.medical.delivered(case, false)
				_finish()


func _finish() -> void:
	case = {}
	phase = ""
	cargo = null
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


## A small white rapid-response buggy: a green band, the first-aid cross on the
## bonnet sides, a light bar and a stretcher rack behind the seats.
static func _make_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	var white := Color(0.93, 0.93, 0.9)
	var green := Color(0.16, 0.48, 0.3)
	var dark := Color(0.13, 0.13, 0.14)
	var at := func(p: Vector3) -> Transform3D: return Transform3D(Basis(), p)
	var long := 3.0
	mb.mat = Tex.S_METAL
	mb.add_box(at.call(Vector3(0, 0.75, 0)), Vector3(1.5, 0.5, long), white)
	mb.add_box(at.call(Vector3(0, 0.62, 0)), Vector3(1.52, 0.16, long + 0.02), green)
	mb.add_box(at.call(Vector3(0, 1.08, 0.85)), Vector3(1.4, 0.2, 0.9), white)
	# Roll cage and roof.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-0.35, 0.4]:
			mb.add_box(at.call(Vector3(sx * 0.66, 1.62, sz)), Vector3(0.07, 1.29, 0.07), dark)
	mb.add_box(at.call(Vector3(0, 2.29, 0.02)), Vector3(1.45, 0.08, 1.0), white)
	# Light bar: blue and white.
	mb.mat = Tex.S_PLAIN
	mb.add_box(at.call(Vector3(-0.35, 2.39, 0.02)), Vector3(0.5, 0.12, 0.2), Color(0.2, 0.4, 1.0))
	mb.add_box(at.call(Vector3(0.35, 2.39, 0.02)), Vector3(0.5, 0.12, 0.2), Color(0.95, 0.95, 1.0))
	for sx: float in [-1.0, 1.0]:
		mb.add_box(at.call(Vector3(sx * 0.5, 0.85, long * 0.5 + 0.01)), Vector3(0.22, 0.16, 0.05), Color(1.0, 0.96, 0.75))
		mb.add_box(at.call(Vector3(sx * 0.55, 0.85, -long * 0.5 - 0.01)), Vector3(0.18, 0.14, 0.05), Color(0.85, 0.15, 0.1))
	# Seats and the stretcher on its rack at the back.
	mb.add_box(at.call(Vector3(0, 1.15, 0.0)), Vector3(1.2, 0.3, 0.45), Color(0.2, 0.22, 0.24))
	mb.add_box(at.call(Vector3(0, 1.1, -1.0)), Vector3(0.6, 0.12, 0.95), Color(0.9, 0.5, 0.15))
	# First-aid cross on both sides of the bonnet.
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		mb.add_sign(Transform3D(Basis(Vector3.UP, sx * PI * 0.5), Vector3(sx * 0.76, 0.85, 0.85)), 0.34, 0.34, green, Tex.SIGN_CROSS, white)
	# Wheels.
	var turn := Basis(Vector3.BACK, -PI * 0.5)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.mat = Tex.S_PLAIN
			mb.add_cylinder(Transform3D(turn, Vector3(sx * 0.72 - 0.14, 0.36, sz * long * 0.32)), 0.36, 0.36, 0.28, 8, dark)
	return mb.commit()
