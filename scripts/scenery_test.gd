class_name SceneryTest
extends Node
## --demo --scenerytest (added by main.gd): giant trees and decorations.
##   Giants stand apart, are saved, and are fed from only by an animal whose
##   head reaches the crown: a grown Brachiosaurus, not a young one and not a
##   Triceratops. It takes a giant before an ordinary tree, and is more of a
##   sight while it feeds there. A giant's bare trunk hides nothing from a
##   guest on the ground. Every decoration has its model. Each kind a guest
##   walks past adds to the visit, a neglected garden is noticed, a statue
##   needs no tending and the gazebo is a place to sit.
## Prints SCENERYTEST PASS or the checks that failed.
## `--giants` (with --demo): giants round a hungry Brachiosaurus, to look at.

var main: Node
var _fails: Array[String] = []
var _done := false


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok:
		_fails.append(what)


## The middle of a square of open dry ground `side` cells across, cleared of trees.
static func clearing(side: int) -> Vector2i:
	var map := Game.map
	var half := side / 2
	for z in range(half + 30, map.n - half - 4, 3):
		for x in range(half + 4, map.n - half - 4, 3):
			var ok := true
			for dz in range(-half, half + 1, 2):
				for dx in range(-half, half + 1, 2):
					var c := Vector2i(x + dx, z + dz)
					if not map.is_walkable(c) or map.building_at(c) != null or map.path[map.idx_v(c)] != 0 or map.road[map.idx_v(c)] != 0 or map.track[map.idx_v(c)] != 0 or map.region_of(c) != map.region_of(Vector2i(x, z)):
						ok = false
						break
				if not ok:
					break
			if not ok or map.is_exhibit(map.region_of(Vector2i(x, z))):
				continue
			for dz in range(-half, half + 1):
				for dx in range(-half, half + 1):
					map.remove_tree(Vector2i(x + dx, z + dz))
					map.remove_rock(Vector2i(x + dx, z + dz))
			return Vector2i(x, z)
	return ParkMap.NO_CELL


func _process(_delta: float) -> void:
	if _done:
		return
	_done = true
	var c := clearing(56)
	_check("found open ground", c != ParkMap.NO_CELL)
	if c != ParkMap.NO_CELL:
		_trees(c)
		_decorations(c + Vector2i(0, 14))
	print("SCENERYTEST %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _trees(c: Vector2i) -> void:
	var map := Game.map
	var r := map.region_of(c)
	_check("a giant tree is planted", map.add_tree(c, false, ParkMap.TREE_GIANT) and map.is_giant(c))
	_check("no second giant beside it", not map.add_tree(c + Vector2i(ParkMap.GIANT_GAP, 0), false, ParkMap.TREE_GIANT))
	_check("an ordinary tree may stand beside it", map.can_place_tree(c + Vector2i(1, 0)))
	_check("another giant further off", map.add_tree(c + Vector2i(ParkMap.GIANT_GAP + 1, 0), false, ParkMap.TREE_GIANT))
	var raw := Marshalls.base64_to_raw(String(map.to_dict()["tree"]))
	_check("giants are saved as giants", raw.size() > map.idx_v(c) and raw[map.idx_v(c)] == ParkMap.TREE_GIANT)
	# Who can feed from it.
	var brach := BuildTool.spawn_dino("brachiosaurus", c + Vector2i(6, 6))
	var young := BuildTool.spawn_dino("brachiosaurus", c + Vector2i(-6, 6), 1.0, 0.1)
	var trike := BuildTool.spawn_dino("triceratops", c + Vector2i(6, -6))
	_check("a grown Brachiosaurus reaches the crown (head %.1f m)" % brach.model.head_height(), brach.reaches_giants())
	_check("a young one does not (head %.1f m)" % young.model.head_height(), not young.reaches_giants())
	_check("a Triceratops does not", not trike.reaches_giants())
	for sp: String in Game.SPECIES:
		if sp == "brachiosaurus":
			continue
		var other := BuildTool.spawn_dino(sp, c + Vector2i(-8, -8))
		_check("%s does not reach" % sp, not other.reaches_giants())
		other.remove()
	_check("with only giants about a Triceratops finds no tree", not trike._go_browse(r))
	_check("nor does the young Brachiosaurus", not young._go_browse(r))
	_check("the grown one walks to a giant", brach._go_browse(r) and map.is_giant(brach._browse_tree))
	# An ordinary tree nearer than the giant: it still takes the giant, the
	# Triceratops takes the ordinary one.
	var plain := c + Vector2i(6, 4)
	map.add_tree(plain, false)
	brach.state = Dinosaur.State.IDLE
	_check("it prefers a giant to a nearer ordinary tree", brach._go_browse(r) and map.is_giant(brach._browse_tree))
	_check("the Triceratops takes the ordinary tree", trike._go_browse(r) and trike._browse_tree == plain)
	brach.hunger = 0.6
	brach.state = Dinosaur.State.IDLE
	_check("hungry in a park it goes to the giant before any feeder", brach._go_eat() and brach._food_kind == "browse" and map.is_giant(brach._browse_tree))
	var usual := brach.showing()
	brach.state = Dinosaur.State.EAT
	_check("feeding in the crown is a sight", is_equal_approx(brach.showing(), Dinosaur.GIANT_SHOW) or brach.comfort < Dinosaur.UNHAPPY)
	brach.state = Dinosaur.State.IDLE
	_check("more than standing about", Dinosaur.GIANT_SHOW > usual)
	# A guest on the ground sees past the trunk, not through an ordinary tree.
	var eye := map.cell_center(c + Vector2i(-4, 0)) + Vector3(0, 1.6, 0)
	var far := map.cell_center(c + Vector2i(2, 0)) + Vector3(0, 1.6, 0)
	_check("a giant's trunk hides nothing (%.2f)" % map.sight(eye, far), map.sight(eye, far) > 0.99)
	map.remove_tree(c)
	map.add_tree(c, true)
	_check("an ordinary tree does (%.2f)" % map.sight(eye, far), map.sight(eye, far) < 0.99)
	map.remove_tree(c)
	_check("the bulldozer's call takes a giant too", not map.is_giant(c))
	for d: Dinosaur in [brach, young, trike]:
		d.remove()


func _guest(at: Vector3) -> Visitor:
	var g := Visitor.new()
	g.setup(Game.map.world_to_cell(at), Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = at
	return g


func _decorations(c: Vector2i) -> void:
	var kinds: Array[String] = []
	for type: String in Game.BUILDINGS:
		if Game.BUILDINGS[type].has("scenery"):
			kinds.append(type)
	kinds.erase("grand_garden")   # 9 x 9, with paths of its own: `_grand`
	_check("seven kinds of decoration (%d)" % kinds.size(), kinds.size() == 7)
	_grand(c + Vector2i(-4, 4))
	var built := {}
	var x := -24
	for type in kinds:
		_check("%s has a model" % type, ResourceLoader.exists("res://assets/environment/%s.res" % type))
		_check("%s is unlocked by a project" % type, Game.tech_for(type) != "")
		var b: Building = main._buy_building(type, c + Vector2i(x, 0), false, false)
		_check("%s is built" % type, b != null)
		if b != null:
			built[type] = b
		x += 9   # further apart than a guest notices
	if built.size() < kinds.size():
		return
	var statue: Building = built["statue"]
	var garden: Building = built["garden"]
	_check("a statue needs no tending, a garden does", not statue.data.get("tend", false) and garden.data.get("tend", false))
	_check("the gazebo is a place to sit", Game.BUILDINGS["gazebo"].get("serves", "") == "rest")
	Game.staff.grounds.tend(garden)
	var g := _guest(statue.center())
	g._notice_scenery()
	_check("a guest by the statue likes the sculpture", g.thoughts.has("sculpture") and g._scenery.size() == 1)
	g._update_happiness()
	var one: float = g.happiness
	g.position = garden.center()
	g._notice_scenery()
	_check("then the garden: two kinds", g.thoughts.has("garden") and g._scenery.size() == 2)
	g._notice_scenery()
	_check("the same one twice counts once", g._scenery.size() == 2)
	g._update_happiness()
	_check("a second kind adds to the visit (%.3f > %.3f)" % [g.happiness, one], g.happiness > one)
	_check("each kind adds less than the one before", Game.scenery_gain(1) > 0.0 and Game.scenery_gain(2) - Game.scenery_gain(1) < Game.scenery_gain(1) and Game.scenery_gain(9) == Game.scenery_gain(4))
	# A garden nobody tends.
	Game.staff.grounds.tended_at[garden.origin] = Grounds.now() - Grounds.CARE_DAYS
	var h := _guest(garden.center())
	h._notice_scenery()
	_check("a neglected garden is noticed", h.thoughts.has("neglected_garden") and not h.thoughts.has("garden"))
	for v: Visitor in [g, h]:
		Game.visitors.erase(v)
		v.queue_free()


## The Grand Garden (Matt, 2026-12-10): 9 x 9, a path from the middle of each
## side to a loop round the fountain, all of it real path guests can walk.
func _grand(o: Vector2i) -> void:
	var map := Game.map
	var tool: BuildTool = main.build_tool
	tool.set_tool("building", "garden")
	tool.resize_brush(1)
	_check("the wheel turns the Fountain Garden into the Grand Garden", tool.arg == "grand_garden")
	tool.resize_brush(1)
	_check("and stops there", tool.arg == "grand_garden")
	tool.resize_brush(-1)
	_check("and back", tool.arg == "garden")
	tool.set_tool("select")
	# The nearest ground level enough for it.
	var want := o
	var best := INF
	for dz in range(-24, 8):
		for dx in range(-24, 20):
			var at := want + Vector2i(dx, dz)
			if Vector2(dx, dz).length() < best and map.footprint_ok(at, Vector2i(9, 9)):
				best = Vector2(dx, dz).length()
				o = at
	_check("the ground is free for it", map.footprint_ok(o, Vector2i(9, 9)))
	var b := BuildTool.spawn_building("grand_garden", o)
	var walks := b.walk_cells()
	_check("24 cells of footpath (%d) and 57 of garden (%d)" % [walks.size(), b.cells().size()], walks.size() == 24 and b.cells().size() == 57)
	var laid := true
	for w in walks:
		laid = laid and map.path[map.idx_v(w)] == 1 and map.building_at(w) == null
	_check("the footpaths are real path", laid)
	var mid := o + Vector2i(4, 4)
	_check("the fountain is in the middle", map.building_at(mid) == b)
	for side: Vector2i in [Vector2i(4, 0), Vector2i(4, 8), Vector2i(0, 4), Vector2i(8, 4)]:
		_check("a path comes in from the side at %s" % side, map.path[map.idx_v(o + side)] == 1)
	# The loop: every ring cell has exactly two ring neighbours, or three where an arm joins.
	var ring := 0
	var loop := true
	for w in walks:
		var l := w - o
		if l.x < 2 or l.x > 6 or l.y < 2 or l.y > 6:
			continue
		ring += 1
		var n := 0
		for d in ParkMap.DIRS4:
			if map.path[map.idx_v(w + d)] == 1:
				n += 1
		loop = loop and n >= 2
	_check("a loop of 16 cells round the fountain (%d)" % ring, ring == 16 and loop)
	var route := map.visitor_graph.get_id_path(map.idx_v(o + Vector2i(4, 0)), map.idx_v(o + Vector2i(4, 8)))
	_check("guests can walk through from one side to the other (%d cells)" % route.size(), route.size() >= 13)
	var g := _guest(map.cell_center(o + Vector2i(4, 1)))
	g._notice_scenery()
	_check("a guest on its path enjoys the garden", g.thoughts.has("garden") and g._scenery.has("grand_garden"))
	Game.visitors.erase(g)
	g.queue_free()
	_check("it needs tending", b.data.get("tend", false))
	# Its benches: a tired guest on the path beside it sits down there.
	var tired := _guest(map.cell_center(o + Vector2i(4, 0)))
	tired.energy = 0.1
	_check("a tired guest makes for its benches", tired._go_to_service(["rest"]) and tired._goal_building == b and tired._use == "rest")
	Game.visitors.erase(tired)
	tired.queue_free()
	# Bulldozed, its paths go with it.
	tool.set_tool("bulldoze")
	tool._hover_cell = mid
	tool._hover_point = b.center()
	tool._hover_valid = true
	tool.paint_size = 0
	tool._paint(true)
	var gone := not Game.buildings.has(b)
	for w in walks:
		gone = gone and map.path[map.idx_v(w)] == 0
	_check("bulldozed, its footpaths go with it", gone)
	tool.set_tool("select")


## --grand: a Grand Garden on open ground, to look at.
static func look_grand() -> void:
	var c := clearing(24)
	if c == ParkMap.NO_CELL:
		return
	BuildTool.spawn_building("grand_garden", c - Vector2i(4, 4))
	var cells: Array[Vector2i] = []
	for k in range(5, 12):
		cells.append(c + Vector2i(0, -k))
		cells.append(c + Vector2i(k, 0))
	Game.map.add_paths(cells)
	print("GRAND at cell ", c)


## --giants: giant trees round a hungry Brachiosaurus on open ground, to look at.
static func look() -> void:
	var c := clearing(40)
	if c == ParkMap.NO_CELL:
		return
	var map := Game.map
	for o: Vector2i in [Vector2i(0, 0), Vector2i(5, -3), Vector2i(-5, -2), Vector2i(-2, 5), Vector2i(8, 4), Vector2i(-9, 5)]:
		map.add_tree(c + o, false, ParkMap.TREE_GIANT)
	for o: Vector2i in [Vector2i(3, 1), Vector2i(-3, -5), Vector2i(10, -2), Vector2i(-7, 2), Vector2i(4, 7), Vector2i(-11, -3), Vector2i(11, 1)]:
		map.add_tree(c + o, false)
	map.trees_changed.emit()
	var brach := BuildTool.spawn_dino("brachiosaurus", c + Vector2i(2, 3))
	brach.hunger = 0.7
	brach._go_browse(map.region_of(c))
	var trike := BuildTool.spawn_dino("triceratops", c + Vector2i(-5, 4))
	trike.hunger = 0.2
	print("GIANTS at cell ", c)
