class_name ReserveTest
extends Node
## --reserve --reservetest (with --speed=4): the nature reserve (Wildlife).
## The mode itself (no money, no advisers, only the reserve's tools), a herd
## forming and parting, grazing, a clutch laid and hatched, a hunt, two rival
## males, old age, the day's record and saving.

var failures: Array[String] = []
var _t := 0.0
var _stage := 0
var _herd: Array[Dinosaur] = []
var _old: Dinosaur = null  # the herd member that dies of old age (the first still alive at that step)
var _spot := Vector2i.ZERO
var _hen: Dinosaur
var _rex: Dinosaur
var _rival: Dinosaur
var _mate: Dinosaur
var _hunted := false
var _fought := false
var _before := 0
var _seeded := -1   # the stage the global RNG was last seeded for


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("RESERVETEST failed: ", what)


func _females() -> Array[Dinosaur]:
	var out: Array[Dinosaur] = []
	for d in _herd:
		if is_instance_valid(d) and not d.dead and not d.male:
			out.append(d)
	return out


func _process(delta: float) -> void:
	var w := Game.wildlife
	var dt := Game.sim_dt(delta)
	_t += dt
	# Each stage starts from a seed of its own, so a change elsewhere that
	# draws the global RNG more or less often (loading, staff, effects) does
	# not change what happens here.
	if _stage != _seeded:
		_seeded = _stage
		Animals.seed_all(4000 + _stage)
	match _stage:
		0:
			_check(Game.reserve, "a reserve")
			_check(not Game.manager.active() and not Game.paleo.active(), "no advisers")
			var money := Game.money
			_check(Game.spend(5000) and Game.money == money, "nothing costs anything")
			var tool: BuildTool = get_parent().build_tool
			tool.set_tool("path")
			_check(tool.tool == "select", "no path tool")
			tool.set_tool("building", "restaurant")
			_check(tool.tool == "select", "no buildings")
			tool.set_tool("building", "carnivore_feeder")
			_check(tool.tool == "building", "the Livestock Feeder may be built")
			tool.set_tool("dino", "edmontosaurus")
			_check(tool.tool == "dino", "dinosaurs may be released")
			tool.set_tool("stock", "goat")
			_check(tool.tool == "stock", "goats may be released")
			tool.set_tool("select")
			_spot = w._open_spot([], false)
			# Goats and pigs by hand, and no drinking from the sea.
			var billy: Stock = Game.livestock.release_grown("goat", _spot)
			var nanny: Stock = Game.livestock.release_grown("goat", _spot)
			_check(billy != null and nanny != null and billy.male != nanny.male and billy.adult(), "goats are released grown, male and female in turn")
			_check(int(w.census()["goat"]) == 2 and int(w.census()["pig"]) == 0, "goats and pigs are counted apart")
			nanny._perish("starved")
			_check(int(w.died_today.get("starved", 0)) == 1, "a goat's death is counted")
			w.died_today.clear()
			billy._perish("shot")
			w.died_today.clear()
			for gone: Stock in [billy, nanny]:   # no carcasses left for the hunt further on
				Game.livestock.animals.erase(gone)
				gone.queue_free()
			var map := Game.map
			var salt := 0
			var fresh := 0
			var sea_bank := ParkMap.NO_CELL
			for i: int in map.region_shore.get(map.region_of(_spot), PackedInt32Array()):
				var c := map.cell_of(i)
				var lake := false
				for dir in ParkMap.DIRS4:
					if map.is_fresh(c + dir):
						lake = true
				if lake:
					fresh += 1
				else:
					salt += 1
					sea_bank = c
			_check(salt > 0 and fresh > 0, "the island has sea shore and fresh banks (%d, %d)" % [salt, fresh])
			_check(map.is_sea(Vector2i(0, 0)) and not map.drink_shore(map.region_of(_spot)).has(map.idx_v(sea_bank)), "the sea's shore is no place to drink")
			var probe := Stock.new()
			_check(not probe._by_water(sea_bank), "livestock do not drink at the sea")
			probe.free()
			_check(_spot != ParkMap.NO_CELL, "open ground found")
			for k in 6:
				_herd.append(w.release("edmontosaurus", w._near_cell(_spot, 3)))
			var males := 0
			for d in _herd:
				if d.male:
					males += 1
				var life: Array = Wildlife.ECO[d.species]["life"]
				_check(d.lifespan() >= float(life[0]) and d.lifespan() <= float(life[1]), "lifespan in days")
				_check(d.growth >= 1.0 and d.age >= Wildlife.grow_days(d.species), "released grown")
			_check(males == 3, "released male and female in turn (%d males of 6)" % males)
			_herd[0].hunger = 0.8
			_stage = 1
			_t = 0.0
		1:
			if _t < 30.0:
				return
			var band := _herd[0].band
			var together := band != 0
			for d in _herd:
				together = together and d.band == band
			_check(together and w.herd_size(_herd[0]) == 6, "six released together are one herd")
			_check(_herd[0].hunger < 0.6, "a hungry herbivore grazed (hunger %.2f)" % _herd[0].hunger)
			# Grass or leaves: an Edmontosaurus browses a quarter of the times
			# it looks for food (Wildlife.ECO "browse", a draw on Animals.rng),
			# so which it takes moves with the seed.
			var eaten := 0
			for dz in range(-16, 17):
				for dx in range(-16, 17):
					if Game.livestock.pasture(_spot + Vector2i(dx, dz)) < 0.999:
						eaten += 1
			var stripped := 0
			for c: Vector2i in w._browse:
				if absi(c.x - _spot.x) <= 16 and absi(c.y - _spot.y) <= 16 and w.browse(c) < 0.999:
					stripped += 1
			_check(eaten + stripped > 0, "the herd's feeding takes grass or leaves (%d grass cells, %d trees)" % [eaten, stripped])
			_hen = _females()[0]
			_check(w.breeding_block(_hen) == "", "a fed female with a male in her herd may breed (%s)" % w.breeding_block(_hen))
			_hen.breed_t = float(Wildlife.ECO["edmontosaurus"]["breed"]) - 0.002
			_hen.hunger = 0.1
			_hen.thirst = 0.1
			_stage = 2
			_t = 0.0
		2:
			if w.nests.is_empty():
				if _t > 60.0:
					_check(false, "a clutch is laid")
					_stage = 9
				return
			var nest: Dictionary = w.nests[0]
			_check(int(nest["eggs"]) >= 2 and int(nest["mother"]) == _hen.number, "her nest, with her eggs")
			_check(w.eggs("edmontosaurus") == int(nest["eggs"]), "eggs are counted")
			nest["left"] = 0.001
			_before = w.count("edmontosaurus")
			_stage = 3
			_t = 0.0
		3:
			if _t < 4.0:
				return
			_check(w.nests.is_empty() and w.count("edmontosaurus") > _before, "the eggs hatch")
			var young: Dinosaur = null
			for d in Game.dinosaurs:
				if d.mother == _hen.number:
					young = d
			_check(young != null and young.growth < 0.1 and young.band == _hen.band, "hatchlings are small and in their mother's herd")
			_check(w.born_today >= 2, "births are counted")
			var dad := w.by_number(young.sire)
			_check(dad != null and dad.male, "a hatchling knows its father")
			if dad != null:
				var mid := (_hen.build + dad.build) * 0.5
				_check(absf(young.build - mid) < 0.12 and young.weight_kg() < _hen.weight_kg() * 0.2, "it has its parents' build, and a hatchling's weight (%.2f, parents %.2f)" % [young.build, mid])
			var row: Dictionary = young.to_dict()
			var was := young.build
			young.build = 1.0
			young.load_dict(row)
			_check(is_equal_approx(young.build, was), "traits are saved")
			_check(absf(_hen.weight_kg() - float(_hen.data["mass"]) * pow(_hen.build, 3.0)) < 1.0, "a grown animal weighs its species' mass by its build")
			# Sixteen grown animals are too many for one herd.
			for k in 10:
				_herd.append(w.release("edmontosaurus", w._near_cell(_spot, 3)))
			_stage = 4
			_t = 0.0
		4:
			if _t < 5.0:
				return
			var herds := {}
			for d in _herd:
				herds[d.band] = true
			_check(herds.size() >= 2, "a herd over its size parts in two (%d herds)" % herds.size())
			# A starving hunter by the herd.
			_rex = w.release("tyrannosaurus", w._near_cell(_spot + Vector2i(10, 0), 2), 1)
			_rex.hunger = 0.9
			# One of the herd is hurt: the prey a hunter picks first, so the
			# test does not hang on whether he finds an easier one elsewhere.
			var lame: Dinosaur = null
			for d in _herd:
				if lame == null or d.position.distance_to(_rex.position) < lame.position.distance_to(_rex.position):
					lame = d
			lame.health = 0.15
			_before = _rex.kills
			_stage = 5
			_t = 0.0
		5:
			if is_instance_valid(_rex) and _rex.state == Dinosaur.State.HUNT:
				_hunted = true
			if _rex.kills > _before or _t > 600.0:
				_check(_hunted, "a hungry carnivore hunts")
				_check(_rex.kills > _before, "and kills")
				_check(int(w.died_today.get("killed", 0)) >= 1, "the kill is counted")
				# A mate for him, and a rival with none.
				_rex.hunger = 0.1
				_rex.health = 1.0
				_rex.state = Dinosaur.State.IDLE
				_rex._target = null
				_mate = w.release("tyrannosaurus", w._near_cell(_rex.cell(), 2), 0)
				_mate.hunger = 0.1
				_stage = 6
				_t = 0.0
		6:
			if _t < 3.0:
				return
			_check(_rex.band == _mate.band and _rex.band != 0, "a male and a female make a pair")
			_rex.hunger = 0.1
			_rival = w.release("tyrannosaurus", w._near_cell(_rex.cell() + Vector2i(5, 0), 1), 1)
			_rival.hunger = 0.1
			_stage = 7
			_t = 0.0
		7:
			_rex.hunger = minf(_rex.hunger, 0.3)
			_rival.hunger = minf(_rival.hunger, 0.3)
			_mate.hunger = minf(_mate.hunger, 0.3)
			if _rex.state == Dinosaur.State.FIGHT and _rival.state == Dinosaur.State.FIGHT:
				_fought = true
			if _fought and _rex.state != Dinosaur.State.FIGHT and _rival.state != Dinosaur.State.FIGHT:
				var winner := _rex if _rex.wins > 0 else _rival
				var loser := _rival if winner == _rex else _rex
				_check(winner.wins == 1 and (loser.dead or loser.beaten > 0.0), "a fight has a winner and a loser")
				_check(winner.band == _mate.band, "the winner has the mate")
				_check(loser.dead or loser.band != _mate.band, "the loser is driven out")
				_stage = 8
				_t = 0.0
			elif _t > 120.0:
				print("DEBUG rex st=%s band=%d h=%.2f beaten=%.2f cool=%.1f | rival st=%s band=%d h=%.2f | mate band=%d dist=%.1f bands=%s" % [_rex.state_name(), _rex.band, _rex.health, _rex.beaten, _rex.fight_cool, _rival.state_name(), _rival.band, _rival.health, _mate.band, _rex.position.distance_to(_rival.position), str(w.bands.keys())])
				_check(false, "rival males fight")
				_stage = 8
		8:
			# The hunt may have taken one of the herd (it runs longer since runners gather speed by size).
			if _old == null:
				for d in _herd:
					if not d.dead and d != _herd[0]:
						_old = d
						break
			var old := _old
			if not old.dead:
				old.age = old.lifespan() + 0.01
				return
			_check(old.cause_of_death == "old age" and int(w.died_today.get("old age", 0)) >= 1, "old age ends a life")
			# Vultures come to a dinosaur's carcass in a reserve (Matt, 2026-12-11) once nothing alive is near.
			var stock := Game.livestock
			var keep := {}
			for o: Dinosaur in Game.dinosaurs:
				if not o.dead and o.position.distance_to(old.position) < 30.0:
					keep[o] = o.position
					o.position += Vector3(60, 0, 0)
			stock._rebuild_grid()
			stock._watch_carcasses()
			var alone := old.lonely
			old._process(0.0)
			old.vulture_t = Carcass.vulture_wait(old)
			var near := _herd[0] if not _herd[0].dead else _rex
			var was_at := near.position
			near.position = old.position + Vector3(Livestock.VULTURE_CLEAR - 1.0, 0, 0)
			stock._rebuild_grid()   # the index is as of the tick's start: take in the moved animal
			stock._watch_carcasses()
			_check(alone and not old.lonely and Carcass.vulture_wait(old) >= 30.0 and Carcass.vulture_wait(old) <= 60.0,
				"vultures come to a dinosaur's carcass left alone, and not with a live animal within %d m (wait %d s)" % [int(Livestock.VULTURE_CLEAR), int(Carcass.vulture_wait(old))])
			near.position = was_at
			for o: Dinosaur in keep:
				o.position = keep[o]
			var rows := w.history.size()
			w._close_day(Game.day + 1)
			_check(w.history.size() == rows + 1 and int(w.history[-1]["herbivores"]) == w.census()["herbivores"], "the day's count is kept")
			_check(w.born_today == 0 and w.died_today.is_empty(), "and the next day starts at nothing")
			w._band()
			var bands := w.bands.size()
			var band := _hen.band
			var saved := w.to_dict()
			var row := _hen.to_dict()
			w.from_dict(JSON.parse_string(JSON.stringify(saved)))
			w._band()
			_check(w.bands.size() == bands and w.bands.has(band), "herds survive saving")
			_check(int(row["band"]) == band and bool(row["male"]) == _hen.male, "an animal's herd and sex are saved")
			_check(w.history.size() == rows + 1, "the history is saved")
			_stage = 9
		9:
			print("RESERVETEST %s" % ("PASS" if failures.is_empty() else "FAIL (%d)" % failures.size()))
			get_tree().quit()
			_stage = 10
