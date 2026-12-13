class_name BreedTest
extends Node
## --demo --speed=4 --breedtest: dinosaurs breeding and growing old in a park
## (Matt, 2026-12-13), by the reserve's rules (`Wildlife`). Lifespans are the
## reserve's, cut by an incomplete genome; a content female with a fertile
## male in her exhibit lays; a spayed one, or one whose males are all
## neutered, does not; her exhibit's room caps the clutch and then stops her;
## the hatchlings come out in her exhibit with the park's genome and their
## parents' traits; a nest left outside any exhibit goes to the hatchery;
## a park saved before lifespans changed gets ages that fit; the very old slow
## down; the inspector shows it all; and a ranger spays one when asked, for
## its price. A holding pen out of the guests' sight is off display: its
## animals draw nothing, are no species on show and get no "shows poorly"
## advice, until a path runs past it. Past its species' preferred group an
## exhibit's further animals draw ParkSim.EXTRA_DRAW of the one before, and
## only a species' first hatchling gets the whole crowd bonus. Surplus
## dinosaurs and waiting hatchlings sell for a tenth of their egg (Matt,
## 2026-12-13), from the inspector, the hatchery and the Dinosaurs window's
## list, each with a second click, and a loose or dead one cannot be sold;
## nests of eggs are picked, moved and sold, and the list spays.
## Prints `BREEDTEST PASS`.

var main: Node
var failures: Array[String] = []
var _frame := 0
var _step := 0
var _patient: Dinosaur
var _staff_work := 0.0
var _wait := 0


func _init(m: Node = null) -> void:
	main = m


func _process(_delta: float) -> void:
	_frame += 1
	if _step == 0 and _frame >= 20:
		_step = 1
		_lifespans()
		_draw_rank()
		_breeding()
		_old_save()
		_holding_pen()
		_selling()
		_ask_ranger()
	elif _step == 1:
		_wait += 1
		if is_instance_valid(_patient) and _patient.sterile:
			var paid := _spent() - _staff_work
			_check(paid >= float(Game.spay_cost(_patient.species)) - 0.5, "the spay was paid for (%.0f of $%d)" % [paid, Game.spay_cost(_patient.species)])
			_check(not _patient.spay_wanted, "the wish is cleared once done")
			_finish()
		elif _wait > 6000:
			_check(false, "a ranger spayed the animal asked for")
			_finish()


func _finish() -> void:
	_step = 2
	print("BREEDTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


## Past a species' preferred group in one exhibit, each further animal draws
## EXTRA_DRAW of the one before; a species' first hatchling gets the whole
## crowd bonus, each after it EXTRA_DRAW of the one before (Matt, 2026-12-13).
func _draw_rank() -> void:
	var c := _pen_cell()
	var herd := _herd()
	if herd.is_empty():
		_check(false, "an Edmontosaurus herd to crowd")
		return
	var most := ParkSim.group_most(herd[0])
	var extra: Array[Dinosaur] = []
	while herd.size() + extra.size() < most + 3:
		extra.append(BuildTool.spawn_dino("edmontosaurus", c, 1.0, 1.0))
	Exhibit.clear()
	var got := {}
	for row: Array in ParkSim.report()["dinos"]:
		got[String(row[0])] = float(row[1])
	var ws: Array = []
	var have := 0.0
	for d in Game.dinosaurs:
		if d.species != "edmontosaurus" or d.dead or d.loose or d.exhibit_region() != herd[0].exhibit_region():
			continue
		var card := Exhibit.of_dino(d)
		ws.append(d.wow() * (1.0 if card == null else card.draw()))
		have += float(got.get(d.display_name, 0.0))
	ws.sort()
	ws.reverse()
	var want := 0.0
	var plain := 0.0
	for i in ws.size():
		plain += float(ws[i])
		want += float(ws[i]) * (1.0 if i < most else pow(ParkSim.EXTRA_DRAW, i - most + 1))
	_check(ws.size() == most + 3, "the herd is three past its group of %d (%d)" % [most, ws.size()])
	_check(absf(have - want) < 0.01 * maxf(1.0, want) and have < plain - 0.01, "past its group the herd draws %.2f, by rank %.2f, plain %.2f" % [have, want, plain])
	for d in extra:
		_drop(d)
	Exhibit.clear()
	# Hatchlings: none of a species alive gets the whole bonus, then 0.7 each.
	var sp := ""
	for s: String in ["thescelosaurus", "ankylosaurus", "quetzalcoatlus", "stegosaurus"]:
		var any := false
		for d in Game.dinosaurs:
			if d.species == s and not d.dead:
				any = true
		if not any:
			sp = s
			break
	_check(sp != "", "a species with none in the demo")
	if sp == "":
		return
	var first := BuildTool.spawn_dino(sp, c, 1.0, 0.1)
	var second := BuildTool.spawn_dino(sp, c, 1.0, 0.1)
	var third := BuildTool.spawn_dino(sp, c, 1.0, 0.1)
	_check(is_equal_approx(first.buzz, 1.0) and is_equal_approx(second.buzz, ParkSim.EXTRA_DRAW) and is_equal_approx(third.buzz, ParkSim.EXTRA_DRAW * ParkSim.EXTRA_DRAW), "hatchlings' crowd bonus 1, 0.7, 0.49 (%.2f %.2f %.2f)" % [first.buzz, second.buzz, third.buzz])
	_check(first.wow() > second.wow() and second.wow() > third.wow() and third.wow() > float(first.data["wow"]), "each later hatchling draws less, but more than an adult")
	_check(is_equal_approx(float(third.to_dict().get("buzz", 0.0)), third.buzz), "the share is saved")
	for d in [first, second, third]:
		_drop(d)


## Selling (Matt, 2026-12-13): a tenth of the egg's price, booked as
## "Dinosaur sales"; the animal is gone at once. The inspector's and the
## hatchery's buttons ask for a second click.
func _selling() -> void:
	var r := Game.research
	for sp: String in Game.SPECIES:
		if Game.sale_price(sp) * 10 != int(Game.SPECIES[sp]["cost"]):
			_check(false, "%s sells for a tenth of its egg ($%d of $%d)" % [sp, Game.sale_price(sp), int(Game.SPECIES[sp]["cost"])])
	_check(Game.sale_price("edmontosaurus") == 600 and Game.sale_price("tyrannosaurus") == 3400, "an Edmontosaurus sells for $600, a Tyrannosaurus for $3,400")
	_check(not Game.INCOME_CATEGORIES.has("Dinosaur sales"), "a sale is not operating income")
	var c := _pen_cell()
	var d := BuildTool.spawn_dino("tyrannosaurus", c, 1.0, 1.0)
	var money := Game.money
	var booked := int(Game.finance_today.get("Dinosaur sales", 0))
	var count := Game.alive_dinosaurs()
	# Its exhibit's card and breeding group, kept between ticks, list it now
	# (Matt's crash of 2026-12-13: the card outlived the sale).
	var mate := _herd()[0]
	Exhibit.clear()
	var card := Exhibit.of_dino(mate)
	Game.wildlife._count_pens(true)
	_check(card != null and card.animals.has(d) and Game.wildlife.group_of(d).has(d), "the exhibit's card and group list it before the sale")
	ParkSim.list_shows()
	if not ParkSim.shows.has(d):
		ParkSim.shows.append(d)
	_check(r.sell_problem(d) == "" and r.sell(d), "a dinosaur in an exhibit can be sold")
	var after := Exhibit.of_dino(mate)
	_check(after != card and after != null and not after.animals.has(d), "the sold animal's exhibit card is made again without it")
	for key: String in Exhibit.SCORES:
		after.cause(key)   # (crashed when the card kept the freed animal)
	var kept := false
	for o: Variant in Game.wildlife.group_of(mate):
		kept = kept or not is_instance_valid(o)
	for g: Array in Game.wildlife._pens.values():
		for o: Variant in g:
			kept = kept or not is_instance_valid(o)
	_check(not kept and not ParkSim.shows.has(d), "no breeding group or show list keeps the sold animal")
	if main != null:
		Game.select(mate)
		main.hud._update_info()
		Game.select(null)
	_check(Game.money == money + 3400 and int(Game.finance_today.get("Dinosaur sales", 0)) == booked + 3400, "the sale is paid and booked ($%d)" % (Game.money - money))
	_check(not Game.dinosaurs.has(d) and Game.alive_dinosaurs() == count - 1, "a sold dinosaur leaves the park")
	# Loose or dead: not for sale.
	var loose := BuildTool.spawn_dino("edmontosaurus", c, 1.0, 1.0)
	loose.loose = true
	money = Game.money
	_check(r.sell_problem(loose) != "" and not r.sell(loose) and Game.dinosaurs.has(loose) and Game.money == money, "a loose dinosaur cannot be sold")
	loose.loose = false
	loose.die("test")
	_check(r.sell_problem(loose) != "" and not r.sell(loose) and Game.money == money, "a dead one cannot be sold")
	Game.livestock.bodies.erase(loose)
	_drop(loose)
	# A waiting hatchling.
	r.hatchlings.append("triceratops")
	var waiting := r.ready_count("triceratops")
	_check(r.sell_hatchling("triceratops") and r.ready_count("triceratops") == waiting - 1 and Game.money == money + Game.sale_price("triceratops"), "a waiting hatchling can be sold")
	while r.ready_count("triceratops") > 0:
		r.take_ready("triceratops")
	money = Game.money
	_check(not r.sell_hatchling("triceratops") and Game.money == money, "no hatchling waiting, nothing sold")
	if main == null:
		return
	# The inspector's button: the first click asks, the second sells.
	var hud: Node = main.hud
	var e := BuildTool.spawn_dino("stegosaurus", c, 1.0, 1.0)
	Game.select(e)
	hud._update_info()
	var b := _find_button(hud._info_body, "Sell  $1,100")
	_check(b != null, "the inspector has a Sell button with the price")
	money = Game.money
	if b != null:
		b.pressed.emit()
		_check(Game.dinosaurs.has(e) and _find_button(hud._info_body, "Click again to sell") != null, "the first click only asks")
		var again := _find_button(hud._info_body, "Click again to sell")
		if again != null:
			again.pressed.emit()
		_check(not Game.dinosaurs.has(e) and Game.money == money + 1100 and Game.selected == null, "the second click sells it")
	if Game.dinosaurs.has(e):
		_drop(e)
	# The hatchery's button.
	r.hatchlings.append("triceratops")
	hud.open_window("dinos")
	var hb := _find_button(hud._window_body, "Sell  $%s" % Hud.thousands(Game.sale_price("triceratops")))
	_check(hb != null, "the hatchery has a Sell button for a waiting hatchling")
	if hb != null:
		hb.pressed.emit()
		var sure := _find_button(hud._window_body, "Click again to sell")
		if sure != null:
			sure.pressed.emit()
		_check(sure != null and r.ready_count("triceratops") == 0, "two clicks sell the hatchling")
	while r.ready_count("triceratops") > 0:
		r.take_ready("triceratops")
	hud._toggle_window("dinos")
	_nests_and_list()


## Nests (Matt, 2026-12-13: "move/sell eggs in exhibits"): picked by a click,
## moved with the dinosaurs' Move (no helicopter needed, while a dinosaur
## needs one: Matt, same day), sold at a dinosaur's price an egg; and
## the Dinosaurs window's list sells and spays (same day).
func _nests_and_list() -> void:
	var w := Game.wildlife
	var r := Game.research
	var c := _pen_cell()
	var p := Game.map.cell_center(c)
	var nest := {"species": "edmontosaurus", "x": p.x, "z": p.z, "eggs": 3, "left": 2.0, "band": 0, "mother": -1, "sire": -1, "genes": []}
	w.nests.append(nest)
	w._draw_nests()
	var top := p + Vector3(0, 60, 0)
	var picked := w.pick_nest(top, Vector3.DOWN, INF)
	_check(picked != null and is_same(picked.data, nest), "a click above a nest picks it")
	_check(w.pick_nest(top + Vector3(8, 0, 0), Vector3.DOWN, INF) == null, "a click beside it does not")
	# Moved like a sleeping dinosaur: Move, then a right-click.
	var bt: BuildTool = main.build_tool if main != null else null
	var to := ParkMap.NO_CELL
	for k in 30:
		var o := c + Vector2i(k % 6 - 3, k / 6 - 2)
		if o != c and Game.map.is_walkable(o) and Game.map.region_of(o) == Game.map.region_of(c):
			to = o
			break
	if bt != null and to != ParkMap.NO_CELL:
		# With no helicopter (Matt, same day): a nest still moves, a dinosaur
		# does not, and its Move button is grayed out with the reason.
		var pads: Array[Building] = []
		for b in Game.buildings:
			if b.data.get("kind", "") == "helipad":
				pads.append(b)
		for b in pads:
			Game.buildings.erase(b)
		_check(not Game.medical.has_helicopter(), "no helipad left (%d put aside)" % pads.size())
		var money := Game.money
		bt.start_move(picked)
		bt._hover_cell = to
		bt._place_move()
		_check(picked.cell() == to and Game.money == money - Game.MOVE_COST and bt.tool == "select", "a nest is moved for $%d with no helicopter" % Game.MOVE_COST)
		var sleeper := BuildTool.spawn_dino("stegosaurus", c, 1.0, 1.0)
		sleeper.state = Dinosaur.State.SLEEP
		Game.select(sleeper)
		main.hud._update_info()
		var move := _find_button(main.hud._info, "Move  $%d" % Game.MOVE_COST)
		_check(move != null and move.disabled and move.tooltip_text == BuildTool.NO_HELICOPTER, "a sleeping dinosaur's Move is grayed out with no helicopter")
		money = Game.money
		bt.start_move(sleeper)
		bt._hover_cell = to
		bt._place_move()
		_check(sleeper.cell() != to and Game.money == money and bt.tool == "select", "and a dinosaur is not moved")
		for b in pads:
			Game.buildings.append(b)
		var pad: Building = null
		if pads.is_empty():
			pad = BuildTool.spawn_building("helipad", main._dry_spot(0, 5, 0, 5, 1.0))
		main.hud._update_info()
		move = _find_button(main.hud._info, "Move  $%d" % Game.MOVE_COST)
		_check(move != null and not move.disabled, "with a Helipad it is not")
		bt.start_move(sleeper)
		bt._hover_cell = to
		bt._place_move()
		_check(sleeper.cell() == to and Game.money == money - Game.MOVE_COST, "and the helicopter moves it")
		Game.select(null)
		_drop(sleeper)
		if pad != null:
			BuildTool.demolish(pad)
	# Sold: three eggs at a tenth of the egg each.
	var money := Game.money
	_check(r.sell_nest(picked) and Game.money == money + 3 * Game.sale_price("edmontosaurus") and w.nest_index(nest) < 0 and not picked.exists(), "a nest sells for its eggs ($%d)" % (Game.money - money))
	_check(not r.sell_nest(picked), "a sold nest is not sold twice")
	if main == null:
		return
	var hud: Node = main.hud
	Game.select(picked)
	hud._update_info()
	_check(not hud._info.visible, "a gone nest's panel closes")
	# The Dinosaurs window's list: Spay, then Sell with a second click, and a nest's Move and Sell.
	var f := BuildTool.spawn_dino("stegosaurus", c, 1.0, 1.0)
	f.male = false
	var nest2 := {"species": "edmontosaurus", "x": p.x, "z": p.z, "eggs": 2, "left": 2.0, "band": 0, "mother": -1, "sire": -1, "genes": []}
	w.nests.append(nest2)
	hud.open_window("dinos")
	var row := _row_of(hud._window_body, f.display_name)
	_check(row != null and _find_button(row, "Spay") != null and _find_button(row, "Sell") != null, "the list has Spay and Sell on an animal's row")
	var nest_row := _row_of(hud._window_body, "Edmontosaurus nest, 2 eggs")
	_check(nest_row != null and _find_button(nest_row, "Move") != null and _find_button(nest_row, "Sell") != null, "the list has a nest's row with Move and Sell")
	_check(Game.staff.ranger_count() > 0, "the demo has rangers to send")
	if row != null and Game.staff.ranger_count() > 0:
		_find_button(row, "Spay").pressed.emit()
		var after := _row_of(hud._window_body, f.display_name)
		_check(f.spay_wanted and after != null and _find_button(after, "Spay") == null and _find_button(after, "Keep") == null and _row_of(after, "Spaying") != null, "Spay in the list sends a ranger, with no undo (Matt)")
		f.spay_wanted = false
	money = Game.money
	if row != null:
		_find_button(_row_of(hud._window_body, f.display_name), "Sell").pressed.emit()
		_check(Game.dinosaurs.has(f) and _find_button(_row_of(hud._window_body, f.display_name), "Sure?") != null, "the list's Sell asks first")
		_find_button(_row_of(hud._window_body, f.display_name), "Sure?").pressed.emit()
		_check(not Game.dinosaurs.has(f) and Game.money == money + Game.sale_price("stegosaurus"), "and sells on the second click")
	if Game.dinosaurs.has(f):
		_drop(f)
	w.remove_nest(nest2)
	hud._toggle_window("dinos")


## The table row (or anything) holding a label with this text.
func _row_of(root: Node, text: String) -> Control:
	for k in root.get_children():
		if k is Label and (k as Label).text == text:
			var up: Node = k
			while up != null and not (up is PanelContainer):
				up = up.get_parent()
			return up as Control
		var inner := _row_of(k, text)
		if inner != null:
			return inner
	return null


func _find_button(root: Node, text: String) -> Button:
	for k in root.get_children():
		if k is Button and (k as Button).text == text:
			return k
		var inner := _find_button(k, text)
		if inner != null:
			return inner
	return null


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("BREEDTEST failed: ", what)


func _spent() -> float:
	return absf(float(Game.finance_today.get("Staff work", 0.0)))


# --- Lifespans -----------------------------------------------------------------

func _lifespans() -> void:
	var c := _pen_cell()
	var d := BuildTool.spawn_dino("edmontosaurus", c, 1.0, 1.0)
	var life: Array = Wildlife.ECO["edmontosaurus"]["life"]
	_check(d.lifespan() >= float(life[0]) and d.lifespan() <= float(life[1]), "a whole genome lives the reserve's days (%.1f)" % d.lifespan())
	var whole := d.lifespan()
	d.genome = 0.5
	_check(absf(d.lifespan() - whole * Wildlife.GENOME_LIFE_LOW) < 0.01, "half a genome lives %.0f%% of it" % (Wildlife.GENOME_LIFE_LOW * 100.0))
	d.genome = 0.75
	_check(absf(d.lifespan() - whole * 0.7) < 0.01, "three quarters of a genome lives 70%")
	d.genome = 1.0
	d.age = whole * 0.95
	_check(d.vigor() < 0.9, "the very old slow down in a park (%.2f)" % d.vigor())
	d.age = whole * 0.5
	_check(d.vigor() > 0.99, "a dinosaur in its prime does not")
	_drop(d)


func _drop(d: Dinosaur) -> void:
	d.remove()


# --- Breeding ------------------------------------------------------------------

## A walkable cell of the demo's plant-eaters' exhibit.
func _pen_cell() -> Vector2i:
	for d in Game.dinosaurs:
		if d.species == "edmontosaurus" and not d.dead and Game.map.is_exhibit(d.exhibit_region()):
			return d.cell()
	return ParkMap.NO_CELL


func _herd() -> Array[Dinosaur]:
	var out: Array[Dinosaur] = []
	var r := Game.map.region_of(_pen_cell())
	for d in Game.dinosaurs:
		if d.species == "edmontosaurus" and not d.dead and d.exhibit_region() == r:
			out.append(d)
	return out


func _ready_to_lay(d: Dinosaur, male: bool) -> void:
	d.male = male
	d.growth = 1.0
	d.hunger = 0.0
	d.thirst = 0.0
	d.health = 1.0
	d.comfort = 0.9
	d.sterile = false
	d.age = d.lifespan() * 0.3


func _breeding() -> void:
	var w := Game.wildlife
	var herd := _herd()
	_check(herd.size() >= 4, "the demo's Edmontosaurus herd is there (%d)" % herd.size())
	if herd.size() < 4:
		return
	var f := herd[0]
	var f2 := herd[1]
	var m := herd[2]
	var m2 := herd[3]
	_ready_to_lay(f, false)
	_ready_to_lay(f2, false)
	_ready_to_lay(m, true)
	_ready_to_lay(m2, true)
	m.position = f.position + Vector3(3, 0, 0)
	m2.position = f.position + Vector3(-3, 0, 0)
	w._count_pens(true)
	_check(w.group_of(f).size() == herd.size(), "her group is her species in her exhibit (%d)" % w.group_of(f).size())
	var room := w.pen_room(f)
	_check(room > 0, "the demo's exhibit has room for young (%d)" % room)
	_check(w.breeding_block(f) == "", "a content female with a male near breeds (%s)" % w.breeding_block(f))
	# Spayed, or only neutered males: no clutch.
	f2.sterile = true
	_check(w.breeding_block(f2) == "Spayed", "a spayed female does not breed")
	m.sterile = true
	m2.sterile = true
	_check(w.breeding_block(f).contains("neutered"), "with every male neutered she does not breed (%s)" % w.breeding_block(f))
	m.sterile = false
	m2.sterile = false
	f.comfort = 0.2
	_check(w.breeding_block(f) == "Too unhappy to breed", "an unhappy female does not breed")
	f.comfort = 0.9
	var loose_was := f.loose
	f.loose = true
	_check(w.breeding_block(f) == "Lays only in an exhibit", "a loose female does not breed")
	f.loose = loose_was
	# She lays: no more eggs than the exhibit has room for.
	var nests := w.nests.size()
	f.breed_t = float(Wildlife.ECO["edmontosaurus"]["breed"]) - 0.0001
	f2.breed_t = float(Wildlife.ECO["edmontosaurus"]["breed"]) - 0.0001
	w._breed(0.001)
	_check(w.nests.size() == nests + 1, "she laid a nest and the spayed one did not (%d)" % (w.nests.size() - nests))
	if w.nests.size() != nests + 1:
		return
	var nest: Dictionary = w.nests[-1]
	_check(int(nest["mother"]) == f.number and int(nest["sire"]) in [m.number, m2.number], "the nest knows its mother and father")
	_check(int(nest["eggs"]) >= 1 and int(nest["eggs"]) <= room, "the clutch fits the exhibit (%d of %d)" % [int(nest["eggs"]), room])
	_check(w.nest_region(nest) == f.exhibit_region(), "the nest is in her exhibit")
	_check(w.pen_room(f) == room - int(nest["eggs"]), "eggs take up the exhibit's room")
	# It hatches, with the park's genome for the species.
	var genome_was := float(Game.research.genome["edmontosaurus"])
	Game.research.genome["edmontosaurus"] = 0.7
	var before := Game.dinosaurs.size()
	nest["left"] = 0.0001
	w._tick_nests(0.001)
	Game.research.genome["edmontosaurus"] = genome_was
	var young: Array[Dinosaur] = []
	for k in range(before, Game.dinosaurs.size()):
		young.append(Game.dinosaurs[k])
	_check(young.size() == int(nest["eggs"]), "each egg hatched (%d of %d)" % [young.size(), int(nest["eggs"])])
	for y in young:
		_check(y.mother == f.number and y.growth < 0.01 and not y.loose, "a hatchling is young, hers and in the exhibit")
		_check(y.exhibit_region() == f.exhibit_region(), "a hatchling is in her exhibit")
		_check(absf(y.genome - 0.7) < 0.001, "a hatchling has the park's genome for its species (%.2f)" % y.genome)
		_check(y.build >= Dinosaur.TRAIT_LOW and y.build <= Dinosaur.TRAIT_HIGH, "a hatchling inherits a build in range")
		_check(not y.sterile, "a hatchling is fertile")
	# Filled to the last place: she stops.
	while w.pen_room(f) > 0 and Game.dinosaurs.size() < before + 40:
		BuildTool.spawn_dino("edmontosaurus", f.cell(), 1.0, 1.0)
		w._count_pens(true)
	_check(w.breeding_block(f) == "No room in her exhibit for young", "a full exhibit stops her (%s)" % w.breeding_block(f))
	# A nest outside any exhibit: the rangers take it to the hatchery.
	var path := Game.map.entrance_cell
	var waiting := Game.research.hatchlings.size()
	w.nests.append({"species": "edmontosaurus", "x": Game.map.cell_center(path).x, "z": Game.map.cell_center(path).z,
		"eggs": 2, "left": 0.0001, "band": 0, "mother": f.number, "sire": m.number, "genes": []})
	w._tick_nests(0.001)
	_check(Game.research.hatchlings.size() == waiting + 2, "a nest outside an exhibit goes to the hatchery")
	# Saved and read back.
	var kept := f2.to_dict()
	_check(bool(kept.get("sterile", false)) and int(kept.get("life_v", 0)) == 2, "spayed and the lifespan version are saved")
	# The inspector draws a female with a nest, a spayed one and a hatchling.
	if main != null:
		for who: Dinosaur in [f, f2, young[0] if not young.is_empty() else m]:
			Game.select(who)
			main.hud._update_info()
		Game.select(null)


## A park saved before 2026-12-13: ages far past the new lifespans.
func _old_save() -> void:
	var d := BuildTool.spawn_dino("tyrannosaurus", _pen_cell(), 0.8, 1.0)
	var saved := d.to_dict()
	saved.erase("life_v")
	saved["age"] = 4000.0
	var e := BuildTool.spawn_dino("tyrannosaurus", _pen_cell(), 0.8, 1.0, d.number + 5000)
	e.load_dict(saved)
	_check(e.age <= e.lifespan() * 0.5 + 0.001 and e.age >= e.lifespan() * 0.2 - 0.001, "an old save's animal gets an age that fits (%.1f of %.1f)" % [e.age, e.lifespan()])
	saved["life_v"] = 2
	saved["age"] = 12.0
	var g := BuildTool.spawn_dino("tyrannosaurus", _pen_cell(), 0.8, 1.0, d.number + 5001)
	g.load_dict(saved)
	_check(absf(g.age - 12.0) < 0.001, "a new save's ages are kept")
	for x: Dinosaur in [d, e, g]:
		_drop(x)


## A ranger is asked to spay the last female: the second step waits for it.
func _ask_ranger() -> void:
	var herd := _herd()
	_patient = null
	for d in herd:
		if not d.sterile and not d.male:
			_patient = d
	if _patient == null:
		_check(false, "a fertile female to spay")
		_finish()
		return
	_staff_work = _spent()
	_check(Game.staff.request_spay(_patient), "a ranger can be asked to spay her")
	_check(_patient.spay_wanted, "the wish is kept on her")


# --- A holding pen -------------------------------------------------------------

## Open ground with no guest path within `clear` cells of a `size` square.
func _quiet_ground(size: int, clear: int) -> Vector2i:
	var map := Game.map
	var mid := Vector2i(map.n / 2, 30)
	for r in range(50, 110, 6):
		for k in 24:
			var c := mid + Vector2i(roundi(cos(k * 0.26) * r), roundi(sin(k * 0.26) * r))
			if _fits(c, size, clear):
				return c
	return ParkMap.NO_CELL


func _fits(c: Vector2i, size: int, clear: int) -> bool:
	var map := Game.map
	for z in range(c.y - clear, c.y + size + clear):
		for x in range(c.x - clear, c.x + size + clear):
			var p := Vector2i(x, z)
			if not map.in_bounds(p):
				return false
			var inside := x >= c.x and x < c.x + size and z >= c.y and z < c.y + size
			if inside and (not map.is_walkable(p) or map.region_of(p) != map.region_largest):
				return false
			if map.path[map.idx_v(p)] != 0 or map.road[map.idx_v(p)] != 0:
				return false
	return true


func _holding_pen() -> void:
	var map := Game.map
	var size := 12
	var c := _quiet_ground(size, 24)
	_check(c != ParkMap.NO_CELL, "open ground for a holding pen")
	if c == ParkMap.NO_CELL or main == null:
		return
	main._fence_rect(c, c + Vector2i(size, size))
	var mid := c + Vector2i(size / 2, size / 2)
	var r := map.region_of(mid)
	_check(map.is_exhibit(r), "the holding pen is an exhibit")
	var shown_before := Game.species_on_show(true).has("triceratops")
	var d := BuildTool.spawn_dino("triceratops", mid, 1.0, 1.0)
	Exhibit.clear()
	var card := Exhibit.of(r)
	_check(card != null and not card.on_display, "a pen no guest can see is off display")
	if card == null:
		return
	_check(card.draw() == 0.0, "its animals draw no guests")
	_check(d.pen_hidden, "its animal knows it is out of sight")
	_check(not Game.species_on_show(true).has("triceratops") and not shown_before, "a species only in a holding pen is not on show")
	var advice: Array[Dictionary] = []
	Game.manager._dino_care(advice)
	for a in advice:
		_check(String(a.get("id", "")) != "exhibit:%d" % r, "Dave does not say a holding pen shows poorly")
	ParkSim.list_shows()
	_check(not ParkSim.shows.has(d), "a holding pen's animal is no show for guests")
	if main != null:
		Game.select(d)
		main.hud._update_info()
		Game.select(null)
	# A path along its fence puts it on show.
	var cells: Array[Vector2i] = []
	for x in range(c.x - 1, c.x + size + 2):
		cells.append(Vector2i(x, c.y - 1))
	map.add_paths(cells)
	Exhibit.clear()
	card = Exhibit.of(map.region_of(mid))
	_check(card != null and card.on_display and card.draw() > 0.0, "a path along the fence puts it on display")
	_check(not d.pen_hidden and Game.species_on_show(true).has("triceratops"), "and its animal is on show")
	_drop(d)
