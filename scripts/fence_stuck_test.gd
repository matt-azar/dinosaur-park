extends Node
## --demo --fencestucktest: two layouts where a long body used to stand at a
## fence and give its way up over and over (Matt, 2026-12-15: "Dinosaurs are
## still getting stuck on fences."). The corner is the saved Brachiosaurus
## turn (docs/handoffs/brach-fence-turn-test.gd.txt): nose to the fence, the
## way behind it, and it has to arrive. The strip is the Spinosaurus between
## a fence and the water, facing the water with its way along the shore: it
## has to arrive, or give that way up once and not plan it again. A few more
## long animals set down beside the pen's fence have to arrive or give up
## the same way. Time is ticks of Dinosaur._move (Sim.TICK), not frames.
## The body never goes over a fence. Prints FENCESTUCKTEST PASS.


var _frames := 0
var failures: Array[String] = []


func _process(_delta: float) -> void:
	_frames += 1
	if _frames != 5:
		return
	_run()
	var ok := failures.is_empty()
	print("FENCESTUCKTEST %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


func _check(ok: bool, what: String) -> void:
	print("FENCESTUCK %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _run() -> void:
	Game.speed = 0.0
	var pen := _pen(12, Rect2i())
	_check(pen.size.x > 0, "open ground for a pen")
	if pen.size.x == 0:
		return
	_corner(pen)
	_strip(pen)
	_beside(pen)


## A pen `half` cells each way from a clear middle. The rectangle, or empty.
func _pen(half: int, avoid: Rect2i) -> Rect2i:
	var map := Game.map
	for r in range(10, 110, 3):
		for k in 24:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.26) * r), map.n / 2 + roundi(sin(k * 0.26) * r))
			if avoid.size.x > 0 and avoid.grow(half + 2).has_point(c):
				continue
			var ok := true
			for dx in range(-half - 1, half + 2):
				for dz in range(-half - 1, half + 2):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and map.region_of(q) == map.region_largest and map.path[map.idx_v(q)] == 0
					if not ok:
						break
				if not ok:
					break
			if ok:
				var edges: Array[Vector3i] = []
				for x in range(c.x - half, c.x + half):
					edges.append(Vector3i(x, c.y - half, 0))
					edges.append(Vector3i(x, c.y + half, 0))
				for z in range(c.y - half, c.y + half):
					edges.append(Vector3i(c.x - half, z, 1))
					edges.append(Vector3i(c.x + half, z, 1))
				map.add_fences(edges, ParkMap.FENCE_HIGH)
				map.ensure_regions()
				return Rect2i(c.x - half, c.y - half, half * 2, half * 2)
	return Rect2i()


## Nose to the west fence, heading 4.39, goal eight cells east and six south.
## It has to get there. Giving the way up is not enough.
func _corner(pen: Rect2i) -> void:
	var map := Game.map
	var at := Vector2i(pen.position.x + 3, pen.get_center().y)
	var d := BuildTool.spawn_dino("brachiosaurus", at)
	d._heading = 4.39
	d.rotation.y = d._heading
	var from_x := d.position.x
	while map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) > 0.0 and d.position.x < from_x + 30.0:
		d.position.x += 0.25
	var clear := map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) <= 0.0
	_check(clear, "nose to the fence: a Brachiosaurus starts clear (%.1f m in from the fence line)" % (d.position.x - float(pen.position.x) * Game.CELL))
	if not clear:
		d.queue_free()
		return
	var goal := at + Vector2i(8, 6)
	var got := _walk(d, goal, 60.0)
	_check(got["off"] < 4.0 and got["depth"] <= 0.01, "nose to the fence, its way behind it: it comes round and gets there (%.1f m off, %.1f s, body %.2f m past, gave up %d)" % [got["off"], got["secs"], got["depth"], got["blocked"]])
	d.queue_free()


## A fence with water three cells north of it. The Spinosaurus stands on the
## bank facing the water; its way is west along the strip.
func _strip(avoid: Rect2i) -> void:
	var map := Game.map
	var g := _clear(16, avoid)
	_check(g != ParkMap.NO_CELL, "open ground for a fence and a pond")
	if g == ParkMap.NO_CELL:
		return
	Game.terrain.apply_brush(Vector2(g.x, g.y + 6), 5.0, "flatten", 1.0, -0.6)
	var wz := -1
	for z in range(g.y - 4, g.y + 16):
		if map.in_bounds(Vector2i(g.x, z)) and map.is_water(Vector2i(g.x, z)):
			wz = z
			break
	_check(wz > 0, "the pond has a southern shore")
	if wz <= 0:
		return
	var fence_z := wz - 3
	var edges: Array[Vector3i] = []
	for x in range(g.x - 14, g.x + 6):
		if map.in_bounds(Vector2i(x, fence_z)):
			edges.append(Vector3i(x, fence_z, 0))
	map.add_fences(edges, ParkMap.FENCE_HIGH)
	map.ensure_regions()
	var at := Vector2i(g.x, wz - 1)
	var goal := Vector2i(g.x - 8, wz - 1)
	var laid := map.in_bounds(at) and map.in_bounds(goal) and map.is_walkable(at) and not map.is_water(at) and map.is_walkable(goal) and not map.is_water(goal) and map.is_water(Vector2i(at.x, wz))
	_check(laid, "a dry strip between the fence at z=%d and the water at z=%d (stand %s, goal %s)" % [fence_z, wz, at, goal])
	if not laid:
		return
	var d := BuildTool.spawn_dino("spinosaurus", at)
	d._heading = 0.0
	d.rotation.y = 0.0
	var from_z := d.position.z
	while map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) > 0.0 and d.position.z < from_z + 8.0:
		d.position.z += 0.25
	var clear := map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) <= 0.0
	_check(clear, "the Spinosaurus starts clear of the fence, facing the water")
	if not clear:
		d.queue_free()
		return
	var got := _walk(d, goal, 45.0)
	var arrived: bool = got["off"] < 4.0
	var clean: bool = got["empty"] and int(got["blocked"]) <= 8 and int(got["blocked"]) >= 1
	_check((arrived or clean) and got["depth"] <= 0.01, "the strip: it gets along it or gives the way up once (%.1f m off, %.1f s, body %.2f m past, gave up %d, route %s)" % [got["off"], got["secs"], got["depth"], got["blocked"], "empty" if got["empty"] else "still set"])
	d.queue_free()


## Four long animals beside the pen's west fence, each sent across the pen.
func _beside(pen: Rect2i) -> void:
	var map := Game.map
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var species := ["brachiosaurus", "spinosaurus", "edmontosaurus", "brachiosaurus"]
	for i in species.size():
		var at := Vector2i(pen.position.x + 2, pen.position.y + 3 + i * 4)
		if not map.in_bounds(at) or not map.is_walkable(at):
			_check(false, "a cell beside the fence for %s" % species[i])
			continue
		var d := BuildTool.spawn_dino(species[i], at, 1.0, 1.0)
		d._heading = rng.randf_range(-PI, PI)
		d.rotation.y = d._heading
		var spins := 0
		while map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) > 0.0 and spins < 16:
			d._heading += PI / 8.0
			d.rotation.y = d._heading
			spins += 1
		var goal := Vector2i(pen.end.x - 3, at.y)
		var got := _walk(d, goal, 45.0)
		var arrived: bool = got["off"] < 4.0
		var clean: bool = got["empty"] and int(got["blocked"]) <= 8
		_check((arrived or clean) and got["depth"] <= 0.01, "%s beside the fence: there or a clean give-up (%.1f m off, %.1f s, body %.2f m past, gave up %d)" % [species[i], got["off"], got["secs"], got["depth"], got["blocked"]])
		d.queue_free()


## Walks `d` toward `goal` for up to `seconds`, and when the way is given up
## plans it again, as an errand would. Once that plan is refused the walk
## stops: the goal was passed over from here.
func _walk(d: Dinosaur, goal: Vector2i, seconds: float) -> Dictionary:
	var map := Game.map
	d.state = Dinosaur.State.WANDER
	if "blocked_n" in d:
		d.blocked_n = 0
	if "_passed" in d:
		d._passed.clear()
	if "_missed" in d:
		d._missed.clear()
	if "_bad_water" in d:
		d._bad_water = Vector2i(-1000, -1000)
	var worst := 0.0
	var secs := 0.0
	var blocked := 0
	var limit := seconds
	d._route_to(goal)
	while secs < limit:
		if d._route.is_empty():
			var g := map.cell_center(goal)
			if Vector2(d.position.x, d.position.z).distance_to(Vector2(g.x, g.z)) < 4.0:
				break
			# An errand plans the same way again. The new walker refuses that
			# from here; the old one takes it, and the give-ups pile up.
			d._route_to(goal)
			if d._route.is_empty():
				break
		var had := not d._route.is_empty()
		d._move(Sim.TICK)
		if had and d._route.is_empty() and _off(d, goal) >= 4.0:
			blocked += 1
		worst = maxf(worst, map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()))
		secs += Sim.TICK
	return {
		"off": _off(d, goal),
		"secs": secs,
		"depth": worst,
		"blocked": blocked,
		"empty": d._route.is_empty(),
	}


func _off(d: Dinosaur, goal: Vector2i) -> float:
	var g := Game.map.cell_center(goal)
	return Vector2(d.position.x, d.position.z).distance_to(Vector2(g.x, g.z))


## A clear cell with `half` cells of open ground round it, nothing fenced.
func _clear(half: int, avoid: Rect2i) -> Vector2i:
	var map := Game.map
	for r in range(12, 100, 4):
		for k in 20:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.41 + 1.7) * r), map.n / 2 + roundi(sin(k * 0.41 + 1.7) * r))
			if avoid.size.x > 0 and avoid.grow(half + 4).has_point(c):
				continue
			var ok := true
			for dx in range(-half, half + 1):
				for dz in range(-half, half + 1):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and not map.is_water(q) and map.region_of(q) == map.region_largest and map.path[map.idx_v(q)] == 0
					if not ok:
						break
				if not ok:
					break
			if ok:
				return c
	return ParkMap.NO_CELL
