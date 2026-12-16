extends RefCounted
## Last section of the disposable capture. AnimalKernel shares one world
## across all instances. Copy the park first, then replay its dinosaurs as
## unbound rows with their original routes and no new decisions.

const TICKS := 60
const Prey := preload("res://tools/engine-experiment/park_prey.gd")


static func _row(k: AnimalKernel, id: int, width: int) -> PackedFloat64Array:
	var values := PackedFloat64Array()
	values.resize(width)
	for field in width:
		values[field] = k.dget(id, field)
	return values


static func _tuning(game: Node) -> PackedFloat64Array:
	# AnimalKernel exposes the names, not getters. Read the very same
	# constants that Animals._tune hands it at the start of a park.
	var owners := {
		"GAME": (game.get_script() as Script).get_script_constant_map(),
		"STOCK": (Stock as Script).get_script_constant_map(),
		"LIVESTOCK": (Livestock as Script).get_script_constant_map(),
		"DINOSAUR": (Dinosaur as Script).get_script_constant_map(),
	}
	var values := PackedFloat64Array()
	for field in Animals._names(7):
		var cut := field.find("_")
		var owner: Dictionary = owners[field.substr(0, cut)]
		values.append(float(owner[field.substr(cut + 1)]))
	return values


static func _feeders(game: Node, map: ParkMap) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for b: Building in game.buildings:
		if b.data.get("kind") != "feeder" or b.data.get("diet") != "herbivore":
			continue
		for c in map.access_cells(b, "dino"):
			# Keep the inside cell too, to recheck this edge after a fence edit.
			for direction in ParkMap.DIRS4:
				var inside := c + direction
				if map.building_at(inside) == b and map.fence_between(c, inside) <= 0.0:
					out.append(Vector2i(map.idx_v(c), map.idx_v(inside)))
					break
	return out


static func _plan(file: FileAccess, d: Dinosaur, map: ParkMap, feeders: Array[Vector2i], now: float) -> void:
	var goal := map.idx_v(d._goal_cell) if map.in_bounds(d._goal_cell) else -1
	var feeder := -1
	if d._food_kind == "feeder" and is_instance_valid(d._target):
		for i in feeders.size():
			if feeders[i].x == goal and map.building_at(map.cell_of(feeders[i].y)) == d._target:
				feeder = i
				break
	file.store_32(d.row)
	file.store_32(d._route.size())
	file.store_32(goal)
	file.store_32(feeder)
	file.store_32(map.idx_v(d.home_cell) if map.in_bounds(d.home_cell) else -1)
	# The detached batch starts without private in-progress turns. During
	# replay the kernel plans and retains them across steps as usual.
	file.store_32(0)
	file.store_double(d._think)
	file.store_double(d.sleep_left if d.state == Dinosaur.State.SLEEP else d._timer)
	file.store_double(d.routine.fatigue)
	var cells := PackedInt32Array()
	var times := PackedFloat64Array()
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	cells.resize(Dinosaur.PASS_MOST)
	cells.fill(-1)
	times.resize(cells.size())
	xs.resize(cells.size())
	zs.resize(cells.size())
	var index := 0
	for c: Vector2i in d._passed:
		var entry: Array = d._passed[c]
		if float(entry[0]) <= now or not map.in_bounds(c):
			continue
		cells[index] = map.idx_v(c)
		times[index] = float(entry[0]) - now
		xs[index] = float(entry[1])
		zs[index] = float(entry[2])
		index += 1
	file.store_buffer(cells.to_byte_array())
	file.store_buffer(times.to_byte_array())
	file.store_buffer(xs.to_byte_array())
	file.store_buffer(zs.to_byte_array())
	# Unscaled body dimensions are needed at every future growth event.
	file.store_double(float(d.data["scale"]))
	file.store_double(d.build)
	file.store_double(clampf(d.model._hip * 0.55, 0.45, 2.6))
	file.store_double(Dinosaur.SIDE_MOST)
	file.store_buffer(PackedFloat64Array(DinoModel.BODY[String(d.data["model"])]).to_byte_array())


static func _events(file: FileAccess, words: PackedInt32Array) -> void:
	file.store_32(words.size())
	if not words.is_empty():
		file.store_buffer(words.to_byte_array())


static func _step(file: FileAccess, k: AnimalKernel, ids: Array[int], routes: Array[Array], dt: float, tick: int) -> void:
	# begin_tick snapshots previous poses only for rows with a bound node.
	for id in ids:
		k.dset(id, Animals.D_PX, k.dget(id, Animals.D_X))
		k.dset(id, Animals.D_PY, k.dget(id, Animals.D_Y))
		k.dset(id, Animals.D_PZ, k.dget(id, Animals.D_Z))
		k.dset(id, Animals.D_PHEADING, k.dget(id, Animals.D_HEADING))
	k.begin_tick()
	var needs := k.dino_needs(dt)
	_events(file, needs)
	for i in range(0, needs.size(), 2):
		var id := needs[i]
		if needs[i + 1] == Animals.DE_GREW:
			Animals.dino_of(id)._resize()
		elif needs[i + 1] == Animals.DE_END:
			k.dput(id, Animals.D_FLAGS, Animals.E_DEAD, 1)
			k.dput(id, Animals.D_FLAGS, Animals.E_CARRIED, 0)
			k.dput(id, Animals.D_DFLAGS, Animals.DF_SICK, 0)
			k.dset(id, Animals.D_STATE, Dinosaur.State.DEAD)
			k.dset(id, Animals.D_SPEED, 0)
			k.dset(id, Animals.D_HEALTH, 0)
			routes[id].clear()
	var due := k.dino_due(dt, tick, Vector3.ZERO, Vector3.FORWARD, 0.0, 0)
	file.store_32(due.size())
	if not due.is_empty():
		file.store_buffer(due.to_byte_array())
	for i in range(0, due.size(), 2):
		var id := int(due[i])
		if int(k.dget(id, Animals.D_FLAGS)) & (Animals.E_DEAD | Animals.E_CARRIED) or k.dget(id, Animals.D_STATE) == Dinosaur.State.SLEEP:
			continue
		var route := routes[id]
		if route.is_empty():
			k.dino_stand(id)
		else:
			var first: Vector3 = route[0]
			var second: Vector3 = route[1] if route.size() > 1 else first
			k.dino_go(id, route.size(), first.x, first.z, second.x, second.z, int(k.dget(id, Animals.D_GO)))
	var moved := k.dino_move(dt)
	_events(file, moved)
	for i in range(0, moved.size(), 2):
		var route := routes[moved[i]]
		for j in (moved[i + 1] & Animals.DE_POPS):
			route.pop_front()
		if moved[i + 1] & Animals.DE_BLOCKED:
			route.clear()


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var sim := tree.root.get_node("Sim")
	var game := tree.root.get_node("Game")
	var map: ParkMap = game.map
	var k := Animals.kernel()
	var width := Animals._names(1).size()
	var tuning := _tuning(game)
	var feeders := _feeders(game, map)
	var slots := Animals.dinos.size()
	var rows: Array[PackedFloat64Array] = []
	var routes: Array[Array] = []
	var ids: Array[int] = []
	rows.resize(slots)
	routes.resize(slots)
	var total := 0
	for id in slots:
		var d := Animals.dino_of(id)
		if d == null:
			continue
		if d.row != id:
			return false
		ids.append(id)
		rows[id] = _row(k, id, width)
		routes[id] = d._route.duplicate()
		total += routes[id].size()
	if ids.size() != k.count(1) or Dinosaur.PASS_MOST != 8:
		return false

	var player: Player = game.player
	var on := is_instance_valid(player) and player.exposed()
	var at := player.position if on else Vector3.ZERO
	# The fourth bit marks the hunting and livestock data below.
	var env := int(game.dark()) | int(game.reserve) << 1 | int(on) << 2 | 8
	file.store_buffer("DPDINOS1".to_ascii_buffer())
	file.store_32(width)
	file.store_32(tuning.size())
	file.store_32(slots)
	file.store_32(ids.size())
	file.store_32(total)
	file.store_32(feeders.size())
	file.store_32(TICKS)
	file.store_32(env)
	file.store_double(sim.TICK)
	file.store_double(at.x)
	file.store_double(at.z)
	file.store_buffer(tuning.to_byte_array())
	for f in feeders:
		file.store_32(f.x)
		file.store_32(f.y)
	for id in ids:
		_plan(file, Animals.dino_of(id), map, feeders, sim.now())
		file.store_buffer(rows[id].to_byte_array())
		for p: Vector3 in routes[id]:
			file.store_float(p.x)
			file.store_float(p.z)
	if not Prey.write(file, tree, ids):
		return false

	# Only unbound dinosaurs take part in this run. A hole needs a
	# nonzero owner for dino_remove, released before any node lookup.
	k.clear()
	for field in tuning.size():
		k.set_tune(field, tuning[field])
	k.set_env(int(game.dark()), int(game.reserve), 0.0, int(on), at.x, at.z)
	for id in slots:
		var hole := rows[id].is_empty()
		if k.dino_add(int(hole)) != id:
			return false
		if hole:
			k.dino_remove(id, 1)
		else:
			for field in width:
				k.dset(id, field, rows[id][field])
	for step in range(1, TICKS + 1):
		_step(file, k, ids, routes, sim.TICK, sim.tick + step)
		if step == 1 or step % 15 == 0:
			for id in ids:
				file.store_32(routes[id].size())
				file.store_32(k.dino_turning(id))
				file.store_buffer(_row(k, id, width).to_byte_array())
	print("DINO CAPTURE rows=%d slots=%d points=%d feeder_sides=%d ticks=%d" % [
		ids.size(), slots, total, feeders.size(), TICKS])
	return file.get_error() == OK
