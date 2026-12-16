extends RefCounted
## The autonomous herd's food supply. Read this before park_dinos.gd
## clears the global kernel for its separate movement check.


static func _kind(file: FileAccess, kind: String, fields: PackedStringArray) -> void:
	var data: Dictionary = Stock.KINDS[kind]
	for field in fields:
		file.store_double(float(data.get(field.to_lower(), 0.0)))
	file.store_double(float(data["meat"]))
	file.store_double(float(data["hp"]))
	file.store_double(float(data["life"][0]))
	file.store_double(float(data["life"][1]))


static func _feeder(file: FileAccess, b: Building, stock: Livestock, map: ParkMap) -> void:
	var c := stock._release_cell(b)
	var limits := stock.limits(b, c)
	file.store_32(map.idx_v(c) if map.in_bounds(c) else -1)
	file.store_32(limits.x)
	file.store_32(limits.y)
	file.store_32(int(b.feeder_on) | int(stock.paused(b)) << 1)
	file.store_double(float(stock._timers.get(b.get_instance_id(), Livestock.FIRST)))


static func write(file: FileAccess, tree: SceneTree, ids: Array[int]) -> bool:
	var game := tree.root.get_node("Game")
	var sim := tree.root.get_node("Sim")
	var stock: Livestock = game.livestock
	var k := Animals.kernel()
	for id in ids:
		var d := Animals.dino_of(id)
		# Adult values. Growth is applied when taking a bite or weighing a carcass.
		file.store_double(float(d.data["food"]) * d.build * d.build)
		file.store_double(float(d.data["mass"]) * d.build * d.build * d.build)
		file.store_double(float(d.data["attack"]))
		file.store_double(d.meat)
		file.store_double(d._dead_time)

	var feeders: Array[Building] = []
	for b: Building in game.buildings:
		if Livestock.is_feeder(b) and not b.is_queued_for_deletion():
			feeders.append(b)
	var width := Animals._names(0).size()
	var fields := Animals._names(8)
	# The game exposes grazed patches as current shares, as for its own
	# saves. Future grazing keeps exact timestamps in the standalone world.
	var eaten := k.pasture_eaten()
	var side := k.pasture_side()
	var patches := floori(eaten.size() / 3.0)
	file.store_buffer("LIV1".to_ascii_buffer())
	file.store_32(width)
	file.store_32(Animals.stock.size())
	file.store_32(k.count(0))
	file.store_32(fields.size())
	file.store_32(feeders.size())
	file.store_32(patches)
	file.store_32(stock._counter)
	file.store_64(sim.tick)
	file.store_double(stock._acc)
	file.store_double(stock.grass_clock)
	_kind(file, "goat", fields)
	_kind(file, "pig", fields)
	for b in feeders:
		_feeder(file, b, stock, game.map)
	for i in range(0, eaten.size(), 3):
		file.store_32(int(eaten[i]) + side * int(eaten[i + 1]))
		file.store_float(eaten[i + 2])
		file.store_double(stock.grass_clock)
	var count := 0
	for id in Animals.stock.size():
		var a := Animals.stock_of(id)
		if a == null:
			continue
		if a.row != id:
			return false
		file.store_32(id)
		# The kernel exposes the current goal but keeps its waypoints private.
		file.store_32(0)
		file.store_double(a.meat)
		file.store_double(a._dead_time)
		for field in width:
			file.store_double(k.sget(id, field))
		count += 1
	print("LIVESTOCK CAPTURE rows=%d slots=%d feeders=%d grazed=%d" % [
		count, Animals.stock.size(), feeders.size(), patches])
	return count == k.count(0) and file.get_error() == OK
