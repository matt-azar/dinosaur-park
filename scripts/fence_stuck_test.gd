extends Node
## --demo --fencestucktest: walk real routes on dry ground, with the whole
## body clear of the fences. A refused route, a give-up or a timeout fails.
## The saved Stegosauruses must also eat. Prints FENCESTUCKTEST PASS.


enum Trial { WALK, DRINK, REPLAN, FLEE }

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
	Animals.rng.seed = 15
	var map := Game.map
	_check(not map.is_walkable(Vector2i.ZERO) and map.may_step(Vector2i.ZERO, Vector2i.RIGHT)
			and not map.may_step(Vector2i.ZERO, Vector2i.LEFT), "even a step off invalid ground stays on the map")
	var pen := _pen(12)
	_check(pen.size.x > 0, "open ground for a pen")
	if pen.size.x == 0:
		return
	Game.terrain.set_rect_height(pen.position, pen.size, 1.0)
	_corner(pen)
	_beside(pen)
	_shores(pen)
	_saved(pen)
	_drink(pen)
	_turn_and_stop(pen)
	_passage(pen)
	_pace(pen)
	_probe_clock(pen)


## The showcase probe must distinguish a pause from an animal trying to
## get through a fence. Preserve the exact sixty-second failure boundary.
func _probe_clock(pen: Rect2i) -> void:
	var d := BuildTool.spawn_dino("allosaurus", pen.get_center())
	d._route.clear()
	var totals := {"stuck": 0.0}
	var probe = load("res://scripts/dino_stuck_test.gd").new()
	for ticks in [240, 899, 900]:
		d.state = Dinosaur.State.TO_WATER
		for i in ticks:
			probe._t += Sim.TICK
			probe._observe(d, true, totals)
		d.state = Dinosaur.State.IDLE
		for i in 675:
			probe._t += Sim.TICK
			probe._observe(d, true, totals)
		d.state = Dinosaur.State.WANDER
		d._for_ranger = true
		probe._observe(d, true, totals)
		d._for_ranger = false
		probe._close(d)
		probe._seen.erase(d)
		var duration := float(probe._done.back()[0])
		_check(is_equal_approx(duration, ticks * Sim.TICK) and (duration >= probe.FAIL_S) == (ticks >= 900),
				"fence clock counts %d active ticks and excludes idle and treatment waits" % ticks)
	d.remove()


## A pen `half` cells each way from a clear middle. The rectangle, or empty.
func _pen(half: int) -> Rect2i:
	var map := Game.map
	for r in range(10, 110, 3):
		for k in 24:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.26) * r), map.n / 2 + roundi(sin(k * 0.26) * r))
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


## The Brachiosaurus turn from the earlier saved park.
func _corner(pen: Rect2i) -> void:
	var at := Vector2i(pen.position.x + 3, pen.get_center().y)
	var d := BuildTool.spawn_dino("brachiosaurus", at)
	d._heading = 4.39
	while _depth(d) > 0.0 and d.position.x < pen.get_center().x * Game.CELL:
		d.position.x += 0.25
	_walk(d, at + Vector2i(8, 6), "Brachiosaurus nose to the fence, goal behind")


## Four long animals beside the west fence, each walking to the east fence.
func _beside(pen: Rect2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var species := ["brachiosaurus", "spinosaurus", "edmontosaurus", "brachiosaurus"]
	for i in species.size():
		var at := pen.position + Vector2i(2, 3 + i * 4)
		var d := BuildTool.spawn_dino(species[i], at)
		d._heading = rng.randf_range(-PI, PI)
		for spin in 16:
			if _depth(d) <= 0.0:
				break
			d._heading += PI / 8.0
		# A full-grown Brachiosaurus may only fit this corner tail bent.
		if _depth(d) > 0.0:
			d.load_dict({"heading": 1.95, "bend": [0.0, 1.0]})
		_walk(d, Vector2i(pen.end.x - 3, at.y), "%s across the pen from %s" % [species[i], at])


## Three dry rows at the north fence. One dry row or column at the others.
func _shores(pen: Rect2i) -> void:
	Game.terrain.set_rect_height(pen.position + Vector2i(1, 3), pen.size - Vector2i(2, 4), -0.05)
	Game.map.ensure_regions()
	var at := pen.position + Vector2i(16, 2)
	_check(Game.map.is_water(at + Vector2i.DOWN), "water just ahead of the Spinosaurus")
	var d := BuildTool.spawn_dino("spinosaurus", at)
	# Facing the water with its tail bent. A straight tail would force its
	# middle into the pond just to start clear of the fence.
	d.position.z += 0.8
	d.load_dict({"heading": 0.0, "bend": [0.0, 1.0], "build": 0.94})
	_walk(d, at + Vector2i(-8, 0), "Spinosaurus turning west on the bank")

	var south := Vector2i(pen.position.x + 7, pen.end.y - 1)
	var west := pen.position + Vector2i(0, 16)
	_check(Game.map.is_water(south + Vector2i.UP) and Game.map.is_water(west + Vector2i.RIGHT),
			"one cell between the water and each fence")
	for species: String in Game.SPECIES:
		# Already parallel to the fence, facing away from the goal.
		d = BuildTool.spawn_dino(species, south)
		d._heading = -PI / 2.0
		_walk(d, south + Vector2i(9, 0), "%s along the south fence" % species)
		d = BuildTool.spawn_dino(species, west)
		d._heading = 0.0
		_walk(d, west + Vector2i(0, -9), "%s along the west fence" % species)


## The lake, south fence and feeder from the saved park, translated into
## this pen. Each pair gives the first and last wet cell in one row from
## z=130 to 143. Only cells with all four corners lowered are underwater.
func _saved(pen: Rect2i) -> void:
	var offset := pen.position - Vector2i(113, 121)
	Game.terrain.set_rect_height(pen.position, pen.size, 1.0)
	var rows := [
		[118, 120], [117, 120], [117, 121], [117, 122], [117, 126],
		[118, 126], [118, 126], [119, 126], [119, 126], [119, 127],
		[119, 127], [119, 127], [120, 126], [123, 124],
	]
	var low: Array[Vector2i] = []
	for i in rows.size():
		for x in range(rows[i][0], rows[i][1] + 2):
			low.append(offset + Vector2i(x, 130 + i))
			low.append(offset + Vector2i(x, 131 + i))
	Game.terrain.set_corners(low, -0.25)
	var feeder := BuildTool.spawn_building("herbivore_feeder", offset + Vector2i(130, 128))
	Game.map.ensure_regions()
	var at := offset + Vector2i(122, 143)
	_check(Game.map.is_water(at + Vector2i.RIGHT) and Game.map.is_water(at + Vector2i.UP)
			and Game.map.is_walkable(at + Vector2i.ONE), "the saved turn onto the one-cell bank")
	# Start both alive and about to starve, each in its saved pose.
	var d := BuildTool.spawn_dino("stegosaurus", at, 0.85, 1.0, 31)
	d.position += Vector3(0.490204, 0.0, 0.011322)
	d.load_dict({"heading": -3.45437543, "bend": [0.0, -0.96796], "build": 0.95267267,
			"hunger": 0.997533, "thirst": 0.578642})
	_walk(d, feeder.origin + Vector2i.DOWN, "Stegosaurus #31 reaches the feeder and eats", feeder)
	d = BuildTool.spawn_dino("stegosaurus", at, 0.85, 1.0, 32)
	d.position += Vector3(0.657608, 0.0, 0.114044)
	d.load_dict({"heading": -17.96386747, "bend": [0.48158192, 0.0], "build": 0.94770771,
			"hunger": 1.0, "thirst": 0.291852})
	_walk(d, feeder.origin + Vector2i.DOWN, "Stegosaurus #32 reaches the feeder and eats", feeder)

	# With its neck bent toward the bank, a quick forward turn can
	# pin this animal before its first running stride.
	d = BuildTool.spawn_dino("stegosaurus", at, 1.0, 0.87027)
	d.position += Vector3(-0.69710, 0.0, -0.71377)
	d.load_dict({"heading": -11.98791, "bend": [-0.95660, 0.16894], "build": 1.0, "pace": 1.0})
	_walk(d, feeder.origin + Vector2i.DOWN, "a fleeing Stegosaurus clears the bend at the pond", null, Trial.FLEE)

	# The same feeder can be approached from a different side.
	var near := feeder.origin + Vector2i.DOWN
	d = BuildTool.spawn_dino("stegosaurus", near + Vector2i.DOWN)
	d._pass(near)
	_check(d._go_feeder(Game.map.region_of(d.cell())) and d._target == feeder and d._goal_cell != near,
			"a refused access cell leaves the other sides of the feeder available")
	d.remove()

	# A single new panel can cut off an entrance without splitting
	# the exhibit. Check both when approaching it and halfway through a meal.
	var edge := Vector3i(near.x, near.y, 0)
	var rail: Array[Vector3i] = [edge]
	for eating: bool in [false, true]:
		d = BuildTool.spawn_dino("stegosaurus", near if eating else near + Vector2i.DOWN)
		d._heading = PI / 2.0
		d.hunger = 0.9
		Animals.refresh()
		var ready := d._go_feeder(Game.map.region_of(d.cell())) and d._goal_cell == near
		if eating:
			d._move(Sim.TICK)
			d._act(Sim.TICK)
			ready = ready and d.state == Dinosaur.State.EAT
		Game.map.add_fences(rail, ParkMap.FENCE_HIGH)
		Game.map.ensure_regions()
		var before := d.hunger
		d._act(Sim.TICK)
		_check(ready and near not in Game.map.access_cells(feeder, "dino") and d.hunger == before
				and d.state == Dinosaur.State.IDLE and d._route.is_empty(),
				"a new panel stops %s at the closed side of a feeder" % ("eating" if eating else "an approach"))
		Game.map.remove_fence(edge)
		Game.map.ensure_regions()
		d.remove()


## The long bank beside the fence has no room for the trunk to face the
## water. All the closest cells fail that test. Either end of the pond
## leaves room for a turn and a drink.
func _drink(pen: Rect2i) -> void:
	Game.terrain.set_rect_height(pen.position, pen.size, 1.0)
	Game.terrain.set_rect_height(pen.position + Vector2i(5, 9), pen.size - Vector2i(10, 10), -0.25)
	Game.map.ensure_regions()
	var at := Vector2i(pen.get_center().x, pen.end.y - 1)
	var d := BuildTool.spawn_dino("stegosaurus", at)
	d._heading = PI / 2.0
	d.thirst = 0.95
	_check(Game.map.is_water(at + Vector2i.UP) and d._k.dino_drink_edge(d.row, at.x, at.y) < 0, "no room to face the pond on the near bank")
	_walk(d, ParkMap.NO_CELL, "passes the narrow bank, reaches another and drinks", null, Trial.DRINK)

	# There is open water, but every bank is only one cell deep.
	# The player's warning must agree with the animal's choice.
	Game.terrain.set_rect_height(pen.position + Vector2i.ONE, pen.size - Vector2i(2, 2), -0.25)
	Game.map.ensure_regions()
	d = BuildTool.spawn_dino("stegosaurus", at)
	d._heading = PI / 2.0
	Animals.refresh()
	_check(not Game.map.drink_shore(Game.map.region_of(at)).is_empty() and not d._go_drink()
			and not d.has_water() and "No water" in d.problems(), "no usable bank counts as no drinking water")
	Game.terrain.set_rect_height(pen.position + Vector2i(1, 1), Vector2i(pen.size.x - 2, 4), 1.0)
	Game.map.ensure_regions()
	_check(d.has_water() and d._go_drink(), "a widened bank makes water available again")
	d.remove()

	# A failed approach to a tiny pond leaves three more in the same
	# neighborhood. Leave just one of them available, plus a distant pond.
	var pond := pen.get_center()
	Game.terrain.set_rect_height(pen.position, pen.size, 1.0)
	Game.terrain.set_rect_height(pond, Vector2i.ONE, -0.25)
	Game.terrain.set_rect_height(pond + Vector2i(8, 0), Vector2i.ONE, -0.25)
	Game.map.ensure_regions()
	var bad := pond + Vector2i.DOWN
	d = BuildTool.spawn_dino("brachiosaurus", bad + Vector2i.DOWN)
	d._heading = PI
	d.thirst = 0.95
	Animals.refresh()
	_check(Game.map.is_water(pond) and d._go_drink() and d._goal_cell == bad, "starts for the nearest bank")
	d._speed = 0.0
	d._still_t = Dinosaur.STILL_GIVE_UP
	d._act(Sim.TICK)
	_check(d.state == Dinosaur.State.IDLE and d._refuses(bad) and d._bad_water == bad, "a drink timeout marks the bank it could not reach")
	d._pass(pond + Vector2i.LEFT)
	d._miss(pond + Vector2i.RIGHT)
	_walk(d, pond + Vector2i.UP, "uses the last available side of a tiny pond", null, Trial.DRINK)

	# A single panel does not split the region. A long neck can reach
	# the pond from dry ground, but cannot reach through the panel.
	d = BuildTool.spawn_dino("brachiosaurus", pond + Vector2i(0, 5))
	d.load_dict({"heading": PI, "bend": [1.0, 0.0], "build": 1.0})
	Animals.refresh()
	_check(d._drinking_edge() == pond, "a long neck can reach open water from dry ground")
	var rail := Vector3i(pond.x, pond.y + 2, 0)
	var spur: Array[Vector3i] = [rail]
	Game.map.add_fences(spur, ParkMap.FENCE_HIGH)
	Game.map.ensure_regions()
	_check(Game.map.region_of(d.cell()) == Game.map.region_of(bad) and _depth(d) <= 0.01
			and d._drinking_edge() == ParkMap.NO_CELL, "a long neck cannot drink through a fence in the same region")
	Game.map.remove_fence(rail)
	Game.map.ensure_regions()
	d.remove()


## A young Brachiosaurus can stand along the east fence, but walking
## nose first all the way to the corner leaves too little room to turn.
## A rampaging animal, on the other hand, means to stop at the rail.
func _turn_and_stop(pen: Rect2i) -> void:
	var map := Game.map
	Game.terrain.set_rect_height(pen.position, pen.size, 1.0)
	map.ensure_regions()
	var goal := pen.end - Vector2i(1, 5)
	var d := BuildTool.spawn_dino("brachiosaurus", goal - Vector2i(10, 0), 1.0, 0.63)
	d.load_dict({"heading": PI / 2.0, "build": 1.0})
	_walk(d, goal, "makes room to turn and reaches the east fence")

	# The neck permits half this turn. The trunk was checked at other
	# fractions of it and just clips the rail at the halfway mark.
	d = BuildTool.spawn_dino("stegosaurus", Vector2i(pen.get_center().x, pen.end.y - 2), 1.0, 0.791333)
	d.position.z = pen.end.y * Game.CELL - 2.802537
	d.load_dict({"heading": -0.3426782, "bend": [-0.9752536, 0.0], "build": 1.0})
	var clear := _depth(d) <= 0.0
	var share := d.body_move(0.0, 0.0, d._heading + 0.1535148)
	var depth := _depth(d)
	_check(clear and share < 1.0 and depth < 0.00001, "the whole body clears a shortened turn (share %.3f, depth %.7f m)" % [share, depth])
	d.remove()

	d = BuildTool.spawn_dino("stegosaurus", goal - Vector2i(3, 0))
	d._heading = PI / 2.0
	d.state = Dinosaur.State.RAMPAGE
	Animals.refresh()
	var planned := d._route_to(goal)
	var worst := _depth(d)
	for tick in 180:
		if d._route.is_empty():
			break
		d._move(Sim.TICK)
		worst = maxf(worst, _depth(d))
	_check(planned and d._route.is_empty() and d.blocked_n == 1 and not d._refuses(goal) and worst <= 0.01,
			"a rampage stops at contact and can attack the same fence again")
	var outside := goal + Vector2i.RIGHT
	d.state = Dinosaur.State.WANDER
	d._goal_cell = outside
	d._route.append(map.cell_center(outside))
	d._move(Sim.TICK)
	_check(d._route.is_empty() and d.blocked_n == 2 and d._refuses(outside) and pen.has_point(d.cell()) and _depth(d) <= 0.01,
			"a waypoint across a standing fence is refused")
	d.remove()


## These cells touch on opposite sides of a wall. Removing one panel
## leaves a two-meter gap. The animal has to turn before the opening,
## cross it and pull its tail clear before coming back along the wall.
func _passage(pen: Rect2i) -> void:
	var map := Game.map
	var gap := pen.get_center()
	var wall: Array[Vector3i] = []
	for x in range(pen.position.x, pen.end.x):
		wall.append(Vector3i(x, gap.y, 0))
	map.add_fences(wall, ParkMap.FENCE_HIGH)
	map.ensure_regions()
	var goal := gap - Vector2i(6, 0)
	var start := goal + Vector2i.UP
	_check(map.dino_path(map.idx_v(start), map.idx_v(goal)).is_empty(), "no way through the intact wall")
	map.remove_fence(Vector3i(gap.x, gap.y, 0))
	map.ensure_regions()
	for species: String in Game.SPECIES:
		var d := BuildTool.spawn_dino(species, start)
		d._heading = PI / 2.0
		_walk(d, goal, "%s turns through a single opening while replanning" % species, null, Trial.REPLAN)
		d = BuildTool.spawn_dino(species, start)
		d._heading = -PI / 2.0
		_walk(d, goal, "%s runs through a single opening from a standing start facing away" % species, null, Trial.FLEE)


## The goat chase in the demo follows a fence. A short last fraction of
## a stride to an intermediate point must not make the hunter start over.
func _pace(pen: Rect2i) -> void:
	var start := Vector2i(pen.get_center().x, pen.end.y - 1)
	var d := BuildTool.spawn_dino("allosaurus", start)
	d.load_dict({"heading": -PI / 2.0, "build": 1.0})
	d.position.z = pen.end.y * Game.CELL - 1.7
	d.position.x += 0.1
	d.state = Dinosaur.State.HUNT
	Animals.refresh()
	var planned := d._route_to(start + Vector2i.LEFT * 4)
	var n := d._route.size()
	if planned and n > 1:
		# Ordinary scatter puts the point closer to the rail than the feet.
		d._route[0] = Game.map.cell_center(start + Vector2i.LEFT) + Vector3(0.0, 0.0, 0.2)
	const ENTRY_SPEED := 6.5
	d._speed = ENTRY_SPEED
	var slowest := d._speed
	var depth := _depth(d)
	for i in 10:
		if d._route.size() != n:
			break
		d._move(Sim.TICK)
		slowest = minf(slowest, d._speed)
		depth = maxf(depth, _depth(d))
	_check(planned and n > 1 and d._route.size() == n - 1 and slowest >= ENTRY_SPEED - 0.01 and depth <= 0.01,
			"running straight beside a fence carries speed through a waypoint (lowest %.2f m/s, depth %.5f m)" % [slowest, depth])
	d.remove()


func _depth(d: Dinosaur) -> float:
	return Game.map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes())


## Allow for backing up, turning and eating. Check the starting pose and
## every tick, including the last and the turn toward the feeder. With no
## specific bank requested, it may reach any bank and drink.
func _walk(d: Dinosaur, goal: Vector2i, label: String, feeder: Building = null, trial := Trial.WALK) -> void:
	var map := Game.map
	d.rotation.y = d._heading
	Animals.refresh()
	var running := trial == Trial.FLEE
	d.state = Dinosaur.State.FLEE if running else Dinosaur.State.WANDER
	var speed: float = d._k.dget(d.row, Animals.D_RUN if running else Animals.D_WALK)
	var drink := trial == Trial.DRINK
	var planned: bool
	if drink:
		planned = d._go_drink()
		if goal == ParkMap.NO_CELL:
			goal = d._goal_cell
	elif feeder != null:
		planned = d._go_feeder(map.region_of(d.cell()))
	else:
		planned = d._route_to(goal)
	if not planned or d._goal_cell != goal or d._route.is_empty() or (feeder != null and d._target != feeder):
		_check(false, "%s: no route to %s" % [label, goal])
		d.remove()
		return
	var seconds := 15.0 + 3.5 * d._route.size() * Game.CELL / float(d.data["walk_speed"])
	var elapsed := 0.0
	var repath := 0.7
	var depth := 0.0
	var previous := d.cell()
	var pos := Vector2(d.position.x, d.position.z)
	var stride := 0.0
	var arrived := false
	var dry := true
	while true:
		depth = maxf(depth, _depth(d))
		var here := d.cell()
		dry = map.is_walkable(here) and not map.is_water(here) and (here == previous or map.can_step(previous, here))
		var now := Vector2(d.position.x, d.position.z)
		stride = maxf(stride, now.distance_to(pos))
		pos = now
		if stride > speed * Sim.TICK + 0.001 or not dry or depth > 0.01 or d.blocked_n > 0 or d.dead or d.state == Dinosaur.State.IDLE:
			break
		if d._route.is_empty() and (feeder == null or d.hunger < 0.25) and (not drink or d.thirst < 0.25):
			arrived = here == goal
			break
		if elapsed >= seconds:
			break
		# A chase refreshes the path every 0.7 s, even if its target
		# stayed in the same cell while it was turning.
		if trial == Trial.REPLAN or running:
			repath -= Sim.TICK
			if repath <= 0.0:
				repath = 0.7
				if not d._route_to(goal):
					break
		previous = here
		if feeder != null or drink:
			d._update_needs(Sim.TICK)
			if not d.dead:
				d._act(Sim.TICK)
		if not d.dead:
			d._move(Sim.TICK)
		elapsed += Sim.TICK
	_check(arrived, "%s (%.1f m off, %.1f s, depth %.4f m, step %.3f m, dry %s, gave up %d, hunger %.2f, thirst %.2f, dead %s)" % [
			label, d._flat_dist(map.cell_center(goal)), elapsed, depth, stride, dry, d.blocked_n, d.hunger, d.thirst, d.dead])
	d.remove()
