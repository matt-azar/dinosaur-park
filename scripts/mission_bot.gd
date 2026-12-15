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
## `--botshoot` stands and shoots a carnivore that hunts him within
## `SHOOT_FROM` meters: right mouse held to sight in, the mouse turned onto its
## head (led for its run), left mouse when the sights are on it. Headless the
## mouse is never captured, so with `--botscout` the scope and the shot go
## through the rifle's test hooks: for scouting, not for a time to quote.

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
var _paused_at := 0.0
var _shoot := false
var _foe: Dinosaur = null
var _foe_was := Vector3.ZERO
var _foe_vel := Vector3.ZERO
var _rmb := false
var _shots := 0
var _kills := 0
var _fwd := false
var _her_was := Vector3.ZERO
var _her_vel := Vector3.ZERO
var _waited := -1.0
var _flee := false         # running from her while the dart takes hold
const DART_AT := 45.0      # meters from the stray he stops and darts her (she hunts him from 22 m, 45 hungry)
const STAND_BY := 8.0      # meters from her he waits for the rangers
const SHOOT_FROM := 45.0   # meters: a hunter this close is shot at
const AIM_GAIN := 0.3      # share of the aim's error the mouse takes up a frame, on screen


func _ready() -> void:
	process_priority = -50
	for arg in OS.get_cmdline_user_args():
		if arg == "--botpause":
			_pause = true
		if arg == "--botshoot":
			_shoot = true
		if arg.begins_with("--missionbot="):
			for part in arg.trim_prefix("--missionbot=").split(";", false):
				var xy := part.split(",")
				_way.append(Vector3(float(xy[0]), 0, float(xy[1])))


func _button(index: MouseButton, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.button_mask = MOUSE_BUTTON_MASK_RIGHT if _rmb and index != MOUSE_BUTTON_RIGHT else 0
	Input.parse_input_event(ev)


func _scouting() -> bool:
	return Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and OS.get_cmdline_user_args().has("--botscout")


## The rifle up (right mouse held) or down.
func _sight(on: bool) -> void:
	if on == _rmb:
		return
	_rmb = on
	var pl := Game.player
	if _scouting() and pl != null and pl.rifle != null:
		pl.rifle.test_scope = on
	else:
		_button(MOUSE_BUTTON_RIGHT, on)


## A carnivore hunting him close by: stop, sight in, put the sights on its
## head and fire. True while it takes the turn from running.
func _defend(pl: Player) -> bool:
	if pl.rifle == null:
		return false
	if _foe != null and (not is_instance_valid(_foe) or _foe.dead or _foe.state == Dinosaur.State.DEAD):
		if _foe == null or not is_instance_valid(_foe) or _foe.dead:
			_kills += 1
			print("BOT down at %.1f" % Game.mission.elapsed)
		_foe = null
	var her: Dinosaur = Game.mission.stray if Game.mission.stray != null and is_instance_valid(Game.mission.stray) and Game.mission.stray.darted else null
	if _foe != null and (_foe.state != Dinosaur.State.HUNT or not (_foe.get("_target") == pl or (her != null and _foe.get("_target") == her)) or _foe.position.distance_to(pl.position) > SHOOT_FROM + 15.0):
		_foe = null
	if _foe == null:
		var best := SHOOT_FROM
		for d: Dinosaur in Game.dinosaurs:
			if is_instance_valid(d) and not d.dead and d.state == Dinosaur.State.HUNT and d != Game.mission.stray and (d.get("_target") == pl or (her != null and d.get("_target") == her)) and d.model != null:
				var far := d.position.distance_to(pl.position)
				if far < best:
					best = far
					_foe = d
		if _foe == null:
			if _rmb and Game.mission.stray == null:
				_sight(false)
			return false
		_foe_was = _foe.position
		_foe_vel = Vector3.ZERO
		print("BOT foe %s at %.1f m, after %s, clock %.1f" % [_foe.display_name, _foe.position.distance_to(pl.position), "you" if _foe.get("_target") == pl else "her", Game.mission.elapsed])
	_run(false)
	var dt := maxf(get_process_delta_time(), 0.001)
	_foe_vel = _foe_vel.lerp((_foe.position - _foe_was) / dt, 0.3)
	_foe_was = _foe.position
	if pl.rifle.ammo != "round":
		_key(KEY_1, true)
		_key(KEY_1, false)
	var head := Vector3.INF
	var r := 0.0
	for ball: Array in _foe.model.hit_shapes():
		if float(ball[2]) >= Rifle.VITAL:
			head = ball[0]
			r = ball[1]
	if head != Vector3.INF:
		_aim(pl, head, _foe_vel, r, _foe.display_name)
	return true


## Sights on `point` (moving at `vel`, a target `r` meters round), led for the
## flight and the drop of what is loaded, and fire once on it. Not while the
## line would go through the stray first.
func _aim(pl: Player, point: Vector3, vel: Vector3, r: float, what: String) -> void:
	_sight(true)
	var dart := pl.rifle.ammo == "dart"
	var speed := Rifle.DART_SPEED if dart else Rifle.MUZZLE_SPEED
	var zero := Rifle.DART_ZERO if dart else Rifle.ZERO
	var cam := pl.rig.camera
	var eye := cam.global_position
	var far := eye.distance_to(point)
	var t := far / speed
	var lead := point + vel * (t + 0.02)
	# The shot leaves a hair above the line, crosses it at `zero` and falls below.
	var t0 := zero / speed
	var above := far * 0.5 * Rifle.GRAVITY * t0 * t0 / zero - 0.5 * Rifle.GRAVITY * t * t
	lead.y -= above
	var want := (lead - eye).normalized()
	var fwd := -cam.global_basis.z
	var want_yaw := atan2(want.x, want.z) + PI
	var have_yaw := atan2(fwd.x, fwd.z) + PI
	var want_pitch := asin(clampf(want.y, -1, 1))
	var have_pitch := asin(clampf(fwd.y, -1, 1))
	var dyaw := angle_difference(have_yaw, want_yaw)
	var dpitch := want_pitch - have_pitch
	if _scouting():
		pl.rig.yaw += dyaw
		pl.rig._want_yaw = pl.rig.yaw
		pl.rig._walk_pitch += dpitch
	else:
		# The camera shows a turn a frame or two after the mouse moves, so
		# only part of the error is taken each frame (all of it overshoots).
		var s := 0.0035 * cam.fov / CameraRig.FOV
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(-dyaw / s, -dpitch / s) * AIM_GAIN
		Input.parse_input_event(mm)
	var off := absf(dyaw) + absf(dpitch)
	if OS.get_cmdline_user_args().has("--botdebug"):
		print("BOT aim %.1f m dyaw %.4f dpitch %.4f aim_k %.2f ready %s ammo %s fov %.1f" % [far, dyaw, dpitch, pl.rifle.aim_k, pl.rifle.ready_to_fire(), pl.rifle.ammo, cam.fov])
	if pl.rifle.aim_k > 0.95 and pl.rifle.ready_to_fire() and off < 0.35 * r / maxf(1.0, far):
		var ms := Game.mission
		if not dart and ms.stray != null and is_instance_valid(ms.stray) and ms.stray.model != null:
			if not ms.stray.model.ray_hit(eye, fwd, far + 2.0).is_empty():
				return   # she is in the line
		_shots += 1
		print("BOT shot %d (%s) at %s %.1f m, off %.4f, clock %.1f" % [_shots, pl.rifle.ammo, what, far, off, ms.elapsed])
		if _scouting():
			pl.use_held()
		else:
			_button(MOUSE_BUTTON_LEFT, true)
			_button(MOUSE_BUTTON_LEFT, false)


## The forward key held (running) or let go.
func _run(on: bool) -> void:
	if on != _fwd:
		_fwd = on
		_key(int(Keys.keys("forward")[0]), on)


## "stray": run to her by the collar's bearing, stop within DART_AT and dart
## her, follow her while it takes hold, then stand by her till the rangers
## come (`_defend` shoots what comes for either of them). True while it takes
## the turn from the steering.
func _stray_turn(pl: Player, ms: Missions) -> bool:
	var her := ms.stray
	if her == null or not is_instance_valid(her):
		return false
	var far := Vector2(her.position.x - pl.position.x, her.position.z - pl.position.z).length()
	# A full dose in her ("Darted Jessica."), even before it takes hold.
	var dosed: bool = her.darted or her.dart_dose >= 1.0
	_flee = false
	if dosed and ms.phase != "wait" and her.state == Dinosaur.State.HUNT and her.get("_target") == pl:
		# She is coming for him and the dart has not taken hold: run from her.
		_flee = true
		_sight(false)
		_run(true)
		return false
	if dosed:
		if pl.rifle.ammo != "round":
			_key(KEY_1, true)
			_key(KEY_1, false)
		_sight(false)
		if ms.phase == "wait" and _waited < 0.0:
			_waited = ms.elapsed
			print("BOT she is down at %.1f, %.0f m off" % [ms.elapsed, far])
		_run(far > STAND_BY)
		return far <= STAND_BY
	if far > DART_AT:
		_sight(false)
		_run(true)
		return false
	_run(false)
	if pl.rifle.darts <= 0 and pl.rifle.ammo == "dart":
		return true
	if pl.rifle.ammo != "dart":
		# Darts are the hotbar's last slot: key 3 without a spear, 4 with one.
		var slot := pl.hotbar().find("dart")
		_key(KEY_1 + slot, true)
		_key(KEY_1 + slot, false)
		return true
	var dt := maxf(get_process_delta_time(), 0.001)
	_her_vel = _her_vel.lerp((her.position - _her_was) / dt, 0.3)
	_her_was = her.position
	var body := Vector3.INF
	var r := 0.0
	for ball: Array in her.model.hit_shapes():
		if float(ball[1]) > r and float(ball[2]) < Rifle.VITAL:
			body = ball[0]
			r = ball[1]
	if body != Vector3.INF:
		_aim(pl, body, _her_vel, r, String(ms.def["name"]))
	return true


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
		if ms.stray == null:
			_way.append(ms.goal_pos)
		else:
			print("BOT stray %s at (%.0f, %.0f), %.0f m off" % [ms.def["name"], ms.stray.position.x, ms.stray.position.z, pl.position.distance_to(ms.stray.position)])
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
		_run(false)
		_sight(false)
		print("BOT RESULT %s clock %.2f (%s) frames %d lowest health %.2f nearest hunter %.1f m shots %d kills %d %s" % [ms.status, ms.elapsed, Missions.time_text(ms.elapsed), _f, _low, _near, _shots, _kills, ms.reason])
		return
	if not _held:
		_held = true
		_run(true)   # running is the default on foot (Shift crouches)
		if _pause:
			# Space jumps on foot. Use the same Pause button as the player.
			var hud := get_parent().get("hud") as Hud
			hud._speed_buttons[0].pressed.emit()
	if _pause:
		# Paused he must stand still (he walked on a stopped clock until 2026-12-12).
		_paused += 1
		if _paused == 2:
			_from = pl.position
			_paused_at = ms.elapsed
		elif _paused == 180:
			var moved := pl.position.distance_to(_from)
			var stopped := Game.speed == 0.0 and ms.elapsed == _paused_at and moved < 0.01
			print("BOT PAUSE %s: moved %.2f m in three seconds paused, clock %.2f" % ["ok" if stopped else "FAULT", moved, ms.elapsed])
			get_tree().quit(0 if stopped else 1)
		return
	_low = minf(_low, pl.health)
	if _shoot and _defend(pl):
		return
	if ms.stray != null and _i >= _way.size() - 1 and (_way.is_empty() or Vector2(_way[-1].x - pl.position.x, _way[-1].z - pl.position.z).length() < 1.5):
		_i = _way.size()
		if _stray_turn(pl, ms):
			return
	elif not _rmb:
		_run(true)
	# Turn the view toward the next waypoint (or the stray) with the mouse.
	var to: Vector3 = _way[_i] if _i < _way.size() else ms.stray.position
	if _flee:
		to = pl.position * 2.0 - ms.stray.position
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
	# Beside it, the ground height of each cell's middle in meters (CSV), for planning slopes.
	var h := FileAccess.open(path + ".heights.csv", FileAccess.WRITE)
	for z in n:
		var line := PackedStringArray()
		for x in n:
			var p := Game.map.cell_center(Vector2i(x, z))
			line.append("%.1f" % Game.terrain.height_at(p.x, p.z))
		h.store_line(",".join(line))
	h.close()
