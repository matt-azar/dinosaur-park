class_name ShowTest
extends Node
## --showtest (with --demo): what the animals do drives the guests and the
## advisers (2026-12-11).
##
##   - an animal putting on a show (`Dinosaur.spectacle`) is listed in
##     `ParkSim.shows`, and a strolling guest within `Visitor.SHOW_REACH`
##     walks over to watch it, one with a pressing need does not;
##   - the first sight of a show is a thrill (`Visitor._moment`), the same
##     animal again soon is not, a second show of a kind already seen is less;
##   - a carnivore in a park takes its time over a kill (`Dinosaur.MEAL_TIME`);
##   - Dave names an animal guests can hardly see, with the trees in the way
##     (`Exhibit.blockers`), and his one click clears them;
##   - Paula names animals whose ground is barer than they want, with trees to
##     plant at the back (`Exhibit.cover_cells`), and her one click plants and
##     charges for them; unhappy animals are hers now, not Dave's.
## Prints `SHOW` lines and `SHOWTEST PASS` or `FAIL`.

var _frame := 0
var _fails: Array[String] = []


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 60:
		return
	_run()
	print("SHOWTEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _guest(c: Vector2i) -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	g.state = Visitor.S.WALK
	g.plan = "stroll"
	return g


## An awake animal in an exhibit, with a path cell 20 to 50 m from it.
func _subject() -> Array:
	var map := Game.map
	for d in Game.dinosaurs:
		if d.dead or d.loose or d.carried or not map.is_exhibit(d.exhibit_region()):
			continue
		var pid := map.visitor_graph.get_closest_point(Vector2(d.cell()))
		if pid < 0:
			continue
		var c := map.cell_of(pid)
		var dist := map.cell_center(c).distance_to(d.position)
		if dist < Visitor.SHOW_REACH - 5.0:
			return [d, c]
	return []


func _run() -> void:
	var map := Game.map
	var pick := _subject()
	if pick.is_empty():
		_fails.append("no animal with a path near it")
		return
	var d: Dinosaur = pick[0]
	var at: Vector2i = pick[1]
	print("SHOW %s at %s, path cell %s" % [d.display_name, d.cell(), at])

	# A newly hatched animal up and about is a show.
	d.hatched = true
	d.age = 0.0
	d.state = Dinosaur.State.WANDER
	_check(d.spectacle() == "newborn", "a newborn awake is not a show (%s)" % d.spectacle())
	ParkSim.list_shows()
	_check(ParkSim.shows.has(d), "the newborn is not in ParkSim.shows")

	var g := _guest(at)
	g._look_for_show(Visitor.SHOW_LOOK)
	print("SHOW strolling guest: plan %s, going to %s" % [g.plan, g._show_for.display_name if g._show_for != null else "nothing"])
	_check(g.plan == "show" and g._show_for == d, "a strolling guest near a show does not go to see it (plan %s)" % g.plan)

	var busy := _guest(at)
	busy.bladder = 0.95
	busy._look_for_show(Visitor.SHOW_LOOK)
	_check(busy.plan != "show", "a guest who needs a restroom went to see a show")

	var away := _guest(at)
	away.position = d.position + Vector3(Visitor.SHOW_REACH + 30.0, 0.0, 0.0)
	away._look_for_show(Visitor.SHOW_LOOK)
	_check(away.plan != "show", "a guest out of reach went to see a show")

	# A moment: a thrill once per animal and show.
	var w := _guest(at)
	w.excitement = 0.1
	w._moment(d, "hunt")
	var first := w.excitement - 0.1
	w._moment(d, "hunt")
	var again := w.excitement - 0.1 - first
	var other: Dinosaur = null
	for o in Game.dinosaurs:
		if o != d and not o.dead:
			other = o
			break
	var before := w.excitement
	if other != null:
		w._moment(other, "hunt")
	var second := w.excitement - before
	print("SHOW thrill: first hunt +%.3f, same animal again +%.3f, another hunt +%.3f" % [first, again, second])
	_check(first > 0.1, "the first hunt seen is no thrill (+%.3f)" % first)
	_check(again == 0.0, "the same animal's show counted twice")
	_check(other == null or (second > 0.0 and second < first), "a second hunt is not a smaller thrill (+%.3f)" % second)
	for v: Visitor in [g, busy, away, w]:
		Game.visitors.erase(v)
		v.queue_free()

	# A carnivore at a kill in a park takes its time.
	var hunter: Dinosaur = null
	for o in Game.dinosaurs:
		if not o.dead and o.is_carnivore():
			hunter = o
			break
	if hunter != null:
		hunter._food_kind = "goat"
		_check(hunter._feeds_at_kill(), "a park carnivore at a goat does not take its time")
		hunter._food_kind = ""

	_hidden()
	_cover()


## Dave: an animal guests can hardly see, and the trees between.
func _hidden() -> void:
	var map := Game.map
	var pick := _subject()
	var d: Dinosaur = pick[0]
	var at: Vector2i = pick[1]
	var r := d.exhibit_region()
	# Woods across the line from the path to the animal, inside its exhibit.
	var planted: Array[Vector2i] = []
	var a := at
	var b := d.cell()
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in range(1, steps):
		var t := float(i) / steps
		var c := Vector2i(a.x + roundi((b.x - a.x) * t), a.y + roundi((b.y - a.y) * t))
		for side in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1)]:
			var cc: Vector2i = c + side
			if map.region_of(cc) == r and map.can_place_tree(cc) and map.add_tree(cc, false):
				planted.append(cc)
	map._sight_cache.clear()
	d.watch_raw = 20.0
	d.watch_clear = 4.0
	d.hid_cells.clear()
	d._note_hidden()
	var trees := Exhibit.blockers(r)
	print("SHOW hidden %s: %d trees planted in the way, %d named" % [d.display_name, planted.size(), trees.size()])
	_check(not trees.is_empty(), "no trees named in the way of a hidden animal")
	for c in trees:
		_check(map.tree[map.idx_v(c)] == ParkMap.TREE, "a named cell %s holds no ordinary tree" % c)
	var item := {}
	for it in Game.manager.survey():
		if String(it["id"]) == "hidden:%d" % d.number:
			item = it
	_check(not item.is_empty(), "Dave says nothing of an animal guests see only 20%% of the time")
	if item.is_empty():
		return
	print("SHOW Dave: %s | %s | %s" % [item["title"], item["text"], (item["action"] as Dictionary).get("label", "")])
	Game.manager.items = [item]
	var ok := Game.manager.apply(String(item["id"]))
	var left := 0
	for c: Vector2i in item["action"]["cells"]:
		left += 1 if map.tree[map.idx_v(c)] != 0 else 0
	_check(ok and left == 0, "Dave's one click left %d of the trees" % left)
	for it in Game.manager.survey():
		_check(not String(it["id"]).begins_with("comfort:"), "Dave still advises on an unhappy animal (Paula's now)")


## Paula: animals whose ground is barer than they want.
func _cover() -> void:
	var map := Game.map
	var d: Dinosaur = null
	for o in Game.dinosaurs:
		if not o.dead and not o.loose and not o.carried and float(o.data["forest"]) >= 0.15 and map.is_exhibit(o.exhibit_region()):
			d = o
			break
	if d == null:
		_fails.append("no woodland animal in an exhibit")
		return
	# Cover is the exhibit's as a whole (Dinosaur.cover): bare all of it.
	var r := d.exhibit_region()
	for i in map.region_cells[r]:
		if map.tree[i] == ParkMap.TREE:
			map.remove_tree(Vector2i(i % map.n, i / map.n))
	d.comfort = d._compute_comfort()
	_check(d.comfort_notes().has("Wants more trees nearby"), "a %s in a bare exhibit does not miss trees" % d.data["name"])
	var item := {}
	for it in Game.paleo.survey():
		if String(it["id"]).begins_with("cover:"):
			item = it
	_check(not item.is_empty(), "Paula says nothing of a %s on bare ground" % d.data["name"])
	if item.is_empty():
		return
	print("SHOW Paula: %s | %s | %s" % [item["title"], item["text"], (item["action"] as Dictionary).get("label", "")])
	var cells: Array = item["action"]["cells"]
	for c: Vector2i in cells:
		_check(map.region_of(c) == d.exhibit_region(), "a tree to plant at %s is outside the exhibit" % c)
		_check(Exhibit._path_gap(c, 8) >= 3, "a tree to plant at %s is beside a path" % c)
	var money := Game.money
	Game.paleo.items = [item]
	var ok := Game.paleo.apply(String(item["id"]))
	var grown := 0
	for c: Vector2i in cells:
		grown += 1 if map.tree[map.idx_v(c)] != 0 else 0
	_check(ok and grown == cells.size(), "Paula's one click planted %d of %d" % [grown, cells.size()])
	_check(money - Game.money == grown * Game.COST_TREE, "planting cost $%d for %d trees" % [money - Game.money, grown])
	# Planted up to what the whole exhibit lacks, nobody there misses trees
	# wherever it stands, and she asks no more (Matt, 2026-12-12: she asked
	# again every time an animal walked out onto open ground).
	_check(Exhibit.cover_short(r, d.species) == 0 or cells.size() == Exhibit.MOST_PLANTED, "after planting the exhibit still lacks %d trees" % Exhibit.cover_short(r, d.species))
	if Exhibit.cover_short(r, d.species) == 0:
		for o in map.region_dinosaurs(r):
			if o.species != d.species:
				continue
			o.comfort = o._compute_comfort()
			_check(not o.comfort_notes().has("Wants more trees nearby"), "%s still wants trees after planting (cover %.2f, wants %.2f)" % [o.display_name, o.cover(), float(o.data["forest"])])
		Game.paleo.settled.clear()
		for it in Game.paleo.survey():
			_check(not String(it["id"]).begins_with("cover:"), "Paula still asks for trees after planting: %s" % it["title"])
	# The next hatch by what it draws: only reported (the demo park may have no room).
	for it in Game.paleo.survey():
		if String(it["id"]).begins_with("more:"):
			print("SHOW Paula: %s | %s" % [it["title"], it["text"]])
