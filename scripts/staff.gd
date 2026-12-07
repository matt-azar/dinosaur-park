class_name Staff
extends Node
## Keeps every staff building crewed and hands out jobs:
##   Ranger Station: two ranger jeeps. Jobs by priority: requested
##     tranquilizing, escaped carnivores, other escapees, sick animals.
##   Maintenance Workshop: two mechanics' trucks. Jobs by priority: broken
##     fences, broken-down buildings, damaged fences.
##   Cleaning Hut: two cleaners on foot, who find litter themselves.
##   Safari Tour Station: one tour jeep.

const CREW := {"ranger": 2, "maintenance": 2, "tour": 1, "bus_depot": 1}
const CLEANERS_PER_HUT := 2
## Litter: guests use the bins, and the bins cope, as long as there are enough
## cleaners to empty them. A park manages FREE_GUESTS guests with no cleaners at
## all, and every cleaner looks after GUESTS_PER_CLEANER more. Beyond that the
## bins overflow and guests start dropping litter (`litter_pressure` > 0).
const FREE_GUESTS := 30
const GUESTS_PER_CLEANER := 45

var vehicles: Array[Vehicle] = []
## The stops the buses call at, in driving order (nearest next, from the first
## depot). Empty unless there is a depot and at least two usable stops.
var bus_route: Array[Building] = []
var _stop_cells := {}   # stop -> {"walk": Vector2i, "road": Vector2i}
var cleaners: Array[Cleaner] = []
var manual_tranq: Array[Dinosaur] = []
var returned := 0   # escapees brought home, for objectives and tests
## 0 while the cleaners keep up; rises to 1 as guests outnumber what they can
## handle by half again. Scales how much litter guests drop.
var litter_pressure := 0.0

var _tick := 0.0


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.5
		_sync()
		var capacity := cleaning_capacity()
		litter_pressure = clampf((Game.visitors.size() - capacity) / (capacity * 0.5), 0.0, 1.0)
		_assign("ranger", _ranger_jobs())
		_assign("maintenance", _maintenance_jobs())


func count(kind: String) -> int:
	var n := 0
	for v in vehicles:
		if v.kind == kind:
			n += 1
	return n


## How many guests the park's cleaners can keep the paths clean for.
func cleaning_capacity() -> int:
	return FREE_GUESTS + GUESTS_PER_CLEANER * cleaners.size()


func ranger_count() -> int:
	return count("ranger")


func request_tranq(d: Dinosaur) -> void:
	if ranger_count() == 0:
		Game.post("You need a Ranger Station to tranquilize dinosaurs.", "warn")
		return
	if not manual_tranq.has(d):
		manual_tranq.append(d)
		Game.post("A ranger has been sent to tranquilize %s." % d.display_name)


## Tiles other cleaners are already heading for.
func cleaner_targets(except: Cleaner) -> Dictionary:
	var out := {}
	for c in cleaners:
		if c != except and c.target != ParkMap.NO_CELL:
			out[c.target] = true
	return out


## Matches crews to buildings as they are built and demolished.
func _sync() -> void:
	_update_buses()
	for i in range(vehicles.size() - 1, -1, -1):
		var v := vehicles[i]
		if not is_instance_valid(v.home) or not Game.buildings.has(v.home):
			v.dismiss()
			if Game.selected == v:
				Game.select(null)
			v.queue_free()
			vehicles.remove_at(i)
	for i in range(cleaners.size() - 1, -1, -1):
		var c := cleaners[i]
		if not is_instance_valid(c.home) or not Game.buildings.has(c.home):
			if Game.selected == c:
				Game.select(null)
			c.queue_free()
			cleaners.remove_at(i)
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		if kind == "cleaning":
			var have := 0
			for c in cleaners:
				if c.home == b:
					have += 1
			for k in range(have, CLEANERS_PER_HUT):
				var c := Cleaner.new()
				c.setup(b)
				Game.entities.add_child(c)
				cleaners.append(c)
			continue
		var want: int = CREW.get(kind, 0)
		if want == 0:
			continue
		var have := 0
		for v in vehicles:
			if v.home == b:
				have += 1
		for k in range(have, want):
			var v := Vehicle.new()
			v.setup("bus" if kind == "bus_depot" else kind, b)
			Game.entities.add_child(v)
			vehicles.append(v)


## Where guests wait for the bus at a stop (a path cell beside it).
func stop_walk_cell(b: Building) -> Vector2i:
	return _stop_cells[b]["walk"] if _stop_cells.has(b) else ParkMap.NO_CELL


## Where the bus pulls in at a stop (a road cell beside it).
func stop_road_cell(b: Building) -> Vector2i:
	return _stop_cells[b]["road"] if _stop_cells.has(b) else ParkMap.NO_CELL


## Recomputes the bus route and tells the map which pavements it links.
func _update_buses() -> void:
	var map := Game.map
	var depot: Building = null
	var stops: Array[Building] = []
	_stop_cells.clear()
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		if kind == "bus_depot" and depot == null:
			depot = b
		elif kind == "bus_stop":
			var walk := map.access_cells(b, "visitor")
			var road := map.access_cells(b, "road")
			if not walk.is_empty() and not road.is_empty():
				_stop_cells[b] = {"walk": walk[0], "road": road[0]}
				stops.append(b)
	var route: Array[Building] = []
	if depot != null and stops.size() >= 2:
		var at := Vector2(depot.origin)
		while not stops.is_empty():
			var best := 0
			for k in stops.size():
				if Vector2(stops[k].origin).distance_squared_to(at) < Vector2(stops[best].origin).distance_squared_to(at):
					best = k
			at = Vector2(stops[best].origin)
			route.append(stops[best])
			stops.remove_at(best)
	bus_route = route
	var links := PackedInt32Array()
	for b in route:
		links.append(map.idx_v(stop_walk_cell(b)))
	map.set_bus_links(links)


func _ranger_jobs() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	for i in range(manual_tranq.size() - 1, -1, -1):
		var d := manual_tranq[i]
		if not is_instance_valid(d) or d.dead or d.state == Dinosaur.State.SLEEP:
			manual_tranq.remove_at(i)
		else:
			jobs.append({"type": "tranq", "target": d, "manual": true})
	var later: Array[Dictionary] = []
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.loose:
			continue
		if d.state == Dinosaur.State.SLEEP and d.home_cell == ParkMap.NO_CELL:
			continue
		var j := {"type": "tranq", "target": d}
		if d.is_carnivore():
			jobs.append(j)
		else:
			later.append(j)
	jobs.append_array(later)
	for d in Game.dinosaurs:
		if d.sick and not d.dead and not d.carried:
			jobs.append({"type": "treat", "target": d})
	return jobs


func _maintenance_jobs() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	var map := Game.map
	for e: Vector3i in map.broken:
		jobs.append({"type": "repair", "target": e})
	for b in Game.buildings:
		if b.broken:
			jobs.append({"type": "fix", "target": b})
	for e: Vector3i in map.damaged:
		jobs.append({"type": "repair", "target": e})
	return jobs


func _assign(kind: String, jobs: Array[Dictionary]) -> void:
	var idle: Array[Vehicle] = []
	var claimed := {}
	for v in vehicles:
		if v.kind != kind:
			continue
		if v.has_job():
			claimed[v.job["target"]] = true
		else:
			idle.append(v)
	if idle.is_empty():
		return
	var map := Game.map
	for j in jobs:
		if idle.is_empty():
			break
		var target: Variant = j["target"]
		if claimed.has(target):
			continue
		var where: Vector3
		if target is Vector3i:
			where = map.edge_midpoint(target)
		elif target is Building:
			where = (target as Building).center()
		else:
			where = (target as Dinosaur).position
		var best := 0
		for k in idle.size():
			if idle[k].position.distance_squared_to(where) < idle[best].position.distance_squared_to(where):
				best = k
		idle[best].assign(j)
		idle.remove_at(best)
		claimed[target] = true
		if j.has("manual"):
			manual_tranq.erase(target)
