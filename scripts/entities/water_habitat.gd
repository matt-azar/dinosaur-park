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
## happiest with LIKED.
const REQUIRED := 48
const LIKED := 120
## One catch, as a share of a day's food (a Spinosaurus: 21 kg of fish).
const CATCH := 0.3
const WADE_REACH := 9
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


func survey(r: int) -> void:
	var map := Game.map
	if version == map.graph_version and region == r:
		return
	parent.clear()
	version = map.graph_version
	region = r
	if not map.is_exhibit(r):
		return
	var seen := {}
	for id in map.region_shore.get(r, PackedInt32Array()):
		var shore := map.cell_of(id)
		for dir in ParkMap.DIRS4:
			var first := shore + dir
			if seen.has(first) or not _open_water(shore, first):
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
	var target: Vector2i = parent.keys().pick_random()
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


func step(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var c := d.cell()
	if mode == "wade":
		_step_wade(d, dt)
		return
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
		d._timer -= dt
		if d._timer <= 0.0:
			d.thirst = maxf(0.0, d.thirst - 0.4)
			d.ate_fish(d.food_per_day() * CATCH)
			if Game.fx != null:
				Game.fx.splash(Vector3(d.position.x, Game.WATER_LEVEL, d.position.z), d.size())
			# Fishes on until it is fed or has had its share of fish (the rest is goat).
			if d.hunger > 0.25 and d.fish_due():
				d._timer = 2.2
			else:
				d.state = Dinosaur.State.RETURN_BANK
		return
	if path.is_empty():
		if d.state == Dinosaur.State.SWIM and map.is_water(c):
			if d.wants_fish():
				d.state = Dinosaur.State.FISH
				d._timer = 2.2
			elif _float < 0.0:
				# Not hungry: it lies in the water a while before coming out.
				_float = randf_range(8.0, 18.0)
			else:
				_float -= dt
				d.thirst = maxf(0.0, d.thirst - dt / 6.0)
				if _float <= 0.0:
					d.state = Dinosaur.State.RETURN_BANK
					d._timer = 0.0
		return
	var next := path[0]
	var goal := map.cell_center(next)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	d.turn_towards(goal, dt)
	var move := delta.limit_length(dt * 2.4)
	d.position.x += move.x
	d.position.z += move.y
	d.rotation.y = d._heading
	if move.is_equal_approx(delta):
		path.pop_front()
		if d.state == Dinosaur.State.RETURN_BANK and path.is_empty():
			finish(d)


func _find_exit(start_cell: Vector2i) -> void:
	var cells: Array[Vector2i] = [start_cell]
	var previous := {start_cell: start_cell}
	var i := 0
	while i < cells.size():
		var c := cells[i]
		i += 1
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if previous.has(next) or Game.map.fence_between(c, next) > 0.0:
				continue
			if Game.map.is_walkable(next) and not Game.map.is_bridge(next):
				path.append(next)
				while c != start_cell:
					path.push_front(c)
					c = previous[c]
				return
			if _open_water(c, next):
				previous[next] = c
				cells.append(next)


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
	d.turn_towards(goal, dt)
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
