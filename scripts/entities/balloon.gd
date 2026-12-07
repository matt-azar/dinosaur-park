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
## One mesh in the shared world material (envelope of coloured gores, basket,
## cables, burner); the burner flame is a tiny unshaded cone shown only while
## it burns, and the passengers a small mesh shown only while there are any.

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
var _player := false        # the park's owner (walk mode, Player) is aboard
var _sway := 0.0
var _flame: MeshInstance3D
var _crowd: MeshInstance3D

static var _mesh: ArrayMesh
static var _flame_mesh: ArrayMesh
static var _crowd_mesh: ArrayMesh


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
	_crowd = MeshInstance3D.new()
	_crowd.mesh = _crowd_mesh
	_crowd.visible = false
	add_child(_crowd)
	_place()
	Game.set_view_range(self)


## Where passengers see from: the basket, at eye height.
func eye() -> Vector3:
	return Vector3(_xz.x, _pad.y + _alt + 1.5, _xz.y)


## For screenshots (--balloons): already up and circling over the dinosaurs.
func show_flight() -> void:
	show_off = true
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


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	_sway += delta * 0.6
	if dt > 0.0 and not show_off:
		_fly(dt)
	_burn = maxf(0.0, _burn - dt)
	_flame.visible = _burn > 0.0 and fmod(Time.get_ticks_msec() * 0.001, 0.25) < 0.19
	_crowd.visible = show_off or not riders.is_empty()
	_place()


func _place() -> void:
	position = Vector3(_xz.x, _pad.y + _alt, _xz.y)
	# A slow turn and a gentle swing, less of both on the ground.
	var k := 0.15 if phase == "ground" else 1.0
	rotation = Vector3(sin(_sway * 0.9) * 0.025 * k, _sway * 0.12 * k, sin(_sway * 0.7 + 1.0) * 0.03 * k)


func _fly(dt: float) -> void:
	_t += dt
	if _player:
		var pl := Game.player
		if pl != null and pl.busy == "view":
			pl.view_eye = eye()
		else:
			_player = false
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
			# The player who stepped into the basket (Player._go_up to our eye) comes too.
			var pl := Game.player
			if not _player and pl != null and pl.busy == "view" and pl.view_eye.distance_to(eye()) < 0.5:
				_player = true
				_t = maxf(0.0, BOARD_WAIT - 3.0)
			if (not riders.is_empty() or _player) and not field.broken and (riders.size() >= capacity() or _t > BOARD_WAIT):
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
			if _alt < 4.0 and _burn <= 0.0 and randf() < dt * 0.4:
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
		_burn_t = randf_range(3.0, 6.0)
		_burn = _burn_t * share
		if share >= 1.0:
			_burn = _burn_t


## Moves towards `to` by at most `step`; true once there.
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
		if riders.size() == 1:
			_t = 0.0


## A balloon standing ready draws passers-by: now and then a party walking
## nearby that hasn't been up anything yet, isn't in need and likes the price
## comes over to queue.
func _lure(dt: float) -> void:
	_lure_t -= dt
	if _lure_t > 0.0 or field.broken or riders.size() + field.queue.size() >= capacity():
		return
	_lure_t = LURE_EVERY
	var here := field.center()
	for v in Game.visitors:
		if v.state != Visitor.S.WALK or v.is_follower() or v.hidden or v._viewed or v.time_left() < 60.0:
			continue
		if v.position.distance_squared_to(here) > LURE_RANGE * LURE_RANGE or v._goal_building == field:
			continue
		if maxf(maxf(v._need("hunger"), v._need("thirst")), v._need("bladder")) > 0.3 or v._need("energy") < 0.4:
			continue
		if randf() < 0.5 and v.cash >= field.price * v.party_size() and v._accepts_price(field) and v._go_to(field):
			return


func _aboard() -> int:
	var n := 0
	for v in riders:
		if is_instance_valid(v):
			n += v.party_size()
	return n


## Over the dinosaurs nearest the field (within REACH), else a loop out over
## the park towards the island's middle.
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
	if _player and Game.player != null:
		Game.player._come_down()
	_player = false


## Lets everyone off where they are standing (the field is being removed).
func _exit_tree() -> void:
	riders.clear()


# --- Model ---------------------------------------------------------------------

## Envelope profile, basket floor at y = 0: [height, radius] from the mouth up.
const PROFILE: Array[Vector2] = [
	Vector2(3.6, 0.95), Vector2(4.7, 1.9), Vector2(6.1, 3.25), Vector2(7.8, 4.4), Vector2(9.7, 5.15),
	Vector2(11.6, 5.45), Vector2(13.4, 5.2), Vector2(15.0, 4.4), Vector2(16.3, 3.1), Vector2(17.1, 1.6), Vector2(17.4, 0.0)]
const GORES := 16
## Gore colours, round the envelope; the band near the top is cream with a coral crown.
const GORE_COLS: Array[Color] = [Color(0.86, 0.3, 0.22), Color(0.96, 0.76, 0.26), Color(0.16, 0.5, 0.56), Color(0.96, 0.76, 0.26)]
const BAND := Color(0.95, 0.9, 0.78)
const CROWN := Color(0.86, 0.3, 0.22)
const WICKER := Color(0.66, 0.5, 0.3)
const LEATHER := Color(0.3, 0.2, 0.14)


static func _build_meshes() -> void:
	var mb := MeshBuilder.new()
	# Envelope: smooth gores, each ring band one colour per gore.
	mb.mat = Tex.S_PLAIN
	var nrm: Array[Vector2] = []   # (radial, up) normal per profile point
	for i in PROFILE.size():
		var a := PROFILE[maxi(0, i - 1)]
		var b := PROFILE[mini(PROFILE.size() - 1, i + 1)]
		var tng := b - a
		nrm.append(Vector2(tng.x, -tng.y).normalized())
	for r in PROFILE.size() - 1:
		for g in GORES:
			var a0 := TAU * g / GORES
			var a1 := TAU * (g + 1) / GORES
			var col := GORE_COLS[g % GORE_COLS.size()]
			if r == 7:
				col = BAND
			elif r >= 8:
				col = CROWN
			elif r == 0:
				col = col.darkened(0.15)
			var p := [_rev(PROFILE[r], a0), _rev(PROFILE[r], a1), _rev(PROFILE[r + 1], a1), _rev(PROFILE[r + 1], a0)]
			var n := [_revn(nrm[r], a0), _revn(nrm[r], a1), _revn(nrm[r + 1], a1), _revn(nrm[r + 1], a0)]
			mb.smooth_tri(p[0], p[1], p[2], n[0], n[1], n[2], col)
			if PROFILE[r + 1].y > 0.001:
				mb.smooth_tri(p[0], p[2], p[3], n[0], n[2], n[3], col)
	# The lit inside of the mouth, seen from below.
	for k in 8:
		var a0 := TAU * k / 8.0
		var a1 := TAU * (k + 1) / 8.0
		mb.tri(Vector3(0, 4.1, 0), Vector3(cos(a0) * 0.95, 3.62, sin(a0) * 0.95), Vector3(cos(a1) * 0.95, 3.62, sin(a1) * 0.95), Color(0.98, 0.6, 0.28), Vector3.DOWN)
	# Cables from the mouth to the burner frame and the basket corners.
	mb.mat = Tex.S_METAL
	var steel := Color(0.35, 0.36, 0.38)
	for k in 8:
		var a := TAU * (k + 0.5) / 8.0
		var top := Vector3(cos(a) * 0.95, 3.62, sin(a) * 0.95)
		var sx := signf(cos(a))
		var sz := signf(sin(a))
		mb.add_beam(top, Vector3(sx * 0.45, 2.35, sz * 0.45), 0.025, 0.025, steel)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_beam(Vector3(sx * 0.68, 1.15, sz * 0.68), Vector3(sx * 0.45, 2.35, sz * 0.45), 0.04, 0.04, steel)
	# Burner: a frame and twin coils.
	_ring_box(mb, 2.35, 0.48, 0.06, steel)
	mb.add_cylinder(Transform3D(Basis(), Vector3(-0.17, 2.2, 0)), 0.15, 0.15, 0.32, 8, Color(0.55, 0.56, 0.58))
	mb.add_cylinder(Transform3D(Basis(), Vector3(0.17, 2.2, 0)), 0.15, 0.15, 0.32, 8, Color(0.55, 0.56, 0.58))
	# Basket: woven sides, a padded rim, a darker floor.
	mb.mat = Tex.S_THATCH
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.55, 0)), Vector3(1.4, 1.1, 1.4), WICKER, MeshBuilder.NO_TOP)
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.6, 0)), Vector3(1.28, 1.0, 1.28), WICKER.darkened(0.35), MeshBuilder.NO_TOP | MeshBuilder.NO_BOTTOM)
	mb.mat = Tex.S_PLAIN
	_ring_box(mb, 1.12, 0.7, 0.09, LEATHER)
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.12, 0)), Vector3(1.28, 0.04, 1.28), WICKER.darkened(0.5), MeshBuilder.NO_BOTTOM)
	# Fuel tanks in the corners.
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_cylinder(Transform3D(Basis(), Vector3(s * 0.45, 0.14, -s * 0.45)), 0.15, 0.15, 0.75, 8, Color(0.78, 0.8, 0.8))
	_mesh = mb.commit()

	# Burner flame: a bright cone pointing up into the envelope.
	var fb := MeshBuilder.new()
	for x: float in [-0.17, 0.17]:
		fb.add_cylinder(Transform3D(Basis(), Vector3(x, 2.5, 0)), 0.14, 0.0, 1.3, 6, Color(1.0, 0.72, 0.25, 0.85), false)
		fb.add_cylinder(Transform3D(Basis(), Vector3(x, 2.5, 0)), 0.07, 0.0, 0.7, 5, Color(0.55, 0.7, 1.0, 0.9), false)
	_flame_mesh = fb.commit()
	_flame_mesh.surface_set_material(0, Looks.soft())

	# Passengers, shown while there are any.
	var cb := MeshBuilder.new()
	cb.ground_shade = false
	var spots: Array[Vector3] = [Vector3(-0.35, 0.15, 0.35), Vector3(0.35, 0.15, 0.3), Vector3(0.3, 0.15, -0.35), Vector3(-0.3, 0.15, -0.3)]
	for k in spots.size():
		Building._figure(cb, spots[k], atan2(spots[k].x, spots[k].z), k + 3)
	_crowd_mesh = cb.commit()


static func _rev(p: Vector2, a: float) -> Vector3:
	return Vector3(cos(a) * p.y, p.x, sin(a) * p.y)


static func _revn(n: Vector2, a: float) -> Vector3:
	return Vector3(cos(a) * n.x, n.y, sin(a) * n.x).normalized()


## A square frame of four bars at height `y`, `half` out from the middle.
static func _ring_box(mb: MeshBuilder, y: float, half: float, t: float, col: Color) -> void:
	var c: Array[Vector3] = [Vector3(-half, y, -half), Vector3(half, y, -half), Vector3(half, y, half), Vector3(-half, y, half)]
	for i in 4:
		mb.add_beam(c[i], c[(i + 1) % 4], t, t, col)
