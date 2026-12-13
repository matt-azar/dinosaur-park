class_name SightTest
extends Node
## --sighttest (with --demo): what stands between a guest and an animal.
##
##   - `ParkMap.sight` is 1 over open ground, falls by `SIGHT_TREE` for each
##     cell of trees on the line, is 1 again from high above them, and 0
##     behind a bank of earth;
##   - two guests the same distance from the same animal: the one looking
##     through trees is thrilled less than half as fast, and says so;
##   - an animal hunting holds a crowd better than one dozing, a miserable
##     one worse (`Dinosaur.showing`);
##   - what a look costs (microseconds, walked and remembered).
## Prints `SIGHT` lines and `SIGHTTEST PASS` or `FAIL`.

var _frame := 0
var _fails: Array[String] = []


var exhibits := false     # --exhibittest instead: the exhibit card
var maps := false         # --maptest instead: the map's overlays
var books := false        # --bookstest instead: each building's books
var main: Node
var _map_step := -1
var _map_wait := 0


func _process(_delta: float) -> void:
	_frame += 1
	if maps:
		_run_maps()
		return
	if books:
		if _frame == 30:
			_run_books()
			print("BOOKSTEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
			get_tree().quit()
		return
	if _frame != (600 if exhibits else 30):
		return
	if exhibits:
		_run_exhibits()
		print("EXHIBITTEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
		get_tree().quit()
		return
	_run()
	print("SIGHTTEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in range(1, steps):
		var t := float(i) / steps
		out.append(Vector2i(a.x + roundi((b.x - a.x) * t), a.y + roundi((b.y - a.y) * t)))
	return out


func _set_trees(cells: Array[Vector2i], on: bool) -> void:
	var map := Game.map
	for c in cells:
		map.tree[c.y * map.n + c.x] = 1 if on else 0
	map._sight_cache.clear()


func _guest(at: Vector3) -> Visitor:
	var g := Visitor.new()
	g.setup(Game.map.world_to_cell(at), Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = at
	return g


func _watch(g: Visitor) -> float:
	for i in 40:
		g._think(0.5)
	return g.excitement


func _run() -> void:
	var map := Game.map
	# An animal in its exhibit and a place 20 m from it with open ground between.
	var animal: Dinosaur = null
	var from := Vector3.ZERO
	var between: Array[Vector2i] = []
	for d in Game.dinosaurs:
		if d.dead or d.loose or d.carried or d.state == Dinosaur.State.SLEEP or map.is_water(d.cell()):
			continue
		for k in 8:
			var dir := Vector3(cos(k * TAU / 8.0), 0.0, sin(k * TAU / 8.0))
			var p := d.position + dir * 20.0
			var c := map.world_to_cell(p)
			if not map.in_bounds(c) or map.is_water(c):
				continue
			p.y = map.ground_y(p.x, p.z)
			var cells := _line(c, d.cell())
			var kept := PackedByteArray()
			for cc in cells:
				kept.append(map.tree[cc.y * map.n + cc.x])
			_set_trees(cells, false)
			var open := map.sight(p + Visitor.EYE, d.sight_point())
			for i in cells.size():
				map.tree[cells[i].y * map.n + cells[i].x] = kept[i]
			map._sight_cache.clear()
			if open >= 1.0 and cells.size() >= 8:
				animal = d
				from = p
				between = cells
				break
		if animal != null:
			break
	if animal == null:
		_fails.append("no animal with open ground 20 m from it")
		return
	var eye := from + Visitor.EYE
	var target := animal.sight_point()
	var kept := PackedByteArray()
	for c in between:
		kept.append(map.tree[c.y * map.n + c.x])
	animal.state = Dinosaur.State.IDLE
	animal.comfort = 0.9

	# The line itself.
	_set_trees(between, false)
	var open := map.sight(eye, target)
	var three: Array[Vector2i] = [between[3], between[4], between[5]]
	_set_trees(three, true)
	var thin := map.sight(eye, target)
	var above := map.sight(eye + Vector3(0.0, 30.0, 0.0), target)
	_set_trees(between, true)
	var thick := map.sight(eye, target)
	print("SIGHT %s at cell %s from %d cells off: open %.2f, three cells of trees %.2f, from 30 m up %.2f, %d cells of trees %.2f" % [
		animal.species, animal.cell(), between.size() + 1, open, thin, above, between.size(), thick])
	_check(is_equal_approx(open, 1.0), "open ground is not a clear view (%.2f)" % open)
	_check(absf(thin - pow(ParkMap.SIGHT_TREE, 3.0)) < 0.01, "three cells of trees give %.2f" % thin)
	_check(is_equal_approx(above, 1.0), "from high up the trees still hide it (%.2f)" % above)
	_check(thick < 0.15, "a wood between still shows it (%.2f)" % thick)

	# Two guests, same place, same animal: open ground against a wood.
	var herd := Game.dinosaurs
	var alone: Array[Dinosaur] = [animal]
	Game.dinosaurs = alone
	_set_trees(between, false)
	var a := _guest(from)
	var e_open := _watch(a)
	_set_trees(between, true)
	var b := _guest(from)
	var e_wood := _watch(b)
	print("SIGHT excitement after 20 s: open %.3f, through the wood %.3f; thoughts open %s, wood %s" % [e_open, e_wood, a.thoughts.keys(), b.thoughts.keys()])
	_check(e_open > 0.02 and e_open >= e_wood * 2.0, "the open view thrills %.3f, the hidden one %.3f" % [e_open, e_wood])
	_check(b.thoughts.has("hidden_dino") and not a.thoughts.has("hidden_dino"), "only the guest behind the wood should say it was hidden")

	# What it is doing.
	_set_trees(between, false)
	animal.state = Dinosaur.State.DOZE
	var dozing := animal.showing()
	animal.state = Dinosaur.State.HUNT
	var hunting := animal.showing()
	animal.comfort = 0.2
	var miserable := animal.showing()
	var c := _guest(from)
	c._think(0.5)
	print("SIGHT show: dozing %.2f, hunting %.2f, hunting and miserable %.2f; a guest watching thinks %s" % [dozing, hunting, miserable, c.thoughts.keys()])
	_check(hunting > 1.0 and dozing < 1.0 and miserable < hunting, "show factors out of order")
	_check(c.thoughts.has("saw_hunt") and c.thoughts.has("unhappy_dino"), "a guest with a clear view of a miserable hunter notes neither")
	animal.state = Dinosaur.State.IDLE
	animal.comfort = 0.9

	# From a bus going by: passengers are hidden riders, and still watch.
	var seen0 := animal.watch_raw
	var rider := _guest(from)
	rider.board_bus()
	var e_bus := _watch(rider)
	_set_trees(between, true)
	var rider2 := _guest(from)
	rider2.board_bus()
	var e_bus_wood := _watch(rider2)
	_set_trees(between, false)
	print("SIGHT from a bus after 20 s: open %.3f, through the wood %.3f; the animal was watched %.2f more" % [e_bus, e_bus_wood, animal.watch_raw - seen0])
	_check(e_bus > 0.02 and e_bus >= e_bus_wood * 2.0, "a bus passenger with a clear view gains %.3f, behind a wood %.3f" % [e_bus, e_bus_wood])
	_check(animal.watch_raw > seen0, "bus passengers' looks do not reach the exhibit card")
	Game.dinosaurs = herd

	# A bank of earth.
	var mid := between[between.size() / 2]
	for i in 8:
		Game.terrain.apply_brush(Vector2(mid.x, mid.y), 2.0, "flatten", 1.0, map.terrain.vh(mid.x, mid.y) + 10.0)
	map._sight_cache.clear()
	var bank := map.sight(eye, target)
	print("SIGHT behind a bank of earth %.2f" % bank)
	_check(bank == 0.0, "a bank of earth does not hide it (%.2f)" % bank)

	# Cost.
	var t0 := Time.get_ticks_usec()
	for i in 20000:
		map._sight_cache.clear()
		map.sight(eye, target)
	var walked := (Time.get_ticks_usec() - t0) / 20000.0
	t0 = Time.get_ticks_usec()
	for i in 20000:
		map.sight(eye, target)
	var kept_cost := (Time.get_ticks_usec() - t0) / 20000.0
	print("SIGHT cost: %.2f us walked (%d cells), %.2f us remembered" % [walked, between.size(), kept_cost])
	for i in between.size():
		map.tree[between[i].y * map.n + between[i].x] = kept[i]
	map._sight_cache.clear()   # (trees written straight into `tree`: this also tells the native map)


## --exhibittest (with --demo): the card of an exhibit (Exhibit) reads the
## park, a wood planted all over it hides the animals and costs the mark and
## the guests it draws, Dave says so, and what guests saw is saved.
func _run_exhibits() -> void:
	var map := Game.map
	var card: Exhibit = null
	for d in Game.dinosaurs:
		card = Exhibit.of_dino(d)
		if card != null:
			break
	if card == null:
		_fails.append("no exhibit with an animal in it")
		return
	var r := card.region
	var before := card.mark
	var draw := card.draw()
	var drawn := float(ParkSim.report()["attraction"])
	print("EXHIBIT %s: %.1f / 10 (draw x%.2f) welfare %.2f visibility %.2f show %.2f access %.2f, %d path tiles and %d viewing buildings with a view, weakest %s" % [
		map.exhibit_name(r), card.mark, draw, card.welfare, card.visibility, card.showing, card.access, card.front, card.viewing, card.weakest()])
	_check(card.mark > 6.0 and card.mark <= 10.0, "the showcase exhibit scores %.1f" % card.mark)
	_check(absf(draw - 1.0) < 0.15, "the showcase exhibit draws x%.2f: today's parks should come out near 1" % draw)
	for key in Exhibit.SCORES:
		_check(card.score(key) >= 0.0 and card.score(key) <= 1.0 and card.cause(key) != "", "score %s out of range or without words" % key)

	# What guests saw is on the animals, and saved.
	var one := card.animals[0]
	one.watch_raw = 12.0
	one.watch_clear = 6.0
	one.watch_show = 5.0
	var kept: Dictionary = one.to_dict()
	_check(kept.has("watch") and float(kept["watch"][1]) == 6.0, "what guests saw of an animal is not saved")

	# The animals in the middle of the exhibit, so what a wood costs does not
	# hang on where they happened to stand (one by the fence beside the path
	# is seen through a tree or two whatever grows behind it).
	var cells: PackedInt32Array = map.region_cells[r]
	var mid := Vector2.ZERO
	for i in cells:
		mid += Vector2(i % map.n, i / map.n)
	mid /= maxf(1.0, cells.size())
	var at := Vector2i(roundi(mid.x), roundi(mid.y))
	for k in card.animals.size():
		var c := at + Vector2i(k % 3 - 1, k / 3 - 1)
		if map.region_of(c) == r:
			card.animals[k].place_at(c)
	Exhibit.clear()
	card = Exhibit.of(r)
	before = card.mark
	draw = card.draw()
	drawn = float(ParkSim.report()["attraction"])
	print("EXHIBIT in the open, animals in the middle: %.1f / 10 (draw x%.2f) visibility %.2f access %.2f" % [card.mark, draw, card.visibility, card.access])

	# A wood over the whole exhibit.
	var was := PackedByteArray()
	for i in cells:
		was.append(map.tree[i])
		map.tree[i] = 1
	for d in card.animals:
		d.watch_raw = 0.0
		d.watch_clear = 0.0
		d.watch_show = 0.0
	map._sight_cache.clear()
	Exhibit.clear()
	var wood := Exhibit.of(r)
	var drawn_wood := float(ParkSim.report()["attraction"])
	print("EXHIBIT under trees: %.1f / 10 (draw x%.2f) visibility %.2f access %.2f, weakest %s; the park's draw %.2f to %.2f" % [
		wood.mark, wood.draw(), wood.visibility, wood.access, wood.weakest(), drawn, drawn_wood])
	print("EXHIBIT why: %s" % wood.cause(wood.weakest()))
	# (How much the mark falls depends on where the animals happen to stand,
	# which moves with any change to who draws from the global generator:
	# 8.2 to 6.2 before the guests had their own on 2026-12-13, 8.4 to 7.0
	# after. Hence a point, with the visibility at most half.)
	_check(wood.visibility < card.visibility * 0.5 and wood.mark < before - 1.0, "a wood over the exhibit costs too little (%.1f to %.1f)" % [before, wood.mark])
	_check(wood.draw() < draw and drawn_wood < drawn, "a hidden exhibit draws as many guests")
	_check(wood.draw() >= Exhibit.DRAW_LOW, "draw below its floor")
	var advised := false
	for item: Dictionary in Game.manager.survey():
		if String(item["id"]) == "exhibit:%d" % r:
			advised = true
			print("EXHIBIT advice: %s. %s" % [item["title"], item["text"]])
	_check(advised or wood.mark >= 6.0 or wood.weakest() == "welfare", "the manager says nothing about an exhibit at %.1f" % wood.mark)
	for k in cells.size():
		map.tree[cells[k]] = was[k]
	map._sight_cache.clear()
	Exhibit.clear()


## --maptest (with --demo): each overlay of the map draws something once
## there are guests, takings and an unmet need; the manager's "Show me" can
## open one; the large view; a building's daily income is saved.
func _run_maps() -> void:
	if _frame < 1500:
		return
	var hud: Hud = main.hud
	var mm := hud.minimap
	if _map_step < 0:
		_map_step = 1
		_map_wait = 0
		var shop: Building = null
		for b in Game.buildings:
			if b.is_priced():
				shop = b
				break
		_check(shop != null, "no priced building in the demo park")
		if shop != null:
			shop.income_today += 500
			var kept: Dictionary = shop.to_dict()
			_check(kept.has("income") and int(kept["income"][0]) == shop.income_today, "a building's income today is not saved")
			ParkSim.mark_need(shop.center(), "food")
		# So early in the day the park may hold nobody out of doors: one guest
		# at the gate, so the guests overlay has something to draw.
		var g := Visitor.new()
		g.setup(Game.map.entrance_cell, Game.next_visitor_number(), "Adult")
		Game.entities.add_child(g)
		Game.visitors.append(g)
		g.state = Visitor.S.PAUSE
		g._wait = 600.0
		hud.set_map_large(true)
		_check(is_equal_approx(mm.custom_minimum_size.x, Minimap.SIDE_LARGE), "the large map is not large")
		hud._show_advice({"map": Minimap.MODES[1]})
		_check(mm.mode == Minimap.MODES[1] and mm.is_visible_in_tree(), "Show me did not open the %s overlay" % Minimap.MODES[1])
		return
	_map_wait += 1
	if _map_wait < 45:
		return
	var mode := Minimap.MODES[_map_step]
	print("MAP %s: %d drawn (%s)" % [Minimap.MODE_NAMES[mode], mm.drawn, Minimap.LEGEND[mode]])
	_check(mm.mode == mode and mm.drawn > 0, "the %s overlay drew nothing" % mode)
	_map_step += 1
	_map_wait = 0
	if _map_step < Minimap.MODES.size():
		hud.set_map_mode(Minimap.MODES[_map_step])
		return
	hud.set_map_mode("")
	_check(mm.mode == "", "the map does not go back to the ground")
	print("MAPTEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
	get_tree().quit()


## --bookstest (with --demo): a building's books (Building.days) take a row a
## day and keep seven, the day's end closes them, they are saved, a price
## change is dated, the Finances window lists them, and the manager speaks up
## about one that loses money three days running, for the right reason.
func _run_books() -> void:
	var shop: Building = null
	for b in Game.buildings:
		if b.is_priced() and b.data.get("kind", "") == "shop":
			shop = b
			break
	if shop == null:
		_fails.append("no shop in the demo park")
		return
	var cost := shop.daily_cost()
	_check(cost > 0 and cost >= shop.daily_upkeep(), "a shop costs nothing to run")
	shop.days.clear()
	shop.income_today = cost + 300
	shop.customers += 5
	shop.refusals += 1
	_check(shop.customers_today() == 5 and shop.refusals_today() == 1, "today's customers are not counted from the day's start")
	shop.close_day()
	_check(shop.days.size() == 1 and shop.profit() == 300 and shop.income_today == 0 and shop.customers_today() == 0 and shop.income_yesterday == cost + 300,
		"closing the day: %s, profit %d" % [shop.days, shop.profit()])
	_check(shop.losing_days() == 0, "a day in profit counts as a loss")
	var kept: Dictionary = shop.to_dict()
	var days_before := shop.days.duplicate(true)
	shop.days.clear()
	shop.load_dict(kept)
	_check(shop.days == days_before, "the books are not saved (%s)" % [shop.days])

	# Three poor days nobody was turned away from: the place.
	for i in 3:
		shop.income_today = 40
		shop.customers += 1
		shop.close_day()
	var place := _losing_advice(shop)
	_check(shop.losing_days() == 3 and place.contains("location is the trouble"), "three losing days with few customers: \"%s\"" % place)
	# Three more with many turned away: the price.
	for i in 3:
		shop.income_today = 40
		shop.customers += 1
		shop.refusals += 30
		shop.close_day()
	var price := _losing_advice(shop)
	_check(price.contains("price is the trouble"), "losing days with many turned away: \"%s\"" % price)
	print("BOOKS %s costs $%d a day; advice: %s" % [shop.data["name"], cost, price])
	for i in 4:
		shop.close_day()
	_check(shop.days.size() == Building.DAYS_KEPT, "the books keep %d days" % shop.days.size())

	# The day's end closes every building's books.
	var before := shop.days[-1] as Array
	shop.income_today = 777
	Game._end_of_day()
	_check(int(shop.days[-1][0]) == 777 and before != shop.days[-1], "the end of the day does not close the books")

	# A price change is dated and saved.
	var was := shop.price
	Game.set_type_price(shop.type, was + 10)
	_check(int(Game.price_days.get(shop.type, -1)) == Game.day, "a price change is not dated")
	var game: Dictionary = Game.to_dict()
	_check((game.get("price_days", {}) as Dictionary).has(shop.type), "price-change days are not saved")
	Game.set_type_price(shop.type, was)

	# The window and the inspector build.
	var hud: Hud = main.hud
	var box := VBoxContainer.new()
	hud.add_child(box)
	hud._fill_finances(box)
	var found := false
	for node in box.find_children("*", "Button", true, false):
		found = found or (node as Button).text == String(shop.data["name"])
	_check(found, "the Finances window does not list the shop")
	var n := box.get_child_count()
	hud._building_books(box, shop)
	_check(box.get_child_count() >= n + 2 and not box.find_children("*", "BooksChart", true, false).is_empty(), "the inspector shows no history")
	box.queue_free()


func _losing_advice(b: Building) -> String:
	for item: Dictionary in Game.manager.survey():
		if String(item["id"]) == "losing:%d:%d" % [b.origin.x, b.origin.y]:
			return String(item["text"])
	return ""
