class_name Missions
extends Node
## Missions (Matt, 2026-12-12: "a new game mode, missions"): short trials on
## foot in a nature reserve, each on a fixed island so best times can be
## compared. Chosen on the title (Missions tab): Game.pending_mission is set
## and the scene reloaded; main._take_mission makes the island from "cells"
## and "seed" as a reserve, main._build_mission stocks it and adds this node
## as Game.mission. The player starts on foot and cannot go to the park view
## (`locks_walk`, CameraRig.toggle_walk), the clock runs in game time
## (`elapsed`, the time an animal would also have had), a death fails it
## (Survival.die hands over to `failed`) and reaching the goal wins it. Best
## times are the player's, kept in `PATH` whatever park is played (`best`).
## A mission is not saved: the menu's Save refuses and nothing autosaves.
##
## A mission is data (LIST). To add one, add an entry:
##   "title", "brief" (the briefing), "goal" (one line)
##   "kind"            what it is: "summit" (reach the flag on the highest
##                     ground furthest from the start)
##   "cells", "seed"   the island (fixed, so times compare)
##   "stock"           true: the usual starter animals ("Stock the island")
##   "summit_least"    "summit": the lowest the flag may stand, in meters
##   "reach"           meters from the goal that count as there
## The figures and the wording are ours.

const LIST := {
	"summit": {
		"title": "Summit Run",
		"goal": "Reach the flag on the far mountain top without dying.",
		"brief": "A flag stands on the highest ground at the far end of the island. Get to it on foot. The island is stocked as usual, so hunters are about and herds will give you away. You have your rifle, your axe and a full canteen. Your time runs from the first step.",
		"kind": "summit",
		"cells": 192, "seed": 24,
		"stock": true,
		"summit_least": 30.0,
		"reach": 4.0,
	},
}

const PATH := "user://missions.cfg"
const TEST_PATH := "user://missions_test.cfg"

var id := ""
var def: Dictionary = {}
var status := "ready"           # ready (briefing up), running, won, failed
var reason := ""                # why it failed
var elapsed := 0.0              # game-seconds since the start
var spawn := ParkMap.NO_CELL    # where he starts
var goal := ParkMap.NO_CELL     # the flag's cell
var goal_pos := Vector3.ZERO    # the foot of the flag
var record := false             # this run set a new best
var best_time := 0.0            # the best before this run (and this one once it beats it)
var flag: MissionFlag = null

## Set by --missiontest: best times go to TEST_PATH.
static var testing := false

var _layer: CanvasLayer
var _entered := false


func _ready() -> void:
	name = "Mission"


## Sets the mission up on the island main has made: start, goal, flag, animals.
func setup(mission_id: String, start_cell: Vector2i) -> void:
	id = mission_id
	def = LIST[id]
	spawn = Game.map.nearest_walkable(start_cell, 12)
	best_time = best(id)
	match String(def["kind"]):
		"summit":
			goal = find_summit(spawn, float(def.get("summit_least", 30.0)))
	goal_pos = Game.map.cell_center(goal)
	goal_pos.y = Game.map.ground_y(goal_pos.x, goal_pos.z)
	flag = MissionFlag.new()
	add_child(flag)
	flag.top_level = true
	flag.global_position = goal_pos
	# Nothing grows through the flag.
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			Game.map.remove_tree(goal + Vector2i(dx, dz))
	if def.get("stock", false) and Game.wildlife != null:
		Game.wildlife.stock_island(Wildlife.STOCK_GOATS, Wildlife.STOCK_PIGS, [spawn, goal])


## The top of the highest ground furthest from `from` on the same land: of the
## peaks (highest within 6 cells) at least `least` meters up, the furthest.
## The highest peak if none is that high.
static func find_summit(from: Vector2i, least: float) -> Vector2i:
	var map := Game.map
	var n := map.n
	var land := map.region_of(from)
	var h := PackedFloat32Array()
	h.resize(n * n)
	var top := -INF
	for z in n:
		for x in n:
			var p := map.cell_center(Vector2i(x, z))
			var y := map.ground_y(p.x, p.z)
			h[z * n + x] = y
			top = maxf(top, y)
	var floor_h := minf(least, top * 0.8)
	var best := ParkMap.NO_CELL
	var best_d := -1.0
	const R := 6
	for z in range(R, n - R):
		for x in range(R, n - R):
			var y := h[z * n + x]
			if y < floor_h:
				continue
			var c := Vector2i(x, z)
			if not map.is_walkable(c) or map.region_of(c) != land:
				continue
			var peak := true
			for dz in range(-R, R + 1):
				for dx in range(-R, R + 1):
					if h[(z + dz) * n + x + dx] > y:
						peak = false
						break
				if not peak:
					break
			if not peak:
				continue
			var d := c.distance_to(from)
			if d > best_d:
				best_d = d
				best = c
	return best if best != ParkMap.NO_CELL else from


## True while he must stay on foot.
func locks_walk() -> bool:
	return status in ["ready", "running"]


func _process(delta: float) -> void:
	var pl := Game.player
	if pl == null or pl.rig == null:
		return
	if not _entered:
		_entered = true
		_enter()
		return
	# Back on foot if anything took him to the park view.
	if locks_walk() and not pl.rig.walking():
		pl.rig._set_mode("first" if Settings.walk_view == "first" else "third")
	if status != "running":
		return
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	elapsed += dt
	if pl.rig.walking() and Vector2(pl.position.x - goal_pos.x, pl.position.z - goal_pos.z).length() <= float(def.get("reach", 4.0)):
		_win()


## Puts him on foot at the start, looking toward the flag, and shows the briefing.
func _enter() -> void:
	var pl := Game.player
	var rig := pl.rig
	rig.follow = null
	rig.target = Game.map.cell_center(spawn)
	var to := goal_pos - rig.target
	rig.yaw = atan2(to.x, to.z) + PI
	rig._set_mode("first" if Settings.walk_view == "first" else "third")
	pl.heading = atan2(to.x, to.z)
	var hud: Hud = get_parent().get("hud") as Hud
	if hud != null:
		hud.show_minimap(true)   # the flag is on it
	_dialog(String(def["title"]), "%s\n\nGoal: %s\n\nBest time: %s" % [def["brief"], def["goal"], time_text(best(id)) if best(id) > 0.0 else "none yet"],
		[["Begin", _begin]], true)
	if _headless():
		_begin()
	# For pictures: --missionlook begins at once, --missionlook=flag a little short of the flag.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--missionlook"):
			_begin()
			if arg.ends_with("=flag"):
				var back := (Game.map.cell_center(spawn) - goal_pos)
				back.y = 0.0
				pl.position = goal_pos + back.normalized() * 7.0
				rig._set_mode("first")
				rig._walk_pitch = 0.75
				pl.position.y = Game.map.ground_y(pl.position.x, pl.position.z)
				elapsed = 247.3


func _begin() -> void:
	_close_dialog()
	status = "running"
	elapsed = 0.0
	Game.post("%s: %s" % [def["title"], def["goal"]], "good")


func _win() -> void:
	status = "won"
	var before := best(id)
	record = before <= 0.0 or elapsed < before
	if record:
		set_best(id, elapsed)
		best_time = elapsed
	Audio.ui("msg_objective")
	Game.post("%s complete in %s." % [def["title"], time_text(elapsed)], "good")
	var line := "Your time: %s" % time_text(elapsed)
	if record:
		line += "\nA new best time." if before > 0.0 else "\nYour first best time."
	else:
		line += "\nBest time: %s" % time_text(before)
	_dialog("Mission complete", "%s\n\n%s" % [def["title"], line],
		[["Try again", restart], ["Missions", _open_menu], ["Main menu", _to_title]], true)


## Survival.die calls this instead of sending him back to the park view.
func failed(why: String) -> void:
	if status != "running" and status != "ready":
		return
	status = "failed"
	reason = why
	Game.post("Mission failed: %s." % why, "alert")
	_dialog("Mission failed", "%s\n\n%s after %s." % [def["title"], why, time_text(elapsed)],
		[["Try again", restart], ["Missions", _open_menu], ["Main menu", _to_title]], true)


## Starts this mission over.
func restart() -> void:
	_close_dialog()
	Game.pending_load = {}
	Game.pending_mission = id
	Loading.reload(get_tree())


func _open_menu() -> void:
	_close_dialog()
	Title.open(get_tree(), "missions")


func _to_title() -> void:
	_close_dialog()
	Title.open(get_tree())


## Metres to the flag, level.
func distance_left() -> float:
	var pl := Game.player
	if pl == null:
		return 0.0
	return Vector2(pl.position.x - goal_pos.x, pl.position.z - goal_pos.z).length()


# --- Best times ------------------------------------------------------------------

static func _path() -> String:
	return TEST_PATH if testing else PATH


## The best time for a mission in game-seconds, 0 if none.
static func best(mission_id: String) -> float:
	var cfg := ConfigFile.new()
	if cfg.load(_path()) != OK:
		return 0.0
	return float(cfg.get_value("best", mission_id, 0.0))


static func set_best(mission_id: String, t: float) -> void:
	if DisplayServer.get_name() == "headless" and not testing:
		return
	var cfg := ConfigFile.new()
	cfg.load(_path())
	cfg.set_value("best", mission_id, t)
	cfg.save(_path())


## 4:07.3, or 1:02:07 past an hour.
static func time_text(t: float) -> String:
	var tenths := int(t * 10.0)
	var s := (tenths / 10) % 60
	var m := (tenths / 600) % 60
	var hr := tenths / 36000
	if hr > 0:
		return "%d:%02d:%02d" % [hr, m, s]
	return "%d:%02d.%d" % [m, s, tenths % 10]


# --- Dialogs ---------------------------------------------------------------------

func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


func dialog_open() -> bool:
	return _layer != null


func _dialog(title: String, text: String, buttons: Array, pause: bool) -> void:
	_close_dialog()
	if _headless():
		return
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	_layer.scale = Vector2.ONE * Settings.ui_scale
	var root := Control.new()
	root.theme = Hud.make_theme()
	root.size = Vector2(get_viewport().get_visible_rect().size) / Settings.ui_scale
	_layer.add_child(root)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", Hud.ACCENT)
	col.add_child(t)
	var body := Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(520, 0)
	col.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	for b: Array in buttons:
		var btn := Button.new()
		btn.text = b[0]
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(b[1])
		row.add_child(btn)
	if pause:
		Game.speed = 0.0


func _close_dialog() -> void:
	if _layer != null:
		_layer.queue_free()
		_layer = null
		if Game.speed == 0.0:
			Game.set_speed(1.0)
