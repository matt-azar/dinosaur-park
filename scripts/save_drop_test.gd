class_name SaveDropTest
extends Node
## --savedroptest: what a load used to drop (docs/concepts/saves.md).
##
## One run, a park and then a reserve. In the park a dead goat is saved under
## "carcasses" and comes back dead and edible, a loose carnivore the papers
## have already reported does not make them again, and advice already read
## stays read (Dave's last answer too, its cell included). In the reserve the
## owner's body is set, saved to the hidden "test" slot, loaded and read back,
## including the first walk after the load. Check the tick checksum sees
## individual saved changes but ignores the walking body. Prints SAVEDROPTEST PASS.

var main: Node
var failures: Array[String] = []
var _done := false


func _init(m: Node) -> void:
	main = m


func _ready() -> void:
	# Needs and the day must not move between the save and the read-back.
	Game.speed = 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)


func _finish() -> void:
	if failures.is_empty():
		print("SAVEDROPTEST PASS")
	else:
		print("SAVEDROPTEST FAIL: %s" % ", ".join(failures))
	get_tree().quit()


func _process(_delta: float) -> void:
	if _done:
		return
	var phase := String(Game.test_state.get("phase", ""))
	if phase == "" or phase == "reserve":
		if not Game.reserve:
			_done = true
			_save_carcass()
			return
		_done = true
		_save_body()
		return
	if phase == "carcass":
		_done = true
		_check_carcass()
		return
	if phase == "body":
		_done = true
		_check_body()


## A dead goat, saved on its own and not among the living.
func _save_carcass() -> void:
	var stand := _find_stand()
	if stand == ParkMap.NO_CELL or Game.livestock == null:
		failures.append("no ground for a carcass")
		_finish()
		return
	var goat := Stock.new()
	goat.kind = "goat"
	goat.growth = 1.0
	goat.age = 3.0
	goat.male = false
	goat.number = 7
	goat.place(Game.map.cell_center(stand))
	goat.heading = 0.8
	goat.dead = true
	goat._k.stock_die(goat.row)
	goat.meat = 12.5
	goat.cause = "shot"
	goat.vulture_t = 4.0
	goat._dead_time = 20.0
	Game.entities.add_child(goat)
	Game.livestock.animals.append(goat)
	Game.livestock.carcasses.append(goat)
	Game.livestock._counter = maxi(Game.livestock._counter, goat.number)
	var spot := stand + Vector2i(12, 0)
	if not _open(spot):
		spot = stand + Vector2i(0, 10)
	var hunter := BuildTool.spawn_dino("deinonychus", spot, 1.0, 1.0)
	hunter.loose = true
	hunter.fight_cool = 12.5
	hunter._hunt_rest = 8.0
	hunter.dart_dose = 0.4
	hunter.dart_in = 3.5
	hunter._dart_sleep = 40.0
	hunter.sleep_left = 25.0
	hunter.darted = true
	hunter.water_habitat.mode = "wade"
	Game.marketing._known = true
	Game.marketing.shown[hunter.species] = true
	Game.marketing._loose_seen[hunter.number] = true
	Game.marketing.reputation = 40.0
	Game.manager.seen = {"fee": true, "housing:lodge": true}
	Game.paleo.seen = {"dig": true}
	Game.manager.asked = [{
		"q": "Where is the gate?",
		"text": "The entrance is the south gate.",
		"show": {"cell": Vector2i(4, 9), "window": "map"},
		"advice": "entrance",
		"intent": "where",
		"conf": 0.8,
		"sure": true,
	}]
	_check_checksum(goat, hunter)
	if not failures.is_empty():
		_finish()
		return
	Game.test_state["loose"] = hunter.number
	Game.test_state["phase"] = "carcass"
	if not SaveSystem.save("test"):
		failures.append("the carcass save was not written")
		_finish()
		return
	SaveSystem.load_slot("test", get_tree())


func _check_checksum(goat: Stock, hunter: Dinosaur) -> void:
	var before: String = main._checksum()
	goat.meat -= 1.0
	_check(main._checksum() != before, "checksum sees remaining meat")
	goat.meat += 1.0
	hunter.fight_cool = 0.0
	_check(main._checksum() != before, "checksum sees fight cooldown")
	hunter.fight_cool = 12.5
	hunter.water_habitat.mode = ""
	_check(main._checksum() != before, "checksum sees water mode")
	hunter.water_habitat.mode = "wade"
	Game.marketing._loose_seen.erase(hunter.number)
	_check(main._checksum() != before, "checksum sees escape coverage")
	Game.marketing._loose_seen[hunter.number] = true
	Game.manager.seen.erase("fee")
	_check(main._checksum() != before, "checksum sees read advice")
	Game.manager.seen["fee"] = true
	_check(main._checksum() == before, "checksum ignores dictionary insertion order")


func _check_carcass() -> void:
	var saved := SaveSystem.read("test")
	var stock: Dictionary = saved.get("livestock", {})
	var living: Array = stock.get("animals", [])
	var filed: Array = stock.get("carcasses", [])
	var among := false
	for row in living:
		if row is Array and row.size() > 0 and String(row[0]) == "goat":
			among = true
	_check(not among, "the dead goat is not saved among the living")
	_check(filed.size() == 1 and filed[0] is Dictionary and is_equal_approx(float(filed[0].get("meat", 0.0)), 12.5), "the save keeps one carcass with its meat")
	var goat: Stock = null
	for a in Game.livestock.animals:
		if a.dead and a.kind == "goat" and a.number == 7:
			goat = a
	_check(goat != null and goat.dead and is_equal_approx(goat.meat, 12.5) and goat.cause == "shot", "the goat is back, dead, shot, with 12.5 kg on it")
	if goat != null:
		_check(is_equal_approx(goat.vulture_t, 4.0) and is_equal_approx(goat._dead_time, 20.0), "the vultures' time and how long it has lain")
		_check(Game.livestock.carcasses.has(goat), "it is a carcass the park still counts")
		_check(Carcass.nearest(goat.position, Carcass.ANY, 4.0, Carcass.STOCK) == goat, "a carnivore can still find it")
		var pack := Game.player.pack
		Camp.cut_meat(Game.player, goat)
		_check(int(pack["raw"]) == 2 and is_equal_approx(goat.meat, 12.5 - 2.0 * Camp.PORTION_KG), "the owner can still cut meat from it")
	var number := int(Game.test_state.get("loose", -1))
	var seen: Array = (saved.get("marketing", {}) as Dictionary).get("loose_seen", [])
	var filed_seen := false
	for n in seen:
		if int(n) == number:
			filed_seen = true
	_check(filed_seen, "the save remembers the papers already ran")
	_check(Game.marketing._loose_seen.has(number), "the load remembers it too")
	var hunter: Dinosaur = null
	for d in Game.dinosaurs:
		if d.number == number:
			hunter = d
			d.loose = true
	if hunter != null:
		_check(is_equal_approx(hunter.fight_cool, 12.5) and is_equal_approx(hunter._hunt_rest, 8.0), "the fight cooling off and the rest after a hunt")
		_check(is_equal_approx(hunter.dart_dose, 0.4) and is_equal_approx(hunter.dart_in, 3.5) and is_equal_approx(hunter._dart_sleep, 40.0) and hunter.darted and hunter.state == Dinosaur.State.SLEEP, "a darted sleeper stays down")
		_check(hunter.water_habitat.mode == "wade", "it was wading")
	var rep := Game.marketing.reputation
	var headlines := Game.marketing.press.size()
	if hunter != null:
		Game.marketing._watch()
	_check(hunter != null and Game.marketing._loose_seen.has(number) and is_equal_approx(Game.marketing.reputation, rep) and Game.marketing.press.size() == headlines, "the papers do not run again for a dinosaur already loose")
	var mgr: Dictionary = saved.get("manager", {})
	var seen_file: Dictionary = mgr.get("seen", {})
	_check(bool(seen_file.get("fee", false)) and bool(seen_file.get("housing:lodge", false)), "the save remembers advice already read")
	var asked_file: Array = mgr.get("asked", [])
	var cell_ok := false
	if asked_file.size() == 1 and asked_file[0] is Dictionary:
		var show: Dictionary = (asked_file[0] as Dictionary).get("show", {})
		var cell: Variant = show.get("cell", [])
		cell_ok = cell is Array and (cell as Array).size() == 2 and int((cell as Array)[0]) == 4 and int((cell as Array)[1]) == 9 and String(show.get("window", "")) == "map"
	_check(cell_ok, "Dave's answer saves the cell as two numbers")
	var paleo_seen: Dictionary = (saved.get("paleo", {}) as Dictionary).get("seen", {})
	_check(bool(paleo_seen.get("dig", false)), "the paleontologist's read advice is saved too")
	_check(Game.manager.seen.has("fee") and Game.manager.seen.has("housing:lodge") and Game.paleo.seen.has("dig"), "a load remembers what was already read")
	var back: Dictionary = Game.manager.asked[0] if Game.manager.asked.size() == 1 else {}
	var back_show: Dictionary = back.get("show", {})
	_check(String(back.get("q", "")) == "Where is the gate?" and String(back.get("advice", "")) == "entrance" and bool(back.get("sure", false)) and is_equal_approx(float(back.get("conf", 0.0)), 0.8) and back_show.get("cell", Vector2i.ZERO) == Vector2i(4, 9) and String(back_show.get("window", "")) == "map", "Dave's last answer is back, and Show me still points at the cell")
	Game.manager.items.clear()
	Game.manager.items.append({"id": "fee", "kind": "fee", "prio": 2, "score": 1.0, "title": "Fee", "text": "Fee", "action": {}, "show": {}})
	Game.manager.items.append({"id": "fresh", "kind": "staff", "prio": 3, "score": 1.0, "title": "Fresh", "text": "Fresh", "action": {}, "show": {}})
	_check(Game.manager.unseen_count() == 1, "advice already read does not light the badge again")
	if not failures.is_empty():
		_finish()
		return
	Game.test_state["phase"] = "reserve"
	Game.pending_reserve = true
	Game.pending_load = {}
	Loading.reload(get_tree())


## A dry cell with nothing built on it, or NO_CELL.
func _open(c: Vector2i) -> bool:
	var map := Game.map
	return map.in_bounds(c) and map.is_walkable(c) and not map.is_water(c) and map.building_at(c) == null


func _find_stand() -> Vector2i:
	var map := Game.map
	for z in range(8, map.n - 16):
		for x in range(8, map.n - 16):
			var c := Vector2i(x, z)
			if _open(c) and _open(c + Vector2i(0, 10)) and _open(c + Vector2i(6, 0)) and _open(c + Vector2i(7, 1)):
				return c
	return ParkMap.NO_CELL


func _save_body() -> void:
	var pl := Game.player
	if pl == null or pl.rifle == null:
		failures.append("the reserve has no owner to save")
		_finish()
		return
	var stand := _find_stand()
	if stand == ParkMap.NO_CELL:
		failures.append("no dry ground to stand on")
		_finish()
		return
	var map := Game.map
	var before: String = main._checksum()
	pl.position = map.cell_center(stand)
	pl.heading = 1.25
	pl.hunger = 0.42
	pl.thirst = 0.55
	pl.bladder = 0.33
	pl.energy = 0.61
	pl.health = 0.77
	pl.stance = Player.Stance.CROUCH
	pl.held = "axe"
	pl.last_held = "spear"
	pl.torch_on = true
	_check(main._checksum() == before, "checksum ignores the walking body")
	pl.pack["wood"] = 2
	_check(main._checksum() != before, "checksum sees pack contents")
	var tree := stand + Vector2i(1, 0)
	var edge := Vector3i(stand.x, stand.y, 1)
	var cabin := BuildTool.spawn_building(Camp.HUT, stand + Vector2i(6, 0), 0, VenueDesign.DEFAULT, false)
	if cabin == null:
		failures.append("no cabin to leave half taken down")
		_finish()
		return
	pl.chopping = {tree: 2, edge: 1, cabin: 3}
	Game.test_state["expect"] = {
		"cell": [stand.x, stand.y],
		"x": snappedf(pl.position.x, 0.01), "z": snappedf(pl.position.z, 0.01),
		"heading": 1.25,
		"hunger": 0.42, "thirst": 0.55, "bladder": 0.33, "energy": 0.61, "health": 0.77,
		"stance": int(Player.Stance.CROUCH), "held": "axe", "last_held": "spear", "torch": true,
		"tree": [tree.x, tree.y, 2], "fence": [edge.x, edge.y, edge.z, 1],
		"origin": [cabin.origin.x, cabin.origin.y, 3],
	}
	Game.test_state["phase"] = "body"
	if not SaveSystem.save("test"):
		failures.append("the save was not written")
		_finish()
		return
	SaveSystem.load_slot("test", get_tree())


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.002


func _check_body() -> void:
	var pl := Game.player
	var ex: Dictionary = Game.test_state.get("expect", {})
	if pl == null or ex.is_empty():
		failures.append("nothing to read back")
		_finish()
		return
	var cell := Vector2i(int(ex["cell"][0]), int(ex["cell"][1]))
	_check(Game.map.world_to_cell(pl.position) == cell, "he stands on the saved cell")
	_check(_near(pl.position.x, float(ex["x"])) and _near(pl.position.z, float(ex["z"])), "his place on the ground")
	_check(_near(pl.heading, float(ex["heading"])), "the way he faced")
	_check(_near(pl.hunger, float(ex["hunger"])) and _near(pl.thirst, float(ex["thirst"])) and _near(pl.bladder, float(ex["bladder"])), "hunger, thirst and bladder")
	_check(_near(pl.energy, float(ex["energy"])) and _near(pl.health, float(ex["health"])), "energy and health")
	_check(int(pl.stance) == int(ex["stance"]), "crouching, as he was")
	_check(pl.held == String(ex["held"]) and pl.last_held == String(ex["last_held"]), "the axe in hand, the spear set aside")
	_check(pl.torch_on == bool(ex["torch"]), "the torch still lit")
	var tree := Vector2i(int(ex["tree"][0]), int(ex["tree"][1]))
	var edge := Vector3i(int(ex["fence"][0]), int(ex["fence"][1]), int(ex["fence"][2]))
	var origin := Vector2i(int(ex["origin"][0]), int(ex["origin"][1]))
	var cabin: Building = null
	for b in Game.buildings:
		if is_instance_valid(b) and b.origin == origin:
			cabin = b
			break
	_check(cabin != null and int(pl.chopping.get(tree, -1)) == int(ex["tree"][2]) and int(pl.chopping.get(edge, -1)) == int(ex["fence"][3]) and int(pl.chopping.get(cabin, -1)) == int(ex["origin"][2]), "half-felled tree, fence and cabin")
	# The camera would stand him where it looks. The first walk puts him back.
	var back := pl.position
	var face := pl.heading
	var rig: CameraRig = main.rig
	rig.follow = null
	rig.target = Game.map.cell_center(Vector2i(Game.map.n - 8, Game.map.n - 8))
	rig._set_mode("third")
	_check(_near(pl.position.x, back.x) and _near(pl.position.z, back.z), "the first walk keeps where he was")
	_check(absf(angle_difference(pl.heading, face)) < 0.01, "the first walk keeps the way he faced")
	# Once only: the next walk follows the camera, and does not pull him back.
	rig._set_mode("orbit")
	rig.follow = null
	rig.target = Game.map.cell_center(Vector2i(Game.map.n - 8, Game.map.n - 8))
	rig._set_mode("third")
	_check(Vector2(pl.position.x, pl.position.z).distance_to(Vector2(back.x, back.z)) > 8.0, "a later walk is not pulled back to the saved spot")
	_finish()
