extends RefCounted
## Write the inputs of ParkMap._push_all and regions_stale after the park settles.
## engine/world.zig reads this section. All scalars and packed arrays are little endian.


static func _entrance(map: Node, c: Vector2i) -> int:
	return map.idx_v(c) if map.in_bounds(c) else -1


static func _edge(e: Vector3i) -> int:
	return e.x | e.y << 12 | e.z << 24


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var game := tree.root.get_node("Game")
	var terrain: Node = game.terrain
	var map: Node = game.map
	var n: int = terrain.n
	var cell: float = terrain.cell
	if n < 1 or n > 1024 or map.n != n or map.drift() != "":
		printerr("Cannot capture inconsistent ground")
		return false
	if not is_finite(cell) or cell < 0.01 or cell > 32.0 or n * cell > 4096.0:
		printerr("Map cell size or extent outside engine limits")
		return false
	var cells := n * n
	var edges := n * (n + 1)
	var grass: RefCounted = game.staff.grounds
	var cuts: PackedFloat32Array = grass.cut_at
	var planes: Array[PackedByteArray] = [map.water, map.path, map.road, map.track, map.track_mid,
			map.bridge, map.tree, map.bollard, map.built]
	var hand := PackedInt64Array()
	var opened := PackedInt64Array()
	for e: Vector3i in map.hand_gates:
		hand.append(_edge(e))
	var gates: Node = load("res://scripts/world/gates.gd").current
	if is_instance_valid(gates):
		for e: Vector3i in map.gate_edges():
			if gates.is_open(e):
				opened.append(_edge(e))
	hand.sort()
	opened.sort()
	var links: PackedInt32Array = map.bus_links
	if cuts.size() != grass.n * grass.n or links.size() > cells or hand.size() > 2 * edges or opened.size() > 2 * edges:
		return false

	# Cover the whole island, plus rare cell types a regular stride can miss.
	var probes := {}
	for i in 65:
		probes[i * (cells - 1) / 64] = true
	for plane in planes:
		probes[plane.find(1)] = true
	for b in range(2, 16):
		probes[map.bridge.find(b)] = true
	probes[map.tree.find(2)] = true
	probes[map.built.find(2)] = true
	probes.erase(-1)

	var start := file.get_position()
	file.store_32(n)
	file.store_32(_entrance(map, map.entrance_cell))
	file.store_32(_entrance(map, map.entrance2_cell))
	file.store_32(links.size())
	file.store_32(hand.size())
	file.store_32(opened.size())
	file.store_double(cell)
	file.store_double(game.WATER_LEVEL)
	file.store_32(probes.size())
	file.store_32(grass.BLOCK)
	file.store_double(grass.GROW_DAYS)
	file.store_double(grass.UNTIDY_FROM)
	file.store_double(grass.UNTIDY_FULL)
	file.store_buffer(terrain.heights.to_byte_array())
	for plane in planes:
		file.store_buffer(plane)
	file.store_buffer(map.deck.to_byte_array())
	file.store_buffer(map.litter.to_byte_array())
	file.store_buffer(cuts.to_byte_array())
	file.store_buffer(map.fence_h.to_byte_array())
	file.store_buffer(map.fence_v.to_byte_array())
	file.store_buffer(map.fence_kind_h)
	file.store_buffer(map.fence_kind_v)
	file.store_buffer(hand.to_byte_array())
	file.store_buffer(opened.to_byte_array())
	file.store_buffer(links.to_byte_array())
	for i: int in probes:
		var c: Vector2i = map.cell_of(i)
		# Sample the slope along either orientation of a deck.
		var x: float = (c.x + 0.25) * cell
		var z: float = (c.y + 0.75) * cell
		file.store_32(i)
		file.store_32(map.region_of(c))
		file.store_double(map.ground_y(x, z))
		file.store_double(map.road_y(x, z))
	var size := 72 + 4 * (n + 1) * (n + 1) + 17 * cells + 4 * cuts.size() + 10 * edges
	size += 8 * (hand.size() + opened.size()) + 4 * links.size() + 24 * probes.size()
	if file.get_error() != OK or file.get_position() - start != size:
		printerr("Incomplete map section")
		return false
	print("MAP cells=%d hand_gates=%d open_gates=%d bus_links=%d probes=%d" % [
			n, hand.size(), opened.size(), links.size(), probes.size()])
	return true
