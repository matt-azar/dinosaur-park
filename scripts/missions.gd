class_name Missions
extends Node
## Missions (Matt, 2026-12-12: "a new game mode, missions"): short trials
## as the owner or an animal in a nature reserve, each on a fixed island so best times can be
## compared. Chosen on the title (Missions tab): Game.pending_mission is set
## and the scene reloaded; main._take_mission makes the island from "cells"
## and "seed" as a reserve, main._build_mission stocks it and adds this node
## as Game.mission. The player starts on foot and cannot go to the park view
## (`locks_walk`, CameraRig.toggle_walk), the clock runs in game time
## (`elapsed`, the time an animal would also have had), a death fails it
## (Survival.die hands over to `failed`) and reaching the goal wins it. Best
## times are the player's, kept in `PATH` whatever park is played (`best`,
## through `Runs`, which also has the end of a run and the record rule).
## A mission is not saved: the menu's Save refuses and nothing autosaves.
##
## A mission is data (LIST). To add one, add an entry:
##   "title", "brief" (the briefing), "goal" (one line)
##   "kind"            what it is: "summit" (reach the flag on the highest
##                     ground furthest from the start), "stray" (find a
##                     collared animal, dart it and keep it alive until the
##                     rangers come)
##   "herd"           species counts for a mission on a generated island
##   "spare_rounds"   rounds beside the full magazine in the owner’s kit
##   "animal"         the controlled species for "rex" and "pig"
##   "cells", "seed"   the island (fixed, so times compare)
##   "stock"           true: the usual starter animals ("Stock the island")
##   "summit_least"    "summit": the lowest the flag may stand, in meters
##   "reach"           meters from the goal that count as there
##   "start_cell", "goal_cell"  [x, z] cells, in place of the landing and
##                     the goal found on the island (as the developer tools set)
##   "island"          a res:// park save whose ground, map and animals take
##                     the place of the seed's island and the stocking (as an
##                     island edited in the developer tools does)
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
		# Matt's own Summit Run (his Developer-tab edit of 2026-12-12, made
		# the game's on 2026-12-14 so every copy plays it): his start and
		# flag, and his island with the animals where he put them.
		"start_cell": [132, 38], "goal_cell": [44, 146],
		"island": "res://assets/parks/mission_summit.json",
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
	"cull": {
		"title": "Last Patrol",
		"goal": "Clear the island of carnivores and stay alive.",
		"brief": "{carnivores} carnivores roam this island. The clock shows how many remain. The compass and map mark the nearest one.",
		"kind": "cull", "cells": 128, "seed": 8, "spare_rounds": 55,
		"herd": {"deinosuchus": 2, "spinosaurus": 1, "quetzalcoatlus": 2, "deinonychus": 4, "allosaurus": 2, "tyrannosaurus": 1},
	},
	"rex": {
		"title": "The Tables Turn",
		"goal": "Catch the owner before he brings you down.",
		"brief": "You are a Tyrannosaurus. The owner has a rifle and knows where to hide. Look for his ring on the map.",
		"kind": "rex", "cells": 128, "seed": 8, "start_cell": [64, 32], "animal": "tyrannosaurus", "herd": {"thescelosaurus": 3},
	},
	"pig": {
		"title": "A Day in the Reeds",
		"goal": "Survive one full day as a feral pig.",
		"brief": "Thirty-two carnivores share your island. You can swim, but so can Spinosaurus and Deinosuchus.",
		"kind": "pig", "cells": 128, "seed": 8, "start_cell": [62, 24], "animal": "pig", "hunger": Wildlife.OPPORTUNE,
		"herd": {"deinosuchus": 5, "spinosaurus": 4, "deinonychus": 13, "allosaurus": 7, "tyrannosaurus": 3},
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
var control: AnimalControl
var _owner: MissionOwner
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
	_rng.seed = Sim.seed_of("mission", [mission_id])
	if def.has("animal") or def.has("herd"):
		if not edit and not placed and def.has("herd"):
			MissionHerd.populate(spawn, def["herd"], _rng, float(def.get("hunger", 0.0)))
		return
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


func remaining() -> int:
	return MissionHerd.remaining()


## Step each objective on the same tick as its clock.
## The clock counts whole ticks, a fifteenth of a second, which is finer than
## the tenths a time is shown and kept in.
func sim_tick(dt: float) -> void:
	var pl := Game.player
	if pl == null or pl.rig == null or not _entered or status != "running":
		return
	elapsed += dt
	if control != null:
		if not control.alive():
			failed("You died")
		elif _owner != null:
			if _owner.dead:
				_win()
			else:
				_owner.evade(control.body as Dinosaur, dt)
		elif elapsed >= Game.DAY_LENGTH - Sim.TICK * 0.5:   # round to the nearest whole tick
			elapsed = Game.DAY_LENGTH
			_win()
	elif def["kind"] == "cull":
		if remaining() == 0:
			_win()
	elif stray != null:
		_stray_step(dt)
	elif pl.rig.walking() and Vector2(pl.position.x - goal_pos.x, pl.position.z - goal_pos.z).length() <= float(def.get("reach", 4.0)):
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


## Where the mission sends him (`GoalMark`): the flag, a pennant on the
## minimap too (Matt, 2026-12-12), or the stray. The compass points at the
## stray itself with the collar's rough distance, by name once it is down;
## the minimap shows the circle of the collar's last fix, a ring on it once
## near or down, and nothing once it is home.
func marks() -> Array[GoalMark]:
	var out: Array[GoalMark] = []
	if stray != null and is_instance_valid(stray):
		var pos := stray.position
		var green := Color(0.55, 0.95, 0.6)
		var m := GoalMark.at(pos, String(def["name"]), green) if phase == "wait" else GoalMark.at(pos, "Collar", green, collar_text())
		if status != "won":
			if fix_radius > 0.0:
				m.on_map("area", fix_pos, fix_radius)
			else:
				m.on_map("ring", pos)
		out.append(m)
	elif _owner != null:
		out.append(GoalMark.at(_owner.position, "Owner").on_map("ring", _owner.position))
	elif def.get("kind") == "cull" and Game.player != null:
		var nearest: Dinosaur
		var best_d := INF
		for d in Dinosaur.hunters():
			if d.dead:
				continue
			var dist := Game.player.position.distance_squared_to(d.position)
			if dist < best_d:
				best_d = dist
				nearest = d
		if nearest != null:
			out.append(GoalMark.at(nearest.position, "Nearest").on_map("ring", nearest.position))
	elif goal != ParkMap.NO_CELL:
		out.append(GoalMark.at(goal_pos, "Flag", Color(1.0, 0.35, 0.28)).on_map("flag", goal_pos))
	return out


## The collar's distance: rough far off, closer to the truth near.
func collar_text() -> String:
	var d := distance_left()
	if d <= CLOSE:
		return Units.dist(d, false, 5)
	return "about %s" % Units.dist(maxf(float(ROUGH), d), false, ROUGH)


## The line under the clock.
func clock_line() -> String:
	match def.get("kind"):
		"cull":
			return "%d left" % remaining()
		"pig":
			return "%s left" % time_text(maxf(0.0, Game.DAY_LENGTH - elapsed))
		"rex":
			if status == "won":
				return "Caught"
			if _owner == null or not control.alive():
				return ""
			return "Owner %s" % Units.dist(control.body.position.distance_to(_owner.position))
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
	if goal == ParkMap.NO_CELL and stray == null:
		to = Game.map.cell_center(Vector2i.ONE * (Game.map.n / 2)) - rig.target
	if def.has("animal"):
		rig.yaw = atan2(to.x, to.z) + PI
		control = AnimalControl.start(def["animal"], spawn)
		if control == null:
			failed("No room at the starting point")
			return
		if def["kind"] == "rex":
			_owner = MissionOwner.create(spawn, control)
			if _owner == null:
				failed("No room for the owner on this island")
				return
			to = _owner.position - control.body.position
	rig.yaw = atan2(to.x, to.z) + PI
	if control == null:
		rig._set_mode("first")   # AnimalControl chose the animal’s view.
	pl.heading = atan2(to.x, to.z)
	var hud: Hud = get_parent().get("hud") as Hud
	if hud != null:
		hud.show_minimap(true)   # the flag (or the collar's circle) is on it
	if def.has("spare_rounds") and pl.rifle != null:
		pl.rifle.spare = int(def["spare_rounds"])
	if stray != null and pl.rifle != null:
		pl.rifle.darts = int(def.get("darts", 0))
		pl.rifle.darts_max = pl.rifle.darts
	_dialog(String(def["title"]), "%s\n\nGoal: %s\n\nBest time: %s" % [brief_text(def, self), def["goal"], time_text(best(id)) if best(id) > 0.0 else "none yet"],
		[["Begin", _begin]], true)
	if _headless():
		_begin()
	# For pictures: --missionlook begins at once, --missionlook=flag a little short of the flag.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--missionlook"):
			_begin()
			if arg.ends_with("=flag") and goal != ParkMap.NO_CELL:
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
	record = Runs.beats(elapsed, before, true)
	if record:
		set_best(id, elapsed)
		best_time = elapsed
	Runs.announce(true, "%s complete in %s." % [def["title"], time_text(elapsed)])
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
	Runs.announce(false, "Mission failed: %s." % why)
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


## The briefing with the player's own keys ("darts (key 4)" names the darts' key).
static func brief_text(d: Dictionary, mission: Missions = null) -> String:
	var brief := str(d.get("brief", ""))
	if brief.contains("{carnivores}"):
		# The menu has only the definition. On the island, count hand-placed animals too.
		var carnivores := 0
		if mission != null:
			carnivores = mission.remaining()
		else:
			var herd: Dictionary = d.get("herd", {})
			for species: String in herd:
				if Game.SPECIES[species]["diet"] == "carnivore":
					carnivores += int(herd[species])
		brief = brief.replace("{carnivores}", str(carnivores))
	return brief.replace("(key 4)", "(key %s)" % Keys.short("slot_4"))


## The player's best time for a mission in game-seconds, 0 if none (`Runs.read`).
static func best(mission_id: String) -> float:
	return float(Runs.read(_path(), BEST).get(mission_id, 0.0))


## Kept only in a run that keeps the player's records (`Runs.keeps`), or the test's.
static func set_best(mission_id: String, t: float) -> void:
	if not Runs.keeps() and not testing:
		return
	Runs.write(_path(), BEST, {mission_id: t})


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


## Briefing and result: the dialog every mode shares (`UiKit.modal`), over
## a dimmed screen that takes every click.
func _dialog(title: String, text: String, buttons: Array, pause: bool) -> void:
	_close_dialog()
	_layer = UiKit.modal(self, title, text, buttons, pause, true)


func _close_dialog() -> void:
	UiKit.close_modal(_layer)
	_layer = null
