class_name SpinoWater
extends RefCounted
## Water cells point back to a dry bank through open cardinal edges. Land
## navigation remains species independent. Rebuild when terrain or fences change.
const REQUIRED := 48
var parent := {}
var region := -2
var version := -1
var trip_version := -1
var path: Array[Vector2i] = []
var bank := ParkMap.NO_CELL
var cooldown := 0.0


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


func start(d: Dinosaur) -> bool:
	if cooldown > 0.0:
		return false
	survey(Game.map.region_of(d.cell()))
	if parent.is_empty():
		return false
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
			d.hunger = maxf(0.0, d.hunger - 0.38)
			if Game.fx != null:
				Game.fx.splash(Vector3(d.position.x, Game.WATER_LEVEL, d.position.z), d.size())
			d.state = Dinosaur.State.RETURN_BANK
		return
	if path.is_empty():
		if d.state == Dinosaur.State.SWIM and map.is_water(c):
			if d.hunger > 0.25:
				d.state = Dinosaur.State.FISH
				d._timer = 2.2
			else:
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
			if Game.map.is_walkable(next):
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
	cooldown = 25.0
	d.state = Dinosaur.State.IDLE
	d._speed = 0.0
