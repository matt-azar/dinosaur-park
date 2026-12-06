class_name Staff
extends Node
## Keeps each Ranger Station supplied with two ranger jeeps and each Safari
## Tour Station with one tour jeep, and hands out ranger jobs by priority:
## requested tranquilizing, escaped carnivores, broken fences, other escapees,
## sick animals, then damaged fences.

const RANGERS_PER_STATION := 2

var vehicles: Array[Vehicle] = []
var manual_tranq: Array[Dinosaur] = []
var returned := 0   # escapees brought home, for objectives and tests

var _tick := 0.0


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.5
		_sync()
		_assign()


func ranger_count() -> int:
	var n := 0
	for v in vehicles:
		if v.kind == "ranger":
			n += 1
	return n


func request_tranq(d: Dinosaur) -> void:
	if ranger_count() == 0:
		Game.post("You need a Ranger Station to tranquilize dinosaurs.", "warn")
		return
	if not manual_tranq.has(d):
		manual_tranq.append(d)
		Game.post("A ranger has been sent to tranquilize %s." % d.display_name)


## Matches jeeps to stations as stations are built and demolished.
func _sync() -> void:
	for i in range(vehicles.size() - 1, -1, -1):
		var v := vehicles[i]
		if not is_instance_valid(v.home) or not Game.buildings.has(v.home):
			v.dismiss()
			v.queue_free()
			vehicles.remove_at(i)
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		var want := RANGERS_PER_STATION if kind == "ranger" else (1 if kind == "tour" else 0)
		if want == 0:
			continue
		var have := 0
		for v in vehicles:
			if v.home == b:
				have += 1
		for k in range(have, want):
			var v := Vehicle.new()
			v.setup("ranger" if kind == "ranger" else "tour", b)
			Game.entities.add_child(v)
			vehicles.append(v)


func _assign() -> void:
	var idle: Array[Vehicle] = []
	var claimed := {}
	for v in vehicles:
		if v.kind != "ranger":
			continue
		if v.has_job():
			claimed[v.job["target"]] = true
		else:
			idle.append(v)
	if idle.is_empty():
		return
	var map := Game.map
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
	for e: Vector3i in map.broken:
		jobs.append({"type": "repair", "target": e})
	jobs.append_array(later)
	for d in Game.dinosaurs:
		if d.sick and not d.dead and not d.carried:
			jobs.append({"type": "treat", "target": d})
	for e: Vector3i in map.damaged:
		jobs.append({"type": "repair", "target": e})
	for j in jobs:
		if idle.is_empty():
			break
		var target: Variant = j["target"]
		if claimed.has(target):
			continue
		var where: Vector3 = map.edge_midpoint(target) if target is Vector3i else (target as Dinosaur).position
		var best := 0
		for k in idle.size():
			if idle[k].position.distance_squared_to(where) < idle[best].position.distance_squared_to(where):
				best = k
		idle[best].assign(j)
		idle.remove_at(best)
		claimed[target] = true
		if j.has("manual"):
			manual_tranq.erase(target)
