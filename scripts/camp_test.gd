class_name CampTest
extends Node
## --reserve --speed=4 --camptest: living off the land in a nature reserve
## (Camp, Axe, Campfire). The tools in turn, a tree felled for wood, a fence
## section put up and chopped down again, a fire lit, meat cut from a kill,
## cooked and eaten, a fire keeping a hungry Allosaurus off him, a hut built,
## its store, sleeping safe in it, the inventory freeing the mouse, and all
## of it saved and read back.

var failures: Array[String] = []
var _stage := 0
var _t := 0.0
var _row := ParkMap.NO_CELL
var _pl: Player
var _allo: Dinosaur


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("CAMPTEST failed: ", what)


func _at(dx: int) -> Vector2i:
	return _row + Vector2i(dx, 0)


func _open_row(c: Vector2i, n: int) -> bool:
	var map := Game.map
	var h0 := Game.terrain.height_at(map.cell_center(c).x, map.cell_center(c).z)
	for k in n:
		for side in range(-3, 4):
			var q: Vector2i = c + Vector2i(k, side)
			if not map.in_bounds(q) or not map.is_walkable(q) or map.is_water(q) or map.building_at(q) != null:
				return false
			var p := map.cell_center(q)
			if absf(Game.terrain.height_at(p.x, p.z) - h0) > 3.0:
				return false
	return true


## Puts him at `c` facing +X (along the row).
func _stand(c: Vector2i) -> void:
	_pl.position = Game.map.cell_center(c)
	_pl.heading = PI * 0.5
	_pl._wet(0.016)
	_pl._swim = 0.0


func _process(delta: float) -> void:
	_t += Game.sim_dt(delta)
	var rig: CameraRig = get_parent().rig
	match _stage:
		0:
			_setup(rig)
		1:
			# The fire keeps a hungry Allosaurus off him, and away from it he is prey.
			if _t < 2.0:
				return
			_check(not _allo._valid_prey(_pl), "by a burning fire the Allosaurus leaves him be")
			_stand(_at(30))
			_check(_allo._valid_prey(_pl), "away from the fire he is prey again")
			_allo.die("old age")
			_stand(_at(0))
			_hut()
			_finish()


func _setup(rig: CameraRig) -> void:
	var map := Game.map
	for z in range(12, map.n - 12, 2):
		for x in range(12, map.n - 46, 2):
			if _open_row(Vector2i(x, z), 34):
				_row = Vector2i(x, z)
				break
		if _row != ParkMap.NO_CELL:
			break
	_check(_row != ParkMap.NO_CELL, "open ground")
	if _row == ParkMap.NO_CELL:
		_finish()
		return
	for k in range(-4, 42):
		for side in range(-4, 5):
			var q := _at(k) + Vector2i(0, side)
			if map.in_bounds(q) and map.tree[map.idx_v(q)] != 0:
				map.remove_tree(q)
	for d in Game.dinosaurs.duplicate():
		d.die("old age")
	rig.focus(map.cell_center(_at(0)))
	rig.toggle_walk()
	_pl = Game.player
	_stand(_at(0))
	# Q goes round the rifle, the axe and building.
	_check(_pl.held == "rifle" and _pl.armed(), "the rifle in his hands to start with")
	_pl.cycle_tool()
	_check(_pl.held == "axe" and not _pl.armed() and _pl.axe != null, "Q: the axe")
	# A tree in front of him falls to the axe for wood.
	map.add_tree(_at(1))
	var aim := Camp.chop_target(_pl)
	_check(aim.get("tree", ParkMap.NO_CELL) == _at(1), "the axe finds the tree in front (%s)" % str(aim))
	for k in Camp.CHOPS:
		_pl.axe.strike_now()
	_check(map.tree[map.idx_v(_at(1))] == 0, "the tree falls after %d blows" % Camp.CHOPS)
	_check(int(_pl.pack["wood"]) == Camp.TREE_WOOD, "wood for it (%d)" % _pl.pack["wood"])
	# Swinging for real lands its blow a moment later.
	map.add_tree(_at(1))
	_pl.axe.swing()
	_check(_pl.axe.busy(), "a swing is on")
	# Building: a fence section on the edge he faces, then down again with the axe.
	_pl.cycle_tool()
	_check(_pl.held == "build", "Q: building")
	# Foraging (2026-12-11): E at the tree takes a handful off his hunger and
	# off the tree's leaves, and a stripped tree gives no more.
	# Matt, 2026-12-12: about a quarter of the trees bear anything, and what is
	# picked grows back at the grass's rate.
	var bearing := 0
	var trees := 0
	for i in map.tree.size():
		if map.tree[i] != 0 and not map.is_giant(map.cell_of(i)):
			trees += 1
			if Game.wildlife.bears(map.cell_of(i)):
				bearing += 1
	_check(trees > 200 and absf(float(bearing) / trees - Wildlife.FORAGE_SHARE) < 0.05, "a quarter of the trees bear forage (%d of %d)" % [bearing, trees])
	Wildlife.all_bear = false
	var seed_was := Game.island_seed
	while Game.wildlife.bears(_at(1)) and Game.island_seed < seed_was + 40:
		Game.island_seed += 1
	_check(not Game.wildlife.bears(_at(1)) and String(_pl.target().get("survival", "")) != "forage", "a tree that bears nothing offers nothing")
	Game.island_seed = seed_was
	Wildlife.all_bear = true
	_pl.hunger = 0.6
	var ft := _pl.target()
	_check(String(ft.get("survival", "")) == "forage", "E at a bearing tree forages: " + String(ft.get("prompt", "")))
	var leaves := Game.wildlife.browse(_at(1))
	_pl.interact()
	_check(_pl.hunger < 0.6 and Game.wildlife.forage_left(_at(1)) < 0.99, "a handful eaten (hunger %.2f)" % _pl.hunger)
	_check(is_equal_approx(Game.wildlife.browse(_at(1)), leaves), "the browsers' leaves are left alone")
	for k in 6:
		Survival.forage(_pl, _at(1))
	_check(Survival.forage_tree(_pl) == ParkMap.NO_CELL, "a stripped tree is passed over")
	Game.wildlife.leaf_clock += Livestock.REGROW_DAYS * Game.DAY_LENGTH * 0.5
	_check(absf(Game.wildlife.forage_left(_at(1)) - 0.5) < 0.02 and Survival.forage_tree(_pl) == _at(1), "half grown back in half the grass's time")
	Wildlife.all_bear = false
	_pl.hunger = 0.0
	map.remove_tree(_at(1))
	_pl.chopping.clear()
	_pl.pack["wood"] = 10
	_pl.build_pick = "fence"
	var e := Camp.faced_edge(_pl)
	_check(Camp.build(_pl) and map.edge_hp(e) > 0.0, "a fence section goes up")
	_check(int(_pl.pack["wood"]) == 10 - int(Camp.COST["fence"]), "it costs its wood")
	_pl.set_held("axe")
	_check(Camp.chop_target(_pl).has("fence"), "the axe finds the fence")
	for k in Camp.FENCE_CHOPS:
		_pl.axe.strike_now()
	_check(map.edge_hp(e) <= 0.0, "the fence section comes down")
	# Short of wood, nothing is built.
	_pl.set_held("build")
	_pl.pack["wood"] = 1
	_check(not Camp.build(_pl), "nothing built without the wood")
	# A fire.
	_pl.pack["wood"] = 10
	_pl.build_pick = "fire"
	_check(Camp.build(_pl), "a fire is lit")
	var fire := Campfire.near(_pl.position, 4.0)
	_check(fire != null and fire.burning(), "it burns")
	# Meat: cut from a goat, cooked at the fire, eaten.
	var goat: Stock = Game.livestock.release_grown("goat", _at(3))
	goat.take_damage(1.0e6, _pl)
	_pl.position = goat.position + Vector3(-1.0, 0, 0)
	var t := _pl.target()
	_check(String(t.get("survival", "")) == "cut", "E cuts meat at a carcass: " + String(t.get("prompt", "")))
	_pl.interact()
	_check(int(_pl.pack["raw"]) == Camp.CUT, "raw meat in the pack (%s)" % str(_pl.pack))
	_pl.position = fire.global_position + Vector3(-1.2, 0, 0)
	t = _pl.target()
	_check(String(t.get("survival", "")) == "fire", "E at the fire: " + String(t.get("prompt", "")))
	_pl.interact()
	_check(int(_pl.pack["raw"]) == 0 and int(_pl.pack["cooked"]) == Camp.CUT, "cooked at the fire (%s)" % str(_pl.pack))
	_pl.hunger = 0.8
	Camp.eat(_pl)
	_check(absf(_pl.hunger - (0.8 - Camp.COOKED_MEAL)) < 0.01 and int(_pl.pack["cooked"]) == Camp.CUT - 1, "a cooked portion eaten")
	var before := fire.left()
	_pl.interact()
	_check(fire.left() > before, "E with no meat puts wood on the fire")
	# The inventory frees the mouse.
	_pl.pack_open = true
	_check(rig.cursor_free(), "the inventory frees the mouse")
	_pl.pack_open = false
	# The animated owner (OwnerBody) is his figure in a reserve and acts out what he does.
	_check(_pl.body != null and _pl.body.skel != null, "the animated owner is drawn in a reserve")
	if _pl.body != null:
		var was_held := _pl.held
		_pl.set_held("axe")
		_pl.axe._t = -1.0
		_pl.axe.swing()
		_check(_pl.body.acting("chop"), "a swing of the axe is acted out")
		_pl.gesture("eat")
		_check(_pl.body.acting("eat"), "eating is acted out")
		_pl.axe._t = -1.0
		_pl.set_held(was_held)
	# Moving one kind between the pack and a hut's store (the inventory's slots).
	var hut_b := Camp.hut_near(_pl.position)
	if hut_b != null:
		_pl.pack["wood"] = 12
		var st := Camp.store_of(hut_b)
		var had := int(st["wood"])
		var moved := Camp.move_kind(_pl, hut_b, "wood", true, 10)
		_check(moved == 10 and int(_pl.pack["wood"]) == 2 and int(st["wood"]) == had + 10, "a stack of wood into the hut")
		moved = Camp.move_kind(_pl, hut_b, "wood", false, 10)
		_check(moved == 10 and int(_pl.pack["wood"]) == 12, "and back")
	# A hungry Allosaurus close by.
	_allo = BuildTool.spawn_dino("allosaurus", _at(8))
	_allo.hunger = 0.6
	_stand(_at(0))
	_pl.position = fire.global_position + Vector3(-1.5, 0, 0)
	_stage = 1
	_t = 0.0


func _hut() -> void:
	var map := Game.map
	_pl.set_held("build")
	_pl.build_pick = "hut"
	_pl.pack["wood"] = 5
	_check(Camp.build_problem(_pl, "hut") != "", "a hut wants more wood")
	_pl.pack["wood"] = Camp.WOOD_MOST
	_stand(_at(16))
	var why := Camp.build_problem(_pl, "hut")
	_check(why == "", "room for a hut in front of him (%s)" % why)
	_check(Camp.build(_pl), "the hut is built")
	var hut := Camp.hut_near(_pl.position)
	_check(hut != null and hut.type == Camp.HUT, "his hut stands by him")
	if hut == null:
		return
	# Its store.
	_pl.pack["raw"] = 2
	Camp.move_store(_pl, hut, true)
	var s := Camp.store_of(hut)
	_check(int(s["raw"]) == 2 and int(_pl.pack["raw"]) == 0, "what he carries goes into the store")
	# Saved and read back: the store, the fire and his pack.
	var fires := Campfire.all.size()
	var d := JSON.parse_string(JSON.stringify(Camp.to_dict())) as Dictionary
	Camp.stores = {}
	Camp.from_dict(d)
	_check(int(Camp.store_of(hut)["raw"]) == 2, "the store is saved")
	_check(d["fires"].size() == fires and fires >= 1, "the fires are saved (%d)" % fires)
	Camp.move_store(_pl, hut, false)
	_check(int(_pl.pack["raw"]) == 2, "and taken out again")
	# The canteen and the survival record (2026-12-11).
	_pl.pack["water"] = Survival.CANTEEN
	_pl.thirst = 0.8
	Survival.sip(_pl)
	_check(int(_pl.pack["water"]) == Survival.CANTEEN - 1 and absf(_pl.thirst - (0.8 - Survival.SIP)) < 0.001, "a sip from the canteen")
	_pl.pack["water"] = 0
	_pl.thirst = 0.6
	Survival.sip(_pl)
	_check(absf(_pl.thirst - 0.6) < 0.001, "an empty canteen gives nothing")
	_pl.alive_time = Survival.HOUR * 30.0
	Survival.note_kill(_pl, "goat", 120.0)
	Survival.note_kill(_pl, "edmontosaurus", 80.0)
	_check(Survival.span(_pl.alive_time) == "1 day 6 hours", "time on foot reads " + Survival.span(_pl.alive_time))
	_check(Survival.kill_count(_pl.life_kills) == 2 and is_equal_approx(_pl.longest_shot, 120.0), "his kills and longest shot are kept")
	var rec := JSON.parse_string(JSON.stringify(Camp.to_dict())) as Dictionary
	_check(int(rec["pack"]["water"]) == 0 and float(rec["record"]["best"]) >= 0.0 and int(rec["record"]["kills"]["goat"]) == 1, "the canteen and the record are saved")
	var deaths := _pl.deaths
	_pl.pack["wood"] = 5
	_pl.pack["cooked"] = 1
	_pl.home_hut = hut
	var fell_at := _pl.global_position
	Survival.die(_pl, "of a test")
	# What he carried lies where he fell, and he comes to at his hut (2026-12-11).
	_check(not Camp.dropped.is_empty() and int(Camp.dropped["wood"]) == 5 and int(_pl.pack["wood"]) == 0, "his pack lies where he fell")
	var saved := JSON.parse_string(JSON.stringify(Camp.to_dict())) as Dictionary
	_check(saved.has("dropped") and int(saved["record"]["home"][0]) == hut.origin.x, "the dropped pack and his hut are saved")
	_check(_pl.deaths == deaths + 1 and is_equal_approx(_pl.best_alive, Survival.HOUR * 30.0) and _pl.alive_time == 0.0 \
		and _pl.life_kills.is_empty() and int(_pl.pack["water"]) == Survival.CANTEEN and _pl.most_kills == 2, "dying keeps the best and starts a new life")
	var rig: CameraRig = get_parent().rig
	if not rig.walking():
		rig.toggle_walk()
	_check(_pl.position.distance_to(hut.global_position) < 12.0, "he wakes at his hut (%.1f m off)" % _pl.position.distance_to(hut.global_position))
	_pl.position = fell_at
	var tp := _pl.target()
	_check(String(tp.get("survival", "")) == "pack", "E by the pack: " + String(tp.get("prompt", "")))
	_pl.interact()
	_check(Camp.dropped.is_empty() and int(_pl.pack["wood"]) == 5 and int(_pl.pack["cooked"]) == 1, "and he picks it up again")
	# The keys of a shooter (2026-12-11): 1-3 pick, Q swaps back, the wheel picks what to build, C and Z toggle.
	_pl.set_held("rifle")
	_pl.set_held("axe")
	_pl.swap_tool()
	_check(_pl.held == "rifle", "Q swaps back to the rifle")
	_pl.build_pick = "fence"
	_pl.cycle_build(1)
	_check(_pl.build_pick == "gate", "the next thing to build after the fence is the gate")
	_pl.toggle_crouch()
	_check(_pl.stance == Player.Stance.CROUCH, "C crouches")
	_pl.toggle_prone()
	_check(_pl.stance == Player.Stance.PRONE, "Z lies down")
	_pl.toggle_prone()
	_check(_pl.stance == Player.Stance.STAND, "and gets up")
	# Minecraft's buttons (Matt, 2026-12-12): the right mouse button builds, the left does not, Space jumps.
	_pl.set_held("build")
	_pl.build_pick = "fire"
	_pl.pack["wood"] = 5
	var lit := Campfire.all.size()
	var can := Camp.build_problem(_pl, "fire") == ""
	_pl.use_held()
	_check(Campfire.all.size() == lit, "the left button builds nothing")
	_pl.use_held(true)
	_check(not can or Campfire.all.size() == lit + 1, "the right button builds (%s)" % ("a fire" if can else "no room here"))
	if Campfire.all.size() > lit:
		Campfire.all.back().free()   # the checks after this count on the fires as they were
	_pl.toggle_crouch()
	_pl.jump()
	_check(_pl.stance == Player.Stance.STAND and _pl.leap == 0.0, "Space gets him up from a crouch")
	_pl.jump()
	var top := 0.0
	var steps := 0
	while _pl.leap > 0.0 and steps < 200:
		_pl._leap(0.02)
		top = maxf(top, _pl.leap)
		steps += 1
	_check(top > 0.5 and top < 0.9 and _pl.leap == 0.0, "Space jumps %.2f m and he lands" % top)
	# The hotbar holds the tools only (Matt, 2026-12-12): what to build is picked in the inventory.
	_pl.set_hot("rifle")
	_pl.cycle_hot(1)
	_check(_pl.hot() == "axe" and _pl.held == "axe", "the wheel goes from the rifle to the axe")
	_pl.cycle_hot(1)
	_check(_pl.hot() == "rifle" and _pl.armed(), "and round to the rifle")
	var on_bar := false
	for what: String in Camp.BUILDS:
		on_bar = on_bar or _pl.hotbar().has(what)
	_check(not on_bar, "nothing to build is on the bar")
	_pl.set_hot("hut")
	_check(_pl.held == "build" and _pl.build_pick == "hut" and _pl.hot() == "hut", "picked in the inventory, the cabin is in hand")
	_pl.set_hot("fire")
	_check(_pl.held == "build" and _pl.build_pick == "fire", "and so is a fire")
	_pl.cycle_hot(1)
	_check(_pl.hot() == "rifle" and _pl.armed(), "from building the wheel goes back to the rifle (%s)" % _pl.hot())
	_pl.set_hot("hut")
	_pl.cycle_hot(-1)
	_check(_pl.held != "build", "or the other way to the last tool (%s)" % _pl.hot())
	_pl.set_held("rifle")
	_pl.rifle.rounds = 2
	_check(_pl.rifle.reload(), "R reloads a part-empty magazine")
	# Sleeping in it, out of reach.
	_pl.set_held("rifle")
	_pl.energy = 0.5
	_pl.position = hut.global_position + Vector3(0, 0, 3.0)
	var t := _pl.target()
	_check(String(t.get("survival", "")) == "hut", "E at the hut: " + String(t.get("prompt", "")))
	# The cabin (Matt, 2026-12-12): F at it goes in, the locker is its store, the cot is his bed.
	Survival.use(_pl, {"survival": "hut", "obj": hut})
	_check(_pl.busy == "inside" and _pl.inside != null and _pl.inside.key == "cabin", "F at the cabin goes in (%s)" % _pl.busy)
	if _pl.busy != "inside":
		return
	_check(Camp.locker_of(_pl) == hut and _pl.inside.cot != Vector3.INF and _pl.inside.staff.is_empty(), "a locker and a cot inside, and nobody else")
	var uses: PackedStringArray = []
	for u: Dictionary in _pl.inside.uses:
		uses.append(String(u["do"]))
	_check(uses.has("cot") and uses.has("locker") and uses.has("leave"), "F there sleeps, opens the locker or leaves")
	_pl.energy = 0.9
	_pl._use_indoors({"do": "cot"})
	_check(_pl.busy == "inside", "no sleep while he is rested")
	_pl.energy = 0.1
	_pl._use_indoors({"do": "cot"})
	_check(_pl.busy == "camp" and _pl.hut == hut and not _pl.exposed(), "asleep on the cot, nothing can reach him")
	_pl.cancel_busy()
	_check(_pl.busy == "inside" and _pl.hut == null, "and up again, still indoors")
	_pl._use_indoors({"do": "locker"})
	_check(_pl.pack_open, "the locker opens the inventory")
	_pl.pack_open = false
	_pl.leave_building()
	_check(_pl.busy == "" and _pl.inside == null and Camp.locker_of(_pl) == null, "and out by the door")
	_check(map.building_at(hut.origin) == hut, "the hut is on the map")
	# A gate (Matt, 2026-12-12): placed like a fence section, he walks through it, animals do not.
	_stand(_at(10))
	_pl.pack["wood"] = 10
	_pl.set_hot("gate")
	var ge := Camp.faced_edge(_pl)
	var gate_why := Camp.build_problem(_pl, "gate")
	_check(gate_why == "", "room for a gate (%s)" % gate_why)
	if gate_why == "":
		_pl.use_held(true)
		_check(map.hand_gates.has(ge) and map.edge_hp(ge) > 0.0 and map.is_gate(ge) and int(_pl.pack["wood"]) == 10 - int(Camp.COST["gate"]), "the gate stands and took its wood")
		var gc := map.edge_cells(ge)
		var ga := map.cell_center(gc[0])
		var gb := map.cell_center(gc[1])
		ga.y = map.ground_y(ga.x, ga.z)
		gb.y = map.ground_y(gb.x, gb.z)
		_pl.position = ga
		_check(_pl.can_move(ga, gb) and map.fenced(gc[0], gc[1]), "he walks through it and it is a fence to everything else")
		# Saved with the map since 2026-12-13 (one gate for every mode, `Gates`).
		var kept := JSON.parse_string(JSON.stringify(map.to_dict())) as Dictionary
		_check(kept.has("gates") and kept["gates"].size() == 1, "the gate is saved")
		# The axe takes his own things down for half the wood (Matt, same day).
		var before := int(_pl.pack["wood"])
		for i in Camp.FENCE_CHOPS:
			Camp.chop(_pl, {"fence": ge})
		_check(map.edge_hp(ge) <= 0.0 and not map.hand_gates.has(ge) and int(_pl.pack["wood"]) == before + Camp.wood_back("gate"), "chopped down, the gate gives %d wood back" % Camp.wood_back("gate"))
	Camp.store_of(hut)["raw"] = 1
	_pl.pack["wood"] = 0
	_check(Camp.chop(_pl, {"building": hut}) == "" and map.building_at(hut.origin) == hut, "a cabin with things in its locker is left standing")
	Camp.store_of(hut)["raw"] = 0
	var hut_at := hut.origin
	for i in Camp.BUILDING_CHOPS:
		Camp.chop(_pl, {"building": hut})
	_check(map.building_at(hut_at) == null and not Game.buildings.has(hut) and int(_pl.pack["wood"]) == Camp.wood_back("hut") and _pl.home() == null, "the axe takes the cabin down for %d wood" % Camp.wood_back("hut"))
	# A lookout (2026-12-11): built from a full load of wood, climbed, shot from.
	_pl.set_held("build")
	_pl.build_pick = "tower"
	_pl.pack["wood"] = Camp.WOOD_MOST
	var spot := ParkMap.NO_CELL
	for dx in range(24, 60, 2):
		_stand(_at(dx))
		if Camp.build_problem(_pl, "tower") == "":
			spot = _at(dx)
			break
	_check(spot != ParkMap.NO_CELL, "room for a lookout along the row")
	if spot == ParkMap.NO_CELL:
		return
	_check(Camp.build(_pl), "the lookout goes up")
	var tower := Camp.tower_near(_pl.position)
	_check(tower != null and int(_pl.pack["wood"]) == Camp.WOOD_MOST - int(Camp.COST["tower"]), "a lookout stands and took its wood")
	if tower == null:
		return
	_pl.set_held("rifle")
	# He walks in under the frame and up the stairs.
	var way := Deck.way_of(tower)
	_pl.position = way.at(0.0)
	_pl.position.y = Game.map.ground_y(_pl.position.x, _pl.position.z)
	var stuck := ""
	for p in way.pts:
		stuck = Player.walk_test(_pl, p)
		if stuck != "":
			break
	_check(_pl.busy == "deck" and stuck == "", "he climbs it " + stuck)
	_check(_pl.on_lookout() and _pl.armed() and not _pl.exposed(), "on the deck: armed and out of reach")
	_check(_pl.position.y > Game.terrain.height_at(_pl.position.x, _pl.position.z) + 7.0, "up high (%.1f m)" % (_pl.position.y - Game.terrain.height_at(_pl.position.x, _pl.position.z)))
	_pl.leave_deck()
	_check(_pl.busy == "", "and down again")


func _finish() -> void:
	print("CAMPTEST PASS" if failures.is_empty() else "CAMPTEST FAIL: %s" % ", ".join(failures))
	get_tree().quit(0 if failures.is_empty() else 1)
