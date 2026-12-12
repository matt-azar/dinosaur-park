class_name WaterHabitat
extends RefCounted
## What an animal does in the water. Land navigation stays the same for every
## species (water is not in the dinosaur graph); a trip into the water is an
## excursion from a bank and back to a bank of the same exhibit, so water
## never lets an animal out.
##
## Every species wades (`mode` "wade"): into water no deeper than
## `Dinosaur.wade_depth()` (about up to its chin), within WADE_REACH cells of
## the bank it went in by, on the bed. It stands a while, drinks, and comes
## out by any bank of its exhibit, so it does walk through a pond.
##
## Swimmers (species data `"aquatic"`, `swims`) also swim (`mode` "swim") in
## water of any depth that is enclosed in their exhibit: `parent` points each
## such water cell back to a dry bank through open cardinal edges (rebuilt
## when terrain or fences change). They need REQUIRED cells of it and are
## happiest with LIKED. In a nature reserve nothing is enclosed: there a
## swimmer's water is every lake and pond of the island, but not the sea.
##
## Ambushers (species data `"ambush"`: the Deinosuchus) lie in their water for
## as long as they are hungry for meat, low and unseen (nothing fears an animal
## that is not hunting), and when prey comes within AMBUSH_REACH on a bank of
## their own exhibit they surge at it (`Dinosaur.State.AMBUSH`), cell by cell so
## no fence is crossed, strike as they land and go on as any hunt does.
const REQUIRED := 48
const LIKED := 120
## One catch, as a share of a day's food (a Spinosaurus: 21 kg of fish).
const CATCH := 0.3
const WADE_REACH := 9
const AMBUSH_REACH := 18.0    # meters from the lurking animal to prey on the bank
const AMBUSH_FROM := 0.3      # hunger at which it takes what comes near
const AMBUSH_SPEED := 1.6     # its surge, times its run speed
const AMBUSH_TIME := 3.5      # seconds a surge may last
const AMBUSH_BITE := 2.5      # seconds' worth of its attack in the first strike
const AMBUSH_REST := 25.0     # seconds before it tries again after a miss
const WADE_CELLS := 260
var swims := false
var mode := ""
var parent := {}
var region := -2
var version := -1
var trip_version := -1
var path: Array[Vector2i] = []
var bank := ParkMap.NO_CELL
var cooldown := 0.0
var _float := -1.0
## A cell of the exhibit a wader went in from (the bank). The exhibit is
## looked up from it each time: region numbers change whenever a fence, a
## building or the ground changes anywhere in the park.
var _home_cell := ParkMap.NO_CELL
var _legs := 0
var _scan := 0.0
var _lunge := 0.0
var _rest := 0.0


func survey(r: int) -> void:
	var map := Game.map
	if version == map.graph_version and region == r:
		return
	parent.clear()
	version = map.graph_version
	region = r
	var wild := Game.reserve and r >= 0
	if not map.is_exhibit(r) and not wild:
		return
	var seen := {}
	for id in map.region_shore.get(r, PackedInt32Array()):
		var shore := map.cell_of(id)
		for dir in ParkMap.DIRS4:
			var first := shore + dir
			if seen.has(first) or not _open_water(shore, first):
				continue
			if wild and map.sea[map.idx_v(first)] == 1:
				continue
			var roots := {first: shore}
			var cells: Array[Vector2i] = [first]
			seen[first] = true
			var enclosed := true
			var landed := {}
			var i := 0
			while i < cells.size():
				var c := cells[i]
				i += 1
				for step in ParkMap.DIRS4:
					var next := c + step
					if map.fence_between(c, next) > 0.0:
						continue
					if not map.in_bounds(next):
						enclosed = false
					elif map.is_walkable(next):
						# Dry land that is not the exhibit: the far bank, or an
						# island (land cut off by water is a region of its own).
						var other := map.region_of(next)
						if other != r:
							landed[other] = true
					elif not seen.has(next) and _open_water(c, next):
						seen[next] = true
						roots[next] = c
						cells.append(next)
			for other: int in landed:
				if not enclosed:
					break
				enclosed = _is_island(other, roots)
			if enclosed:
				parent.merge(roots)


## Land in the pool `pool` (its cells as keys) that leads nowhere else: not the
## open land, not where guests walk, and all the water it touches is that pool.
func _is_island(r: int, pool: Dictionary) -> bool:
	var map := Game.map
	if r < 0 or r == map.region_largest or map.is_region_public(r):
		return false
	for id in map.region_shore.get(r, PackedInt32Array()):
		var shore := map.cell_of(id)
		for dir in ParkMap.DIRS4:
			var next := shore + dir
			if map.is_water(next) and map.fence_between(shore, next) <= 0.0 and not pool.has(next):
				return false
	return true


func _open_water(a: Vector2i, b: Vector2i) -> bool:
	var map := Game.map
	return map.is_water(b) and not map.is_bridge(b) and map.fence_between(a, b) <= 0.0


## Starts a trip into the water: a swim if this animal swims and has a pool,
## else a wade.
func start(d: Dinosaur) -> bool:
	if cooldown > 0.0:
		return false
	if not swims:
		return _start_wade(d)
	survey(Game.map.region_of(d.cell()))
	if parent.is_empty():
		return _start_wade(d)
	mode = "swim"
	var keys := parent.keys()
	var target: Vector2i = keys.pick_random()
	if d.wants_fish() and Game.fishery != null:
		# Going for fish: to the water with the most of them (Fishery).
		target = Game.fishery.best_of(keys, d.cell())
	elif Game.reserve:
		# The whole island's lakes are its water: it takes one that is near.
		var here := d.cell()
		for k in 10:
			var other: Vector2i = keys.pick_random()
			if other.distance_squared_to(here) < target.distance_squared_to(here):
				target = other
	path.clear()
	while parent.has(target):
		path.push_front(target)
		target = parent[target]
	bank = target
	if not d._route_to(bank):
		return false
	trip_version = version
	d.state = Dinosaur.State.TO_SWIM
	return true


## Whether this animal has water to swim in where it is.
func has_pool(d: Dinosaur) -> bool:
	if not swims:
		return false
	survey(Game.map.region_of(d.cell()))
	return not parent.is_empty()


## An ambusher hungry for meat goes to lie in wait. 0: it has no water for it,
## 1: not yet (it has only just come out), 2: on its way.
func lurk(d: Dinosaur) -> int:
	if not d.data.get("ambush", false) or not has_pool(d):
		return 0
	return 2 if start(d) else 1


## Prey an ambusher lying in the water would surge at: livestock or a dinosaur
## it could take, alive on the land it came in from and within AMBUSH_REACH.
func _ambush_prey(d: Dinosaur) -> Object:
	var map := Game.map
	var home := map.region_of(bank)
	if home < 0:
		return null
	var best: Object = null
	var best_d := AMBUSH_REACH * AMBUSH_REACH
	if Game.livestock != null:
		var a := Game.livestock.nearest(d.position, home, false)
		if a != null and d.position.distance_squared_to(a.position) < best_d:
			best = a
			best_d = d.position.distance_squared_to(a.position)
	# In a park it turns on the animals it lives with only when no feeder keeps it.
	if not Game.reserve and Livestock.feeders_in(home) > 0:
		return best
	var might := Game.wildlife._might(d) if Game.reserve else Vector2.ZERO
	for o in Game.dinosaurs:
		if o == d or o.dead or o.carried or o.species == d.species:
			continue
		var dist := d.position.distance_squared_to(o.position)
		if dist >= best_d or map.region_of(o.cell()) != home:
			continue
		if Game.reserve:
			if not Game.wildlife._takes(d, o, might):
				continue
		elif o.is_carnivore() or o.rated_health() > d.rated_health() * 2.4:
			continue
		best = o
		best_d = dist
	return best


func _end_lunge(d: Dinosaur) -> void:
	d._target = null
	d._speed = 0.0
	_rest = AMBUSH_REST
	_float = randf_range(6.0, 12.0)
	d.state = Dinosaur.State.SWIM if Game.map.is_water(d.cell()) else Dinosaur.State.RETURN_BANK


## The surge: straight at the prey through the water, a cell at a time, and
## out onto its own exhibit's land if no fence stands between.
func _step_lunge(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var t = d._target
	_lunge += dt
	if t == null or not is_instance_valid(t) or t.dead or _lunge > AMBUSH_TIME:
		_end_lunge(d)
		return
	var home := map.region_of(bank)
	var prey: Vector3 = t.position
	d._heading = atan2(prey.x - d.position.x, prey.z - d.position.z)
	d.rotation.y = d._heading
	d._speed = float(d.data["run_speed"]) * lerpf(0.6, 1.0, d.growth) * AMBUSH_SPEED
	var left := d._speed * dt
	while left > 0.0:
		var delta := Vector2(prey.x - d.position.x, prey.z - d.position.z)
		var hop := minf(left, 0.8)
		left -= hop
		if delta.length() < 0.5:
			break
		var move := delta.normalized() * hop
		var c := d.cell()
		var next := map.world_to_cell(d.position + Vector3(move.x, 0.0, move.y))
		if next != c and next.x != c.x and next.y != c.y:
			# Across a corner: along one side of it, so each step is to a neighbor.
			if absf(move.x) > absf(move.y):
				move.y = 0.0
			else:
				move.x = 0.0
			next = map.world_to_cell(d.position + Vector3(move.x, 0.0, move.y))
		if next != c:
			if map.fence_between(c, next) > 0.0 or map.is_bridge(next):
				_end_lunge(d)
				return
			if not map.is_water(next):
				if not map.is_walkable(next) or map.region_of(next) != home:
					_end_lunge(d)
					return
				d.position.x += move.x
				d.position.z += move.y
				_land(d)
				return
		d.position.x += move.x
		d.position.z += move.y


## Out of the water beside its prey: the first strike, and then it is a hunt.
func _land(d: Dinosaur) -> void:
	var t = d._target
	if Game.fx != null:
		Game.fx.splash(Vector3(d.position.x, Game.WATER_LEVEL, d.position.z), d.size() * 1.6)
	path.clear()
	d._route.clear()
	cooldown = 16.0
	mode = ""
	_float = -1.0
	_rest = 0.0
	d.state = Dinosaur.State.HUNT
	d._repath = 0.0
	d._hunt_t = 0.0
	if not is_instance_valid(t):
		return
	var map := Game.map
	var reach := 3.4 * d.size() + 4.0
	# Only what stands on its own side: never a bite through a fence.
	if map.region_of(map.world_to_cell(t.position)) == map.region_of(d.cell()) and d.clear_ground_to(t.position) \
			and d._flat_dist(t.position) < reach + (t.bulk() * 1.5 if t is Dinosaur else 0.0):
		t.take_damage(float(d.data["attack"]) * lerpf(0.4, 1.0, d.growth) * AMBUSH_BITE, d)


func step(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var c := d.cell()
	if mode == "wade":
		_step_wade(d, dt)
		return
	if d.state == Dinosaur.State.AMBUSH:
		_step_lunge(d, dt)
		return
	_rest = maxf(0.0, _rest - dt)
	if d.state == Dinosaur.State.TO_SWIM:
		if not d._route.is_empty():
			d._move(dt)
			return
		if c != bank or trip_version != map.graph_version:
			finish(d)
			return
		d.state = Dinosaur.State.SWIM
	if d.state == Dinosaur.State.RETURN_BANK and path.is_empty() and d._timer > 0.0:
		d._timer -= dt
		return
	if trip_version != map.graph_version or (path.is_empty() and d.state == Dinosaur.State.RETURN_BANK):
		survey(map.region_of(bank))
		trip_version = version
		if not map.is_water(c):
			finish(d)
			return
		path.clear()
		d.state = Dinosaur.State.RETURN_BANK
		var cursor := c
		while parent.has(cursor):
			cursor = parent[cursor]
			path.append(cursor)
		# If a fence cuts off the old bank, use an open bank of the current
		# pool, even if the keeper has divided or opened the original exhibit.
		if path.is_empty():
			_find_exit(c)
		if path.is_empty():
			d._timer = 2.0
	if d.state == Dinosaur.State.FISH:
		if not fish_tick(d, dt, c):
			d.state = Dinosaur.State.RETURN_BANK
		return
	if path.is_empty():
		if d.state == Dinosaur.State.SWIM and map.is_water(c):
			var lurks: bool = d.data.get("ambush", false) and d.growth > 0.3
			if lurks and d.hunger > AMBUSH_FROM and _rest <= 0.0:
				_scan -= dt
				if _scan <= 0.0:
					_scan = 0.5
					var prey := _ambush_prey(d)
					if prey != null:
						d._target = prey
						d.state = Dinosaur.State.AMBUSH
						_lunge = 0.0
						return
			if d.wants_fish():
				d.state = Dinosaur.State.FISH
				d._timer = 2.2
			elif _float < 0.0:
				# Not hungry: it lies in the water a while before coming out.
				_float = randf_range(30.0, 70.0) if lurks else randf_range(8.0, 18.0)
			else:
				_float -= dt
				d.thirst = maxf(0.0, d.thirst - dt / 6.0)
				if _float <= 0.0 and lurks and d.hunger > AMBUSH_FROM:
					_float = randf_range(20.0, 40.0)   # still hungry: it waits on
				if _float <= 0.0:
					d.state = Dinosaur.State.RETURN_BANK
					d._timer = 0.0
		return
	var next := path[0]
	var goal := map.cell_center(next)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	d.turn_toward(goal, dt)
	var move := delta.limit_length(dt * 2.4)
	d.position.x += move.x
	d.position.z += move.y
	d.rotation.y = d._heading
	if move.is_equal_approx(delta):
		path.pop_front()
		if d.state == Dinosaur.State.RETURN_BANK and path.is_empty():
			finish(d)


## One moment of fishing, in the water or from the bank, at the water cell
## `at`: every couple of seconds a try at the fish there (`Fishery.catch_at`).
## False once it is done: fed, its share of fish had, or the fish here too few
## (MISSES tries in a row come to nothing, and then it leaves fish alone for
## `Dinosaur.FISH_POOR` game-seconds and eats meat, or comes back to the
## fullest water it knows).
func fish_tick(d: Dinosaur, dt: float, at: Vector2i) -> bool:
	d._timer -= dt
	if d._timer > 0.0:
		return true
	d._timer = 2.2
	d.thirst = maxf(0.0, d.thirst - (0.4 if swims else 0.15))
	var got := Game.fishery.catch_at(at, d.food_per_day() * CATCH) if Game.fishery != null else d.food_per_day() * CATCH
	if got > 0.0:
		d.ate_fish(got)
		d._fish_misses = 0
		d._fish_flash = 1.2
		if Game.fx != null:
			var p := Game.map.cell_center(at)
			Game.fx.splash(Vector3(p.x, Game.WATER_LEVEL, p.z), d.size() * (1.0 if swims else 0.6))
	else:
		d._fish_misses += 1
		if d._fish_misses >= MISSES:
			d._fish_misses = 0
			d.fish_poor = Dinosaur.FISH_POOR
			return false
	# Fishes on until it is fed or has had its share of fish (the rest is meat).
	return d.hunger > 0.25 and d.fish_due()

const MISSES := 4


func _find_exit(start_cell: Vector2i, main_only := false) -> void:
	var map := Game.map
	var cells: Array[Vector2i] = [start_cell]
	var previous := {start_cell: start_cell}
	# In a reserve it comes out on the main land if it can, never stranding
	# itself on an islet (2026-12-11: a Deinosuchus starved on one).
	var main := map.region_largest if Game.reserve else -1
	var fallback := ParkMap.NO_CELL
	var fallback_from := ParkMap.NO_CELL
	var i := 0
	while i < cells.size() and i < EXIT_SEARCH:
		var c := cells[i]
		i += 1
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if previous.has(next) or map.fence_between(c, next) > 0.0:
				continue
			if map.is_walkable(next) and not map.is_bridge(next):
				if main < 0 or map.region_of(next) == main:
					_exit_path(start_cell, c, next, previous)
					return
				if fallback == ParkMap.NO_CELL and not main_only:
					fallback = next
					fallback_from = c
				# Off an islet it crosses the islet's own land to the water.
				if main_only and map.region_of(next) == map.region_of(start_cell):
					previous[next] = c
					cells.append(next)
				continue
			if _open_water(c, next) and not (Game.reserve and map.is_sea(next)):
				previous[next] = c
				cells.append(next)
	if fallback != ParkMap.NO_CELL:
		_exit_path(start_cell, fallback_from, fallback, previous)

const EXIT_SEARCH := 20000


func _exit_path(start_cell: Vector2i, c: Vector2i, landing: Vector2i, previous: Dictionary) -> void:
	path.append(landing)
	while c != start_cell:
		path.push_front(c)
		c = previous[c]


## A swimmer on land in a reserve that is not the main land (an islet in a
## pond) swims to the main land's nearest bank. False if it is on the main land
## or no water leads there.
func leave_islet(d: Dinosaur) -> bool:
	var map := Game.map
	if not Game.reserve or not swims or cooldown > 0.0:
		return false
	var here := d.cell()
	var r := map.region_of(here)
	if r < 0 or r == map.region_largest:
		return false
	path.clear()
	_find_exit(here, true)
	if path.is_empty():
		return false
	mode = "swim"
	bank = path[path.size() - 1]
	trip_version = Game.map.graph_version
	version = Game.map.graph_version
	d._route.clear()
	d.state = Dinosaur.State.RETURN_BANK
	d._timer = 0.0
	return true


func finish(d: Dinosaur) -> void:
	path.clear()
	d._route.clear()
	cooldown = 16.0 if mode == "swim" else 45.0
	mode = ""
	_float = -1.0
	d.state = Dinosaur.State.IDLE
	d._speed = 0.0


# --- Wading --------------------------------------------------------------------

func _depth(c: Vector2i) -> float:
	return Game.WATER_LEVEL - Game.terrain.cell_height(c)


## Water cells within `reach` steps of `from` that are no deeper than `limit`,
## each pointing back the way it was reached (`from` points to itself).
func _wade_flood(from: Vector2i, limit: float, reach: int) -> Dictionary:
	var prev := {from: from}
	var cells: Array[Vector2i] = [from]
	var steps := {from: 0}
	var i := 0
	while i < cells.size() and cells.size() < WADE_CELLS:
		var c := cells[i]
		i += 1
		if int(steps[c]) >= reach:
			continue
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if prev.has(next) or not _open_water(c, next) or _depth(next) > limit:
				continue
			prev[next] = c
			steps[next] = int(steps[c]) + 1
			cells.append(next)
	return prev


func _start_wade(d: Dinosaur) -> bool:
	var map := Game.map
	var here := d.cell()
	var r := map.region_of(here)
	# Exhibits only. In a reserve nothing wades (only swimmers use the lakes):
	# tried on 2026-12-10, prey standing in a lake could not be hunted and
	# --reservetest's hunt failed, so it waits for the ecology to be tuned for it.
	if r < 0 or not map.is_exhibit(r):
		return false
	var limit := d.wade_depth()
	# A bank not far off with water it can stand in.
	var shore: PackedInt32Array = map.region_shore.get(r, PackedInt32Array())
	var best := ParkMap.NO_CELL
	var first := ParkMap.NO_CELL
	var best_d := 30.0 * 30.0
	for id in shore:
		var c := map.cell_of(id)
		var dist := float(here.distance_squared_to(c)) * randf_range(0.6, 1.4)
		if dist >= best_d:
			continue
		for dir in ParkMap.DIRS4:
			if _open_water(c, c + dir) and _depth(c + dir) <= limit:
				best = c
				first = c + dir
				best_d = dist
				break
	if best == ParkMap.NO_CELL:
		return false
	var prev := _wade_flood(first, limit, WADE_REACH)
	# Room for one more: a small pond does not fill up with animals.
	var company := 0
	for o in Game.dinosaurs:
		if o != d and o.water_habitat.mode != "" and o.water_habitat.bank.distance_squared_to(best) < 144:
			company += 1
	if prev.size() < 10 * (company + 1) and company > 0:
		return false
	# Somewhere well out, but any cell will do in a small pool.
	var target := first
	var keys := prev.keys()
	for k in 4:
		var c: Vector2i = keys.pick_random()
		if c.distance_squared_to(best) > target.distance_squared_to(best):
			target = c
	path.clear()
	while target != first:
		path.push_front(target)
		target = prev[target]
	path.push_front(first)
	bank = best
	if not d._route_to(bank):
		path.clear()
		return false
	mode = "wade"
	_home_cell = best
	_legs = randi_range(0, 2)
	trip_version = map.graph_version
	d.state = Dinosaur.State.TO_SWIM
	return true


## The way from water cell `from` to a bank of the exhibit it came from (any
## dry land if that is gone), through water it can stand in if there is any.
func _wade_out(d: Dinosaur, from: Vector2i, far: bool) -> void:
	var map := Game.map
	path.clear()
	var home := home_region()
	for pass_no in 2:
		var prev := _wade_flood(from, d.wade_depth() if pass_no == 0 else INF, 40)
		var exits: Array[Vector2i] = []
		var via := {}
		for c: Vector2i in prev:
			for dir in ParkMap.DIRS4:
				var next := c + dir
				if via.has(next) or map.fence_between(c, next) > 0.0 or not map.is_walkable(next) or map.is_bridge(next):
					continue
				if map.region_of(next) == home or (pass_no == 1 and home < 0):
					via[next] = c
					exits.append(next)
		if exits.is_empty():
			continue
		var out := exits[0]
		if far:
			out = exits.pick_random()
		else:
			for e in exits:
				if e.distance_squared_to(from) < out.distance_squared_to(from):
					out = e
		path.append(out)
		var c: Vector2i = via[out]
		while c != from:
			path.push_front(c)
			c = prev[c]
		bank = out
		return
	_find_exit(from)


## The exhibit a wader belongs to now, or -1.
func home_region() -> int:
	return Game.map.region_of(_home_cell) if _home_cell != ParkMap.NO_CELL else -1


func _step_wade(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var c := d.cell()
	if d.state == Dinosaur.State.TO_SWIM:
		if not d._route.is_empty():
			d._move(dt)
			return
		if c != bank or trip_version != map.graph_version:
			finish(d)
			return
		d.state = Dinosaur.State.WADE
		_float = -1.0
	var wet := map.is_water(c)
	if trip_version != map.graph_version:
		# Fences or ground changed: find the way out again from here.
		trip_version = map.graph_version
		if not wet:
			finish(d)
			return
		d.state = Dinosaur.State.RETURN_BANK
		_wade_out(d, c, false)
	if path.is_empty():
		if not wet:
			finish(d)
			return
		if d.state == Dinosaur.State.RETURN_BANK:
			_wade_out(d, c, false)
			if path.is_empty():
				return   # shut in by fences: it waits where it stands
		elif _float < 0.0:
			_float = randf_range(5.0, 12.0)
			d._speed = 0.0
			return
		else:
			# Standing in the water: it cools off and drinks.
			_float -= dt
			d._speed = 0.0
			d.thirst = maxf(0.0, d.thirst - dt / 5.0)
			if _float > 0.0:
				return
			_float = -1.0
			_legs -= 1
			if _legs >= 0:
				# On through the water to another spot.
				var prev := _wade_flood(c, d.wade_depth(), 5)
				var target: Vector2i = prev.keys().pick_random()
				while target != c:
					path.push_front(target)
					target = prev[target]
				if not path.is_empty():
					return
			d.state = Dinosaur.State.RETURN_BANK
			_wade_out(d, c, randf() < 0.6)
			return
	if path.is_empty():
		return
	var next := path[0]
	if map.fence_between(c, next) > 0.0 and c != next:
		path.clear()
		d.state = Dinosaur.State.RETURN_BANK
		return
	var goal := map.cell_center(next)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	d.turn_toward(goal, dt)
	# The deeper it stands, the slower it pushes through.
	var deep := clampf((Game.WATER_LEVEL - Game.terrain.height_at(d.position.x, d.position.z)) / maxf(0.1, d.wade_depth()), 0.0, 1.0)
	var want := float(d.data["walk_speed"]) * lerpf(0.6, 1.0, d.growth) * lerpf(0.9, 0.45, deep)
	var facing := Vector2(sin(d._heading), cos(d._heading)).dot(delta.normalized()) if delta.length() > 0.01 else 1.0
	d._speed = move_toward(d._speed, want * clampf(facing, 0.2, 1.0), 4.0 * dt)
	var move := delta.limit_length(dt * d._speed)
	d.position.x += move.x
	d.position.z += move.y
	d.rotation.y = d._heading
	if move.is_equal_approx(delta):
		path.pop_front()
		if path.is_empty() and not map.is_water(next):
			finish(d)
			d._speed = want * 0.6
