class_name Helicopter
extends Node3D
## The park's helicopter from a Helipad, with a pilot and a ranger aboard.
## Between calls the owner may take the controls for a look at the park from
## above (`board`, `_fly_manual`; Player.busy "fly"): an emergency or a loose
## dinosaur still comes first, the pilot takes over with the owner aboard and
## hands the controls back afterward. Medical asks it to fly seriously ill or injured guests to a First
## Aid Clinic (or off the island to the mainland when there is none); when it
## has nothing else to do it flies to loose dinosaurs, far faster than a jeep:
## the ranger darts the animal from the air and, if no ranger jeep is coming
## for it, the helicopter lifts it home in a sling.
##
## Flies straight lines above the terrain (climbing over hills), lands
## vertically, and tilts into its direction of travel. The body, the main
## rotor and the tail rotor are cached separately so each rotor can spin.
##
## On the tick (2026-12-12, docs/perf/tick-rest.md): the pilot's flying and
## the work (`_work`) step in `sim_tick`, called by Medical, and `draw_frame`
## puts the helicopter between its last two ticks and turns the rotors. The
## owner's own flying, his gun and the hit marker stay per frame in real time
## (`_process`, which runs only while he is aboard).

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
const TURN := 1.5              # rad/s with the owner at the controls
const CEILING := 140.0         # m above the sea, the highest the owner may take it
const OVER_BUILDING := 9.0     # kept this far above the ground over buildings...
const OVER_TREE := 10.0        # ...and over trees
const EDGE := 120.0            # how far out to sea beyond the map it may go
const COCKPIT := Vector3(0.0, 1.72, 1.35)   # the owner's eyes, in its own space
## The minigun under the nose (Matt, 2026-12-09: pest control when the goats
## and pigs overrun the park). Only the owner fires it, only at livestock.
const GUN_MOUNT := Vector3(0.0, 0.66, 1.75)
const GUN_REACH := 180.0       # meters
const GUN_DAMAGE := 220.0      # a second on what the burst is on (a goat has 40)
const GUN_SPREAD := 0.9        # meters round the line of fire that count as a hit
const TRACER_SPEED := 320.0    # meters a second the streaks fly, as drawn
const GUN_SCARE := 45.0        # meters from the strike at which livestock bolts

var profile: NpcProfile
var home: Building
## {"type": "case", "case": Dictionary} or {"type": "tranq", "target": Dinosaur}; {} when free.
var task := {}
var phase := "parked"
var status := "On the pad"
var cargo: Visitor = null
var sling: Dinosaur = null
var rotor := 0.0               # rotor speed, 0..1
var darted := 0                # animals darted from the air, all told
## The owner at the controls (or riding along while the pilot answers a call).
var pilot: Player = null
## The owner has told the pilot to take the calls (H): Medical may assign it.
var yields := false
var _told := {}                # calls the pilot has pointed out to the owner
var _tell_t := 0.0
var _auto := false             # the pilot has taken over from the owner for a call
var _roll := 0.0
## --flytest: (forward, turn, up) in place of the keys.
var test_input := Vector3.INF

var _vel := Vector3.ZERO
var _goal := Vector3.ZERO      # x, z: where to; y: the height to be at there
var _land := false
var _timer := 0.0
var _heading := 0.0
var _rotor_mi: MeshInstance3D
var _tail_mi: MeshInstance3D
var _sound := false
## The gun is armed (G while the owner flies; off whenever he takes the controls).
var gun_on := false
var firing := false
var gun_kills := 0
## --flytest: where to aim and whether to fire, in place of the view and the mouse.
var test_aim := Vector3.INF
var test_fire := false
var _gun: MeshInstance3D
var _barrels: MeshInstance3D
var _tracer: MeshInstance3D
var _tracer_t := 0.0
var _flash: MeshInstance3D
var _fx_t := 0.0
var _scare_t := 0.0
# The gun's hit marker (Matt, 2026-12-12: the rifle's hitmarker and thud,
# brought to the park's gun): `Hud._draw_reticle` draws it while mark_t lasts.
var mark_t := 0.0
var mark_kill := false
var _thud_t := 0.0            # real seconds to the next thud (a minigun hits many times a second)
const THUD_GAP := 0.11
var _gun_sound := false
var _strike := Vector3.INF     # where the burst is landing
## Where it was at the last two ticks, and how it was tilted there (nose
## down, heading, roll): what is drawn lies between.
var _ease := Eased.new(self)
var _tilt := Vector3.ZERO
var _tilt_was := Vector3.ZERO
var _flown := false            # the owner flew it since the last tick
var _spun := false             # the rotors turned last frame

static var _meshes: Array[ArrayMesh] = []


func setup(pad: Building) -> void:
	profile = NpcProfile.new(Person.TYPE_DRIVER if randf() < 0.5 else Person.TYPE_RANGER)
	home = pad
	if _meshes.is_empty():
		_meshes = [_body_mesh(), _rotor_mesh(), _tail_rotor_mesh()]
	var body := MeshInstance3D.new()
	body.mesh = _meshes[0]
	add_child(body)
	_rotor_mi = MeshInstance3D.new()
	_rotor_mi.mesh = _meshes[1]
	_rotor_mi.position = Vector3(0, 3.08, -0.64)
	add_child(_rotor_mi)
	_tail_mi = MeshInstance3D.new()
	_tail_mi.mesh = _meshes[2]
	_tail_mi.position = Vector3(0.22, 2.25, -5.35)
	add_child(_tail_mi)
	if _meshes.size() < 5:
		_meshes.append(_gun_mesh())
		_meshes.append(_barrel_mesh())
	_gun = MeshInstance3D.new()
	_gun.mesh = _meshes[3]
	_gun.position = GUN_MOUNT
	add_child(_gun)
	_barrels = MeshInstance3D.new()
	_barrels.mesh = _meshes[4]
	_barrels.position = Vector3(0, -0.22, 0.2)
	_gun.add_child(_barrels)
	if DisplayServer.get_name() != "headless":
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.albedo_color = Color(1.0, 0.86, 0.45)
		glow.cull_mode = BaseMaterial3D.CULL_DISABLED
		var streak := BoxMesh.new()
		streak.size = Vector3(0.05, 0.05, 1.0)
		_tracer = MeshInstance3D.new()
		_tracer.mesh = streak
		_tracer.material_override = glow
		_tracer.top_level = true
		_tracer.visible = false
		_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_tracer)
		var burst := SphereMesh.new()
		burst.radius = 0.16
		burst.height = 0.32
		burst.radial_segments = 6
		burst.rings = 3
		_flash = MeshInstance3D.new()
		_flash.mesh = burst
		_flash.material_override = glow
		_flash.position = Vector3(0, -0.22, 1.25)
		_flash.visible = false
		_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gun.add_child(_flash)
	position = _pad_spot()
	_heading = PI
	_tilt = Vector3(0.0, _heading, 0.0)
	_tilt_was = _tilt
	rotation = _tilt
	_ease.reset()


func _ready() -> void:
	set_process(pilot != null)


func display_title() -> String:
	return "Helicopter"


## Whether the owner can take the controls now: on its pad with nothing to do.
func can_board() -> bool:
	return pilot == null and task.is_empty() and phase == "parked"


func board(pl: Player) -> void:
	pilot = pl
	gun_on = false
	yields = false
	_told.clear()
	phase = "manual"
	_auto = false
	_vel = Vector3.ZERO
	_flown = true
	set_process(true)


## The pilot is flying it although the owner is aboard (a call came in).
func on_call() -> bool:
	return pilot != null and not task.is_empty()


## Whether it stands on ground the owner can step out onto.
func can_alight() -> bool:
	if pilot == null or not task.is_empty() or Vector2(_vel.x, _vel.z).length() > 0.5:
		return false
	if position.y > _floor(position.x, position.z) + 0.1:
		return false
	var map := Game.map
	var c := map.world_to_cell(position)
	if not map.in_bounds(c) or map.is_water(c) or map.tree[map.idx_v(c)] != 0:
		return false
	var b := map.building_at(c)
	return b == null or b.data.get("kind", "") == "helipad"


## The owner gets out (or is put down, if it is in the air): the pilot flies it
## home unless it already stands on its pad.
func leave() -> void:
	pilot = null
	yields = false
	_auto = false
	_roll = 0.0
	_flown = true
	_work_gun(0.0, false)   # the gun is made safe
	OwnerJobs.resume(self)
	var pad := _pad_spot()
	if task.is_empty() and Vector2(pad.x - position.x, pad.z - position.z).length() < 2.5 and position.y < pad.y + 0.3:
		position = pad
		phase = "parked"
	elif task.is_empty():
		phase = "return"


## On the ground (or as low as it can get), standing still.
func landed() -> bool:
	return position.y <= _floor(position.x, position.z) + 0.1 and Vector2(_vel.x, _vel.z).length() < 0.5


## A call the owner has not taken: {"text": what the pilot says} or {}.
## Guests nobody is coming for, and dinosaurs loose with nobody after them.
func waiting_call() -> Dictionary:
	if Game.medical != null:
		for c in Game.medical.cases:
			var g: Visitor = Game.live(c["guest"])
			if c["by"] == null and is_instance_valid(g) and not g.dead and not g.hidden:
				return {"key": g, "text": "%s is down, %s. Land beside %s and press %s, or %s and I'll fly it." % [g.display_name, _bearing(g.position), g.him(), Keys.short("drive"), Keys.short("hand_call")]}
	for d in Game.dinosaurs:
		if d.loose and not d.dead and not d.carried and d.state != Dinosaur.State.SLEEP and (Game.staff == null or Game.staff.ranger_for(d) == null):
			return {"key": d, "text": "%s is loose, %s. Get over it and press %s to dart it, or %s and I'll see to it." % [d.display_name, _bearing(d.position), Keys.short("drive"), Keys.short("hand_call")]}
	return {}


## "240 m to the north-east" of the helicopter.
func _bearing(p: Vector3) -> String:
	var to := Vector2(p.x - position.x, p.z - position.z)
	return "%s to the %s" % [Units.dist(to.length(), false, 10), ParkMap.compass(to.x, to.y)]


## H: the pilot takes the calls until the next one is done.
func hand_to_pilot() -> void:
	yields = true
	if pilot != null:
		pilot.say("Pilot", "I have the controls.")


func eye() -> Vector3:
	return global_transform * COCKPIT


func is_free() -> bool:
	return task.is_empty() and (pilot == null or yields)


## Whether it may be pulled off its current job for a medical emergency.
func can_divert() -> bool:
	if pilot != null and not yields:
		return false   # the owner is flying it: he does the job himself, or hands it over (H)
	return task.is_empty() or (String(task["type"]) == "tranq" and sling == null)


func assign_case(c: Dictionary) -> void:
	_drop_task()
	task = {"type": "case", "case": c}
	phase = "go"
	var v: Visitor = Game.live(c["guest"])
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
	if pilot != null:
		pilot.end_flight()
	if cargo != null and is_instance_valid(cargo) and not cargo.dead:
		cargo.to_hospital(true)
	cargo = null
	Audio.detach_loop(self)


func lines() -> Array[String]:
	var out: Array[String] = [status]
	out.append("Rotor %d%%, %s up" % [roundi(rotor * 100.0), Units.height(position.y - _ground(position.x, position.z))])
	return out


# --- Update ----------------------------------------------------------------------

## One tick of the pilot's flying and the work. Nothing while the owner has
## the controls: that is his, frame by frame.
func sim_tick(tick: float) -> void:
	var manual := pilot != null and task.is_empty()
	_hand_over(manual)
	if manual:
		return
	if _flown:
		# From the owner's hands (or a new place): nothing is eased across that.
		_flown = false
		_ease.reset()
		_tilt = Vector3(rotation.x, _heading, _roll)
	_tilt_was = _tilt
	_work(tick * Player.work_boost(self))
	# Nose down into the way it is going (a positive turn about X dips +Z).
	_tilt = Vector3(Vector2(_vel.x, _vel.z).length() / CRUISE_SPEED * 0.22, _heading, _roll)
	_carry()
	_ease.ticked()


## With the owner aboard: the pilot takes the controls when a call comes in,
## and gives them back when it is done.
func _hand_over(manual: bool) -> void:
	if pilot == null or manual != _auto:
		return
	_auto = not manual
	if _auto:
		pilot.say("Pilot", "A call has come in: I have the controls. Hold on!")
	else:
		phase = "manual"
		yields = false
		pilot.say("Pilot", "All done. She's yours again, boss.")


## Whoever is aboard, and the animal in the sling, are where it is.
func _carry() -> void:
	if cargo != null and is_instance_valid(cargo):
		cargo.position = position
	if sling != null and is_instance_valid(sling):
		sling.position = position - Vector3(0, SLING, 0)
		sling.rotation.y = _heading
	_ease.rider = sling


## Drawn between its last two ticks, the rotors turning. With the owner at
## the controls it is drawn where he flies it (`_process`).
func draw_frame(delta: float, alpha: float) -> void:
	var manual := pilot != null and task.is_empty()
	if not manual and not _flown:
		_ease.draw(alpha)
		if alpha < 1.0 and _ease.stamp == Sim.tick:
			rotation = Vector3(lerpf(_tilt_was.x, _tilt.x, alpha), lerp_angle(_tilt_was.y, _tilt.y, alpha), lerpf(_tilt_was.z, _tilt.z, alpha))
		elif rotation != _tilt:
			rotation = _tilt
	# The rotors turn while the game runs (and in real time under the owner).
	var turning := rotor > 0.0 and (manual or Game.sim_dt(delta) > 0.0)
	if turning:
		var spin := rotor * 38.0
		_rotor_mi.rotation.y = wrapf(_rotor_mi.rotation.y + spin * delta, 0.0, TAU)
		_tail_mi.rotation.x = wrapf(_tail_mi.rotation.x + spin * 2.6 * delta, 0.0, TAU)
	if turning or _spun or _sound:
		_update_sound()
	_spun = turning


## The owner aboard: his flying in real time whatever the game's speed
## (paused too), his gun and what the pilot tells him. Runs only while he is
## aboard, and until the hit marker has faded.
func _process(delta: float) -> void:
	mark_t = maxf(0.0, mark_t - delta)
	_thud_t = maxf(0.0, _thud_t - delta)
	if pilot == null:
		if mark_t <= 0.0:
			set_process(false)
		return
	var manual := task.is_empty()
	_hand_over(manual)
	if not manual:
		if gun_on or firing:
			_work_gun(minf(delta, 0.1), false)
		return
	_fly_manual(minf(delta, 0.1))
	_flown = true
	_tell_t -= delta
	if _tell_t <= 0.0:
		_tell_t = 2.0
		var call := waiting_call()
		if not call.is_empty() and not _told.has(call["key"]):
			_told[call["key"]] = true
			pilot.say("Pilot", "Boss: %s" % String(call["text"]))
	# Nose down into the way it is going (a positive turn about X dips +Z).
	var speed := Vector2(_vel.x, _vel.z).dot(Vector2(sin(_heading), cos(_heading)))
	rotation = Vector3(speed / CRUISE_SPEED * 0.22, _heading, _roll)
	_work_gun(minf(delta, 0.1), true)
	_carry()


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


## Its pad has been moved: standing on it, it flies across to the new place.
func home_moved() -> void:
	if phase == "parked" and pilot == null:
		phase = "return"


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
	var v: Visitor = Game.live(c["guest"])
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
	var d: Dinosaur = Game.live(task["target"])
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
				Game.post("%s has been darted from the helicopter." % d.display_name, "good", true)
				phase = "decide"
		"decide":
			# A ranger jeep already on the way does the carrying; with nowhere safe
			# to take it (no home, or its enclosure is open) the rangers guard it.
			var jeep := false
			if Game.staff != null:
				for j in Game.staff.vehicles:
					if j.kind == "ranger" and j.has_job() and is_same(j.job.get("target"), d):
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
				Game.post("The helicopter lifted %s back into its enclosure." % d.display_name, "good")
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


## Flies toward _goal. True once there (landed, if landing).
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


## The lowest it may be at (x, z) with the owner flying: the ground or the sea,
## and well clear of buildings (other than a helipad) and trees.
func _floor(x: float, z: float) -> float:
	var map := Game.map
	var g := _ground(x, z)
	var c := map.world_to_cell(Vector3(x, 0, z))
	if not map.in_bounds(c):
		return g + 1.0
	var b := map.building_at(c)
	if b != null:
		return map.ground_y(x, z) + (0.3 if b.data.get("kind", "") == "helipad" else OVER_BUILDING)
	if map.tree[map.idx_v(c)] != 0:
		return g + OVER_TREE
	if map.is_water(c):
		return maxf(g, map.ground_y(x, z)) + 1.0
	return g


## The owner at the controls: W / S forward and back, A / D turn, Space up,
## C or Ctrl down. It cannot be flown into a building or a tree (it stops short)
## and the ground pushes it up.
## The descend keys held. In a browser Ctrl + W closes the tab, so Ctrl never descends there.
func _descending() -> bool:
	for c: int in Keys.keys("descend"):
		if Input.is_key_pressed(c) and not (c == KEY_CTRL and OS.has_feature("web")):
			return true
	return false


func _fly_manual(dt: float) -> void:
	status = "You are flying it"
	rotor = minf(1.0, rotor + dt / SPOOL_TIME)
	var typing := pilot.keys_taken()
	var fwd := 0.0
	var turn := 0.0
	var up := 0.0
	if not typing and pilot.rig != null and pilot.rig.walking():
		fwd = float(Keys.held("forward")) - float(Keys.held("back"))
		turn = float(Keys.held("left")) - float(Keys.held("right"))
		up = float(Keys.held("climb")) - float(_descending())
	if test_input != Vector3.INF:
		fwd = test_input.x
		turn = test_input.y
		up = test_input.z
	steer(fwd, turn, up, dt)


## One step of the owner's flying.
func steer(fwd: float, turn: float, up: float, dt: float) -> void:
	if rotor < 1.0:
		return
	# With an animal in the sling it stays high enough to keep it off the ground.
	var hang := SLING + 0.5 if sling != null else 0.0
	var floor_y := _floor(position.x, position.z) + hang
	var airborne := position.y > floor_y + 0.4
	_heading = wrapf(_heading + turn * TURN * dt * (1.0 if airborne else 0.0), -PI, PI)
	_roll = lerpf(_roll, -turn * 0.25 * (1.0 if airborne else 0.0), minf(1.0, dt * 4.0))
	var dir := Vector2(sin(_heading), cos(_heading))
	var want := dir * fwd * CRUISE_SPEED * (1.0 if fwd > 0.0 else 0.4) if airborne else Vector2.ZERO
	var hv := Vector2(_vel.x, _vel.z).move_toward(want, ACCEL * (1.5 if airborne else 6.0) * dt)
	var vy := move_toward(_vel.y, up * CLIMB, 16.0 * dt)
	var next := position + Vector3(hv.x, 0, hv.y) * dt
	var size := Game.map.n * Game.CELL
	next.x = clampf(next.x, -EDGE, size + EDGE)
	next.z = clampf(next.z, -EDGE, size + EDGE)
	var next_floor := _floor(next.x, next.z) + hang
	# A building or a tree ahead and higher than we are: stop short of it.
	if next_floor > position.y + 0.6 and next_floor - _ground(next.x, next.z) > 1.5 and next_floor > floor_y + 1.0:
		next = position
		next_floor = floor_y
		hv = Vector2.ZERO
	next.y = position.y + vy * dt
	var top := Game.WATER_LEVEL + CEILING
	if next.y <= next_floor:
		next.y = next_floor
		vy = maxf(vy, 0.0)
	elif next.y >= top:
		next.y = top
		vy = minf(vy, 0.0)
	position = next
	_vel = Vector3(hv.x, vy, hv.y)


## G while flying: arms the gun or makes it safe.
func toggle_gun() -> bool:
	if pilot == null or on_call():
		return false
	gun_on = not gun_on
	var live := "Gun's live, boss. Left mouse fires where you are looking. It hurts anything alive it hits, so keep it off the guests and the staff."
	if Game.titan != null and Game.titan.active():
		live = "Gun's live, boss. Left mouse fires where you are looking. Keep it on %s: it will take a lot of lead." % Titan.NAME
	pilot.say("Pilot", live if gun_on else "Gun's safe.")
	return gun_on


## Where the gun points: along the owner's view. Looking through his own eyes
## the cross in the middle of the screen is exactly where the burst lands;
## from behind the helicopter it lands ahead, a little above it on the screen.
func gun_ray() -> Array:
	var from := to_global(GUN_MOUNT + Vector3(0, -0.22, 1.1))
	var fwd := global_transform.basis.z
	var dir := (fwd + Vector3(0, -0.25, 0)).normalized()
	if test_aim != Vector3.INF:
		return [from, (test_aim - from).normalized()]
	if pilot != null and pilot.rig != null and pilot.rig.camera != null and pilot.rig.walking():
		var cam: Camera3D = pilot.rig.camera
		dir = -cam.global_transform.basis.z
		if pilot.rig.mode != "first":
			# From behind, the middle of the view is the helicopter itself: the
			# burst lands a little above it on the screen, out ahead.
			dir = dir.rotated(cam.global_transform.basis.x, 0.2)
		# From the eye, so the cross is true; the gun is a meter below it.
		var aim := cam.global_position + dir * _ray_reach(cam.global_position, dir)
		dir = (aim - from).normalized()
	return [from, dir]


## How far along a ray the ground or the water is (GUN_REACH if neither).
func _ray_reach(from: Vector3, dir: Vector3) -> float:
	var t := 2.0
	while t < GUN_REACH:
		var p := from + dir * t
		if p.y <= maxf(Game.terrain.height_at(p.x, p.z), Game.WATER_LEVEL):
			return t
		t += 1.5
	return GUN_REACH


func _work_gun(dt: float, manual: bool) -> void:
	if not manual:
		gun_on = false
	var want := false
	if gun_on and rotor >= 1.0:
		want = test_fire
		if pilot.rig != null and pilot.rig.walking() and not pilot.rig.cursor_free() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			want = want or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	firing = want
	_strike = Vector3.INF
	if _gun_sound != firing:
		_gun_sound = firing
		if firing:
			Audio.attach_loop(_gun, "minigun", 0.0, 1.0)
		else:
			Audio.detach_loop(_gun)
	if _tracer != null:
		_tracer.visible = false
		_flash.visible = false
	if not gun_on:
		_gun.rotation = Vector3.ZERO
		return
	var ray := gun_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	# The gun turns to where it points (in the helicopter's own space).
	var local := global_transform.basis.inverse() * dir
	_gun.rotation = Vector3(-asin(clampf(local.y, -1.0, 1.0)), atan2(local.x, local.z), 0)
	if not firing:
		return
	_barrels.rotation.z = wrapf(_barrels.rotation.z + dt * 40.0, 0.0, TAU)
	var reach := _ray_reach(from, dir)
	var hit: Stock = Game.livestock.pick(from, dir, reach + 1.0, GUN_SPREAD, true) if Game.livestock != null else null
	# The giant, like everything else alive (Matt, 2026-12-09: everything can be shot).
	var big := Game.titan.ray_hit(from, dir, reach + 1.0, GUN_SPREAD) if Game.titan != null else -1.0
	if big >= 0.0 and (hit == null or big < (hit.position - from).dot(dir)):
		hit = null
		reach = big
	if hit != null:
		reach = (hit.position - from).dot(dir)
	# Anything else alive in the line of fire (Matt, 2026-12-09): the park's
	# dinosaurs, its guests and its staff on foot. The nearest thing takes it.
	var other: Node = null   # (a guest is a Node with a place, not a Node3D)
	for d in Game.dinosaurs:
		if d.dead or not d.visible:
			continue
		var tall := d.model.head_height() if d.model != null else 2.0
		var t := _ray_ball(from, dir, d.position + Vector3.UP * tall * 0.45, maxf(d.girth(), tall * 0.35) + GUN_SPREAD * 0.5)
		if t >= 0.0 and t < reach:
			reach = t
			other = d
	for v in Game.visitors:
		if v.dead or v.hidden:
			continue
		var t := _ray_ball(from, dir, v.position + Vector3.UP * 0.9, 0.5 + GUN_SPREAD * 0.5)
		if t >= 0.0 and t < reach:
			reach = t
			other = v
	if Game.staff != null:
		for w in Game.staff.targets():
			var t := _ray_ball(from, dir, w.position + Vector3.UP * 0.9, 0.5 + GUN_SPREAD * 0.5)
			if t >= 0.0 and t < reach:
				reach = t
				other = w
	if other != null:
		var was := _alive(other)
		other.call("shot", GUN_DAMAGE * dt)
		_mark(was and not _alive(other))
	elif big >= 0.0 and hit == null:
		var before: float = Game.titan.health
		Game.titan.take_damage(GUN_DAMAGE * dt, self)
		_mark(before > 0.0 and Game.titan.health <= 0.0)
	elif hit != null:
		var was := not hit.dead
		hit.take_damage(GUN_DAMAGE * dt, self)
		if hit.dead:
			gun_kills += 1
		_mark(was and hit.dead)
	_strike = from + dir * reach
	_scare_t -= dt
	if _scare_t <= 0.0 and Game.livestock != null:
		_scare_t = 0.4
		Game.livestock.scare(_strike, GUN_SCARE)
	_fx_t -= dt
	if _fx_t <= 0.0 and Game.fx != null and reach < GUN_REACH:
		_fx_t = 0.06
		var puff := _strike + Vector3(randf_range(-0.5, 0.5), 0.1, randf_range(-0.5, 0.5))
		if _strike.y <= Game.WATER_LEVEL + 0.05:
			Game.fx.splash(puff, 0.5)
		else:
			Game.fx.dust(puff, 0.45)
	if _tracer != null:
		# Rounds fly from the gun to where they strike, one streak after another.
		# In the owner's own view the gun is under him, pointing straight ahead:
		# they come up from the bottom of the screen and run in to the reticle
		# (Matt, 2026-12-09).
		var muzzle := from
		if pilot != null and pilot.rig != null and pilot.rig.camera != null and pilot.rig.walking() and pilot.rig.mode == "first":
			var cam: Camera3D = pilot.rig.camera
			muzzle = cam.global_position - cam.global_transform.basis.y * 0.55 - cam.global_transform.basis.z * 0.9
		var line := _strike - muzzle
		var far := maxf(line.length(), 0.5)
		var along := line / far
		var length := minf(far * 0.3, 14.0)
		_tracer_t = fmod(_tracer_t + dt * TRACER_SPEED / far, 1.0)
		var start := _tracer_t * maxf(far - length, 0.1)
		_tracer.global_transform = Transform3D(Basis.looking_at(-along, Vector3.UP if absf(along.y) < 0.99 else Vector3.RIGHT).scaled(Vector3(1, 1, length)), muzzle + along * (start + length * 0.5))
		_tracer.visible = true
		_flash.visible = Engine.get_process_frames() % 2 == 0


## Whether something the gun can hit is still alive (dinosaurs and guests
## have `dead`, staff on foot only their health).
static func _alive(n: Node) -> bool:
	if not is_instance_valid(n):
		return false
	var dead: Variant = n.get("dead")
	if dead is bool:
		return not dead
	var h: Variant = n.get("health")
	return not (h is float and h <= 0.0)


## A round has struck something alive: the marker, and a thud at the pilot's
## ear now and then (a kill always, and heavier).
func _mark(kill: bool) -> void:
	if kill:
		mark_t = Rifle.MARK_KILL_TIME
		mark_kill = true
	elif not mark_kill or mark_t < Rifle.MARK_KILL_TIME - 0.25:
		mark_t = maxf(mark_t, Rifle.MARK_TIME)
		mark_kill = false
	if pilot == null or (not kill and _thud_t > 0.0):
		return
	_thud_t = THUD_GAP
	Audio.at("hit_kill" if kill else "hit_flesh", pilot.eye(), -2.0 if not kill else 0.0)


## How far along the ray a ball of radius `r` at `c` is met (-1: not at all).
func _ray_ball(from: Vector3, dir: Vector3, c: Vector3, r: float) -> float:
	var t := (c - from).dot(dir)
	if t < 0.0 or (from + dir * t).distance_squared_to(c) > r * r:
		return -1.0
	return t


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


## A point out to sea beyond the nearest edge of the map (toward the mainland).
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
	return ParkArt.mesh("helicopter")


## The gun's cradle and motor under the nose, pointing +Z.
static func _gun_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_METAL
	var dark := Color(0.16, 0.17, 0.18)
	var steel := Color(0.56, 0.58, 0.58)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, -0.05, 0)), 0.09, 0.09, 0.12, 8, steel)
	mb.add_box(Transform3D(Basis(), Vector3(0, -0.22, -0.02)), Vector3(0.24, 0.24, 0.46), steel.darkened(0.25))
	mb.add_box(Transform3D(Basis(), Vector3(0.2, -0.22, -0.08)), Vector3(0.16, 0.3, 0.34), Color(0.36, 0.42, 0.33))
	mb.add_box(Transform3D(Basis(), Vector3(0, -0.22, -0.3)), Vector3(0.16, 0.16, 0.12), dark)
	return mb.commit()


## Six barrels in a ring (spun about Z while it fires).
static func _barrel_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_METAL
	var dark := Color(0.12, 0.12, 0.13)
	for k in 6:
		var a := k * TAU / 6.0
		var o := Vector3(cos(a) * 0.045, sin(a) * 0.045, 0)
		mb.add_bar(o * 1.5 + Vector3(0, 0, 0.0), o * 1.5 + Vector3(0, 0, 0.95), 0.04, 0.04, dark.lightened(0.25))
	mb.add_box(Transform3D(Basis(), Vector3(0, 0, 0.4)), Vector3(0.19, 0.19, 0.04), Color(0.45, 0.46, 0.48))
	mb.add_box(Transform3D(Basis(), Vector3(0, 0, 0.88)), Vector3(0.19, 0.19, 0.04), Color(0.45, 0.46, 0.48))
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
		# Yellow tips, so the turning disk reads from above.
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
