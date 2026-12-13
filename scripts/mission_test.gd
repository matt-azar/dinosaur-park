class_name MissionTest
extends Node
## --mission=summit --missiontest: the mission sets up on its island (a
## reserve, stocked, the flag on high ground far from the start, the owner on
## foot), the park view is refused, nothing saves, the clock runs, a death
## fails it, Restart starts it again, and reaching the flag wins it and keeps
## the best time (in Missions.TEST_PATH). Must print MISSIONTEST PASS.
## --mission=stray --speed=4 --missiontest: the stray is set down in reach with
## its collar giving a rough fix, a real dart puts it to sleep, a sleeping
## stray is fair game for hunters, the rangers' wait ends in a win and takes
## it home, and after Try again a stray shot dead fails it.

var _f := 0


func _ready() -> void:
	Missions.testing = true
	if not Game.test_state.has("mission_stage"):
		Game.test_state["mission_stage"] = 0
		if FileAccess.file_exists(Missions.TEST_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(Missions.TEST_PATH))


func _fail(why: String) -> void:
	print("MISSIONTEST FAIL: %s" % why)
	get_tree().quit()


func _process(_delta: float) -> void:
	_f += 1
	var ms := Game.mission
	var pl := Game.player
	var stage := int(Game.test_state["mission_stage"])
	if ms != null and ms.stray != null:
		_stray(ms, pl, stage)
		return
	if _f == 20:
		if ms == null or pl == null:
			_fail("no mission")
			return
		if stage == 0:
			_first(ms, pl)
		else:
			_second(ms, pl)
	elif _f == 140 and stage == 0:
		# The clock has run, then a death fails it and leaves him on foot.
		if ms.elapsed <= 0.5:
			_fail("the clock does not run (%.2f)" % ms.elapsed)
			return
		Survival.die(pl, "of a test")
		if ms.status != "failed" or not pl.rig.walking() or pl.health < 1.0:
			_fail("a death did not fail it (%s, walking %s)" % [ms.status, pl.rig.walking()])
			return
		print("MISSION died: %s" % ms.reason)
		Game.test_state["mission_stage"] = 1
		ms.restart()
	elif _f == 60 and stage == 1:
		# On the flag: won, and the time kept.
		pl.position = ms.goal_pos + Vector3(1.0, 0, 0)
	elif _f == 64 and stage == 1:
		if ms.status != "won":
			_fail("standing at the flag did not win (%s)" % ms.status)
			return
		var kept := Missions.best(ms.id)
		if absf(kept - ms.elapsed) > 0.01 or not ms.record:
			_fail("best time not kept (%.2f against %.2f)" % [kept, ms.elapsed])
			return
		# With a dialog up (`UiKit.modal`, none is made headless) the keys are not his: no walking under the briefing.
		var was := pl.keys_taken()
		var box := CanvasLayer.new()
		UiKit._modals.append(box)
		var held := pl.keys_taken() and pl.rig.cursor_free()
		UiKit._modals.erase(box)
		box.free()
		if was or not held:
			_fail("the keys are not held while a mission dialog is up (%s, %s)" % [was, held])
			return
		print("MISSION won in %s, best %s" % [Missions.time_text(ms.elapsed), Missions.time_text(kept)])
		print("MISSIONTEST PASS")
		get_tree().quit()


func _first(ms: Missions, pl: Player) -> void:
	var map := Game.map
	var def: Dictionary = Missions.LIST[ms.id]
	if not Game.reserve or map.n != int(def["cells"]) or Game.island_seed != int(def["seed"]):
		_fail("not the mission's island (reserve %s, %d cells, seed %d)" % [Game.reserve, map.n, Game.island_seed])
		return
	var dist := Vector2(ms.spawn).distance_to(Vector2(ms.goal)) * Game.CELL
	if ms.goal == ParkMap.NO_CELL or ms.goal_pos.y < float(def["summit_least"]) or dist < map.n * Game.CELL * 0.4:
		_fail("flag too low or too near (%.1f m up, %.0f m away)" % [ms.goal_pos.y, dist])
		return
	if Game.dinosaurs.size() < 20:
		_fail("the island is not stocked (%d)" % Game.dinosaurs.size())
		return
	if not pl.rig.walking() or ms.status != "running":
		_fail("not on foot and running (%s, %s)" % [pl.rig.mode, ms.status])
		return
	pl.rig.toggle_walk()
	if not pl.rig.walking():
		_fail("Tab took him to the park view")
		return
	if SaveSystem.save("test"):
		_fail("a mission saved")
		return
	# The mission's pace is the game's own: no faster speeds, pausing allowed,
	# and paused he does not walk on.
	Game.set_speed(4.0)
	if Game.speed != 1.0:
		_fail("a mission ran at speed %.1f" % Game.speed)
		return
	Game.toggle_pause()
	var w := InputEventKey.new()
	w.keycode = KEY_W
	w.pressed = true
	Input.parse_input_event(w)
	Input.flush_buffered_events()
	var was := pl.position
	pl._walk(0.2)
	var held := pl.position
	Game.toggle_pause()
	pl._walk(0.2)
	w = InputEventKey.new()
	w.keycode = KEY_W
	w.pressed = false
	Input.parse_input_event(w)
	Input.flush_buffered_events()
	if Game.speed != 1.0 or held != was or pl.position == was:
		_fail("pausing: speed %.1f after it, walked %.2f m paused and %.2f m after" % [Game.speed, held.distance_to(was), pl.position.distance_to(held)])
		return
	# Steep ground slows him, level ground and gentle slopes do not.
	if Player.slope_share(0.0) != 1.0 or Player.slope_share(0.15) != 1.0 or Player.slope_share(0.6) > 0.6 or Player.slope_share(1.0) >= Player.slope_share(0.6) or Player.slope_share(5.0) < Player.SLOPE_LEAST or Player.slope_share(-1.0) >= 1.0:
		_fail("slopes do not slow him as they should")
		return
	# A tree's trunk is solid: a step into it ends at its edge, and one out of it is free.
	var found := false
	for i in map.tree.size():
		if map.tree[i] == ParkMap.TREE:
			var at := ParkVisuals.tree_spot(i % map.n, i / map.n)
			var mid := Vector3(at.x, 0, at.y)
			var from := mid + Vector3(1.0, 0, 0)
			var stopped := pl.clear_of_scenery(from, mid + Vector3(0.1, 0, 0))
			var out := pl.clear_of_scenery(mid + Vector3(0.1, 0, 0), mid + Vector3(0.3, 0, 0))
			if absf(stopped.distance_to(mid) - Player.TRUNK) > 0.01 or out != mid + Vector3(0.3, 0, 0):
				_fail("a tree's trunk is not solid (stopped %.2f m from its middle)" % stopped.distance_to(mid))
				return
			found = true
			break
	if not found:
		_fail("no tree on the island")
		return
	print("MISSION flag %.1f m up, %.0f m from the start, %d dinosaurs" % [ms.goal_pos.y, dist, Game.dinosaurs.size()])


func _second(ms: Missions, pl: Player) -> void:
	if ms.status != "running" or ms.elapsed > 3.0 or not pl.rig.walking():
		_fail("restart did not start afresh (%s, %.1f)" % [ms.status, ms.elapsed])


# --- "stray" -----------------------------------------------------------------

var _fired := -1


func _stray(ms: Missions, pl: Player, stage: int) -> void:
	var d := ms.stray
	var def: Dictionary = Missions.LIST[ms.id]
	if stage == 1:
		if _f == 20:
			if ms.status != "running" or ms.phase != "find" or ms.elapsed > 3.0:
				_fail("restart did not start afresh (%s, %s)" % [ms.status, ms.phase])
				return
			d.shot(1.0e9, "shot by you", pl.position)
		elif _f == 24:
			if ms.status != "failed" or not ms.reason.begins_with("You shot"):
				_fail("shooting the stray did not fail it (%s, %s)" % [ms.status, ms.reason])
				return
			print("MISSION stray failed: %s" % ms.reason)
			print("MISSIONTEST PASS")
			get_tree().quit()
		return
	if _f == 20:
		if not Game.reserve or Game.map.n != int(def["cells"]):
			_fail("not the mission's island")
			return
		var far := ms.distance_left()
		if far < float(def["stray_from"]) - 10.0 or far > float(def["stray_to"]) + 10.0:
			_fail("the stray is %.0f m off" % far)
			return
		if pl.rifle.darts != int(def["darts"]) or ms.status != "running" or ms.phase != "find":
			_fail("not running with darts (%d, %s, %s)" % [pl.rifle.darts, ms.status, ms.phase])
			return
		var mk := ms.marks()
		if mk.is_empty() or mk[0].label != "Collar" or not mk[0].far.begins_with("about") or ms.fix_radius <= 0.0 \
				or mk[0].map != "area" or mk[0].radius != ms.fix_radius or mk[0].map_pos != ms.fix_pos:
			_fail("the collar is not rough far off (%s, %.1f)" % [mk[0].label + " " + mk[0].far + " " + mk[0].map if not mk.is_empty() else "no mark", ms.fix_radius])
			return
		if Predation.takes(_hunter(), d, Vector2(1.0e9, 1.0e9)):
			_fail("a fed hunter takes the stray while it is awake")
			return
		print("MISSION stray %.0f m off, collar says %s, map circle %.0f m" % [far, ms.collar_text(), ms.fix_radius])
	elif _f == 30:
		# A real dart from 10 m.
		if d.flight != null and d.flight.active:
			d.flight.land(d)
		pl.set_held("rifle")
		pl.rifle.set_ammo("dart")
	elif _f == 200:
		var to := d.position + Vector3(0, d.model.head_height() * 0.45, 0)
		var from := to + Vector3(3.0, 8.0, 0.0)
		print("MISSION dart at %s from %s, state %s, flying %s" % [str(to), str(from), d.state, d.flight != null and d.flight.active])
		pl.rifle.test_from = from
		pl.rifle.test_dir = (to - from).normalized()
		pl.rifle.test_steady = true
		if not pl.rifle.fire():
			_fail("the dart did not fire (%s)" % pl.rifle.status())
			return
		_fired = _f
	elif _fired > 0 and _f == _fired + 20:
		if d.dart_dose <= 0.0 or pl.rifle.darts != int(def["darts"]) - 1:
			_fail("the dart did not strike (dose %.2f, darts %d, %s)" % [d.dart_dose, pl.rifle.darts, pl.rifle.last])
			return
	elif _fired > 0 and _f > _fired + 20 and _f < _fired + 600 and ms.phase == "wait" and _fired < 100000:
		if not Predation.takes(_hunter(), d, Vector2(1.0e9, 1.0e9)):
			_fail("a sleeping stray is not fair game")
			return
		print("MISSION stray down after %.1f s, rangers in %.0f s" % [ms.elapsed, ms.rangers_left])
		ms.rangers_left = 1.0
		_fired = 100000
	elif _fired == 100000 and ms.status == "won":
		if d.visible or not d.carried or Missions.best(ms.id) <= 0.0:
			_fail("won but the stray was not taken home or the time not kept")
			return
		print("MISSION stray home in %s" % Missions.time_text(ms.elapsed))
		Game.test_state["mission_stage"] = 1
		ms.restart()
	elif _f > 2000:
		_fail("timed out (%s, %s, dose %.2f)" % [ms.status, ms.phase, d.dart_dose])


func _hunter() -> Dinosaur:
	for h in Game.dinosaurs:
		if h.species == "allosaurus" and not h.dead:
			return h
	return null
