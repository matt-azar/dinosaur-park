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
## What a walk is for ("": nothing in particular; "wallow", "bask", "crowd"),
## the kind of bath it is taking ("mud" or "dust") and whether it lies down
## in it, whether its watch is for the herd, and how much the better it is for
## a wallow, a bask, a game or a bout won (0..1, gone in half a day; saved).
var errand := ""
var bath := "mud"
var down := false
var on_watch := false
var ease := 0.0
## Sparring: pressed together, heads down. Play: running, and whose turn it
## is to be chased.
var locked := false
var dashing := false
var _lead := false
var _bout := 0.0
var _crowd_at := Vector3.INF
## A young hunter's practice: the goat or pig it is running at (never caught).
var quarry: Stock = null
const PRACTICE_REACH := 25.0   # meters a young hunter sees livestock to practice on from
## How often a moment with nothing to do goes to each (the figures are ours).
const SPAR_CHANCE := 0.3       # of meetings between two that could
const PLAY_CHANCE := 0.3       # for a young animal with another to play with
const WALLOW_CHANCE := 0.06
const BASK_CHANCE := 0.35      # a swimmer, in the morning
const CROWD_CHANCE := 0.12     # coming over to the guests (the curious and sociable twice as often)
const CROWD_SEEN := 30.0       # meters a guest is noticed from
const WATCH_REACH := 25.0      # meters within which one sentinel does for the herd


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
		"familiar": familiar, "social_cooldown": social_cooldown, "ease": ease}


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
	ease = clampf(float(d.get("ease", 0.0)), 0.0, 1.0)


func tick(dt: float) -> void:
	social_cooldown = maxf(0.0, social_cooldown - dt)
	ease = maxf(0.0, ease - dt / (0.5 * Game.DAY_LENGTH))
	if animal.state in [Dinosaur.State.DOZE, Dinosaur.State.SLEEP, Dinosaur.State.BASK]:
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
	if Game.reserve:
		# A reserve's real night: the day animals go to their beds and sleep.
		if animal.night_rest():
			on_watch = false
			errand = ""
			if _seek_bed(true):
				return
		elif Wildlife.nocturnal(animal.species):
			# The night hunters lie up through the heat of the day instead.
			midday = t > 0.3 and t < 0.75
			dusk = false
	var storm := Game.events != null and Game.events.is_stormy()
	var rest_threshold := 0.24 if midday or (dusk and not animal.is_carnivore()) or storm else 0.84
	errand = ""
	on_watch = false
	if fatigue > rest_threshold and _seek_bed():
		return
	# The young play, when they are fed and it is not raining.
	if animal.growth < 0.6 and animal.growth > 0.25 and not storm and maxf(animal.hunger, animal.thirst) < 0.6 \
			and social_cooldown <= 0.0 and Animals.rng.randf() < PLAY_CHANCE and ((animal.is_carnivore() and _practice()) or _play()):
		return

	var herd := int((animal.data["social"] as Vector2i).x) > 1
	var social_chance := 0.58 if herd else (0.09 if animal.is_carnivore() else 0.28)
	if temperament == Temperament.SOCIABLE:
		social_chance += 0.24
	if social_cooldown <= 0.0 and (animal.growth < 0.6 or Animals.rng.randf() < social_chance):
		var other := _companion()
		if other != null:
			if other.state in [Dinosaur.State.TO_WATER, Dinosaur.State.DRINK] and animal.thirst > 0.26:
				if animal._go_drink(other._goal_cell):
					return
			if _near_companion(other):
				if _can_spar(other) and Animals.rng.randf() < SPAR_CHANCE and _spar(other):
					return
				if _greet(other):
					return
				if animal.growth < 0.6 and other.growth >= 0.8:
					_pause(Dinosaur.State.WATCH, Animals.rng.randf_range(3.0, 7.0))
					animal._look = other.position
					return
			elif _follow(other):
				return

	# A herd with its heads down keeps one of its number looking about.
	if not animal.is_carnivore() and _unwatched():
		_pause(Dinosaur.State.WATCH, Animals.rng.randf_range(8.0, 14.0))
		on_watch = true
		return
	if not storm and Animals.rng.randf() < WALLOW_CHANCE and _go_wallow():
		return
	if animal.swims() and t < 0.3 and Animals.rng.randf() < BASK_CHANCE and _go_bask():
		return
	if temperament != Temperament.WATCHFUL and Animals.rng.randf() < CROWD_CHANCE * (2.0 if temperament in [Temperament.CURIOUS, Temperament.SOCIABLE] else 1.0) \
			and _go_crowd():
		return
	if Animals.rng.randf() < (0.52 if temperament == Temperament.WATCHFUL else 0.2):
		_pause(Dinosaur.State.WATCH, Animals.rng.randf_range(4.0, 9.0))
		return
	_roam()


## Whether those of its kind round it are feeding, drinking or dozing with
## nobody looking out.
func _unwatched() -> bool:
	var r := Game.map.region_of(animal.cell())
	var busy := 0
	for d in Game.dinosaurs:
		if d == animal or d.species != animal.species or d.dead or d.carried:
			continue
		if animal.position.distance_squared_to(d.position) > WATCH_REACH * WATCH_REACH or Game.map.region_of(d.cell()) != r:
			continue
		if d.state == Dinosaur.State.WATCH:
			return false
		if d.state in [Dinosaur.State.EAT, Dinosaur.State.DRINK, Dinosaur.State.DOZE, Dinosaur.State.WALLOW]:
			busy += 1
	return busy > 0


func call_out() -> void:
	_call()


# --- Sparring ----------------------------------------------------------------
## Two grown animals of an armed species try their strength: they come
## together head down, shove, back off and come together again, and one gives
## way. Nobody is hurt. The winner's `wins` go up (in a reserve the herd's
## females take the male with the most, `Wildlife._sire`), and it is a sight
## for the guests. In a reserve only males spar.

func _can_spar(d: Dinosaur) -> bool:
	if animal.is_carnivore() or float(animal.data["defense"]) < Dinosaur.STAND:
		return false
	if animal.growth < 0.9 or d.growth < 0.9 or minf(animal.health, d.health) < 0.7 or maxf(animal.hunger, d.hunger) > 0.6:
		return false
	if Game.reserve and not (animal.male and d.male):
		return false
	return d.state in [Dinosaur.State.IDLE, Dinosaur.State.WANDER, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE] \
		and d.routine.social_cooldown <= 0.0


func _spar(d: Dinosaur) -> bool:
	var seconds := Animals.rng.randf_range(11.0, 16.0)
	_begin_spar(d, seconds)
	d.routine._begin_spar(animal, seconds)
	return true


func _begin_spar(d: Dinosaur, seconds: float) -> void:
	partner = d
	social_cooldown = Animals.rng.randf_range(60.0, 100.0)
	_pause(Dinosaur.State.SPAR, seconds)
	animal._look = d.position
	locked = false
	_bout = 0.0


func _spar_step(dt: float) -> void:
	if not is_instance_valid(partner) or partner.state != Dinosaur.State.SPAR or partner.routine.partner != animal \
			or not animal.clear_ground_to(partner.position):
		animal.state = Dinosaur.State.IDLE
		locked = false
		return
	animal.turn_toward(partner.position, dt * 2.0)
	_bout += dt
	var to := Vector3(partner.position.x - animal.position.x, 0, partner.position.z - animal.position.z)
	var gap := to.length()
	var room := _spacing(partner)
	# Three seconds pressed together, a second and a half apart.
	var want := room * (0.5 if fmod(_bout, 4.5) > 1.5 else 0.95)
	locked = gap < room * 0.68
	if gap > 0.1:
		var step := clampf(gap - want, -1.0, 1.0) * float(animal.data["walk_speed"]) * 0.5 * dt
		animal.nudge(to / gap * step)
	animal._timer -= dt
	if animal._timer > 0.0:
		return
	# Over. The lower number settles it for both: build, health and luck.
	if animal.number < partner.number:
		var mine := animal.build * animal.health * Animals.rng.randf_range(0.7, 1.3)
		var theirs := partner.build * partner.health * Animals.rng.randf_range(0.7, 1.3)
		var winner := animal if mine >= theirs else partner
		var loser := partner if mine >= theirs else animal
		winner.routine._spar_over(loser, true)
		loser.routine._spar_over(winner, false)


func _spar_over(other: Dinosaur, won: bool) -> void:
	locked = false
	if won:
		animal.wins += 1
		ease = 1.0
		_pause(Dinosaur.State.WATCH, 3.0)
		animal._look = other.position
		animal.model.roar()
		Audio.contact_call(animal)
	else:
		animal.state = Dinosaur.State.IDLE
		animal.step_away(other.position)


# --- Play --------------------------------------------------------------------
## The young run about: one dashes off, the other after it, and when it is
## caught they change over. One with nobody to play with dashes about alone.

func _play() -> bool:
	var r := Game.map.region_of(animal.cell())
	if r < 0:
		return false
	var mate: Dinosaur = null
	var best := 25.0 * 25.0
	for d in Game.dinosaurs:
		if d == animal or d.species != animal.species or d.growth >= 0.6 or not _available(d) or d.state == Dinosaur.State.DOZE:
			continue
		if maxf(d.hunger, d.thirst) > 0.6 or d.routine.social_cooldown > 0.0:
			continue
		var dist := animal.position.distance_squared_to(d.position)
		if dist < best and Game.map.region_of(d.cell()) == r:
			best = dist
			mate = d
	var seconds := Animals.rng.randf_range(10.0, 16.0)
	_begin_play(mate, seconds, true)
	if mate != null:
		mate.routine._begin_play(animal, seconds, false)
	return true


## A young hunter runs at a goat or pig near it, as if to hunt it, and sends
## its herd running; it never closes its jaws on it.
func _practice() -> bool:
	if Game.livestock == null:
		return false
	var r := Game.map.region_of(animal.cell())
	var a := Game.livestock.nearest(animal.position, r)
	if a == null or animal._flat_dist(a.position) > PRACTICE_REACH:
		return false
	_begin_play(null, Animals.rng.randf_range(8.0, 12.0), false)
	quarry = a
	return true


func _practice_step(dt: float) -> void:
	_next_follow_check -= dt
	if _next_follow_check > 0.0:
		return
	_next_follow_check = 0.6
	if not is_instance_valid(quarry) or quarry.dead or quarry.is_queued_for_deletion():
		animal._timer = 0.0
		return
	if animal._flat_dist(quarry.position) < 2.5 + animal.bulk():
		Game.livestock.scare(quarry.position, 12.0)
		ease = minf(1.0, ease + 0.5)
		animal._timer = 0.0
		return
	if not animal._route_to(quarry.cell()):
		animal._timer = 0.0


func _begin_play(d: Dinosaur, seconds: float, lead: bool) -> void:
	quarry = null
	partner = d
	_lead = lead
	dashing = true
	social_cooldown = Animals.rng.randf_range(35.0, 60.0)
	_pause(Dinosaur.State.PLAY, seconds)
	_next_follow_check = 0.0


func _play_step(dt: float) -> void:
	animal._timer -= dt
	if animal._timer <= 0.0 or maxf(animal.hunger, animal.thirst) > 0.7:
		ease = minf(1.0, ease + 0.5)
		dashing = false
		quarry = null
		animal._route.clear()
		animal.state = Dinosaur.State.IDLE
		return
	if quarry != null:
		_practice_step(dt)
		return
	if partner != null and (not is_instance_valid(partner) or partner.state != Dinosaur.State.PLAY or partner.routine.partner != animal):
		partner = null
	if partner == null:
		_lead = true
	var map := Game.map
	if _lead:
		if not animal._route.is_empty():
			return
		var here := animal.cell()
		var r := map.region_of(here)
		for i in 8:
			var c := here + Vector2i(Animals.rng.randi_range(-7, 7), Animals.rng.randi_range(-7, 7))
			if c.distance_squared_to(here) >= 9 and map.region_of(c) == r and r >= 0 and animal._route_to(c):
				return
		animal._timer = 0.0
		return
	_next_follow_check -= dt
	if _next_follow_check > 0.0:
		return
	_next_follow_check = 0.6
	if animal._flat_dist(partner.position) < 2.0 + animal.bulk() + partner.bulk():
		# Caught: now it is the one that runs.
		_lead = true
		partner.routine._lead = false
		partner._route.clear()
		animal._route.clear()
	elif not animal._route_to(partner.cell()):
		partner = null


# --- Wallowing, dust baths and basking ---------------------------------------
## The heavy plant-eaters wallow in the mud at the water's edge when there is
## water within reach in their exhibit; the rest, and those with no water
## near, roll in the dust where they stand. Swimmers lie out on the bank in
## the morning sun. All of it leaves an animal a little the better (`ease`).

func _go_wallow() -> bool:
	if animal.swims() or animal.growth < 0.3:
		return false
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	if r < 0:
		return false
	if not animal.is_carnivore() and float(animal.data["bulk"]) >= 1.0 and float(animal.data["bulk"]) < 2.0:
		var best := ParkMap.NO_CELL
		var best_d := 18 * 18
		for i in map.drink_shore(r):
			var c := map.cell_of(i)
			var dist := here.distance_squared_to(c)
			if dist < best_d:
				best_d = dist
				best = c
		if best == here:
			_begin_bath("mud")
			return true
		if best != ParkMap.NO_CELL and animal._route_to(best):
			errand = "wallow"
			animal.state = Dinosaur.State.WANDER
			return true
	if animal.bulk() >= 2.0 or map.is_visitor_cell(here) or map.is_road(here) or map.is_track(here):
		return false
	_begin_bath("dust")
	return true


func _begin_bath(kind: String) -> void:
	errand = ""
	bath = kind
	down = float(animal.data["bulk"]) < 2.0
	_pause(Dinosaur.State.WALLOW, Animals.rng.randf_range(10.0, 18.0) if kind == "mud" else Animals.rng.randf_range(6.0, 10.0))
	if kind == "mud" and Game.fx != null:
		Game.fx.splash(Vector3(animal.position.x, Game.WATER_LEVEL, animal.position.z), animal.size() * float(animal.data["bulk"]))


func _go_bask() -> bool:
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	if r < 0:
		return false
	if _by_water(here):
		errand = ""
		_pause(Dinosaur.State.BASK, Animals.rng.randf_range(25.0, 45.0))
		return true
	var best := ParkMap.NO_CELL
	var best_d := 24 * 24
	for i in map.drink_shore(r):
		var c := map.cell_of(i)
		var dist := here.distance_squared_to(c)
		if dist < best_d:
			best_d = dist
			best = c
	if best == ParkMap.NO_CELL or not animal._route_to(best):
		return false
	errand = "bask"
	animal.state = Dinosaur.State.PATROL if animal.is_carnivore() else Dinosaur.State.WANDER
	return true


# --- The guests ---------------------------------------------------------------
## An animal in its exhibit with nothing to do may come over to where guests
## stand: as near them as its own ground goes, where it stops and looks at
## them. The curious and the sociable do it most, the watchful never; a hunter
## does it only when it is getting hungry. Good for the exhibit: they are seen.

func _go_crowd() -> bool:
	if Game.reserve or animal.loose or (animal.is_carnivore() and animal.hunger < 0.3):
		return false
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	if r < 0 or not map.is_exhibit(r):
		return false
	var guest: Visitor = null
	var best := CROWD_SEEN * CROWD_SEEN
	for v in Game.visitors:
		if v.hidden or v.dead:
			continue
		var dist := animal.position.distance_squared_to(v.position)
		if dist < best:
			best = dist
			guest = v
	if guest == null:
		return false
	# Toward him for as long as the ground is its own.
	var last := here
	var steps := ceili(sqrt(best) / Game.CELL * 1.5)
	for i in range(1, steps + 1):
		var c := map.world_to_cell(animal.position.lerp(guest.position, float(i) / steps))
		if c == last:
			continue
		if map.region_of(c) != r or not map.can_step(last, c):
			break
		last = c
	_crowd_at = guest.position
	if last.distance_squared_to(here) <= 2:
		_look_at_crowd()
		return true
	if not animal._route_to(last):
		return false
	errand = "crowd"
	animal.state = Dinosaur.State.PATROL if animal.is_carnivore() else Dinosaur.State.WANDER
	return true


func _look_at_crowd() -> void:
	_pause(Dinosaur.State.WATCH, Animals.rng.randf_range(7.0, 13.0))
	errand = "crowd"
	animal._look = _crowd_at


func _seek_bed(night := false) -> bool:
	var map := Game.map
	var here := animal.cell()
	var r := map.region_of(here)
	if r < 0:
		return false
	if bed != ParkMap.NO_CELL and animal._refuses(bed):
		bed = ParkMap.NO_CELL
	if bed == ParkMap.NO_CELL or map.region_of(bed) != r:
		# Sample nearby sites once, favoring cover without crossing an exhibit.
		bed = here
		# A herd beds down together: beside where the others of its kind lie.
		var kin := _kin_beds(r)
		var best := map.tree_fraction(here, 2) + _beside(here, kin)
		var tries: Array[Vector2i] = []
		for i in 18:
			tries.append(here + Vector2i(Animals.rng.randi_range(-9, 9), Animals.rng.randi_range(-9, 9)))
		for k: Vector2i in kin:
			if k.distance_squared_to(here) < 24 * 24:
				tries.append(k + Vector2i(Animals.rng.randi_range(-2, 2), Animals.rng.randi_range(-2, 2)))
		for c in tries:
			if map.region_of(c) != r or kin.has(c) or animal._refuses(c):
				continue
			var score := map.tree_fraction(c, 2) + Animals.rng.randf() * 0.12 + _beside(c, kin)
			if animal.swims() and _by_water(c):
				score += 0.6   # swimmers sleep on the bank
			if score > best:
				best = score
				bed = c
	if here == bed:
		_bed_down(night)
		return true
	if animal._route_to(bed):
		animal.state = Dinosaur.State.TO_REST
		return true
	bed = ParkMap.NO_CELL
	return false


## Where those of its kind in region `r` have bedded down (social species only).
func _kin_beds(r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if int((animal.data["social"] as Vector2i).x) <= 1 and not Game.reserve:
		return out
	for d in Game.dinosaurs:
		if d == animal or d.species != animal.species or d.dead or d.routine.bed == ParkMap.NO_CELL:
			continue
		if Game.reserve and d.band != animal.band:
			continue
		if Game.map.region_of(d.routine.bed) == r:
			out.append(d.routine.bed)
	return out


## How much better a bed is for lying near the others (within a few cells).
const HERD_BED := 0.35


func _beside(c: Vector2i, kin: Array[Vector2i]) -> float:
	for k in kin:
		var d2 := c.distance_squared_to(k)
		if d2 >= 1 and d2 <= 16:
			return HERD_BED
	return 0.0


func _by_water(c: Vector2i) -> bool:
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if Game.map.is_water(c + Vector2i(dx, dz)):
				return true
	return false


func _bed_down(night := false) -> void:
	var duration := Animals.rng.randf_range(40.0, 70.0) if night else Animals.rng.randf_range(14.0, 24.0)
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
	social_cooldown = Animals.rng.randf_range(18.0, 30.0) if temperament == Temperament.SOCIABLE else Animals.rng.randf_range(30.0, 48.0)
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
		if r < 0 or map.region_of(patrol_post) != r or animal._refuses(patrol_post):
			patrol_post = ParkMap.NO_CELL
		elif here.distance_squared_to(patrol_post) > 36:
			goal = patrol_post
	if goal == ParkMap.NO_CELL and animal.data.get("shore", false) and Animals.rng.randf() < 0.72:
		var shore: PackedInt32Array = map.region_shore.get(r, PackedInt32Array())
		var best := INF
		for i in shore:
			var c := map.cell_of(i)
			if animal._refuses(c):
				continue
			var distance := here.distance_to(c)
			if distance >= 3.0 and distance < best:
				best = distance
				goal = c
	var routed := goal != ParkMap.NO_CELL and animal._route_to(goal)
	if not routed and r >= 0:
		for i in 10:
			var c := here + Vector2i(Animals.rng.randi_range(-reach, reach), Animals.rng.randi_range(-reach, reach))
			if c != here and map.region_of(c) == r and animal._route_to(c):
				goal = c
				routed = true
				break
	if routed:
		if animal.is_carnivore() and patrol_post == ParkMap.NO_CELL:
			patrol_post = goal
		animal.state = Dinosaur.State.PATROL if animal.is_carnivore() else Dinosaur.State.WANDER
	else:
		_pause(Dinosaur.State.WATCH, 4.0)


func act(dt: float) -> void:
	match animal.state:
		Dinosaur.State.WANDER, Dinosaur.State.PATROL:
			if animal._route.is_empty():
				match errand:
					"wallow":
						if _by_water(animal.cell()):
							_begin_bath("mud")
							return
					"bask":
						errand = ""
						_pause(Dinosaur.State.BASK, Animals.rng.randf_range(25.0, 45.0))
						return
					"crowd":
						_look_at_crowd()
						return
				errand = ""
				if animal.is_carnivore() or temperament == Temperament.CURIOUS:
					_pause(Dinosaur.State.INVESTIGATE, Animals.rng.randf_range(3.0, 7.0))
				else:
					_pause(Dinosaur.State.WATCH, Animals.rng.randf_range(2.0, 5.0))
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
			social_cooldown = Animals.rng.randf_range(4.0, 9.0)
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
			animal.turn_toward(partner.position, dt)
			if _reply_in >= 0.0:
				_reply_in -= dt
				if _reply_in < 0.0:
					_call()
					familiar = partner.number
					partner.routine.familiar = animal.number
			_finish_pause(dt)
		Dinosaur.State.SPAR:
			_spar_step(dt)
		Dinosaur.State.PLAY:
			_play_step(dt)
		Dinosaur.State.WALLOW, Dinosaur.State.BASK:
			ease = minf(1.0, ease + dt / 8.0)
			_finish_pause(dt)
		Dinosaur.State.DOZE, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE:
			_finish_pause(dt)


func _finish_pause(dt: float) -> void:
	animal._timer -= dt
	if animal._timer <= 0.0:
		animal.state = Dinosaur.State.IDLE
