extends Node
## --reserve --stock --animaltest (workstream D of the performance pass,
## docs/perf/animals.md): the animals' kernel held to plain GDScript written
## here, so a change in the library that moves an animal's figures shows.
## Must print ANIMALTEST PASS.
##
## 1. `Animals.check()`: the script's constants are the library's.
## 2. Needs: every living dinosaur's row stepped once by `dino_needs` against
##    the rules of `needsOne` written out below from the species' own data
##    (so `_fill_row` is checked too), with a few animals set up to starve,
##    go thirsty, be sick, sleep, be lame, despair and come to their end.
## 3. Walking: one dinosaur alone on open ground walks a way of three
##    waypoints by hand (`_move`) against `walkStep` written out below, step
##    for step, and then into a fence it must not pass.
## 4. The index: `count_near` and `dinos_near` against a plain loop over every
##    animal, at many points and reaches, with and without filters.
## 5. Water: compare the original survey, simulate an island change at
##    the same graph version and fence a bank. Check parents and keys.

const SurveyRef := preload("res://scripts/water_survey_ref.gd")

var _fails: Array[String] = []
var _done := false
var _rng := RandomNumberGenerator.new()


func _sci(x: float) -> String:
	return String.num_scientific(x)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)
		print("ANIMALTEST failed: ", what)


func _process(_delta: float) -> void:
	if _done:
		return
	_done = true
	_rng.seed = 4242
	# Nothing else steps the animals while they are checked.
	Sim.unregister(Dinosaur.herd)
	Sim.unregister(Game.livestock)
	Sim.unregister(Game.wildlife)
	var bad := Animals.check()
	_check(bad == "", "constants differ from the library's: " + bad)
	_needs()
	_walking()
	_index()
	_water()
	print("ANIMALTEST PASS" if _fails.is_empty() else "ANIMALTEST FAIL: %s" % ", ".join(_fails))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _water() -> void:
	var map := Game.map
	map.ensure_regions()
	var ref := SurveyRef.new()
	_check(ref.compare(map.region_largest, 5), "water survey parents, order or cache differ")
	# Simulate another island's cached survey with the same version and region.
	var old_parents := ref.candidate.parent
	var old_keys := ref.candidate.pool_cells()
	WaterHabitat._surveys_map = 0
	ref.candidate._survey_map = 0
	ref.candidate.survey(map.region_largest)
	_check(not is_same(old_parents, ref.candidate.parent), "reused another island's water survey")
	_check(not is_same(old_keys, ref.candidate.pool_cells()), "reused another island's pool cells")
	_check(ref.matches_survey(), "water survey differs after changing islands")
	for cell: Vector2i in ref.parent:
		var bank: Vector2i = ref.parent[cell]
		var edge := map.edge_between(cell, bank)
		if ref.parent.has(bank) or not map.can_place_fence(edge):
			continue
		# Keep both objects and their cached versions. Only the graph changes.
		map.add_fences([edge])
		var r := map.region_of(bank)
		ref.survey(r)
		ref.candidate.survey(r)
		_check(ref.parent.get(cell, ParkMap.NO_CELL) != bank, "water survey kept the fenced bank")
		_check(ref.matches_survey(), "water survey differs after fencing the bank")
		return
	_check(false, "no lake bank to fence")


# --- Needs ---------------------------------------------------------------------

const FIELDS: Array[String] = ["hunger", "thirst", "health", "age", "growth", "lame", "beaten", "fight_cool",
	"_hunt_rest", "_raid_rest", "_prowl_t", "_shun_t", "_struck_t", "_stagger"]


func _living() -> Array[Dinosaur]:
	var out: Array[Dinosaur] = []
	for d in Game.dinosaurs:
		if is_instance_valid(d) and not d.dead and not d.carried and d.row >= 0:
			out.append(d)
	return out


func _needs() -> void:
	var all := _living()
	_check(all.size() >= 40, "only %d living dinosaurs to step" % all.size())
	if all.size() < 8:
		return
	# Some of them set up for the rules that seldom come up.
	all[0].hunger = 1.0
	all[0].thirst = 0.4
	all[1].thirst = 1.0
	all[2].sick = true
	all[3].state = Dinosaur.State.SLEEP
	all[4].state = Dinosaur.State.DOZE
	all[5].lame = 0.6
	all[6].hunger = 0.9   # past DESPERATE
	all[6]._hunt_rest = 30.0
	all[7].health = 0.001
	all[7].hunger = 1.0
	all[7].thirst = 1.0
	var dt := 7.3
	Animals.sync(Game.livestock.grass_clock)
	var dark := Game.dark()
	var want := {}
	for d in all:
		var v := {}
		for f in FIELDS:
			v[f] = float(d.get(f))
		want[d] = _ref_needs(d, v, dt, dark)
	var k := Animals.kernel()
	var ev := k.dino_needs(dt)
	var events := {}
	var i := 0
	while i < ev.size():
		events[ev[i]] = ev[i + 1]
		i += 2
	var worst := 0.0
	var worst_what := ""
	for d in all:
		var o: Dictionary = want[d]
		for f in FIELDS:
			var got := float(d.get(f))
			var e := absf(got - float(o[f]))
			if e > worst:
				worst = e
				worst_what = "%s #%d %s: library %.9f, script %.9f" % [d.species, d.number, f, got, float(o[f])]
		var end := int(events.get(d.row, 0)) == Animals.DE_END
		_check(end == bool(o["end"]), "%s #%d: the end is %s in the library and %s in the script" % [d.species, d.number, end, o["end"]])
	print("ANIMALTEST needs: %d dinosaurs, largest difference %s%s" % [all.size(), _sci(worst), (" (" + worst_what + ")") if worst > 0.0 else ""])
	_check(worst < 1.0e-9, "needs differ: " + worst_what)


## `needsOne` (animals.zig) in plain words: the rules every dinosaur's needs
## follow, from the species' data and the script's constants.
func _ref_needs(d: Dinosaur, v: Dictionary, dt: float, dark: bool) -> Dictionary:
	var o := v.duplicate()
	var reserve := Game.reserve
	var asleep := d.state == Dinosaur.State.SLEEP
	var slow := 0.3 if asleep else 1.0
	var burn := Dinosaur.NIGHT_BURN if reserve and (asleep or d.state == Dinosaur.State.DOZE) and dark else 1.0
	var day := maxf(1.0, Game.DAY_LENGTH)
	var meal := float(d.data["meal"])
	var thirst_rate := float(d.data["thirst_rate"]) * (Wildlife.THIRST if reserve else 1.0)
	o["hunger"] = minf(1.0, v["hunger"] + burn * dt / (maxf(0.01, meal) * day))
	o["thirst"] = minf(1.0, v["thirst"] + thirst_rate * dt * slow)
	var day_dt := dt / day
	o["age"] = v["age"] + day_dt
	o["beaten"] = maxf(0.0, v["beaten"] - day_dt)
	o["fight_cool"] = maxf(0.0, v["fight_cool"] - dt)
	var desperate: bool = reserve and v["growth"] > 0.3 and (o["hunger"] > Dinosaur.DESPERATE or (not d.is_carnivore() and o["thirst"] > Dinosaur.DESPERATE))
	o["_hunt_rest"] = maxf(0.0, v["_hunt_rest"] - dt * (Dinosaur.DESPERATE_REST if desperate else 1.0))
	o["_raid_rest"] = maxf(0.0, v["_raid_rest"] - dt)
	o["_prowl_t"] = maxf(0.0, v["_prowl_t"] - dt)
	o["_shun_t"] = maxf(0.0, v["_shun_t"] - dt)
	o["_struck_t"] = v["_struck_t"] + dt
	o["_stagger"] = maxf(0.0, v["_stagger"] - dt)
	if v["lame"] > 0.0:
		o["lame"] = maxf(0.0, v["lame"] - dt * Dinosaur.LAME_HEAL / day)
	if v["growth"] < 1.0:
		var grow := Wildlife.grow_days(d.species) if reserve else Game.GROW_DAYS
		o["growth"] = minf(1.0, v["growth"] + day_dt / maxf(0.01, grow))
	var starve := Wildlife.STARVE_HUNTER if d.is_carnivore() and float(d.data["mass"]) >= Wildlife.BIG_HUNTER else Wildlife.STARVE
	if reserve and o["hunger"] >= 1.0 and o["thirst"] < 1.0:
		o["health"] = v["health"] - dt / maxf(1.0, starve)
	elif o["hunger"] >= 1.0 or o["thirst"] >= 1.0:
		o["health"] = v["health"] - dt / 90.0
	elif d.sick:
		o["health"] = v["health"] - dt / 420.0
	elif o["hunger"] < 0.7 and o["thirst"] < 0.7:
		o["health"] = minf(1.0, v["health"] + dt / 240.0)
	o["end"] = o["health"] <= 0.0 or o["age"] > d.lifespan()
	return o


# --- Walking -------------------------------------------------------------------

## A cell of open, dry, level ground with no other dinosaur within `clear`
## meters and `room` cells of open ground east and north of it.
func _open_spot(room: int, clear: float) -> Vector2i:
	var map := Game.map
	Animals.refresh()
	for tries in 4000:
		var c := Vector2i(_rng.randi_range(12, map.n - 13 - room), _rng.randi_range(12, map.n - 13 - room))
		var ok := true
		var h0 := map.ground_y(map.cell_center(c).x, map.cell_center(c).z)
		for dz in range(-2, room + 1):
			for dx in range(-2, room + 1):
				var q := c + Vector2i(dx, dz)
				var p := map.cell_center(q)
				if not map.is_walkable(q) or map.is_water(q) or absf(map.ground_y(p.x, p.z) - h0) > 2.5:
					ok = false
					break
			if not ok:
				break
		if not ok:
			continue
		var at := map.cell_center(c + Vector2i(room / 2, room / 2))
		if Animals.K.count_near(at.x, at.z, clear + room * Game.CELL, Animals.K_DINO, 0, Animals.E_DEAD) > 0:
			continue
		return c
	return ParkMap.NO_CELL


func _walking() -> void:
	var map := Game.map
	var walker: Dinosaur = null
	for d in _living():
		if not d.is_carnivore() and d.growth >= 1.0 and d.flight == null and not d.swims():
			walker = d
			break
	_check(walker != null, "no grown herbivore to walk")
	if walker == null:
		return
	var c := _open_spot(14, 30.0)
	_check(c != ParkMap.NO_CELL, "no open ground to walk on")
	if c == ParkMap.NO_CELL:
		return
	var d := walker
	d.place_at(c)
	d.state = Dinosaur.State.WANDER
	d.sick = false
	d._stagger = 0.0
	d._heading = 0.3
	d._speed = 0.0
	Animals.refresh()
	var cell := Game.CELL
	var start := d.position
	var way: Array[Vector3] = [start + Vector3(cell * 6.0, 0, cell * 1.0), start + Vector3(cell * 11.0, 0, cell * 5.0), start + Vector3(cell * 7.0, 0, cell * 10.0)]
	d._route.clear()
	d._route.append_array(way)
	d._route_version = map.graph_version
	# The script's walk, from the same start.
	var s := {"x": start.x, "z": start.z, "heading": d._heading, "speed": 0.0, "route": way.duplicate(), "shy_t": 0.0}
	var dt := Sim.TICK
	var worst := 0.0
	var steps := 0
	var moved_most := 0.0
	var turned_most := 0.0
	while steps < 400 and not d._route.is_empty():
		var before := d.position
		var h0 := d._heading
		d._move(dt)
		_ref_walk(d, s, dt)
		steps += 1
		var e := Vector2(d.position.x - s["x"], d.position.z - s["z"]).length()
		worst = maxf(worst, e)
		moved_most = maxf(moved_most, Vector2(d.position.x - before.x, d.position.z - before.z).length() / dt)
		turned_most = maxf(turned_most, absf(wrapf(d._heading - h0, -PI, PI)) / dt)
	print("ANIMALTEST walk: %s #%d, %d ticks, %d waypoints left (script %d), largest difference %s m, fastest %.2f m/s (walk %.2f), turned at most %.2f rad/s" % [
		d.species, d.number, steps, d._route.size(), (s["route"] as Array).size(), _sci(worst), moved_most, float(d.data["walk_speed"]), turned_most])
	_check(d._route.is_empty(), "the walker did not reach the end of its way in %d ticks" % steps)
	_check((s["route"] as Array).is_empty(), "the script's walk did not reach the end")
	# A place is read back as a Vector3 of 32-bit floats: about 3e-5 m a
	# step at 300 m from the corner, so a millimeter is the bar.
	_check(worst < 1.0e-3, "the library's walk is %s m from the script's" % _sci(worst))
	_check(moved_most <= float(d.data["walk_speed"]) * 1.001, "walked faster than its walking pace (%.2f m/s)" % moved_most)
	_check(turned_most <= 3.2 * 1.001, "turned faster than any animal may (%.2f rad/s)" % turned_most)
	# Into a fence: a line of fence across its way, four cells east.
	var f := map.world_to_cell(d.position)
	var line: Array[Vector3i] = []
	for dz in range(-4, 5):
		line.append(Vector3i(f.x + 4, f.y + dz, 1))
	map.add_fences(line, ParkMap.FENCE_HIGH)
	d._route.clear()
	d._route.append(map.cell_center(f + Vector2i(9, 0)))
	d._route_version = map.graph_version
	d._goal_cell = f + Vector2i(9, 0)
	d.state = Dinosaur.State.FLEE   # at a run, the hardest case
	Animals.refresh()
	var crossed := false
	for t in 120:
		d._move(dt)
		if map.world_to_cell(d.position).x >= f.x + 4:
			crossed = true
			break
		if d._route.is_empty():
			break
	_check(not crossed, "ran through a fence")
	_check(d._route.is_empty(), "its way through the fence was not given up")
	print("ANIMALTEST fence: stopped at x %.2f, the fence at %.2f" % [d.position.x, (f.x + 4) * Game.CELL])


## `walkStep` (animals.zig) in plain words, for one animal alone (nothing to
## steer round), walking: the state `s` steps as the library steps the row.
func _ref_walk(d: Dinosaur, s: Dictionary, dt: float) -> void:
	var left := dt
	while left > 0.0:
		var h := minf(left, Dinosaur.STEER / maxf(s["speed"], 3.0))
		left -= h
		_ref_step(d, s, h)


func _ref_step(d: Dinosaur, s: Dictionary, dt: float) -> void:
	var route: Array = s["route"]
	if route.is_empty() and s["speed"] < 0.01:
		return
	var want := 0.0
	var dist := 0.0
	var x: float = s["x"]
	var z: float = s["z"]
	var heading: float = s["heading"]
	if not route.is_empty():
		var w: Vector3 = route[0]
		var tx := w.x - x
		var tz := w.z - z
		dist = sqrt(tx * tx + tz * tz)
		if dist < 0.8:
			route.pop_front()
		else:
			want = float(d.data["walk_speed"])
			want *= lerpf(0.6, 1.0, d.growth) * (0.6 if d.sick else 1.0) * d.vigor()
			var ax := tx / dist
			var az := tz / dist
			var diff := wrapf(atan2(ax, az) - heading, -PI, PI)
			var agility := clampf(3.4 - d.girth() * 0.55, 1.5, 3.2)
			heading += clampf(diff, -agility * dt, agility * dt)
			want *= maxf(0.15, (sin(heading) * tx + cos(heading) * tz) / dist)
	var gain := clampf(6.5 / (0.5 + d.girth()), Dinosaur.QUICK_LEAST, Dinosaur.QUICK_MOST)
	var brake := maxf(gain * Dinosaur.BRAKE, 2.0) if gain < Dinosaur.QUICK_MOST else gain
	if want > 0.0 and route.size() == 1:
		var room := maxf(0.0, dist - 0.8)
		want = minf(want, sqrt(2.0 * brake * room) + 0.35)
	var speed: float = s["speed"]
	speed = move_toward(speed, want, (gain if want > speed else brake) * dt)
	if speed > 0.01:
		var fx := sin(heading)
		var fz := cos(heading)
		var go := speed * dt
		while go > 0.0:
			var stride := minf(go, Dinosaur.STRIDE)
			go -= stride
			x += fx * stride
			z += fz * stride
	s["x"] = x
	s["z"] = z
	s["heading"] = heading
	s["speed"] = speed


# --- The index -----------------------------------------------------------------

func _index() -> void:
	Animals.refresh()
	var map := Game.map
	var stock: Array = Game.livestock.animals
	var size := map.n * Game.CELL
	var cases := 0
	var off := 0
	var rows_off := 0
	var masks := [[Animals.K_DINO, 0, 0], [Animals.K_DINO, Animals.E_CARNIVORE, Animals.E_DEAD | Animals.E_CARRIED],
		[Animals.K_DINO, 0, Animals.E_CARNIVORE], [Animals.K_STOCK, 0, Animals.E_DEAD], [Animals.K_GOAT, 0, 0],
		[Animals.K_PIG, 0, 0], [Animals.K_DINO | Animals.K_STOCK, 0, Animals.E_DEAD]]
	for t in 300:
		# Mostly where animals are, so most questions find some.
		var at := Vector2(_rng.randf() * size, _rng.randf() * size)
		if t % 3 != 0 and not Game.dinosaurs.is_empty():
			var o: Dinosaur = Game.dinosaurs[_rng.randi() % Game.dinosaurs.size()]
			if is_instance_valid(o):
				at = Vector2(o.position.x, o.position.z) + Vector2(_rng.randf_range(-20, 20), _rng.randf_range(-20, 20))
		var r := _rng.randf_range(2.0, 90.0)
		for m: Array in masks:
			cases += 1
			var got := Animals.K.count_near(at.x, at.y, r, int(m[0]), int(m[1]), int(m[2]))
			var lo := _count(at, r - 0.01, int(m[0]), int(m[1]), int(m[2]), stock)
			var hi := _count(at, r + 0.01, int(m[0]), int(m[1]), int(m[2]), stock)
			if got < lo or got > hi:
				off += 1
				if off <= 3:
					print("ANIMALTEST index: at (%.1f, %.1f) within %.1f m, kinds %d need %d skip %d: %d, by hand %d to %d" % [at.x, at.y, r, m[0], m[1], m[2], got, lo, hi])
			if int(m[0]) == Animals.K_DINO:
				var rows := Animals.K.dinos_near(at.x, at.y, r, int(m[1]), int(m[2]))
				if rows.size() < lo or rows.size() > hi:
					rows_off += 1
				for row in rows:
					var o := Animals.dino_of(row)
					if o == null or Vector2(o.position.x - at.x, o.position.z - at.y).length() > r + 0.01:
						rows_off += 1
	print("ANIMALTEST index: %d questions, %d counts and %d lists off" % [cases, off, rows_off])
	_check(off == 0, "%d of %d counts from the index differ from a plain count" % [off, cases])
	_check(rows_off == 0, "%d lists of dinosaurs from the index are wrong" % rows_off)


func _count(at: Vector2, r: float, kinds: int, need: int, skip: int, stock: Array) -> int:
	var n := 0
	if kinds & Animals.K_DINO:
		for d in Game.dinosaurs:
			if not is_instance_valid(d) or d.row < 0:
				continue
			var bits := (Animals.E_DEAD if d.dead else 0) | (Animals.E_CARRIED if d.carried else 0) | (Animals.E_CARNIVORE if d.is_carnivore() else 0)
			if bits & need != need or bits & skip != 0:
				continue
			if Vector2(d.position.x - at.x, d.position.z - at.y).length() < r:
				n += 1
	for a in stock:
		if not is_instance_valid(a) or a.row < 0:
			continue
		var kind := Animals.K_GOAT if a.kind == "goat" else Animals.K_PIG
		if kinds & kind == 0:
			continue
		var bits := Animals.E_DEAD if a.dead else 0
		if bits & need != need or bits & skip != 0:
			continue
		if Vector2(a.position.x - at.x, a.position.z - at.y).length() < r:
			n += 1
	return n
