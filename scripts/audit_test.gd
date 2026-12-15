class_name AuditTest
extends Node
## --demo --audittest: the faults the 2026-12-10 audit found stay fixed.
## One check each, run in a single frame on the demo park. Must print
## `AUDITTEST PASS`.

var main: Node
var _frame := 0
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("AUDIT %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _guest(c: Vector2i) -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	return g


func _building(kind: String) -> Building:
	for b in Game.buildings:
		if b.data.get("kind", "") == kind:
			return b
	return null


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 20:
		return
	Game.speed = 0
	Game.research.unlock_all()
	Game.money = 5000000
	var map := Game.map
	_regions(map)
	_loose_in_water(map)
	_fences(map)
	_guests(map)
	_saves(map)
	_research()
	print("AUDITTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


## No cell an animal cannot stand on is part of a region.
func _regions(map: ParkMap) -> void:
	var bad := 0
	for z in map.n:
		for x in map.n:
			var c := Vector2i(x, z)
			if map.region_of(c) >= 0 and not map.is_walkable(c):
				bad += 1
	_check(bad == 0, "every cell of a region can be stood on (%d cannot)" % bad)


func _loose_in_water(map: ParkMap) -> void:
	var gate: Vector2i = map.gates()[0]
	var d := BuildTool.spawn_dino("allosaurus", gate)
	var water := ParkMap.NO_CELL
	for r in range(1, 60):
		for dir in ParkMap.DIRS4:
			var c: Vector2i = gate + dir * r
			if map.is_water(c) and not map.is_bridge(c) and water == ParkMap.NO_CELL:
				water = c
	var was_loose := d.loose
	d.position = map.cell_center(water)
	d._update_loose()
	_check(was_loose and water != ParkMap.NO_CELL and d.loose, "a loose animal that walks into water is still loose")
	# One being carried is saved back in its exhibit.
	var pen := ParkMap.NO_CELL
	for r: int in map.region_cells:
		if map.is_exhibit(r) and pen == ParkMap.NO_CELL:
			var cells: PackedInt32Array = map.region_cells[r]
			pen = map.cell_of(cells[cells.size() / 2])
	d.home_cell = pen
	d.position = map.cell_center(gate)
	d.carried = true
	var saved := d.to_dict()
	var home := map.cell_center(pen)
	_check(pen != ParkMap.NO_CELL and is_equal_approx(float(saved["x"]), home.x) and is_equal_approx(float(saved["z"]), home.z), "an animal being carried is saved in its exhibit")
	Game.dinosaurs.erase(d)
	d.queue_free()
	# A catch job follows its exhibit when regions are numbered again.
	var v := Vehicle.new()
	v.job = {"type": "catch", "region": 99999, "home": pen}
	_check(v.catch_region() == map.region_of(pen), "a catch job knows its exhibit by a cell")
	v.free()


func _fences(map: ParkMap) -> void:
	var e := Vector3i(-1, -1, -1)
	for f in map.all_fence_edges():
		if map.edge_hp(f) > 0.0 and map.edge_kind(f) == ParkMap.FENCE_BASIC:
			e = f
			break
	if e.x < 0:
		_check(false, "the demo park has an ordinary fence section")
		return
	map.remove_fence(e, true)
	var before := Game.money
	FencePart.upgrade([e] as Array[Vector3i])
	_check(Game.money == before - BuildTool.upgrade_cost() and map.edge_hp(e) > 0.0 and map.edge_kind(e) == ParkMap.FENCE_HIGH and not map.broken.has(e),
		"upgrading a destroyed section puts it up as high-security for the one price")
	map.remove_fence(e, true)
	_check(map.repair_fence(e) and map.edge_hp(e) > 0.0, "a rebuild says it was done")


func _guests(map: ParkMap) -> void:
	var gate: Vector2i = map.gates()[0]
	var g := _guest(gate)
	g._no_food = true
	g._no_drink = true
	g._no_restroom = true
	g._no_seat = true
	for s: String in ["hunger", "thirst", "bladder", "rest"]:
		g._apply_service(s)
	_check(not (g._no_food or g._no_drink or g._no_restroom or g._no_seat), "a need seen to is no longer \"none in the park\"")
	# A safari ticket each, and the station counts its riders.
	var tour := _building("tour")
	if tour == null:
		tour = main._place_near("tour_station", gate + Vector2i(0, 8), 20)
	if tour != null:
		tour.price = 50
		g.cash = 500
		var had := tour.customers
		g.board_tour(tour)
		_check(g.cash == 450 and tour.customers == had + 1, "a safari rider pays a ticket and is counted")
		g.hidden = false
		g.state = Visitor.S.WALK
	else:
		_check(false, "a tour station to test")
	# The resort's free lounge, not its restaurant, for a tired guest.
	var resort := _building("resort")
	if resort == null:
		resort = main._place_near("resort", gate + Vector2i(0, 14), 30)
	if resort != null and not map.access_cells(resort, "visitor").is_empty():
		for b in Game.buildings:
			b.set_meta("was_broken", b.broken)
			if b != resort:
				b.broken = true
		g.position = map.cell_center(map.access_cells(resort, "visitor")[0])
		g.hunger = 0.0
		g.thirst = 0.0
		g.bladder = 0.0
		g.energy = 0.1
		g.cash = 30
		var went := g._seek_needs()
		_check(went and g._use == "rest", "a tired guest with little money rests in the resort's lounge")
		g.cash = 500
		g._seek_needs()
		_check(g._use == "rest", "one with money rests there too and is not billed a meal")
		g.staying = true
		g.room = resort
		g.plan = "bladder"
		_check(g._seek_needs() and g._goal_building == resort and g._use == "" and g.plan == "room",
			"returning to a booked room replaces the previous restroom plan")
		for b in Game.buildings:
			b.broken = bool(b.get_meta("was_broken"))
	else:
		_check(false, "a resort beside a path to test")
	# Off the paths he does not walk through a fence to get back.
	var pen := ParkMap.NO_CELL
	for r: int in map.region_cells:
		if map.is_exhibit(r) and pen == ParkMap.NO_CELL:
			var cells: PackedInt32Array = map.region_cells[r]
			pen = map.cell_of(cells[cells.size() / 2])
	var way := g._way_to_paths(pen)
	var crossed := false
	var at := pen
	for c in way:
		crossed = crossed or map.fence_between(at, c) > 0.0
		at = c
	_check(not crossed, "the way back to the paths crosses no fence (%d cells)" % way.size())
	Game.visitors.erase(g)
	g.queue_free()
	# The meat rebate is in the restaurants' books.
	var kitchen: Building = null
	for b in Game.buildings:
		if b.type == "restaurant":
			kitchen = b
	if kitchen == null:
		kitchen = main._place_near("restaurant", gate + Vector2i(6, 8), 30)
	if kitchen != null:
		Game.meat_rebate = 100
		var rows := kitchen.days.size()
		kitchen.close_day()
		var share := Game.rebate_share(kitchen)
		_check(share > 0 and int(kitchen.days[-1][3]) == kitchen.daily_cost() - share, "the meat rebate comes off a restaurant's cost for the day")
		kitchen.days.resize(rows)
		Game.meat_rebate = 0
	else:
		_check(false, "a restaurant to test")
	_check(String(Staff.ROLE_NOTES["cleaning"]).contains(str(Staff.GUESTS_PER_CLEANER)), "the Staff window's note on cleaners gives the real figure")


func _saves(map: ParkMap) -> void:
	Game._rating_sum = 9.0
	Game._rating_time = 2.0
	var rated: Array = Game.to_dict().get("rating_day", [])
	_check(rated.size() == 2 and float(rated[0]) == 9.0 and float(rated[1]) == 2.0, "the day's rating so far is saved")
	Game._rating_sum = 0.0
	Game._rating_time = 0.0
	var shop := _building("shop")
	if shop != null:
		var was := [shop.customers, shop.customers_at_fix]
		shop.customers = 300
		shop.customers_at_fix = 100
		shop.load_dict(shop.to_dict())
		_check(shop.customers_at_fix == 100, "use since the last repair survives a save")
		shop.customers = int(was[0])
		shop.customers_at_fix = int(was[1])
	else:
		_check(false, "a shop to test")
	# A kid keeps its mother.
	var stock := Game.livestock
	var mother := stock._make("goat", map.gates()[0] + Vector2i(3, 3), null)
	mother.male = false
	var born := 0
	for k in 20:
		if born == 0:
			born = stock.birth(mother)
	stock.from_dict(stock.to_dict())
	var kept := 0
	for a in stock.animals:
		if a.mother != null and a.mother.number == mother.number:
			kept += 1
	_check(born > 0 and kept == born, "young livestock keep their mother over a save (%d of %d)" % [kept, born])
	for a in stock.animals.duplicate():
		a.remove()
	var old := {"version": 2, "game": {"day": 10, "day_time": 0.0}, "manager": {"settled": {"x": 14.0}, "dismissed": {}, "posted": {}}}
	SaveSystem._migrate_v2(old)
	_check(is_equal_approx(float(old["manager"]["settled"]["x"]), 12.0), "an old save's settled advice waits half as many days")


func _research() -> void:
	var res := Game.research
	var fossils: Dictionary = res.fossils.duplicate()
	var genome: Dictionary = res.genome.duplicate()
	for sp: String in res.fossils:
		res.fossils[sp] = 0
	res.fossils["edmontosaurus"] = 2
	res.genome["edmontosaurus"] = 1.0
	res.fossils["stegosaurus"] = 3
	res.genome["stegosaurus"] = 0.48
	res.fossils["tyrannosaurus"] = 3
	res.genome["tyrannosaurus"] = 0.9
	_check(res._next_fossil() == "stegosaurus", "the lab takes the fossil nearest a milestone, duplicates last (took %s)" % res._next_fossil())
	res._lab_progress = 0.42
	var d := res.to_dict()
	res._lab_progress = 0.0
	res.from_dict(d)
	_check(is_equal_approx(res._lab_progress, 0.42), "a half-decoded fossil survives a save")
	res._lab_progress = 0.0
	for sp: String in fossils:
		res.fossils[sp] = fossils[sp]
		res.genome[sp] = genome[sp]
