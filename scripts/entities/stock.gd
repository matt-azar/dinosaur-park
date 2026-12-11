class_name Stock
extends Node3D
## One head of livestock: a goat or a pig (`kind`, data in `KINDS`), let out by
## a Livestock Feeder or born in the park. It lives in a herd: grazes with the
## others of its kind, follows the oldest to new ground, keeps its young
## beside it, bolts with the rest when a hunter comes for any of them, breeds
## (see `Livestock`), and once killed lies as a carcass with `meat` kilograms
## on it until that is eaten or it spoils.
##
## A bare node: `Livestock` moves it (`step`) and draws it (one MultiMesh per
## kind), so three hundred of them cost the frame little.

const KINDS := {
	"goat": {
		"name": "Goat", "female": "Nanny", "male": "Billy", "young": "Kid", "plural": "goats",
		"meat": 45.0, "hp": 40.0, "walk": 1.0, "run": 5.0,
		"mature": 3.0,        # days in the park before it can breed (a kid: until grown)
		"breed": 3.0,         # days in a herd between a female's births
		"litter": [1, 3],
		"spread": 9.0,        # metres from the herd's middle it is content to be
		"split": 16,          # a herd this big parts in two (Matt, 2026-12-09)
		"life": [24.0, 36.0],  # days in the park it lives, if nothing kills it first
		"alarm": 18.0,        # metres at which a hunt sets it running
		"hill": 1.0,          # new ground: goats climb, pigs keep to the hollows
		"eat": 0.75,          # pasture it takes for a full stomach (1 = all a patch grows)
		"graze": "Grazing", "length": 1.15,
	},
	"pig": {
		"name": "Pig", "female": "Sow", "male": "Boar", "young": "Piglet", "plural": "pigs",
		"meat": 90.0, "hp": 70.0, "walk": 0.8, "run": 4.3,
		"mature": 3.0,
		"breed": 3.0,
		"litter": [2, 5],
		"spread": 5.5,
		"split": 10,
		"life": [15.0, 20.0],
		"alarm": 12.0,
		"hill": -1.0,
		"eat": 1.1,
		"graze": "Rooting about", "length": 1.35,
	},
}
const SPOIL_DAYS := 0.5       # how long a carcass lies
const VULTURE_WAIT := 30.0    # game-seconds a carcass lies alone before a vulture is down (Matt, 2026-12-11: 30 to 60, it was 60 to 120)
const VULTURE_STAGGER := 31   # and up to this many more, by the carcass, so they do not all come at once
const VULTURE_GLIDE := 10.0   # of that, the last seconds it is seen circling down
const VULTURE_RATE := 1.5     # kg of it they take a game-second
const SCAVENGE_FROM := 0.3    # hunger at which a pig makes for a goat's carcass
const SCAVENGE_KG := 8.0      # meat that fills a pig
const YOUNG_SIZE := 0.45      # a newborn's size beside an adult's
const HUNGER_DAYS := 1.5      # an empty stomach after this long without grazing
const THIRST_DAYS := 1.5      # and parched after this long without water (Matt, 2026-12-10: was 1, to graze further)
const MEAL_DAYS := 0.25       # head down on good grass this long fills it
const DRINK_TIME := 8.0       # game-seconds at the water for a full drink
const SEEK_WATER := 0.55      # thirst at which it sets out for water
const SEEK_GRASS := 0.4       # hunger at which bare ground sends it looking
const STARVE_DAYS := 2.0      # days from an empty stomach to death
const PARCH_DAYS := 1.0       # days from parched to death
const HEAL_DAYS := 1.0        # days to full health once fed and watered
const WATER_REACH := 240.0    # metres it will walk to water
const BREED_NEED := 0.7       # hungrier or thirstier than this she does not breed
const SMALL := 4               # a herd under this joins a neighbour that has room
const JOIN_REACH := 80.0       # metres within which it does
const SENSE := 32.0            # metres within which it knows its own kind
const HERD_SEEN := 16         # others it takes account of at most
const ROUTE_MOST := 160        # cells: the longest way round it will take
const WANDER := 12            # cells the oldest of a herd leads it at a time

var kind := "goat"
var data: Dictionary = KINDS["goat"]
var number := 0
var display_name := "a goat"
var male := false
var born := false             # in the park, not let out by a feeder
var age := 0.0                # days in the park
var growth := 1.0             # 0 newborn .. 1 adult
var feeder: Building          # the feeder that let it out, while that stands
var mother: Stock
var mother_number := -1    # hers in a save, until Livestock.from_dict finds her again
var dead := false
var lonely := false           # a carcass in the wild with nothing alive near it (`Livestock` says)
var vulture_t := 0.0          # game-seconds the vultures have had it to themselves
var _carrion: Stock           # the carcass a pig is eating of
var _carrion_t := 0.0
var health := 1.0
var meat := 45.0
var cause := ""               # what killed it
var by_hand := false          # released by hand in a nature reserve (not saved)
var herd := 1                 # itself and those of its herd nearby
var life := 12.0              # days in the park it will live (saved)
var band := 0                 # the herd it belongs to (0: none yet; `Livestock._band`)
var mates := false            # an adult of the other sex among them
var breed_t := 0.0            # days in a herd since her last young
var hunger := 0.0             # 0 full .. 1 empty stomach (the young are suckled)
var thirst := 0.0             # 0 .. 1 parched
var dry := false              # it looked for water and can reach none
var state := "graze"          # graze, move, follow, rejoin, flee, rest, water, drink, forage
var head_down := false
var heading := 0.0
var speed := 0.0
var phase := 0.0
var head := 0.0                # how far down its head is, as drawn (eased)
var close := true              # set by Livestock: near enough to move every frame
var owed := 0.0                # game-seconds not yet lived
var near_camera := true       # set by Livestock: moved every frame, else in coarse steps

var _goal := Vector3.INF
var _trot := false
var _wait := 1.0
var _anchor := Vector3.INF    # the ground its herd is grazing
var _lead_t := 0.0
var _threat := Vector3.INF
var _centre := Vector3.INF    # the middle of the herd, as it last saw it
var _scare_t := 0.0
var _side := 1.0
var _dead_time := 0.0
var _think := 0.0
var region := -2              # the exhibit or country it is in (as it last looked)
var _route: Array[Vector3] = []   # the way round to `_goal`, when it is not straight
var _planned := false         # a way round has been looked for, for this goal
var _stuck := 0.0             # game-seconds it has made no headway
var _hold := 0.0              # game-seconds it stays put after giving up a goal
var _water := Vector2i(-1, -1)    # the bank it is making for
var _water_t := 0.0           # game-seconds until it looks for water again
var _idle := 0.0              # game-seconds standing, not yet applied


func setup(k: String, c: Vector2i, from: Building, rng: RandomNumberGenerator) -> void:
	kind = k
	data = KINDS[k]
	feeder = from
	male = rng.randf() < 0.5
	position = Game.map.cell_center(c) + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6))
	position.y = Game.map.road_y(position.x, position.z)
	heading = rng.randf() * TAU
	rotation.y = heading
	life = rng.randf_range(float(data["life"][0]), float(data["life"][1]))
	_side = 1.0 if rng.randf() < 0.5 else -1.0
	_think = rng.randf() * 0.5
	_wait = rng.randf_range(1.0, 4.0)
	_lead_t = rng.randf_range(30.0, 90.0)
	meat = full_meat()


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func adult() -> bool:
	return growth >= 1.0 and age >= float(data["mature"])


func size() -> float:
	return lerpf(YOUNG_SIZE, 1.0, growth)


## Kilograms a carnivore gets from it at its present size.
func full_meat() -> float:
	return float(data["meat"]) * lerpf(0.2, 1.0, growth)


func title() -> String:
	if growth < 1.0:
		return String(data["young"])
	return String(data["male"] if male else data["female"])


func state_name() -> String:
	if dead:
		return "Carcass: %d kg of meat left" % roundi(meat)
	match state:
		"flee": return "Running for its life"
		"rest": return "Resting with the herd" if herd > 1 else "Resting"
		"follow": return "Keeping close to its mother"
		"rejoin": return "Looking for others of its kind" if herd <= 1 else "Catching up with the herd"
		"move": return "Moving to new ground with the herd" if herd > 1 else "Wandering"
		"water": return "Going to water"
		"drink": return "Drinking"
		"forage": return "Looking for better grazing"
		"scavenge": return "Eating a carcass"
	if hunger >= 1.0:
		return "Starving"
	if thirst >= 1.0:
		return "Dying of thirst"
	return String(data["graze"])


## What stands between her and her next young ("" for a male or the dead).
func breeding_note() -> String:
	if dead or male:
		return ""
	var young: String = String(data["young"]).to_lower() + "s"
	if not adult():
		var left := float(data["mature"]) - age
		return "Too young to breed: about %s more." % _days(maxf(left, (1.0 - growth) * float(data["mature"])))
	if not mates:
		return "Will not breed: no grown male in her herd."
	if hunger > BREED_NEED or thirst > BREED_NEED:
		return "Will not breed: she is going %s." % ("thirsty" if thirst > hunger else "hungry")
	return "Will have %s in about %s." % [young, _days(float(data["breed"]) - breed_t)]


static func _days(d: float) -> String:
	if d < 0.75:
		return "half a day"
	var n := maxi(1, roundi(d))
	return "%d day%s" % [n, "" if n == 1 else "s"]


func take_damage(amount: float, attacker: Node) -> void:
	if dead:
		return
	health -= amount / (float(data["hp"]) * lerpf(0.4, 1.0, growth))
	if health <= 0.0:
		_perish("killed by %s" % attacker.display_name if attacker is Dinosaur else "shot")


func _perish(why: String) -> void:
	dead = true
	health = 0.0
	speed = 0.0
	head_down = false
	_goal = Vector3.INF
	_route.clear()
	meat = full_meat() * (0.6 if why == "starved" else 1.0)
	cause = why
	if Game.livestock != null:
		Game.livestock.died(self)


## Something frightening at `from` (a hunt, gunfire): run from it for a while.
func scare(from: Vector3, time := 6.0) -> void:
	_threat = from
	_scare_t = maxf(_scare_t, time)


func remove() -> void:
	if Game.livestock != null:
		Game.livestock.forget(self)
	if Game.selected == self:
		Game.select(null)
	queue_free()


## How long this carcass must lie alone before its vultures are on it, and how many come.
func vulture_wait() -> float:
	return VULTURE_WAIT + float((number * 37) % VULTURE_STAGGER)


func vulture_count() -> int:
	return 1 + (number / 2) % 2


## `dt` game-seconds of its life.
func step(dt: float) -> void:
	if dead:
		_dead_time += dt
		# Vultures come down on one left alone in the wild and strip it.
		if lonely:
			vulture_t += dt
			if vulture_t > vulture_wait():
				meat -= VULTURE_RATE * dt
		else:
			vulture_t = 0.0
		if meat <= 0.05 or _dead_time > Game.DAY_LENGTH * SPOIL_DAYS:
			remove()
		return
	_think -= dt
	if _think <= 0.0:
		_think += 0.5
		_decide(0.5)
	if speed < 0.01 and _goal == Vector3.INF and state != "flee":
		return
	# Far from the camera it moves in a few coarse steps; each must stay
	# within a cell so fences are not jumped.
	var left := dt
	while left > 0.0:
		var h := minf(left, 0.8 / maxf(speed, 1.0))
		left -= h
		_move(h)
	position.y = Game.map.road_y(position.x, position.z)
	rotation.y = heading


func _decide(dt: float) -> void:
	var stock := Game.livestock
	var map := Game.map
	var here := cell()
	if not map.in_bounds(here) or not map.is_walkable(here):
		remove()
		return
	region = map.region_of(here)
	var days := dt / Game.DAY_LENGTH
	age += days
	if age >= life:
		_perish("died of old age")
		return
	if growth < 1.0:
		growth = minf(1.0, growth + days / float(data["mature"]))
		meat = full_meat()
	# Food and water. The young are suckled: they want neither while their
	# mother lives.
	if mother == null or not is_instance_valid(mother) or mother.dead:
		hunger = minf(1.0, hunger + days / HUNGER_DAYS)
		thirst = minf(1.0, thirst + days / THIRST_DAYS)
	else:
		hunger = 0.0
		thirst = 0.0
	if thirst >= 1.0:
		health -= days / PARCH_DAYS
	if hunger >= 1.0:
		health -= days / STARVE_DAYS
	if hunger < 0.8 and thirst < 0.8:
		health = minf(1.0, health + days / HEAL_DAYS)
	if health <= 0.0:
		_perish("died of thirst" if thirst >= 1.0 else "starved")
		return
	var spread: float = data["spread"]
	# Those of its kind about it, and of them its own herd.
	# (Its herd is a short list kept by `Livestock`: no search of the ground.)
	var kin: Array[Stock] = []
	var mate: Stock = null        # the nearest of its herd, when none is in sight
	var mate_d := INF
	for it: Variant in stock.band_of(self):
		# The herd lists are rebuilt once a second: one killed and freed since
		# is still in them, and cannot go into a typed variable.
		if not is_instance_valid(it):
			continue
		var o: Stock = it
		if o == self or o.dead or o.region != region:
			continue
		var gap2 := o.position.distance_squared_to(position)
		if gap2 < SENSE * SENSE:
			if kin.size() < HERD_SEEN:
				kin.append(o)
		elif gap2 < mate_d:
			mate_d = gap2
			mate = o
	herd = kin.size() + 1
	# A big herd takes up more ground.
	if kin.size() >= HERD_SEEN:
		spread *= 2.2
	mates = false
	var centre := position
	var lead: Stock = self
	for o: Stock in kin:
		centre += o.position
		if o.adult() and o.male != male:
			mates = true
		if o.age > lead.age or (o.age == lead.age and o.number < lead.number):
			lead = o
	centre /= float(herd)
	_centre = centre
	if not male and adult() and mates and hunger <= BREED_NEED and thirst <= BREED_NEED:
		breed_t += days
		if breed_t >= float(data["breed"]):
			breed_t = 0.0
			stock.birth(self)
	# A hunt close by, or a fright, and the whole herd goes.
	_scare_t -= dt
	var hunter := stock.hunter_near(position, float(data["alarm"]))
	if hunter != Vector3.INF:
		_threat = hunter
		_scare_t = 2.0
	if _scare_t > 0.0:
		state = "flee"
		_goal = Vector3.INF
		_route.clear()
		_hold = 0.0
		head_down = false
		return
	if state == "flee":
		state = "graze"
		_wait = 2.0
	_hold -= dt
	# The herd grazes the ground its oldest member chose.
	if lead != self and lead._anchor != Vector3.INF:
		_anchor = lead._anchor
	elif _anchor == Vector3.INF:
		_anchor = position
	if lead == self:
		_lead_t -= dt
		if _lead_t <= 0.0 and not stock.night():
			_lead_t = stock.rng.randf_range(50.0, 130.0)
			_new_ground()
	var from_herd := Vector2(centre.x - position.x, centre.z - position.z).length()
	var from_anchor := Vector2(_anchor.x - position.x, _anchor.z - position.z).length()
	# The young keep to their mother's side.
	if mother != null and (not is_instance_valid(mother) or mother.dead or growth >= 1.0):
		mother = null
	if mother != null:
		var gap := position.distance_to(mother.position)
		if gap > 2.2 and mother.region == region and _hold <= 0.0:
			state = "follow"
			# Its own place at her side, so it does not dither.
			var a := float(number) * 2.4
			if not _head_for(mother.position + Vector3(sin(a), 0, cos(a)) * 1.1, gap > 5.0):
				_head_for(mother.position, gap > 5.0)
			return
	# Water: it drinks where it stands by any, and sets out for the nearest
	# bank it can walk to once it is thirsty; the herd comes with its oldest.
	if thirst > 0.02 and (state == "drink" or thirst > 0.3) and _by_water(here):
		if state != "drink":
			_goal = Vector3.INF
			_route.clear()
		state = "drink"
		head_down = true
		dry = false
		thirst = maxf(0.0, thirst - dt / DRINK_TIME)
		if thirst <= 0.02:
			state = "graze"
			_water = Vector2i(-1, -1)
			_wait = 1.0
		return
	if state == "drink":
		state = "graze"
	_water_t -= dt
	if thirst > SEEK_WATER and _hold <= 0.0:
		if _water.x < 0 and _water_t <= 0.0:
			_find_water()
		if _water.x >= 0:
			state = "water"
			var bank := map.cell_center(_water)
			if _goal == Vector3.INF or _goal.distance_to(bank) > 1.5:
				if not _head_for(bank, thirst > 0.8):
					_water = Vector2i(-1, -1)
			if lead == self:
				_anchor = bank
			return
	# A hungry pig eats of a goat's carcass in sight (Matt, 2026-12-09).
	if kind == "pig" and mother == null and _hold <= 0.0 and (hunger > SCAVENGE_FROM or state == "scavenge"):
		if _carrion != null and (not is_instance_valid(_carrion) or _carrion.meat <= 0.05 or _carrion.is_queued_for_deletion()):
			_carrion = null
		if _carrion == null:
			_carrion_t -= dt
			if _carrion_t <= 0.0:
				_carrion_t = 2.0
				_carrion = stock.carrion(self)
		if _carrion != null:
			state = "scavenge"
			if position.distance_to(_carrion.position) < 2.0:
				_goal = Vector3.INF
				_route.clear()
				head_down = true
				var kg := minf(_carrion.meat, minf(hunger, days / MEAL_DAYS) * SCAVENGE_KG)
				_carrion.meat -= kg
				hunger = maxf(0.0, hunger - kg / SCAVENGE_KG)
				if hunger <= 0.05:
					_carrion = null
					state = "graze"
					_wait = 2.0
				return
			var side := float(number) * 2.4
			if _goal != Vector3.INF and _goal.distance_to(_carrion.position) < 2.0:
				return
			if _head_for(_carrion.position + Vector3(sin(side), 0, cos(side)) * 1.1, hunger > 0.8) or _head_for(_carrion.position, hunger > 0.8):
				return
			_carrion = null
		if state == "scavenge":
			state = "graze"
	if _hold > 0.0:
		pass
	elif herd <= 1 and band != 0:
		# Alone: back to its herd, or to the nearest of its kind it can reach.
		var other := mate if mate != null else stock.nearest_kin(self, 80.0)
		if other != null:
			state = "rejoin"
			_head_for(other.position, true)
			return
	elif from_herd > spread * 1.3 and kin.size() < HERD_SEEN:
		state = "rejoin"
		# The middle of the herd may be a pond or a shed: then the oldest.
		if not _head_for(centre, from_herd > spread * 2.2):
			_head_for((lead if lead != self else kin[0]).position, from_herd > spread * 2.2)
		return
	elif from_anchor > spread * 1.6:
		state = "move"
		if _goal == Vector3.INF or _goal.distance_to(_anchor) > spread:
			if not _head_for(_anchor + _scatter(spread * 0.7), false) and not _head_for(_anchor, false):
				_anchor = position
		return
	if _goal != Vector3.INF:
		return
	# Not on top of one another, whatever herd the other is of.
	for o: Stock in stock.near(self, 1.6, 6):
		var off := Vector3(position.x - o.position.x, 0, position.z - o.position.z)
		if off.length() < 0.75 * maxf(size(), o.size()) and (number > o.number or o._goal != Vector3.INF):
			if off.length() < 0.05:
				off = _scatter(1.0)
			state = "graze"
			if _head_for(position + off.normalized() * 1.3, false):
				return
	if stock.night():
		state = "rest"
		head_down = false
		return
	state = "graze"
	# Eating: head down on grass that has not been eaten off.
	if head_down and hunger > 0.1:
		var bite := minf(hunger, days / MEAL_DAYS)
		var got := stock.graze(here, bite * float(data["eat"]) * size())
		hunger = maxf(0.0, hunger - got / (float(data["eat"]) * size()))
		if got < bite * 0.2 * float(data["eat"]) * size():
			_wait = 0.0       # nothing here
	if hunger > SEEK_GRASS and _hold <= 0.0 and stock.pasture(here) < 0.08:
		var fresh := _fresh_ground(position, 10)
		if fresh != Vector3.INF and _head_for(fresh, false):
			state = "forage"
			if lead == self:
				_anchor = fresh
			return
	_wait -= dt
	if _wait <= 0.0:
		if hunger > SEEK_GRASS and stock.pasture(here) >= 0.08:
			head_down = true
			_wait = stock.rng.randf_range(6.0, 12.0)
			return
		if head_down and stock.rng.randf() < 0.45:
			# Looks up and about.
			head_down = false
			_wait = stock.rng.randf_range(1.5, 4.0)
		elif stock.rng.randf() < 0.5:
			head_down = true
			_wait = stock.rng.randf_range(4.0, 11.0)
		else:
			head_down = false
			_wait = stock.rng.randf_range(2.0, 5.0)
			_head_for(position + _scatter(3.5), false)


func _scatter(r: float) -> Vector3:
	var rng := Game.livestock.rng
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * r
	return Vector3(sin(a) * d, 0, cos(a) * d)


## Sets out for `p`, straight there or round what is in the way. False if
## it is nowhere it can go.
func _head_for(p: Vector3, trot: bool) -> bool:
	if not _ok(p):
		return false
	_trot = trot
	head_down = false
	if _goal != Vector3.INF and _goal.distance_to(p) < 1.5:
		# Much the same place: the way there holds.
		if _route.is_empty():
			_goal = p
		return true
	_goal = p
	_route.clear()
	_planned = false
	_stuck = 0.0
	if not _clear(position, p):
		_plan()
	return true


## The oldest of a herd picks its next ground: somewhere it can stand in the
## same enclosure (or the same open country), where the grass is good, goats
## uphill, pigs down.
func _new_ground() -> void:
	var best := _fresh_ground(_anchor, WANDER)
	if best != Vector3.INF:
		_anchor = best


## The best ground of a few looked at within `reach` cells of `from` (INF: none).
func _fresh_ground(from: Vector3, reach: int) -> Vector3:
	var map := Game.map
	var stock := Game.livestock
	var rng := stock.rng
	var here := map.world_to_cell(from)
	var r := map.region_of(cell())
	var best := Vector3.INF
	var best_s := -INF
	for k in 6:
		var c := here + Vector2i(rng.randi_range(-reach, reach), rng.randi_range(-reach, reach))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r or map.building_at(c) != null:
			continue
		var p := map.cell_center(c)
		var s := Game.terrain.height_at(p.x, p.z) * float(data["hill"]) * 0.4 + rng.randf() * 2.0 + stock.pasture(c) * 8.0
		# Not the ground another herd has.
		if stock.ground_taken(self, p):
			s -= 6.0
		if s > best_s:
			best_s = s
			best = p
	return best


## Whether open water lies beside cell `c`.
func _by_water(c: Vector2i) -> bool:
	var map := Game.map
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var q := c + d
		if map.in_bounds(q) and map.water[map.idx_v(q)] != 0 and map.bridge[map.idx_v(q)] == 0 \
				and not (Game.reserve and map.sea[map.idx_v(q)] == 1):
			return true
	return false


## Picks the bank it will drink at: a near one in the region it lives in, not
## the very same cell as everyone else. None in reach: `dry`, and it looks
## again in a while.
func _find_water() -> void:
	var map := Game.map
	var shore: PackedInt32Array = map.drink_shore(region)
	var best := -1
	var best_d := WATER_REACH * WATER_REACH
	for i in shore:
		var c := map.cell_of(i)
		var p := map.cell_center(c)
		var dist := Vector2(p.x - position.x, p.z - position.z).length_squared() + float((i * 7 + number * 13) % 5) * 30.0
		if dist < best_d:
			best_d = dist
			best = i
	if best < 0:
		dry = true
		_water_t = 30.0
		return
	dry = false
	_water = map.cell_of(best)


## Whether it may stand at `p`: dry open ground in the region it lives in.
func _ok(p: Vector3) -> bool:
	var map := Game.map
	var c := map.world_to_cell(p)
	return map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == region


## Whether it can walk straight from `a` to `b` (no fence, water or building between).
func _clear(a: Vector3, b: Vector3) -> bool:
	var map := Game.map
	var c := map.world_to_cell(a)
	var n := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / 0.5))
	for i in range(1, n + 1):
		var c1 := map.world_to_cell(a.lerp(b, float(i) / float(n)))
		if c1 != c:
			if not map.can_step(c, c1):
				return false
			c = c1
	return true


## Whether a step of `reach` metres along `d` keeps it, nose and all, on
## ground it can get to from the cell it is in.
func _open(here: Vector2i, d: Vector3, reach: float) -> bool:
	var c1 := Game.map.world_to_cell(position + d * reach)
	return c1 == here or Game.map.can_step(here, c1)


## The way round to its goal, cell by cell, when the straight line is shut.
func _plan() -> void:
	var map := Game.map
	_route.clear()
	_planned = true
	var ids := map.dino_graph.get_id_path(map.idx_v(cell()), map.idx_v(map.world_to_cell(_goal)))
	if ids.size() < 2 or ids.size() > ROUTE_MOST:
		_give_up()
		return
	for k in range(1, ids.size()):
		_route.append(map.cell_center(map.cell_of(int(ids[k]))))
	_pull()


## Cuts the corners off its route: makes straight for the furthest point of
## the next few it can walk to directly.
func _pull() -> void:
	var k := mini(_route.size() - 1, 6)
	while k > 0:
		if _clear(position, _route[k]):
			for i in k:
				_route.pop_front()
			return
		k -= 1


## It cannot get there: stays where it is for a while instead of pushing on.
func _give_up() -> void:
	_goal = Vector3.INF
	_route.clear()
	_stuck = 0.0
	_hold = Game.livestock.rng.randf_range(5.0, 10.0)
	_water = Vector2i(-1, -1)


func _move(dt: float) -> void:
	var want := 0.0
	var dir := Vector3.ZERO
	var flee := state == "flee"
	if flee:
		var away := Vector3(position.x - _threat.x, 0, position.z - _threat.z)
		if away.length() < 0.1:
			away = Vector3(sin(heading), 0, cos(heading))
		dir = away.normalized()
		# They bolt together: each leans towards the middle of the herd.
		if herd > 1 and _centre != Vector3.INF:
			var to_herd := Vector3(_centre.x - position.x, 0, _centre.z - position.z)
			if to_herd.length() > 2.0 and to_herd.normalized().dot(dir) > -0.5:
				dir = (dir + to_herd.normalized() * 0.7).normalized()
		want = float(data["run"]) * lerpf(0.7, 1.0, growth)
	elif _goal != Vector3.INF:
		var to := Vector3.ZERO
		while _goal != Vector3.INF:
			var target: Vector3 = _goal if _route.is_empty() else _route[0]
			to = Vector3(target.x - position.x, 0, target.z - position.z)
			if to.length() >= (0.5 if _route.is_empty() else 0.8):
				break
			if _route.is_empty():
				_goal = Vector3.INF
			else:
				_route.pop_front()
				_pull()
		if _goal != Vector3.INF:
			dir = to.normalized()
			want = float(data["walk"]) * (2.6 if _trot else 1.0)
			# Eases up as it arrives.
			if _route.is_empty():
				want *= clampf(to.length() / 1.2, 0.45, 1.0)
	speed = move_toward(speed, want, (9.0 if flee else 3.0) * dt)
	if speed <= 0.01 or dir == Vector3.ZERO:
		_stuck = 0.0
		return
	var here := cell()
	var nose := 0.45 * size()
	var d := dir
	if not _open(here, d, speed * dt + nose):
		if not flee and not _planned:
			# The straight line is shut: find the way round.
			_plan()
			return
		# Blocked by a fence, water or a building: along it, the same way
		# round for as long as that way is open.
		d = Vector3.ZERO
		for side: float in [_side, -_side]:
			for turn: float in [0.7, 1.3, 1.9, 2.5]:
				var t := dir.rotated(Vector3.UP, turn * side)
				if _open(here, t, speed * dt + nose):
					d = t
					break
			if d != Vector3.ZERO:
				_side = side
				break
		if d == Vector3.ZERO:
			# Cornered.
			speed = move_toward(speed, 0.0, 12.0 * dt)
			_stuck += dt
			if _stuck > 1.5 and not flee:
				_give_up()
			return
		if not flee:
			_stuck += dt * 0.6
	# It turns as an animal does and walks the way it faces.
	var diff := wrapf(atan2(d.x, d.z) - heading, -PI, PI)
	var rate := 7.0 if flee else 3.2 + speed
	heading = wrapf(heading + clampf(diff, -rate * dt, rate * dt), -PI, PI)
	var fwd := Vector3(sin(heading), 0, cos(heading))
	var go := speed * clampf(fwd.dot(d) * 1.4 - 0.4, 0.0, 1.0)
	if go > 0.0 and _open(here, fwd, go * dt + nose):
		position += fwd * go * dt
		phase += go * dt / (0.9 if speed > 2.0 else 0.55) / size()
	else:
		go = 0.0
	if go < speed * 0.25:
		_stuck += dt
		if _stuck > 2.0:
			if flee:
				_side = -_side
				_stuck = 0.0
			else:
				_give_up()
	else:
		_stuck = maxf(0.0, _stuck - dt * 2.0)


func to_row() -> Array:
	return [kind, snappedf(position.x, 0.01), snappedf(position.z, 0.01), snappedf(heading, 0.01), int(male), int(born),
		snappedf(age, 0.001), snappedf(growth, 0.001), snappedf(health, 0.001), snappedf(breed_t, 0.001), number,
		snappedf(_anchor.x, 0.1) if _anchor != Vector3.INF else -1.0, snappedf(_anchor.z, 0.1) if _anchor != Vector3.INF else -1.0,
		snappedf(hunger, 0.001), snappedf(thirst, 0.001), band, snappedf(life, 0.01),
		mother.number if mother != null and is_instance_valid(mother) and not mother.dead else -1]


func from_row(row: Array) -> void:
	kind = String(row[0])
	data = KINDS[kind]
	position = Vector3(float(row[1]), 0, float(row[2]))
	position.y = Game.map.road_y(position.x, position.z)
	heading = float(row[3])
	rotation.y = heading
	male = int(row[4]) == 1
	born = int(row[5]) == 1
	age = float(row[6])
	growth = float(row[7])
	health = float(row[8])
	breed_t = float(row[9])
	number = int(row[10])
	if float(row[11]) >= 0.0:
		_anchor = Vector3(float(row[11]), 0, float(row[12]))
	if row.size() > 14:
		hunger = float(row[13])
		thirst = float(row[14])
	if row.size() > 15:
		band = int(row[15])
	if row.size() > 16:
		life = float(row[16])
	else:
		# An older save: a life of its kind's length, by its number.
		var span: Array = data["life"]
		life = maxf(age + 1.0, lerpf(float(span[0]), float(span[1]), fmod(float(int(row[10])) * 0.618, 1.0)))
	mother_number = int(row[17]) if row.size() > 17 else -1
	meat = full_meat()
	display_name = "%s %d" % [data["name"], number]
