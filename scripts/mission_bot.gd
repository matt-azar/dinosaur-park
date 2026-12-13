class_name MissionBot
extends Node
## --mission=ID --missionbot[=X,Z;X,Z...]: plays a mission through the
## player's own input (key and mouse events through Input.parse_input_event:
## the forward key, since he runs by default, and the mouse to turn), to measure what time is possible. With no
## waypoints it runs straight at the goal; waypoints are places in meters (x,z) run through in
## turn before the goal. Prints the water on the straight line, a BOT line a
## second and BOT RESULT at the end. Nothing is moved or set but the input
## (and, on screen, the briefing's Begin is pressed).
## `--botpause` pauses and holds the keys: he must not move (BOT PAUSE ok).

var _f := 0
var _way: Array[Vector3] = []
var _i := 0
var _held := false
var _done := false
var _low := 1.0
var _near := INF
var _pause := false
var _last_print := -1
var _after := 0
var _paused := 0
var _from := Vector3.ZERO


func _ready() -> void:
	process_priority = -50
	for arg in OS.get_cmdline_user_args():
		if arg == "--botpause":
			_pause = true
		if arg.begins_with("--missionbot="):
			for part in arg.trim_prefix("--missionbot=").split(";", false):
				var xy := part.split(",")
				_way.append(Vector3(float(xy[0]), 0, float(xy[1])))


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _process(_delta: float) -> void:
	_f += 1
	var ms := Game.mission
	var pl := Game.player
	if _done:
		# The result stays up a few seconds (for a recording), then it quits.
		_after += 1
		if DisplayServer.get_name() == "headless" or (OS.get_cmdline_user_args().has("--botquit") and _after > 240):
			get_tree().quit()
		return
	if ms == null or pl == null or pl.rig == null:
		return
	if _f == 5:
		_way.append(ms.goal_pos)
		_profile(pl.position, ms)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--botmap="):
				_dump(arg.trim_prefix("--botmap="))
		for d: Dinosaur in Game.dinosaurs:
			if is_instance_valid(d) and d.data.get("diet", "") == "carnivore":
				print("BOT carnivore %s at (%.0f, %.0f) growth %.2f" % [d.display_name, d.position.x, d.position.z, d.growth])
	if _f < 10:
		return
	if ms.status == "ready":
		ms._begin()   # the briefing's button
		return
	if ms.status in ["won", "failed"]:
		_done = true
		_key(int(Keys.keys("forward")[0]), false)
		print("BOT RESULT %s clock %.2f (%s) frames %d lowest health %.2f nearest hunter %.1f m %s" % [ms.status, ms.elapsed, Missions.time_text(ms.elapsed), _f, _low, _near, ms.reason])
		return
	if not _held:
		_held = true
		_key(int(Keys.keys("forward")[0]), true)   # running is the default on foot (Shift crouches)
		if _pause:
			_key(KEY_SPACE, true)
			_key(KEY_SPACE, false)
	if _pause:
		# Paused he must stand still (he walked on a stopped clock until 2026-12-12).
		_paused += 1
		if _paused == 2:
			_from = pl.position
		elif _paused == 180:
			print("BOT PAUSE %s: moved %.2f m in three seconds paused, clock %.2f" % ["ok" if pl.position.distance_to(_from) < 0.01 else "FAULT", pl.position.distance_to(_from), ms.elapsed])
			get_tree().quit()
		return
	# Turn the view toward the next waypoint with the mouse.
	var to := _way[_i]
	var flat := Vector2(to.x - pl.position.x, to.z - pl.position.z)
	if _i < _way.size() - 1 and flat.length() < 1.5:
		_i += 1
		to = _way[_i]
		flat = Vector2(to.x - pl.position.x, to.z - pl.position.z)
	var want := atan2(flat.x, flat.y) + PI
	var turn := angle_difference(pl.rig.yaw, want)
	if absf(turn) > 0.0005:
		var mm := InputEventMouseMotion.new()
		var s := 0.0035 * pl.rig.camera.fov / CameraRig.FOV
		mm.relative = Vector2(-turn / s, 0)
		Input.parse_input_event(mm)
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and OS.get_cmdline_user_args().has("--botscout"):
			# Headless the mouse is never captured: for scouting routes only,
			# the view is turned as the mouse would have turned it.
			pl.rig.yaw = want
			pl.rig._want_yaw = want
	_low = minf(_low, pl.health)
	for d: Dinosaur in Game.dinosaurs:
		if is_instance_valid(d) and d.state == Dinosaur.State.HUNT and d.get("_target") == pl:
			_near = minf(_near, d.position.distance_to(pl.position))
	var sec := int(ms.elapsed)
	if sec != _last_print:
		_last_print = sec
		print("BOT t %.1f at (%.1f, %.1f) y %.1f left %.1f m health %.2f depth %.2f mouse %d yaw err %.3f" % [ms.elapsed, pl.position.x, pl.position.z, pl.position.y, ms.distance_left(), pl.health, pl.water_depth(), Input.mouse_mode, turn])


## What lies on the straight line: water deeper than wading slows him.
func _profile(from: Vector3, ms: Missions) -> void:
	var prev := from
	var total := 0.0
	for w in _way:
		var d := Vector2(w.x - prev.x, w.z - prev.z).length()
		total += d
		var wet := 0.0
		var k := 0
		while k * 0.5 < d:
			var p := prev.lerp(w, k * 0.5 / d)
			var c := Game.map.world_to_cell(p)
			if Game.map.is_water(c) and Game.WATER_LEVEL - Game.terrain.height_at(p.x, p.z) > 0.3:
				wet += 0.5
			k += 1
		print("BOT leg to (%.1f, %.1f): %.1f m, %.1f m of it slowing water" % [w.x, w.z, d, wet])
		prev = w
	print("BOT path %.1f m, at %.1f m/s dry: %.2f s" % [total, Player.RUN_SPEED, (total - float(ms.def.get("reach", 4.0))) / Player.RUN_SPEED])


## Scouting: a text map of the island, a row a line of cells: '#' water deep
## enough to slow him, '~' shallows, '.' land.
func _dump(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	var n := Game.map.n
	for z in n:
		var row := ""
		for x in n:
			var c := Vector2i(x, z)
			var p := Game.map.cell_center(c)
			if not Game.map.is_water(c):
				row += "."
			else:
				var deep := 0.0
				for o: Vector2 in [Vector2(0, 0), Vector2(-0.99, -0.99), Vector2(0.99, -0.99), Vector2(-0.99, 0.99), Vector2(0.99, 0.99)]:
					deep = maxf(deep, Game.WATER_LEVEL - Game.terrain.height_at(p.x + o.x, p.z + o.y))
				row += "#" if deep > 0.3 else "~"
		f.store_line(row)
	f.close()
