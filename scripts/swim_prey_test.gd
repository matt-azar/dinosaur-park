extends Node
## --swimpreytest (with --demo): carnivores after the owner in the water
## (WaterHabitat "After the owner in the water", Matt, 2026-12-13). In the
## predators' pond, made bigger and deeper as for `--lurk`:
##   - a Deinosuchus lying in its pool swims after him and bites him there;
##   - one hunting him on land follows him into the pool and bites him there;
##   - a lurking one surges at him on its bank;
##   - a raptor cannot reach him in deep water: it waits at the bank, gives
##     up, and leaves him be while he stays in the water;
##   - a tyrannosaur wades in after him;
##   - nothing across a fence comes for him in the pool.
## Every animal is stepped by hand within one frame, and then one croc on the
## simulation tick as in play. With --reserve instead (a lake and the sea of
## the island, the main land):
##   - a Deinosuchus lying in a lake swims after him and bites him there;
##   - one on the beach follows him into the sea, bites him, and once he is
##     gone it comes back to land (not stranded in the sea);
##   - a raptor waits at the bank and gives up.
## Prints SWIMPREYTEST PASS.

const SurveyRef := preload("res://scripts/water_survey_ref.gd")

var main: Node
var _frame := 0
var _fails: Array[String] = []
var _notes: Array[String] = []
var _pl: Player
var _home := -1
var _pool: Array[Vector2i] = []
const DT := 1.0 / 60.0


func _init(m: Node) -> void:
	main = m


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 5:
		_setup()
	if _frame == 8 and Game.reserve:
		var t0 := Time.get_ticks_usec()
		_run_reserve()
		_notes.append("reserve part %.1f s" % ((Time.get_ticks_usec() - t0) / 1e6))
		_finish()
		return
	if _frame == 8:
		var t0 := Time.get_ticks_usec()
		_run()
		_notes.append("hand-stepped part %.1f s" % ((Time.get_ticks_usec() - t0) / 1e6))
		_start_ticked()
	if _frame > 8:
		_secs += Game.sim_dt(_delta)
		_ticked()


func _finish() -> void:
	var ok := _fails.is_empty()
	print("SWIMPREYTEST %s (%s)%s" % ["PASS" if ok else "FAIL", ", ".join(_notes), "" if ok else " failed: " + "; ".join(_fails)])
	get_tree().quit(0 if ok else 1)


# 7. On the simulation tick, as in play: a Deinosuchus in its pool and him
# swimming there, the game running (Dinosaur.Herd) until it bites.
var _croc: Dinosaur
var _at := Vector3.ZERO
var _secs := 0.0
var _tick0 := 0
var _frame0 := 0
var _was_chased := false
const TICKED_FOR := 60.0   # game-seconds


func _start_ticked() -> void:
	if _pool.is_empty():
		_finish()
		return
	var map := Game.map
	var spot := _deep_spot(1.4)
	var far := spot
	for c in _pool:
		var d2 := c.distance_squared_to(spot)
		if d2 > far.distance_squared_to(spot) and d2 <= 64:
			far = c
	_croc = BuildTool.spawn_dino("deinosuchus", Vector2i(Game.map_cells / 2 + 14, 30))
	_croc.hunger = 0.6
	_croc.fish_balance = 10.0
	var wh := _croc.water_habitat
	_croc.position = map.cell_center(far)
	wh.survey(_home)
	wh.bank = _bank_near(far)
	wh.mode = "swim"
	wh.trip_version = wh.version
	_croc.state = Dinosaur.State.SWIM
	_put_owner(spot)
	_at = _pl.position
	_secs = 0.0
	_tick0 = Sim.tick
	_frame0 = _frame
	_notes.append("on the tick from %.1f m" % _croc._flat_dist(_at))


func _ticked() -> void:
	_pl.position = Vector3(_at.x, _pl.position.y, _at.z)
	if is_instance_valid(_croc) and _croc.water_habitat.mode == "chase":
		_was_chased = true
	var secs := _secs
	if _pl.health < 1.0 or secs > TICKED_FOR:
		var bitten := _pl.health < 1.0 and _pl.hurt_from.distance_to(_croc.position) < 1.0
		_check(_was_chased and bitten and Game.map.is_water(_croc.cell()), "on the tick the croc swims after him and bites in the water (chased %s, bitten %s after %.1f s)" % [_was_chased, bitten, secs])
		_notes.append("on the tick bit after %.1f s (%d ticks, %d frames, speed %.1f)" % [secs, Sim.tick - _tick0, _frame - _frame0, Game.speed])
		_finish()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)
		print("  FAIL: " + what)


func _setup() -> void:
	_pl = Game.player
	(main.rig as CameraRig).cycle_mode()
	if Game.reserve:
		return
	Game.research.unlock_all()
	var lx := Game.map_cells / 2
	Game.terrain.apply_brush(Vector2(lx + 10, 25), 6.0, "flatten", 1.0, -2.8)


## The pool of the predators' exhibit, as a Deinosuchus there sees it.
func _survey() -> void:
	var lx := Game.map_cells / 2
	var croc := BuildTool.spawn_dino("deinosuchus", Vector2i(lx + 14, 30))
	_home = Game.map.region_of(croc.cell())
	_check(SurveyRef.new().compare(_home), "park water parents, order and shared cache match")
	_check(croc.water_habitat.has_pool(croc), "the predators' exhibit has a pool to swim in")
	for c: Vector2i in croc.water_habitat.parent:
		_pool.append(c)
	croc.remove()
	# Nothing else of that exhibit takes part (they are not stepped, but out of the way).
	for d in Game.dinosaurs.duplicate():
		if not d.dead and d.exhibit_region() == _home:
			d.position = Vector3(-500, 0, -500)


func _depth(c: Vector2i) -> float:
	return Game.WATER_LEVEL - Game.terrain.cell_height(c)


## The pool cell furthest from water no deeper than `shallow` (and from land).
func _deep_spot(shallow: float) -> Vector2i:
	var best := ParkMap.NO_CELL
	var best_d := -1
	for c in _pool:
		var nearest := 1 << 30
		for dz in range(-8, 9):
			for dx in range(-8, 9):
				var o := c + Vector2i(dx, dz)
				if not Game.map.is_water(o) or _depth(o) <= shallow:
					nearest = mini(nearest, dx * dx + dz * dz)
		if nearest > best_d:
			best_d = nearest
			best = c
	return best


## A dry cell of the exhibit next to the pool, nearest `to`.
func _bank_near(to: Vector2i) -> Vector2i:
	var map := Game.map
	var best := ParkMap.NO_CELL
	for c in _pool:
		for dir in ParkMap.DIRS4:
			var b: Vector2i = c + dir
			if map.is_walkable(b) and map.region_of(b) == _home and (best == ParkMap.NO_CELL or b.distance_squared_to(to) < best.distance_squared_to(to)):
				best = b
	return best


## A dry cell of the exhibit about `lo` to `hi` cells from `from`.
func _land_between(from: Vector2i, lo: int, hi: int) -> Vector2i:
	var map := Game.map
	for r in range(lo, hi + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := from + Vector2i(dx, dz)
				if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == _home:
					return c
	return ParkMap.NO_CELL


func _put_owner(c: Vector2i) -> void:
	_pl.position = Game.map.cell_center(c)
	_pl.position.y = Game.WATER_LEVEL - 0.5 if Game.map.is_water(c) else Game.map.ground_y(_pl.position.x, _pl.position.z)
	_pl.health = 1.0
	_pl._spared = 0.0


## Steps `d` for up to `seconds`, the owner held where he is, until he is
## bitten. Returns [bitten, where it bit from (cell), deepest water it stood in, hunted, gave up].
func _until_bite(d: Dinosaur, seconds: float, spot: Vector3) -> Dictionary:
	var out := {"bitten": false, "from": ParkMap.NO_CELL, "deepest": 0.0, "hunted": false, "dropped": false, "chased": false, "time": 0.0}
	var steps := int(seconds / DT)
	for i in steps:
		_pl.position = spot
		d._process(DT)
		var c := d.cell()
		if Game.map.is_water(c):
			out["deepest"] = maxf(float(out["deepest"]), _depth(c))
		if d.state == Dinosaur.State.HUNT and d._target == _pl:
			out["hunted"] = true
		elif out["hunted"] and d.state != Dinosaur.State.AMBUSH:
			out["dropped"] = true
		if d.water_habitat.mode == "chase":
			out["chased"] = true
		if _pl.health < 1.0:
			out["bitten"] = true
			out["from"] = c
			out["time"] = i * DT
			break
	return out


func _run() -> void:
	var map := Game.map
	_survey()
	if _pool.is_empty():
		return
	_check(_pl.rig.walking() and _pl.exposed(), "in walk mode he is on foot and exposed")

	# 1. A Deinosuchus lying in its pool swims after him there and bites.
	var spot := _deep_spot(1.4)
	_check(_depth(spot) > Player.SWIM_DEPTH, "there is water deep enough to swim (%.1f m)" % _depth(spot))
	_put_owner(spot)
	var at := _pl.position
	_check(_pl.in_water() and _pl.water_depth() > Player.SWIM_DEPTH, "he swims in the pool")
	var croc := BuildTool.spawn_dino("deinosuchus", Vector2i(Game.map_cells / 2 + 14, 30))
	croc.hunger = 0.6
	croc.fish_balance = 10.0
	var wh := croc.water_habitat
	var far := spot
	for c in _pool:
		var d2 := c.distance_squared_to(spot)
		if d2 > far.distance_squared_to(spot) and d2 <= 64:
			far = c
	croc.position = map.cell_center(far)
	wh.survey(_home)
	wh.bank = _bank_near(far)
	wh.mode = "swim"
	wh.trip_version = wh.version
	croc.state = Dinosaur.State.SWIM
	_check(croc._valid_prey(_pl), "the pool he swims in is the croc's to hunt in")
	var r := _until_bite(croc, 40.0, at)
	_check(r["hunted"] and r["chased"], "the croc in the water goes after him (hunted %s, chased %s)" % [r["hunted"], r["chased"]])
	_check(r["bitten"] and map.is_water(r["from"]), "and bites him in the water (bitten %s after %.1f s)" % [r["bitten"], r["time"]])
	_notes.append("croc in the pool bit after %.1f s" % r["time"])
	croc.remove()

	# 2. One hunting him on land follows him into the pool.
	var bank := _bank_near(spot)
	var start := _land_between(bank, 4, 7)
	croc = BuildTool.spawn_dino("deinosuchus", start)
	croc.hunger = 0.6
	croc.fish_balance = 10.0
	_put_owner(_land_between(start, 2, 3))
	var hunted := false
	for i in 120:
		croc._process(DT)
		if croc.state == Dinosaur.State.HUNT and croc._target == _pl:
			hunted = true
			break
	_check(hunted, "on land the croc hunts him (state %d)" % croc.state)
	_put_owner(spot)
	at = _pl.position
	r = _until_bite(croc, 60.0, at)
	_check(not r["dropped"], "it does not give up when he takes to the water")
	_check(r["bitten"] and map.is_water(r["from"]), "it follows him into the pool and bites him there (bitten %s after %.1f s, from %s)" % [r["bitten"], r["time"], r["from"]])
	_notes.append("croc from the bank bit after %.1f s" % r["time"])
	croc.remove()

	# 3. A lurking croc surges at him on its bank.
	croc = BuildTool.spawn_dino("deinosuchus", Vector2i(Game.map_cells / 2 + 14, 30))
	croc.hunger = 0.6
	croc.fish_balance = 10.0
	wh = croc.water_habitat
	croc.position = map.cell_center(spot)
	wh.survey(_home)
	wh.bank = _bank_near(spot)
	wh.mode = "swim"
	wh.trip_version = wh.version
	croc.state = Dinosaur.State.SWIM
	_put_owner(_bank_near(spot))
	at = _pl.position
	var lunged := false
	var bit := false
	for i in int(10.0 / DT):
		_pl.position = at
		croc._process(DT)
		lunged = lunged or croc.state == Dinosaur.State.AMBUSH
		if _pl.health < 1.0:
			bit = true
			break
	_check(lunged and bit, "a lurking croc surges at him on its bank (lunged %s, bitten %s)" % [lunged, bit])
	croc.remove()

	# 4. A raptor cannot reach him in deep water: it waits at the bank, then leaves him be.
	var raptor := BuildTool.spawn_dino("deinonychus", _land_between(_bank_near(spot), 3, 5))
	raptor.hunger = 0.5
	var limit := raptor.wade_depth()
	var deep := _deep_spot(limit)
	_put_owner(deep)
	at = _pl.position
	var start_d := raptor._flat_dist(at)
	var waited := 0.0
	var nearest := INF
	var deepest := 0.0
	var dropped_at := -1.0
	var was_hunting := false
	var bitten := false
	for i in int(150.0 / DT):
		_pl.position = at
		raptor._process(DT)
		var c := raptor.cell()
		if map.is_water(c):
			deepest = maxf(deepest, _depth(c))
		var hunting: bool = raptor.state == Dinosaur.State.HUNT and raptor._target == _pl
		if hunting:
			was_hunting = true
			nearest = minf(nearest, raptor._flat_dist(at))
			if raptor.water_habitat._short:
				waited += DT
		elif was_hunting:
			dropped_at = i * DT
			break
		if _pl.health < 1.0:
			bitten = true
	_check(was_hunting, "the raptor sees him in the water and hunts him")
	_check(not bitten, "it never reaches him in deep water")
	_check(deepest <= limit + 0.01, "it goes no deeper than it wades (%.2f of %.2f m)" % [deepest, limit])
	_check(nearest < start_d - 2.0 and nearest < Game.CELL * 5.0, "it comes to the water's edge nearest him (%.1f m, from %.1f)" % [nearest, start_d])
	_check(dropped_at > 0.0 and waited >= WaterHabitat.BANK_WAIT * 0.9, "it waits at the bank, then gives up (waited %.0f s, gave up at %.0f s)" % [waited, dropped_at])
	_check(not raptor._hunt_owner(), "then it leaves him be while he stays in the water")
	_notes.append("raptor waited %.0f s at %.1f m" % [waited, nearest])
	# What one plan of the way through the water costs (it is made twice a second).
	var t0 := Time.get_ticks_usec()
	for i in 20:
		raptor.water_habitat._plan_chase(raptor, _pl)
	_notes.append("a plan %.2f ms" % ((Time.get_ticks_usec() - t0) / 20000.0))
	WaterHabitat._o_cell = ParkMap.NO_CELL
	t0 = Time.get_ticks_usec()
	WaterHabitat._owner_flood(_pl)
	_notes.append("the flood round him %.2f ms (%d cells)" % [(Time.get_ticks_usec() - t0) / 1000.0, WaterHabitat._o_steps.size()])
	# He wades into its reach: the wait is over, but not the snub on land.
	raptor.water_habitat.snub = 0.0
	raptor.remove()

	# 5. A tyrannosaur wades in after him.
	var rex := BuildTool.spawn_dino("tyrannosaurus", _land_between(_bank_near(spot), 3, 5))
	rex.hunger = 0.5
	var wade_to := spot
	if _depth(spot) > rex.wade_depth():
		for c in _pool:
			if _depth(c) > Player.SWIM_DEPTH + 0.2 and _depth(c) < rex.wade_depth() - 0.2 and c.distance_squared_to(_bank_near(c)) > 4:
				wade_to = c
				break
	_put_owner(wade_to)
	at = _pl.position
	r = _until_bite(rex, 60.0, at)
	_check(r["bitten"] and map.is_water(r["from"]) and r["deepest"] <= rex.wade_depth() + 0.01,
		"a tyrannosaur wades in after him and bites (bitten %s, from %s, %.1f of %.1f m deep)" % [r["bitten"], r["from"], r["deepest"], rex.wade_depth()])
	_notes.append("tyrannosaur bit after %.1f s in %.1f m" % [r["time"], r["deepest"]])
	rex.remove()

	# 6. Nothing across a fence comes for him in the pool.
	var outside := ParkMap.NO_CELL
	var best := 1 << 30
	for dz in range(-14, 15):
		for dx in range(-14, 15):
			var c := spot + Vector2i(dx, dz)
			if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) != _home and map.region_of(c) >= 0 and dx * dx + dz * dz < best:
				best = dx * dx + dz * dz
				outside = c
	if outside != ParkMap.NO_CELL:
		var other := BuildTool.spawn_dino("deinonychus", outside)
		other.hunger = 0.9
		_put_owner(spot)
		_check(not other._valid_prey(_pl) and not other._hunt_owner(), "nothing across the fence hunts him in the pool")
		other.remove()
	else:
		_notes.append("no land outside within reach")


# --- The nature reserve (--reserve --swimpreytest) -------------------------------

func _land_main(c: Vector2i) -> bool:
	var map := Game.map
	return map.in_bounds(c) and map.is_walkable(c) and not map.is_water(c) and map.region_of(c) == map.region_largest


## The main land's cell nearest `c` within `r` cells.
func _main_near(c: Vector2i, r: int) -> Vector2i:
	var best := ParkMap.NO_CELL
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var o := c + Vector2i(dx, dz)
			if _land_main(o) and (best == ParkMap.NO_CELL or o.distance_squared_to(c) < best.distance_squared_to(c)):
				best = o
	return best


## A water cell at least `deep` meters deep, sea or not, with the main land
## 4 to 6 cells off, away from the map's edge.
func _swim_spot(sea: bool, deep: float) -> Vector2i:
	var map := Game.map
	for z in range(16, map.n - 16, 2):
		for x in range(16, map.n - 16, 2):
			var c := Vector2i(x, z)
			if not map.is_water(c) or map.is_sea(c) != sea or _depth(c) < deep:
				continue
			var land := _main_near(c, 6)
			if land != ParkMap.NO_CELL and land.distance_squared_to(c) >= 16:
				return c
	return ParkMap.NO_CELL


func _run_reserve() -> void:
	var map := Game.map
	_check(_pl.rig.walking() and _pl.exposed(), "in walk mode he is on foot and exposed")
	_pl.stance = Player.Stance.STAND
	# A lake: one of the island's, else one dug on the main land.
	var lake := _swim_spot(false, 2.0)
	if lake == ParkMap.NO_CELL:
		var dig := ParkMap.NO_CELL
		for z in range(40, map.n - 40, 4):
			for x in range(40, map.n - 40, 4):
				var c := Vector2i(x, z)
				if dig == ParkMap.NO_CELL and _land_main(c) and Game.terrain.cell_height(c) < 6.0 and _main_near(c + Vector2i(9, 0), 0) != ParkMap.NO_CELL and _main_near(c - Vector2i(9, 0), 0) != ParkMap.NO_CELL:
					dig = c
		if dig != ParkMap.NO_CELL:
			Game.terrain.apply_brush(Vector2(dig.x, dig.y), 6.0, "flatten", 1.0, -3.5)
			Game.terrain.apply_brush(Vector2(dig.x, dig.y), 6.0, "flatten", 1.0, -3.5)
			lake = _swim_spot(false, 2.0)
		_notes.append("a lake dug at %s" % dig)
	_check(lake != ParkMap.NO_CELL, "a lake deep enough to swim")
	if lake != ParkMap.NO_CELL:
		_reserve_lake(lake)
	var sea := _swim_spot(true, 1.8)
	_check(sea != ParkMap.NO_CELL, "sea deep enough to swim off the main land")
	if sea != ParkMap.NO_CELL:
		_reserve_sea(sea)


func _reserve_lake(lake: Vector2i) -> void:
	var map := Game.map
	_put_owner(lake)
	var at := _pl.position
	# A Deinosuchus lying in the lake some way off.
	var bank := _main_near(lake, 6)
	var croc := BuildTool.spawn_dino("deinosuchus", bank)
	croc.hunger = 0.6
	croc.fish_balance = 10.0
	var wh := croc.water_habitat
	_check(SurveyRef.new().compare(map.region_of(bank), 5), "reserve water parents, order and shared cache match")
	wh.survey(map.region_of(bank))
	_check(wh.parent.has(lake), "the lake is a Deinosuchus's water in a reserve")
	var far := lake
	for c: Vector2i in wh.parent:
		var d2 := c.distance_squared_to(lake)
		if d2 > far.distance_squared_to(lake) and d2 <= 36:
			far = c
	croc.position = map.cell_center(far)
	wh.bank = bank
	wh.mode = "swim"
	wh.trip_version = wh.version
	croc.state = Dinosaur.State.SWIM
	var r := _until_bite(croc, 40.0, at)
	_check(r["hunted"] and r["chased"] and r["bitten"] and map.is_water(r["from"]),
		"in a lake a croc swims after him and bites (hunted %s, chased %s, bitten %s after %.1f s)" % [r["hunted"], r["chased"], r["bitten"], r["time"]])
	_notes.append("croc in a lake bit after %.1f s" % r["time"])
	croc.remove()
	# A raptor on the bank cannot reach him out there: it waits, then gives up.
	var raptor := BuildTool.spawn_dino("deinonychus", _main_near(lake, 9))
	raptor.hunger = 0.5
	_put_owner(lake)
	var deepest := 0.0
	var was := false
	var gave_up := false
	for i in int(90.0 / DT):
		_pl.position = at
		raptor._process(DT)
		if map.is_water(raptor.cell()):
			deepest = maxf(deepest, _depth(raptor.cell()))
		var hunting: bool = raptor.state == Dinosaur.State.HUNT and raptor._target == _pl
		was = was or hunting
		if was and not hunting:
			gave_up = true
			break
	_check(was and gave_up and _pl.health >= 1.0 and deepest <= raptor.wade_depth() + 0.01,
		"a raptor comes to the lake, cannot reach him and gives up (hunted %s, gave up %s, health %.2f, %.2f of %.2f m)" % [was, gave_up, _pl.health, deepest, raptor.wade_depth()])
	_check(not raptor._hunt_owner(), "and leaves him be while he swims")
	raptor.remove()


func _reserve_sea(sea: Vector2i) -> void:
	var map := Game.map
	var beach := _main_near(sea, 6)
	var start := beach
	var croc := BuildTool.spawn_dino("deinosuchus", start)
	croc.hunger = 0.6
	croc.fish_balance = 10.0
	_put_owner(sea)
	var at := _pl.position
	var r := _until_bite(croc, 40.0, at)
	_check(r["hunted"] and not r["dropped"] and r["bitten"] and map.is_water(r["from"]) and map.is_sea(r["from"]),
		"a croc on the beach follows him into the sea and bites (hunted %s, dropped %s, bitten %s after %.1f s, from %s)" % [r["hunted"], r["dropped"], r["bitten"], r["time"], r["from"]])
	_notes.append("croc from the beach bit in the sea after %.1f s" % r["time"])
	# What a plan and the flood round him cost out at sea.
	_pl.position = at
	var t0 := Time.get_ticks_usec()
	for i in 10:
		croc.water_habitat._plan_chase(croc, _pl)
	_notes.append("a plan at sea %.2f ms" % ((Time.get_ticks_usec() - t0) / 10000.0))
	WaterHabitat._o_cell = ParkMap.NO_CELL
	t0 = Time.get_ticks_usec()
	WaterHabitat._owner_flood(_pl)
	_notes.append("the flood at sea %.2f ms (%d cells)" % [(Time.get_ticks_usec() - t0) / 1000.0, WaterHabitat._o_steps.size()])
	# He is gone (far off on land): it gives up and comes ashore, not stranded at sea.
	var away := _main_near(start + (start - sea).sign() * 70, 10)
	if away == ParkMap.NO_CELL:
		away = _main_near(start + (sea - start).sign() * -70, 20)
	_put_owner(away)
	var landed := false
	for i in int(90.0 / DT):
		_pl.position = map.cell_center(away)
		croc._process(DT)
		if not croc._in_water() and croc.state != Dinosaur.State.HUNT:
			landed = true
			break
	_check(landed and _land_main(croc.cell()), "with him gone it comes back out onto the main land (landed %s, state %d, at %s)" % [landed, croc.state, croc.cell()])
	croc.remove()
