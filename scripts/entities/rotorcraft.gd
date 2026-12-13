class_name Rotorcraft
extends Node3D
## A helicopter in the air: the model (body, main rotor and tail rotor, each
## rotor spinning on its own), the rotor's sound, and the one flight every
## helicopter flies under its pilot (shared mechanics item 19, 2026-12-13):
## the park's Helicopter, and the coast station's helicopter that comes to
## the old relay in a nature reserve (EvacFlight). `_fly` takes it toward
## `_goal`: speeding up to its cruise and slowing to arrive, well above the
## ground and what is ahead on the way, down to the goal's height near it,
## and touching down only once right over a landing spot. The rotor spins up
## before it lifts off. Each kind gives its own figures (`cruise_speed`,
## `accel`, `climb`, `cruise_height`, `spool_time`) in `_init`.
##
## It steps on the tick and is drawn between its last two ticks: `_lean`
## after a tick's flying, `_draw_flight(alpha)` and `_spin` in `draw_frame`.

const ROTOR_RADIUS := 4.3

var rotor := 0.0               # rotor speed, 0..1
var cruise_speed := 0.0        # m/s across
var accel := 0.0               # m/s/s
var climb := 0.0               # m/s up or down
var cruise_height := 0.0       # above the ground (and what is ahead) on the way
var spool_time := 0.0          # seconds for the rotor to reach full speed
var loudness := 0.0            # dB added to the rotor's sound

var _vel := Vector3.ZERO
var _goal := Vector3.ZERO      # x, z: where to; y: the height to be at there
var _land := false
var _heading := 0.0
var _rotor_mi: MeshInstance3D
var _tail_mi: MeshInstance3D
var _sound := false
var _spun := false             # the rotors turned last frame
## Where it was and how it leaned at its last two ticks (`rotation` is only
## what is drawn).
var _ease := Eased.new(self)
var _tilt := Vector3.ZERO
var _tilt_was := Vector3.ZERO

static var _meshes: Array[ArrayMesh] = []


## The body, the main rotor and the tail rotor.
func _build_model() -> void:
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
		rotor = minf(1.0, rotor + dt / spool_time)
		if on_ground:
			return false
	# Across: speed up to cruise, slow down to arrive.
	var want := Vector2.ZERO
	if dist > 0.05:
		want = to / dist * minf(cruise_speed, sqrt(2.0 * accel * dist) * 0.9)
	var hv := Vector2(_vel.x, _vel.z)
	hv = hv.move_toward(want, accel * 1.5 * dt)
	if hv.length() > dist / maxf(dt, 0.001):
		hv = to / maxf(dt, 0.001)
	# Up and down: cruise well above the ground (and what's ahead), come down to
	# the goal's height near it, and only touch down once right over the spot.
	var alt := _goal.y
	if dist > 30.0:
		var ahead := position + Vector3(to.x, 0, to.y) / dist * minf(dist, 60.0)
		alt = maxf(alt, maxf(ground, _ground(ahead.x, ahead.z)) + cruise_height)
	elif _land and dist > 2.0:
		alt = maxf(_goal.y + 6.0, ground + 4.0)
	var vy := clampf((alt - position.y) * 1.5, -climb * (0.6 if _land and dist < 2.0 else 1.0), climb)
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


# --- Drawing ---------------------------------------------------------------------

## After a tick's flying: nose down into the way it is going (a positive turn
## about X dips +Z), banked by `roll`.
func _lean(roll: float) -> void:
	_tilt = Vector3(Vector2(_vel.x, _vel.z).length() / cruise_speed * 0.22, _heading, roll)


## Between its last two ticks: where it was and how it leaned.
func _draw_flight(alpha: float) -> void:
	_ease.draw(alpha)
	if alpha < 1.0 and _ease.stamp == Sim.tick:
		rotation = Vector3(lerpf(_tilt_was.x, _tilt.x, alpha), lerp_angle(_tilt_was.y, _tilt.y, alpha), lerpf(_tilt_was.z, _tilt.z, alpha))
	elif rotation != _tilt:
		rotation = _tilt


## The rotors turn (`turning`: while the game runs, or under the owner in real
## time) as fast as `rotor`, and are heard.
func _spin(delta: float, turning: bool) -> void:
	if turning:
		var spin := rotor * 38.0
		_rotor_mi.rotation.y = wrapf(_rotor_mi.rotation.y + spin * delta, 0.0, TAU)
		_tail_mi.rotation.x = wrapf(_tail_mi.rotation.x + spin * 2.6 * delta, 0.0, TAU)
	if turning or _spun or _sound:
		_update_sound()
	_spun = turning


func _update_sound() -> void:
	var want := rotor > 0.02
	if want and not _sound:
		Audio.attach_loop(self, "rotor", -20.0 + loudness, 0.6)
	elif not want and _sound:
		Audio.detach_loop(self)
	_sound = want
	if want:
		Audio.set_loop(self, lerpf(-20.0, 0.0, rotor) + loudness, lerpf(0.6, 1.0, rotor))


# --- Meshes ----------------------------------------------------------------------

## A light twin-skid helicopter: white with a park-green band, a dark canopy,
## an orange tail and the green first-aid cross on the doors. Faces +Z.
static func _body_mesh() -> ArrayMesh:
	return ParkArt.mesh("helicopter")


## Four blades and a hub (spun about Y).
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
