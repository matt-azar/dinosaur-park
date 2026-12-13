class_name WildTest
extends Node
## --reserve --speed=4 --wildtest: what makes the reserve harder on foot
## (Matt, 2026-12-12): the wind carrying his scent, footprints and blood
## trails, bleeding, a sprained leg and bandages, meat that spoils and raw
## meat that sickens, the spear and the snare, wet and cold at night, a raptor
## pack by night circling his fire, fruit on the trees that bear, and all of
## it saved. Must print WILDTEST PASS.

var failures: Array[String] = []
var _row := ParkMap.NO_CELL
var _pl: Player
var _done := false


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("WILDTEST failed: ", what)


func _at(dx: int, dz := 0) -> Vector2i:
	return _row + Vector2i(dx, dz)


func _open_row(c: Vector2i, n: int) -> bool:
	var map := Game.map
	var h0 := Game.terrain.height_at(map.cell_center(c).x, map.cell_center(c).z)
	for k in n:
		for side in range(-6, 7):
			var q: Vector2i = c + Vector2i(k, side)
			if not map.in_bounds(q) or not map.is_walkable(q) or map.is_water(q) or map.building_at(q) != null:
				return false
			var p := map.cell_center(q)
			if absf(Game.terrain.height_at(p.x, p.z) - h0) > 3.0:
				return false
	return true


func _stand(c: Vector2i) -> void:
	_pl.position = Game.map.cell_center(c)
	_pl.heading = PI * 0.5
	_pl._wet(0.016)
	_pl._swim = 0.0


func _spot(c: Vector2i, up := 0.0) -> Vector3:
	var p := Game.map.cell_center(c)
	p.y = Game.map.ground_y(p.x, p.z) + up
	return p


func _process(_delta: float) -> void:
	if _done:
		return
	_done = true
	Animals.seed_all(4711)
	var rig: CameraRig = get_parent().rig
	var map := Game.map
	for z in range(14, map.n - 14, 2):
		for x in range(14, map.n - 50, 2):
			if _open_row(Vector2i(x, z), 40):
				_row = Vector2i(x, z)
				break
		if _row != ParkMap.NO_CELL:
			break
	_check(_row != ParkMap.NO_CELL, "open ground")
	if _row == ParkMap.NO_CELL:
		_finish()
		return
	for k in range(-6, 46):
		for side in range(-8, 9):
			var q := _at(k, side)
			if map.in_bounds(q) and map.tree[map.idx_v(q)] != 0:
				map.remove_tree(q)
	# Level ground of its own: a new reserve has no flat square at the landing
	# any more (Matt, 2026-12-13), and a thrown spear comes down short on a rise.
	Game.terrain.blend_rect(Rect2i(_row.x - 6, _row.y - 8, 52, 17), Game.terrain.cell_height(_row), 3.0)
	for d in Game.dinosaurs.duplicate():
		d.die("old age")
	for a in Game.livestock.animals.duplicate():
		a.take_damage(1.0e6, null)
	Game.night_left = 0.0
	rig.focus(map.cell_center(_at(0)))
	rig.toggle_walk()
	_pl = Game.player
	_stand(_at(0))
	_scent()
	_tracks()
	_injuries()
	_food()
	_spear()
	_snare()
	_cold()
	_pack()
	_fruit()
	_saved()
	_finish()


func _scent() -> void:
	Wind.fixed = Vector2(1, 0)   # it blows toward +X
	_pl.stance = Player.Stance.PRONE
	_pl.moving = false
	var down := _spot(_at(10), 2.0)    # 20 m downwind
	var up := _spot(_at(-10), 2.0)
	var across := _spot(_at(0, 6), 2.0)
	_check(_pl.seen_from() < 20.0, "lying still he shows from under 20 m (%.1f)" % _pl.seen_from())
	_check(_pl.noticed_by(down, 45.0), "an animal 20 m downwind smells him lying still")
	_check(not _pl.noticed_by(up, 45.0), "one upwind does not")
	_check(not _pl.noticed_by(across, 45.0), "nor one across the wind")
	_check(not _pl.noticed_by(_spot(_at(22), 2.0), 45.0), "nor one downwind beyond the scent's reach")
	_check(Wind.toward_name() == "west" or Wind.toward_name() == "east", "the wind has a name (%s)" % Wind.toward_name())
	Wind.fixed = Vector2(-1, 0)
	_check(_pl.noticed_by(up, 45.0) and not _pl.noticed_by(down, 45.0), "the wind turns and so does who smells him")
	Wind.fixed = null
	var a := Wind.toward()
	_check(absf(a.length() - 1.0) < 0.001 and Wind.strength() >= 0.35 and Wind.strength() <= 1.0, "the day's wind blows somewhere")
	Wind.fixed = Vector2(0, -1)
	_pl.stance = Player.Stance.STAND


func _tracks() -> void:
	var tr := Tracks.it
	_check(tr != null, "the reserve keeps tracks")
	if tr == null:
		return
	tr.marks.clear()
	var allo := BuildTool.spawn_dino("allosaurus", _at(8, 3))
	allo.hunger = 0.0
	tr._prints(_pl)
	_check(tr.marks.is_empty(), "standing still it leaves nothing")
	var was := allo.position
	allo.position += Vector3(0, 0, 6.0)
	allo._heading = 0.0
	tr._prints(_pl)
	_check(tr.marks.size() == 1 and int(tr.marks[0]["kind"]) == 0, "a carnivore that walks leaves a three-toed print")
	var said := tr.read(allo.position)
	_check(said.begins_with("Allosaurus tracks, fresh, heading north"), "he reads it: " + said)
	_check(tr.read(was + Vector3(30, 0, 0)) == "", "nothing to read away from them")
	_stand(map_cell(allo.position))
	_check(String(Survival.target(_pl).get("prompt", "")).begins_with("Allosaurus tracks"), "the prompt shows what he stands at")
	_stand(_at(0))
	tr.clock += Tracks.RECENT + 1.0
	_check(tr.read(allo.position).contains(", old,"), "later they are old")
	tr.clock += Tracks.LAST
	tr._poll = 0.0
	tr.sim_tick(Sim.TICK)
	_check(tr.marks.is_empty(), "and in time they are gone")
	allo.die("old age")
	# Blood: a wounded animal bleeds, leaves a trail and goes on losing health.
	var ed := BuildTool.spawn_dino("edmontosaurus", _at(12, -3))
	ed.shot(ed.max_health() * 0.3, "shot by you", _pl.position)
	_check(tr.bleeding(ed) and tr.marks.size() == 1 and int(tr.marks[0]["kind"]) == 2, "a hit animal bleeds where it was hit")
	var health := ed.health
	ed.position += Vector3(4.0, 0, 0)
	tr._bleeding(10.0, _pl)
	_check(ed.health < health - 0.005 and tr.marks.size() == 2, "it leaves blood as it goes and weakens (%.3f to %.3f)" % [health, ed.health])
	_check(tr.read(tr.marks[0]["p"]).begins_with("Blood, fresh. The trail leads"), "he reads the blood: " + tr.read(tr.marks[0]["p"]))
	ed.health = 0.001
	tr._bleeding(5.0, _pl)
	_check(ed.dead and int(_pl.life_kills.get("edmontosaurus", 0)) == 1, "one that bleeds out is his kill")
	ed.queue_free()
	tr.marks.clear()


func map_cell(p: Vector3) -> Vector2i:
	return Game.map.world_to_cell(p)


func _injuries() -> void:
	Ailments.reset(_pl)
	_pl.health = 1.0
	_pl.pack["bandage"] = Ailments.BANDAGES
	var allo := BuildTool.spawn_dino("allosaurus", _at(1))
	Ailments.sure = 1
	_pl.take_damage(Player.OWNER_HP * 0.2, allo)
	_check(_pl.bleed > 0.1 and _pl.sprain > 0.0, "a hard bite leaves him bleeding with a sprained leg (%.2f, %.0f s)" % [_pl.bleed, _pl.sprain])
	_pl.run_on = true
	_check(not _pl.running() and is_equal_approx(Ailments.pace(_pl), Ailments.SPRAIN_PACE), "he limps and cannot run")
	var h := _pl.health
	Ailments.tick(_pl, 24.0)
	_check(_pl.health < h - 0.05, "the wound goes on bleeding (%.2f to %.2f)" % [h, _pl.health])
	_check(Ailments.status(_pl).size() == 2, "the HUD says so")
	_check(Ailments.bandage(_pl) and _pl.bleed == 0.0 and int(_pl.pack["bandage"]) == Ailments.BANDAGES - 1, "H: a bandage stops the bleeding")
	h = _pl.health
	Ailments.tick(_pl, 10.0)
	_check(is_equal_approx(_pl.health, h), "and he loses no more")
	_check(Ailments.bandage(_pl) and _pl.sprain_bound and is_equal_approx(Ailments.pace(_pl), Ailments.BOUND_PACE), "a second one binds the leg")
	_check(not Ailments.bandage(_pl), "nothing more to bandage")
	Ailments.tick(_pl, Ailments.SPRAIN_TIME * 0.5 + 1.0)
	_check(_pl.sprain == 0.0 and _pl.running(), "bound, the leg mends in half the time and he runs again")
	# None left: fiber makes one.
	_pl.pack["bandage"] = 0
	_pl.pack["fiber"] = 0
	_pl.bleed = 0.2
	_check(not Ailments.bandage(_pl) and _pl.bleed > 0.0, "no bandage and no fiber: he bleeds on")
	_pl.pack["fiber"] = Ailments.BANDAGE_FIBER
	_check(Ailments.bandage(_pl) and _pl.bleed == 0.0 and int(_pl.pack["fiber"]) == 0, "two fiber make the bandage he needs")
	Ailments.sure = 0
	_pl._bite_at = -100.0
	_pl.take_damage(Player.OWNER_HP * 0.2, allo)
	_check(_pl.sprain == 0.0 and _pl.bleed > 0.0, "not every bite sprains")
	_pl.bleed = 1.0
	_pl.health = 0.05
	_check(Ailments.tick(_pl, 60.0) == "of blood loss", "untended he can bleed to death")
	Ailments.reset(_pl)
	_pl.health = 1.0
	allo.die("old age")
	allo.queue_free()
	# Felling a tree gives fiber.
	Game.map.add_tree(_at(1))
	for k in Camp.CHOPS:
		Camp.chop(_pl, {"tree": _at(1)})
	_check(int(_pl.pack["fiber"]) == Ailments.TREE_FIBER, "a felled tree gives fiber (%d)" % int(_pl.pack["fiber"]))


func _food() -> void:
	var p := _pl.pack
	p["raw"] = 0
	p["cooked"] = 0
	Ailments.add_meat(p, "raw", 2)
	Ailments._age(p, 400.0)
	Ailments.add_meat(p, "raw", 2)
	_check(int(p["raw"]) == 4 and absf(float(p["raw_t"]) - 200.0) < 0.01, "fresh meat on old: the stack is as old as their mean")
	Ailments.add_meat(p, "cooked", 1)
	Ailments._spoil(_pl, Ailments.RAW_KEEPS - 200.0 + 1.0)
	_check(int(p["raw"]) == 0 and int(p["cooked"]) == 1, "raw meat spoils in a day, cooked keeps")
	Ailments._spoil(_pl, Ailments.COOKED_KEEPS)
	_check(int(p["cooked"]) == 0, "cooked meat spoils in three")
	# Cooking starts the clock again.
	Ailments.add_meat(p, "raw", 2, 300.0)
	var fire := Campfire.make(_pl.get_parent(), _spot(_at(0)) + Vector3(1.2, 0, 0), 300.0)
	Camp.at_fire(_pl, fire)
	_check(int(p["cooked"]) == 2 and float(p["cooked_t"]) == 0.0 and int(p["raw"]) == 0, "cooked meat is fresh")
	fire.queue_free()
	Campfire.all.erase(fire)
	# Raw meat sickens.
	Ailments.add_meat(p, "raw", 2)
	Ailments.sure = 0
	_pl.hunger = 0.8
	Camp.eat(_pl, true)
	_check(_pl.sick == 0.0 and _pl.hunger < 0.8, "raw meat feeds, and sometimes sits well")
	Ailments.sure = 1
	var health := _pl.health
	Camp.eat(_pl, true)
	_check(_pl.sick > 0.0, "and sometimes makes him sick")
	_pl.thirst = 0.2
	_pl.run_on = true
	Ailments.tick(_pl, 60.0)
	_check(_pl.thirst > 0.2 + 60.0 * (Ailments.SICK_THIRST - 1.0) / Survival.THIRST_TIME - 0.01 and _pl.health < health and not _pl.running(), "sick: thirstier, weaker, no running")
	Ailments.tick(_pl, Ailments.SICK_TIME)
	_check(_pl.sick == 0.0, "it passes")
	Ailments.sure = -1
	_pl.health = 1.0
	_pl.hunger = 0.1
	_pl.thirst = 0.1


func _spear() -> void:
	var p := _pl.pack
	p["wood"] = 2
	p["fiber"] = 1
	p["spear"] = 0
	_check(not _pl.hotbar().has("spear"), "no spear on the hotbar before he has one")
	_check(Ailments.make(_pl, "spear") and int(p["spear"]) == 1 and int(p["wood"]) == 0 and int(p["fiber"]) == 0, "two wood and a fiber make a spear")
	p["wood"] = 2
	p["fiber"] = 1
	_check(not Ailments.make(_pl, "spear"), "he carries one spear")
	_check(_pl.hotbar()[2] == "spear", "it is the third hotbar slot")
	_pl.set_hot("spear")
	_check(_pl.held == "spear" and _pl.hot() == "spear" and not _pl.armed(), "in his hands")
	# A thrust at a small dinosaur in front of him.
	var th := BuildTool.spawn_dino("thescelosaurus", _at(1))
	th.position = _pl.position + Vector3(1.8, 0, 0)
	th._heading = 0.0
	var heard := 0
	var from := _pl.position + Vector3(0, 0.6, 0)
	var struck := false
	for up: float in [0.0, 0.2, 0.4, 0.6, -0.2]:
		struck = _pl.spear.thrust_now(from, th.position + Vector3(0, 0.35 + up, 0) - from)
		if struck:
			break
	_check(struck and (th.dead or th.health < 1.0), "a thrust finds it: " + _pl.spear.last)
	_check(heard == 0 and Tracks.it.marks.size() >= (0 if th.dead else 1), "quietly, and what it wounds bleeds")
	if not th.dead:
		th.die("old age")
	th.queue_free()
	# The axe hurts an animal too (Matt, 2026-12-12), a little less than the spear's thrust.
	var th2 := BuildTool.spawn_dino("allosaurus", _at(1))
	th2.position = _pl.position + Vector3(2.0, 0, 0)
	th2.hunger = 0.0
	th2._heading = 0.0
	var h2 := th2.health
	var axed := false
	for up: float in [0.0, 0.4, 0.8, 1.2, 1.6, 2.0, 2.4, -0.3]:
		axed = _pl.spear._hit(from, (th2.position + Vector3(0, 0.6 + up, 0) - from).normalized(), Axe.REACH, Axe.FORCE, "axe")
		if axed:
			break
	_check(axed and th2.health < h2 and not th2.dead and _pl.spear.last.begins_with("Axe hit"), "an axe blow hurts an Allosaurus and does not fell it: " + _pl.spear.last)
	_check(Axe.FORCE < Spear.THRUST, "less than a spear thrust")
	th2.die("old age")
	th2.queue_free()
	# Thrown, it lies where it lands until he takes it up.
	_pl.spear.launch(_pl.position + Vector3(0, 1.5, 0), Vector3(Spear.THROW, 2.0, 0))
	_check(_pl.spear.flying and int(p["spear"]) == 0 and _pl.held != "spear" and not _pl.hotbar().has("spear"), "thrown: out of his hands")
	for i in 400:
		if not _pl.spear.flying:
			break
		_pl.spear._fly(0.02)
	var far := _pl.spear.global_position.x - _pl.position.x
	_check(_pl.spear.lying and far > 8.0 and far < 45.0, "it comes down %.0f m off" % far)
	_check(not _pl.spear.near(_pl.position), "out of reach from here")
	_pl.position = _pl.spear.global_position
	_pl.position.y = Game.map.ground_y(_pl.position.x, _pl.position.z)
	var t := Survival.target(_pl)
	_check(String(t.get("survival", "")) == "spear", "F at it: " + String(t.get("prompt", "")))
	Survival.use(_pl, t)
	_check(int(p["spear"]) == 1 and not _pl.spear.lying, "he has it again")
	_stand(_at(0))


func _snare() -> void:
	var p := _pl.pack
	for s in Snare.all.duplicate():
		s.queue_free()
	Snare.all.clear()
	p["wood"] = 0
	p["fiber"] = 3
	_pl.set_hot("snare")
	_check(_pl.held == "build" and _pl.build_pick == "snare", "the snare is a thing to build")
	_check(Camp.build_problem(_pl, "snare") != "" and not Camp.build(_pl), "it needs wood")
	p["wood"] = 1
	p["fiber"] = 2
	_check(Camp.build_problem(_pl, "snare").contains("fiber"), "and fiber")
	p["fiber"] = 3
	_check(Camp.build(_pl) and Snare.all.size() == 1 and int(p["wood"]) == 0 and int(p["fiber"]) == 0, "a wood and three fiber set one")
	if Snare.all.is_empty():
		return
	var sn := Snare.all[0]
	_check(sn.wait >= Snare.WAIT[0] * Snare.WOODS and sn.wait <= Snare.WAIT[1] and not sn.caught, "it waits (%.0f s)" % sn.wait)
	var t := Survival.target(_pl)
	_check(String(t.get("survival", "")) == "snare" and not String(t.get("prompt", "")).begins_with("F:"), "set, nothing yet: " + String(t.get("prompt", "")))
	sn.wait = 0.01
	sn.sim_tick(0.05)
	_check(not sn.caught, "nothing comes to it while he stands by")
	_stand(_at(20))
	sn.sim_tick(0.05)
	_check(sn.caught, "with him gone it catches")
	_stand(_at(0))
	p["raw"] = 0
	t = Survival.target(_pl)
	_check(String(t.get("prompt", "")).begins_with("F: take the catch"), "F at it: " + String(t.get("prompt", "")))
	Survival.use(_pl, t)
	_check(int(p["raw"]) == Snare.MEAT and not sn.caught and sn.wait > 0.0, "the catch is meat, and it is set again")
	sn.caught = true
	sn.held = Snare.HOLDS
	sn.sim_tick(0.05)
	_check(not sn.caught, "left too long, something else has it")
	var kept := JSON.parse_string(JSON.stringify(Camp.to_dict())) as Dictionary
	_check(kept.has("snares") and (kept["snares"] as Array).size() == 1, "snares are saved")
	_pl.set_held("axe")
	_pl.heading = PI * 0.5
	var aim := Camp.chop_target(_pl)
	_check(aim.has("snare"), "the axe finds it (%s)" % str(aim))
	p["wood"] = 0
	Camp.chop(_pl, aim)
	_check(Snare.all.is_empty() and int(p["wood"]) == 1, "and takes it up for its wood")
	p["raw"] = 0
	p["raw_t"] = 0.0


func _cold() -> void:
	Ailments.reset(_pl)
	_pl.health = 1.0
	_pl.wet = 1.0
	Ailments.tick(_pl, 30.0)
	_check(_pl.cold == 0.0 and _pl.wet < 1.0, "wet by day he dries in the sun and is not cold")
	Game.night_left = 100.0
	_pl.wet = 1.0
	Ailments.tick(_pl, Ailments.COLD_IN * 0.5)
	_check(_pl.cold > 0.35 and _pl.cold < 1.0 and _pl.health == 1.0, "wet at night he grows cold (%.2f)" % _pl.cold)
	Ailments.tick(_pl, Ailments.COLD_IN * 0.5 + 1.0)
	Ailments.tick(_pl, 42.0)
	_check(_pl.cold >= 1.0 and _pl.health < 0.95, "chilled through, his health goes (%.2f)" % _pl.health)
	_check(Ailments.status(_pl).size() == 1 and String(Ailments.status(_pl)[0][0]).begins_with("Chilled"), "the HUD says so")
	var fire := Campfire.make(_pl.get_parent(), _spot(_at(0)) + Vector3(1.5, 0, 0), 600.0)
	var h := _pl.health
	Ailments.tick(_pl, Ailments.DRY_FIRE + 1.0)
	_check(_pl.wet == 0.0 and _pl.cold < 0.01, "a fire dries and warms him")
	_check(_pl.health > h - 0.01, "and the cold takes no more")
	fire.queue_free()
	Campfire.all.erase(fire)
	_pl.health = 0.02
	_pl.wet = 1.0
	_pl.cold = 1.0
	_check(Ailments.tick(_pl, 20.0) == "of cold", "the cold can kill")
	Ailments.reset(_pl)
	_pl.health = 1.0
	Game.night_left = 0.0
	# A swim wets him as rain does (Matt, 2026-12-12: "Make swimming have the
	# same effect as chill from rain if you swim shortly before or during night").
	_pl.swimming = true
	Ailments.tick(_pl, 3.0)
	_pl.swimming = false
	_check(_pl.wet == 1.0, "a swim soaks him")
	Ailments.tick(_pl, 2.0 * Survival.HOUR)
	_check(_pl.wet > 0.3, "two hours of sun later he is still wet (%.2f)" % _pl.wet)
	Game.night_left = 100.0
	var wet_swim := _pl.wet
	Ailments.tick(_pl, 30.0)
	var cold_swim := _pl.cold
	_check(cold_swim > 0.35, "so a swim two hours before dark chills him at nightfall (%.2f)" % cold_swim)
	# Rain that left him as wet chills him exactly as much.
	Ailments.reset(_pl)
	Game.night_left = 0.0
	Game.events.force_storm(60.0, 0.9)
	Game.events.storm = 0.9
	Ailments.tick(_pl, Ailments.WET_IN)
	_check(_pl.wet == 1.0, "rain soaks him too")
	Game.events.weather = "clear"
	Game.events.storm = 0.0
	_pl.wet = wet_swim
	Game.night_left = 100.0
	Ailments.tick(_pl, 30.0)
	_check(is_equal_approx(_pl.cold, cold_swim), "and chills him just the same (%.2f)" % _pl.cold)
	# Swimming at night chills him while he is in the water.
	Ailments.reset(_pl)
	_pl.swimming = true
	Ailments.tick(_pl, 3.0)
	Ailments.tick(_pl, Ailments.COLD_IN)
	_check(_pl.cold >= 1.0, "a swim at night chills him through")
	_pl.swimming = false
	Ailments.reset(_pl)
	_pl.health = 1.0
	Game.night_left = 0.0


func _pack() -> void:
	# Four raptors of one band. By day a fire keeps them off and nothing rallies.
	var pack: Array[Dinosaur] = []
	for k in 4:
		var d := BuildTool.spawn_dino("deinonychus", _at(14 + k, 4))
		d.band = 9001
		d.hunger = 0.5
		pack.append(d)
	_stand(_at(0))
	_pl.stance = Player.Stance.STAND
	var fire := Campfire.make(_pl.get_parent(), _spot(_at(0)) + Vector3(1.5, 0, 0), 600.0)
	_check(not pack[0].night_pack() and not pack[0]._valid_prey(_pl), "by day the fire keeps a raptor off him")
	Game.night_left = 100.0
	_check(pack[0].night_pack(), "by night the raptors are a pack on the hunt")
	_check(not BuildTool.spawn_dino("allosaurus", _at(30, 4)).night_pack(), "an Allosaurus is not")
	_check(pack[0]._valid_prey(_pl), "the fire does not put them off")
	pack[0]._start_owner_hunt(_pl)
	var hunting := 0
	for d in pack:
		if d.state == Dinosaur.State.HUNT and d._target == _pl:
			hunting += 1
	_check(hunting == 4, "the one that finds him brings the pack (%d of 4)" % hunting)
	var d0 := pack[0]
	d0._repath = 0.0
	_check(d0._circle(_pl, 0.5), "by the fire they circle")
	var goal: Vector3 = d0._route[d0._route.size() - 1] if not d0._route.is_empty() else d0.position
	var ring := Vector2(goal.x - fire.global_position.x, goal.z - fire.global_position.z).length()
	_check(not d0._route.is_empty() and absf(ring - Dinosaur.CIRCLE) < 3.5, "on a ring round it (%.1f m)" % ring)
	var h := _pl.health
	for i in 20:
		for d in pack:
			d._act(0.25)
	_check(is_equal_approx(_pl.health, h) and d0.state == Dinosaur.State.HUNT, "and do not come in while it burns")
	fire.fuel = 0.0
	_check(not d0._circle(_pl, 0.5) and d0._valid_prey(_pl), "the fire out, they come")
	fire.fuel = 300.0
	Game.night_left = 0.0
	_check(not d0._valid_prey(_pl), "at daybreak the fire keeps them off again")
	for d in pack:
		d.die("old age")
		d.queue_free()
	fire.queue_free()
	Campfire.all.erase(fire)


func _fruit() -> void:
	Wildlife.all_bear = true
	var c := _at(3, 2)
	Game.map.add_tree(c)
	var n := 0
	for s: Array in ForageMarks.fruit_round(_at(0)):
		if Game.map.world_to_cell(s[0]).distance_to(c) <= 1.5:
			n += 1
	_check(n == ForageMarks.FRUIT, "a tree that bears shows its fruit (%d)" % n)
	Game.wildlife.take_forage(c, 0.4)
	n = 0
	for s: Array in ForageMarks.fruit_round(_at(0)):
		if Game.map.world_to_cell(s[0]).distance_to(c) <= 1.5:
			n += 1
	_check(n == ForageMarks.FRUIT - 2, "less once picked (%d)" % n)
	Game.wildlife.take_forage(c, 1.0)
	_check(ForageMarks.fruit_round(_at(0)).filter(func(s: Array) -> bool: return Game.map.world_to_cell(s[0]).distance_to(c) <= 1.5).is_empty(), "none on a stripped tree")
	Wildlife.all_bear = false
	Game.map.remove_tree(c)


func _saved() -> void:
	var p := _pl.pack
	p["fiber"] = 5
	p["bandage"] = 1
	p["spear"] = 1
	Ailments.add_meat(p, "raw", 1, 120.0)
	_pl.bleed = 0.2
	_pl.sprain = 100.0
	_pl.sick = 50.0
	_pl.wet = 0.5
	var kept := JSON.parse_string(JSON.stringify(Camp.to_dict())) as Dictionary
	p["fiber"] = 0
	p["bandage"] = 0
	p["spear"] = 0
	p["raw"] = 0
	Ailments.reset(_pl)
	Camp.from_dict(kept)
	Camp.restore(_pl)
	_check(int(p["fiber"]) == 5 and int(p["bandage"]) == 1 and int(p["spear"]) == 1 and int(p["raw"]) == 1 and absf(float(p["raw_t"]) - 120.0) < 0.2, "the pack is saved with what is new in it")
	_check(absf(_pl.bleed - 0.2) < 0.01 and absf(_pl.sprain - 100.0) < 0.2 and absf(_pl.sick - 50.0) < 0.2 and absf(_pl.wet - 0.5) < 0.02, "and what ails him")
	Ailments.reset(_pl)


func _finish() -> void:
	Wind.fixed = null
	Ailments.sure = -1
	print("WILDTEST PASS" if failures.is_empty() else "WILDTEST FAIL: %s" % ", ".join(failures))
	get_tree().quit(0 if failures.is_empty() else 1)
