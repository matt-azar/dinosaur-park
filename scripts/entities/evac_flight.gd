class_name EvacFlight
extends Rotorcraft
## The coast station's helicopter that comes when the owner calls from the old
## radio relay in a nature reserve (`Outpost`, 2026-12-12; ours). It is the
## park helicopter's model and flight (`Rotorcraft`, shared mechanics item
## 19, 2026-12-13; until then it flew a straight line of its own, which could
## run into a mountainside): it flies in from the sea toward the landing place
## by the relay (`Outpost.pad`) at `CRUISE` over the ground (and what is ahead),
## comes down there, waits (`Outpost.landed`) with its rotor idling and either
## takes him off (`Outpost.rescue` calls `leave(true)`) or after its time goes
## without him (`Outpost.left_without`), climbing away the way it came. Game
## time throughout: it steps on the tick (slot "vehicles") and is drawn between
## its last two ticks (2026-12-12, docs/perf/tick-rest.md).

const SPEED := 28.0          # meters a second in flight
const CRUISE := 45.0         # meters over the ground on the way
const CLIMB := 8.0           # meters a second up (down to land, 0.6 of it)
const FROM := 600.0          # meters out it starts
const IDLE := 0.55           # the rotor's speed while it waits on the ground
const GONE := 140.0          # meters above the landing place, leaving, where it is gone

var phase := "in"            # in, wait, up, gone
var stay := 0.0
var _to := Vector3.ZERO
var _out := Vector3.ZERO     # the way out to sea, flat


func _init() -> void:
	cruise_speed = SPEED
	accel = Helicopter.ACCEL
	climb = CLIMB
	cruise_height = CRUISE
	spool_time = Helicopter.SPOOL_TIME
	loudness = -6.0


func setup(at: Vector3, wait: float, on_ground := false) -> void:
	_to = at
	stay = wait
	_build_model()
	# From the sea: the way from the map's middle out through the pad.
	var mid := Game.map.cell_center(Vector2i(Game.map.n / 2, Game.map.n / 2))
	_out = Vector3(at.x - mid.x, 0, at.z - mid.z)
	if _out.length() < 1.0:
		_out = Vector3(0, 0, -1)
	_out = _out.normalized()
	_heading = atan2(-_out.x, -_out.z)
	if on_ground:
		global_position = at
		phase = "wait"
		rotor = IDLE
	else:
		var start := at + _out * FROM
		start.y = at.y + CRUISE
		global_position = start
		# Already at cruise, on its way in.
		rotor = 1.0
		_vel = -_out * SPEED
		_set_goal(at, true)
	_lean(0.0)
	_tilt_was = _tilt
	rotation = _tilt
	_ease.reset()
	Sim.register("vehicles", self)


func draw_frame(delta: float, alpha: float) -> void:
	_draw_flight(alpha)
	_spin(delta, Game.sim_dt(delta) > 0.0)


func sim_tick(dt: float) -> void:
	if phase == "gone":
		return
	_tilt_was = _tilt
	match phase:
		"in":
			if _fly(dt):
				phase = "wait"
				Outpost.landed()
		"wait":
			rotor = maxf(IDLE, rotor - dt / (spool_time * 2.0))
			stay -= dt
			Outpost.evac_t = stay
			if stay <= 0.0:
				Outpost.left_without()
				leave(false)
		"up":
			_fly(dt)
			if position.y - _to.y > GONE:
				phase = "gone"
				Audio.detach_loop(self)
				queue_free()
				return
	_lean(0.0)
	_ease.ticked()


## Off it goes, with him (`with` true) or without: up and away the way it came.
func leave(_with: bool) -> void:
	phase = "up"
	var away := _to + _out * FROM * 2.0
	away.y = _to.y + GONE + 10.0
	_set_goal(away, false)
