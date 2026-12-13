class_name SceneryTest
extends Node
## --demo --scenerytest (added by main.gd): giant trees and decorations.
##   Giants stand apart, are saved, and are fed from only by an animal whose
##   head reaches the crown: a grown Brachiosaurus, not a young one and not a
##   Triceratops. It takes a giant before an ordinary tree, and is more of a
##   sight while it feeds there. A giant's bare trunk hides nothing from a
##   guest on the ground. Every decoration has its model. Each kind a guest
##   walks past adds to the visit, a neglected garden is noticed, a statue
##   needs no tending and the gazebo is a place to sit. Play areas: a party
##   with a child makes for one, the child and the adult both gain (the
##   child more), each kind counts once, and a party of adults passes it by.
## Prints SCENERYTEST PASS or the checks that failed.
## Overgrazing, the same in a park and a reserve (Matt, 2026-12-13): a grazer
##   on grass grazes, and goes to a Herbivore Feeder only once the grass in
##   reach is eaten down; a browser strips leaves off a tree and takes the
##   leafier tree a little further off before a thin one close by, never a
##   stripped one. A tree browsed bare and left to grow back heals and is
##   forgotten; one browsed again as soon as it has leaves dies in about
##   Wildlife.STRAIN_DAYS, stands bare as a snag, falls after SNAG_DAYS and
##   grows again after RETURN_DAYS only once the grass there has come back;
##   one browsed whenever it is three quarters back lives; a snag cleared by
##   hand is gone for good; strain and dead trees survive a save.
## `--kids` (with --demo): the two play areas with families in them, to look at.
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
		_grass_tool(c + Vector2i(16, -16))
		_browsed_trees(c + Vector2i(-14, -14))
		_land_food(c + Vector2i(8, 8))
		_trees(c)
		_decorations(c + Vector2i(0, 14))
		_play_areas(c + Vector2i(0, -14))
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
		# A hidden one (the Egg Sculpture, out of the menu) is only kept for parks that have it.
		_check("%s is unlocked by a project" % type, Game.tech_for(type) != "" or Game.BUILDINGS[type].get("hidden", false))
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


## A party of `ages` standing together at `at` (the first leads).
func _party(at: Vector3, ages: Array[String]) -> Array[Visitor]:
	var party := Party.new()
	party.kind = "family"
	var out: Array[Visitor] = []
	for age in ages:
		var v := Visitor.new()
		v.setup(Game.map.world_to_cell(at), Game.next_visitor_number(), age)
		v.party = party
		party.members.append(v)
		if party.leader == null:
			party.leader = v
		Game.entities.add_child(v)
		Game.visitors.append(v)
		v.position = at
		out.append(v)
	return out


## Fossil Dig Pit and Dinosaur Playground (Matt, 2026-12-10).
func _play_areas(c: Vector2i) -> void:
	var map := Game.map
	var built := {}
	var x := -8
	for type: String in ["dig_pit", "playground"]:
		_check("%s is unlocked by a project" % type, Game.tech_for(type) != "")
		_check("%s has a model" % type, ResourceLoader.exists("res://assets/environment/%s.res" % type))
		_check("%s is free to use" % type, int(Game.BUILDINGS[type].get("price", 1)) == 0)
		var b: Building = main._buy_building(type, c + Vector2i(x, 0), false, false)
		_check("%s is built" % type, b != null)
		if b != null:
			built[type] = b
			# A path along its front, for guests to come by.
			var walk: Array[Vector2i] = []
			for dx in range(-2, 16):
				walk.append(Vector2i(b.origin.x + dx, c.y + 6))
			for dz in range(b.origin.y + b.size.y, c.y + 6):
				walk.append(Vector2i(b.origin.x + 1, dz))
			map.add_paths(walk)
		x += 12
	if built.size() < 2:
		return
	map.rebuild_all()
	var pit: Building = built["dig_pit"]
	var ground: Building = built["playground"]
	var cells := map.access_cells(pit, "visitor")
	_check("the dig pit can be reached from a path", not cells.is_empty())
	if cells.is_empty():
		return
	var at := map.cell_center(cells[0])
	var family := _party(at, ["Adult", "Child"])
	var parent: Visitor = family[0]
	var child: Visitor = family[1]
	var adults := _party(at, ["Adult", "Adult"])
	_check("a party with a child counts it", parent.children() == 1 and child.children() == 1 and adults[0].children() == 0)
	for v: Visitor in family + adults:
		v._update_happiness()
	var parent0: float = parent.happiness
	var child0: float = child.happiness
	_check("the family makes for a play area", parent._go_to_service(["play"], true) and parent._goal_building != null and parent._goal_building.data.has("play"))
	# At the dig pit: the child plays, the parent watches.
	parent.position = at
	parent._goal_building = pit
	parent._use = ""
	parent.state = Visitor.S.WALK
	parent._arrive()
	_check("they stop there (%s)" % parent.activity, parent.state == Visitor.S.USE and parent._service_party.has(child))
	_check("the child is drawn at play", child._playing_at() == pit and parent._playing_at() == pit)
	for i in 40:
		child._present(0.1)
	_check("inside the pit (%.1f m from its middle)" % child.draw_pos.distance_to(pit.center()), child._at_play and Vector2(child.draw_pos.x - pit.center().x, child.draw_pos.z - pit.center().z).length() < 2.4)
	parent._wait = 0.0
	parent._finish_wait()
	for v: Visitor in family:
		v._update_happiness()
	_check("the child dug up a bone", child.thoughts.has("dig_pit") and is_equal_approx(child.play, Game.PLAY_CHILD))
	_check("the parent is glad of it", parent.thoughts.has("kids_played") and is_equal_approx(parent.play, Game.PLAY_FAMILY))
	_check("both enjoy the visit more, the child most (%.3f, %.3f)" % [child.happiness - child0, parent.happiness - parent0], child.happiness - child0 > parent.happiness - parent0 and parent.happiness > parent0)
	_check("the pit counted two customers", pit.customers == 2)
	child.played(pit)
	_check("the same kind twice counts once", is_equal_approx(child.play, Game.PLAY_CHILD))
	parent._goal_building = null
	_check("next they make for the playground", parent._go_to_service(["play"], true) and parent._goal_building == ground)
	child.played(ground)
	parent.played(ground)
	_check("a second kind adds again", is_equal_approx(child.play, Game.PLAY_CHILD * 2.0) and child.thoughts.has("playground"))
	parent._goal_building = null
	_check("after both they look for no more", not parent._go_to_service(["play"], true))
	# Adults without children are never sent there.
	var went := false
	for i in 40:
		adults[0]._goal_building = null
		adults[0]._choose_destination()
		if adults[0]._goal_building != null and adults[0]._goal_building.data.has("play"):
			went = true
	_check("a party of adults passes the play areas by", not went)
	for v: Visitor in family + adults:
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
	# The loop: every ring cell has exactly two ring neighbors, or three where an arm joins.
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


## --kids: a Fossil Dig Pit and a Dinosaur Playground on a path, a family at
## play in each, to look at.
static func look_play() -> void:
	var c := clearing(24)
	if c == ParkMap.NO_CELL:
		return
	var map := Game.map
	var cells: Array[Vector2i] = []
	for k in range(-8, 9):
		cells.append(c + Vector2i(k, 2))
	map.add_paths(cells)
	var x := -4
	for type: String in ["dig_pit", "playground"]:
		var b := BuildTool.spawn_building(type, c + Vector2i(x, -1))
		x += 5
		for n in 2:
			var party := Party.new()
			party.kind = "family"
			var ages: Array[String] = ["Adult", "Child", "Child"]
			if n == 1:
				ages = ["Adult", "Adult", "Child"]
			for age in ages:
				var v := Visitor.new()
				v.setup(b.origin + Vector2i(n, 3), Game.next_visitor_number(), age)
				v.party = party
				party.members.append(v)
				if party.leader == null:
					party.leader = v
				else:
					v.position = party.leader.position + Party.SLOTS[mini(party.members.size() - 2, Party.SLOTS.size() - 1)]
				Game.entities.add_child(v)
				Game.visitors.append(v)
			var lead: Visitor = party.leader
			lead._goal_building = b
			lead.state = Visitor.S.WALK
			lead._arrive()
			lead._wait = 600.0
	print("KIDS at cell ", c)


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


# --- Overgrazing ------------------------------------------------------------------

## Moves the leaf clock on by `days`, looking over the trees as the tick does.
func _pass(days: float, step := 0.05) -> void:
	var w := Game.wildlife
	var left := days
	while left > 0.0:
		var d := minf(step, left)
		w.leaf_clock += d * Game.DAY_LENGTH
		left -= d
		for k in 4:
			w._tend_t = 0.0
			w._tend_trees(0.0)


## Browses the tree at `c` bare each time its leaves are back to `back`, for
## up to `days`: the days it took to die, or -1 if it lived.
func _browse_down(c: Vector2i, back: float, days: float) -> float:
	var w := Game.wildlife
	var t := 0.0
	while t < days:
		if w.is_dead_tree(c):
			return t
		if w.browse(c) >= back:
			w.take_browse(c, 1.0)
		_pass(0.05)
		t += 0.05
	return -1.0


func _browsed_trees(at: Vector2i) -> void:
	var map := Game.map
	var w := Game.wildlife
	var grass := Game.livestock
	var once := at
	var hard := at + Vector2i(4, 0)
	var light := at + Vector2i(8, 0)
	var cleared := at + Vector2i(12, 0)
	for t: Vector2i in [once, hard, light, cleared]:
		_check("a tree is planted at %s" % t, map.add_tree(t, false))
	# Browsed bare once and left: under the line for a while, then it heals.
	_check("a whole tree is untouched (strain %.2f, life %.2f)" % [w.strain(once), w.life(once)], w.strain(once) == 0.0 and w.life(once) == 1.0)
	w.take_browse(once, 1.0)
	_check("browsed bare it has no leaves (%.2f)" % w.browse(once), w.browse(once) < 0.01)
	_pass(2.0)
	var strained := w.strain(once)
	_check("bare for two days strains it (%.2f)" % strained, strained > 0.15 and strained < 0.4)
	_check("and it is drawn duller (life %.2f)" % w.life(once), w.life(once) < 0.95)
	_pass(12.0)
	_check("left to grow back it heals (strain %.2f, leaves %.2f)" % [w.strain(once), w.browse(once)], w.strain(once) == 0.0 and w.browse(once) >= 1.0 and not w.is_dead_tree(once))
	_check("and is forgotten once whole", not w._browse.has(once))
	# Browsed again as soon as there is anything on it: it dies.
	var died := _browse_down(hard, 0.25, 30.0)
	_check("browsed whenever it has a quarter of its leaves it dies in about %d days (%.1f)" % [int(Wildlife.STRAIN_DAYS), died], died > 5.0 and died < 12.0)
	_check("a dead tree is a snag: still standing, no leaves, life 0", map.tree[map.idx_v(hard)] != 0 and w.browse(hard) == 0.0 and w.life(hard) == 0.0)
	_check("nothing can be taken from it", w.take_browse(hard, 1.0) == 0.0)
	_check("a dead tree bears nothing to forage", not w.bears(hard))
	_check("the deaths are counted (%d, here %.1f)" % [w.trees_died, float(w.died_where.get(map.region_of(hard), 0.0))], w.trees_died >= 1 and float(w.died_where.get(map.region_of(hard), 0.0)) >= 1.0)
	# A save keeps strain and the dead.
	w.take_browse(cleared, 1.0)
	_pass(1.0)
	var strain_before := w.strain(cleared)
	var saved := w.to_dict()
	var again: Dictionary = JSON.parse_string(JSON.stringify(saved))
	w.from_dict(again)
	_check("a save keeps a tree's strain (%.3f, %.3f)" % [strain_before, w.strain(cleared)], absf(w.strain(cleared) - strain_before) < 0.002 and strain_before > 0.0)
	_check("and the snag", w.is_dead_tree(hard) and map.tree[map.idx_v(hard)] != 0)
	# The snag falls.
	_pass(Wildlife.SNAG_DAYS + 0.2)
	_check("after %d days the snag falls" % int(Wildlife.SNAG_DAYS), map.tree[map.idx_v(hard)] == 0 and w.is_dead_tree(hard))
	# A new tree only once the grass there is back.
	var patch := Vector2i(hard.x / Livestock.PATCH, hard.y / Livestock.PATCH)
	grass.set_patch(patch, 0.0)
	_pass(Wildlife.RETURN_DAYS + 1.0, 0.25)
	_check("on grazed-down ground nothing grows back", map.tree[map.idx_v(hard)] == 0)
	grass.set_patch(patch, 1.0)
	_pass(0.1)
	_check("once the grass is back a young tree grows there (leaves %.2f)" % w.browse(hard), map.tree[map.idx_v(hard)] != 0 and not w.is_dead_tree(hard) and w.browse(hard) < 0.5)
	# Browsed whenever it is three quarters back: it lives.
	_check("browsed whenever it is three quarters back it lives", _browse_down(light, 0.75, 60.0) < 0.0 and map.tree[map.idx_v(light)] != 0)
	# A snag the player clears does not come back.
	var gone := at + Vector2i(0, 4)
	map.add_tree(gone, false)
	_browse_down(gone, 0.25, 30.0)
	_check("a second tree browsed to death", w.is_dead_tree(gone))
	map.remove_tree(gone)
	_pass(Wildlife.RETURN_DAYS + 1.0, 0.25)
	_check("a snag cleared by hand is gone for good", map.tree[map.idx_v(gone)] == 0 and not w.is_dead_tree(gone))
	for t: Vector2i in [once, hard, light, cleared]:
		map.remove_tree(t)
	_pass(0.1)
	# Paula says so of an exhibit whose trees are dying, not of the park outside.
	var exhibit := -1
	for d in Game.dinosaurs:
		if not d.dead and map.is_exhibit(d.exhibit_region()):
			exhibit = d.exhibit_region()
			break
	var out: Array[Dictionary] = []
	w.died_where[map.region_of(at)] = 5.0
	if exhibit >= 0:
		w.died_where[exhibit] = 2.0
		w.died_in[exhibit] = 3
	Game.paleo._overgrazed(out)
	var told := out.filter(func(it: Dictionary) -> bool: return String(it["id"]).begins_with("overgrazed:"))
	_check("Paula tells of an overgrazed exhibit, once (%d)" % told.size(), exhibit >= 0 and told.size() == 1 and String(told[0]["text"]).contains("3 of its trees"))
	w.died_where.clear()
	w.died_in.clear()


## The Grass tool (Matt, 2026-12-13, in place of the causeway): fresh turf on
## the grazed patches the brush touches, a patch's price each, nothing for
## whole grass, nothing where no grass grows.
func _grass_tool(at: Vector2i) -> void:
	var grass := Game.livestock
	var tool: BuildTool = main.build_tool
	var p := Livestock.PATCH
	var b := at / p
	grass.regrow_all()
	grass.set_patch(b, 0.0)
	grass.set_patch(b + Vector2i(1, 0), 0.5)
	tool.set_tool("grass")
	# A 3 x 3 brush on the patch's last column, its first rows: this patch and the next.
	tool._hover_cell = b * p + Vector2i(p - 1, 1)
	tool._hover_point = Game.map.cell_center(tool._hover_cell)
	tool._hover_valid = true
	tool.paint_size = 1
	var plan := tool.grass_plan()
	_check("the brush covers the two grazed patches (%s)" % [plan], plan.size() == 2 and plan.has(b) and plan.has(b + Vector2i(1, 0)))
	tool._preview_key = ""
	tool._refresh_preview()
	_check("the hint prices them (%s)" % Game.tool_hint, Game.tool_hint.contains("$%d." % (2 * Game.COST_GRASS)))
	var money := Game.money
	tool._last_paint = Vector2i(-99, -99)
	tool._paint(true)
	_check("they are paid for ($%d)" % (money - Game.money), money - Game.money == 2 * Game.COST_GRASS)
	_check("and grassed (%.2f, %.2f)" % [grass.pasture(b * p), grass.pasture((b + Vector2i(1, 0)) * p)], grass.pasture(b * p) > 0.99 and grass.pasture((b + Vector2i(1, 0)) * p) > 0.99)
	money = Game.money
	tool._last_paint = Vector2i(-99, -99)
	tool._paint(true)
	_check("whole grass costs nothing", Game.money == money and tool.grass_plan().is_empty())
	_check("no grass grows on open sea", grass.patch_left(Vector2i.ZERO) < 0.0)
	var wild := false
	for cat: Array in Hud.reserve_categories():
		for item: Array in cat[1]:
			wild = wild or String(item[1]) == "grass"
	_check("a reserve has the tool too", wild)
	tool.paint_size = 0
	tool.set_tool("select")


func _land_food(at: Vector2i) -> void:
	var map := Game.map
	var w := Game.wildlife
	var grass := Game.livestock
	var r := map.region_of(at)
	# A grazer on grass grazes, even with a feeder about.
	var feeder := BuildTool.spawn_building("herbivore_feeder", at + Vector2i(6, 0))
	_check("a feeder stands by", feeder != null)
	var trike := BuildTool.spawn_dino("triceratops", at)
	trike.hunger = 0.7
	trike.state = Dinosaur.State.IDLE
	_check("on grass a hungry Triceratops grazes (%s)" % trike._food_kind, trike._go_eat() and trike._food_kind == "graze")
	var before := grass.pasture(trike.cell())
	trike._crop(trike.cell(), 2.0)
	_check("and the grass goes down (%.2f to %.2f)" % [before, grass.pasture(trike.cell())], grass.pasture(trike.cell()) < before)
	# Grass eaten down all round: the feeder.
	var p := Livestock.PATCH
	for bz in range((at.y - 40) / p, (at.y + 40) / p + 1):
		for bx in range((at.x - 40) / p, (at.x + 40) / p + 1):
			grass.set_patch(Vector2i(bx, bz), 0.0)
	trike.state = Dinosaur.State.IDLE
	_check("with the grass eaten down it goes to the feeder (%s)" % trike._food_kind, trike._go_eat() and trike._food_kind == "feeder")
	grass.regrow_all()
	# A browser takes the leafier tree a little further off, never a stripped one.
	var brach := BuildTool.spawn_dino("brachiosaurus", at + Vector2i(-10, 0))
	var near := brach.cell() + Vector2i(2, 0)
	var far := brach.cell() + Vector2i(-6, 0)
	map.add_tree(near, false)
	map.add_tree(far, false)
	w.take_browse(near, 0.6)
	_check("it takes the full tree a little further off", brach._nearest_tree(r, 10) == far)
	w.take_browse(near, 1.0)
	w.take_browse(far, 1.0)
	_check("and passes stripped trees over", brach._nearest_tree(r, 10) == ParkMap.NO_CELL)
	w._browse.clear()   # whole again
	brach.hunger = 0.7
	brach.state = Dinosaur.State.IDLE
	_check("hungry in a park it browses (%s)" % brach._food_kind, brach._go_eat() and brach._food_kind == "browse")
	var tree := brach._browse_tree
	var leaves := w.browse(tree)
	brach._strip(tree, 2.0)
	_check("and the leaves it eats are gone from the tree (%.2f to %.2f)" % [leaves, w.browse(tree)], w.browse(tree) < leaves)
	trike.remove()
	brach.remove()
	map.remove_tree(near)
	map.remove_tree(far)
	if feeder != null:
		map.remove_building(feeder)
		Game.buildings.erase(feeder)
		feeder.queue_free()
