class_name MissionTest
extends Node
## --mission=summit --missiontest: the mission sets up on its island (a
## reserve, stocked, the flag on high ground far from the start, the owner on
## foot), the park view is refused, nothing saves, the clock runs, a death
## fails it, Restart starts it again, and reaching the flag wins it and keeps
## the best time (in Missions.TEST_PATH). Must print MISSIONTEST PASS.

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
		# With a mission dialog up (none is made headless) the keys are not his: no walking under the briefing.
		var was := pl.keys_taken()
		var box := CanvasLayer.new()
		ms._layer = box
		var held := pl.keys_taken()
		ms._layer = null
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
	print("MISSION flag %.1f m up, %.0f m from the start, %d dinosaurs" % [ms.goal_pos.y, dist, Game.dinosaurs.size()])


func _second(ms: Missions, pl: Player) -> void:
	if ms.status != "running" or ms.elapsed > 3.0 or not pl.rig.walking():
		_fail("restart did not start afresh (%s, %.1f)" % [ms.status, ms.elapsed])
