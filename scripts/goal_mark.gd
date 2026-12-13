class_name GoalMark
extends RefCounted
## A place the player is pointed to, in every mode (shared mechanics item 14,
## 2026-12-13): a mission's flag or stray (`Missions.marks`), the radio relay
## and the rescue helicopter (`Outpost.marks`), a story goal's person or
## building (`Plot.quest_targets`), and on foot his cabin, lookout, fire and
## pack and where his scent drifts (`SurvivalHud._marks`). Every display
## reads the same mark: the survival compass (`pos`, `label`, `color`, `far`),
## the minimap (`map`, `map_pos`, `radius`; only the marks that ask for it)
## and the Goals window's "Show me" buttons (`label`, `pos`). Each display
## keeps its own look.

var pos := Vector3.ZERO     # where it is: the compass's bearing, where "Show me" looks
var label := ""             # the compass's name for it, or the button's text
var color := Color.WHITE    # the compass's color
var far := ""               # the compass's distance, "" for the true one
## How the minimap draws it: "" not at all, "flag" (a pennant, on the map's
## edge when off it), "area" (a circle `radius` meters round `map_pos`, where
## it is somewhere), "ring" (a ring on `map_pos`, kept on the map's edge),
## "spot" (a dot in `color` on `map_pos`, kept on the map's edge: the radio
## relay and the landed rescue helicopter, Matt, 2026-12-13).
var map := ""
var map_pos := Vector3.ZERO
var radius := 0.0


static func at(where: Vector3, name: String, col := Color.WHITE, distance := "") -> GoalMark:
	var m := GoalMark.new()
	m.pos = where
	m.label = name
	m.color = col
	m.far = distance
	return m


## Shows it on the minimap too (see `map`). Returns itself.
func on_map(how: String, where: Vector3, meters := 0.0) -> GoalMark:
	map = how
	map_pos = where
	radius = meters
	return self


## What the run sends him to: the mission's goal and the reserve's way off
## the island. The compass shows them all, the minimap those with a `map`.
static func goals() -> Array[GoalMark]:
	var out: Array[GoalMark] = []
	if Game.in_mission():
		out.append_array(Game.mission.marks())
	out.append_array(Outpost.marks())
	return out
