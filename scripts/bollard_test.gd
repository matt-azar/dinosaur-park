class_name BollardTest
extends Node
## --demo --speed=4 --bollardtest: "employees only" bollards (Matt, 2026-12-12).
##
##  - A spur of path off the park's network, with bollards across it near
##    where it leaves: guests' graph stops at the bollards, staff's goes on.
##  - A guest cannot plan a walk past them, a member of staff can.
##  - Bollards only go on plain path, are saved, drawn two posts a cell, and
##    taking up the path takes them too.
##  - With the park running, no guest steps onto a bollard or beyond it.

var main: Node
var _frame := 0
var s := {}
var failures: Array[String] = []
const SPUR := 12


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("BOLLARD %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


## A path cell the guests reach with room beside it for a straight spur.
func _find_spur() -> Array:
	var map := Game.map
	var reach := map._visitor_reachable()
	for id: int in reach:
		var p := map.cell_of(id)
		for d in ParkMap.DIRS4:
			var side := Vector2i(d.y, d.x)
			var ok := true
			for k in range(1, SPUR + 2):
				var c := p + d * k
				if not map.can_place_path(c) or map.path[map.idx_v(c)] == 1 \
						or map.is_staff_cell(c + side) or map.is_staff_cell(c - side) or map.building_at(c + side) != null or map.building_at(c - side) != null:
					ok = false
					break
			if ok:
				return [p, d]
	return []


func _guests_past() -> int:
	var map := Game.map
	var spur: Array = s["spur"]
	var out := 0
	for v: Visitor in Game.visitors:
		if not is_instance_valid(v) or v.hidden:
			continue
		var c := map.world_to_cell(v.position)
		if spur.has(c):
			out += 1
	return out


func _process(_delta: float) -> void:
	_frame += 1
	var map := Game.map
	if _frame == 20:
		var found := _find_spur()
		_check(not found.is_empty(), "room for a spur of path off the guests' paths")
		if found.is_empty():
			_finish()
			return
		var p: Vector2i = found[0]
		var d: Vector2i = found[1]
		var cells: Array[Vector2i] = []
		for k in range(1, SPUR + 1):
			cells.append(p + d * k)
		map.add_paths(cells)
		s["p"] = p
		s["cells"] = cells
		s["spur"] = cells.slice(1)   # the bollard cell and all beyond it
		var end: Vector2i = cells[-1]
		var reach := map._visitor_reachable()
		_check(reach.has(map.idx_v(end)), "before the bollards guests can reach the spur's end")
		# A single stop on the spur, with the walk just at the limit.
		var bus := BusLines.new()
		var stop := Building.new()
		stop.origin = end
		bus._trips[stop] = {}
		var walk := [[stop, SPUR + 1]]
		_check(bus._stops_near(p, map.visitor_graph, SPUR + 1, true) == walk, "the stop is within walking distance")
		_check(bus._stops_near(p, map.visitor_graph, SPUR, true).is_empty(), "the walk counts both ends")
		_check(bus._stops_near(end, map.visitor_graph, 0, false) == [[stop, 0]], "no walk at the stop itself")
		var b: Vector2i = cells[1]
		s["b"] = b
		_check(not map.can_place_bollard(p + Vector2i(d.y, d.x) * 3) and not map.can_place_bollard(map.entrance_cell), "no bollards off the path or on the gate")
		var money := Game.money
		_check(map.add_bollard(b) and map.has_bollard(b), "a bollard goes up")
		_check(Game.money == money, "the map itself charges nothing (the tool does)")
		_check(not map.add_bollard(b), "only one to a cell")
		_check(not map.is_visitor_cell(b) and map.is_staff_cell(b), "a guest can't stand there, staff can")
		_check(not map.visitor_graph.has_point(map.idx_v(b)) and map.staff_graph.has_point(map.idx_v(b)), "the graphs follow")
		reach = map._visitor_reachable()
		_check(not reach.has(map.idx_v(end)) and reach.has(map.idx_v(p)), "guests can no longer reach the spur's end")
		_check(bus._stops_near(p, map.visitor_graph, SPUR + 1, true).is_empty(), "a bollard invalidates the cached walk")
		_check(bus._stops_near(p, map.staff_graph, SPUR + 1, true) == walk, "staff and guests have separate stop searches")
		var staff_way := map.staff_graph.get_id_path(map.idx_v(p), map.idx_v(end))
		_check(staff_way.size() == SPUR + 1, "staff still have the way through (%d cells)" % staff_way.size())
		var guest := Visitor.new()
		guest.position = map.cell_center(p)
		_check(not guest._walk_route(end), "a guest can't plan a walk past the bollard")
		guest.free()
		var walkers: Array[StaffWalker] = []
		for w: StaffWalker in Game.staff.walkers():
			if not w.off_path:
				walkers.append(w)
		_check(not walkers.is_empty(), "a member of staff who keeps to the paths, to test with")
		if not walkers.is_empty():
			var w: StaffWalker = walkers[0]
			var was := w.position
			w.position = map.cell_center(p)
			_check(w.route_to(end), "%s can plan a walk past it" % w.display_name)
			w.position = was
			w.route_to(map.world_to_cell(was))
		# Saved and loaded again.
		var dict := map.to_dict()
		map.remove_bollard(b)
		_check(not map.has_bollard(b) and map.is_visitor_cell(b), "a bollard comes down")
		_check(bus._stops_near(p, map.visitor_graph, SPUR + 1, true) == walk, "removing the bollard restores the walk")
		stop.free()
		map.load_dict(dict)
		map.rebuild_all()
		_check(map.has_bollard(b) and not map.visitor_graph.has_point(map.idx_v(b)) and map.staff_graph.has_point(map.idx_v(b)), "bollards are saved and the graphs rebuilt with them")
		# Taking up the path takes the bollard with it, and new path there has none.
		map.remove_path(b)
		_check(not map.has_bollard(b) and map.bollard[map.idx_v(b)] == 0, "taking up the path takes the bollard")
		map.add_paths([b] as Array[Vector2i])
		_check(not map.has_bollard(b) and map.is_visitor_cell(b), "new path there has none")
		map.add_bollard(b)
	elif _frame == 40:
		var drawn: Bollards = null
		for n in main.get_children():
			if n is Bollards:
				drawn = n
		_check(drawn != null and drawn._mm.instance_count == 2 * map.bollard_cells().size() and drawn._mm.instance_count >= 2,
			"two posts a cell are drawn (%d)" % (drawn._mm.instance_count if drawn != null else -1))
		s["past"] = 0
		for k in 40:
			ParkSim.spawn_party(Party.roll())
	elif _frame > 40 and _frame < 1800:
		if _frame % 10 == 0:
			s["past"] = int(s["past"]) + _guests_past()
	elif _frame == 1800:
		_check(Game.visitors.size() > 0, "the park has guests (%d)" % Game.visitors.size())
		_check(int(s["past"]) == 0, "no guest stood on the bollards or beyond (%d sightings)" % int(s["past"]))
		_finish()


func _finish() -> void:
	print("BOLLARDTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)
