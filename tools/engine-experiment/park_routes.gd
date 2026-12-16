extends RefCounted
## Reference routes for the standalone park. Ask the live kernel without
## editing the map or consuming the park's random number streams.

enum Kind { DINOSAUR, VEHICLE, BUS }


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var game := tree.root.get_node("Game")
	var map: Node = game.map
	var kernel: Object = game.terrain._kernel
	map.ensure_regions()
	var land: PackedInt32Array = map.region_cells.get(map.region_largest, PackedInt32Array())
	if land.size() < 2:
		printerr("No open ground for route probes")
		return false

	# Reuse the same endpoints for each mode and weight. Include staying
	# put, an unreachable cell, driving beside a building and crossing regions.
	var start := land[0]
	var pairs: Array[Vector2i] = [Vector2i(start, start)]
	for id in map.n * map.n:
		if not map.is_drivable(map.cell_of(id)):
			pairs.append(Vector2i(start, id))
			break
	var weight := int(map.OFFROAD_WEIGHT)
	for id in land:
		if id != start and map.wheel_weight(id) > weight:
			pairs.append(Vector2i(start, id))
			break
	for region: int in map.region_cells:
		if region != map.region_largest:
			pairs.append(Vector2i(start, map.region_cells[region][0]))
			break

	var rng := RandomNumberGenerator.new()
	rng.seed = 884733
	for i in 32:
		var a := land[rng.randi_range(0, land.size() - 1)]
		var b := land[rng.randi_range(0, land.size() - 1)]
		pairs.append(Vector2i(a, b))

	var queries: Array[Vector2i] = [
		Vector2i(Kind.DINOSAUR, 1), Vector2i(Kind.VEHICLE, 1),
		Vector2i(Kind.VEHICLE, weight), Vector2i(Kind.BUS, weight),
		Vector2i(Kind.VEHICLE, 1000), Vector2i(Kind.BUS, 1000),
	]
	var total := pairs.size() * queries.size()
	file.store_32(total)
	var found := 0
	var unreachable := 0
	for query in queries:
		var moved := 0
		for pair in pairs:
			var path: PackedInt64Array
			match query.x:
				Kind.DINOSAUR: path = kernel.dino_path(pair.x, pair.y)
				Kind.VEHICLE: path = kernel.vehicle_path(pair.x, pair.y, query.y)
				Kind.BUS: path = kernel.bus_path(pair.x, pair.y, query.y)
			file.store_32(query.x)
			file.store_32(pair.x)
			file.store_32(pair.y)
			file.store_32(query.y)
			file.store_32(kernel.route_expanded())
			file.store_32(path.size())
			file.store_double(kernel.route_cost(path, int(query.x != Kind.DINOSAUR), query.y))
			for cell in path:
				file.store_32(cell)
			if path.size() > 1:
				moved += 1
			elif path.is_empty():
				unreachable += 1
		if moved == 0:
			printerr("No route with movement for kind %d at weight %d" % [query.x, query.y])
			return false
		found += moved
	print("ROUTE CAPTURE queries=%d moved=%d unreachable=%d" % [total, found, unreachable])
	return file.get_error() == OK
