class_name BehaviorTest
extends Node
## --demo --behaviortest: the dinosaurs' finer behavior in a pen of its own,
## away from the demo's animals: stalking and being seen, herd defense,
## rank at a kill, sparring, play, mud and dust baths, basking, coming to
## the guests, a sentinel, keeping clear of hunters, frights. Prints
## BEHAVIORTEST PASS.

var failures: Array[String] = []
var pen_r := -1
var x0 := 0
var z0 := 0
const SIDE := 26
var _made: Array[Dinosaur] = []


func _process(_delta: float) -> void:
	set_process(false)
	if not _make_pen():
		_check(false, "found open ground for the pen")
		_done()
		return
	_seeded(1, _stalking)
	_seeded(2, _defense)
	_seeded(3, _kill_rank)
	_seeded(4, _sparring)
	_seeded(5, _play)
	_seeded(6, _baths)
	_seeded(7, _sentinel)
	_seeded(8, _keep_clear)
	_seeded(9, _frights)
	_seeded(10, _crowd)
	_seeded(11, _mothers)
	_seeded(12, _nests)
	_seeded(13, _chorus)
	_seeded(14, _practice)
	_seeded(15, _together)
	_seeded(16, _people)
	_seeded(17, _freed_target)
	_seeded(18, _carcass_meal)
	_done()


## Each part starts from a seed of its own, so a change elsewhere that draws
## the global RNG (or the animals' own, `Animals.rng`) more or less often (loading, staff, effects) does not change
## what happens in it.
func _seeded(n: int, part: Callable) -> void:
	Animals.seed_all(3000 + n)
	part.call()


func _done() -> void:
	print("BEHAVIORTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	print("BEHAVIOR %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _cell(dx: int, dz: int) -> Vector2i:
	return Vector2i(x0 + dx, z0 + dz)


## A fenced pen on open dry ground with no trees in it.
func _make_pen() -> bool:
	var map := Game.map
	var n := map.n
	for tz in range(8, n - SIDE - 8, 6):
		for tx in range(8, n - SIDE - 8, 6):
			var ok := true
			for dz in range(-2, SIDE + 2):
				for dx in range(-2, SIDE + 2):
					var c := Vector2i(tx + dx, tz + dz)
					if not map.is_walkable(c) or map.building_at(c) != null or map.is_visitor_cell(c) \
							or map.is_road(c) or map.is_track(c) or map.region_of(c) != map.region_largest:
						ok = false
						break
				if not ok:
					break
			if not ok:
				continue
			x0 = tx
			z0 = tz
			for dz in SIDE:
				for dx in SIDE:
					map.remove_tree(_cell(dx, dz))
			var edges: Array[Vector3i] = []
			for i in SIDE:
				edges.append(Vector3i(x0 + i, z0, 0))
				edges.append(Vector3i(x0 + i, z0 + SIDE, 0))
				edges.append(Vector3i(x0, z0 + i, 1))
				edges.append(Vector3i(x0 + SIDE, z0 + i, 1))
			map.add_fences(edges, ParkMap.FENCE_HIGH)
			map.ensure_regions()
			pen_r = map.region_of(_cell(SIDE / 2, SIDE / 2))
			print("BEHAVIOR pen at cell %s, region %d" % [str(_cell(0, 0)), pen_r])
			return pen_r >= 0 and map.is_exhibit(pen_r)
	return false


func _spawn(sp: String, dx: int, dz: int, growth := 1.0) -> Dinosaur:
	var d := BuildTool.spawn_dino(sp, _cell(dx, dz), 1.0, growth)
	d.hunger = 0.1
	d.thirst = 0.1
	d.routine.fatigue = 0.1
	d.routine.social_cooldown = 0.0
	d.routine.temperament = DinoRoutine.Temperament.EASYGOING
	_made.append(d)
	return d


func _clear() -> void:
	for d in _made:
		if is_instance_valid(d):
			d.remove()
	_made.clear()
	Animals.refresh()


## Lives the pen's animals for `seconds` game-seconds in steps of `dt`;
## `watch` is called after each step.
func _run(seconds: float, watch := Callable(), dt := 0.1) -> void:
	var t := 0.0
	while t < seconds:
		t += dt
		Animals.refresh()
		for d in _made.duplicate():
			if is_instance_valid(d) and not d.is_queued_for_deletion():
				d._process(dt)
		if watch.is_valid():
			watch.call()


## A hunter whose quarry has been freed (a carcass eaten up, an animal
## removed): a defender looking at it, and the hunter itself, must not touch
## the freed object (Matt, 2026-12-12: "previously freed instance" every frame
## in `_confront`). A script error fails the test in run_all.sh.
func _freed_target() -> void:
	var adult := _spawn("triceratops", 8, 13)
	var allo := _spawn("allosaurus", 14, 13)
	var gone := Node3D.new()
	allo._target = gone
	allo.state = Dinosaur.State.TO_FOOD
	gone.free()
	_check(not adult._confront(allo), "a defender ignores a hunter whose quarry is gone")
	allo._process(0.1)
	_check(allo._target == null, "the hunter forgets a freed quarry")
	_clear()


func _stalking() -> void:
	Game.day_time = 0.15
	var prey := _spawn("edmontosaurus", 4, 13)
	var allo := _spawn("allosaurus", 4 + 15, 13)
	allo.hunger = 0.8
	allo._decide()
	_check(allo.state == Dinosaur.State.HUNT and allo.stalking and allo._target == prey,
		"a hungry hunter far off stalks its prey (%s)" % allo.state_name())
	_check(allo.state_name() == "Stalking its prey", "the inspector says it is stalking")
	# Seen from closer while it stalks, from as far as ever once it runs.
	allo.position = prey.position + Vector3(12.0, 0, 0)
	prey.state = Dinosaur.State.IDLE
	_check(prey._nearest_threat(16.0) == null, "a stalker 12 m off goes unseen by prey at rest")
	prey.state = Dinosaur.State.WATCH
	_check(prey._nearest_threat(25.0) == allo, "one keeping watch sees it")
	allo.stalking = false
	prey.state = Dinosaur.State.IDLE
	_check(prey._nearest_threat(16.0) == allo, "a hunter that runs is seen as before")
	# The approach: at a walk, and the rush from close by.
	allo.position = Game.map.cell_center(_cell(19, 13))
	prey.position = Game.map.cell_center(_cell(4, 13))
	prey.hunger = 0.0
	allo._start_hunt(prey)
	var walk := float(allo.data["walk_speed"]) * allo.pace
	var fastest := [0.0]
	var rushed_at := [-1.0]
	# Whether the prey had seen it when it rushed (a sentinel may spot it
	# early; the prey is long dead or calm again when the run ends).
	var seen := [false]
	_run(40.0, func() -> void:
		if allo.state == Dinosaur.State.HUNT and allo.stalking:
			fastest[0] = maxf(fastest[0], allo._speed)
		elif rushed_at[0] < 0.0 and allo.state == Dinosaur.State.HUNT:
			rushed_at[0] = allo._flat_dist(prey.position)
			seen[0] = Dinosaur.on_guard(prey))
	_check(fastest[0] > 0.3 and fastest[0] <= walk * 1.01, "it stalks at a walk (%.1f of %.1f m/s)" % [fastest[0], walk])
	_check(rushed_at[0] > 0.0 and (rushed_at[0] <= allo.rush_reach() + 1.5 or seen[0]),
		"it breaks into its run from close by, or once seen (%.1f m, reach %.1f, seen %s)" % [rushed_at[0], allo.rush_reach(), seen[0]])
	_clear()


func _defense() -> void:
	var adult := _spawn("triceratops", 8, 13)
	var young := _spawn("triceratops", 12, 13, 0.3)
	var allo := _spawn("allosaurus", 18, 13)
	allo.hunger = 0.8
	_check(adult.guards() and not young.guards(), "a grown Triceratops guards, its young does not")
	allo._start_hunt(young)
	allo.stalking = false
	young._decide()
	var goal := Game.map.cell_center(young._goal_cell)
	_check(young.state == Dinosaur.State.FLEE and goal.distance_to(adult.position) < 8.0,
		"the young runs to the grown one (%s, %.1f m from it)" % [young.state_name(), goal.distance_to(adult.position)])
	adult._decide()
	_check(adult.state == Dinosaur.State.DEFEND and adult._target == allo, "the grown one faces the hunter (%s)" % adult.state_name())
	var struck := [false]
	_run(30.0, func() -> void:
		struck[0] = struck[0] or allo._struck_t < 0.2)
	_check(struck[0], "the defender strikes the hunter")
	_check(not young.dead and allo._hunt_rest > 0.0 and allo.state != Dinosaur.State.HUNT,
		"the hunter is driven off and the young lives (young dead %s, hunter %s, health %.2f)" % [young.dead, allo.state_name(), allo.health])
	allo.hunger = 0.8
	allo.state = Dinosaur.State.IDLE
	var r := Game.map.region_of(allo.cell())
	_check(Predation.pick(allo, r, Predation.DINOS) != null and not allo._go_eat(), "driven off, it leaves the herd alone for a while")
	_clear()


func _kill_rank() -> void:
	var meal := _spawn("edmontosaurus", 13, 13)
	meal.die("the test")
	var raptor := _spawn("deinonychus", 14, 12)
	var rex := _spawn("tyrannosaurus", 16, 16)
	for d: Dinosaur in [raptor, rex]:
		d.hunger = 0.6
		d._target = meal
		d._food_kind = "carcass"
		d.state = Dinosaur.State.EAT
		d._timer = 50.0
	raptor._decide()
	_check(raptor.state == Dinosaur.State.YIELD and raptor._shuns(meal), "a raptor gives way to a Tyrannosaurus at a kill (%s)" % raptor.state_name())
	rex._decide()
	_check(rex.state == Dinosaur.State.EAT, "the Tyrannosaurus eats on")
	raptor.hunger = 0.6
	_check(not raptor._go_eat() or raptor._target != meal, "while it waits it does not go back to it")
	rex.state = Dinosaur.State.IDLE
	rex._target = null
	raptor.state = Dinosaur.State.YIELD
	raptor._timer = 20.0
	raptor._repath = 0.0
	raptor._wait_at_kill(0.1)
	_check(raptor.state == Dinosaur.State.IDLE and not raptor._shuns(meal), "once it has left, the raptor's turn comes")
	# Numbers count: four raptors keep their kill from one Allosaurus.
	var pack: Array[Dinosaur] = []
	for i in 4:
		var p := _spawn("deinonychus", 12 + i, 11)
		p.hunger = 0.6
		p._target = meal
		p._food_kind = "carcass"
		p.state = Dinosaur.State.EAT
		pack.append(p)
	var allo := _spawn("allosaurus", 14, 15)
	allo.hunger = 0.6
	allo._target = meal
	allo._food_kind = "carcass"
	allo.state = Dinosaur.State.TO_FOOD
	_check(allo._give_way() and allo.state == Dinosaur.State.YIELD, "an Allosaurus gives way to a pack of four raptors")
	pack[0]._decide()
	_check(pack[0].state == Dinosaur.State.EAT, "and the pack eats on")
	var starving := _spawn("allosaurus", 14, 15)
	starving.hunger = 0.95
	starving._target = meal
	starving._food_kind = "carcass"
	starving.state = Dinosaur.State.EAT
	_check(not starving._give_way(), "a starving animal does not give way")
	_clear()


## A hunter at a carcass eats kilograms off it, as many as it swallows
## (`Carcass`; until 2026-12-13 a raptor took about 430 kg off an
## Edmontosaurus for under 10 kg of food).
func _carcass_meal() -> void:
	var meal := _spawn("edmontosaurus", 13, 13)
	meal.die("the test")
	var full := Carcass.meat_on(meal)
	var raptor := _spawn("deinonychus", 14, 12)
	raptor.hunger = 0.8
	raptor._target = meal
	raptor._food_kind = "carcass"
	raptor.state = Dinosaur.State.EAT
	raptor._timer = Dinosaur.MEAL_TIME
	for i in 600:
		if raptor.state != Dinosaur.State.EAT:
			break
		raptor._act(0.1)
	var ate := (0.8 - raptor.hunger) * raptor.stomach()
	var gone := full - Carcass.meat_on(meal)
	_check(ate > 1.0 and absf(gone - ate) < 0.01 and full > 1000.0,
		"a raptor eats %.1f kg off an Edmontosaurus carcass of %.0f kg and %.1f kg are gone" % [ate, full, gone])
	_clear()


func _sparring() -> void:
	var a := _spawn("triceratops", 10, 13)
	var b := _spawn("triceratops", 14, 13)
	var edmo := _spawn("edmontosaurus", 18, 13)
	_check(a.routine._can_spar(b) and not edmo.routine._can_spar(a), "armed adults spar, the unarmed do not")
	var hp := [a.health, b.health]
	var wins := a.wins + b.wins
	a.routine._spar(b)
	_check(a.state == Dinosaur.State.SPAR and b.state == Dinosaur.State.SPAR and a.state_name().begins_with("Sparring with"),
		"two Triceratops square up (%s)" % a.state_name())
	var locked := [false]
	_run(20.0, func() -> void:
		locked[0] = locked[0] or (a.routine.locked and b.routine.locked))
	_check(locked[0], "they lock horns")
	_check(a.wins + b.wins == wins + 1, "one gives way (wins %d to %d)" % [wins, a.wins + b.wins])
	_check(a.health >= hp[0] - 0.001 and b.health >= hp[1] - 0.001, "nobody is hurt")
	_check(a.state != Dinosaur.State.SPAR and b.state != Dinosaur.State.SPAR, "the bout ends")
	var winner := a if a.wins > b.wins else b
	_check(winner.routine.ease > 0.5, "the winner is the better for it")
	var before := winner._compute_comfort()
	winner.routine.ease = 0.0
	_check(before > winner._compute_comfort(), "and is a little more content")
	_clear()


func _play() -> void:
	var a := _spawn("edmontosaurus", 10, 13, 0.4)
	var b := _spawn("edmontosaurus", 12, 13, 0.4)
	_check(a.routine._play() and a.state == Dinosaur.State.PLAY and b.state == Dinosaur.State.PLAY, "two young ones play")
	var swaps := [0]
	var lead := [a.routine._lead]
	var fast := [0.0]
	_run(16.0, func() -> void:
		if a.state == Dinosaur.State.PLAY and a.routine._lead != lead[0]:
			swaps[0] += 1
			lead[0] = a.routine._lead
		fast[0] = maxf(fast[0], maxf(a._speed, b._speed)))
	_check(fast[0] > float(a.data["walk_speed"]) * 0.6 * 1.1, "they run about (%.1f m/s)" % fast[0])
	_check(swaps[0] >= 1, "the chased one is caught and they change over (%d)" % swaps[0])
	_check(a.state != Dinosaur.State.PLAY and a.routine.ease > 0.0, "the game ends and they are the better for it")
	_clear()


func _baths() -> void:
	# A pond in the far corner of the pen.
	var pond := _cell(SIDE - 6, SIDE - 6)
	Game.terrain.apply_brush(Vector2(pond.x, pond.y), 3.5, "flatten", 1.0, -2.8)
	Game.map.ensure_regions()
	var shore := Game.map.drink_shore(Game.map.region_of(_cell(4, 4)))
	_check(not shore.is_empty(), "the pen has a pond (%d bank cells)" % shore.size())
	var trike := _spawn("triceratops", SIDE - 14, SIDE - 8)
	_check(trike.routine._go_wallow() and trike.routine.errand == "wallow", "a Triceratops heads for the mud (%s)" % trike.state_name())
	var muddy := [false]
	_run(40.0, func() -> void:
		muddy[0] = muddy[0] or (trike.state == Dinosaur.State.WALLOW and trike.routine.bath == "mud"))
	_check(muddy[0], "and wallows there")
	var raptor := _spawn("deinonychus", 4, 4)
	_check(raptor.routine._go_wallow() and raptor.state == Dinosaur.State.WALLOW and raptor.routine.bath == "dust"
		and raptor.state_name() == "Taking a dust bath", "a raptor takes a dust bath where it stands")
	var croc := _spawn("deinosuchus", SIDE - 14, SIDE - 4)
	croc.hunger = 0.0
	var basked := [false]
	_check(croc.routine._go_bask(), "a Deinosuchus goes to bask on the bank")
	_run(40.0, func() -> void:
		basked[0] = basked[0] or croc.state == Dinosaur.State.BASK)
	_check(basked[0], "and basks there")
	_clear()


func _sentinel() -> void:
	Game.day_time = 0.15
	var herd: Array[Dinosaur] = []
	for i in 3:
		herd.append(_spawn("edmontosaurus", 8 + i * 3, 8))
	for d in herd:
		d.routine.social_cooldown = 30.0
	herd[0].state = Dinosaur.State.EAT
	herd[1].state = Dinosaur.State.EAT
	herd[2].routine.choose()
	_check(herd[2].state == Dinosaur.State.WATCH and herd[2].routine.on_watch
		and herd[2].state_name() == "Keeping watch for the herd", "with the herd's heads down one keeps watch (%s)" % herd[2].state_name())
	_clear()


func _keep_clear() -> void:
	var allo := _spawn("allosaurus", 13, 13)
	var edmo := _spawn("edmontosaurus", 15, 13)
	allo.state = Dinosaur.State.IDLE
	edmo.state = Dinosaur.State.IDLE
	Animals.refresh()
	edmo._think_n = 0
	var from := edmo._flat_dist(allo.position)
	_check(edmo._keep_clear() and edmo.state == Dinosaur.State.WANDER
		and Game.map.cell_center(edmo._goal_cell).distance_to(allo.position) > from, "a herbivore walks off from a hunter at rest beside it")
	edmo.state = Dinosaur.State.IDLE
	edmo._route.clear()
	allo.state = Dinosaur.State.DOZE
	_check(not edmo._keep_clear(), "but not from one asleep")
	allo.state = Dinosaur.State.IDLE
	var trike := _spawn("triceratops", 15, 15)
	Animals.refresh()
	trike._think_n = 0
	_check(not trike._keep_clear(), "an armed adult does not trouble")
	_clear()


func _frights() -> void:
	var herd: Array[Dinosaur] = []
	for i in 4:
		herd.append(_spawn("edmontosaurus", 8 + i * 3, 13))
	herd[0].shot(1.0)
	var ran := 0
	for d in herd:
		ran += 1 if d.state == Dinosaur.State.FLEE else 0
	_check(ran >= 3, "gunfire sets the herd running (%d of 4)" % ran)
	for d in herd:
		d.state = Dinosaur.State.IDLE
		d._route.clear()
	var bolted := 0
	for k in 40:
		for d in herd:
			d.state = Dinosaur.State.IDLE
			d.thunder()
			bolted += 1 if d.state == Dinosaur.State.FLEE else 0
	_check(bolted > 0 and bolted < 160, "thunder sends some bolting (%d of 160)" % bolted)
	if Game.events != null:
		Game.events._lightning()
	_clear()


func _crowd() -> void:
	var edmo := _spawn("edmontosaurus", 7, 13)
	edmo.routine.temperament = DinoRoutine.Temperament.CURIOUS
	var g := Visitor.new()
	var outside := _cell(-3, 13)
	g.setup(outside, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(outside)
	g.frozen = true   # (a guest's step is ParkSim's tick, not a `_process` of its own)
	_check(edmo.routine._go_crowd() and edmo.routine.errand == "crowd", "a curious animal comes over to a guest by the fence (%s)" % edmo.state_name())
	var watching := [false]
	var stood := [ParkMap.NO_CELL]
	_run(40.0, func() -> void:
		if stood[0] == ParkMap.NO_CELL and edmo.state == Dinosaur.State.WATCH and edmo.routine.errand == "crowd":
			watching[0] = true
			stood[0] = edmo.cell())
	var at: Vector2i = stood[0]
	_check(watching[0] and at.x <= x0 + 2 and Game.map.region_of(at) == pen_r,
		"it stands at its own fence and looks at him (cell %s)" % str(at))
	Game.visitors.erase(g)
	g.queue_free()
	var allo := _spawn("allosaurus", 13, 13)
	allo.hunger = 0.1
	_check(not allo.routine._go_crowd(), "a fed hunter has no interest in the guests")
	_clear()


func _mothers() -> void:
	var mom := _spawn("allosaurus", 10, 13)
	mom.male = false
	var young := _spawn("allosaurus", 13, 13, 0.3)
	young.mother = mom.number
	var raptor := _spawn("deinonychus", 20, 13)
	raptor.hunger = 0.8
	raptor._start_hunt(young)
	raptor.stalking = false
	_check(mom._guard_brood() and mom.state == Dinosaur.State.DEFEND and mom._target == raptor,
		"a mother Allosaurus faces a raptor after her young (%s)" % mom.state_name())
	_run(20.0)
	_check(not young.dead and raptor.state != Dinosaur.State.HUNT and raptor._hunt_rest > 0.0,
		"she drives it off (young dead %s, raptor %s)" % [young.dead, raptor.state_name()])
	var rex := _spawn("tyrannosaurus", 20, 16)
	raptor.state = Dinosaur.State.IDLE
	mom.state = Dinosaur.State.IDLE
	rex.hunger = 0.8
	# She is whole and her young beside her: only the hunter's size stops her.
	mom.health = mom.max_health()
	mom.position = Game.map.cell_center(_cell(10, 13))
	young.position = Game.map.cell_center(_cell(13, 13))
	rex._start_hunt(young)
	_check(not mom._guard_brood(), "but not a Tyrannosaurus")

	_clear()


func _nest(sp: String, mother: Dinosaur, dx: int, dz: int, eggs: int) -> Dictionary:
	var p := Game.map.cell_center(_cell(dx, dz))
	var nest := {"species": sp, "x": p.x, "z": p.z, "eggs": eggs, "left": 1.0, "band": 0,
		"mother": mother.number, "sire": -1, "genes": []}
	Game.wildlife.nests.append(nest)
	return nest


func _nests() -> void:
	var w := Game.wildlife
	var edmo := _spawn("edmontosaurus", 4, 4)
	edmo.male = false
	var nest := _nest("edmontosaurus", edmo, 13, 13, 3)
	var raptor := _spawn("deinonychus", 20, 6)
	raptor.hunger = 0.7
	_check(not w.guarded(nest), "an Edmontosaurus cannot guard her nest")
	_check(raptor._go_raid() and raptor.state_name() == "Going for a nest's eggs", "a hungry raptor goes for an unguarded nest (%s)" % raptor.state_name())
	var before := raptor.hunger
	_run(30.0)
	_check(int(nest["eggs"]) < 3 and raptor.hunger < before, "and eats eggs (%d left, hunger %.2f to %.2f)" % [int(nest["eggs"]), before, raptor.hunger])
	w.nests.erase(nest)
	# A fresh raptor on dry land: fed, the first may have gone for a wade.
	_made.erase(raptor)
	raptor.remove()
	raptor = _spawn("deinonychus", 20, 6)
	var trike := _spawn("triceratops", 13, 15)
	trike.male = false
	var nest2 := _nest("triceratops", trike, 13, 13, 3)
	raptor.hunger = 0.7
	raptor.state = Dinosaur.State.IDLE
	_check(w.guarded(nest2) and not raptor._go_raid(), "a raptor leaves a guarded nest alone")
	trike.position = Game.map.cell_center(_cell(7, 7))
	_check(raptor._go_raid(), "and goes for it when she has wandered off")
	raptor._route_to(Game.map.world_to_cell(raptor._nest_point()))
	_check(trike._guard_brood() and trike.state == Dinosaur.State.DEFEND and trike.state_name() == "Guarding its nest",
		"she comes back to see the thief off (%s)" % trike.state_name())
	_run(30.0)
	_check(int(nest2["eggs"]) > 0 and raptor._food_kind != "eggs" or raptor.state not in [Dinosaur.State.TO_FOOD, Dinosaur.State.EAT],
		"the raptor is driven off and eggs are left (%d, %s)" % [int(nest2["eggs"]), raptor.state_name()])
	w.nests.erase(nest2)
	_clear()
	_hunter_nest()


## A hunter's nest: both parents watch it from further off, the sire sees a
## thief off, the thief keeps off nests afterward, a fed parent goes back.
func _hunter_nest() -> void:
	var w := Game.wildlife
	var mom := _spawn("allosaurus", 1, 1)
	mom.male = false
	var sire := _spawn("allosaurus", 3, 1)
	sire.male = true
	var nest := _nest("allosaurus", mom, 22, 22, 3)
	nest["sire"] = sire.number
	var raptor := _spawn("deinonychus", 12, 4)
	raptor.hunger = 0.7
	_check(not w.guarded(nest) and raptor._go_raid(), "a raptor goes for a hunter's nest with both parents away")
	raptor.state = Dinosaur.State.IDLE
	raptor._nest = {}
	raptor._food_kind = ""
	sire.position = Game.map.cell_center(_cell(14, 22))
	_check(w.guarded(nest) and not raptor._go_raid(), "but not with the sire 16 m off")
	sire.position = Game.map.cell_center(_cell(3, 1))
	_check(raptor._go_raid(), "goes again once he has gone")
	sire.position = Game.map.cell_center(_cell(22, 10))
	sire.state = Dinosaur.State.IDLE
	_check(sire._guard_brood() and sire.state == Dinosaur.State.DEFEND and sire._target == raptor,
		"the sire comes from 24 m to see the thief off (%s)" % sire.state_name())
	_run(30.0)
	_check(int(nest["eggs"]) > 0 and raptor._raid_rest > 0.0 and not raptor._go_raid(),
		"the raptor is driven off and keeps off nests (%d eggs, rest %.0f)" % [int(nest["eggs"]), raptor._raid_rest])
	var was := Game.reserve
	Game.reserve = true
	sire.position = Game.map.cell_center(_cell(3, 1))
	sire.state = Dinosaur.State.IDLE
	mom.state = Dinosaur.State.IDLE
	mom.hunger = 0.3
	mom.position = Game.map.cell_center(_cell(1, 1))
	_check(mom._tend_nest() and mom.state == Dinosaur.State.PATROL, "a fed mother goes back to her nest (%s)" % mom.state_name())
	mom.position = Game.map.cell_center(_cell(21, 22))
	sire.hunger = 0.3
	_check(not sire._tend_nest(), "and the sire is free to hunt while she is there")
	Game.reserve = was
	w.nests.erase(nest)
	_clear()


func _chorus() -> void:
	Game.day_time = 0.9
	var a := _spawn("allosaurus", 8, 8)
	var b := _spawn("allosaurus", 18, 6)
	for i in 200:
		a._dusk_call()
		if a._chorus_day == Game.day:
			break
	_check(a._chorus_day == Game.day and b._answer_t >= 0.0, "a hunter calls at dusk and another hears it")
	_run(6.0)
	_check(b._chorus_day == Game.day, "and answers (%s, hunger %.2f)" % [b.state_name(), b.hunger])
	Game.day_time = 0.15
	_clear()


func _practice() -> void:
	var young := _spawn("allosaurus", 8, 13, 0.4)
	var goat := Game.livestock.release_grown("goat", _cell(16, 13))
	goat.set_process(false)
	young.routine._practice()
	_check(young.state == Dinosaur.State.PLAY and young.routine.quarry == goat and young.state_name() == "Practicing its hunt",
		"a young Allosaurus practices on a goat (%s)" % young.state_name())
	_run(15.0)
	_check(not goat.dead and goat._scare_t > 0.0 and young.state != Dinosaur.State.PLAY, "it runs at it and sends it off unharmed")
	goat.remove()
	_clear()


func _together() -> void:
	var a := _spawn("edmontosaurus", 6, 6)
	var b := _spawn("edmontosaurus", 14, 10)
	a.routine.bed = _cell(6, 6)
	var near := 0
	for i in 10:
		b.routine.bed = ParkMap.NO_CELL
		b.position = Game.map.cell_center(_cell(14, 10))
		b.routine._seek_bed()
		var d2 := b.routine.bed.distance_squared_to(a.routine.bed)
		near += 1 if d2 >= 1 and d2 <= 16 else 0
	_check(near >= 7, "a herd beds down together (%d of 10 beside the other)" % near)
	_clear()


func _people() -> void:
	var shy := _spawn("edmontosaurus", 13, 13)
	var curious := _spawn("edmontosaurus", 16, 16)
	curious.routine.temperament = DinoRoutine.Temperament.CURIOUS
	var at := Game.map.cell_center(_cell(13, 10))
	var from := shy._flat_dist(at)
	_check(shy.react_to_owner(at) and Game.map.cell_center(shy._goal_cell).distance_to(at) > from, "a shy animal walks off from the owner on foot")
	at = Game.map.cell_center(_cell(16, 8))
	_check(curious.react_to_owner(at) and curious.state == Dinosaur.State.WANDER
		and Game.map.cell_center(curious._goal_cell).distance_to(at) < curious._flat_dist(at), "a curious one comes closer to look")
	_check(curious._look.distance_to(at) < 0.1, "and looks at him")
	_clear()
