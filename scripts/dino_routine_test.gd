class_name DinoRoutineTest
extends Node
## --demo --dinotest: observe an ordinary day, then exercise interruptions
## and relationships that would be rare (or destructive) in the demo park.

var observed := {}
var traits := {}
var failures: Array[String] = []
var start_day := 0
var midpoint_nap := false
var replied := false
var only_fish := false   # --fishtest: only _check_fish, at once
var run_speed := 1.0      # the run's own speed, put back for the checks after the day


func _process(_delta: float) -> void:
	if only_fish:
		_check_fish()
		print("FISHTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
		get_tree().quit(0 if failures.is_empty() else 1)
		set_process(false)
		return
	if start_day == 0:
		Game.day_time = 0.0
		start_day = Game.day
		# The ordinary day is only watched, so it passes at 4x (a quarter of the
		# frames, the same activities); the checks after it run at the run's own speed.
		run_speed = Game.speed
		Game.set_speed(4.0)
		for d in Game.dinosaurs:
			traits[d.routine.temperament] = true
		for offset in [Vector2i(-15, 33), Vector2i(-14, 32), Vector2i(-14, 34)]:
			Game.map.add_tree(Vector2i(Game.map_cells / 2, 0) + offset)
		return
	for d in Game.dinosaurs:
		if not observed.has(d.state):
			observed[d.state] = d.state_name()
		if d.state == Dinosaur.State.DOZE and Game.day_time > 0.36 and Game.day_time < 0.62:
			midpoint_nap = true
		replied = replied or d.routine.familiar != -1
	if start_day == Game.day:
		return
	Game.set_speed(run_speed)
	_check(traits.size() > 1, "hatchlings have distinct temperaments")
	for activity in [Dinosaur.State.EAT, Dinosaur.State.DRINK, Dinosaur.State.FOLLOW, Dinosaur.State.GREET,
			Dinosaur.State.WATCH, Dinosaur.State.PATROL, Dinosaur.State.INVESTIGATE]:
		_check(observed.has(activity), "observed " + Dinosaur.STATE_NAMES[activity])
	_check(midpoint_nap and replied, "midday rest and a completed call and answer")
	for d in Game.dinosaurs:
		_check(not d.dead and not d.loose and d.health > 0.8, "%s healthy and contained" % d.display_name)
	_check_interruptions()
	_check_pack_hunt()
	_check_swimming()
	_check_goats()
	_check_wading()
	_check_track_bridge()
	_check_owner_swims()
	_check_ambush()
	_check_fish()
	print("DINOTEST %s (day's activities %s; %d temperaments; midday rest %s; answered calls %s)" % [
		"PASS" if failures.is_empty() else "FAIL", observed.values(), traits.size(), midpoint_nap, replied])
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("DINOTEST failed: ", what)


func _stand(d: Dinosaur, c: Vector2i) -> void:
	d.place_at(c)
	d.state = Dinosaur.State.IDLE
	d.sleep_left = 0.0
	d.hunger = 0.1
	d.thirst = 0.1
	d.routine.social_cooldown = 0.0
	d.routine.fatigue = 0.1
	d.routine.familiar = -1


func _check_interruptions() -> void:
	var a := Game.dinosaurs[0]
	var b := Game.dinosaurs[1]
	var c := Vector2i(Game.map_cells / 2 - 13, 35)
	var hunter := Game.dinosaurs[4]
	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	_check(a.routine._near_companion(b), "within greeting distance")
	_check(a.routine._greet(b), "pair accepts greeting")
	a.dart(20.0)
	b._act(2.0)
	_check(b.state == Dinosaur.State.IDLE and b.routine.familiar == -1, "no answer from a sedated partner")

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	_check(a.routine._greet(b), "second greeting")
	var fence := Vector3i(c.x + 1, c.y, 1)
	Game.map.add_fences([fence])
	a._act(0.1)
	_check(Game.map.region_of(a.cell()) == Game.map.region_of(b.cell()) and a.state != Dinosaur.State.GREET,
		"a fence spur interrupts a greeting inside one region")
	Game.map.remove_fence(fence)

	for d in Game.dinosaurs:
		if d.species == a.species and d != a and d != b:
			d.dart(20.0)
	_stand(a, c)
	_stand(b, c + Vector2i(5, 0))
	a.growth = 0.2
	a.routine.choose()
	_check(a.state == Dinosaur.State.FOLLOW and a.routine.partner == b and a._goal_cell != b.cell(),
		"juvenile approaches an adult with space between bodies")
	b.carried = true
	a.routine.act(2.0)
	_check(a.state != Dinosaur.State.FOLLOW, "transport cancels following")

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	Game.day_time = 0.5
	a.routine.bed = c
	a.routine.fatigue = 0.65
	a.routine.clock_offset = 0.0   # its own clock is random, and can move noon out of its midday
	a._decide()
	_check(a.state == Dinosaur.State.DOZE and a.sleep_left == 0.0, "midday nap without tranquilization")
	var saved := a.to_dict()
	var old_routine := a.routine
	a.routine = DinoRoutine.new(a)
	a.state = Dinosaur.State.IDLE
	a.load_dict(saved)
	_check(a.state == Dinosaur.State.DOZE and a.routine.to_dict() == old_routine.to_dict(), "rest and memories survive loading")
	a.thirst = 0.95
	a._decide()
	_check(a.state == Dinosaur.State.TO_WATER, "thirst interrupts dozing")
	_check(Animals.K.drink_edge(a._goal_cell.x, a._goal_cell.y) >= 0, "it makes for a bank it can drink at, as goats do")

	_stand(a, c)
	_stand(b, c + Vector2i(-3, 0))
	_stand(hunter, c + Vector2i(6, 0))
	hunter.state = Dinosaur.State.HUNT
	hunter._target = a
	a.state = Dinosaur.State.EAT
	b.state = Dinosaur.State.DOZE
	a._decide()
	_check(a.state == Dinosaur.State.FLEE and b.state == Dinosaur.State.FLEE, "a feeding animal alarms a dozing neighbor")
	hunter.state = Dinosaur.State.IDLE

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	b.place_at(Vector2i(Game.map_cells / 2 + 10, 30))
	_check(a.routine._companion() == null, "separate exhibits cannot supply companions")
	var legacy := a.to_dict()
	legacy.erase("routine")
	legacy.erase("doze")
	a.routine = DinoRoutine.new(a)
	a.load_dict(legacy)
	var old_trait := a.routine.temperament
	a.routine = DinoRoutine.new(a)
	a.load_dict(legacy)
	_check(old_trait == a.routine.temperament and a.routine.familiar == -1, "old saves receive a repeatable profile")


func _check_pack_hunt() -> void:
	var c := Vector2i(Game.map_cells / 2 - 13, 35)
	var prey := Game.dinosaurs[0]
	_stand(prey, c + Vector2i(1, 0))
	prey.growth = 1.0
	for d in Game.dinosaurs:
		if d != prey and not d.is_carnivore():
			d.carried = true
	var first := BuildTool.spawn_dino("deinonychus", c)
	var second := BuildTool.spawn_dino("deinonychus", c + Vector2i(2, 0))
	first.hunger = 0.65
	second.hunger = 0.1
	var r := Game.map.region_of(c)
	_check(Predation.pick(first, r, Predation.DINOS) == null, "lone raptor declines adult herbivores")
	second.hunger = 0.65
	first._decide()
	second._decide()
	_check(first.state == Dinosaur.State.HUNT and second.state == Dinosaur.State.HUNT
		and first._target == prey and second._target == prey, "hungry packmates hunt the same quarry")
	var hp := prey.health
	var fence := Vector3i(c.x + 1, c.y, 1)
	Game.map.add_fences([fence])
	first._act(0.1)
	_check(prey.health == hp, "no biting through a fence spur")
	Game.map.remove_fence(fence)
	first._act(0.1)
	_check(prey.health < hp, "hunter can bite on clear ground")


func _check_swimming() -> void:
	# The preceding demo day consumes a variable number of random draws.
	Animals.seed_all(5001)
	var cx := Game.map_cells / 2
	var spino := BuildTool.spawn_dino("spinosaurus", Vector2i(cx + 14, 30))
	spino.hunger = 0.75
	var habitat := spino.water_habitat
	var poor := spino._compute_comfort()
	var small := habitat.parent.size()
	_check(small > 0 and small < WaterHabitat.REQUIRED, "small pond counts only its swimming area")
	Game.terrain.apply_brush(Vector2(cx + 10, 25), 6.0, "flatten", 1.0, -2.8)
	var better := spino._compute_comfort()
	_check(habitat.parent.size() >= WaterHabitat.REQUIRED and better > poor, "enlarging a pond improves welfare")
	# An island in the pond is still inside the exhibit: only its own cells
	# stop being water.
	var full := habitat.parent.size()
	var comfort := spino._compute_comfort()
	for i in 4:
		Game.terrain.apply_brush(Vector2(cx + 10, 25), 2.0, "flatten", 1.0, 1.0)
	var with_island := spino._compute_comfort()
	var left := habitat.parent.size()
	var island := Game.map.region_of(Vector2i(cx + 10, 25))
	_check(Game.map.is_walkable(Vector2i(cx + 10, 25)) and island != Game.map.region_of(spino.cell()), "the brush made an island in the pond")
	_check(left >= WaterHabitat.REQUIRED and left < full and full - left <= 16 and absf(with_island - comfort) < 0.05,
		"an island takes only its own cells from the swimming water (%d to %d)" % [full, left])
	_check(spino._go_eat() and spino.state == Dinosaur.State.TO_SWIM, "hungry Spinosaurus chooses to fish")
	var swam := false
	var fished := false
	# Long enough for the swim out, several catches and the swim back: how
	# long that takes depends on where in the pond it finds its fishing spot.
	for i in 14400:
		spino._process(1.0 / 120.0)
		swam = swam or (spino.state == Dinosaur.State.SWIM and Game.map.is_water(spino.cell()))
		fished = fished or (spino.state == Dinosaur.State.FISH and Game.map.is_water(spino.cell()))
		if fished and spino.state == Dinosaur.State.IDLE:
			break
	_check(swam and fished and spino.hunger < 0.55 and Game.map.is_walkable(spino.cell()), "swims, catches food and returns to dry land (hunger %.2f, state %d, walkable %s)" % [spino.hunger, spino.state, Game.map.is_walkable(spino.cell())])
	print("SPINOTEST water cells %d to %d, comfort %.2f to %.2f, swam %s, fished %s" % [small, habitat.parent.size(), poor, better, swam, fished])


## A Deinosuchus hungry for meat lies in its pool and surges at what comes to
## the bank: out on its own exhibit's land, with a strike as it lands.
func _check_ambush() -> void:
	# Keep the ambush independent of the livestock and swimming checks.
	Animals.seed_all(5002)
	var map := Game.map
	var cx := Game.map_cells / 2
	for g in Game.livestock.animals.duplicate():
		g.remove()
	# Alone in the exhibit: what the earlier parts left by the pond (where
	# they stand depends on every step before, and on how each one steers
	# round the others) would stand in its way to the water or take the goat.
	var pen := map.region_of(Vector2i(cx + 14, 30))
	for d in Game.dinosaurs.duplicate():
		if map.region_of(d.cell()) == pen:
			d.remove()
	var croc := BuildTool.spawn_dino("deinosuchus", Vector2i(cx + 14, 30))
	var home := map.region_of(croc.cell())
	_check(croc.swims() and croc.water_habitat.has_pool(croc), "the Deinosuchus has the pond to swim in")
	croc.hunger = 0.6
	croc.fish_balance = 10.0   # meat is due, not fish
	_check(croc._go_eat() and croc.state == Dinosaur.State.TO_SWIM, "hungry for meat it goes to lie in wait (state %d)" % croc.state)
	for i in 7200:
		croc._process(1.0 / 120.0)
		if croc.state == Dinosaur.State.SWIM and croc.water_habitat.path.is_empty():
			break
	_check(croc.state == Dinosaur.State.SWIM and map.is_water(croc.cell()), "it floats in the pond")
	for i in 600:
		croc._process(1.0 / 120.0)
	_check(croc.state == Dinosaur.State.SWIM, "with nothing on the bank it waits (state %d)" % croc.state)
	# A goat on the nearest bank of its exhibit.
	var spot := ParkMap.NO_CELL
	var here := croc.cell()
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var c := here + Vector2i(dx, dz)
			if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == home \
					and (spot == ParkMap.NO_CELL or c.distance_squared_to(here) < spot.distance_squared_to(here)):
				spot = c
	_check(spot != ParkMap.NO_CELL, "there is a bank within reach of where it floats")
	if spot == ParkMap.NO_CELL:
		return
	var goat := Game.livestock.release_grown("goat", spot)
	var lunged := false
	var landed := false
	for i in 1200:
		croc._process(1.0 / 120.0)
		lunged = lunged or croc.state == Dinosaur.State.AMBUSH
		if lunged and croc.state != Dinosaur.State.AMBUSH:
			landed = true
			break
	_check(lunged and landed, "it surges at the goat and lands (lunged %s, state %d)" % [lunged, croc.state])
	_check(goat.dead or goat.health < 1.0, "the first strike comes as it lands")
	# Where the bank is too narrow for its body (12 m long, facing the fence
	# 4 m off) it strikes from the water's edge instead (2026-12-14).
	var narrow := map.is_water(croc.cell()) and croc._flat_dist(goat.position) < 3.4 * croc.size() + 4.0
	_check((map.is_walkable(croc.cell()) and map.region_of(croc.cell()) == home) or narrow,
		"it comes out on its own exhibit's land, or strikes from the water's edge where the bank is too narrow for it (in the water %s)" % map.is_water(croc.cell()))
	_check(map.body_fence(croc.position.x, croc.position.z, croc._heading, croc.body_shapes()) <= 0.0, "with no part of it over the fence")
	_check(croc.state in [Dinosaur.State.HUNT, Dinosaur.State.TO_FOOD, Dinosaur.State.EAT], "and the hunt goes on from there (state %d)" % croc.state)
	print("AMBUSHTEST lunged %s, goat dead %s, croc on land %s" % [lunged, goat.dead, map.is_walkable(croc.cell())])
	# From the water it judges what it can take by the chase's limit (Matt,
	# 2026-12-13): starving, four times its own health (a flat 2.4 before).
	croc.hunger = 0.9
	_check(is_equal_approx(Predation.might(croc).x, croc.rated_health() * 4.0), "a starving lurker judges prey as a chase does (%.0f)" % Predation.might(croc).x)
	goat.remove()
	croc.remove()


## Fish are a stock that fishing runs down and that grows back (Fishery), and
## the Quetzalcoatlus fishes from the bank and flies long errands, landing
## inside its own exhibit and never loose.
func _check_fish() -> void:
	var map := Game.map
	var fishery := Game.fishery
	var cx := Game.map_cells / 2
	# The stock: a pond's patch runs down under fishing and comes back.
	var q := BuildTool.spawn_dino("quetzalcoatlus", Vector2i(cx + 14, 30))
	var home := map.region_of(q.cell())
	_check(q.fishes() and not q.swims() and q.flies(), "the Quetzalcoatlus fishes from the bank and flies")
	var shore: Array = []
	for i: int in map.drink_shore(home):
		shore.append(map.cell_of(i))
	_check(not shore.is_empty(), "its exhibit has a bank")
	if shore.is_empty():
		q.remove()
		return
	var water := ParkMap.NO_CELL
	for c: Vector2i in shore:
		water = q._water_beside(c)
		if water != ParkMap.NO_CELL:
			break
	_check(water != ParkMap.NO_CELL, "there is water beside the bank")
	if water == ParkMap.NO_CELL:
		q.remove()
		return
	var full := fishery.density(water)
	var got := 0.0
	for i in 400:
		got += fishery.catch_at(water, 5.0)
	var low := fishery.density(water)
	_check(full > 0.95 and low < 0.3 and got > 0.0, "fishing runs a patch down (%.2f to %.2f, %.0f kg caught)" % [full, low, got])
	_check(fishery.catch_at(water, 5.0) <= 0.0 or fishery.density(water) >= Fishery.SEED * 0.99, "a few are always left to breed")
	fishery.clock += Game.DAY_LENGTH * 6.0
	var back := fishery.density(water)
	_check(back > low + 0.2, "and it grows back over days (%.2f after six)" % back)
	var saved := fishery.to_dict()
	fishery.clock += Game.DAY_LENGTH * 30.0
	fishery.from_dict(saved)
	_check(absf(fishery.density(water) - back) < 0.01, "the stock is saved")
	fishery.clock += Game.DAY_LENGTH * 30.0
	# Fishing from the bank.
	q.hunger = 0.75
	q.fish_balance = -5.0
	q.fish_poor = 0.0
	var before := q.hunger
	var fished := false
	_check(q._go_eat() and q._food_kind == "fish", "hungry for fish it makes for the bank (state %d, kind %s)" % [q.state, q._food_kind])
	for i in 14400:
		q._process(1.0 / 60.0)
		fished = fished or q.state == Dinosaur.State.FISH
		if fished and q.state != Dinosaur.State.FISH:
			break
	_check(fished and q.hunger < before, "it fishes from the bank and eats (hunger %.2f to %.2f)" % [before, q.hunger])
	_check(map.is_walkable(q.cell()) and map.region_of(q.cell()) == home, "and stays on its own land")
	# A fished-out pool sends it to the feeder instead.
	var pool: Array = []
	for c: Vector2i in shore:
		var w := q._water_beside(c)
		if w != ParkMap.NO_CELL:
			pool.append(w)
	for i in 2000:
		fishery.catch_at(pool[i % pool.size()], 50.0)
	_check(fishery.pool_stock(pool).x < 0.3, "the whole pond can be fished out (%.2f)" % fishery.pool_stock(pool).x)
	# Flight: a long walk in its exhibit is flown, and it lands inside. The
	# demo's exhibits are small, so where none is wide enough it flies over
	# the open land in the north and must land in the region it left.
	var far := ParkMap.NO_CELL
	var at := q.cell()
	var wide := false
	for dz in range(-60, 61, 2):
		for dx in range(-60, 61, 2):
			var c := at + Vector2i(dx, dz)
			if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == home and c.distance_to(at) * Game.CELL >= Flight.FLY_FROM:
				wide = true
	if not wide:
		var open := map.nearest_walkable(Vector2i(cx, map.n - 40), 20)
		if open != ParkMap.NO_CELL:
			q.place_at(open)
			at = open
			home = map.region_of(open)
	for dz in range(-60, 61, 2):
		for dx in range(-60, 61, 2):
			var c := at + Vector2i(dx, dz)
			if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == home \
					and (far == ParkMap.NO_CELL or c.distance_squared_to(at) > far.distance_squared_to(at)):
				far = c
	var fly_far := far != ParkMap.NO_CELL and far.distance_to(at) * Game.CELL >= Flight.FLY_FROM
	if fly_far:
		q.hunger = 0.1
		q.thirst = 0.1
		q.state = Dinosaur.State.WANDER
		_check(q._route_to(far), "a route to the far end of its exhibit")
		var flew := false
		var high := 0.0
		var loose := false
		for i in 7200:
			q._process(1.0 / 60.0)
			if q.flight.active:
				flew = true
				high = maxf(high, q.position.y - map.road_y(q.position.x, q.position.z))
				loose = loose or q.exhibit_region() != home
			elif flew:
				break
		_check(flew and high > 10.0 and not q.flight.active, "it flies the long way (%.0f m up)" % high)
		_check(not loose and map.region_of(q.cell()) == home, "it lands where it may and counts as where it took off until down")
		print("FLIGHTTEST flew %s, %.0f m up, landed at %s" % [flew, high, q.cell()])
	else:
		print("FLIGHTTEST skipped: the exhibit is under %d m across" % int(Flight.FLY_FROM))
	_check_stray(q, Vector2i(cx + 14, 30))
	print("FISHTEST patch %.2f to %.2f, back to %.2f in six days, fished %s" % [full, low, back, fished])
	q.remove()


## Matt, 2026-12-12: a park's Quetzalcoatlus comes home (hand-reared, collared),
## but hungry over a fished-out pool, or blown off course in a storm, it comes
## down loose on public ground, Paula says why, and the rangers bring it home.
func _check_stray(q: Dinosaur, pen: Vector2i) -> void:
	var map := Game.map
	q.place_at(pen)
	q.home_cell = pen
	q.flight.land(q)
	q._update_loose()
	var home := map.region_of(pen)
	_check(map.is_exhibit(home) and not q.loose and Flight.may_stray(q), "back in its exhibit it may stray")
	q.fish_poor = 0.0
	q.hunger = 0.9
	var out := false
	for i in 2000:
		out = out or Flight.wants_out(q, 1.0)
	_check(not out, "a hungry one with fish in its water stays")
	q.fish_poor = 60.0
	# Counted over many seconds (the first try alone came in under 10 s by
	# chance one time in 25): about one in STRAY_HUNGRY_TIME.
	var outs := 0
	for i in 4000:
		if Flight.wants_out(q, 1.0):
			outs += 1
	var want := 4000.0 / Flight.STRAY_HUNGRY_TIME
	_check(outs > want * 0.5 and outs < want * 2.0, "with its water fished out it flies off for fish now and then (%d times in 4000 s)" % outs)
	var spot := Flight.stray_spot(q, true)
	_check(spot != ParkMap.NO_CELL and map.is_region_public(map.region_of(spot)), "to public ground")
	if spot == ParkMap.NO_CELL:
		return
	Animals.seed_all(31)
	q.state = Dinosaur.State.WANDER
	q.fish_poor = 100000.0
	q.hunger = 0.9
	var flew := false
	var states := {}
	# Up to about 22 game-minutes: it flies off about once in
	# STRAY_HUNGRY_TIME of the time it spends in a stray state (about half
	# of it), so in 11 minutes one run in 14 never went (2026-12-14, when the
	# fences' bodies changed its day).
	for i in 40000:
		if not flew:
			q.hunger = 0.9   # no meat in its pen in this test: it stays hungry
		q._process(1.0 / 30.0)
		states[q.state] = true
		flew = flew or q.flight.active
		if flew and not q.flight.active:
			break
	q._update_loose()
	_check(flew and q.loose and q.stray_why == "fish", "it flew off and came down loose (flew %s, loose %s, why '%s', states %s)" % [flew, q.loose, q.stray_why, states.keys()])
	_check(map.region_of(q.home_cell) == home, "its home is still its exhibit")
	var hunts := q.is_carnivore() and q.loose and q.stray_why == ""
	_check(not hunts, "a stray does not hunt guests")
	_check(Game.paleo == null or q.stray_why != "", "Paula has said why")
	# Rangers bring it home: darted, it lands, is carried and set down at home.
	q.place_at(q.home_cell)
	q._update_loose()
	_check(not q.loose and q.stray_why == "", "set down at home it is contained again")
	# A storm: a flight then can end outside.
	Game.events.force_storm(600.0, 0.95)
	Game.events.storm = 1.0
	var blown := 0
	for i in 40:
		var to: Array[Vector3] = [map.cell_center(pen + Vector2i(1, 0))]
		q.flight.start(q, to)
		if q.flight.strayed == "storm":
			blown += 1
		q.flight.strayed = ""
		q.flight.land(q)
		q.place_at(pen)
	_check(blown > 8 and blown < 32, "in a severe storm about half its flights are blown off course (%d of 40)" % blown)
	Game.events.storm = 0.0
	Game.events.weather = "clear"
	print("STRAYTEST fish %d times in 4000 s, blown %d of 40" % [outs, blown])


## Livestock Feeders let goats and pigs out, only hungry carnivores hunt them,
## a meal is counted in kilograms and a Spinosaurus takes half its food as fish.
func _check_goats() -> void:
	var stock := Game.livestock
	var feeder: Building = null
	for b in Game.buildings:
		if Livestock.is_feeder(b):
			feeder = b
	var allo: Dinosaur = null
	var spino: Dinosaur = null
	for d in Game.dinosaurs:
		if d.species == "allosaurus" and not d.dead:
			allo = d
		elif d.species == "spinosaurus":
			spino = d
	_check(feeder != null and allo != null and spino != null, "the demo has a Livestock Feeder, an Allosaurus and the test's Spinosaurus")
	if feeder == null or allo == null or spino == null:
		return
	var in_day := stock.released
	_check(in_day > 0 and in_day <= ceili(Livestock.per_day()) + 1, "the feeder let animals out during the day, no more than its rate (%d)" % in_day)
	for id: String in Game.SPECIES:
		var info: Dictionary = Game.SPECIES[id]
		var share := float(info["food"]) / float(info["mass"])
		_check(share > 0.005 and share < 0.05, "%s eats a believable share of its weight a day (%.1f%%)" % [id, share * 100.0])
	for g in stock.animals.duplicate():
		g.remove()
	# The tests before this one moved the hunter: back beside its feeder.
	var beside := Game.map.access_cells(feeder, "dino")
	_stand(allo, beside[0] + Vector2i(0, 4))
	var spot := stock._release_cell(feeder)
	_check(spot != ParkMap.NO_CELL and Game.map.region_of(spot) == allo.exhibit_region(), "the feeder opens into the hunter's exhibit")
	# The player's switch: off lets nothing out, on lets one out however many are about.
	for i in 5:
		stock.release(feeder, spot)
	feeder.feeder_on = false
	stock._timers[feeder.get_instance_id()] = 0.5
	stock._acc = 2.0
	stock._step(0.0)
	_check(stock.animals.size() == 5 and stock.next_release(feeder) < 0.0, "a feeder switched off lets nothing out")
	feeder.feeder_on = true
	stock._acc = 2.0
	stock._step(0.0)
	_check(stock.animals.size() == 6 and stock.next_release(feeder) > 0.0, "switched on it lets one out with five already about (%d)" % stock.animals.size())
	# No carnivore to feed: it lets them out all the same.
	allo.carried = true
	spino.carried = true
	_check(stock._release_cell(feeder) != ParkMap.NO_CELL, "and with no carnivore in the enclosure")
	allo.carried = false
	var kinds := {}
	for i in 60:
		var a := stock.release(feeder, spot)
		kinds[a.kind] = int(kinds.get(a.kind, 0)) + 1
		a.remove()
	_check(int(kinds.get("goat", 0)) >= 18 and int(kinds.get("pig", 0)) >= 18, "goats and pigs come out about equally (%s of 60)" % str(kinds))
	for g in stock.animals.duplicate():
		g.remove()
	# Fed: leaves the goat alone. Hungry: hunts it, kills it, eats its fill.
	spino.carried = true
	_stand(allo, spot + Vector2i(0, 4))
	var goat := stock.release(feeder, spot, "goat")
	var full_meat := goat.meat
	allo.hunger = 0.3
	allo._decide()
	_check(allo.state != Dinosaur.State.HUNT and allo._target != goat, "a fed hunter leaves the goat alone")
	allo.state = Dinosaur.State.IDLE
	allo.hunger = 0.6
	allo._decide()
	_check(allo.state == Dinosaur.State.HUNT and allo._target == goat, "a hungry one hunts it")
	var fled := 0.0
	var from := goat.position
	var ate := false
	# Keep the chase deadline, then allow a full meal even after a late catch.
	const CHASE_STEPS := 4800
	const STEP := 1.0 / 120.0
	for i in CHASE_STEPS + ceili(Dinosaur.MEAL_TIME / STEP):
		if i >= CHASE_STEPS and not ate:
			break
		allo._process(STEP)
		stock._hunt_t = 0.0
		stock._step(0.0)
		if is_instance_valid(goat) and not goat.is_queued_for_deletion():
			goat.step(Game.sim_dt(STEP))
			if not goat.dead:
				fled = maxf(fled, goat.position.distance_to(from))
		ate = ate or (allo.state == Dinosaur.State.EAT and allo._food_kind == "goat")
		if ate and allo.state != Dinosaur.State.EAT:
			break
	var dt_scale := Game.sim_dt(1.0)
	var eaten := full_meat - (goat.meat if is_instance_valid(goat) else 0.0)
	var expect := 0.6 - eaten / allo.stomach()
	_check(goat.dead and ate and fled > 1.0, "the goat runs, is caught and eaten (ran %.1f m)" % fled)
	_check(eaten > 20.0 and absf(allo.hunger - expect) < 0.08, "the meal counts in kilograms (%.0f kg, hunger %.2f, expected %.2f)" % [eaten, allo.hunger, expect])
	# Half fish, half goat: fish when fish is due, else goats.
	for g in stock.animals.duplicate():
		g.remove()
	spino.carried = false
	_stand(spino, spot + Vector2i(0, 4))
	stock.release(feeder, spot)
	spino.hunger = 0.6
	spino.fish_balance = 10.0
	spino.water_habitat.cooldown = 0.0
	_check(spino._go_eat() and spino.state == Dinosaur.State.HUNT and spino._target is Stock, "a Spinosaurus that has had its fish hunts livestock")
	spino.state = Dinosaur.State.IDLE
	spino._target = null
	spino.fish_balance = -10.0
	_check(spino._go_eat() and spino.state == Dinosaur.State.TO_SWIM, "and one that has had its meat goes fishing")
	spino.water_habitat.finish(spino)
	# A year of its meals: the fish share comes out near half.
	var fish := 0.0
	var meat := 0.0
	var bal := 0.0
	var day := spino.food_per_day()
	for meal in 400:
		if bal <= 0.0:
			while bal < day * 0.5:
				fish += day * WaterHabitat.CATCH
				bal += day * WaterHabitat.CATCH
		else:
			meat += Livestock.mean_meat()
			bal -= Livestock.mean_meat()
	var fish_share := fish / (fish + meat)
	_check(absf(fish_share - 0.5) < 0.05, "fish is half the diet (%.0f%%)" % (fish_share * 100.0))
	print("GOATTEST %d animals let out in the day, ran %.1f m, %.0f kg eaten, hunger 0.60 to %.2f, fish share %.0f%% (speed %.0f)" % [in_day, fled, eaten, allo.hunger, fish_share * 100.0, dt_scale])
	for g in stock.animals.duplicate():
		g.remove()
	spino.remove()
	_check_herds(feeder)


## Goats and pigs gather in herds of their own kind, bolt together, breed after
## some days together, stop at the park's ceiling, can be picked and are saved.
func _check_herds(feeder: Building) -> void:
	var stock := Game.livestock
	var map := Game.map
	# Open country well away from the exhibits.
	var ground := ParkMap.NO_CELL
	for r in range(6, 60, 2):
		for k in 16:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.39) * r), 30 + roundi(sin(k * 0.39) * r))
			var ok := map.in_bounds(c) and map.region_of(c) == map.region_largest
			for dx in range(-9, 10, 3):
				for dz in range(-9, 10, 3):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and map.region_of(q) == map.region_largest and map.building_at(q) == null
			if ok:
				ground = c
				break
		if ground != ParkMap.NO_CELL:
			break
	_check(ground != ParkMap.NO_CELL, "open ground for a herd")
	if ground == ParkMap.NO_CELL:
		return
	_check_obstacles(feeder, ground)
	_check_needs(feeder, ground)
	var goats: Array[Stock] = []
	var pigs: Array[Stock] = []
	for i in 5:
		var off := Vector2i(roundi(cos(i * 1.26) * 8.0), roundi(sin(i * 1.26) * 8.0))
		goats.append(stock.release(feeder, ground + off, "goat"))
		pigs.append(stock.release(feeder, ground - off, "pig"))
	for i in 5:
		goats[i].male = i == 0
		pigs[i].male = i == 0
	_run_stock(90.0)
	var spread := 0.0
	for g in goats:
		for o in goats:
			spread = maxf(spread, g.position.distance_to(o.position))
	var pig_spread := 0.0
	for g in pigs:
		for o in pigs:
			pig_spread = maxf(pig_spread, g.position.distance_to(o.position))
	_check(spread < 26.0 and goats[1].herd == 5, "five goats let out 16 m apart gather into one herd (%.0f m across, herd %d)" % [spread, goats[1].herd])
	_check(pig_spread < 20.0 and pigs[1].herd == 5, "and the pigs into their own (%.0f m across, herd %d)" % [pig_spread, pigs[1].herd])
	# The herd moves with its oldest.
	goats[0].age = 1.0
	var was := goats[0]._anchor
	goats[0]._lead_t = 0.0
	Game.day_time = 0.4
	_run_stock(1.0)
	var moved := goats[0]._anchor.distance_to(was)
	goats[0]._lead_t = 1000.0       # no second move before they are counted
	_run_stock(60.0)
	var behind := 0.0
	for g in goats:
		behind = maxf(behind, g.position.distance_to(goats[0]._anchor))
	_check(moved > 1.0 and behind < 22.0, "the oldest leads them to new ground %.0f m off and they follow (furthest %.0f m)" % [moved, behind])
	# A fright: all of them run.
	var mid := goats[0].position
	stock.scare(mid, 30.0)
	_run_stock(3.0)
	var running := 0
	for g in goats:
		if g.state == "flee" and g.speed > 2.0:
			running += 1
	_check(running >= 4, "a fright sets the whole herd running (%d of 5)" % running)
	_run_stock(45.0)
	var after := 0.0
	for g in goats:
		for o in goats:
			after = maxf(after, g.position.distance_to(o.position))
	_check(after < 30.0, "and they are together again afterward (%.0f m across)" % after)
	# Too new to the park, then old enough: young are born.
	var before := stock.count("goat")
	for g in goats:
		g.breed_t = 2.999
	_run_stock(3.0)
	_check(stock.count("goat") == before and goats[1].breeding_note().begins_with("Too young"), "newly let out they do not breed (%s)" % goats[1].breeding_note())
	for g in goats:
		g.age = 3.2
		g.breed_t = 0.0
	_run_stock(3.0)
	_check(goats[1].breeding_note().begins_with("Will have"), "after several days together a nanny is due (%s)" % goats[1].breeding_note())
	goats[1].breed_t = 2.9999
	_run_stock(3.0)
	var kids: Array[Stock] = []
	for a in stock.animals:
		if a.kind == "goat" and a.born:
			kids.append(a)
	_check(kids.size() >= 1 and kids.size() <= 3 and kids[0].growth < 0.1 and kids[0].mother == goats[1], "she has her kids (%d)" % kids.size())
	if not kids.is_empty():
		_run_stock(30.0)
		_check(kids[0].hunger == 0.0 and kids[0].thirst == 0.0, "a kid is suckled: no hunger or thirst of its own")
		_check(kids[0].position.distance_to(goats[1].position) < 6.0 and kids[0].size() < 0.6, "a kid keeps by its mother (%.1f m)" % kids[0].position.distance_to(goats[1].position))
		kids[0].age = 2.99
		kids[0].growth = 0.999
		_run_stock(4.0)
		_check(kids[0].growth >= 1.0 and kids[0].mother == null, "and grows up")
	# A lone sow, however old, has none.
	var sow := stock.release(feeder, ground + Vector2i(0, 60) if map.is_walkable(ground + Vector2i(0, 60)) else ground, "pig")
	for g in pigs:
		g.remove()
	sow.male = false
	sow.age = 9.0
	sow.position = map.cell_center(ground)
	_run_stock(3.0)
	_check(sow.breed_t == 0.0 and sow.breeding_note().begins_with("Will not breed"), "a sow on her own does not breed (%s)" % sow.breeding_note())
	# Picked by a ray, as a click or a bullet would.
	var eye := sow.position + Vector3(0, 30, 20)
	var hit := stock.pick(eye, (sow.position + Vector3(0, 0.4, 0) - eye).normalized(), 200.0, 0.3)
	_check(hit == sow, "a click on a pig finds it")
	# Saved and loaded.
	var n := stock.count()
	sow.hunger = 0.37
	stock.graze(ground, 0.5)
	var saved := stock.to_dict()
	var who := sow.number
	stock.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var again: Stock = null
	for a in stock.animals:
		if a.number == who:
			again = a
	_check(stock.count() == n and again != null and again.kind == "pig" and absf(again.age - 9.0) < 0.1 and absf(again.hunger - 0.37) < 0.01 and stock.pasture(ground) < 0.6, "the herds, their hunger and the eaten grass survive a save (%d animals, hunger %.2f, grass %.2f)" % [stock.count(), again.hunger if again != null else -1.0, stock.pasture(ground)])
	# The park's ceiling.
	while stock.count() < Livestock.CEILING:
		stock.release(feeder, ground, "goat")
	stock._timers[feeder.get_instance_id()] = 0.5
	stock._acc = 2.0
	stock._step(0.0)
	_check(stock.count() == Livestock.CEILING and stock.next_release(feeder) < 0.0 and stock.birth(stock.animals[0]) == 0, "at %d the feeders stop and nothing is born" % Livestock.CEILING)
	var per := _stock_cost(120, "crowded")
	var walking := 0
	for a in stock.animals:
		if a.speed > 0.05:
			walking += 1
	_run_stock(120.0)
	var t1 := Time.get_ticks_usec()
	for i in 120:
		stock._step(1.0 / 60.0)
	var settled := (Time.get_ticks_usec() - t1) / 120.0
	var walking2 := 0
	for a in stock.animals:
		if a.speed > 0.05:
			walking2 += 1
	print("STOCKCOST let out on one spot %.0f us a frame (%d walking), two minutes on %.0f us (%d walking)" % [per, walking, settled, walking2])
	print("STOCKTEST herd %.0f m, pigs %.0f m, led %.0f m, %d kids, %d animals step in %.0f us a frame" % [spread, pig_spread, moved, kids.size(), stock.count(), per])
	stock.coarse = true
	var played := _stock_cost(240, "as played")
	var g0 := Time.get_ticks_usec()
	stock._rebuild_grid()
	var g1 := Time.get_ticks_usec()
	stock._band()
	print("STOCKCOST once a second: grid and herds %d us, of which herds %d us" % [g1 - g0, Time.get_ticks_usec() - g1])
	stock.coarse = false
	var shown := 0
	for a in stock.animals:
		if a.near_camera:
			shown += 1
	print("STOCKCOST as played: %d animals, %d in view, %.0f us a frame" % [stock.count(), shown, played])
	_check(per < 20000.0 and played < 8000.0, "a thousand animals cost under 8 ms as played (%.0f us) and 20 ms when crowded (%.0f us)" % [played, per])
	var biggest := 0
	var sizes := {}
	for a in stock.animals:
		var key := stock._band_key(a)
		sizes[key] = int(sizes.get(key, 0)) + 1
		biggest = maxi(biggest, int(sizes[key]))
	_check(biggest <= int(Stock.KINDS["goat"]["split"]) and sizes.size() >= 15, "a thousand are many herds, none over the size at which one parts (%d herds, biggest %d)" % [sizes.size(), biggest])
	for g in stock.animals.duplicate():
		g.remove()
	# A herd that grows too big parts in two, and the two keep apart.
	var split := int(Stock.KINDS["goat"]["split"])
	var crowd: Array[Stock] = []
	for i in split - 1:
		crowd.append(stock.release(feeder, ground + Vector2i(i % 4, i / 4), "goat"))
	_run_stock(4.0)
	var one := true
	for a in crowd:
		if a.band == 0 or a.band != crowd[0].band:
			one = false
	var parted := stock.splits
	crowd.append(stock.release(feeder, ground + Vector2i(1, 1), "goat"))
	_run_stock(4.0)
	var halves := {}
	for a in crowd:
		halves[a.band] = int(halves.get(a.band, 0)) + 1
	_check(one and stock.splits == parted + 1 and halves.size() == 2 and int(halves.values().min()) >= split / 2 - 1,
		"a herd of %d goats is one herd, and at %d it parts in two (%s)" % [split - 1, split, str(halves.values())])
	_run_stock(150.0)
	var mids := {}
	for a in crowd:
		mids[a.band] = (mids.get(a.band, Vector3.ZERO) as Vector3) + a.position / float(halves.get(a.band, 1))
	var gap := 0.0
	if mids.size() == 2:
		gap = (mids.values()[0] as Vector3).distance_to(mids.values()[1])
	var left := {}
	for a in crowd:
		left[a.band] = true
	_check(left.size() == 2 and gap > float(Stock.KINDS["goat"]["spread"]) * 1.5, "the two graze apart afterward (%.0f m between them)" % gap)
	# Too few to breed: they join a neighbor with room.
	var lone := stock.release(feeder, stock.animals[0].cell(), "goat")
	lone.band = 9999
	_run_stock(3.0)
	_check(left.has(lone.band), "a goat by itself joins the herd beside it")
	var row := crowd[0].to_row()
	var copy := Stock.new()
	copy.from_row(row)
	_check(copy.band == crowd[0].band and crowd[0].band > 0, "an animal's herd is saved")
	copy.free()
	print("STOCKTEST split: %d and %d, %.0f m apart" % [int(halves.values()[0]), int(halves.values().max() if halves.size() < 2 else halves.values()[1]), gap])
	for g in stock.animals.duplicate():
		g.remove()
	# Lives (Matt, 2026-12-09): a pair is enough to breed, each dies of old
	# age in its time.
	var nanny := stock.release(feeder, ground, "goat")
	var billy := stock.release(feeder, ground + Vector2i(1, 0), "goat")
	nanny.male = false
	billy.male = true
	nanny.life = 99.0
	billy.life = 99.0
	nanny.age = 4.0
	billy.age = 4.0
	nanny.breed_t = float(nanny.data["breed"]) - 0.01
	var before_kids := stock.born
	_run_stock(12.0)
	_check(stock.born > before_kids, "a pair is enough to breed (%d born)" % (stock.born - before_kids))
	billy.life = billy.age + 0.004
	_run_stock(4.0)
	_check(billy.dead and billy.cause == "died of old age" and not nanny.dead, "an animal dies of old age when its time is up (%s)" % billy.cause)
	var span: Array = Stock.KINDS["goat"]["life"]
	var fresh := stock.release(feeder, ground, "goat")
	_check(fresh.life >= float(span[0]) and fresh.life <= float(span[1]), "and each is given a life of its kind's length (%.1f days)" % fresh.life)
	for g in stock.animals.duplicate():
		g.remove()
	print("STOCKTEST lives: %d born to a pair" % (stock.born - before_kids))
	for g in stock.animals.duplicate():
		g.remove()
	# A feeder in an exhibit pauses itself at enough and starts again when few are left.
	var cell := stock._release_cell(feeder)
	var lim := stock.limits(feeder)
	feeder.feeder_on = true
	var let_out: Array[Stock] = []
	for i in lim.y:
		let_out.append(stock.release(feeder, cell, "goat"))
	stock._acc = 2.0
	stock._step(0.0)
	var held := stock.paused(feeder) and stock.next_release(feeder) < 0.0
	while let_out.size() > lim.x + 1:
		(let_out.pop_back() as Stock).remove()
	stock._acc = 2.0
	stock._step(0.0)
	var still := stock.paused(feeder)
	(let_out.pop_back() as Stock).remove()
	stock._acc = 2.0
	stock._step(0.0)
	_check(lim.y >= Livestock.STOCK_FLOOR and lim.x < lim.y and held and still and not stock.paused(feeder) and stock.next_release(feeder) >= 0.0,
		"a feeder pauses itself at %d in its exhibit and starts again at %d (held %s, still %s, on again %s)" % [lim.y, lim.x, held, still, not stock.paused(feeder)])
	print("STOCKTEST feeder pauses at %d, starts again at %d" % [lim.y, lim.x])
	for g in stock.animals.duplicate():
		g.remove()
	_check_wild(feeder, ground)


## Livestock and what stands in its way (Matt, 2026-12-09: they were getting
## stuck on obstacles and glitching): round a fence to where it is going, a
## herd parted by a pen's fence stays two herds and does not push at it, no
## step crosses a fence, nobody spins or stands inside another.
func _check_obstacles(feeder: Building, ground: Vector2i) -> void:
	var stock := Game.livestock
	var map := Game.map
	stock.coarse = false
	# A wall 18 m long, north to south.
	var wall: Array[Vector3i] = []
	for z in range(ground.y - 4, ground.y + 5):
		wall.append(Vector3i(ground.x, z, 1))
	map.add_fences(wall)
	map.ensure_regions()
	var goat := stock.release(feeder, ground + Vector2i(-3, 0), "goat")
	var want := map.cell_center(ground + Vector2i(3, 0))
	goat._decide(0.5)
	var set_out := goat._head_for(want, false)
	var crossed := 0
	var turn := 0.0
	var took := 0.0
	var last := goat.cell()
	var facing := goat.heading
	while took < 80.0 and goat._goal != Vector3.INF:
		goat._hold = 1.0       # it has nobody to rejoin: only the walk is on test
		goat._wait = 5.0
		goat.step(0.05)
		took += 0.05
		if goat.cell() != last:
			if not map.can_step(last, goat.cell()):
				crossed += 1
			last = goat.cell()
		turn = maxf(turn, absf(wrapf(goat.heading - facing, -PI, PI)))
		facing = goat.heading
	var short := goat.position.distance_to(want)
	_check(set_out and short < 1.0 and crossed == 0, "a goat walks round a fence to the far side (%.1f m short after %.0f s, %d steps through it)" % [short, took, crossed])
	_check(turn < 0.5, "and never snaps round (%.2f rad in a step at most)" % turn)
	goat.remove()
	for e in wall:
		map.remove_fence(e)
	# A pen four cells square with two goats in it and three just outside.
	var pen: Array[Vector3i] = []
	var o := ground + Vector2i(2, 2)
	for k in 4:
		pen.append(Vector3i(o.x + k, o.y, 0))
		pen.append(Vector3i(o.x + k, o.y + 4, 0))
		pen.append(Vector3i(o.x, o.y + k, 1))
		pen.append(Vector3i(o.x + 4, o.y + k, 1))
	map.add_fences(pen)
	map.ensure_regions()
	var inside: Array[Stock] = [stock.release(feeder, o + Vector2i(1, 1), "goat"), stock.release(feeder, o + Vector2i(2, 2), "goat")]
	var outside: Array[Stock] = []
	for k in 3:
		outside.append(stock.release(feeder, o + Vector2i(-2, k), "goat"))
	var all: Array[Stock] = inside + outside
	var pushing := 0.0
	var moving := 0.0
	crossed = 0
	turn = 0.0
	var cells := {}
	var was := {}
	var faced := {}
	for a in all:
		cells[a] = a.cell()
	for i in 1200:
		for a in all:
			was[a] = a.position
			faced[a] = a.heading
		stock._step(0.05)
		for a in all:
			if a.cell() != cells[a]:
				if not map.can_step(cells[a], a.cell()):
					crossed += 1
				cells[a] = a.cell()
			turn = maxf(turn, absf(wrapf(a.heading - float(faced[a]), -PI, PI)))
			if a.speed > 0.3:
				moving += 0.05
				if a.position.distance_to(was[a]) < a.speed * 0.05 * 0.2 and absf(wrapf(a.heading - float(faced[a]), -PI, PI)) < 0.01:
					pushing += 0.05
	var closest := INF
	for a in all:
		for b in all:
			if a != b and a.speed < 0.05 and b.speed < 0.05:
				closest = minf(closest, a.position.distance_to(b.position))
	_check(inside[0].herd == 2 and outside[0].herd == 3 and crossed == 0, "a pen's fence parts two herds (%d inside, %d outside, %d steps through it)" % [inside[0].herd, outside[0].herd, crossed])
	_check(pushing < 0.08 * maxf(moving, 20.0), "and neither pushes at it (%.1f s of %.1f s walking without headway)" % [pushing, moving])
	_check(turn < 0.5 and closest > 0.4, "nobody snaps round or stands in another (%.2f rad, nearest %.1f m)" % [turn, closest])
	print("STOCKTEST obstacles: round the wall in %.0f s, pushing %.1f of %.1f s, sharpest turn %.2f rad, nearest %.1f m" % [took, pushing, moving, turn, closest])
	for a in all:
		a.remove()
	for e in pen:
		map.remove_fence(e)
	map.ensure_regions()
	# Six let out of the feeder itself, where it stands against its fence.
	var c := stock._release_cell(feeder)
	if c == ParkMap.NO_CELL:
		return
	all.clear()
	for k in 6:
		all.append(stock.release(feeder, c, "goat" if k % 2 == 0 else "pig"))
	pushing = 0.0
	moving = 0.0
	crossed = 0
	cells.clear()
	for a in all:
		cells[a] = a.cell()
	for i in 1800:
		for a in all:
			if is_instance_valid(a):
				was[a] = a.position
				faced[a] = a.heading
		stock._step(0.05)
		for a in all:
			if not is_instance_valid(a) or a.dead or a.is_queued_for_deletion():
				continue
			if a.cell() != cells[a]:
				if not map.can_step(cells[a], a.cell()):
					crossed += 1
				cells[a] = a.cell()
			if a.speed > 0.3 and a.state != "flee":
				moving += 0.05
				if a.position.distance_to(was[a]) < a.speed * 0.05 * 0.2 and absf(wrapf(a.heading - float(faced[a]), -PI, PI)) < 0.01:
					pushing += 0.05
	_check(crossed == 0 and pushing < 0.08 * maxf(moving, 20.0), "six let out at the feeder walk clear of it and its fence (%.1f s of %.1f s without headway, %d steps through a fence)" % [pushing, moving, crossed])
	for a in all:
		if is_instance_valid(a):
			a.remove()
	stock.coarse = true


## Livestock needs grass and water (Matt, 2026-12-09): a thirsty goat walks
## to the water and drinks, one penned away from any dies of thirst and the
## player is told; a hungry one grazes its patch down, leaves bare ground for
## better, and starves where there is none; the going-without stops breeding.
func _check_needs(feeder: Building, ground: Vector2i) -> void:
	var stock := Game.livestock
	var map := Game.map
	Game.day_time = 0.4
	var goat := stock.release(feeder, ground, "goat")
	goat.thirst = 0.9
	var drank := false
	var took := 0.0
	var from := goat.position
	while took < 400.0 and goat.thirst > 0.05:
		stock._step(0.05)
		took += 0.05
		drank = drank or goat.state == "drink"
	var walked := from.distance_to(goat.position)
	_check(drank and goat.thirst <= 0.05 and not goat.dry, "a thirsty goat walks to water and drinks (%.0f m in %.0f s, thirst %.2f, %s)" % [walked, took, goat.thirst, goat.state_name()])
	# Hungry: it eats, and its patch shows it.
	goat.position = map.cell_center(ground)
	goat._goal = Vector3.INF
	goat._route.clear()
	goat.hunger = 0.8
	Game.day_time = 0.4
	_run_stock(100.0)
	var eaten := 1.0
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			eaten = minf(eaten, stock.pasture(ground + Vector2i(dx, dz) * Livestock.PATCH))
	_check(goat.hunger < 0.55 and eaten < 0.9, "a hungry goat grazes (hunger 0.80 to %.2f, its patch down to %.2f)" % [goat.hunger, eaten])
	# Bare ground all round where it stands: it goes to find better.
	var here := goat.cell()
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			stock.set_patch(Vector2i(here.x / Livestock.PATCH + dx, here.y / Livestock.PATCH + dz), 0.0)
	goat.hunger = 0.8
	goat._wait = 0.0
	Game.day_time = 0.4
	var was := goat.position
	var foraged := false
	for i in 1200:
		stock._step(0.05)
		foraged = foraged or goat.state == "forage"
	_check(foraged and stock.pasture(goat.cell()) > 0.08 and goat.hunger < 0.8, "on ground eaten bare it leaves for better grazing (%.0f m off, hunger %.2f)" % [was.distance_to(goat.position), goat.hunger])
	# A sow going thirsty does not breed.
	var sow := stock.release(feeder, ground, "pig")
	sow.male = false
	sow.age = 5.0
	sow.herd = 5
	sow.mates = true
	sow.thirst = 0.8
	_check(sow.breeding_note().contains("thirsty"), "a sow going thirsty does not breed (%s)" % sow.breeding_note())
	sow.remove()
	# Penned with no water: it knows, it dies of it, and the player hears.
	var pen: Array[Vector3i] = []
	var o := ground + Vector2i(-2, -2)
	for k in 4:
		pen.append(Vector3i(o.x + k, o.y, 0))
		pen.append(Vector3i(o.x + k, o.y + 4, 0))
		pen.append(Vector3i(o.x, o.y + k, 1))
		pen.append(Vector3i(o.x + 4, o.y + k, 1))
	map.add_fences(pen)
	map.ensure_regions()
	goat.position = map.cell_center(ground)
	goat._goal = Vector3.INF
	goat._route.clear()
	goat._water = Vector2i(-1, -1)
	goat._water_t = 0.0
	goat._hold = 0.0
	goat.hunger = 0.0
	goat.thirst = 0.9
	_run_stock(3.0)
	var knew := goat.dry
	var notices := Game.notices.size()
	goat.thirst = 1.0
	goat.health = 0.0005
	_run_stock(2.0)
	var told := Game.notices.size() > notices
	_check(knew and goat.dead and goat.cause == "died of thirst" and told, "penned away from water it dies of thirst and the player is told (knew %s, %s, told %s)" % [knew, goat.cause, told])
	# And one with nothing to eat starves.
	var thin := stock.release(feeder, ground, "goat")
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			stock.set_patch(Vector2i(ground.x / Livestock.PATCH + dx, ground.y / Livestock.PATCH + dz), 0.0)
	thin.hunger = 1.0
	thin.health = 0.0005
	_run_stock(2.0)
	_check(thin.dead and thin.cause == "starved", "and on bare ground it starves (%s)" % thin.cause)
	print("STOCKTEST needs: %.0f m to water in %.0f s, grazed to %.2f, patch %.2f" % [walked, took, goat.hunger, eaten])
	for a in stock.animals.duplicate():
		a.remove()
	for e in pen:
		map.remove_fence(e)
	map.ensure_regions()
	stock.regrow_all()


## Wild goats and pigs (Matt, 2026-12-09): counted only near a guest, a few
## please him and a herd bothers him; the day's shooting comes off the
## restaurants' upkeep; rangers catch one and let it out with the carnivores,
## and fetch one by themselves for an exhibit that has run out.
func _check_wild(feeder: Building, ground: Vector2i) -> void:
	var stock := Game.livestock
	var staff := Game.staff
	var map := Game.map
	var goat := stock.release(feeder, ground, "goat")
	var far := stock.release(feeder, ground + Vector2i(9, 0), "pig")
	stock._rebuild_grid()
	var at := map.cell_center(ground)
	_check(stock.is_wild(goat) and stock.wild_count == 2 and stock.wild_near(at, Game.WILD_NEAR) == 1 and stock.wild_near(at + Vector3(0, 0, 120), Game.WILD_NEAR) == 0,
		"wild animals are counted only near where one stands (%d wild, %d near, %d far off)" % [stock.wild_count, stock.wild_near(at, Game.WILD_NEAR), stock.wild_near(at + Vector3(0, 0, 120), Game.WILD_NEAR)])
	var guest := Visitor.new()
	for i in 12:
		guest.notice_wild(2)
	var liked := guest.thoughts.has("saw_wild") and not guest.thoughts.has("wild_pests")
	for i in 12:
		guest.notice_wild(Game.WILD_MANY + 2)
	var minded := guest.thoughts.has("wild_pests") and not guest.thoughts.has("saw_wild") and guest.pests > 0.8
	for i in 20:
		guest.notice_wild(0)
	_check(liked and minded and not guest.thoughts.has("wild_pests"), "a guest likes a few wild animals near him, minds a herd, and forgets it once clear of them (liked %s, minded %s)" % [liked, minded])
	guest.free()
	# The kitchens.
	var kitchens := 0
	for b in Game.buildings:
		if b.type == "restaurant":
			kitchens += b.daily_upkeep()
	stock.shot_today = 3
	var off := Game.kitchen_rebate()
	stock.shot_today = 100000
	var most := Game.kitchen_rebate()
	_check(off == mini(kitchens, 3 * Game.MEAT_REBATE) and most == kitchens and stock.shot_today == 0 and Game.kitchen_rebate() == 0,
		"three shot take $%d off the restaurants' upkeep of $%d, and no number takes more than all of it ($%d)" % [off, kitchens, most])
	# Rangers.
	var jeep: Vehicle = null
	for v in staff.vehicles:
		if v.kind == "ranger":
			jeep = v
			break
	var to := stock.best_exhibit()
	_check(jeep != null and to >= 0, "the demo park has rangers and a carnivores' exhibit")
	if jeep == null or to < 0:
		return
	var who := goat.number
	var asked := staff.request_catch(goat)
	var job := {}
	for j in staff._ranger_jobs():
		if j["type"] == "catch" and j["target"] == goat:
			job = j
	_check(asked and not job.is_empty() and staff.catching(goat), "rangers can be sent for a wild goat")
	if job.is_empty():
		return
	jeep._finish()
	jeep.assign(job)
	staff.manual_catch.clear()
	var before := staff.caught
	var took := 0.0
	while took < 400.0 and staff.caught == before:
		jeep._process_ranger(0.1)
		took += 0.1
	var again: Stock = null
	for a in stock.animals:
		if a.number == who:
			again = a
	_check(staff.caught == before + 1 and again != null and again.region == to and not stock.is_wild(again) and jeep.caught.is_empty(),
		"they catch it and let it out with the carnivores (%.0f s, %s)" % [took, map.exhibit_name(to) if again != null else "lost"])
	# An exhibit with none left: they fetch the other wild one unasked.
	for a in stock.animals.duplicate():
		if not stock.is_wild(a):
			a.remove()
	stock._rebuild_grid()
	var unasked := false
	for j in staff._ranger_jobs():
		if j["type"] == "catch" and j["target"] == far and not j.has("manual"):
			unasked = true
	_check(unasked, "and go for a wild one unasked when a carnivores' exhibit has run out")
	# A dinosaur to dart calls a jeep off its catch.
	var catch_job := {}
	for j in staff._ranger_jobs():
		if j["type"] == "catch":
			catch_job = j
	var rangers: Array[Vehicle] = []
	for v in staff.vehicles:
		if v.kind == "ranger":
			rangers.append(v)
	if not catch_job.is_empty() and not Game.dinosaurs.is_empty():
		for v in rangers:
			v._finish()
			v.assign(catch_job.duplicate())
		var beast: Dinosaur = Game.dinosaurs[0]
		staff.manual_tranq.append(beast)
		staff._assign("ranger", staff._ranger_jobs())
		_check(staff.ranger_for(beast) != null, "a dinosaur to dart calls a jeep off catching livestock")
		for v in rangers:
			v._finish()
		staff.manual_tranq.clear()
		# The same with the animal already aboard: the job's target is then the
		# cell the jeep is bound for, not an animal (it once stopped the rangers
		# with an error every frame: Matt, 2026-12-09).
		var carrier: Vehicle = rangers[0]
		for v in rangers:
			v.assign(catch_job.duplicate())
		var living := stock.count()
		var t := 0.0
		while t < 400.0 and carrier.phase != "deliver":
			carrier._process_ranger(0.1)
			t += 0.1
		var aboard := carrier.phase == "deliver" and carrier.job.get("target") is Vector2i and not carrier.caught.is_empty()
		staff.manual_tranq.append(beast)
		var free := staff.ranger_for(beast) == null
		staff._assign("ranger", staff._ranger_jobs())
		_check(aboard and free and staff.ranger_for(beast) != null and carrier.caught.is_empty() and stock.count() == living,
			"and a jeep with the animal already aboard lets it go and takes the dinosaur (aboard %s, %d of %d alive)" % [aboard, stock.count(), living])
		for v in rangers:
			v._finish()
		staff.manual_tranq.clear()
	for a in stock.animals.duplicate():
		a.remove()
	# Carcasses (Matt, 2026-12-09): a hungry pig eats of a goat's, and
	# vultures strip one left alone in the wild, never with a live animal by it.
	var body := stock.release(feeder, ground, "goat")
	body._perish("shot")
	var hog := stock.release(feeder, ground + Vector2i(4, 0), "pig")
	hog.life = 99.0
	hog.hunger = 0.9
	var meat0 := body.meat
	_run_stock(20.0)
	_check(hog.state == "scavenge" and body.meat < meat0 and hog.hunger < 0.9 and not body.lonely and body.vulture_t == 0.0,
		"a hungry pig eats of a goat's carcass, and no vultures come while it is there (%s, %.1f kg gone, hunger %.2f)" % [hog.state, meat0 - body.meat, hog.hunger])
	hog.remove()
	var meat1 := body.meat
	_run_stock(Carcass.vulture_wait(body) + 12.0)
	_check(body.lonely and body.meat < meat1 - 8.0, "vultures strip a carcass left alone in the wild (%.0f kg in 12 s)" % (meat1 - body.meat))
	var gone := 0.0
	while is_instance_valid(body) and not body.is_queued_for_deletion() and gone < 120.0:
		_run_stock(2.0)
		gone += 2.0
	_check(gone < 60.0, "and it is gone within a minute (%.0f s more)" % gone)
	print("STOCKTEST wild: rebate $%d of $%d, caught in %.0f s" % [off, kitchens, took])
	for a in stock.animals.duplicate():
		a.remove()


# Linux reports the calling thread's CPU time in nanoseconds before the
# first space. Like /proc/self/cmdline, this file reports a length of zero.
func _thread_cpu_ns() -> int:
	var f := FileAccess.open("/proc/thread-self/schedstat", FileAccess.READ)
	if f == null:
		return 0
	return f.get_buffer(128).get_string_from_ascii().get_slice(" ", 0).to_int()


func _stock_cost(steps: int, label: String) -> float:
	# Run the movement jobs on this thread too, so its CPU time includes
	# every row but excludes time other tests took the processor.
	var threads := Sim.threads
	Sim.set_threads(1)
	var stock := Game.livestock
	var worst := 0
	var start_ns := _thread_cpu_ns()
	var start_us := Time.get_ticks_usec()
	for i in steps:
		var frame := Time.get_ticks_usec()
		stock._step(1.0 / 60.0)
		worst = maxi(worst, Time.get_ticks_usec() - frame)
	var wall := float(Time.get_ticks_usec() - start_us) / steps
	var end_ns := _thread_cpu_ns()
	Sim.set_threads(threads)
	var cpu := start_ns > 0 and end_ns > start_ns
	var cost := (end_ns - start_ns) / (1000.0 * steps) if cpu else wall
	print("STOCKCOST %s budget: %.0f us %s per step, wall mean %.0f us, worst %d us" % [
		label, cost, "CPU" if cpu else "wall", wall, worst])
	return cost


func _run_stock(seconds: float) -> void:
	var stock := Game.livestock
	for i in int(seconds * 20.0):
		stock._step(0.05)


## Every species walks into water up to its chin and no deeper, and comes out
## in its own exhibit.
func _check_wading() -> void:
	var map := Game.map
	var cx := Game.map_cells / 2
	var heads: Array[String] = []
	for sp: String in Game.SPECIES:
		var d := BuildTool.spawn_dino(sp, Vector2i(cx + 16, 31))
		heads.append("%s %.1f" % [sp, d.wade_depth()])
		_check(d.wade_depth() > 0.25 and d.wade_depth() < 12.0, "%s has a sensible wading depth" % sp)
		_check(d.swims() == (sp in ["spinosaurus", "deinosuchus"]), "%s: only the Spinosaurus and the Deinosuchus swim" % sp)
		d.remove()
	# The Spinosaurus test left a pond 2.8 m deep here: too deep for the
	# duck-bill except round the edge, and a shelf is dug for it to stand on.
	Game.terrain.apply_brush(Vector2(cx + 16, 25), 3.0, "flatten", 1.0, -1.0)
	var d := BuildTool.spawn_dino("edmontosaurus", Vector2i(cx + 16, 31))
	var home := map.region_of(d.cell())
	var limit := d.wade_depth()
	d.water_habitat.cooldown = 0.0
	_check(d.water_habitat.start(d) and d.water_habitat.mode == "wade", "a duck-bill sets off for a wade")
	var waded := false
	var deepest := 0.0
	var stood := 0.0
	for i in 14400:
		d._process(1.0 / 60.0)
		if map.is_water(d.cell()):
			waded = waded or d.state == Dinosaur.State.WADE
			deepest = maxf(deepest, Game.WATER_LEVEL - d.position.y)
			stood = maxf(stood, Game.WATER_LEVEL - Game.terrain.cell_height(d.cell()))
		elif waded and d.water_habitat.mode == "":
			break
	_check(waded and deepest > 0.3, "it wades in (%.2f m deep)" % deepest)
	_check(deepest <= limit + 0.01 and stood <= limit + 0.01, "never deeper than its chin (%.2f of %.2f m)" % [deepest, limit])
	_check(map.is_walkable(d.cell()) and map.region_of(d.cell()) == home and not d.loose, "and comes out in its own exhibit")
	print("WADETEST chin depths (m): %s; waded %.2f m deep of %.2f allowed" % [", ".join(heads), deepest, limit])
	d.remove()


## Dinosaurs cross a tour track bridge; the water beside it is still a barrier.
func _check_track_bridge() -> void:
	var map := Game.map
	var cx := Game.map_cells / 2
	# A channel across open ground, with a track bridge over it.
	var a := Vector2i(cx - 40, 60)
	for k in 30:
		Game.terrain.apply_brush(Vector2(a.x + 6, a.y - 15 + k), 2.0, "flatten", 1.0, -6.0)
	var west := a + Vector2i(1, 0)
	var east := ParkMap.NO_CELL
	for x in range(a.x + 2, a.x + 14):
		if map.is_water(Vector2i(x - 1, a.y)) and not map.is_water(Vector2i(x, a.y)):
			east = Vector2i(x, a.y)
			break
	while map.is_water(west + Vector2i(1, 0)) == false and west.x < a.x + 6:
		west.x += 1
	var plan := map.bridge_plan(west, east, ParkMap.BRIDGE_TRACK)
	_check(String(plan.get("problem", "")) == "", "a track bridge can be planned (%s)" % String(plan.get("problem", "")))
	if String(plan.get("problem", "")) != "":
		return
	var before := map.dino_path(map.idx_v(west), map.idx_v(east)).size()
	map.build_bridge(plan, ParkMap.BRIDGE_TRACK)
	var mid: Vector2i = (plan["line"] as Array)[(plan["line"] as Array).size() / 2]
	var after := map.dino_path(map.idx_v(west), map.idx_v(east)).size()
	_check(map.is_water(mid) and map.is_walkable(mid), "the deck is open to dinosaurs")
	_check(after > 0 and (before == 0 or after < before), "the way over the bridge is the short one (%d cells, %d before)" % [after, before])
	var d := BuildTool.spawn_dino("triceratops", west)
	d.hunger = 0.0
	d.thirst = 0.0
	_check(d._drinking_edge() != west + Vector2i(1, 0), "it does not drink the water under the deck")
	_check(d._route_to(east), "a Triceratops plans its way across")
	d.state = Dinosaur.State.WANDER
	var on_deck := false
	var low := INF
	var high := -INF
	for i in 3600:
		d._move(1.0 / 60.0)
		if map.is_bridge(d.cell()):
			on_deck = true
			low = minf(low, d.position.y)
			high = maxf(high, d.position.y)
		if d._route.is_empty():
			break
	_check(on_deck and low > Game.WATER_LEVEL - 0.01 and high > Game.WATER_LEVEL + 1.0, "it walks on the deck, above the water (%.2f to %.2f m)" % [low, high])
	_check(not map.is_water(d.cell()) and d.cell().distance_to(east) < 3.0, "and reaches the far bank")
	_check(not (map.region_shore.get(map.region_of(mid), PackedInt32Array()) as PackedInt32Array).has(map.idx_v(mid)), "nobody drinks from up on the deck")
	d.remove()


## The owner wades and swims.
func _check_owner_swims() -> void:
	var map := Game.map
	var pl := Game.player
	_check(pl != null, "there is an owner")
	if pl == null:
		return
	var cx := Game.map_cells / 2
	var a := Vector2i(cx - 40, 60)
	# The channel dug for the bridge test, a little to the north of the bridge.
	var bank := Vector2i(a.x + 1, a.y - 8)
	while not map.is_water(bank + Vector2i(1, 0)) and bank.x < a.x + 8:
		bank.x += 1
	pl.position = map.cell_center(bank)
	pl.busy = ""
	var p := pl.position
	var swam := false
	var waded := false
	var worst := 0.0
	for i in 1200:
		var q := p + Vector3(0.03, 0, 0)
		if not pl.can_move(p, q):
			break
		p = q
		pl.position = p
		pl.position.y = map.ground_y(p.x, p.z)
		pl.moving = true
		pl._wet(1.0 / 60.0)
		swam = swam or pl.swimming
		waded = waded or (pl.water_depth() > 0.2 and not pl.swimming)
		worst = maxf(worst, Game.WATER_LEVEL - pl.position.y)
		if swam and not map.is_water(map.world_to_cell(p)):
			break
	_check(waded and swam, "the owner wades, then swims (waded %s, swam %s)" % [waded, swam])
	_check(worst <= Player.SWIM_DEPTH + 0.01, "afloat, never under (%.2f m)" % worst)
	_check(not map.is_water(map.world_to_cell(p)) and not pl.swimming, "and walks out on the far bank")
	print("SWIMTEST waded %s, swam %s, deepest %.2f m" % [waded, swam, worst])


## `--stockrun=DAYS[,GOATS,PIGS]`: wild goats and pigs left to themselves in
## the open country for that many days, nothing hunting them: a line a day of
## how many live, were born and died of what, to tune their lives by.
static func wild_run(arg: String) -> void:
	var parts := arg.split(",")
	var days := maxi(int(parts[0]), 1)
	var n_goats := int(parts[1]) if parts.size() > 1 else 6
	var n_pigs := int(parts[2]) if parts.size() > 2 else 6
	var stock := Game.livestock
	var map := Game.map
	for a in stock.animals.duplicate():
		a.remove()
	for b in Game.buildings:
		if Livestock.is_feeder(b):
			b.feeder_on = false
	var open_land: int = map.region_largest
	var start := ParkMap.NO_CELL
	for r in range(6, map.n / 2, 3):
		for k in 16:
			var c := Vector2i(map.n / 2, map.n / 2) + Vector2i(roundi(cos(k * TAU / 16.0) * r), roundi(sin(k * TAU / 16.0) * r))
			if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == open_land and map.building_at(c) == null:
				start = c
				break
		if start != ParkMap.NO_CELL:
			break
	if start == ParkMap.NO_CELL:
		print("STOCKRUN no open ground")
		return
	for i in n_goats:
		stock.release(null, start + Vector2i(i % 3, i / 3), "goat").male = i % 2 == 0
	for i in n_pigs:
		stock.release(null, start + Vector2i(i % 3, i / 3), "pig").male = i % 2 == 0
	print("STOCKRUN %d goats and %d pigs at (%d, %d), map %d cells, %d days" % [n_goats, n_pigs, start.x, start.y, map.n, days])
	var born0 := 0
	var aged0 := 0
	var starved0 := 0
	var t0 := Time.get_ticks_msec()
	for day in days:
		for i in int(Game.DAY_LENGTH / 0.05):
			Game.day_time = float(i) * 0.05 / Game.DAY_LENGTH
			stock._step(0.05)
		Game.day += 1
		var herds := {}
		var hungry := 0
		for a in stock.animals:
			if a.dead:
				continue
			herds[stock._band_key(a)] = true
			if a.hunger > 0.7:
				hungry += 1
		var bare := stock.bare_patches(0.3)
		print("STOCKRUN day %3d: %4d goats %4d pigs, %3d herds, born %3d, old age %3d, starved %3d, hungry %3d, bare patches %d" % [day + 1, stock.count("goat"), stock.count("pig"), herds.size(), stock.born - born0, stock.aged - aged0, stock.starved - starved0, hungry, bare])
		born0 = stock.born
		aged0 = stock.aged
		starved0 = stock.starved
	print("STOCKRUN took %d s" % ((Time.get_ticks_msec() - t0) / 1000))
