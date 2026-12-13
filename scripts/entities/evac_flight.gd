class_name EvacFlight
extends Node3D
## The coast station's helicopter that comes when the owner calls from the old
## radio relay in a nature reserve (`Outpost`, 2026-12-12; ours). It is the
## park helicopter's model (`Helicopter`'s static meshes) and nothing else: it
## flies in from the sea toward the landing place by the relay (`Outpost.pad`)
## at `CRUISE` over the ground, comes down, waits (`Outpost.landed`) and either
## takes him off (`Outpost.rescue` calls `leave(true)`) or after its time goes
## without him (`Outpost.left_without`). Game time throughout: it steps on
## the tick (slot "vehicles") and is drawn between its last two ticks
## (2026-12-12, docs/perf/tick-rest.md).

const SPEED := 28.0          # meters a second in flight
const CRUISE := 45.0         # meters over the ground on the way
const DESCENT := 5.0         # meters a second down and up
const FROM := 600.0          # meters out it starts

var phase := "in"            # in, down, wait, up, gone
var stay := 0.0
var _to := Vector3.ZERO
var _rotor: MeshInstance3D
var _tail: MeshInstance3D
var _ease := Eased.new(self)


func setup(at: Vector3, wait: float, on_ground := false) -> void:
	_to = at
	stay = wait
	if Helicopter._meshes.is_empty():
		Helicopter._meshes = [Helicopter._body_mesh(), Helicopter._rotor_mesh(), Helicopter._tail_rotor_mesh()]
	var body := MeshInstance3D.new()
	body.mesh = Helicopter._meshes[0]
	add_child(body)
	_rotor = MeshInstance3D.new()
	_rotor.mesh = Helicopter._meshes[1]
	_rotor.position = Vector3(0, 3.08, -0.64)
	add_child(_rotor)
	_tail = MeshInstance3D.new()
	_tail.mesh = Helicopter._meshes[2]
	_tail.position = Vector3(0.22, 2.25, -5.35)
	add_child(_tail)
	if on_ground:
		global_position = at
		phase = "wait"
	else:
		# From the sea: the way from the map's middle out through the pad.
		var mid := Game.map.cell_center(Vector2i(Game.map.n / 2, Game.map.n / 2))
		var out := Vector3(at.x - mid.x, 0, at.z - mid.z)
		if out.length() < 1.0:
			out = Vector3(0, 0, -1)
		var start := at + out.normalized() * FROM
		start.y = at.y + CRUISE
		global_position = start
	Audio.attach_loop(self, "rotor", -6.0, 1.0)
	Sim.register("vehicles", self)


func draw_frame(delta: float, alpha: float) -> void:
	_ease.draw(alpha)
	_rotor.rotation.y = wrapf(_rotor.rotation.y + (40.0 if phase != "wait" else 22.0) * delta, 0.0, TAU)
	_tail.rotation.x = wrapf(_tail.rotation.x + 60.0 * delta, 0.0, TAU)


func sim_tick(dt: float) -> void:
	if phase == "gone":
		return
	var p := position
	match phase:
		"in":
			var flat := Vector3(_to.x - p.x, 0, _to.z - p.z)
			var d := flat.length()
			var step := SPEED * dt
			if d <= step:
				p.x = _to.x
				p.z = _to.z
				phase = "down"
			else:
				p += flat / d * step
				rotation.y = atan2(flat.x, flat.z)
			var ground := Game.map.terrain.height_at(p.x, p.z) if Game.map.terrain != null else 0.0
			p.y = move_toward(p.y, maxf(ground, _to.y) + CRUISE, DESCENT * dt)
		"down":
			p.y = move_toward(p.y, _to.y, DESCENT * dt)
			if absf(p.y - _to.y) < 0.01:
				phase = "wait"
				Outpost.landed()
		"wait":
			stay -= dt
			Outpost.evac_t = stay
			if stay <= 0.0:
				Outpost.left_without()
				leave(false)
		"up":
			p.y += DESCENT * 2.0 * dt
			p += Vector3(sin(rotation.y), 0, cos(rotation.y)) * SPEED * dt * clampf((p.y - _to.y) / 20.0, 0.0, 1.0)
			if p.y - _to.y > 140.0:
				phase = "gone"
				Audio.detach_loop(self)
				queue_free()
	position = p
	_ease.ticked()


## Off it goes, with him (`with` true) or without.
func leave(_with: bool) -> void:
	phase = "up"
