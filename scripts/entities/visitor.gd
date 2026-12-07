class_name Visitor
extends Node3D
## A park guest. Walks the path network, watches dinosaurs (which builds
## excitement), eats, drinks, rests, shops, rides the safari tour, visits the
## museum, may book a room at the resort, drops litter, and eventually leaves.
##
## Each guest has a name, an age group (child, adult, senior) and is either a
## local or a tourist; these change how fast they walk and tire, how much money
## they carry, how much they'll pay, and how likely they are to stay the night.
## Happiness is the sum of named parts (dinosaurs, amenities, value, safety,
## weather, crowding, cleanliness), and each guest collects "thoughts"
## explaining them; both feed the park's rating and the Guest Feedback panel.
## Drawn by VisitorRenderer, not by a mesh of its own.

enum S { WALK, PAUSE, USE, LEAVE, FLEE, QUEUE, RIDE }
const STATE_NAMES: Array[String] = ["Walking", "Watching", "Using a building", "Leaving", "Fleeing!", "Queueing for the tour", "On the safari tour"]
const RUN_SPEED := 3.8
const VIEW_RANGE := 40.0
const MAX_NIGHTS := 5

const FIRST_NAMES: Array[String] = [
	"Ada", "Ben", "Carla", "Dev", "Elena", "Femi", "Grace", "Hugo", "Iris", "Jonah",
	"Kemi", "Leo", "Maya", "Nils", "Olivia", "Pavel", "Quinn", "Rosa", "Sami", "Tara",
	"Umar", "Vera", "Wes", "Xenia", "Yusuf", "Zoe", "Amara", "Bruno", "Chloe", "Diego",
	"Esme", "Farid", "Greta", "Hana", "Ivan", "Jade", "Kai", "Lina", "Marco", "Nora",
	"Omar", "Priya", "Rafael", "Sofia", "Theo", "Uma", "Victor", "Wren", "Yara", "Zane",
]
const LAST_NAMES: Array[String] = [
	"Abbott", "Baker", "Castillo", "Dubois", "Eriksen", "Fischer", "Garcia", "Hughes", "Ito", "Jensen",
	"Kowalski", "Lindqvist", "Moreau", "Nakamura", "Okafor", "Petrov", "Quintero", "Rossi", "Silva", "Tanaka",
	"Ueda", "Varga", "Walsh", "Xu", "Yilmaz", "Zimmer", "Adeyemi", "Byrne", "Costa", "Delgado",
	"Evans", "Ferreira", "Gupta", "Haddad", "Ibrahim", "Jovanovic", "Kim", "Larsen", "Mensah", "Novak",
	"O'Neill", "Patel", "Reyes", "Schmidt", "Torres", "Ward", "Young", "Zhang", "Murphy", "Lopez",
]
## Per age group: walking speed, energy drain per second, excitement multiplier,
## length-of-visit multiplier, model scale.
const AGE_TRAITS := {
	"Child": {"speed": 1.5, "tire": 1.0 / 420.0, "thrill": 1.25, "visit": 0.9, "scale": 0.72},
	"Adult": {"speed": 1.4, "tire": 1.0 / 320.0, "thrill": 1.0, "visit": 1.0, "scale": 1.0},
	"Senior": {"speed": 1.0, "tire": 1.0 / 230.0, "thrill": 0.9, "visit": 0.85, "scale": 0.97},
}
## Which gripe a too-high price causes, by what the building serves.
const PRICE_GRIPES := {
	"hunger": "pricey_food", "meal": "pricey_food", "thirst": "pricey_drink",
	"souvenir": "pricey_souvenir", "tour": "pricey_tour", "museum": "pricey_museum", "room": "pricey_room",
}
## Finance category for each kind of purchase.
const SPEND_CATEGORIES := {
	"hunger": "Food & drink", "meal": "Food & drink", "thirst": "Food & drink",
	"souvenir": "Souvenirs", "tour": "Tours", "museum": "Museum", "room": "Resort",
}

var state := S.PAUSE
var display_name := ""
var age_group := "Adult"
var origin := "Local"
var variant := 0
var scale_factor := 1.0
var hidden := false      # riding a vehicle or indoors at the resort
var bob := 0.0           # walking bounce, read by the renderer
var happiness := 0.6
var parts := {}          # part name -> contribution to happiness
var thoughts := {}       # thought key -> true
var excitement := 0.0
var hunger := 0.0
var thirst := 0.0
var bladder := 0.0
var energy := 1.0
var dirt := 0.0          # how dirty the paths they've walked have been, 0..1
var budget := 0          # money brought to the park (the ticket is paid separately)
var cash := 0
var spent := {}          # category -> amount, including the ticket
var amenity := 0.0
var fear := 0.0
var time_in_park := 0.0
var max_time := 0.0      # time_in_park at which they head home
var arrived_day := 1
var dead := false
var rode_tour := false
var activity := ""       # what they are doing inside a building
## Resort stay.
var staying := false
var room: Building = null
var nights := 0
var stay_reasons: Array[String] = []

var _speed := 1.4
var _tire := 1.0 / 320.0
var _thrill := 1.0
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
var _dirty_t := 0.0
var _litter_t := -1.0    # seconds until they drop the wrapper they're carrying
var _no_food := false
var _no_drink := false
var _no_restroom := false
var _no_seat := false
var _saw_dead := false
var _saw_sick := false
var _saw_garden := false
var _bought_souvenir := false
var _visited_museum := false
var _considered_resort := false
var _gripes := {}        # gripe thought key -> true
var _last_day := 0

static var _meshes: Array[ArrayMesh] = []


func setup(start: Vector2i, _number: int) -> void:
	display_name = "%s %s" % [FIRST_NAMES[randi() % FIRST_NAMES.size()], LAST_NAMES[randi() % LAST_NAMES.size()]]
	var roll := randf()
	age_group = "Child" if roll < 0.2 else ("Senior" if roll > 0.85 else "Adult")
	origin = "Tourist" if randf() < 0.45 else "Local"
	var t: Dictionary = AGE_TRAITS[age_group]
	_speed = t["speed"]
	_tire = t["tire"]
	_thrill = t["thrill"]
	scale_factor = t["scale"]
	variant = randi() % meshes().size()
	hunger = randf() * 0.35
	thirst = randf() * 0.3
	bladder = randf() * 0.3
	energy = randf_range(0.85, 1.0)
	if age_group == "Child":
		cash = randi_range(15, 60)
	elif origin == "Tourist":
		cash = randi_range(250, 1400)
	else:
		cash = randi_range(60, 250)
	if age_group == "Senior":
		cash = int(cash * 1.2)
	budget = cash
	spent = {"Ticket": Game.entrance_fee}
	max_time = randf_range(0.5, 1.1) * Game.DAY_LENGTH * float(t["visit"])
	arrived_day = Game.day
	_last_day = Game.day
	_offset = Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6))
	_tick = randf() * 0.5
	position = Game.map.cell_center(start) + _offset
	_wait = randf_range(0.2, 1.0)


func state_name() -> String:
	if state == S.USE and activity != "":
		return activity
	return STATE_NAMES[state]


## The species this guest has spent longest watching, or "".
func favourite_species() -> String:
	var best := ""
	var best_t := 5.0
	for sp: String in _seen:
		if float(_seen[sp]) > best_t:
			best_t = float(_seen[sp])
			best = sp
	return best


## Species watched for at least a few seconds.
func species_seen() -> Array[String]:
	var out: Array[String] = []
	for sp: String in _seen:
		if float(_seen[sp]) > 5.0:
			out.append(sp)
	return out


func total_spent() -> int:
	var n := 0
	for k: String in spent:
		n += int(spent[k])
	return n


## Game-seconds until they plan to go home.
func time_left() -> float:
	return maxf(0.0, max_time - time_in_park)


## Nights still booked at the resort (counting tonight).
func nights_left() -> int:
	return ceili(time_left() / Game.DAY_LENGTH) if staying else 0


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0 or dead:
		return
	time_in_park += dt
	hunger = minf(1.0, hunger + dt / 220.0)
	thirst = minf(1.0, thirst + dt / 200.0)
	bladder = minf(1.0, bladder + dt / 200.0)
	if state != S.USE and state != S.RIDE:
		energy = maxf(0.0, energy - _tire * dt * (2.5 if state == S.FLEE else 1.0))
	if _litter_t >= 0.0 and not hidden:
		_litter_t -= dt
		if _litter_t < 0.0:
			Game.map.add_litter(Game.map.world_to_cell(position), 0.3)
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
	# Overnight guests come down to breakfast keen to see more.
	if Game.day != _last_day:
		_last_day = Game.day
		if staying:
			excitement *= 0.7
	if state != S.FLEE and state != S.RIDE and not hidden:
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
	if (state != S.FLEE and not hidden) or state == S.RIDE:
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
			excitement = minf(1.2, excitement + gain * 0.012 * bonus * _thrill * tdt * (1.0 - excitement / 1.2))
	if not hidden and state != S.RIDE:
		var c := map.world_to_cell(position)
		# Litter: what's underfoot shapes their view of the park's upkeep.
		var here := map.litter_near(c)
		dirt = lerpf(dirt, minf(1.0, here), 0.04)
		if here > 0.6:
			_dirty_t += tdt
			if _dirty_t > 8.0:
				thoughts["dirty"] = true
		elif dirt < 0.1:
			thoughts.erase("dirty")
		if randf() < 0.004:
			map.add_litter(c, 0.15)
		if not _saw_garden:
			for b in Game.buildings:
				if b.data.get("kind", "") == "decor" and position.distance_to(b.center()) < 12.0:
					_saw_garden = true
					thoughts["garden"] = true
					break
	if storming and state != S.RIDE and not hidden and not _sheltered():
		_soaked += tdt
		if _soaked > 15.0:
			thoughts["storm"] = true
	if hunger > 0.78 and _no_food:
		thoughts["no_food"] = true
	if thirst > 0.78 and _no_drink:
		thoughts["no_drink"] = true
	if bladder > 0.78 and _no_restroom:
		thoughts["no_restroom"] = true
	if energy < 0.2 and _no_seat:
		thoughts["no_seat"] = true
	_update_happiness()
	if state == S.WALK or state == S.PAUSE:
		if not staying and not _considered_resort and time_in_park > max_time * 0.7:
			_consider_resort()
			if staying:
				return
		var worn_out := energy <= 0.02 and time_in_park > 60.0
		if time_in_park > max_time or worn_out or (happiness < 0.15 and time_in_park > 60.0):
			_leave()


func _update_happiness() -> void:
	var e := minf(excitement, 1.0)
	parts["Dinosaurs"] = 0.55 * e
	var needs := maxf(0.0, hunger - 0.7) + maxf(0.0, thirst - 0.7) + maxf(0.0, bladder - 0.7) + maxf(0.0, 0.25 - energy)
	parts["Amenities"] = amenity + (0.03 if _saw_garden else 0.0) - needs * 0.8
	var value := 0.0
	if time_in_park > 45.0:
		# What the visit felt worth: from 40% of the anchor price for a dull day
		# to 180% for a thrilling one, plus a bit for a safari ride.
		var worth := Game.FEE_ANCHOR * (0.4 + 1.4 * e + (0.24 if rode_tour else 0.0))
		value = clampf((worth - Game.entrance_fee) / (Game.FEE_ANCHOR * 2.4), -0.25, 0.1)
		if value <= -0.08:
			thoughts["expensive"] = true
			thoughts.erase("value")
		elif value >= 0.08 and e > 0.5:
			thoughts["value"] = true
			thoughts.erase("expensive")
	# Each kind of overpriced purchase takes a little off.
	value -= minf(0.12, 0.04 * _gripes.size())
	parts["Value"] = value
	parts["Safety"] = -fear * 0.8 - (0.1 if _saw_dead else 0.0) - (0.04 if _saw_sick else 0.0)
	parts["Weather"] = -0.15 * minf(1.0, _soaked / 15.0)
	var crowd := -clampf((Game.crowding - 1.5) * 0.1, 0.0, 0.12)
	if crowd < -0.05:
		thoughts["crowded"] = true
	parts["Crowding"] = crowd
	parts["Cleanliness"] = -0.18 * clampf(dirt * 1.5, 0.0, 1.0)
	var total := Game.BASE_HAPPINESS
	for k: String in parts:
		total += float(parts[k])
	happiness = clampf(total, 0.0, 1.0)


func _sheltered() -> bool:
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		if (kind == "shelter" or kind == "resort" or b.data.get("serves", "") == "meal") and position.distance_to(b.center()) < 22.0:
			return true
	return false


func _nearest_loose_carnivore(radius: float) -> Dinosaur:
	for d in Game.dinosaurs:
		if not d.dead and d.loose and d.is_carnivore() and d.state != Dinosaur.State.SLEEP and not d.carried and position.distance_to(d.position) < radius:
			return d
	return null


# --- Prices ------------------------------------------------------------------

## The most this guest will pay at `b` right now: the fair price, scaled by how
## well off (tourists +30%) and how happy they are (an unhappy guest won't pay
## even the fair price; a delighted one pays about 25% over), and by how badly
## they need it (+40% when starving or parched).
func price_limit(b: Building) -> float:
	var wealth := 1.3 if origin == "Tourist" and age_group != "Child" else 1.0
	var urgency := 1.0
	match String(b.data.get("serves", "")):
		"hunger", "meal":
			urgency = 1.4 if hunger > 0.85 else 1.0
		"thirst":
			urgency = 1.4 if thirst > 0.85 else 1.0
	return b.fair_price() * wealth * (1.0 + 0.4 * (happiness - 0.3)) * urgency


## Whether they'll buy at `b`. Turning it down for its price (or paying well
## over the odds) leaves a gripe that lowers their sense of value.
func _accepts_price(b: Building) -> bool:
	if not b.is_priced() or b.data.get("serves", "") == "room":
		return true
	var gripe: String = PRICE_GRIPES.get(String(b.data.get("serves", "")), "")
	if b.price > price_limit(b):
		b.refusals += 1
		if gripe != "":
			_gripes[gripe] = true
			thoughts[gripe] = true
		return false
	if b.price > cash:
		return false
	if b.price > b.fair_price() * 1.3 and gripe != "":
		_gripes[gripe] = true
		thoughts[gripe] = true
	return true


func _pay(b: Building, amount: int) -> void:
	var cat: String = SPEND_CATEGORIES.get(String(b.data.get("serves", "")), "Food & drink")
	cash -= amount
	spent[cat] = int(spent.get(cat, 0)) + amount
	b.revenue += amount
	Game.earn(amount, cat)


# --- Choosing what to do -----------------------------------------------------

func _finish_wait() -> void:
	if state == S.USE and _goal_building != null and is_instance_valid(_goal_building):
		var b := _goal_building
		var serves: String = b.data.get("serves", "")
		var ok := not b.broken
		if ok and b.is_priced() and serves != "room":
			ok = b.price <= cash
			if ok:
				_pay(b, b.price)
		if ok:
			match serves:
				"hunger":
					hunger = 0.0
					amenity = minf(0.2, amenity + 0.05)
					thoughts["food"] = true
					thoughts.erase("no_food")
					_litter_t = randf_range(8.0, 40.0)
				"meal":
					hunger = 0.0
					thirst = 0.0
					energy = minf(1.0, energy + 0.35)
					amenity = minf(0.2, amenity + 0.07)
					thoughts["meal"] = true
					thoughts.erase("no_food")
					thoughts.erase("no_drink")
				"thirst":
					thirst = 0.0
					amenity = minf(0.2, amenity + 0.03)
					thoughts["drink"] = true
					thoughts.erase("no_drink")
					_litter_t = randf_range(8.0, 40.0)
				"bladder":
					bladder = 0.0
					amenity = minf(0.2, amenity + 0.04)
					thoughts.erase("no_restroom")
				"souvenir":
					_bought_souvenir = true
					amenity = minf(0.2, amenity + 0.04)
					thoughts["souvenir"] = true
				"rest":
					energy = minf(1.0, energy + 0.5)
					thoughts["rested"] = true
					thoughts.erase("no_seat")
				"museum":
					_visited_museum = true
					excitement = minf(1.2, excitement + 0.25)
					thoughts["museum"] = true
				"room":
					energy = 1.0
					thoughts["resort"] = true
					thoughts.erase("no_seat")
			b.customers += 1
	hidden = false
	activity = ""
	_goal_building = null
	state = S.WALK
	_choose_destination()


func _choose_destination() -> void:
	var map := Game.map
	if energy < 0.3:
		if staying and is_instance_valid(room) and _go_to(room):
			return
		if _go_to_service(["rest", "meal"]):
			return
		_no_seat = true
	if hunger > 0.6:
		if _go_to_service(["hunger", "meal"]):
			return
		_no_food = true
	if thirst > 0.6:
		if _go_to_service(["thirst", "meal"]):
			return
		_no_drink = true
	if bladder > 0.6:
		if _go_to_service(["bladder"]):
			return
		_no_restroom = true
	if Game.events != null and Game.events.storm > 0.5 and not _sheltered():
		if staying and is_instance_valid(room) and _go_to(room):
			return
		if _go_to_building("kind", "shelter"):
			return
	if not _bought_souvenir and excitement > 0.45 and randf() < 0.5 and _go_to_service(["souvenir"]):
		return
	if not _visited_museum and randf() < (0.45 if excitement < 0.6 else 0.2) and _go_to_service(["museum"]):
		return
	if not rode_tour and randf() < 0.35 and _go_to_service(["tour"]):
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


## Heads for the nearest working building serving one of `serves` whose price
## they accept. Broken-down buildings are skipped (and remembered).
func _go_to_service(serves: Array) -> bool:
	var map := Game.map
	var best: Building = null
	var best_cell := Vector2i.ZERO
	var best_d := INF
	var saw_broken := false
	for b in Game.buildings:
		if not serves.has(String(b.data.get("serves", ""))):
			continue
		if b.data.get("kind", "") == "resort":
			continue
		if b.data.get("kind", "") == "tour" and not b.tour_open:
			continue
		if b.broken:
			saw_broken = true
			continue
		var cells := map.access_cells(b, "visitor")
		if cells.is_empty():
			continue
		var c := cells[0]
		var d := position.distance_squared_to(map.cell_center(c))
		for o in cells:
			var od := position.distance_squared_to(map.cell_center(o))
			if od < d:
				d = od
				c = o
		if d < best_d:
			best_d = d
			best = b
			best_cell = c
	if best == null and saw_broken:
		thoughts["broken"] = true
	if best == null or not _accepts_price(best) or not _route_to_cell(best_cell):
		return false
	_goal_building = best
	return true


## Heads for one particular building.
func _go_to(b: Building) -> bool:
	var cells := Game.map.access_cells(b, "visitor")
	if cells.is_empty() or not _route_to_cell(cells[0]):
		return false
	_goal_building = b
	return true


## Heads for the nearest building whose data[field] == value. False if none is reachable.
func _go_to_building(field: String, value: String) -> bool:
	var map := Game.map
	var best: Building = null
	var best_cell := Vector2i.ZERO
	var best_d := INF
	for b in Game.buildings:
		if b.data.get(field, "") != value:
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
	var step := (RUN_SPEED if state == S.FLEE else _speed * (0.75 if energy < 0.2 else 1.0)) * dt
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
				var b := _goal_building
				match b.data.get("kind", ""):
					"tour":
						state = S.QUEUE
						_wait = 80.0
						b.queue.append(self)
					"shelter":
						state = S.PAUSE
						_wait = 10.0
						energy = minf(1.0, energy + 0.15)
						_goal_building = null
					_:
						state = S.USE
						_wait = 4.0
						activity = "At the %s" % b.display_name()
						match String(b.data.get("serves", "")):
							"meal":
								_wait = 10.0
								activity = "Eating at the Restaurant"
							"rest":
								_wait = 10.0
								activity = "Sitting down for a rest"
							"museum":
								_wait = 15.0
								activity = "Touring the Fossil Museum"
							"room":
								_wait = 25.0
								hidden = true
								activity = "Resting in their room"
			else:
				_goal_building = null
				state = S.PAUSE
				_wait = randf_range(3.0, 9.0)


func _leave_queue() -> void:
	if state == S.QUEUE and is_instance_valid(_goal_building):
		_goal_building.queue.erase(self)
	if state == S.QUEUE:
		_goal_building = null


# --- Resort ------------------------------------------------------------------

## Near the end of their visit, a guest may decide to stay at the resort.
func _consider_resort() -> void:
	_considered_resort = true
	if age_group == "Child":
		return
	var best: Building = null
	var best_d := INF
	for b in Game.buildings:
		if b.data.get("kind", "") != "resort" or b.vacancies() <= 0 or b.broken:
			continue
		if Game.map.access_cells(b, "visitor").is_empty():
			continue
		var d := position.distance_squared_to(b.center())
		if d < best_d:
			best_d = d
			best = b
	if best == null:
		return
	var plan := resort_plan(best)
	if randf() >= float(plan["chance"]):
		if float(plan["price_ratio"]) > 1.3 and happiness > 0.6:
			best.refusals += 1
			_gripes["pricey_room"] = true
			thoughts["pricey_room"] = true
		return
	if int(plan["nights"]) <= 0 or not _go_to(best):
		return
	nights = int(plan["nights"])
	stay_reasons.assign(plan["reasons"])
	staying = true
	room = best
	best.occupants.append(self)
	_pay(best, nights * best.price)
	# They go home after the last night: the rest of today plus `nights` more days.
	max_time = time_in_park + nights * Game.DAY_LENGTH


## How a guest decides whether to book and for how long. Returns
## {"chance": 0..1, "nights": n, "reasons": [lines], "price_ratio": r}.
##
## Chance of booking: rises with happiness (none below 45%), is higher for
## tourists than locals, and falls as the room price rises above fair.
## Nights: 1, plus up to 2 for how much they enjoyed the park, plus up to 2 for
## what they still want to see (species not yet seen, the safari tour), plus 1
## for tourists; minus 1 for every third over the fair price, plus 1 for a
## bargain. Locals stay 1 night at most, nobody more than 5, and never more
## than they can afford.
func resort_plan(b: Building) -> Dictionary:
	var r := float(b.price) / maxf(1.0, b.fair_price())
	var chance := clampf((happiness - 0.45) * 2.0, 0.0, 1.0)
	chance *= 1.3 if origin == "Tourist" else 0.35
	chance *= clampf(1.6 - 0.6 * r, 0.0, 1.2)
	var reasons: Array[String] = ["1 night to start"]
	var n := 1
	var enjoy := roundi(clampf((happiness - 0.55) / 0.45, 0.0, 1.0) * 2.0)
	if enjoy > 0:
		n += enjoy
		reasons.append("+%d enjoyed the park (happiness %d%%)" % [enjoy, int(happiness * 100.0)])
	var unseen: Array[String] = []
	var seen := species_seen()
	for sp: String in Game.species_on_show():
		if not seen.has(sp):
			unseen.append(String(Game.SPECIES[sp]["name"]))
	var novelty := 0
	if not unseen.is_empty():
		novelty = 1 if unseen.size() < 3 else 2
		reasons.append("+%d still wants to see: %s" % [novelty, ", ".join(unseen)])
	if novelty < 2 and not rode_tour:
		for t in Game.buildings:
			if t.data.get("kind", "") == "tour" and t.tour_open:
				novelty += 1
				reasons.append("+1 hasn't ridden the safari tour yet")
				break
	n += novelty
	if origin == "Tourist":
		n += 1
		reasons.append("+1 tourist: travelled a long way")
	var penalty := maxi(0, roundi((r - 1.0) * 3.0))
	if penalty > 0:
		n -= penalty
		reasons.append("-%d room price $%d is above the fair $%d" % [penalty, b.price, b.fair_price()])
	elif r <= 0.7:
		n += 1
		reasons.append("+1 bargain room price")
	if origin == "Local" and n > 1:
		n = 1
		reasons.append("lives nearby: 1 night at most")
	if n > MAX_NIGHTS:
		n = MAX_NIGHTS
		reasons.append("%d nights at most" % MAX_NIGHTS)
	n = maxi(n, 1)
	var afford := int(cash * 0.9) / maxi(1, b.price)
	if afford < n:
		n = afford
		reasons.append("budget ($%d) only covers %d night%s" % [cash, afford, "" if afford == 1 else "s"])
	return {"chance": chance, "nights": n, "reasons": reasons, "price_ratio": r}


func _release_room() -> void:
	if is_instance_valid(room):
		room.occupants.erase(self)
	room = null


# --- Safari tour -------------------------------------------------------------

func board_tour(station: Building) -> void:
	state = S.RIDE
	hidden = true
	_goal_building = null
	if is_instance_valid(station) and station.price > 0:
		_pay(station, mini(station.price, cash))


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
	hidden = false
	if not _route_to_cell(Game.map.entrance_cell):
		_exit_park()


## Called when the entrance moves: anyone on their way out heads for the new one.
func reroute_exit() -> void:
	if state == S.LEAVE or state == S.FLEE:
		if not _route_to_cell(Game.map.entrance_cell):
			_exit_park()


func _exit_park() -> void:
	if dead:
		return
	dead = true
	_release_room()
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
	_release_room()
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
		_meshes.append(person_mesh(shirts[i], skins[i % skins.size()], pants[(i / 2) % pants.size()], i % 2 == 0))
	return _meshes


## A low-poly person; also used for staff in uniform.
static func person_mesh(shirt: Color, skin: Color, pant: Color, hat: bool, hat_col := Color(0, 0, 0, 0)) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	var at := func(p: Vector3) -> Transform3D: return Transform3D(Basis(), p)
	var shoe := Color(0.16, 0.14, 0.13)
	var hair := Color(0.2, 0.15, 0.1) if skin.r > 0.6 else Color(0.08, 0.07, 0.06)
	for sx: float in [-1.0, 1.0]:
		mb.add_cylinder(at.call(Vector3(sx * 0.11, 0.08, 0)), 0.08, 0.1, 0.78, 6, pant, false)
		mb.add_box(at.call(Vector3(sx * 0.11, 0.05, 0.04)), Vector3(0.15, 0.1, 0.28), shoe)
		# Arms: a sleeve, then bare skin to the hand.
		mb.add_cylinder(at.call(Vector3(sx * 0.3, 1.12, 0)), 0.065, 0.075, 0.3, 5, shirt, false)
		mb.add_cylinder(at.call(Vector3(sx * 0.3, 0.84, 0)), 0.05, 0.06, 0.28, 5, skin)
	# Torso: wider at the shoulders, flattened front to back.
	mb.add_cylinder(Transform3D(Basis().scaled(Vector3(1.0, 1.0, 0.62)), Vector3(0, 0.84, 0)), 0.2, 0.26, 0.6, 8, shirt)
	mb.add_cylinder(at.call(Vector3(0, 1.42, 0)), 0.06, 0.06, 0.1, 5, skin, false)
	mb.add_sphere(at.call(Vector3(0, 1.62, 0)), Vector3(0.135, 0.15, 0.14), 8, 5, skin)
	if hat:
		var hc := hat_col if hat_col.a > 0.0 else shirt.darkened(0.3)
		mb.add_cylinder(at.call(Vector3(0, 1.69, 0)), 0.145, 0.13, 0.1, 8, hc)
		mb.add_box(at.call(Vector3(0, 1.7, 0.15)), Vector3(0.24, 0.025, 0.16), hc)
	else:
		mb.add_sphere(at.call(Vector3(0, 1.66, -0.02)), Vector3(0.145, 0.13, 0.15), 8, 4, hair)
	return mb.commit()
