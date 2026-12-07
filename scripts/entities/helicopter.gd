class_name Helicopter
extends Node3D
## The air ambulance from an Emergency Helipad, with a pilot and a ranger
## aboard. Medical asks it to fly seriously ill or injured guests to a First
## Aid Clinic (or off the island to the mainland when there is none); when it
## has nothing else to do it flies to loose dinosaurs, far faster than a jeep:
## the ranger darts the animal from the air and, if no ranger jeep is coming
## for it, the helicopter lifts it home in a sling.
##
## Flies straight lines above the terrain (climbing over hills), lands
## vertically, and tilts into its direction of travel. The body, the main
## rotor and the tail rotor are three meshes built once with MeshBuilder.

const CRUISE_SPEED := 32.0     # m/s
const ACCEL := 7.0
const CLIMB := 7.0
const CRUISE_HEIGHT := 30.0    # above the ground on the way
const DART_HEIGHT := 14.0      # hovering over an animal to dart it
const SLING := 8.0             # how far below the helicopter a lifted animal hangs
const SPOOL_TIME := 3.0        # seconds for the rotor to reach full speed
const LOAD_TIME := 8.0
const UNLOAD_TIME := 5.0
const ROTOR_RADIUS := 4.3

var home: Building
## {"type": "case", "case": Dictionary} or {"type": "tranq", "target": Dinosaur}; {} when free.
var task := {}
var phase := "parked"
var status := "On the pad"
var cargo: Visitor = null
var sling: Dinosaur = null
var rotor := 0.0               # rotor speed, 0..1
var darted := 0                # animals darted from the air, all told

var _vel := Vector3.ZERO
var _goal := Vector3.ZERO      # x, z: where to; y: the height to be at there
var _land := false
var _timer := 0.0
var _heading := 0.0
var _rotor_mi: MeshInstance3D
var _tail_mi: MeshInstance3D
var _sound := false

static var _meshes: Array[ArrayMesh] = []


func setup(pad: Building) -> void:
	home = pad
	if _meshes.is_empty():
		_meshes = [_body_mesh(), _rotor_mesh(), _tail_rotor_mesh()]
	var body := MeshInstance3D.new()
	body.mesh = _meshes[0]
	add_child(body)
	_rotor_mi = MeshInstance3D.new()
	_rotor_mi.mesh = _meshes[1]
	_rotor_mi.position = Vector3(0, 3.05, -0.1)
	add_child(_rotor_mi)
	_tail_mi = MeshInstance3D.new()
	_tail_mi.mesh = _meshes[2]
	_tail_mi.position = Vector3(0.22, 2.25, -5.35)
	add_child(_tail_mi)
	position = _pad_spot()
	_heading = PI


func display_title() -> String:
	return "Air ambulance"


func is_free() -> bool:
	return task.is_empty()


## Whether it may be pulled off its current job for a medical emergency.
func can_divert() -> bool:
	return task.is_empty() or (String(task["type"]) == "tranq" and sling == null)


func assign_case(c: Dictionary) -> void:
	_drop_task()
	task = {"type": "case", "case": c}
	phase = "go"
	var v: Visitor = c["guest"]
	_set_goal(_landing_spot(Game.map.world_to_cell(v.position)), true)


func assign_tranq(d: Dinosaur) -> void:
	task = {"type": "tranq", "target": d}
	phase = "go"


## Lets go of whatever it was doing (the animal is set down where it is).
func _drop_task() -> void:
	if sling != null and is_instance_valid(sling):
		sling.carried = false
		sling.place_at(Game.map.nearest_walkable(Game.map.world_to_cell(position)))
	sling = null
	task = {}


## Called before it is removed (its helipad was demolished).
func dismiss() -> void:
	_drop_task()
	if cargo != null and is_instance_valid(cargo) and not cargo.dead:
		cargo.to_hospital(true)
	cargo = null
	Audio.detach_loop(self)


func lines() -> Array[String]:
	var out: Array[String] = [status]
	out.append("Rotor %d%%, %d m up" % [roundi(rotor * 100.0), roundi(position.y - _ground(position.x, position.z))])
	return out


# --- Update ----------------------------------------------------------------------

func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta) * Player.work_boost(self)
	if dt > 0.0:
		_work(dt)
	# The rotors turn in real time too, so they don't freeze when paused... but slow.
	var spin := rotor * (38.0 if dt > 0.0 else 0.0)
	_rotor_mi.rotation.y = wrapf(_rotor_mi.rotation.y + spin * delta, 0.0, TAU)
	_tail_mi.rotation.x = wrapf(_tail_mi.rotation.x + spin * 2.6 * delta, 0.0, TAU)
	var speed := Vector2(_vel.x, _vel.z).length()
	rotation = Vector3(-speed / CRUISE_SPEED * 0.22, _heading, 0.0)
	if cargo != null and is_instance_valid(cargo):
		cargo.position = position
	if sling != null and is_instance_valid(sling):
		sling.position = position - Vector3(0, SLING, 0)
		sling.rotation.y = _heading
	_update_sound()


func _update_sound() -> void:
	var want := rotor > 0.02
	if want and not _sound:
		Audio.attach_loop(self, "rotor", -20.0, 0.6)
	elif not want and _sound:
		Audio.detach_loop(self)
	_sound = want
	if want:
		Audio.set_loop(self, lerpf(-20.0, 0.0, rotor), lerpf(0.6, 1.0, rotor))


func _work(dt: float) -> void:
	if task.is_empty():
		_go_home(dt)
		return
	if String(task["type"]) == "case":
		_work_case(dt)
	else:
		_work_tranq(dt)


func _go_home(dt: float) -> void:
	if phase != "parked":
		phase = "return"
		status = "Flying back to the helipad"
		_set_goal(_pad_spot(), true)
		if _fly(dt):
			phase = "parked"
	if phase == "parked":
		status = "On the pad, ready to fly"
		rotor = maxf(0.0, rotor - dt / (SPOOL_TIME * 2.0))
		_vel = Vector3.ZERO


func _work_case(dt: float) -> void:
	var c: Dictionary = task["case"]
	if not is_instance_valid(c["guest"]) or (c["guest"] as Visitor).dead:
		task = {}
		cargo = null
		return
	var v: Visitor = c["guest"]
	if cargo == null and (v.emergency == "" or bool(c.get("done", false))):
		task = {}
		return
	match phase:
		"go":
			status = "Flying to %s" % v.display_name
			if _fly(dt):
				phase = "load"
				_timer = LOAD_TIME
				Game.medical.reached(c, self)
		"load":
			status = "Loading %s aboard" % v.display_name
			_timer -= dt
			if _timer <= 0.0:
				cargo = v
				v.carry_off("Being flown to %s" % ("the clinic" if Game.medical.nearest_clinic(position) != null else "hospital on the mainland"))
				phase = "carry"
				var clinic := Game.medical.nearest_clinic(position)
				if clinic != null:
					c["to"] = "clinic"
					_set_goal(_landing_spot(Game.map.world_to_cell(clinic.center())), true)
				else:
					c["to"] = "mainland"
					var off := _offshore()
					_set_goal(Vector3(off.x, _ground(off.x, off.z) + CRUISE_HEIGHT, off.z), false)
		"carry":
			status = "Flying %s to %s" % [v.display_name, "the clinic" if c.get("to", "") == "clinic" else "the mainland"]
			if _fly(dt):
				phase = "unload"
				_timer = UNLOAD_TIME
		"unload":
			status = "Handing %s over to the doctors" % v.display_name
			_timer -= dt
			if _timer <= 0.0:
				cargo = null
				Game.medical.delivered(c, true)
				task = {}
				phase = "return"


func _work_tranq(dt: float) -> void:
	if not is_instance_valid(task["target"]) or (task["target"] as Dinosaur).dead:
		_drop_task()
		return
	var d: Dinosaur = task["target"]
	var map := Game.map
	match phase:
		"go":
			if not d.loose:
				task = {}
				return
			status = "Flying a ranger to %s" % d.display_name
			_set_goal(Vector3(d.position.x, _ground(d.position.x, d.position.z) + DART_HEIGHT, d.position.z), false)
			# Close enough to take aim: it needn't be right overhead.
			if _fly(dt) or (_flat_to_goal().length() < 6.0 and absf(position.y - _goal.y) < 3.0):
				phase = "aim"
				_timer = 2.0
		"aim":
			status = "The ranger is aiming at %s" % d.display_name
			_set_goal(Vector3(d.position.x, _ground(d.position.x, d.position.z) + DART_HEIGHT, d.position.z), false)
			_fly(dt)
			_timer -= dt
			if d.state == Dinosaur.State.SLEEP:
				phase = "decide"
			elif _timer <= 0.0:
				d.tranquilize(90.0)
				darted += 1
				Game.charge(Game.TRANQ_COST, "Staff work")
				Game.post("%s has been darted from the air ambulance." % d.display_name, "good")
				phase = "decide"
		"decide":
			# A ranger jeep already on the way does the carrying; with nowhere safe
			# to take it (no home, or its enclosure is open) the rangers guard it.
			var jeep := false
			if Game.staff != null:
				for j in Game.staff.vehicles:
					if j.kind == "ranger" and j.has_job() and j.job.get("target") == d:
						jeep = true
			if jeep or d.home_cell == ParkMap.NO_CELL or map.is_region_public(map.region_of(d.home_cell)) or not d.loose:
				task = {}
				return
			phase = "hook"
			_timer = 4.0
		"hook":
			status = "Lowering the sling to %s" % d.display_name
			if d.state != Dinosaur.State.SLEEP:
				phase = "go"
				return
			_set_goal(Vector3(d.position.x, d.position.y + SLING + 0.5, d.position.z), false)
			if _fly(dt):
				_timer -= dt
				if _timer <= 0.0:
					sling = d
					d.carried = true
					phase = "lift"
					var h := map.cell_center(d.home_cell)
					_set_goal(Vector3(h.x, _ground(h.x, h.z) + SLING + 0.5, h.z), false)
		"lift":
			status = "Lifting %s home" % d.display_name
			if d.state == Dinosaur.State.SLEEP and d.sleep_left < 25.0:
				d.sleep_left = 25.0   # the ranger tops up the dose on the way
			if _fly(dt):
				sling = null
				d.carried = false
				d.place_at(d.home_cell)
				if Game.staff != null:
					Game.staff.returned += 1
				Game.post("The air ambulance lifted %s back into its enclosure." % d.display_name, "good")
				task = {}
				phase = "return"


# --- Flying ----------------------------------------------------------------------

func _ground(x: float, z: float) -> float:
	return maxf(Game.terrain.height_at(x, z), Game.WATER_LEVEL)


func _set_goal(p: Vector3, land: bool) -> void:
	_goal = p
	_land = land


func _flat_to_goal() -> Vector2:
	return Vector2(_goal.x - position.x, _goal.z - position.z)


## Flies towards _goal. True once there (landed, if landing).
func _fly(dt: float) -> bool:
	var ground := _ground(position.x, position.z)
	var on_ground := position.y <= ground + 0.05
	var to := _flat_to_goal()
	var dist := to.length()
	if on_ground and dist < 1.0 and absf(position.y - _goal.y) < 0.3:
		return true
	# Spin up before lifting off.
	if rotor < 1.0:
		rotor = minf(1.0, rotor + dt / SPOOL_TIME)
		if on_ground:
			return false
	# Across: speed up to cruise, slow down to arrive.
	var want := Vector2.ZERO
	if dist > 0.05:
		want = to / dist * minf(CRUISE_SPEED, sqrt(2.0 * ACCEL * dist) * 0.9)
	var hv := Vector2(_vel.x, _vel.z)
	hv = hv.move_toward(want, ACCEL * 1.5 * dt)
	if hv.length() > dist / maxf(dt, 0.001):
		hv = to / maxf(dt, 0.001)
	# Up and down: cruise well above the ground (and what's ahead), come down to
	# the goal's height near it, and only touch down once right over the spot.
	var alt := _goal.y
	if dist > 30.0:
		var ahead := position + Vector3(to.x, 0, to.y) / dist * minf(dist, 60.0)
		alt = maxf(alt, maxf(ground, _ground(ahead.x, ahead.z)) + CRUISE_HEIGHT)
	elif _land and dist > 2.0:
		alt = maxf(_goal.y + 6.0, ground + 4.0)
	var vy := clampf((alt - position.y) * 1.5, -CLIMB * (0.6 if _land and dist < 2.0 else 1.0), CLIMB)
	_vel = Vector3(hv.x, vy, hv.y)
	position += _vel * dt
	position.y = maxf(position.y, _ground(position.x, position.z))
	if hv.length() > 2.0:
		_heading = lerp_angle(_heading, atan2(hv.x, hv.y), minf(1.0, dt * 2.5))
	var there := _flat_to_goal().length() < 1.0 and absf(position.y - _goal.y) < 0.4
	if there and _land:
		position.y = _goal.y
		_vel = Vector3.ZERO
	return there


func _pad_spot() -> Vector3:
	var c := home.center() if is_instance_valid(home) else position
	return Vector3(c.x, Game.map.ground_y(c.x, c.z) + 0.3, c.z)


## Somewhere clear to set down near cell `c`: open, dry ground with no building
## or tree, as close as it can find.
func _landing_spot(c: Vector2i) -> Vector3:
	var map := Game.map
	var best := c
	var best_d := 1 << 30
	for dz in range(-7, 8):
		for dx in range(-7, 8):
			var o := c + Vector2i(dx, dz)
			var dd := dx * dx + dz * dz
			if dd < 9 or dd >= best_d or not map.in_bounds(o) or map.is_water(o) or map.building_at(o) != null:
				continue
			if map.tree[map.idx_v(o)] != 0 or map.path[map.idx_v(o)] != 0:
				continue
			best = o
			best_d = dd
	var p := map.cell_center(best)
	return Vector3(p.x, map.ground_y(p.x, p.z), p.z)


## A point out to sea beyond the nearest edge of the map (towards the mainland).
func _offshore() -> Vector3:
	var size := Game.map.n * Game.CELL
	var x := position.x
	var z := position.z
	var edges := [x, size - x, z, size - z]
	var k := 0
	for i in 4:
		if float(edges[i]) < float(edges[k]):
			k = i
	match k:
		0:
			x = -80.0
		1:
			x = size + 80.0
		2:
			z = -80.0
		_:
			z = size + 80.0
	return Vector3(x, 0, z)


# --- Meshes ----------------------------------------------------------------------

## A light twin-skid helicopter: white with a park-green band, a dark canopy,
## an orange tail and the green first-aid cross on the doors. Faces +Z.
static func _body_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var white := Color(0.93, 0.93, 0.9)
	var green := Color(0.16, 0.48, 0.3)
	var orange := Color(0.95, 0.48, 0.12)
	var dark := Color(0.14, 0.15, 0.16)
	var glass := Color(0.22, 0.32, 0.4)
	var at := func(p: Vector3) -> Transform3D: return Transform3D(Basis(), p)
	var along := Basis(Vector3.RIGHT, PI * 0.5)   # a cylinder lying along +Z
	mb.mat = Tex.S_METAL
	# Cabin: a rounded pod, with the band round its waist.
	mb.add_sphere(at.call(Vector3(0, 1.65, 0.2)), Vector3(1.05, 1.0, 2.0), 10, 6, white)
	mb.add_sphere(at.call(Vector3(0, 1.3, 0.15)), Vector3(1.02, 0.62, 1.88), 10, 4, green)
	# Canopy over the front seats.
	mb.mat = Tex.S_GLASS
	mb.add_sphere(at.call(Vector3(0, 1.9, 1.05)), Vector3(0.92, 0.78, 1.15), 10, 5, glass)
	mb.mat = Tex.S_METAL
	# Engine cowling and mast.
	mb.add_box(at.call(Vector3(0, 2.62, -0.35)), Vector3(0.95, 0.5, 1.7), white.darkened(0.05))
	mb.add_box(at.call(Vector3(0, 2.62, -1.25)), Vector3(0.6, 0.36, 0.3), dark)
	mb.add_cylinder(at.call(Vector3(0, 2.85, -0.1)), 0.12, 0.1, 0.25, 6, dark)
	# Tail boom, fin and tailplane.
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 2.0, -1.3)), 0.34, 0.14, 4.2, 7, white)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, 2.6, -5.3)), Vector3(0.1, 1.25, 0.75), orange)
	mb.add_box(at.call(Vector3(0, 2.05, -4.7)), Vector3(1.5, 0.07, 0.42), orange)
	mb.add_box(at.call(Vector3(0, 2.0, -3.2)), Vector3(0.3, 0.3, 0.9), orange)
	# Skids on struts.
	for sx: float in [-1.0, 1.0]:
		mb.add_cylinder(Transform3D(along, Vector3(sx * 0.9, 0.08, -1.3)), 0.06, 0.06, 3.3, 5, dark)
		mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.6), Vector3(sx * 0.9, 0.2, 2.1)), Vector3(0.1, 0.1, 0.4), dark)
		for sz: float in [-0.7, 0.9]:
			mb.add_box(Transform3D(Basis(Vector3.BACK, sx * 0.35), Vector3(sx * 0.78, 0.45, sz)), Vector3(0.07, 0.85, 0.07), dark)
	# The first-aid cross on both doors (white on green, the usual first-aid sign).
	for sx: float in [-1.0, 1.0]:
		var face := Basis(Vector3.UP, sx * PI * 0.5)
		mb.add_sign(Transform3D(face, Vector3(sx * 1.06, 1.8, -0.1)), 0.62, 0.62, green, Tex.SIGN_CROSS, white)
	# Lights: a red beacon on the cowling, landing light under the nose.
	mb.mat = Tex.S_PLAIN
	mb.add_box(at.call(Vector3(0, 2.92, -0.95)), Vector3(0.16, 0.12, 0.16), Color(0.95, 0.2, 0.15))
	mb.add_box(at.call(Vector3(0, 0.75, 1.85)), Vector3(0.24, 0.1, 0.12), Color(1.0, 0.96, 0.8))
	return mb.commit()


## Four blades and a hub (spun about Y by the helicopter).
static func _rotor_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var dark := Color(0.12, 0.12, 0.13)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, -0.05, 0)), 0.22, 0.18, 0.2, 6, Color(0.6, 0.62, 0.65))
	for k in 2:
		var b := Basis(Vector3.UP, k * PI * 0.5)
		mb.add_box(Transform3D(b, Vector3(0, 0.05, 0)), Vector3(0.24, 0.04, ROTOR_RADIUS * 2.0), dark)
		# Yellow tips, so the turning disc reads from above.
		for s: float in [-1.0, 1.0]:
			mb.add_box(Transform3D(b, Vector3(0, 0.06, s * (ROTOR_RADIUS - 0.25))), Vector3(0.25, 0.045, 0.5), Color(0.95, 0.8, 0.15))
	return mb.commit()


## Two small blades turning about X, on the left of the fin.
static func _tail_rotor_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_METAL
	mb.add_box(Transform3D(), Vector3(0.04, 1.2, 0.14), Color(0.12, 0.12, 0.13))
	mb.add_box(Transform3D(), Vector3(0.08, 0.16, 0.16), Color(0.6, 0.62, 0.65))
	return mb.commit()
