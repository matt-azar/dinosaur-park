class_name FencePart
extends RefCounted
## One fence section the player has clicked on (`Game.select` takes it). It
## knows the fence as a whole: the line it belongs to (`run`) and the area on
## each side, so the inspector can say whether it closes off an exhibit,
## which, how sound the exhibit's fence is, and upgrade it all at once.

var edge: Vector3i
var _carried: Array[int] = []
var _carried_at := -1


func _init(e: Vector3i) -> void:
	edge = e


## Still a fence (standing or waiting to be rebuilt)?
func exists() -> bool:
	return Game.map.has_fence(edge)


func standing() -> bool:
	return Game.map.edge_hp(edge) > 0.0


func kind() -> int:
	var map := Game.map
	return map.edge_kind(edge) if standing() else int(map.broken.get(edge, ParkMap.FENCE_BASIC))


func health() -> float:
	return Game.map.edge_hp(edge) / Game.map.edge_max_hp(edge) if standing() else 0.0


## Every section joined to this one end to end.
func run() -> Array[Vector3i]:
	return Game.map.fence_run(edge)


## The regions either side (-1 for water, a building or the map edge).
func sides() -> Array[int]:
	var map := Game.map
	var cs := map.edge_cells(edge)
	return [map.region_of(cs[0]), map.region_of(cs[1])]


## The distinct exhibits this section closes off (0, 1, or 2 if it divides two).
## A section with no ground on one side or on either (it stands in water, or a
## building sits across it) belongs to the exhibits whose fence it carries
## on: `ParkMap.region_fence` follows the line through water and past
## buildings, and this must agree with it.
func exhibits() -> Array[int]:
	var out: Array[int] = []
	if not standing():
		return out
	var map := Game.map
	var s := sides()
	if s[0] >= 0 and s[1] >= 0:
		if s[0] != s[1]:
			for r in s:
				if map.is_exhibit(r) and not out.has(r):
					out.append(r)
		return out
	if _carried_at != map.graph_version:
		_carried_at = map.graph_version
		_carried.clear()
		# The exhibits anywhere along this line of fence whose fence takes it in.
		var near := {}
		for e in map.fence_run(edge):
			for c in map.edge_cells(e):
				var r := map.region_of(c)
				if r >= 0 and not near.has(r) and map.is_exhibit(r):
					near[r] = true
		for r: int in near:
			if map.region_fence(r).has(edge):
				_carried.append(r)
	return _carried.duplicate()


## Whether the section has ground an animal could stand on at both sides.
func on_ground() -> bool:
	var s := sides()
	return s[0] >= 0 and s[1] >= 0


## {sections, high, damaged, destroyed, to_upgrade, cost} for a set of sections.
static func survey(edges: Array[Vector3i]) -> Dictionary:
	var map := Game.map
	var out := {"sections": edges.size(), "high": 0, "damaged": 0, "destroyed": 0, "to_upgrade": [] as Array[Vector3i], "cost": 0}
	for e in edges:
		if map.edge_hp(e) <= 0.0:
			out["destroyed"] += 1
		elif map.damaged.has(e):
			out["damaged"] += 1
		if map.needs_upgrade(e):
			(out["to_upgrade"] as Array[Vector3i]).append(e)
		else:
			out["high"] += 1
	out["cost"] = (out["to_upgrade"] as Array[Vector3i]).size() * BuildTool.upgrade_cost()
	return out


## Upgrades the given sections that are still ordinary, if the park can pay.
## Sections already high-security cost nothing.
static func upgrade(edges: Array[Vector3i]) -> bool:
	var s := survey(edges)
	var todo: Array[Vector3i] = s["to_upgrade"]
	if todo.is_empty():
		return false
	if not Game.spend(int(s["cost"])):
		return false
	Game.map.upgrade_fences(todo)
	Game.post("Upgraded %d fence section%s to high-security for $%s." % [todo.size(), "" if todo.size() == 1 else "s", Hud.thousands(int(s["cost"]))], "good")
	return true
