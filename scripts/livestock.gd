class_name Livestock
extends Node
## Live prey for the meat-eaters (`Game.livestock`). Every Livestock Feeder
## lets a goat out into its exhibit every `RELEASE_DAYS`, as long as a living
## meat-eater is in there and fewer than `PER_FEEDER` of its goats are still
## alive: so one feeder supplies at most `per_day()` goats (`supply()` kg of
## meat) a day and goats never pile up. Goats are not saved: a loaded park's
## feeders start again with their first goat.

const PER_FEEDER := 3
const RELEASE_DAYS := 0.25
const FIRST := 8.0            # game-seconds until a feeder's first goat

var goats: Array[Goat] = []
var _timers := {}             # feeder instance id -> game-seconds to its next goat
var _acc := 0.0
var released := 0         # goats let out since the park was loaded


static func per_day() -> float:
	return 1.0 / RELEASE_DAYS


## Kilograms of meat one feeder can supply a day.
static func supply() -> float:
	return per_day() * Goat.MEAT


static func is_feeder(b: Building) -> bool:
	return b.data.get("kind", "") == "feeder" and b.data.get("diet", "") == "carnivore"


## Livestock Feeders that open into exhibit region `r`.
static func feeders_in(r: int) -> int:
	var n := 0
	for b in Game.buildings:
		if is_feeder(b) and _opens_into(b, r):
			n += 1
	return n


static func _opens_into(b: Building, r: int) -> bool:
	for c in Game.map.access_cells(b, "dino"):
		if Game.map.region_of(c) == r:
			return true
	return false


## Kilograms of goat a day the meat-eaters living in region `r` need
## (a Spinosaurus catches the other half of its food itself).
static func demand(r: int) -> float:
	var kg := 0.0
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore() and not d.loose and d.exhibit_region() == r:
			kg += d.food_per_day() * (0.5 if d.swims() else 1.0)
	return kg


func alive(b: Building) -> int:
	var n := 0
	for g in goats:
		if g.feeder == b and not g.dead:
			n += 1
	return n


## Game-seconds until `b` lets its next goat out; -1 while it holds them back.
func next_release(b: Building) -> float:
	if alive(b) >= PER_FEEDER or _release_cell(b) == ParkMap.NO_CELL:
		return -1.0
	return maxf(0.0, float(_timers.get(b.get_instance_id(), FIRST)))


func _process(delta: float) -> void:
	_acc += Game.sim_dt(delta)
	if _acc < 1.0:
		return
	var step := _acc
	_acc = 0.0
	var seen := {}
	for b in Game.buildings:
		if not is_feeder(b) or b.is_queued_for_deletion():
			continue
		var id := b.get_instance_id()
		seen[id] = true
		var left := float(_timers.get(id, FIRST))
		if alive(b) < PER_FEEDER:
			var c := _release_cell(b)
			if c != ParkMap.NO_CELL:
				left -= step
				if left <= 0.0:
					release(b, c)
					left = RELEASE_DAYS * Game.DAY_LENGTH
		_timers[id] = left
	for id: int in _timers.keys():
		if not seen.has(id):
			_timers.erase(id)
	# A goat whose feeder was bulldozed stays to be hunted; nothing replaces it.


## Where `b` would let a goat out: a cell beside it in an exhibit with a
## living meat-eater. NO_CELL if there is none.
func _release_cell(b: Building) -> Vector2i:
	var map := Game.map
	var wanted := {}
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore() and not d.loose and not d.carried:
			wanted[d.exhibit_region()] = true
	for c in map.access_cells(b, "dino"):
		var r := map.region_of(c)
		if r >= 0 and wanted.has(r) and map.is_exhibit(r):
			return c
	return ParkMap.NO_CELL


func release(b: Building, c: Vector2i) -> Goat:
	var g := Goat.new()
	g.setup(b, c)
	Game.entities.add_child(g)
	goats.append(g)
	released += 1
	return g


## The nearest goat in region `r`: alive (to hunt) or a carcass with meat on it.
func nearest(from: Vector3, r: int, carcass: bool) -> Goat:
	var best: Goat = null
	var best_d := INF
	for g in goats:
		if g.dead != carcass or (carcass and g.meat <= 0.05) or g.is_queued_for_deletion():
			continue
		if Game.map.region_of(g.cell()) != r:
			continue
		var dist := from.distance_squared_to(g.position)
		if dist < best_d:
			best_d = dist
			best = g
	return best
