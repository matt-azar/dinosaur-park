# Additional observations in a temporary 0.3.1 main scene, using its
# BehaviorTest exhibit, unmodified steering, job checks and social routines.
# reference.py --probe tools/comparison/herd.gd --marker "HERD PROBE PASS" -- --brushtest --demo --speed=0
	if _frame != 10:
		return
	var pen := BehaviorTest.new()
	Animals.seed_all(1874)
	assert(pen._make_pen())
	Game.speed = 1.0
	var a := pen._spawn("edmontosaurus", 10, 9)
	var f := pen._spawn("edmontosaurus", 12, 9)
	var closer := pen._spawn("edmontosaurus", 10, 8)
	a.routine.familiar = f.number
	assert(a.routine._companion() == f)
	assert(a.routine._greet(f))
	var reply := f.routine._reply_in
	assert(f.routine._reply_in > 1.6 and f.routine._reply_in < 1.8)
	pen._run(1.9)
	assert(f.routine.familiar == a.number and f.routine._reply_in < 0)
	print("HERD greeting delay=", reply, " familiar=", f.routine.familiar, " cooldown=", f.routine.social_cooldown, " spacing=", a.routine._spacing(f))
	pen._clear()
	var mom := pen._spawn("edmontosaurus", 20, 15)
	closer = pen._spawn("edmontosaurus", 10, 15)
	var calf := pen._spawn("edmontosaurus", 7, 15, 0.45)
	calf.mother = mom.number
	mom.state = Dinosaur.State.EAT
	assert(calf.routine._companion() == mom and calf.routine._follow(mom))
	assert(calf._goal_cell != mom.cell())
	print("HERD calf prefers mother=", calf.routine.partner == mom, " gap=", map.cell_center(calf._goal_cell).distance_to(mom.position), " mother eating=", mom.state == Dinosaur.State.EAT)
	pen._clear()
	var pond := pen._cell(20, 20)
	Game.terrain.apply_brush(Vector2(pond.x, pond.y), 3.5, "flatten", 1.0, -2.8)
	map.ensure_regions()
	a = pen._spawn("edmontosaurus", 8, 15)
	f = pen._spawn("edmontosaurus", 15, 15)
	a.thirst = 0.35
	f.thirst = 0.78
	assert(f._go_drink())
	for n in 50:
		a.routine.choose()
		if a.state == Dinosaur.State.TO_WATER:
			break
		a.state = Dinosaur.State.IDLE
		a._route.clear()
	var together := a.state == Dinosaur.State.TO_WATER and a._goal_cell != f._goal_cell
	print("HERD water together=", together, " banks=", a._goal_cell, "/", f._goal_cell, " separation=", a._goal_cell.distance_to(f._goal_cell))
	assert(together and a._goal_cell.distance_to(f._goal_cell) < 3.0)
	pen._run(25.0)
	assert(a.thirst < 0.1 and f.thirst < 0.1)
	print("HERD water after 25s thirst=", a.thirst, "/", f.thirst)
	pen._clear()
	for job in ["treat", "spay"]:
		a = pen._spawn("triceratops", 0, 9)
		a.position.x -= 0.2
		assert(map.fence_edge_near(a.position, 8.0) != ParkMap.NO_EDGE)
		var jeep := Vehicle.new()
		jeep.job = {"type":job, "target":a}
		Game.staff.vehicles.append(jeep)
		assert(a._stand_for_treatment())
		var goal := a._goal_cell
		assert(map.in_bounds(goal) and goal.x > a.cell().x)
		assert(a._stand_for_treatment() and a._goal_cell == goal)
		jeep.job.clear()
		assert(not a._stand_for_treatment() and not a._for_ranger)
		print("HERD ", job, " step=", goal - a.cell(), " repeated=no released=yes")
		Game.staff.vehicles.erase(jeep)
		jeep.free()
		pen._clear()
	for kind in ["edmontosaurus", "triceratops", "stegosaurus", "ankylosaurus", "brachiosaurus", "thescelosaurus", "deinonychus", "allosaurus", "tyrannosaurus", "spinosaurus", "deinosuchus", "quetzalcoatlus"]:
		var first := pen._spawn(kind, 8, 9)
		var second := pen._spawn(kind, 11, 9)
		first.male = true
		second.male = false
		var park_spar := first.routine._can_spar(second)
		Game.reserve = true
		assert(not first.routine._can_spar(second))
		second.male = true
		var wild_spar := first.routine._can_spar(second)
		Game.reserve = false
		print("HERD ", kind, " spar mixed=", park_spar, " reserve males=", wild_spar, " need=", first.food_per_day(), " stomach=", first.stomach(), " speed=", first.pace)
		pen._clear()
	var stalker := pen._spawn("deinonychus", 3, 8)
	var backup := pen._spawn("deinonychus", 5, 8)
	var prey := pen._spawn("edmontosaurus", 19, 8)
	stalker._start_hunt(prey)
	backup._start_hunt(prey)
	assert(stalker.stalking and backup.stalking)
	stalker._stalk(44.9)
	assert(stalker.stalking and stalker._hunt_t == 0.0)
	stalker._stalk(0.2)
	assert(not stalker.stalking and not backup.stalking and stalker._hunt_t == 0.0)
	var reach := 3.4 * stalker.size() + 1.2 + 1.5 * prey.bulk()
	prey.position = stalker.position + Vector3(reach - 0.01, 0, 0)
	assert(stalker.can_bite(prey))
	prey.position.x += 0.02
	assert(not stalker.can_bite(prey))
	prey.position.x -= 0.02
	stalker._hunt_t = 31.9
	stalker.bite(0.1)
	assert(stalker._hunt_t == 0.0)
	print("HERD rush after 45s, partner running=", not backup.stalking, " bite reach=", reach, " contact timer=", stalker._hunt_t)
	pen._clear()
	a = pen._spawn("deinosuchus", 14, 20)
	f = pen._spawn("thescelosaurus", 10, 20)
	a.hunger = 0.42
	a.water_habitat.bank = pen._cell(14, 20)
	a.position = map.cell_center(pond)
	a.state = Dinosaur.State.SWIM
	Animals.refresh()
	assert(a.water_habitat._ambush_prey(a) == null)
	f.position = map.cell_center(pen._cell(14, 20))
	Animals.refresh()
	assert(a.water_habitat._ambush_prey(a) == f)
	a._target = f
	a.state = Dinosaur.State.AMBUSH
	var surge := 0.0
	for step in 71:
		surge += 0.05
		a.water_habitat._step_lunge(a, 0.05)
		if a.state != Dinosaur.State.AMBUSH:
			break
	print("HERD surge at 12 m after passing 20 m prey, seconds=", surge, " cooldown=", a.water_habitat.cooldown, " prey health=", f.health, " landed=", not map.is_water(a.cell()))
	assert(a.state == Dinosaur.State.HUNT and a.water_habitat.cooldown == 16 and f.health < 1)
	pen._clear()
	var feeder := BuildTool.spawn_building("herbivore_feeder", pen._cell(12, 11))
	map.ensure_regions()
	a = pen._spawn("edmontosaurus", 8, 11)
	f = pen._spawn("edmontosaurus", 18, 11)
	a.hunger = 0.95
	f.hunger = 0.95
	var district := map.region_of(a.cell())
	assert(a._go_feeder(district) and f._go_feeder(district))
	var coverage := a._feeder_coverage(district)
	var left_goal := a._goal_cell
	var right_goal := f._goal_cell
	pen._run(17)
	print("HERD feeder coverage=", coverage, " after=", a._feeder_coverage(district), " feeder kg/day=", Dinosaur.FEEDER_KG, " two sides=", left_goal, "/", right_goal, " hunger=", a.hunger, "/", f.hunger)
	assert(coverage > 0 and coverage == a._feeder_coverage(district) and left_goal != right_goal)
	assert(a.hunger < 0.2 and f.hunger < 0.2 and is_instance_valid(feeder))
	pen._clear()
	Game.reserve = true
	for patch_z in ceili(float(map.n) / Livestock.PATCH):
		for patch_x in ceili(float(map.n) / Livestock.PATCH):
			Game.livestock.set_patch(Vector2i(patch_x, patch_z), 0.03)
	for species in ["triceratops", "allosaurus"]:
		a = pen._spawn(species, -2, 10)
		a.hunger = 0.95
		assert(a.desperate())
		assert(Game.wildlife.fresh_ground(a, a.cell(), 60) == ParkMap.NO_CELL)
		var depart := a.cell()
		var success := false
		for attempt in 8:
			if a._range_far():
				success = true
				break
		assert(success)
		var destination := a._goal_cell
		assert(a.state == Dinosaur.State.PATROL and a._prowl_t == 20)
		assert(map.region_of(depart) == map.region_of(destination))
		assert(a._range_far() and a._goal_cell == destination)
		print("HERD ", species, " barren search=", depart.distance_to(destination), " cells, lease=", a._prowl_t, " same region and retained course")
		pen._clear()
	Game.livestock.regrow_all()
	# Hold population and relative positions fixed so the choice depends
	# on injury, size and scarcity separately from the island's census.
	var rex := pen._spawn("tyrannosaurus", 1, 6)
	var nearer := pen._spawn("edmontosaurus", 6, 6)
	var farther := pen._spawn("edmontosaurus", 8, 6)
	var wild := Game.wildlife
	wild._pop_day = Game.day
	wild._pop = {"edmontosaurus": 16, "livestock": 0}
	rex.hunger = 0.65
	rex.health = 1.0
	nearer.position = rex.position + Vector3(10, 0, 0)
	farther.position = rex.position + Vector3(14, 0, 0)
	Animals.refresh()
	assert(Predation.pick(rex, pen.pen_r) == nearer)
	farther.health = 0.59
	assert(Predation.pick(rex, pen.pen_r) == farther)
	farther.health = 1.0
	farther.growth = 0.65
	assert(Predation.pick(rex, pen.pen_r) == farther)
	farther.growth = 1.0
	farther.position = rex.position + Vector3(48, 0, 0)
	nearer.position = rex.position + Vector3(46, 0, 0)
	wild._pop["edmontosaurus"] = 10
	Animals.refresh()
	assert(Predation.pick(rex, pen.pen_r) == null)
	nearer.health = 0.59
	assert(Predation.pick(rex, pen.pen_r) == nearer)
	print("HERD predation chose healthy 10 m, injured or young 14 m, rejected scarce 46 m until injury")
	pen._clear()
	Game.reserve = false
	stalker = pen._spawn("deinonychus", 8, 6)
	var far_ally := pen._spawn("deinonychus", 14, 6)
	var near_ally := pen._spawn("deinonychus", 10, 6)
	far_ally.hunger = 0.6
	near_ally.hunger = 0.6
	Animals.refresh()
	assert(Predation.partner(stalker, pen.pen_r) == near_ally)
	near_ally.state = Dinosaur.State.FLEE
	assert(Predation.partner(stalker, pen.pen_r) == far_ally)
	near_ally.state = Dinosaur.State.IDLE
	far_ally.state = Dinosaur.State.HUNT
	assert(Predation.partner(stalker, pen.pen_r) == far_ally)
	print("HERD hunting partner nearest available or active hunter first")
	pen._clear()
	pen.free()
	print("HERD PROBE PASS")
	get_tree().quit()
