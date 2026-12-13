class_name Exercises
extends Node
## Exercises: standalone scenarios, each a pre-built park with one assignment.
## Chosen in the menu (Exercises tab): Game.pending_exercise is set and the
## scene reloaded; main.gd (_build_exercise) makes the island from "cells"
## and "seed", lays out "layout", sets money, prices, unlocks and genomes, and
## adds this node as Game.exercise, which watches the goal and shows the
## briefing and the result. Its state goes into saves ("exercise").
##
## A scenario is data (LIST). To add one, add an entry:
##   "title", "brief" (the briefing), "goal" (one line), "lesson" (what it teaches)
##   "cells", "seed"                 the island
##   "money", "fee"                  starting money and ticket price
##   "prices": {type: price}         over- or under-priced shops to start with
##   "unlock": [tech ids] or ["all"] park development already done
##   "genome": {species: 0..1}       genomes already decoded
##   "guests": N                     guests already in the park at the start
##   "layout": [steps]               see main._exercise_step (x is relative to
##                                   the island's middle column, z is absolute)
##   "win": [conditions]             all must hold (for "hold" game-seconds)
##   "lose": [conditions]            any one fails the exercise
##   "days": N                       not won by the end of day N: failed
##   "storms": [[day, time of day 0..1, severity, seconds], ...]
## Conditions (see _check):
##   ["profit", $]          yesterday's operating profit at least $
##   ["money", $]           money at least $
##   ["rating", stars, n]   park rating at least `stars` from at least n guests
##   ["contained"]          no living dinosaur loose (and none being carried)
##   ["fences_whole"]       no destroyed fence waiting to be rebuilt
##   ["bus_riders", n]      n guests have ridden the park bus
##   ["day", n]             it is day n or later
##   ["secure", species]    a living one, contained in an enclosure with water and no weak fence
##   ["debt", $]            (lose) money below -$
##   ["deaths", n]          (lose) n guests killed
##   ["loose_time", s]      (lose) a dinosaur has been loose s game-seconds on end
##   ["species_loose", sp]  (lose) one of that species is loose

const LIST := {
	"turnaround": {
		"title": "Red Ink",
		"lesson": "Finances, prices and running costs",
		"brief": "The previous owners built big and priced high. The park has a fine herd, but the ticket costs far more than guests think fair, the stands overcharge, and half the buildings cost more to run than they bring in: two labs and two hatcheries with nothing to hatch, three ranger stations for a herd of herbivores. The bank wants to see a profit before the week is out.",
		"goal": "Make a daily operating profit of $5,000 by the end of day 3.",
		"cells": 128, "seed": 3, "money": 9000, "fee": 630,
		"prices": {"food_stand": 52, "drinks_stand": 28, "souvenir_shop": 90},
		"unlock": ["guest_services", "sanitation", "engineering", "catering"],
		"guests": 12,
		"layout": [
			["kit", "street"],
			["fence", -18, 18, -2, 38], ["pond", -11, 23, 3.5],
			["b", "herbivore_feeder", -6, 33, false],
			["dino", "edmontosaurus", -12, 26, 4], ["dino", "triceratops", -9, 31, 2],
			["fence", 2, 18, 18, 38], ["pond", 13, 23, 3.0], ["dino", "stegosaurus", 9, 27, 2],
			["b", "herbivore_feeder", 8, 32, false],
			["b", "food_stand", 1, 14], ["b", "drinks_stand", -1, 16], ["b", "souvenir_shop", 1, 10],
			["b", "restaurant", 1, 39],
			["b", "fossil_lab", -6, 10, false], ["b", "fossil_lab", -9, 13, false],
			["b", "hatchery", 5, 10, false], ["b", "hatchery", 8, 13, false],
			["b", "ranger_station", -6, 14, false], ["b", "ranger_station", 12, 13, false], ["b", "ranger_station", -13, 14, false],
			["b", "maintenance", -13, 10, false],
		],
		"win": [["profit", 5000]],
		"lose": [["debt", 25000]],
		"days": 3,
	},
	"breakout": {
		"title": "Fence Down",
		"lesson": "Rangers, fences and escapes",
		"brief": "A truck has flattened the side of the predator pen and the raptors are already out, with a hungry Allosaurus behind them. One Ranger Station, two jeeps. Close the gap, bring every animal back in, and keep the guests alive.",
		"goal": "Get every dinosaur back behind a whole fence (and keep it so for 20 seconds) before day 2.",
		"cells": 128, "seed": 5, "money": 26000, "fee": 300,
		"unlock": ["guest_services", "engineering"],
		"guests": 16,
		"layout": [
			["kit", "street"],
			["fence", -18, 18, -2, 38], ["pond", -11, 23, 3.5],
			["b", "herbivore_feeder", -6, 33, false],
			["dino", "edmontosaurus", -12, 26, 4],
			["fence", 2, 18, 18, 38], ["pond", 13, 23, 3.0],
			["b", "carnivore_feeder", 8, 32, false],
			["dino", "deinonychus", 6, 25, 3], ["dino", "allosaurus", 12, 30, 1, 1.0, 0.7],
			["b", "ranger_station", -13, 9, false],
			["b", "food_stand", 1, 14], ["b", "restroom", -2, 14], ["b", "viewing_platform", 1, 30],
			["gap", 2, 23, 31],
		],
		"win": [["contained"], ["fences_whole"]],
		"hold": 20.0,
		"lose": [["deaths", 3]],
		"days": 1,
	},
	"transit": {
		"title": "The Long Walk",
		"lesson": "Roads and the park bus",
		"brief": "The best exhibits are in the north valley, 200 m from the gate: a long, tiring walk there and back, so hardly anyone goes. The road crews and the transit office are ready. Lay a service road, build a Bus Depot and a Bus Stop at each end, and get guests riding.",
		"goal": "40 guests ride the park bus by the end of day 2.",
		"cells": 256, "seed": 7, "money": 32000, "fee": 300,
		"unlock": ["guest_services", "sanitation", "engineering", "transit"],
		"layout": [
			["flat", -14, 8, 14, 24], ["entrance"], ["path", 0, 13, 0, 22], ["path", -6, 22, 6, 22],
			["b", "food_stand", 1, 14], ["b", "drinks_stand", -1, 16], ["b", "restroom", -2, 18], ["b", "picnic_area", 1, 18],
			["flat", -24, 96, 24, 134],
			["path", 0, 100, 0, 130], ["path", -10, 116, 10, 116],
			["fence", -20, 100, -2, 128], ["pond", -12, 106, 3.5], ["b", "herbivore_feeder", -6, 124, false],
			["dino", "edmontosaurus", -14, 110, 3], ["dino", "triceratops", -10, 120, 2], ["dino", "stegosaurus", -16, 122, 2],
			["fence", 2, 100, 20, 128], ["pond", 14, 106, 3.0], ["b", "carnivore_feeder", 10, 123, false],
			["dino", "allosaurus", 12, 112, 1], ["dino", "deinonychus", 8, 118, 3],
			["b", "viewing_platform", -1, 108], ["b", "viewing_platform", 1, 120],
			["b", "food_stand", 1, 101], ["b", "drinks_stand", -1, 103], ["b", "restroom", -2, 112], ["b", "picnic_area", 1, 113],
			["b", "souvenir_shop", 4, 117],
		],
		"win": [["bus_riders", 40]],
		"lose": [["debt", 20000]],
		"days": 2,
	},
	"storm_season": {
		"title": "Storm Season",
		"lesson": "Weather, shelters and maintenance",
		"brief": "The forecasters say four storms in two days, the last three severe. Lightning will chew at the fences and guests caught in the open will go home soaked and cross. There is no shelter in the park and nobody to mend anything.",
		"goal": "Reach day 3 with a rating of 3 stars or more and no dinosaur loose.",
		"cells": 192, "seed": 9, "money": 24000, "fee": 300,
		"unlock": ["guest_services", "sanitation", "engineering", "security"],
		"guests": 20,
		"layout": [
			["kit", "street"],
			["fence", -18, 18, -2, 38], ["pond", -11, 23, 3.5],
			["b", "herbivore_feeder", -6, 33, false],
			["dino", "edmontosaurus", -12, 26, 4], ["dino", "triceratops", -9, 31, 2],
			["fence", 2, 18, 18, 38], ["pond", 13, 23, 3.0],
			["b", "carnivore_feeder", 8, 32, false],
			["dino", "allosaurus", 12, 28, 1], ["dino", "deinonychus", 6, 25, 2],
			["b", "food_stand", 1, 14], ["b", "drinks_stand", -1, 16], ["b", "restroom", -2, 14],
			["b", "viewing_platform", -1, 28], ["b", "viewing_platform", 1, 30], ["b", "picnic_area", 1, 20],
			["b", "ranger_station", -6, 14, false],
		],
		"win": [["day", 3], ["rating", 3.0, 20], ["contained"]],
		"lose": [["deaths", 2], ["loose_time", 150.0]],
		"days": 2,
		"storms": [[1, 0.4, 0.7, 70.0], [1, 0.82, 0.95, 110.0], [2, 0.42, 0.9, 110.0], [2, 0.8, 1.0, 130.0]],
	},
	"five_star": {
		"title": "Critics' Week",
		"lesson": "Guest feedback and the park rating",
		"brief": "A travel guide is sending reviewers for the next three days. The animals are fine, but the guests are not: food at one end, a single restroom, nowhere to sit or drink, and no good view of anything. Build a Guest Services Office, read the Feedback window, fix what it says, and win the guide's four stars.",
		"goal": "Reach a park rating of 4 stars (from at least 30 guests) by the end of day 3.",
		"cells": 192, "seed": 7, "money": 40000, "fee": 360,
		"unlock": ["guest_services", "sanitation", "engineering", "catering", "safari", "exhibits"],
		"guests": 10,
		"layout": [
			["kit", "street"],
			["fence", -18, 18, -2, 38], ["pond", -11, 23, 3.5],
			["b", "herbivore_feeder", -6, 33, false],
			["dino", "edmontosaurus", -12, 26, 4], ["dino", "stegosaurus", -8, 32, 2],
			["fence", 2, 18, 18, 38], ["pond", 13, 23, 3.0],
			["b", "carnivore_feeder", 8, 32, false],
			["dino", "deinonychus", 8, 25, 3],
			["b", "food_stand", 1, 39], ["b", "restroom", -2, 40],
			["b", "ranger_station", -6, 14, false],
		],
		"win": [["rating", 4.0, 30]],
		"lose": [["debt", 20000]],
		"days": 3,
	},
	"apex": {
		"title": "Apex Exhibit",
		"lesson": "High-security fences and big predators",
		"brief": "The Tyrannosaurus genome is ready and the investors want it on show. A tyrant leans through ordinary fence as if it were string, so its enclosure needs high-security fence all around, water, and a livestock feeder, and the egg alone costs $34,000. The budget is tight: plan the pen before you buy anything.",
		"goal": "Keep a Tyrannosaurus on show, contained by high-security fence with water, for a full minute.",
		"cells": 192, "seed": 21, "money": 62000, "fee": 300,
		"unlock": ["guest_services", "engineering", "security"],
		"genome": {"tyrannosaurus": 1.0},
		"guests": 10,
		"layout": [
			["kit", "street"],
			["fence", -18, 18, -2, 38], ["pond", -11, 23, 3.5],
			["b", "herbivore_feeder", -6, 33, false],
			["dino", "edmontosaurus", -12, 26, 4],
			["b", "food_stand", 1, 14], ["b", "drinks_stand", -1, 16], ["b", "restroom", -2, 14],
			["b", "viewing_platform", -1, 28],
			["b", "hatchery", 5, 10, false],
		],
		"win": [["secure", "tyrannosaurus"]],
		"hold": 60.0,
		"lose": [["species_loose", "tyrannosaurus"], ["deaths", 1], ["debt", 10000]],
		"days": 2,
	},
}

## Layouts shared by several exercises: [kit name] -> steps.
const KITS := {
	"street": [["flat", -22, 8, 24, 46], ["entrance"], ["path", 0, 13, 0, 41]],
}

var id := ""
var def: Dictionary = {}
var status := "running"     # running, won, lost
var reason := ""
var hold_t := 0.0
var loose_t := 0.0
var riders := 0
var fired: Array[int] = []  # storms already brought on

var _seen := {}             # visitors counted as bus riders (instance ids, this session)
var _check_t := 0.0
var _layer: CanvasLayer
var _speed_before := 1.0


func _ready() -> void:
	name = "Exercise"
	Sim.register("story", self)


## `edit`: opened from the developer tools (DevEdits) to build on: status
## "editing", no briefing, nothing judged.
func start(exercise_id: String, edit := false) -> void:
	id = exercise_id
	def = DevEdits.def_of("exercise", id)
	if edit:
		status = "editing"
		return
	status = "running"
	Game.post("Exercise: %s. %s" % [def["title"], def["goal"]], "good")
	_show_briefing()


func to_dict() -> Dictionary:
	return {"id": id, "status": status, "reason": reason, "hold": hold_t, "loose": loose_t, "riders": riders, "fired": fired}


func from_dict(d: Dictionary) -> void:
	id = String(d["id"])
	def = DevEdits.def_of("exercise", id)
	status = String(d.get("status", "running"))
	reason = String(d.get("reason", ""))
	hold_t = float(d.get("hold", 0.0))
	loose_t = float(d.get("loose", 0.0))
	riders = int(d.get("riders", 0))
	fired.clear()
	for k: Variant in d.get("fired", []):
		fired.append(int(k))


## On the tick (slot "story"; 2026-12-12, docs/perf/tick-rest.md).
func sim_tick(dt: float) -> void:
	_storms()
	_check_t += dt
	if _check_t >= 1.0:
		evaluate(_check_t)
		_check_t = 0.0


## Brings on the scheduled storms.
func _storms() -> void:
	var list: Array = def.get("storms", [])
	for i in list.size():
		var s: Array = list[i]
		if fired.has(i) or Game.day < int(s[0]) or (Game.day == int(s[0]) and Game.day_time < float(s[1])):
			continue
		fired.append(i)
		if Game.events != null and status == "running":
			Game.events.force_storm(float(s[3]), float(s[2]))


## Checks the goal; `dt` is the game time since the last check.
func evaluate(dt: float) -> void:
	_count_riders()
	var any_loose := false
	for d in Game.dinosaurs:
		if not d.dead and d.loose:
			any_loose = true
	loose_t = loose_t + dt if any_loose else 0.0
	if status != "running":
		return
	var met := true
	for c: Array in def["win"]:
		if not bool(_check(c)[1]):
			met = false
	hold_t = hold_t + dt if met else 0.0
	if met and hold_t >= float(def.get("hold", 0.0)):
		_finish("won", "")
		return
	for c: Array in def.get("lose", []):
		var r := _check(c)
		if bool(r[1]):
			_finish("lost", String(r[0]))
			return
	if Game.day > int(def["days"]):
		_finish("lost", "Time ran out: the end of day %d has passed." % int(def["days"]))


func _count_riders() -> void:
	for v in Game.visitors:
		if v.thoughts.has("bus") and not _seen.has(v.get_instance_id()):
			_seen[v.get_instance_id()] = true
			riders += 1


## [text, true if it holds] for one condition.
func _check(c: Array) -> Array:
	match String(c[0]):
		"profit":
			return ["Daily operating profit of $%s (yesterday: $%s)" % [Hud.thousands(int(c[1])), Hud.thousands(Game.last_profit)], Game.last_profit >= int(c[1]) and Game.day > 1]
		"money":
			return ["Money: $%s of $%s" % [Hud.thousands(Game.money), Hud.thousands(int(c[1]))], Game.money >= int(c[1])]
		"rating":
			var n := Game.feedback.size()
			var stars := "%.1f stars from %d guests" % [Game.rating, n] if n > 0 else "no guests have left yet"
			return ["Rating %.1f stars from at least %d guests (now %s)" % [float(c[1]), int(c[2]), stars], n >= int(c[2]) and Game.rating >= float(c[1])]
		"contained":
			var out := 0
			for d in Game.dinosaurs:
				if not d.dead and (d.loose or d.carried):
					out += 1
			return ["Every dinosaur contained (%s)" % ("all in" if out == 0 else "%d out" % out), out == 0]
		"fences_whole":
			var gaps := Game.map.broken.size()
			return ["No gaps in the fences (%s)" % ("none" if gaps == 0 else "%d sections down" % gaps), gaps == 0]
		"bus_riders":
			return ["Guests who have ridden the bus: %d of %d" % [mini(riders, int(c[1])), int(c[1])], riders >= int(c[1])]
		"day":
			return ["Reach day %d (now day %d)" % [int(c[1]), Game.day], Game.day >= int(c[1])]
		"secure":
			var sp := String(c[1])
			var name := String(Game.SPECIES[sp]["name"])
			var note := "none on show yet"
			var ok := false
			for d in Game.dinosaurs:
				if d.dead or d.species != sp:
					continue
				var r := d.exhibit_region()
				if d.loose or d.carried or r < 0:
					note = "loose!"
				elif Game.map.is_region_weak(r):
					note = "its fence is not all high-security"
				elif not d.has_water():
					note = "no water in its enclosure"
				else:
					note = "secure"
					ok = true
					break
			return ["A %s secure, with water (%s)" % [name, note], ok]
		"debt":
			return ["The park went more than $%s into debt." % Hud.thousands(int(c[1])), Game.money < -int(c[1])]
		"deaths":
			return ["%d guests were killed." % Game.visitor_deaths, Game.visitor_deaths >= int(c[1])]
		"loose_time":
			return ["A dinosaur was loose for over %d seconds." % int(c[1]), loose_t > float(c[1])]
		"species_loose":
			var sp := String(c[1])
			for d in Game.dinosaurs:
				if not d.dead and d.species == sp and d.loose:
					return ["The %s escaped." % Game.SPECIES[sp]["name"], true]
			return ["", false]
	return ["?", false]


# --- Text for the HUD ----------------------------------------------------------

## The line under the status bar.
func goal_line() -> String:
	match status:
		"editing":
			return "Editing %s (Developer tools)" % def["title"]
		"won":
			return "Exercise complete: %s" % def["title"]
		"lost":
			return "Exercise failed: %s" % def["title"]
	var parts: Array[String] = []
	for c: Array in def["win"]:
		var r := _check(c)
		if not bool(r[1]):
			parts.append(String(r[0]))
	var hold := float(def.get("hold", 0.0))
	if parts.is_empty() and hold > 0.0:
		parts.append("Hold on: %d s" % ceili(hold - hold_t))
	return "%s: %s  (day %d of %d)" % [def["title"], ", ".join(parts) if not parts.is_empty() else def["goal"], mini(Game.day, int(def["days"])), int(def["days"])]


## Lines for the Goals window: [text, done].
func progress_lines() -> Array:
	var out: Array = []
	out.append(["Exercise: %s" % def["title"], false])
	out.append([String(def["goal"]), status == "won"])
	match status:
		"won":
			out.append(["Complete! Keep playing, or pick another exercise from the main menu.", true])
		"lost":
			out.append(["Failed: %s Start it again from Exercises in the main menu." % reason, false])
	for c: Array in def["win"]:
		var r := _check(c)
		out.append(["  %s" % r[0], bool(r[1])])
	var hold := float(def.get("hold", 0.0))
	if hold > 0.0:
		out.append(["  ...held for %d of %d seconds" % [mini(int(hold_t), int(hold)), int(hold)], hold_t >= hold])
	out.append(["  Time: day %d of %d" % [mini(Game.day, int(def["days"])), int(def["days"])], false])
	var fails: Array[String] = []
	for c: Array in def.get("lose", []):
		fails.append(_lose_text(c))
	if not fails.is_empty():
		out.append(["  Fails if: %s" % " or ".join(fails), false])
	out.append(["", false])
	out.append([String(def["brief"]), false])
	return out


func _lose_text(c: Array) -> String:
	match String(c[0]):
		"debt":
			return "more than $%s in debt" % Hud.thousands(int(c[1]))
		"deaths":
			return "%d guest%s killed" % [int(c[1]), "" if int(c[1]) == 1 else "s"]
		"loose_time":
			return "a dinosaur loose for %d seconds" % int(c[1])
		"species_loose":
			return "the %s escapes" % Game.SPECIES[String(c[1])]["name"]
	return String(c[0])


# --- Briefing and result -------------------------------------------------------

func _finish(result: String, why: String) -> void:
	status = result
	reason = why
	if result == "won":
		Game.post("Exercise complete: %s!" % def["title"], "good")
		Audio.ui("msg_objective")
	else:
		Game.post("Exercise failed: %s" % why, "alert")
	_show_result()


func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _show_briefing() -> void:
	var lines: Array[String] = [String(def["brief"]), "", "Goal: %s" % str(def["goal"])]
	var fails: Array[String] = []
	for c: Array in def.get("lose", []):
		fails.append(_lose_text(c))
	if not fails.is_empty():
		lines.append("It fails if: %s." % ", ".join(fails))
	lines.append("Progress shows in the Goals window.")
	_dialog("Exercise: %s" % def["title"], "\n".join(lines), [["Begin", _close_dialog]], true)


func _show_result() -> void:
	if status == "won":
		_dialog("Exercise complete", "%s\n\n%s\n\nYou can keep playing this park, or pick another from the main menu." % [def["title"], def["goal"]],
			[["Keep playing", _close_dialog], ["Try another", _open_menu]], false)
	else:
		_dialog("Exercise failed", "%s\n\n%s\n\nGoal: %s" % [def["title"], reason, def["goal"]],
			[["Try again", restart], ["Keep playing", _close_dialog]], false)


## Starts this exercise over.
func restart() -> void:
	if DevEdits.edited("exercise", id):
		DevEdits.start("exercise", id, "play", get_tree())   # on its edited island
		return
	Game.pending_load = {}
	Game.pending_exercise = id
	Loading.reload(get_tree())


func _open_menu() -> void:
	_close_dialog()
	Title.open(get_tree(), "exercises")


func _dialog(title: String, text: String, buttons: Array, pause: bool) -> void:
	_close_dialog()
	if _headless():
		return
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	_layer.scale = Vector2.ONE * Settings.ui_scale
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Hud.make_theme()
	root.size = Vector2(get_viewport().get_visible_rect().size) / Settings.ui_scale
	_layer.add_child(root)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 22)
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
	if pause and Game.speed > 0.0:
		_speed_before = Game.speed
		Game.speed = 0.0


func _close_dialog() -> void:
	if _layer != null:
		_layer.queue_free()
		_layer = null
		if Game.speed == 0.0:
			Game.set_speed(_speed_before)


func dialog_open() -> bool:
	return _layer != null


# --- Tests -----------------------------------------------------------------------

## For --exercisetest: makes the win conditions true the way a player would
## (prices, repairs, buses...) or by setting the numbers they measure.
func test_force_win() -> void:
	for c: Array in def["win"]:
		match String(c[0]):
			"profit":
				Game.last_profit = int(c[1])
				Game.day = maxi(Game.day, 2)
			"money":
				Game.money = int(c[1])
			"rating":
				for i in int(c[2]):
					Game.record_feedback(float(c[1]) / 5.0 + 0.1, {}, [])
			"day":
				Game.day = int(c[1])
			"bus_riders":
				riders = int(c[1])
			"contained", "fences_whole":
				_test_contain()
			"secure":
				_test_secure(String(c[1]))
	Game.map.ensure_regions()
	for d in Game.dinosaurs:
		d._update_loose()


func _test_contain() -> void:
	var map := Game.map
	for e: Vector3i in map.broken.keys():
		map.repair_fence(e)
	map.ensure_regions()
	for d in Game.dinosaurs:
		d._update_loose()
		if not d.dead and d.loose and d.home_cell != ParkMap.NO_CELL:
			d.place_at(d.home_cell)


## A grown one in the first exhibit (with its pond), every fence made high-security.
func _test_secure(sp: String) -> void:
	var map := Game.map
	map.ensure_regions()
	var home := ParkMap.NO_CELL
	for d in Game.dinosaurs:
		if not d.dead and not d.loose:
			home = d.cell()
			break
	map.upgrade_fences(map.all_fence_edges())
	map.ensure_regions()
	BuildTool.spawn_dino(sp, home, 1.0, 1.0)
