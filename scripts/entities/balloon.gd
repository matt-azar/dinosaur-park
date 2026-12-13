class_name Balloon
extends Node3D
## The hot air balloon of a Balloon Ride field (a child of the Building; data
## "balloon": {"parties", "altitude"}). Parties queue at the field (Visitor.
## _queue_balloon); between flights the balloon stands on the pad and boards
## up to "parties" of them, paying per person (Visitor.board_balloon). It then
## climbs, drifts out to the nearest dinosaurs, circles over them and comes
## back down, and lands its passengers (Visitor.finish_balloon). While aloft
## they see from the basket (Building.view_eye -> eye()), with the field's
## "view" range and bonus.
##
## A textured envelope hangs above the basket, cables and burner; the burner flame is a tiny unshaded cone shown only while
## it burns, and the passengers a small mesh shown only while there are any.
##
## On the tick (2026-12-12, docs/perf/tick-rest.md): the flight steps in
## `sim_tick` (slot "vehicles"), and `draw_frame` puts the balloon between
## its last two ticks, sways it and shows the flame. Its draws (the burner,
## who is lured over) come from a generator of its own.

const PASSENGER_EYE := Vector3(-0.50, 1.77, 0.59)
const BOARD_WAIT := 8.0     # game-seconds the pilot waits for more parties once one is aboard
const CLIMB := 2.2          # m/s up
const SINK := 1.6           # m/s down
const CRUISE := 4.5         # m/s across
const REACH := 110.0        # how far out (m) it goes looking for dinosaurs
const CIRCLE_TIME := 16.0
const CIRCLE_R := 16.0
const LURE_RANGE := 45.0    # m: passers-by who see it standing ready may come for a ride
const LURE_EVERY := 5.0     # game-seconds between tries

var field: Building
var riders: Array[Visitor] = []
var phase := "ground"       # ground, up, out, circle, back, down
var status := "Waiting for passengers"
var flights := 0
## --balloons: up and circling for screenshots, passengers shown.
var show_off := false

var _t := 0.0
var _pad := Vector3.ZERO
var _xz := Vector2.ZERO     # where it is over the ground
var _alt := 0.0             # height of the basket floor above the pad
var _target := Vector2.ZERO
var _angle := 0.0
var _burn := 0.0
var _burn_t := 0.0
var _lure_t := 0.0
var _sway := 0.0
var _flame: MeshInstance3D
const PASSENGER_SPOTS := [Vector3(0.72, 0.16, 0.42), Vector3(-0.65, 0.16, -0.26), Vector3(0.64, 0.16, -0.29)]
var pilot: NpcProfile
var _passengers: Array[MultiMeshInstance3D] = []
var _ease := Eased.new(self)
var _rng := RandomNumberGenerator.new()
var _near := PathCells.new()   # the path cells within LURE_RANGE of the field

static var _mesh: ArrayMesh
static var _flame_mesh: ArrayMesh


func _ready() -> void:
	name = "Balloon"
	field = get_parent() as Building
	top_level = true
	_pad = field.center() + Vector3(0, 0.2, -0.3)
	_xz = Vector2(_pad.x, _pad.z)
	_sway = randf() * TAU
	if _mesh == null:
		_build_meshes()
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	add_child(mi)
	_flame = MeshInstance3D.new()
	_flame.mesh = _flame_mesh
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.visible = false
	add_child(_flame)
	pilot = NpcProfile.new(Person.TYPE_RANGER)
	var crew := Person.single(pilot.variant, pilot.look)
	crew.position = Vector3(0, 0.16, -0.58)
	crew.rotation.y = 0.35
	add_child(crew)
	_rng.seed = hash("balloon %d %d %d" % [int(Sim.core.call("seed")), field.origin.x, field.origin.y])
	_place()
	_ease.reset()
	Sim.register("vehicles", self)
	Game.set_view_range(self)


## The field has been moved (only allowed with the balloon on the ground).
func field_moved() -> void:
	_pad = field.center() + Vector3(0, 0.2, -0.3)
	_xz = Vector2(_pad.x, _pad.z)
	_place()


## Where passengers see from: the basket, at eye height. The basket's slow
## turn and swing are only drawn: inside a tick they see from where the
## simulation has the basket, whatever the frame showed.
func eye() -> Vector3:
	return position + PASSENGER_EYE if Eased.ticking else to_global(PASSENGER_EYE)


func board_player() -> void:
	_t = maxf(_t, BOARD_WAIT - 3.0)


## For screenshots (--balloons): already up and circling over the dinosaurs.
func show_flight() -> void:
	show_off = true
	_clear_passengers()
	for spot: Vector3 in PASSENGER_SPOTS:
		var guest := NpcProfile.guest("Adult", "", NpcProfile.roll_background())
		_add_passenger(guest, Vector3(guest.frame, 1.0, guest.frame) * guest.height, spot)
	_target = _pick_target()
	_xz = _target + Vector2(CIRCLE_R, 0)
	_alt = _altitude()
	phase = "circle"
	_t = 4.0
	_burn = 1000.0
	_place()


func aloft() -> bool:
	return phase != "ground"


func capacity() -> int:
	return int(field.data["balloon"]["parties"])


func sim_tick(dt: float) -> void:
	if not show_off:
		_fly(dt)
	_burn = maxf(0.0, _burn - dt)
	position = Vector3(_xz.x, _pad.y + _alt, _xz.y)
	_ease.ticked()


## Drawn between its last two ticks, turning slowly and swinging gently
## (less of both on the ground), the flame flickering while it burns.
func draw_frame(delta: float, alpha: float) -> void:
	_ease.draw(alpha)
	_sway += delta * 0.6
	var k := 0.15 if phase == "ground" else 1.0
	rotation = Vector3(sin(_sway * 0.9) * 0.025 * k, _sway * 0.12 * k, sin(_sway * 0.7 + 1.0) * 0.03 * k)
	var flame := _burn > 0.0 and fmod(Time.get_ticks_msec() * 0.001, 0.25) < 0.19
	if flame != _flame.visible:
		_flame.visible = flame


## Where the flight has it (a move of the field, a picture): nothing is eased across that.
func _place() -> void:
	position = Vector3(_xz.x, _pad.y + _alt, _xz.y)
	_ease.reset()
	var k := 0.15 if phase == "ground" else 1.0
	rotation = Vector3(sin(_sway * 0.9) * 0.025 * k, _sway * 0.12 * k, sin(_sway * 0.7 + 1.0) * 0.03 * k)


func _fly(dt: float) -> void:
	_t += dt
	# Keep the passengers aboard (their own timer only frees them if the balloon vanishes).
	for v in riders:
		if is_instance_valid(v):
			v._wait = 240.0
	match phase:
		"ground":
			_board()
			_lure(dt)
			var aboard := _aboard()
			status = "Boarding (%d of %d parties aboard, %d waiting)" % [riders.size(), capacity(), field.queue.size()] if aboard > 0 else "Waiting for passengers"
			var owner_aboard := Game.player != null and Game.player.balloon == self
			if (not riders.is_empty() or owner_aboard) and not field.broken and (riders.size() >= capacity() or _t > BOARD_WAIT):
				phase = "up"
				_t = 0.0
				_burn = 3.0
				_target = _pick_target()
		"up":
			_alt = minf(_altitude(), _alt + CLIMB * dt)
			_drift_to(_target, CRUISE * 0.35 * dt)
			_keep_burning(dt, 1.2)
			status = "Climbing with %d guests" % _aboard()
			if _alt >= _altitude():
				phase = "out"
		"out":
			_keep_burning(dt, 0.25)
			status = "Drifting over the park with %d guests" % _aboard()
			if _drift_to(_target, CRUISE * dt):
				phase = "circle"
				_t = 0.0
				_angle = 0.0
		"circle":
			_keep_burning(dt, 0.25)
			_angle += dt * CRUISE / CIRCLE_R
			var want := _target + Vector2(cos(_angle), sin(_angle)) * CIRCLE_R * clampf(_t / 4.0, 0.0, 1.0)
			_xz = _xz.move_toward(want, CRUISE * 1.5 * dt)
			status = "Over the dinosaurs with %d guests" % _aboard()
			if _t > CIRCLE_TIME and not show_off:
				phase = "back"
		"back":
			_keep_burning(dt, 0.2)
			status = "Heading home with %d guests" % _aboard()
			if _drift_to(Vector2(_pad.x, _pad.z), CRUISE * dt):
				phase = "down"
		"down":
			_alt = maxf(0.0, _alt - SINK * dt * clampf(_alt / 6.0, 0.35, 1.0))
			if _alt < 4.0 and _burn <= 0.0 and _rng.randf() < dt * 0.4:
				_burn = 0.6   # a last puff to soften the landing
			status = "Coming down with %d guests" % _aboard()
			if _alt <= 0.0:
				_land()


func _altitude() -> float:
	return float(field.data["balloon"]["altitude"])


## Short bursts of the burner, about `share` of the time.
func _keep_burning(dt: float, share: float) -> void:
	_burn_t -= dt
	if _burn_t <= 0.0:
		_burn_t = _rng.randf_range(3.0, 6.0)
		_burn = _burn_t * share
		if share >= 1.0:
			_burn = _burn_t


## Moves toward `to` by at most `step`; true once there.
func _drift_to(to: Vector2, step: float) -> bool:
	_xz = _xz.move_toward(to, step)
	return _xz.distance_to(to) < 0.5


## Boards waiting parties (leaders queue for their party) up to capacity.
func _board() -> void:
	if field.broken:
		return
	var i := 0
	while riders.size() < capacity() and i < field.queue.size():
		var v: Visitor = field.queue[i]
		if not is_instance_valid(v) or v.dead or v.state != Visitor.S.QUEUE:
			field.queue.remove_at(i)
			continue
		# Guests who can't pay for everyone in the party let the next party go first.
		if v.cash < field.price * v.party_size() and field.price > 0:
			i += 1
			continue
		v.board_balloon(field)
		riders.append(v)
		_fill_spot(v)
		if v.party != null:
			for member in v.party.followers():
				_fill_spot(member)
		if riders.size() == 1:
			_t = 0.0


func _fill_spot(v: Visitor) -> void:
	if _passengers.size() < PASSENGER_SPOTS.size():
		_add_passenger(v.profile, v.body_scale, PASSENGER_SPOTS[_passengers.size()])


func _add_passenger(person: NpcProfile, size: Vector3, spot: Vector3) -> void:
	var body := Person.single(person.variant, person.look)
	body.position = spot
	body.scale = size
	body.rotation.y = atan2(spot.x, spot.z)
	add_child(body)
	_passengers.append(body)


func _clear_passengers() -> void:
	for body in _passengers:
		body.queue_free()
	_passengers.clear()


## A balloon standing ready draws passers-by: now and then a party walking
## nearby that hasn't been up anything yet, isn't in need and likes the price
## comes over to queue.
func _lure(dt: float) -> void:
	_lure_t -= dt
	if _lure_t > 0.0 or field.broken or riders.size() + field.queue.size() >= capacity():
		return
	_lure_t = LURE_EVERY
	var here := field.center()
	# The guests on the paths within reach, from the guests' cell index: a pass
	# over every guest was about 6 ms with 5,000 (2026-12-13).
	var map := Game.map
	for i in _near.within(map, map.world_to_cell(here), LURE_RANGE / Game.CELL + 1.0):
		for v: Visitor in ParkSim.people_at(i):
			if v.state != Visitor.S.WALK or v.is_follower() or v.hidden or v._viewed or v.time_left() < 60.0:
				continue
			if v.position.distance_squared_to(here) > LURE_RANGE * LURE_RANGE or v._goal_building == field:
				continue
			if maxf(maxf(v._need("hunger"), v._need("thirst")), v._need("bladder")) > 0.3 or v._need("energy") < 0.4:
				continue
			if _rng.randf() < 0.5 and v.cash >= field.price * v.party_size() and v._accepts_price(field) and v._go_to(field):
				return


func _aboard() -> int:
	var n := 0
	for v in riders:
		if is_instance_valid(v):
			n += v.party_size()
	return n


## Over the dinosaurs nearest the field (within REACH), else a loop out over
## the park toward the island's middle.
func _pick_target() -> Vector2:
	var here := Vector2(_pad.x, _pad.z)
	var best: Dinosaur = null
	var best_d := REACH
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var dd := here.distance_to(Vector2(d.position.x, d.position.z))
		if dd < best_d:
			best_d = dd
			best = d
	if best == null:
		var mid := Vector2(Game.map_cells, Game.map_cells) * Game.CELL * 0.5
		return here + (mid - here).limit_length(60.0)
	# The middle of the group round it.
	var sum := Vector2.ZERO
	var n := 0
	for d in Game.dinosaurs:
		var p := Vector2(d.position.x, d.position.z)
		if not d.dead and p.distance_to(Vector2(best.position.x, best.position.z)) < 30.0:
			sum += p
			n += 1
	return sum / n


func _land() -> void:
	_alt = 0.0
	phase = "ground"
	_t = 0.0
	flights += 1
	var drop := Building.front_cell(field.type, field.origin, field.rot)
	var cells := Game.map.access_cells(field, "visitor")
	if not cells.is_empty():
		drop = cells[0]
	for v in riders:
		if is_instance_valid(v) and not v.dead:
			v.finish_balloon(drop)
	riders.clear()
	_clear_passengers()
	if is_instance_valid(Game.player) and Game.player.balloon == self:
		Game.player._come_down()


## Lets everyone off where they are standing (the field is being removed).
func _exit_tree() -> void:
	if is_instance_valid(Game.player) and Game.player.balloon == self:
		Game.player._come_down()
	riders.clear()


# --- Model ---------------------------------------------------------------------

const WICKER := Color(0.66, 0.5, 0.3)
const LEATHER := Color(0.3, 0.2, 0.14)


static func _build_meshes() -> void:
	var mb := MeshBuilder.new()
	mb.add_art("balloon", Transform3D(Basis(), Vector3.UP * 3.6))
	# Cables from the mouth to the burner frame and the basket corners.
	mb.mat = Tex.S_METAL
	var steel := Color(0.35, 0.36, 0.38)
	for k in 8:
		var a := TAU * (k + 0.5) / 8.0
		var top := Vector3(cos(a) * 1.19, 3.60, sin(a) * 1.19)
		var sx := signf(cos(a))
		var sz := signf(sin(a))
		mb.add_bar(top, Vector3(sx * 0.45, 2.35, sz * 0.45), 0.025, 0.025, steel)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_bar(Vector3(sx * 1.14, 1.02, sz * 0.90), Vector3(sx * 0.45, 2.35, sz * 0.45), 0.04, 0.04, steel)
	# Burner: a frame and twin coils.
	_ring_box(mb, 2.35, 0.48, 0.06, steel)
	mb.add_cylinder(Transform3D(Basis(), Vector3(-0.17, 2.2, 0)), 0.15, 0.15, 0.32, 8, Color(0.55, 0.56, 0.58))
	mb.add_cylinder(Transform3D(Basis(), Vector3(0.17, 2.2, 0)), 0.15, 0.15, 0.32, 8, Color(0.55, 0.56, 0.58))
	# Solid, thin sides give the wicker an inside face when seen over the rim.
	var half := Vector2(1.14, 0.90)
	mb.mat = Tex.S_WOOD
	mb.add_box(Transform3D(Basis(), Vector3.UP * 0.10), Vector3(2.34, 0.12, 1.86), LEATHER)
	for axis in [0, 2]:
		var along := Vector3.RIGHT if axis == 0 else Vector3.BACK
		var across := Vector3.BACK if axis == 0 else Vector3.RIGHT
		var length := half.x if axis == 0 else half.y
		var width := half.y if axis == 0 else half.x
		for side: float in [-1.0, 1.0]:
			var mid := across * width * side
			mb.mat = Tex.S_THATCH
			mb.add_box(Transform3D(Basis(), mid + Vector3.UP * 0.55),
				along * (length * 2.0 + 0.07) + across * 0.065 + Vector3.UP * 0.89, WICKER)
			mb.mat = Tex.S_WOOD
			for band in [0.24, 0.50, 0.77]:
				mb.add_bar(mid - along * length + Vector3.UP * band, mid + along * length + Vector3.UP * band,
					0.080, 0.026, WICKER.darkened(0.17))
			for stake in range(-2, 3):
				var foot := mid + along * length * stake / 2.0
				mb.add_bar(foot + Vector3.UP * 0.14, foot + Vector3.UP, 0.085, 0.085, WICKER.darkened(0.13))
			mb.mat = Tex.S_PLAIN
			mb.add_bar(mid - along * length + Vector3.UP, mid + along * length + Vector3.UP, 0.13, 0.10, LEATHER)
	# The propane cylinders are secured at the pilot's end of the basket.
	mb.mat = Tex.S_METAL
	for x: float in [-0.82, 0.82]:
		var p := Vector3(x, 0.17, -0.65)
		mb.add_cylinder(Transform3D(Basis(), p), 0.15, 0.15, 0.58, 12, steel)
		mb.add_cylinder(Transform3D(Basis(), p + Vector3.UP * 0.58), 0.15, 0.08, 0.065, 12, steel)
		mb.add_cylinder(Transform3D(Basis(), p + Vector3.UP * 0.65), 0.045, 0.045, 0.045, 8, LEATHER)
		for y in [0.17, 0.44]:
			mb.add_cylinder(Transform3D(Basis(), p + Vector3.UP * y), 0.156, 0.156, 0.035, 12, LEATHER, false)
	_mesh = mb.commit()
	_mesh.surface_set_material(0, Looks.interior())

	# Burner flame: a bright cone pointing up into the envelope.
	var fb := MeshBuilder.new()
	for x: float in [-0.17, 0.17]:
		fb.add_cylinder(Transform3D(Basis(), Vector3(x, 2.5, 0)), 0.14, 0.0, 1.3, 6, Color(1.0, 0.72, 0.25, 0.85), false)
		fb.add_cylinder(Transform3D(Basis(), Vector3(x, 2.5, 0)), 0.07, 0.0, 0.7, 5, Color(0.55, 0.7, 1.0, 0.9), false)
	_flame_mesh = fb.commit()
	_flame_mesh.surface_set_material(0, Looks.soft())

static func _ring_box(mb: MeshBuilder, y: float, half: float, t: float, col: Color) -> void:
	var c: Array[Vector3] = [Vector3(-half, y, -half), Vector3(half, y, -half), Vector3(half, y, half), Vector3(-half, y, half)]
	for i in 4:
		mb.add_beam(c[i], c[(i + 1) % 4], t, t, col)
