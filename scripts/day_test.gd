class_name DayTest
extends Node
## --daytest[=walk|first] (added by main.gd): runs the clock up to the end of
## the day and logs the frames either side of the rollover: frame time, the
## camera, the view target, the sun's direction and its light. Nothing on
## screen may jump when the day changes: the camera must not step, no frame
## may be long, and the sun may only change sides while it gives no light.

const BEFORE := 8
const AFTER := 10

var main: Node
var _args := {}
var _frame := 0
var _log: Array[Dictionary] = []
var _rolled_at := -1
var _day := 0
var _last_usec := 0


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _process(_delta: float) -> void:
	_frame += 1
	var now := Time.get_ticks_usec()
	var ms := (now - _last_usec) / 1000.0 if _last_usec > 0 else 0.0
	_last_usec = now
	var rig: CameraRig = main.rig
	if _frame == 20:
		var mode := String(_args["daytest"])
		if mode == "walk" or mode == "first":
			rig.cycle_mode()
		if mode == "first":
			rig.cycle_mode()
	if _frame == 40:
		# Two seconds before the day ends, at any speed.
		Game.day_time = 1.0 - 120.0 * maxf(1.0, Game.speed) / 60.0 / Game.DAY_LENGTH
		_day = Game.day
	if _frame <= 40:
		return
	if _rolled_at < 0 and Game.day != _day:
		_rolled_at = _log.size()
	var sun: DirectionalLight3D = main.sun
	var cam: Camera3D = rig.camera
	_log.append({"frame": _frame, "ms": ms, "t": Game.day_time, "cam": cam.global_position, "look": -cam.global_basis.z,
		"target": rig.target, "sun": sun.global_basis.z, "light": sun.light_energy if sun.visible else 0.0})
	if _rolled_at < 0 and _log.size() > BEFORE:
		_log.pop_front()
	if _rolled_at >= 0 and _log.size() >= _rolled_at + AFTER:
		_finish()


func _finish() -> void:
	var cam_step := 0.0
	var view_turn := 0.0
	var long_ms := 0.0
	var turn := 0.0
	var lit_turn := 0.0     # degrees the sun turned in one frame x the light it gave
	for i in _log.size():
		var e := _log[i]
		var c: Vector3 = e["cam"]
		var g: Vector3 = e["target"]
		var s: Vector3 = e["sun"]
		print("DAYLOG f=%d %5.1f ms t=%.4f cam=(%.3f, %.3f, %.3f) target=(%.3f, %.3f, %.3f) sun=(%.3f, %.3f, %.3f) light=%.3f%s" % [
			e["frame"], e["ms"], e["t"], c.x, c.y, c.z, g.x, g.y, g.z, s.x, s.y, s.z, e["light"], "  <- new day" if i == _rolled_at else ""])
		long_ms = maxf(long_ms, float(e["ms"]))
		if i == 0:
			continue
		var p := _log[i - 1]
		var a := rad_to_deg((p["sun"] as Vector3).angle_to(s))
		turn = maxf(turn, a)
		lit_turn = maxf(lit_turn, a * minf(float(p["light"]), float(e["light"])))
		view_turn = maxf(view_turn, rad_to_deg((p["look"] as Vector3).angle_to(e["look"])))
		# The view may drift (a walking player) but not step: compare the moves of two frames.
		if i >= 2:
			var pc: Vector3 = p["cam"]
			var ppc: Vector3 = _log[i - 2]["cam"]
			cam_step = maxf(cam_step, ((c - pc) - (pc - ppc)).length())
	var ok := cam_step < 0.02 and view_turn < 0.2 and lit_turn < 0.5 and long_ms < 50.0
	var view := String(_args["daytest"])
	print("DAYTEST %s (%s view; camera step %.3f m, view turn %.2f deg, longest frame %.1f ms, sun turned up to %.1f deg in a frame, %.2f deg x light)" % [
		"PASS" if ok else "FAIL", "strategy" if view == "1" else view, cam_step, view_turn, long_ms, turn, lit_turn])
	get_tree().quit()
