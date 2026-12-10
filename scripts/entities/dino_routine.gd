class_name DinoRoutine
extends RefCounted
## Voluntary activities between meals, drinks and emergencies. Each animal
## remembers where it beds down and the last companion that answered its call.

enum Temperament { SOCIABLE, WATCHFUL, CURIOUS, EASYGOING }
const TRAITS := ["Sociable", "Watchful", "Curious", "Easygoing"]

var animal: Dinosaur
var temperament: Temperament
var clock_offset: float
var fatigue := 0.25
var bed := ParkMap.NO_CELL
var patrol_post := ParkMap.NO_CELL
var familiar := -1
var social_cooldown := 0.0
var partner: Dinosaur
var _reply_in := -1.0
var _greeting_version := -1
var _next_follow_check := 0.0
var _partner_cell := ParkMap.NO_CELL


func _init(d: Dinosaur) -> void:
	animal = d
	# Old parks have no temperament field. The same hatchling number and species
	# always give the same profile, even on repeated loads of an old save.
	var rng := RandomNumberGenerator.new()
	rng.seed = ("%s/%d" % [d.species, d.number]).hash()
	temperament = rng.randi_range(0, TRAITS.size() - 1) as Temperament
	clock_offset = rng.randf_range(-0.045, 0.045)
	social_cooldown = rng.randf_range(2.0, 9.0)


func to_dict() -> Dictionary:
	return {"temperament": temperament, "clock_offset": clock_offset, "fatigue": fatigue,
		"bed": [bed.x, bed.y], "patrol_post": [patrol_post.x, patrol_post.y],
		"familiar": familiar, "social_cooldown": social_cooldown}


func load_dict(d: Dictionary) -> void:
	temperament = clampi(int(d.get("temperament", temperament)), 0, TRAITS.size() - 1) as Temperament
	clock_offset = float(d.get("clock_offset", clock_offset))
	fatigue = clampf(float(d.get("fatigue", fatigue)), 0.0, 1.0)
	var c: Array = d.get("bed", [bed.x, bed.y])
	bed = Vector2i(int(c[0]), int(c[1]))
	var post: Array = d.get("patrol_post", [-1, -1])
	patrol_post = Vector2i(int(post[0]), int(post[1]))
	familiar = int(d.get("familiar", -1))
	social_cooldown = float(d.get("social_cooldown", social_cooldown))


func tick(dt: float) -> void:
	social_cooldown = maxf(0.0, social_cooldown - dt)
	if animal.state in [Dinosaur.State.DOZE, Dinosaur.State.SLEEP]:
		fatigue = maxf(0.0, fatigue - dt / 85.0)
	else:
		var exertion := 1.0 + animal._speed / float(animal.data["walk_speed"])
		fatigue = minf(1.0, fatigue + dt * exertion / Game.DAY_LENGTH)


func feeding_time() -> bool:
	var t := Game.day_time + clock_offset
	return t < 0.29 or (t > 0.66 and t < 0.89)


func choose() -> void:
	var t := Game.day_time + clock_offset
	var midday := t > 0.36 and t < 0.62
	var dusk := t > 0.89
	var storm := Game.events != null and Game.events.is_stormy()
	var rest_threshold := 0.24 if midday or (dusk and not animal.is_carnivore()) or storm else 0.84
	if fatigue > rest_threshold and _seek_bed():
		return

	var herd := int((animal.data["social"] as Vector2i).x) > 1
	var social_chance := 0.58 if herd else (0.09 if animal.is_carnivore() else 0.28)
	if temperament == Temperament.SOCIABLE:
		social_chance += 0.24
	if social_cooldown <= 0.0 and (animal.growth < 0.6 or randf() < social_chance):
		var other := _companion()
		if other != null:
			if other.state in [Dinosaur.State.TO_WATER, Dinosaur.State.DRINK] and animal.thirst > 0.26:
				if animal._go_drink(other._goal_cell):
					return
			if _near_companion(other):
				if _greet(other):
					return
				if animal.growth < 0.6 and other.growth >= 0.8:
					_pause(Dinosaur.State.WATCH, randf_range(3.0, 7.0))
					animal._look = other.position
					return
			elif _follow(other):
				return

	if randf() < (0.52 if temperament == Temperament.WATCHFUL else 0.2):
		_pause(Dinosaur.State.WATCH, randf_range(4.0, 9.0))
		return
	_roam()


func _seek_bed() -> bool:
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	if r < 0:
		return false
	if bed == ParkMap.NO_CELL or map.region_of(bed) != r:
		# Sample nearby sites once, favouring cover without crossing an exhibit.
		bed = here
		var best := map.tree_fraction(here, 2)
		for i in 18:
			var c := here + Vector2i(randi_range(-9, 9), randi_range(-9, 9))
			if map.region_of(c) != r:
				continue
			var score := map.tree_fraction(c, 2) + randf() * 0.12
			if animal.swims() and _by_water(c):
				score += 0.6   # swimmers sleep on the bank
			if score > best:
				best = score
				bed = c
	if here == bed:
		_bed_down()
		return true
	if animal._route_to(bed):
		animal.state = Dinosaur.State.TO_REST
		return true
	bed = ParkMap.NO_CELL
	return false


func _by_water(c: Vector2i) -> bool:
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if Game.map.is_water(c + Vector2i(dx, dz)):
				return true
	return false


func _bed_down() -> void:
	var duration := randf_range(14.0, 24.0)
	if temperament == Temperament.EASYGOING:
		duration *= 1.5
	_pause(Dinosaur.State.DOZE, duration)


func _companion() -> Dinosaur:
	var r := Game.map.region_of(animal.cell())
	var best: Dinosaur
	var best_score := INF
	for d in Game.dinosaurs:
		if d == animal or d.species != animal.species or not _available(d):
			continue
		if Game.reserve and d.band != animal.band:
			continue
		# Only follow an animal going about its own business. Two followers
		# cannot end up chasing each other's last position.
		var distance := animal._flat_dist(d.position)
		if distance > 40.0 or r < 0 or Game.map.region_of(d.cell()) != r:
			continue
		var score := distance
		if animal.growth < 0.6 and d.growth >= 0.8:
			score -= 30.0
		if d.number == familiar:
			score -= 6.0
		if d.number == animal.mother:
			score -= 40.0
		if score < best_score:
			best_score = score
			best = d
	return best


func _available(d: Dinosaur) -> bool:
	return is_instance_valid(d) and not d.is_queued_for_deletion() and not d.dead and not d.carried and d.state in [
		Dinosaur.State.IDLE, Dinosaur.State.WANDER, Dinosaur.State.PATROL, Dinosaur.State.WATCH,
		Dinosaur.State.INVESTIGATE, Dinosaur.State.TO_FOOD, Dinosaur.State.EAT,
		Dinosaur.State.TO_WATER, Dinosaur.State.DRINK, Dinosaur.State.TO_REST, Dinosaur.State.DOZE]


func _spacing(d: Dinosaur) -> float:
	return 2.0 + animal.bulk() + d.bulk()


func _near_companion(d: Dinosaur) -> bool:
	var distance := animal._flat_dist(d.position)
	var space := _spacing(d)
	return distance >= space * 0.8 and distance <= space + 3.0 and animal.clear_ground_to(d.position)


func _follow(d: Dinosaur) -> bool:
	# Aim for this animal's side of its companion, leaving room for both bodies.
	var away := Vector2(animal.position.x - d.position.x, animal.position.z - d.position.z).normalized()
	if away.is_zero_approx():
		away = Vector2.RIGHT.rotated(animal.number * 2.4)
	for angle: float in [0.0, PI / 3.0, -PI / 3.0, PI]:
		var offset := away.rotated(angle) * _spacing(d)
		var c := Game.map.world_to_cell(d.position + Vector3(offset.x, 0, offset.y))
		if c == d.cell() or Game.map.region_of(c) != Game.map.region_of(animal.cell()):
			continue
		if animal._route_to(c):
			if animal.state != Dinosaur.State.FOLLOW:
				animal._timer = 20.0
			partner = d
			_partner_cell = d.cell()
			_next_follow_check = 1.5
			animal.state = Dinosaur.State.FOLLOW
			return true
	return false


func _greet(d: Dinosaur) -> bool:
	if d.state not in [Dinosaur.State.IDLE, Dinosaur.State.WANDER, Dinosaur.State.PATROL, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE]:
		return false
	if d.routine.social_cooldown > 0.0 or maxf(d.hunger, d.thirst) > 0.5:
		return false
	_begin_greeting(d)
	d.routine._begin_greeting(animal)
	d.routine._reply_in = 1.7
	_call()
	return true


func _begin_greeting(d: Dinosaur) -> void:
	partner = d
	_greeting_version = Game.map.graph_version
	_reply_in = -1.0
	social_cooldown = randf_range(18.0, 30.0) if temperament == Temperament.SOCIABLE else randf_range(30.0, 48.0)
	_pause(Dinosaur.State.GREET, 4.0)
	animal._look = d.position


func _call() -> void:
	animal.model.contact_call()
	Audio.contact_call(animal)


func _pause(activity: Dinosaur.State, seconds: float) -> void:
	animal._route.clear()
	animal._look = Vector3.INF
	animal.state = activity
	animal._timer = seconds


func _roam() -> void:
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	var reach := 12 if temperament == Temperament.CURIOUS or animal.is_carnivore() else 7
	var goal := ParkMap.NO_CELL
	if Game.reserve:
		# Its herd's ground, or its territory (Wildlife).
		goal = Game.wildlife.roam_goal(animal)
		if goal != ParkMap.NO_CELL and animal._route_to(goal):
			animal.state = Dinosaur.State.PATROL if animal.is_carnivore() else Dinosaur.State.WANDER
		else:
			_pause(Dinosaur.State.WATCH, 4.0)
		return
	# Patrols circle back to a familiar landmark between excursions.
	if animal.is_carnivore() and patrol_post != ParkMap.NO_CELL:
		if r < 0 or map.region_of(patrol_post) != r:
			patrol_post = ParkMap.NO_CELL
		elif here.distance_squared_to(patrol_post) > 36:
			goal = patrol_post
	if goal == ParkMap.NO_CELL and animal.data.get("shore", false) and randf() < 0.72:
		var shore: PackedInt32Array = map.region_shore.get(r, PackedInt32Array())
		var best := INF
		for i in shore:
			var c := map.cell_of(i)
			var distance := here.distance_to(c)
			if distance >= 3.0 and distance < best:
				best = distance
				goal = c
	if goal == ParkMap.NO_CELL and r >= 0:
		for i in 10:
			var c := here + Vector2i(randi_range(-reach, reach), randi_range(-reach, reach))
			if c != here and map.region_of(c) == r:
				goal = c
				break
	if goal != ParkMap.NO_CELL and animal._route_to(goal):
		if animal.is_carnivore() and patrol_post == ParkMap.NO_CELL:
			patrol_post = goal
		animal.state = Dinosaur.State.PATROL if animal.is_carnivore() else Dinosaur.State.WANDER
	else:
		_pause(Dinosaur.State.WATCH, 4.0)


func act(dt: float) -> void:
	match animal.state:
		Dinosaur.State.WANDER, Dinosaur.State.PATROL:
			if animal._route.is_empty():
				if animal.is_carnivore() or temperament == Temperament.CURIOUS:
					_pause(Dinosaur.State.INVESTIGATE, randf_range(3.0, 7.0))
				else:
					_pause(Dinosaur.State.WATCH, randf_range(2.0, 5.0))
		Dinosaur.State.TO_REST:
			if animal._route.is_empty():
				if animal.cell() == bed:
					_bed_down()
				else:
					bed = ParkMap.NO_CELL
					animal.state = Dinosaur.State.IDLE
		Dinosaur.State.FOLLOW:
			animal._timer -= dt
			_next_follow_check -= dt
			if _next_follow_check > 0.0:
				return
			_next_follow_check = 1.5
			if animal._timer > 0.0 and is_instance_valid(partner) and _available(partner) \
					and Game.map.region_of(animal.cell()) == Game.map.region_of(partner.cell()):
				if _near_companion(partner):
					if _greet(partner):
						return
					_pause(Dinosaur.State.WATCH, 3.0)
					animal._look = partner.position
					social_cooldown = 5.0
					return
				elif partner.cell() == _partner_cell and not animal._route.is_empty():
					return
				elif _follow(partner):
					return
			social_cooldown = randf_range(4.0, 9.0)
			_pause(Dinosaur.State.WATCH, 3.0)
		Dinosaur.State.GREET:
			if not is_instance_valid(partner) or partner.state != Dinosaur.State.GREET or partner.routine.partner != animal:
				animal.state = Dinosaur.State.IDLE
				return
			if _greeting_version != Game.map.graph_version:
				_greeting_version = Game.map.graph_version
				if not _near_companion(partner):
					animal.state = Dinosaur.State.IDLE
					return
			animal.turn_towards(partner.position, dt)
			if _reply_in >= 0.0:
				_reply_in -= dt
				if _reply_in < 0.0:
					_call()
					familiar = partner.number
					partner.routine.familiar = animal.number
			_finish_pause(dt)
		Dinosaur.State.DOZE, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE:
			_finish_pause(dt)


func _finish_pause(dt: float) -> void:
	animal._timer -= dt
	if animal._timer <= 0.0:
		animal.state = Dinosaur.State.IDLE
