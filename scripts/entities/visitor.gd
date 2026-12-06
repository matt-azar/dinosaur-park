class_name Visitor
extends Node3D
## A park guest. Walks the path network, watches dinosaurs (which builds
## excitement), buys food and souvenirs, uses restrooms, rides the safari
## tour, and eventually leaves. Happiness is the sum of named parts
## (dinosaurs, amenities, value, safety, weather, crowding), and each guest
## collects "thoughts" explaining them; both feed the park's rating and the
## Guest Feedback panel. Drawn by VisitorRenderer, not by a mesh of its own.

enum S { WALK, PAUSE, USE, LEAVE, FLEE, QUEUE, RIDE }
const STATE_NAMES: Array[String] = ["Walking", "Watching", "Using a building", "Leaving", "Fleeing!", "Queueing for the tour", "On the safari tour"]
const WALK_SPEED := 1.4
const RUN_SPEED := 3.8
const VIEW_RANGE := 40.0

var state := S.PAUSE
var display_name := ""
var variant := 0
var hidden := false      # riding a vehicle
var bob := 0.0           # walking bounce, read by the renderer
var happiness := 0.6
var parts := {}          # part name -> contribution to happiness
var thoughts := {}       # thought key -> true
var excitement := 0.0
var hunger := 0.0
var bladder := 0.0
var cash := 0
var amenity := 0.0
var fear := 0.0
var time_in_park := 0.0
var max_time := 0.0
var dead := false
var rode_tour := false

var _route: Array[Vector3] = []
var _route_version := -1
var _goal_cell := ParkMap.NO_CELL
var _goal_building: Building = null
var _wait := 0.0
var _tick := 0.0
var _offset := Vector3.ZERO
var _phase := 0.0
var _seen := {}          # species -> seconds spent watching
var _soaked := 0.0
var _no_food := false
var _no_restroom := false
var _saw_dead := false
var _saw_sick := false
var _bought_souvenir := false

static var _meshes: Array[ArrayMesh] = []


func setup(start: Vector2i, number: int) -> void:
	display_name = "Guest %d" % number
	variant = randi() % meshes().size()
	hunger = randf() * 0.35
	bladder = randf() * 0.3
	cash = randi_range(40, 200)
	max_time = randf_range(0.5, 1.1) * Game.DAY_LENGTH
	_offset = Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6))
	_tick = randf() * 0.5
	position = Game.map.cell_center(start) + _offset
	_wait = randf_range(0.2, 1.0)


func state_name() -> String:
	return STATE_NAMES[state]


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0 or dead:
		return
	time_in_park += dt
	hunger = minf(1.0, hunger + dt / 220.0)
	bladder = minf(1.0, bladder + dt / 200.0)
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.5
		_think(0.5)
		if dead:
			return
	match state:
		S.PAUSE, S.USE:
			_wait -= dt
			if _wait <= 0.0:
				_finish_wait()
		S.QUEUE:
			_wait -= dt
			if _wait <= 0.0 or not is_instance_valid(_goal_building):
				_leave_queue()
				thoughts["queue"] = true
				state = S.WALK
				_choose_destination()
		S.RIDE:
			pass
		_:
			_move(dt)
	if state == S.WALK or state == S.LEAVE or state == S.FLEE:
		_phase += dt * (16.0 if state == S.FLEE else 9.0)
		bob = absf(sin(_phase)) * 0.07
	else:
		bob = 0.0


# --- Thinking ----------------------------------------------------------------

func _think(tdt: float) -> void:
	var map := Game.map
	var storming := Game.events != null and Game.events.storm > 0.5
	if state != S.FLEE and state != S.RIDE:
		var threat := _nearest_loose_carnivore(28.0)
		if threat != null:
			fear = 1.0
			thoughts["escape"] = true
			_leave_queue()
			state = S.FLEE
			_goal_building = null
			if not _route_to_cell(map.entrance_cell):
				_exit_park()
				return
	if state != S.FLEE:
		var gain := 0.0
		for d in Game.dinosaurs:
			var dist := position.distance_to(d.position)
			if dist > VIEW_RANGE:
				continue
			if d.dead:
				if dist < 25.0 and not _saw_dead:
					_saw_dead = true
					thoughts["dead_dino"] = true
				continue
			if d.sick and dist < 25.0 and not _saw_sick:
				_saw_sick = true
				thoughts["sick_dino"] = true
			var g := d.wow() * (1.0 - dist / VIEW_RANGE)
			gain += g
			if g > 0.25:
				var seen := float(_seen.get(d.species, 0.0)) + tdt
				_seen[d.species] = seen
				if seen > 5.0:
					thoughts["saw:" + d.species] = true
		if gain > 0.0:
			var bonus := 2.0 if state == S.RIDE else map.viewing_bonus(map.world_to_cell(position))
			if bonus > 1.0 and state != S.RIDE:
				thoughts["platform"] = true
			excitement = minf(1.2, excitement + gain * 0.012 * bonus * tdt * (1.0 - excitement / 1.2))
	if storming and state != S.RIDE and not _sheltered():
		_soaked += tdt
		if _soaked > 15.0:
			thoughts["storm"] = true
	if hunger > 0.78 and _no_food:
		thoughts["no_food"] = true
	if bladder > 0.78 and _no_restroom:
		thoughts["no_restroom"] = true
	_update_happiness()
	if state == S.WALK or state == S.PAUSE:
		if time_in_park > max_time or (happiness < 0.15 and time_in_park > 60.0):
			_leave()


func _update_happiness() -> void:
	var e := minf(excitement, 1.0)
	parts["Dinosaurs"] = 0.55 * e
	parts["Amenities"] = amenity - maxf(0.0, hunger - 0.7) * 0.8 - maxf(0.0, bladder - 0.7) * 0.8
	var value := 0.0
	if time_in_park > 45.0:
		var worth := 20.0 + 70.0 * e + (12.0 if rode_tour else 0.0)
		value = clampf((worth - Game.entrance_fee) / 120.0, -0.25, 0.1)
		if value <= -0.08:
			thoughts["expensive"] = true
			thoughts.erase("value")
		elif value >= 0.08 and e > 0.5:
			thoughts["value"] = true
			thoughts.erase("expensive")
	parts["Value"] = value
	parts["Safety"] = -fear * 0.8 - (0.1 if _saw_dead else 0.0) - (0.04 if _saw_sick else 0.0)
	parts["Weather"] = -0.15 * minf(1.0, _soaked / 15.0)
	var crowd := -clampf((Game.crowding - 1.5) * 0.1, 0.0, 0.12)
	if crowd < -0.05:
		thoughts["crowded"] = true
	parts["Crowding"] = crowd
	var total := Game.BASE_HAPPINESS
	for k: String in parts:
		total += float(parts[k])
	happiness = clampf(total, 0.0, 1.0)


func _sheltered() -> bool:
	for b in Game.buildings:
		if b.data.get("kind", "") == "shelter" and position.distance_to(b.center()) < 22.0:
			return true
	return false


func _nearest_loose_carnivore(radius: float) -> Dinosaur:
	for d in Game.dinosaurs:
		if not d.dead and d.loose and d.is_carnivore() and d.state != Dinosaur.State.SLEEP and not d.carried and position.distance_to(d.position) < radius:
			return d
	return null


# --- Choosing what to do -----------------------------------------------------

func _finish_wait() -> void:
	if state == S.USE and _goal_building != null and is_instance_valid(_goal_building):
		var b := _goal_building
		var price: int = b.data.get("price", 0)
		match b.data.get("serves", ""):
			"hunger":
				if cash >= price:
					cash -= price
					Game.earn(price, "Shops")
					hunger = 0.0
					amenity = minf(0.15, amenity + 0.05)
					thoughts["food"] = true
					thoughts.erase("no_food")
			"bladder":
				bladder = 0.0
				amenity = minf(0.15, amenity + 0.04)
				thoughts.erase("no_restroom")
			"souvenir":
				if cash >= price:
					cash -= price
					Game.earn(price, "Shops")
					_bought_souvenir = true
					amenity = minf(0.15, amenity + 0.04)
					thoughts["souvenir"] = true
		b.customers += 1
	_goal_building = null
	state = S.WALK
	_choose_destination()


func _choose_destination() -> void:
	var map := Game.map
	if hunger > 0.6 and cash >= 12:
		if _go_to_building("serves", "hunger"):
			return
		_no_food = true
	if bladder > 0.6:
		if _go_to_building("serves", "bladder"):
			return
		_no_restroom = true
	if Game.events != null and Game.events.storm > 0.5 and not _sheltered() and _go_to_building("kind", "shelter"):
		return
	if not _bought_souvenir and excitement > 0.45 and cash >= 20 and randf() < 0.5 and _go_to_building("serves", "souvenir"):
		return
	if not rode_tour and cash >= Game.TOUR_FEE and randf() < 0.35 and _go_to_building("kind", "tour"):
		return
	var ids := map.visitor_graph.get_point_ids()
	if ids.is_empty():
		_exit_park()
		return
	# Look at a few random spots and favour the one with the most dinosaurs in view.
	var best := -1
	var best_score := -1.0
	for k in 4:
		var id := int(ids[randi() % ids.size()])
		var p := map.cell_center(map.cell_of(id))
		var score := randf() * 0.5
		for d in Game.dinosaurs:
			if not d.dead and p.distance_to(d.position) < 30.0:
				score += 1.0
		if score > best_score:
			best_score = score
			best = id
	if not _route_to_cell(map.cell_of(best)):
		state = S.PAUSE
		_wait = 2.0


## Heads for the nearest building whose data[field] == value. False if none is reachable.
func _go_to_building(field: String, value: String) -> bool:
	var map := Game.map
	var best: Building = null
	var best_cell := Vector2i.ZERO
	var best_d := INF
	for b in Game.buildings:
		if b.data.get(field, "") != value:
			continue
		if value == "tour" and not b.tour_open:
			continue
		for c in map.access_cells(b, "visitor"):
			var d := position.distance_squared_to(map.cell_center(c))
			if d < best_d:
				best_d = d
				best = b
				best_cell = c
	if best == null or not _route_to_cell(best_cell):
		return false
	_goal_building = best
	return true


func _route_to_cell(c: Vector2i) -> bool:
	var map := Game.map
	var g := map.visitor_graph
	var my := map.world_to_cell(position)
	var from_id := map.idx_v(my) if map.in_bounds(my) else -1
	var prefix: Array[Vector3] = []
	if from_id < 0 or not g.has_point(from_id):
		if g.get_point_count() == 0:
			return false
		from_id = g.get_closest_point(Vector2(my))
		prefix.append(map.cell_center(map.cell_of(from_id)) + _offset)
	if not map.in_bounds(c):
		return false
	var to_id := map.idx_v(c)
	if not g.has_point(to_id):
		return false
	var ids := g.get_id_path(from_id, to_id)
	if ids.is_empty():
		return false
	_route = prefix
	for id in ids:
		_route.append(map.cell_center(map.cell_of(int(id))) + _offset)
	_route_version = map.graph_version
	_goal_cell = c
	return true


func _move(dt: float) -> void:
	var map := Game.map
	if _route_version != map.graph_version and not _route.is_empty():
		if not _route_to_cell(_goal_cell):
			_route.clear()
			if state == S.LEAVE or state == S.FLEE:
				_exit_park()
				return
			_goal_building = null
	if _route.is_empty():
		_arrive()
		return
	var tgt := _route[0]
	var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
	var dist := to.length()
	var step := (RUN_SPEED if state == S.FLEE else WALK_SPEED) * dt
	if dist <= step:
		position.x = tgt.x
		position.z = tgt.z
		_route.pop_front()
	else:
		position += to / dist * step
		rotation.y = atan2(to.x, to.z)
	position.y = Game.terrain.height_at(position.x, position.z)


func _arrive() -> void:
	match state:
		S.LEAVE, S.FLEE:
			_exit_park()
		_:
			if _goal_building != null and is_instance_valid(_goal_building):
				match _goal_building.data.get("kind", ""):
					"tour":
						state = S.QUEUE
						_wait = 80.0
						_goal_building.queue.append(self)
					"shelter":
						state = S.PAUSE
						_wait = 10.0
						_goal_building = null
					_:
						state = S.USE
						_wait = 4.0
			else:
				_goal_building = null
				state = S.PAUSE
				_wait = randf_range(3.0, 9.0)


func _leave_queue() -> void:
	if state == S.QUEUE and is_instance_valid(_goal_building):
		_goal_building.queue.erase(self)
	if state == S.QUEUE:
		_goal_building = null


# --- Safari tour -------------------------------------------------------------

func board_tour() -> void:
	state = S.RIDE
	hidden = true
	_goal_building = null
	cash -= Game.TOUR_FEE
	Game.earn(Game.TOUR_FEE, "Tours")


func finish_tour(drop: Vector2i) -> void:
	hidden = false
	rode_tour = true
	thoughts["tour"] = true
	amenity = minf(0.2, amenity + 0.05)
	position = Game.map.cell_center(drop) + _offset
	state = S.WALK
	_choose_destination()


# --- Leaving -----------------------------------------------------------------

func _leave() -> void:
	state = S.LEAVE
	_goal_building = null
	if not _route_to_cell(Game.map.entrance_cell):
		_exit_park()


func _exit_park() -> void:
	if dead:
		return
	dead = true
	if fear <= 0.0 and excitement < 0.25:
		thoughts["few_dinos"] = true
	_update_happiness()
	Game.visitor_left(self)
	queue_free()


func take_damage(_amount: float, _attacker: Node) -> void:
	if dead:
		return
	dead = true
	_leave_queue()
	Game.visitor_killed(self)
	queue_free()


# --- Meshes ------------------------------------------------------------------

static func meshes() -> Array[ArrayMesh]:
	if not _meshes.is_empty():
		return _meshes
	var shirts: Array[Color] = [
		Color(0.85, 0.2, 0.2), Color(0.2, 0.4, 0.85), Color(0.95, 0.8, 0.2), Color(0.25, 0.65, 0.3),
		Color(0.95, 0.95, 0.92), Color(0.55, 0.3, 0.7), Color(0.95, 0.5, 0.15), Color(0.2, 0.65, 0.65),
	]
	var skins: Array[Color] = [Color(0.95, 0.8, 0.65), Color(0.75, 0.55, 0.4), Color(0.45, 0.3, 0.2)]
	var pants: Array[Color] = [Color(0.2, 0.22, 0.3), Color(0.6, 0.55, 0.4), Color(0.3, 0.3, 0.3)]
	for i in shirts.size():
		var mb := MeshBuilder.new()
		var shirt := shirts[i]
		var skin := skins[i % skins.size()]
		var pant := pants[(i / 2) % pants.size()]
		for sx: float in [-1.0, 1.0]:
			mb.add_box(Transform3D(Basis(), Vector3(sx * 0.11, 0.42, 0)), Vector3(0.17, 0.84, 0.2), pant)
			mb.add_box(Transform3D(Basis(), Vector3(sx * 0.31, 1.12, 0)), Vector3(0.12, 0.56, 0.14), shirt)
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.15, 0)), Vector3(0.48, 0.62, 0.26), shirt)
		mb.add_box(Transform3D(Basis(), Vector3(0, 1.6, 0)), Vector3(0.26, 0.28, 0.26), skin)
		if i % 2 == 0:
			mb.add_box(Transform3D(Basis(), Vector3(0, 1.77, 0.04)), Vector3(0.34, 0.07, 0.38), shirt.darkened(0.3))
		_meshes.append(mb.commit())
	return _meshes
