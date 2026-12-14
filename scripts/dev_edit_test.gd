class_name DevEditTest
extends Node
## --devedittest (a new park, no other flags): the developer tools' edits.
## An edit saved for Summit Run changes only what was changed and is played;
## a copy under a new name is listed; the mission's island opens for editing
## (no clock, the park view allowed, the bar up), the start and goal are set
## and a changed island is saved; played, the mission starts there on that
## ground. An exercise opens for editing (not judged), its park is saved, and
## played it starts over on that park with its own money. Revert deletes the
## files. Must print DEVEDITTEST PASS.

var _f := 0
var _s: Dictionary


func _ready() -> void:
	_s = Game.test_state
	if not _s.has("dev_stage"):
		_s["dev_stage"] = 0
		_s["ok"] = true


func _check(ok: bool, what: String) -> void:
	print("DEVEDIT %s %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		_s["ok"] = false


func _process(_delta: float) -> void:
	_f += 1
	if _f != 40:
		return
	match int(_s["dev_stage"]):
		0: _data()
		1: _edit_mission()
		2: _play_mission()
		3: _edit_exercise()
		4: _play_exercise()


func _next(kind: String, id: String, mode: String) -> void:
	_s["dev_stage"] = int(_s["dev_stage"]) + 1
	DevEdits.start(kind, id, mode, get_tree())


func _data() -> void:
	DevEdits.revert("mission", "summit")
	DevEdits.revert("mission", "test_copy")
	DevEdits.revert("exercise", "turnaround")
	_tabs_with_edits()
	var def := DevEdits.def_of("mission", "summit")
	def["title"] = "Summit Test"
	_check(DevEdits.save("mission", "summit", def, "a note") == "", "saved")
	var file := DevEdits.read("mission", "summit")
	_check(file.get("changed", []) == ["title"], "only the title counts as changed: %s" % [file.get("changed")])
	_check(String(DevEdits.def_of("mission", "summit")["title"]) == "Summit Test" and int(DevEdits.def_of("mission", "summit")["seed"]) == 24, "the edit is played over the built-in entry")
	_check(DevEdits.save("mission", "test_copy", def, "", "summit") == "", "a copy saved")
	_check(DevEdits.ids("mission").has("test_copy") and DevEdits.has("mission", "test_copy"), "the copy is listed")
	DevEdits.revert("mission", "test_copy")
	_check(not DevEdits.ids("mission").has("test_copy"), "a reverted copy is gone")
	_check(DevEdits.clean_id(" Night Run-2 ") == "night_run_2", "names are cleaned")
	_next("mission", "summit", "edit")


## The title's Missions and Exercises tabs built with edits present: a new
## mission, an exercise with changes, and a file of the first kind, whose
## cells were kept as "goal" over the goal's text (Matt hit an error there).
func _tabs_with_edits() -> void:
	DirAccess.make_dir_recursive_absolute(DevEdits.DIR)
	var f := FileAccess.open(DevEdits.data_path("mission", "summit"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"kind": "mission", "id": "summit", "changed": ["title", "start", "goal"],
		"def": {"title": "Old Kind", "goal": [90, 90], "start": [96, 8], "brief": "x", "kind": "summit", "cells": 192, "seed": 24}}))
	f.close()
	var d := DevEdits.def_of("mission", "summit")
	_check(d["goal"] is String and str(Missions._cell_of(d.get("goal_cell"), Vector2i.ZERO)) == str(Vector2i(90, 90)) and Missions._cell_of(d.get("start_cell"), Vector2i.ZERO) == Vector2i(96, 8), "an old file's cells move to their own keys: %s" % [d.get("goal")])
	var copy := DevEdits.def_of("mission", "summit")
	copy["title"] = "A New One"
	DevEdits.save("mission", "test_tab", copy, "", "summit")
	var ex := DevEdits.def_of("exercise", "turnaround")
	ex["money"] = 1234
	DevEdits.save("exercise", "turnaround", ex, "")
	var menu := Menu.new()
	menu.title_mode = true
	add_child(menu)
	var texts := []
	var stack: Array[Node] = [menu]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			texts.append((n as Label).text)
		stack.append_array(n.get_children())
	var all := "\n".join(texts)
	_check(all.contains("Old Kind") and all.contains("Goal: Reach the flag"), "the Missions tab shows an old edit with its goal text")
	_check(all.contains("A New One"), "the Missions tab lists a new mission")
	_check(all.contains("$1,234 to start"), "the Exercises tab shows an edited exercise")
	menu.queue_free()
	DevEdits.revert("mission", "test_tab")
	DevEdits.revert("mission", "summit")
	DevEdits.revert("exercise", "turnaround")


func _edit_mission() -> void:
	var ms := Game.mission
	_check(ms != null and ms.status == "editing", "the mission opens for editing")
	_check(ms != null and not ms.locks_walk(), "the park view is allowed")
	var bar := false
	for c in get_parent().get_children():
		bar = bar or c is DevBar
	_check(bar, "the bar is up")
	if ms == null:
		_finish()
		return
	# Nothing is let out while editing: the animals there are the ones the
	# built-in island ships with (Summit Run's, Matt's own), taken away here
	# with the bar's "Clear animals" so the hand-placed ones can be counted.
	var shipped: Array = DevEdits.island("mission", "summit").get("dinosaurs", [])
	_check(Game.alive_dinosaurs() == shipped.size(), "no animals let out while editing, only the island's own (%d of %d)" % [Game.alive_dinosaurs(), shipped.size()])
	var devbar: DevBar = null
	for c in get_parent().get_children():
		if c is DevBar:
			devbar = c
	if devbar != null:
		devbar._clear()
	_check(Game.alive_dinosaurs() == 0 and Game.livestock.animals.is_empty(), "Clear animals takes them all away")
	var n := Game.map.n
	var start := Game.map.nearest_walkable(Vector2i(n / 2 + 10, 20), 12)
	var goal := Game.map.nearest_walkable(Vector2i(n / 2, n / 2), 12)
	DevEdits.set_keys("mission", "summit", {"start_cell": [start.x, start.y], "goal_cell": [goal.x, goal.y]})
	ms.place_flag(goal)
	_s["start"] = [start.x, start.y]
	_s["goal"] = [goal.x, goal.y]
	# Change the ground: a hill of trees by the start.
	var spot := Vector2i(n / 2 - 20, 30)
	Game.terrain.apply_brush(Vector2(spot), 4.0, "raise", 3.0)
	Game.map.add_tree(spot + Vector2i(3, 0))
	_s["spot"] = [spot.x, spot.y]
	_s["h"] = Game.terrain.height_at(Game.map.cell_center(spot).x, Game.map.cell_center(spot).z)
	# Animals placed by hand: two let out, one taken away again, a goat.
	_check(Game.speed == 0.0, "paused while editing, so animals stay put")
	var a := Game.map.nearest_walkable(Vector2i(n / 2 + 30, 40), 12)
	var b := Game.map.nearest_walkable(Vector2i(n / 2 - 30, 60), 12)
	var keep := Game.wildlife.release("triceratops", a, 0)
	var gone := Game.wildlife.release("allosaurus", b, 1)
	Game.select(gone)
	if devbar != null:
		devbar._remove_selected()
	_check(Game.alive_dinosaurs() == 1, "a selected animal is removed")
	Game.livestock.release_grown("goat", b)
	_s["placed"] = [keep.species, keep.cell().x, keep.cell().y]
	_check(DevEdits.save_island("mission", "summit") == "", "the island is saved")
	_check(DevEdits.has_island("mission", "summit") and String(DevEdits.read("mission", "summit").get("island", "")) != "", "the edit names its island")
	_next("mission", "summit", "play")


func _play_mission() -> void:
	var ms := Game.mission
	_check(ms != null and ms.status in ["ready", "running"], "played, it is a mission again")
	_check(DevEdits.editing.is_empty(), "not editing")
	if ms != null:
		_check([ms.spawn.x, ms.spawn.y] == _s["start"], "it starts at the start set: %s" % str(ms.spawn))
		_check([ms.goal.x, ms.goal.y] == _s["goal"], "the flag stands at the goal set: %s" % str(ms.goal))
		_check(String(ms.def["title"]) == "Summit Test", "with the edited title")
		_check(Game.player.rig.mode == "first", "a mission starts in first person (%s)" % Game.player.rig.mode)
	var spot := Vector2i(int(_s["spot"][0]), int(_s["spot"][1]))
	var h := Game.terrain.height_at(Game.map.cell_center(spot).x, Game.map.cell_center(spot).z)
	_check(absf(h - float(_s["h"])) < 0.05, "on the edited ground (%.2f m, saved %.2f m)" % [h, float(_s["h"])])
	var placed: Array = _s["placed"]
	var d: Dinosaur = Game.dinosaurs[0] if Game.dinosaurs.size() == 1 else null
	_check(d != null and d.species == placed[0] and d.cell() == Vector2i(int(placed[1]), int(placed[2])), "the placed dinosaur alone is there, where it was put (%d dinosaurs)" % Game.dinosaurs.size())
	_check(Game.livestock.animals.size() == 1, "and the placed goat (%d)" % Game.livestock.animals.size())
	DevEdits.revert("mission", "summit")
	_check(not DevEdits.edited("mission", "summit"), "reverted")
	_next("exercise", "turnaround", "edit")


func _edit_exercise() -> void:
	var ex := Game.exercise
	_check(ex != null and ex.status == "editing", "the exercise opens for editing")
	if ex == null:
		_finish()
		return
	ex.evaluate(5.0)
	_check(ex.status == "editing", "nothing is judged while editing")
	_check(Game.research.is_unlocked("ballooning"), "everything is unlocked")
	_s["buildings"] = Game.buildings.size()
	var spot := Vector2i(Game.map.n / 2 + 25, 45)
	Game.map.add_tree(spot)
	_check(DevEdits.save_island("exercise", "turnaround") == "", "the park is saved")
	_next("exercise", "turnaround", "play")


func _play_exercise() -> void:
	var ex := Game.exercise
	_check(ex != null and ex.status == "running", "played, it runs: %s" % (ex.status if ex != null else "none"))
	_check(Game.buildings.size() == int(_s["buildings"]), "on the saved park (%d buildings)" % Game.buildings.size())
	_check(Game.money == int(Exercises.LIST["turnaround"]["money"]), "with its own money ($%d)" % Game.money)
	DevEdits.revert("exercise", "turnaround")
	_check(not DevEdits.edited("exercise", "turnaround"), "reverted")
	_finish()


func _finish() -> void:
	print("DEVEDITTEST %s" % ("PASS" if bool(_s["ok"]) else "FAIL"))
	get_tree().quit()
