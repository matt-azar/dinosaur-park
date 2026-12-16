extends RefCounted
## Take a private copy of the live guests. Keep the same traffic and routes for
## four game seconds, collecting the events a game would use to make decisions.
## Nothing in this replay sends those decisions to the real visitors.

const TICKS := 60


static func _row(kernel: GuestKernel, id: int) -> PackedFloat64Array:
	var data := PackedFloat64Array()
	data.resize(GuestDraw.ROW)
	for field in GuestDraw.ROW:
		data[field] = kernel.get_f(id, field)
	return data


static func _pairs(file: FileAccess, pairs: PackedInt32Array) -> void:
	file.store_32(pairs.size())
	if not pairs.is_empty():
		file.store_buffer(pairs.to_byte_array())


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var game := tree.root.get_node("Game")
	var map: ParkMap = game.map
	var dt: float = tree.root.get_node("Sim").TICK
	var live := GuestDraw.kernel
	var batch := GuestDraw._make()
	var ids: Array[int] = []
	var slots := GuestDraw.owners.size()
	# Party links and event order refer to the original slot numbers. Reserve
	# them all first, then free any holes so add() cannot reuse them early.
	for id in slots:
		if batch.add() != id:
			return false
	var total := 0
	for id in slots:
		var owner := GuestDraw.guest(id)
		if owner == null:
			batch.remove(id)
			continue
		ids.append(id)
		var route := live.route(id)
		total += route.size()
		# set_route resets CURB_WAIT. Restore the row *after* the route.
		batch.set_route(id, route)
		for field in GuestDraw.ROW:
			batch.set_f(id, field, live.get_f(id, field))
		if batch.get_f(id, GuestDraw.ROUTE_N) != route.size():
			printerr("Guest %d has inconsistent route length" % id)
			return false
	if ids.size() != live.count():
		printerr("Guest ownership changed during capture")
		return false

	# Read the visible fleet into scratch storage, leaving the live park's
	# traffic buffer untouched. This node never enters the scene tree.
	var scratch := ParkSim.new()
	var traffic := scratch._traffic()
	scratch.free()
	var every := clampf(0.25 * game.speed, 0.5, 1.0)
	var guests: int = game.visitors.size()
	# Use the ordinary thought budget throughout, with no gate report.
	var budget := maxi(8, ceili(guests * dt / every) + 2)
	var starts := maxi(3, ceili(guests / 100.0))
	file.store_buffer("DPGUEST1".to_ascii_buffer())
	file.store_32(GuestDraw.ROW)
	file.store_32(slots)
	file.store_32(ids.size())
	file.store_32(total)
	file.store_32(traffic.size() / 5)
	file.store_32(starts)
	file.store_32(budget)
	file.store_32(TICKS)
	file.store_64(map.graph_version)
	file.store_double(dt)
	file.store_double(every)
	file.store_double(ParkSim.PERSONAL_SPACE)
	file.store_double(ParkSim.PUSH_MAX)
	if not traffic.is_empty():
		file.store_buffer(traffic.to_byte_array())

	for id in ids:
		var owner := GuestDraw.guest(id)
		var opening := owner._first_pick and owner._service_party.is_empty()
		batch.set_opening(id, int(opening))
		var route := batch.route(id)
		file.store_32(id)
		file.store_32(int(opening))
		file.store_32(route.size())
		file.store_buffer(_row(batch, id).to_byte_array())
		for p in route:
			file.store_float(p.x)
			file.store_float(p.z)

	for tick in range(1, TICKS + 1):
		_pairs(file, batch.needs(dt, every, budget))
		batch.set_traffic(traffic)
		_pairs(file, batch.step(dt, map.graph_version, starts))
		batch.index(map.n, game.CELL, ParkSim.PERSONAL_SPACE, ParkSim.PUSH_MAX)
		if tick == 1 or tick % 15 == 0:
			for id in ids:
				file.store_32(batch.route(id).size())
				file.store_buffer(_row(batch, id).to_byte_array())
	print("GUEST CAPTURE rows=%d slots=%d points=%d vehicles=%d ticks=%d" % [
		ids.size(), slots, total, traffic.size() / 5, TICKS])
	return file.get_error() == OK
