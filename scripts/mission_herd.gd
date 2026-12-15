class_name MissionHerd
extends RefCounted
## Fixed head counts on the player's land. Stocking the whole reserve would
## also add grazers and could leave a mission target on a separate island.

const CLEAR_CELLS := 24  # 48 meters from the start
const GAP_CELLS := 4     # between animals


static func populate(spawn: Vector2i, counts: Dictionary, rng: RandomNumberGenerator, hunger: float) -> void:
	var map := Game.map
	var region := map.region_of(spawn)
	var land: PackedInt32Array = map.region_cells[region]
	var shore := map.drink_shore(region)
	var taken: Array[Vector2i] = []
	for species: String in counts:
		var prefers_shore := bool(Game.SPECIES[species].get("shore", false))
		for i in int(counts[species]):
			var cell := ParkMap.NO_CELL
			if prefers_shore:
				cell = _spot(shore, spawn, taken, rng)
			if cell == ParkMap.NO_CELL:
				cell = _spot(land, spawn, taken, rng)
			assert(cell != ParkMap.NO_CELL, "Mission herd has no room for " + species)
			taken.append(cell)
			var d := Game.wildlife.release(species, cell)
			# In the pig mission, nearby prey interests the hunters from the start.
			d.hunger = maxf(d.hunger, hunger)


## A seeded starting index and at most one pass through the candidate list.
## A crowded bank can run out of spots, in which case use open land.
static func _spot(cells: PackedInt32Array, spawn: Vector2i, taken: Array[Vector2i], rng: RandomNumberGenerator) -> Vector2i:
	if cells.is_empty():
		return ParkMap.NO_CELL
	var start := rng.randi_range(0, cells.size() - 1)
	var n := Game.map.n
	for offset in cells.size():
		var idx := cells[(start + offset) % cells.size()]
		var cell := Vector2i(idx % n, idx / n)
		if cell.distance_squared_to(spawn) < CLEAR_CELLS * CLEAR_CELLS or not Game.map.is_walkable(cell):
			continue
		var clear := true
		for other in taken:
			if cell.distance_squared_to(other) < GAP_CELLS * GAP_CELLS:
				clear = false
				break
		if clear:
			return cell
	return ParkMap.NO_CELL


static func remaining() -> int:
	var count := 0
	for d in Dinosaur.hunters():
		if not d.dead:
			count += 1
	return count
