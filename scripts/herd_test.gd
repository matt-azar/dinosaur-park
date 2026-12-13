class_name HerdTest
extends Node
## --demo --herdtest: how livestock behaves with others (2026-12-11). An alarm
## passes through a herd, a stalker is seen late, a sow stands up to a raptor
## after her piglets, a herd makes way for a big animal and keeps clear of an
## idle carnivore, pigs wallow at midday, billies butt heads, a herd leaves
## the ground where one of them was killed, one keeps watch, pigs scavenge a
## dinosaur's carcass, and a billy's wins are saved. Then the world about
## them: plant-eaters as company and alarm, an armed one to graze beside when
## a carnivore is about, storms, shade, thunder, the owner on foot and
## vehicles. Prints `HERDTEST PASS`.
##
## Everything runs inside one frame: livestock is stepped by hand, so the test
## dinosaurs stand (or are moved) exactly as the test puts them.

var failures: Array[String] = []
var _done := false
var _ground := ParkMap.NO_CELL
var _mine: Array[Stock] = []
var _dinos: Array[Dinosaur] = []


func _process(_delta: float) -> void:
	if _done:
		return
	_done = true
	var stock := Game.livestock
	stock.coarse = false
	_ground = _open_ground()
	_check(_ground != ParkMap.NO_CELL, "open ground for the tests")
	if _ground == ParkMap.NO_CELL:
		_finish()
		return
	_relay()
	_stalker()
	_defense()
	_make_way()
	_wary()
	_wallow()
	_butting()
	_dread()
	_lookout()
	_company()
	_guarded()
	_weather()
	_people()
	_traffic()
	_thunder()
	_saving()
	_scavenge()
	_lost_water()
	_finish()


func _finish() -> void:
	print("HERDTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("HERDTEST failed: ", what)


# --- Setting up -------------------------------------------------------------

func _open_ground() -> Vector2i:
	var map := Game.map
	for r in range(6, 80, 2):
		for k in 16:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.39) * r), 30 + roundi(sin(k * 0.39) * r))
			var ok := map.in_bounds(c) and map.region_of(c) == map.region_largest
			for dx in range(-24, 25, 3):
				for dz in range(-12, 13, 3):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and map.region_of(q) == map.region_largest \
						and map.building_at(q) == null and map.water[map.idx_v(q)] == 0
			if ok:
				return c
	return ParkMap.NO_CELL


func _animal(kind: String, c: Vector2i, male: bool) -> Stock:
	var a := Game.livestock.release_grown(kind, c)
	a.male = male
	a.hunger = 0.1
	a.thirst = 0.1
	a._butt_cool = 9999.0
	a._wallow_cool = 9999.0
	a._pool_t = 9999.0
	_mine.append(a)
	return a


func _dino(species: String, c: Vector2i) -> Dinosaur:
	var d := BuildTool.spawn_dino(species, c, 1.0, 1.0)
	d.process_mode = Node.PROCESS_MODE_DISABLED
	d.state = Dinosaur.State.IDLE
	d.hunger = 0.1
	d.thirst = 0.1
	_dinos.append(d)
	return d


## Takes away everything the last case put down.
func _clear() -> void:
	for a in _mine:
		if is_instance_valid(a):
			# Freed only at the end of the frame, and the test runs in one:
			# dead, no herd counts it meanwhile.
			a.dead = true
			a.remove()
	_mine.clear()
	for d in _dinos:
		if is_instance_valid(d):
			Game.dinosaurs.erase(d)
			d.queue_free()
	_dinos.clear()
	var stock := Game.livestock
	stock._kills.clear()
	stock._hunt_t = 0.0
	stock._band_t = 0.0
	stock._grid_t = 0.0


func _run(seconds: float, each := Callable()) -> void:
	var stock := Game.livestock
	for i in int(seconds * 20.0):
		stock._step(0.05)
		if each.is_valid():
			each.call(0.05)


func _bands() -> void:
	Game.livestock._band()
	Game.livestock._hunt_t = 0.0


# --- The cases --------------------------------------------------------------

## A herd strung out in a line: those too far to see the raptor run because
## the one beside them did.
func _relay() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 8:
		goats.append(_animal("goat", _ground + Vector2i(-8 + i * 3, 0), i == 0))
	_bands()
	var raptor := _dino("deinonychus", _ground + Vector2i(-12, 0))
	raptor.state = Dinosaur.State.HUNT
	raptor._target = goats[0]
	raptor.hunger = 0.9
	var sight := float(Stock.KINDS["goat"]["alarm"]) * 1.6
	var relayed := [0, 0]
	_run(3.0, func(_dt: float) -> void:
		for g in goats:
			if g.state == "flee" and g._hops > 0 and g.position.distance_to(raptor.position) > sight:
				relayed[0] += 1
				relayed[1] = maxi(relayed[1], g._hops))
	var fled := 0
	for g in goats:
		if g.state == "flee" or g._scare_t > 0.0:
			fled += 1
	print("HERDTEST relay: %d of 8 running, relayed out of sight %d steps, most hops %d" % [fled, relayed[0], relayed[1]])
	_check(relayed[0] > 0, "the alarm passes to goats that cannot see the hunter")
	_check(relayed[1] <= Stock.RELAY_HOPS, "the alarm passes on only so far")
	_clear()


## A hunter creeping up is seen from closer than one running in: at
## `Dinosaur.STALK_SEEN` of the usual distance (the library's own look,
## `stockSense`). A raptor after the goat from 0.8 of its alarm distance
## sets it running; creeping from there it does not, creeping from 0.4 it does.
func _stalker() -> void:
	Game.day_time = 0.3
	var r := float(Stock.KINDS["goat"]["alarm"])
	var ran: Array[bool] = []
	for case: Array in [[false, 0.8], [true, 0.8], [true, 0.4]]:
		var goat := _animal("goat", _ground, false)
		var raptor := _dino("deinonychus", _ground + Vector2i(-roundi(float(case[1]) * r / Game.CELL), 0))
		raptor.state = Dinosaur.State.HUNT
		raptor._target = goat
		raptor.stalking = bool(case[0])
		_bands()
		_run(2.0)
		ran.append(goat.state == "flee" or goat._scare_t > 0.0)
		_clear()
	print("HERDTEST stalker: runs from one running in %s, from one creeping %s, from one creeping close %s" % ran)
	_check(ran[0] and not ran[1] and ran[2], "a stalking hunter is seen only from closer")


## A sow goes for a raptor after her piglets, and her tusks tell. A goat runs.
func _defense() -> void:
	Game.day_time = 0.3
	var stock := Game.livestock
	var sow := _animal("pig", _ground, false)
	var n := stock.birth(sow)
	for a in stock.animals:
		if a.mother == sow:
			_mine.append(a)
	var goat := _animal("goat", _ground + Vector2i(16, 0), false)
	_bands()
	var piglet: Stock = null
	for a in _mine:
		if a.mother == sow:
			piglet = a
	_check(n > 0 and piglet != null, "a sow has a litter")
	if piglet == null:
		_clear()
		return
	var raptor := _dino("deinonychus", _ground + Vector2i(-3, 2))
	raptor.state = Dinosaur.State.HUNT
	raptor._target = piglet
	raptor.hunger = 0.9
	var other := _dino("deinonychus", _ground + Vector2i(19, 0))
	other.state = Dinosaur.State.HUNT
	other._target = goat
	other.hunger = 0.9
	var stood := [false, false]
	_run(4.0, func(_dt: float) -> void:
		stood[0] = stood[0] or sow.state == "defend"
		stood[1] = stood[1] or goat.state == "defend")
	print("HERDTEST defense: sow stood %s (%s), raptor's health %.2f, goat %s" % [stood[0], sow.state, raptor.health, goat.state])
	_check(stood[0], "a sow stands up to a raptor after her piglet")
	_check(raptor.health < 0.99, "her tusks hurt it")
	# Her gore drives a raptor off as a defending dinosaur's blow does (Matt,
	# 2026-12-13): a grown one once it is worn down to where it gives up.
	if not raptor.dead:
		raptor.state = Dinosaur.State.HUNT
		raptor._target = sow
		raptor.health = raptor.break_at() + 0.01
		raptor.take_damage(0.02 * raptor.max_health(), sow, Dinosaur.Blow.DEFENDER)
		_check(raptor.state != Dinosaur.State.HUNT and raptor._target == null, "her gore drives a worn-down raptor off (%s)" % raptor.state_name())
	_check(not stood[1] and goat._scare_t > 0.0 or goat.state == "flee", "a goat runs from a raptor")
	_clear()


## A big animal walking through a herd: they step out of its way.
func _make_way() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 6:
		goats.append(_animal("goat", _ground + Vector2i(i % 3 * 2, i / 3 * 2), i == 0))
	_bands()
	var big := _dino("triceratops", _ground + Vector2i(-10, 1))
	var walk := float(big.data["walk_speed"])
	big._speed = walk
	var aim := Game.map.cell_center(_ground + Vector2i(1, 1))
	big._heading = atan2(aim.x - big.position.x, aim.z - big.position.z)
	var fwd := Vector3(sin(big._heading), 0, cos(big._heading))
	var seen := [false, INF]
	_run(14.0, func(dt: float) -> void:
		big.position += fwd * walk * dt
		for g in goats:
			seen[0] = seen[0] or g.state == "aside"
			seen[1] = minf(seen[1], Stock._flat(g.position, big.position)))
	print("HERDTEST make way: aside %s, nearest %.1f m (girth %.1f)" % [seen[0], seen[1], big.girth()])
	_check(seen[0], "goats step out of a big animal's way")
	_check(seen[1] > big.girth() * 0.6, "and are not walked over")
	_clear()


## An Allosaurus that is not hunting: the herd keeps its distance.
func _wary() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 4:
		goats.append(_animal("goat", _ground + Vector2i(i % 2 * 2, i / 2 * 2), i == 0))
	_bands()
	var allo := _dino("allosaurus", _ground + Vector2i(-2, 1))
	var wary := [false]
	_run(10.0, func(_dt: float) -> void:
		for g in goats:
			wary[0] = wary[0] or g.state == "wary")
	var gap := INF
	for g in goats:
		gap = minf(gap, Stock._flat(g.position, allo.position))
	print("HERDTEST wary: %s, nearest %.1f m" % [wary[0], gap])
	_check(wary[0], "goats keep clear of a carnivore that is not hunting")
	_check(gap > Stock.WARY, "and stay off a little")
	_clear()


## Pigs at a bank of fresh water at midday lie in the mud.
func _wallow() -> void:
	var map := Game.map
	var bank := ParkMap.NO_CELL
	for i in map.fresh_shore.get(map.region_largest, PackedInt32Array()):
		var c := map.cell_of(i)
		if map.is_walkable(c) and map.building_at(c) == null:
			bank = c
			break
	if bank == ParkMap.NO_CELL:
		print("HERDTEST wallow: no fresh water on the open land, not tried")
		return
	Game.day_time = 0.45
	var pigs: Array[Stock] = []
	for i in 3:
		var p := _animal("pig", bank, i == 0)
		p._wallow_cool = 0.0
		pigs.append(p)
	_bands()
	var seen := [false, false]
	_run(30.0, func(_dt: float) -> void:
		for p in pigs:
			seen[0] = seen[0] or (p.state == "wallow" and p.mud > 0.5)
			seen[1] = seen[1] or p.lying())
	var muddy := 0.0
	for p in pigs:
		muddy = maxf(muddy, p.mud)
	print("HERDTEST wallow: %s, lying %s, mud %.2f" % [seen[0], seen[1], muddy])
	_check(seen[0] and seen[1], "pigs wallow at a bank at midday")
	_run(Game.DAY_LENGTH * 0.1)
	var dried := 1.0
	for p in pigs:
		dried = minf(dried, p.mud)
	_check(dried < muddy, "and the mud dries")
	Game.day_time = 0.3
	_clear()


## Two billies take each other on, a few rounds, and one wins. Two others
## with nothing to stop them start a bout of their own.
func _butting() -> void:
	Game.day_time = 0.3
	var a := _animal("goat", _ground, true)
	var b := _animal("goat", _ground + Vector2i(3, 0), true)
	_animal("goat", _ground + Vector2i(1, 3), false)
	_bands()
	a._start_bout(b, 3)
	b._start_bout(a, 3)
	var butting := [true]
	_run(Stock.BUTT_CYCLE * 3 + 3.0, func(_dt: float) -> void:
		butting[0] = butting[0] and (a.state == "butt") == (b.state == "butt"))
	print("HERDTEST butting: clashes %d / %d, wins %d / %d, now %s / %s" % [a.clashes, b.clashes, a.wins, b.wins, a.state, b.state])
	_check(a.clashes >= 2 and a.clashes == b.clashes, "two billies clash heads round after round")
	_check(a.wins + b.wins == 1, "and one of them wins")
	_check(a.state != "butt" and b.state != "butt" and butting[0], "the bout ends for both")
	_clear()
	# Unprompted.
	var c := _animal("goat", _ground + Vector2i(-12, 0), true)
	var d := _animal("goat", _ground + Vector2i(-10, 2), true)
	_animal("goat", _ground + Vector2i(-12, 3), false)
	_bands()
	c._butt_cool = 0.0
	d._butt_cool = 0.0
	var began := [false]
	_run(90.0, func(_dt: float) -> void:
		began[0] = began[0] or (c.state == "butt" and d.state == "butt"))
	print("HERDTEST butting unprompted: %s" % began[0])
	_check(began[0], "billies in a herd take each other on by themselves")
	_clear()


## One of the herd is killed: the herd's oldest takes them off that ground.
func _dread() -> void:
	Game.day_time = 0.3
	var stock := Game.livestock
	var goats: Array[Stock] = []
	for i in 5:
		goats.append(_animal("goat", _ground + Vector2i(i, i % 2), i == 0))
	goats[0].age = 8.0
	_bands()
	_run(1.5)
	var lead := goats[0]
	var spot := lead._anchor
	stock.mark_kill(spot, lead.region)
	_run(5.0)
	var moved := Stock._flat(lead._anchor, spot)
	print("HERDTEST dread: the herd's ground moved %.1f m, dread there %.2f" % [moved, stock.dread_at(lead._anchor, lead.region)])
	_check(moved > 8.0, "a herd leaves the ground where one of them was killed")
	_check(stock.dread_at(lead._anchor, lead.region) < 0.2, "for ground that is not dreaded")
	_clear()


## A herd keeps one of its number on watch much of the time.
func _lookout() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 6:
		goats.append(_animal("goat", _ground + Vector2i(i % 3 * 2, i / 3 * 2), i == 0))
	_bands()
	var watched := [0, 0]
	_run(120.0, func(_dt: float) -> void:
		watched[1] += 1
		for g in goats:
			if g.state == "watch":
				watched[0] += 1
				break)
	var share := float(watched[0]) / float(maxi(1, watched[1]))
	print("HERDTEST lookout: someone on watch %.0f%% of the time" % (share * 100.0))
	_check(share > 0.15, "a herd keeps one on watch")
	_clear()


## A grown plant-eater near them is company (they see further), and when it
## bolts they go too.
func _company() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 4:
		goats.append(_animal("goat", _ground + Vector2i(i % 2 * 2, i / 2 * 2), i == 0))
	_bands()
	var trike := _dino("triceratops", _ground + Vector2i(8, 1))
	_run(1.5)
	var company := goats[0]._company
	trike.state = Dinosaur.State.FLEE
	trike._speed = float(trike.data["run_speed"])
	trike._heading = 0.0
	var fled := [0, false]
	_run(2.0, func(_dt: float) -> void:
		for g in goats:
			if g.state == "flee":
				fled[1] = fled[1] or g._hops == 1)
	for g in goats:
		if g.state == "flee" or g._scare_t > 0.0:
			fled[0] += 1
	print("HERDTEST company: sight x%.2f, %d of 4 ran with the bolting Triceratops (taken from it %s)" % [company, fled[0], fled[1]])
	_check(company > 1.0, "a plant-eating dinosaur close by is company")
	_check(fled[0] >= 3 and fled[1], "they run when it bolts")
	_clear()


## With a carnivore in the region the herd's oldest takes them beside an
## armed dinosaur.
func _guarded() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 4:
		goats.append(_animal("goat", _ground + Vector2i(-12 + i % 2 * 2, i / 2 * 2), i == 0))
	goats[0].age = 8.0
	_bands()
	_run(1.0)
	var trike := _dino("triceratops", _ground + Vector2i(14, 0))
	_dino("allosaurus", _ground + Vector2i(24, -12))
	var lead := goats[0]
	lead._guard_t = 0.0
	Game.livestock._hunt_t = 0.0
	_run(1.5)
	var gap := Stock._flat(lead._anchor, trike.position)
	print("HERDTEST guarded: the herd's ground %.1f m from the Triceratops" % gap)
	_check(gap < trike.girth() * 2.0 + 10.0, "with a carnivore about the herd grazes beside an armed dinosaur")
	_clear()


## A storm sends the herd into the trees, close together; goats rest in the
## shade at midday.
func _weather() -> void:
	var map := Game.map
	var wood := _ground + Vector2i(20, 8)
	var planted: Array[Vector2i] = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var c := wood + Vector2i(dx, dz)
			if map.tree[map.idx_v(c)] == 0 and map.add_tree(c):
				planted.append(c)
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 5:
		goats.append(_animal("goat", wood + Vector2i(-8 + i % 3 * 2, -2 + i / 3 * 2), i == 0))
	goats[0].age = 8.0
	_bands()
	_run(1.0)
	var ev: Events = Game.events
	var keep := ev.storm
	ev.storm = 1.0
	var sheltered := [false]
	_run(25.0, func(_dt: float) -> void:
		for g in goats:
			sheltered[0] = sheltered[0] or g.state == "shelter")
	var in_trees := map.tree_fraction(map.world_to_cell(goats[0]._anchor), 2)
	ev.storm = keep
	print("HERDTEST storm: sheltering %s, trees round the herd's ground %.2f" % [sheltered[0], in_trees])
	_check(sheltered[0], "goats shelter from a storm")
	_check(in_trees > 0.0, "under the trees")
	_clear()
	Game.day_time = 0.45
	goats.clear()
	for i in 3:
		goats.append(_animal("goat", wood + Vector2i(-4, i), i == 0))
	_bands()
	var shade := [false]
	_run(60.0, func(_dt: float) -> void:
		for g in goats:
			shade[0] = shade[0] or (g.state == "shade" and g.lying() and map.tree_fraction(g.cell(), 1) > 0.0))
	print("HERDTEST shade: %s" % shade[0])
	_check(shade[0], "goats lie in the shade at midday")
	Game.day_time = 0.3
	_clear()
	for c in planted:
		map.remove_tree(c)


## The owner on foot: a curious goat comes over when he stands still, and the
## herd moves off when he walks at them.
func _people() -> void:
	Game.day_time = 0.3
	var map := Game.map
	var pl: Player = Game.player
	var rig: CameraRig = get_parent().get("rig")
	if pl == null or rig == null:
		print("HERDTEST people: no owner to walk, not tried")
		return
	rig.cycle_mode()
	var goats: Array[Stock] = []
	for i in 6:
		goats.append(_animal("goat", _ground + Vector2i(i % 3 * 2, i / 3 * 2), i == 0))
	_bands()
	for g in goats:
		g._lead_t = 999.0
	pl.position = map.cell_center(_ground + Vector2i(-3, 1))
	pl.moving = false
	var curious: Stock = null
	for g in goats:
		if g.number % 3 == 0:
			curious = g
	var came := [INF]
	_run(15.0, func(_dt: float) -> void:
		for g in goats:
			if g.state == "curious":
				came[0] = minf(came[0], Stock._flat(g.position, pl.position)))
	print("HERDTEST people: a curious goat came within %.1f m" % came[0])
	_check(curious != null and came[0] < 4.0, "a curious goat comes over to look at the owner")
	# Now he walks into them.
	var shy := [false]
	pl.moving = true
	var mid := Vector3.ZERO
	for g in goats:
		mid += g.position / 6.0
	pl.position = mid
	_run(6.0, func(_dt: float) -> void:
		for g in goats:
			shy[0] = shy[0] or g.state == "shy")
	var near := INF
	for g in goats:
		near = minf(near, Stock._flat(g.position, pl.position))
	print("HERDTEST people: shy %s, nearest %.1f m" % [shy[0], near])
	_check(shy[0] and near > 5.0, "goats move off from the owner walking at them")
	pl.moving = false
	rig.cycle_mode()
	rig.cycle_mode()
	_clear()


## A jeep driving through: they step off its line.
func _traffic() -> void:
	if Game.staff == null or Game.staff.vehicles.is_empty():
		print("HERDTEST traffic: no vehicle, not tried")
		return
	Game.day_time = 0.3
	var v: Vehicle = Game.staff.vehicles[0]
	var keep := v.global_transform
	var keep_speed := v._speed
	var goats: Array[Stock] = []
	for i in 4:
		goats.append(_animal("goat", _ground + Vector2i(i % 2 * 2, i / 2 * 2), i == 0))
	_bands()
	var start := Game.map.cell_center(_ground + Vector2i(-14, 1))
	v.global_position = start
	v.rotation = Vector3(0, PI * 0.5, 0)   # facing +x, through the herd
	var seen := [false, INF]
	_run(6.0, func(dt: float) -> void:
		v._speed = 6.0
		v.global_position += Vector3(6.0 * dt, 0, 0)
		for g in goats:
			seen[0] = seen[0] or g.state == "traffic"
			seen[1] = minf(seen[1], Stock._flat(g.position, v.global_position)))
	# A dinosaur on its line steps off it to the side as they do (Matt,
	# 2026-12-13), not straight ahead of it down the road.
	var big := _dino("edmontosaurus", _ground + Vector2i(-2, 1))
	v.global_position = big.position - Vector3(8.0, 0, 0)
	v._speed = 6.0
	big._think_n = 0   # it looks round every fourth think
	big.loose = false   # the open ground here is no exhibit
	var stepped := big._keep_clear()
	var goal: Vector3 = big._route.back() if not big._route.is_empty() else big.position
	var sideways := absf(goal.z - v.global_position.z)
	var ahead := goal.x - big.position.x
	v.global_transform = keep
	v._speed = keep_speed
	print("HERDTEST traffic: stepped aside %s, nearest %.1f m; a dinosaur on the line went %.1f m aside, %.1f m on" % [seen[0], seen[1], sideways, ahead])
	_check(stepped and sideways > 4.0 and ahead < sideways, "a dinosaur steps off a vehicle's line to the side")
	_check(seen[0] and seen[1] > 1.5, "goats step off a vehicle's way")
	_clear()


## Lightning: some start and run, and their herds with them.
func _thunder() -> void:
	Game.day_time = 0.3
	var goats: Array[Stock] = []
	for i in 12:
		goats.append(_animal("goat", _ground + Vector2i(i % 4 * 2, i / 4 * 2), i == 0))
	_bands()
	_run(1.0)
	Game.events.flash = 1.0
	_run(1.5)
	Game.events.flash = 0.0
	var ran := 0
	for g in goats:
		if g.state == "flee" or g._scare_t > 0.0:
			ran += 1
	print("HERDTEST thunder: %d of 12 ran" % ran)
	_check(ran >= 4, "thunder starts a herd")
	_clear()


func _saving() -> void:
	var a := _animal("goat", _ground, true)
	a.wins = 3
	var row := a.to_row()
	var b := Stock.new()
	b.from_row(row)
	_check(b.wins == 3, "a billy's wins are saved")
	b.free()
	_clear()


## Hungry pigs eat of a dinosaur's carcass when nothing living guards it.
func _scavenge() -> void:
	Game.day_time = 0.3
	var body := _dino("edmontosaurus", _ground)
	body.die("test")
	var pigs: Array[Stock] = []
	for i in 3:
		var p := _animal("pig", _ground + Vector2i(8, i * 2), i == 0)
		p.hunger = 0.7
		pigs.append(p)
	_bands()
	var before := Carcass.meat_on(body)
	var seen := [false]
	_run(40.0, func(_dt: float) -> void:
		for p in pigs:
			seen[0] = seen[0] or p.state == "scavenge")
	var after := Carcass.meat_on(body)
	print("HERDTEST scavenge: %s, meat %.0f kg to %.0f kg" % [seen[0], before, after])
	_check(seen[0] and after < before, "pigs scavenge a dinosaur's carcass")
	_clear()


## A goat making for a bank that is no bank any more (the ground raised under
## the water, Matt, 2026-12-11: one froze there until it died of thirst) gives
## it up and looks for water elsewhere.
func _lost_water() -> void:
	var a := _animal("goat", _ground, false)
	_bands()
	a.thirst = 0.7
	var fake := _ground + Vector2i(6, 0)
	a._water = fake
	a._water_t = 9999.0
	_run(12.0)
	print("HERDTEST lost water: bank now %s (was %s), dry %s, state %s" % [a._water, fake, a.dry, a.state])
	_check(a._water != fake, "a goat gives up a bank with no water beside it")
	_clear()
