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
##                     ground furthest from the start), "stray" (find a
##                     collared animal, dart it and keep it alive until the
##                     rangers come)
##   "cells", "seed"   the island (fixed, so times compare)
##   "stock"           true: the usual starter animals ("Stock the island")
##   "summit_least"    "summit": the lowest the flag may stand, in meters
##   "reach"           meters from the goal that count as there
##   "stray"           "stray": its species and name, "stray_from" and
##                     "stray_to" how far from the start it is set down
##                     (meters, by fresh water), "darts" how many he has,
##                     "rangers" game-seconds from the dart taking hold to
##                     the rangers' coming
## The figures and the wording are ours.

const LIST := {
	"summit": {
		"title": "Summit Run",
		"goal": "Reach the flag on the far mountaintop without dying.",
		"brief": "A flag stands on a mountaintop on the other side of the island. You have a rifle, an axe, and a full canteen.",
		"kind": "summit",
		"cells": 192, "seed": 24,
		"stock": true,
		"summit_least": 30.0,
		"reach": 4.0,
	},
	# Matt, 2026-12-12 ("Do 1."): track a collared Quetzalcoatlus, dart it,
	# hold out till the rangers come. The island, figures and name are ours.
	"stray": {
		"title": "Bring Home the Stray",
		"goal": "Find the stray by its collar, dart it, and keep it alive until the rangers come.",
		"brief": "Jessica, a hand-reared Quetzalcoatlus from your park, has strayed onto the reserve island. Her collar gives a bearing and a rough distance. You have four tranquilizer darts (key 4), your rifle, an axe, and a full canteen. Once she is down, the rangers need two minutes to reach her. Carnivores will go for an animal that is asleep.",
		"kind": "stray",
		"cells": 192, "seed": 24,
		"stock": true,
		"stray": "quetzalcoatlus", "name": "Jessica",
		"stray_from": 170.0, "stray_to": 260.0,
		"darts": 4,
		"rangers": 120.0,
	},
}

## "stray": the collar's signal. Further than CLOSE meters it gives the
## bearing and a distance to the nearest ROUGH meters, and the map shows a
## circle it is somewhere in (SPREAD of the distance across, at least
## SPREAD_LEAST, at most SPREAD_MOST meters), placed afresh every PING
## game-seconds. The figures are ours.
const CLOSE := 60.0
const ROUGH := 50
const SPREAD := 0.3
const SPREAD_LEAST := 12.0
const SPREAD_MOST := 90.0
const PING := 6.0

const PATH := "user://missions.cfg"
const TEST_PATH := "user://missions_test.cfg"
## The section best times are kept in. "best" held the times from before
## slopes slowed him and trees and rocks stood in his way (2026-12-12): those
## no longer compare, so they are left there and not read.
const BEST := "best2"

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
## "stray": the animal, what he is doing ("find": track and dart it, "wait":
## it is down and the rangers are coming), the rangers' time left and the
## collar's last fix (where the map's circle is and how wide).
var stray: Dinosaur = null
var phase := "find"
var rangers_left := 0.0
var fix_pos := Vector3.ZERO
var fix_radius := 0.0
var _fix_t := 0.0
var _rng := RandomNumberGenerator.new()

## Set by --missiontest: best times go to TEST_PATH.
static var testing := false

var _layer: CanvasLayer
var _entered := false


func _ready() -> void:
	name = "Mission"
	Sim.register("story", self)   # the clock and the stray step on the simulation's tick (`sim_tick`)


## Sets the mission up on the island main has made: start, goal, flag, animals.
## `edit`: opened from the developer tools (DevEdits) to work on the island:
## status "editing", the park view allowed, no clock, no animals let out, the
## flag standing at the goal (for "stray", where the stray would be).
## "start_cell" and "goal_cell" ([x, z] cells, set on the island) take the place of the
## landing and of the goal it would find.
## `placed`: the island brought its own animals (placed by hand), so it is
## not stocked.
func setup(mission_id: String, start_cell: Vector2i, edit := false, placed := false) -> void:
	id = mission_id
	def = DevEdits.def_of("mission", id)
	if edit:
		status = "editing"
	spawn = Game.map.nearest_walkable(_cell_of(def.get("start_cell"), start_cell), 12)
	best_time = best(id)
	_rng.seed = hash(mission_id)
	if String(def["kind"]) == "stray" and not edit:
		_setup_stray(placed)
		return
	goal = _cell_of(def.get("goal_cell"), ParkMap.NO_CELL)
	if goal == ParkMap.NO_CELL:
		match String(def["kind"]):
			"summit":
				goal = find_summit(spawn, float(def.get("summit_least", 30.0)))
			"stray":
				goal = find_stray_spot(spawn, float(def["stray_from"]), float(def["stray_to"]))
	place_flag(goal)
	if edit or placed:
		return
	if def.get("stock", false) and Game.wildlife != null:
		Game.wildlife.stock_island(Wildlife.STOCK_GOATS, Wildlife.STOCK_PIGS, [spawn, goal])


static func _cell_of(v: Variant, fallback: Vector2i) -> Vector2i:
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(int(v[0]), int(v[1]))
	return fallback


## Stands the flag at `cell` (moving it if it stands already).
func place_flag(cell: Vector2i) -> void:
	goal = cell
	goal_pos = Game.map.cell_center(goal)
	goal_pos.y = Game.map.ground_y(goal_pos.x, goal_pos.z)
	if flag == null:
		flag = MissionFlag.new()
		add_child(flag)
		flag.top_level = true
	flag.global_position = goal_pos
	# Nothing grows through the flag.
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			Game.map.remove_tree(goal + Vector2i(dx, dz))


## "stray": the island stocked, then the stray set down by fresh water
## between stray_from and stray_to meters from the start, fed and alone.
func _setup_stray(placed := false) -> void:
	var at := _cell_of(def.get("goal_cell"), ParkMap.NO_CELL)
	if at == ParkMap.NO_CELL:
		at = find_stray_spot(spawn, float(def["stray_from"]), float(def["stray_to"]))
	if def.get("stock", false) and Game.wildlife != null and not placed:
		Game.wildlife.stock_island(Wildlife.STOCK_GOATS, Wildlife.STOCK_PIGS, [spawn, at])
	stray = Game.wildlife.release(String(def["stray"]), at, 0) if Game.wildlife != null else BuildTool.spawn_dino(String(def["stray"]), at)
	stray.rename(String(def["name"]))
	stray.hunger = 0.05
	stray.thirst = 0.05
	_fix()


## A cell beside fresh water on the start's land, from `least` to `most`
## meters from it, as near the middle of that span as there is one; the same
## for the same island.
static func find_stray_spot(from: Vector2i, least: float, most: float) -> Vector2i:
	var map := Game.map
	var land := map.region_of(from)
	var mid := (least + most) * 0.5
	var best := ParkMap.NO_CELL
	var best_s := INF
	for i in map.drink_shore(land):
		var c := Vector2i(i % map.n, i / map.n)
		var d := Vector2(c).distance_to(Vector2(from)) * Game.CELL
		if d < least or d > most or not map.is_walkable(c):
			continue
		var s := absf(d - mid)
		if s < best_s:
			best_s = s
			best = c
	if best != ParkMap.NO_CELL:
		return best
	# No fresh water in that span: open ground toward the island's middle.
	var to := (Vector2(map.n, map.n) * 0.5 - Vector2(from)).normalized()
	var c := map.nearest_walkable(from + Vector2i((to * mid / Game.CELL).round()), 20)
	return c if c != ParkMap.NO_CELL else from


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


func _process(_delta: float) -> void:
	var pl := Game.player
	if pl == null or pl.rig == null:
		return
	if not _entered:
		_entered = true
		if status == "editing":
			_enter_editing()
		else:
			_enter()
		return
	# Back on foot if anything took him to the park view.
	if locks_walk() and not pl.rig.walking():
		pl.rig._set_mode("first" if Settings.walk_view == "first" else "third")


## The simulation's tick (2026-12-13, it was every frame): the mission's
## clock, the stray's collar and rangers, and whether he has reached the flag.
## The clock counts whole ticks, a fifteenth of a second, which is finer than
## the tenths a time is shown and kept in.
func sim_tick(dt: float) -> void:
	var pl := Game.player
	if pl == null or pl.rig == null or not _entered or status != "running":
		return
	elapsed += dt
	if stray != null:
		_stray_step(dt)
		return
	if pl.rig.walking() and Vector2(pl.position.x - goal_pos.x, pl.position.z - goal_pos.z).length() <= float(def.get("reach", 4.0)):
		_win()


## "stray": the collar, the dart taking hold, the rangers' wait, a death.
func _stray_step(dt: float) -> void:
	if not is_instance_valid(stray) or stray.dead:
		var why := "unknown" if not is_instance_valid(stray) else stray.cause_of_death
		failed("You shot %s" % def["name"] if why == "shot by you" else "%s is dead (%s)" % [def["name"], why])
		return
	_fix_t -= dt
	if _fix_t <= 0.0:
		_fix()
	var down := stray.darted and stray.state == Dinosaur.State.SLEEP
	if phase == "find" and down:
		phase = "wait"
		rangers_left = float(def["rangers"])
		Game.post("%s is down. The rangers are on their way. Keep her safe." % def["name"], "good")
	elif phase == "wait" and not down:
		phase = "find"
		Game.post("%s woke up. Dart her again." % def["name"], "warn")
	elif phase == "wait":
		rangers_left -= dt
		if rangers_left <= 0.0:
			rangers_left = 0.0
			# Taken home: off the island.
			stray.carried = true
			stray.visible = false
			_win()


## A new fix from the collar: where the map's circle goes and how wide it is.
func _fix() -> void:
	_fix_t = PING
	if stray == null or not is_instance_valid(stray):
		return
	var d := distance_left()
	if d <= CLOSE or phase == "wait":
		fix_pos = stray.position
		fix_radius = 0.0
		return
	fix_radius = clampf(d * SPREAD * 0.5, SPREAD_LEAST, SPREAD_MOST)
	var off := Vector2.from_angle(_rng.randf() * TAU) * fix_radius * sqrt(_rng.randf()) * 0.8
	fix_pos = stray.position + Vector3(off.x, 0, off.y)


## What the compass marks for the mission: [position, name, color, distance text].
func marks() -> Array:
	if stray != null and is_instance_valid(stray):
		var pos := stray.position
		if phase == "wait":
			return [[pos, String(def["name"]), Color(0.55, 0.95, 0.6)]]
		return [[pos, "Collar", Color(0.55, 0.95, 0.6), collar_text()]]
	if goal != ParkMap.NO_CELL:
		return [[goal_pos, "Flag", Color(1.0, 0.35, 0.28)]]
	return []


## The collar's distance: rough far off, closer to the truth near.
func collar_text() -> String:
	var d := distance_left()
	if d <= CLOSE:
		return Units.dist(d, false, 5)
	return "about %s" % Units.dist(maxf(float(ROUGH), d), false, ROUGH)


## The line under the clock.
func clock_line() -> String:
	if stray != null:
		if status == "won":
			return "%s is home" % def["name"]
		if phase == "wait":
			return "Rangers in %s" % time_text(rangers_left).trim_suffix(".0")
		return "Collar %s" % collar_text()
	return "%s to the flag" % Units.dist(distance_left())


## Puts him on foot at the start, looking toward the flag, and shows the briefing.
func _enter() -> void:
	var pl := Game.player
	var rig := pl.rig
	rig.follow = null
	rig.target = Game.map.cell_center(spawn)
	var to := (stray.position if stray != null else goal_pos) - rig.target
	rig.yaw = atan2(to.x, to.z) + PI
	rig._set_mode("first")   # a mission starts in his own view (Matt, 2026-12-12); V still switches
	pl.heading = atan2(to.x, to.z)
	var hud: Hud = get_parent().get("hud") as Hud
	if hud != null:
		hud.show_minimap(true)   # the flag (or the collar's circle) is on it
	if stray != null and pl.rifle != null:
		pl.rifle.darts = int(def.get("darts", 0))
		pl.rifle.darts_max = pl.rifle.darts
	_dialog(String(def["title"]), "%s\n\nGoal: %s\n\nBest time: %s" % [brief_text(def), def["goal"], time_text(best(id)) if best(id) > 0.0 else "none yet"],
		[["Begin", _begin]], true)
	if _headless():
		_begin()
	# For pictures: --missionlook begins at once, --missionlook=flag a little short of the flag.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--missionlook"):
			_begin()
			if arg.ends_with("=flag") and stray == null:
				var back := (Game.map.cell_center(spawn) - goal_pos)
				back.y = 0.0
				pl.position = goal_pos + back.normalized() * 7.0
				rig._set_mode("first")
				rig._walk_pitch = 0.75
				pl.position.y = Game.map.ground_y(pl.position.x, pl.position.z)
				elapsed = 247.3


## Developer tools: the park view over the start, the flag in sight.
func _enter_editing() -> void:
	var rig := Game.player.rig
	rig.follow = null
	rig.target = Game.map.cell_center(spawn)
	var hud: Hud = get_parent().get("hud") as Hud
	if hud != null:
		hud.show_minimap(true)
	Game.set_speed(0.0)   # animals stay where they are put until he lets time run
	Game.post("Editing %s. The bar at the top saves the island and sets the start and the goal." % def["title"], "good")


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
	DevEdits.pending = {}
	Loading.reload(get_tree())


func _open_menu() -> void:
	_close_dialog()
	Title.open(get_tree(), "missions")


func _to_title() -> void:
	_close_dialog()
	Title.open(get_tree())


## Meters to the flag (or the stray), level.
func distance_left() -> float:
	var pl := Game.player
	if pl == null:
		return 0.0
	var to := stray.position if stray != null and is_instance_valid(stray) else goal_pos
	return Vector2(pl.position.x - to.x, pl.position.z - to.z).length()


# --- Best times ------------------------------------------------------------------

static func _path() -> String:
	return TEST_PATH if testing else PATH


## The best time for a mission in game-seconds, 0 if none.
## The briefing with the player's own keys ("darts (key 4)" names the darts' key).
static func brief_text(d: Dictionary) -> String:
	return str(d.get("brief", "")).replace("(key 4)", "(key %s)" % Keys.short("slot_4"))


static func best(mission_id: String) -> float:
	var cfg := ConfigFile.new()
	if cfg.load(_path()) != OK:
		return 0.0
	return float(cfg.get_value(BEST, mission_id, 0.0))


static func set_best(mission_id: String, t: float) -> void:
	if DisplayServer.get_name() == "headless" and not testing:
		return
	var cfg := ConfigFile.new()
	cfg.load(_path())
	cfg.set_value(BEST, mission_id, t)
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
