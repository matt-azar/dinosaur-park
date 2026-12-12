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
		"spread": 9.0,        # meters from the herd's middle it is content to be
		"split": 16,          # a herd this big parts in two (Matt, 2026-12-09)
		"life": [24.0, 36.0],  # days in the park it lives, if nothing kills it first
		"alarm": 18.0,        # meters at which a hunt sets it running
		"hill": 1.0,          # new ground: goats climb, pigs keep to the hollows
		"eat": 0.75,          # pasture it takes for a full stomach (1 = all a patch grows)
		"graze": "Grazing", "length": 1.15,
		"butt": true,         # grown males butt heads to settle who leads (2026-12-11)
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
		"wallow": true,       # lies in the mud at a bank in the midday heat
		"tusks": true,        # stands up to a small hunter after the herd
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
const WATER_REACH := 240.0    # meters it will walk to water
const BREED_NEED := 0.7       # hungrier or thirstier than this she does not breed
const SMALL := 4               # a herd under this joins a neighbor that has room
const JOIN_REACH := 80.0       # meters within which it does
const SENSE := 32.0            # meters within which it knows its own kind
const HERD_SEEN := 16         # others it takes account of at most
const ROUTE_MOST := 160        # cells: the longest way round it will take
const WANDER := 12            # cells the oldest of a herd leads it at a time
## Behavior with others (2026-12-11; the figures are ours).
const RELAY_REACH := 14.0     # meters within which a bolting herd mate sets it running
const RELAY_HOPS := 3         # how far the alarm passes on from one that saw the hunter
const WATCH_HERD := 4         # a herd this big keeps one on watch while the rest graze
const GUARD_MASS := 250.0     # kg: a hunter no heavier than this a pig stands up to
const GORE := 6.0             # what a pig's tusks do a second (as a dinosaur's "attack")
const DEFEND_TIME := 9.0      # game-seconds a pig keeps at a hunter
const WARY := 6.0             # meters (and twice the hunter's girth) kept from a carnivore that is not hunting
const BOLT_REACH := 9.0       # meters (and the runner's girth) within which a big animal running past sets them off
const BUTT_REACH := 12.0      # meters between two males that take each other on
const BUTT_CYCLE := 3.0       # game-seconds: back off, turn, and run at each other
const WALLOW_REACH := 70.0    # meters a herd of pigs goes for a wallow
const CARRION_CLEAR := 10.0   # meters: a pig goes to a dinosaur's carcass only with no dinosaur this near it
const COMPANY_REACH := 20.0   # meters: a grown plant-eating dinosaur this near is company (it sees further)
const COMPANY_SIGHT := 1.25   # how much further a herd with such company sees a hunter
const BOLT_WITH := 14.0       # meters within which a plant-eating dinosaur running sets it running too
const GUARD_SEEK := 90.0      # meters the herd's oldest looks for an armed dinosaur to graze beside
const GUARD_FED := 0.4        # hunger above which the herd's oldest no longer leads it to an armed dinosaur
const GUARD_GRASS := 0.5      # pasture the ground beside it must have
const SHADE_REACH := 6        # cells a goat looks for shade in at midday
const PEOPLE_SHY := 7.0       # meters a goat keeps from you on foot (a pig 2 more, both 3 more while you walk)
const CURIOUS_LOOK := 14.0    # meters from which a curious goat comes over to you when you stand still
const NIGHT_HUNGER := 0.7       # in a reserve's night, hunger that gets one up to graze
const WILD_WARY := 30.0       # in a nature reserve: meters at which one that sees you (standing) bolts, less crouched or prone
const TRAFFIC := 14.0         # meters from a moving vehicle that has them step off its way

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
var dead := false:
	set(value):
		dead = value
		changes += 1
## Bumped whenever one's `dead` is written: `Livestock.count` keeps its answers until this moves.
static var changes := 0
var lonely := false           # a carcass in the wild with nothing alive near it (`Livestock` says)
var vulture_t := 0.0          # game-seconds the vultures have had it to themselves
var _carrion: Node3D          # the carcass a pig is eating of: a goat's or a dinosaur's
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
var _center := Vector3.INF    # the middle of the herd, as it last saw it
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
var _water_age := 0.0         # game-seconds it has been making for this bank
var _bad_water := Vector2i(-1, -1)   # the last bank it gave up on
const WATER_PATIENCE := 90.0
var _idle := 0.0              # game-seconds standing, not yet applied
var wins := 0                 # contests with other males won (saved)
var mud := 0.0                # 1 out of a wallow, drying off over half a day
var lie := 0.0                # as drawn: 0 standing .. 1 lying down
var _hops := 0                # how many animals the alarm it is running from passed through
var _foe: Dinosaur            # the hunter it stands up to, the carnivore it keeps clear of, the giant it makes way for
var _defend_t := 0.0
var _rest_t := 0.0            # game-seconds more of a rest, a wallow or a watch
var _rival: Stock             # the male it is butting heads with
var _bout := 0.0
var _rounds := 3
var _rushing := false
var _clashed_in := -1
var clashes := 0
var _butt_cool := 0.0
var _wallow_cool := 0.0
var _pool_t := 0.0            # the herd's oldest: game-seconds until it leads them to a wallow again
var _dread_t := 0.0
var _bedded := false          # the herd's oldest has chosen tonight's ground
var _company := 1.0           # COMPANY_SIGHT with a plant-eating dinosaur near, else 1
var _bolter := Vector3.INF    # where a plant-eating dinosaur bolting close by is running from
var _sheltered := false       # the herd's oldest has taken them into cover from this storm
var _guard_t := 0.0           # the herd's oldest: game-seconds until it looks for armed company again
var _curious_cool := 0.0      # game-seconds before it comes over to you again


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
	_butt_cool = rng.randf_range(60.0, 240.0)
	_pool_t = rng.randf_range(0.0, 120.0)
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
		"watch": return "Keeping watch for the herd"
		"wallow": return "Wallowing in the mud"
		"butt": return "Butting heads with %s" % (_rival.display_name if is_instance_valid(_rival) else "a rival")
		"defend": return "Standing up to %s" % (_foe.display_name if is_instance_valid(_foe) else "a carnivore")
		"wary": return "Keeping clear of %s" % (_foe.display_name if is_instance_valid(_foe) else "a carnivore")
		"aside": return "Making way for %s" % (_foe.display_name if is_instance_valid(_foe) else "a dinosaur")
		"shelter": return "Sheltering from the storm"
		"shade": return "Resting in the shade"
		"shy": return "Keeping away from you"
		"curious": return "Curious about you"
		"traffic": return "Getting out of the way of a vehicle"
	if state == "rest" and kind == "goat" and not Game.livestock.night():
		return "Lying down, chewing the cud"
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
		if attacker is Dinosaur and Game.wildlife != null:
			Game.wildlife.note_kill(attacker, kind)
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
	if why.begins_with("killed by") and Game.livestock != null:
		Game.livestock.mark_kill(position, region)
	if Game.livestock != null:
		Game.livestock.died(self)


## Something frightening at `from` (a hunt, gunfire): run from it for a while.
func scare(from: Vector3, time := 6.0) -> void:
	_threat = from
	_scare_t = maxf(_scare_t, time)
	_hops = 0


## Lying down: resting or wallowing, and still.
func lying() -> bool:
	return not dead and state in ["rest", "wallow", "shade"] and speed < 0.05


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
		# All the time since the last decision: far from the camera a step can
		# be longer than half a second, and age and needs must not fall behind.
		var t := minf(0.5 - _think, 5.0)
		_think = 0.5
		_decide(t)
	_contact(dt)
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
	# In a storm they huddle.
	var stormy := Game.events != null and Game.events.is_stormy()
	if stormy:
		spread *= 0.6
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
	var center := position
	var lead: Stock = self
	for o: Stock in kin:
		center += o.position
		if o.adult() and o.male != male:
			mates = true
		if o.age > lead.age or (o.age == lead.age and o.number < lead.number):
			lead = o
	center /= float(herd)
	_center = center
	if not male and adult() and mates and hunger <= BREED_NEED and thirst <= BREED_NEED:
		breed_t += days
		if breed_t >= float(data["breed"]):
			breed_t = 0.0
			stock.birth(self)
	# A hunt close by, or a fright, and the whole herd goes.
	_scare_t -= dt
	_butt_cool -= dt
	_wallow_cool -= dt
	_curious_cool -= dt
	mud = maxf(0.0, mud - days * 2.0)
	_look_round(stock)
	# One with its head up sees further than one with its nose in the grass,
	# and the one keeping watch further still.
	var sight := float(data["alarm"]) * (1.6 if state == "watch" else (0.85 if head_down else 1.3)) * _company
	var hunter := stock.hunter_near(position, sight)
	if hunter != Vector3.INF:
		if not _stand_up(stock.hunter_at(position, sight)):
			_threat = hunter
			_scare_t = 2.0
			_hops = 0
	elif state != "defend":
		_hear_alarm(kin)
		if _scare_t <= 0.5 and _bolter != Vector3.INF:
			# A dinosaur of the plains running: whatever it saw, they go too.
			_threat = _bolter
			_scare_t = 2.0
			_hops = 1
	if state == "defend" and _defending(dt):
		return
	if _scare_t > 0.0:
		_end_bout()
		state = "flee"
		_goal = Vector3.INF
		_route.clear()
		_hold = 0.0
		head_down = false
		return
	if state == "flee":
		state = "graze"
		_wait = 2.0
	if state == "butt" and _butting(dt):
		return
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
		_lead(dt)
	var from_herd := Vector2(center.x - position.x, center.z - position.z).length()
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
		# The bank it was making for is no bank any more (the ground there was
		# raised or the pond filled in), or it stands there and cannot drink, or
		# it has been at it too long: it gives that bank up and looks again
		# (Matt, 2026-12-11: a goat froze where its water had been until it died).
		if _water.x >= 0:
			_water_age += dt
			var there := position.distance_to(map.cell_center(_water)) < 1.6
			if not _by_water(_water) or there or _water_age > WATER_PATIENCE:
				_bad_water = _water
				_water = Vector2i(-1, -1)
				_goal = Vector3.INF
				_route.clear()
				_water_t = 0.0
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
		if _carrion != null and (not is_instance_valid(_carrion) or _carrion.is_queued_for_deletion() or Livestock.meat_on(_carrion) <= 0.05):
			_carrion = null
		if _carrion == null:
			_carrion_t -= dt
			if _carrion_t <= 0.0:
				_carrion_t = 2.0
				_carrion = stock.carrion(self)
		if _carrion != null:
			state = "scavenge"
			var body := (_carrion as Dinosaur).girth() if _carrion is Dinosaur else 0.0
			if position.distance_to(_carrion.position) < 2.0 + body:
				_goal = Vector3.INF
				_route.clear()
				head_down = true
				var kg := minf(Livestock.meat_on(_carrion), minf(hunger, days / MEAL_DAYS) * SCAVENGE_KG)
				Livestock.take_meat(_carrion, kg)
				hunger = maxf(0.0, hunger - kg / SCAVENGE_KG)
				if hunger <= 0.05:
					_carrion = null
					state = "graze"
					_wait = 2.0
				return
			var side := float(number) * 2.4
			if _goal != Vector3.INF and _goal.distance_to(_carrion.position) < 2.0:
				return
			if _head_for(_carrion.position + Vector3(sin(side), 0, cos(side)) * (1.1 + body), hunger > 0.8) or _head_for(_carrion.position, hunger > 0.8):
				return
			_carrion = null
		if state == "scavenge":
			state = "graze"
	if _keep_clear(stock):
		return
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
		if not _head_for(center, from_herd > spread * 2.2):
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
	if stock.night() and (not Game.dark() or (hunger < NIGHT_HUNGER and thirst < SEEK_WATER)):
		# A reserve's night is long: real hunger or thirst gets one up.
		state = "rest"
		head_down = false
		return
	if stormy and hunger < 0.5 and thirst < SEEK_WATER:
		state = "shelter"
		head_down = false
		return
	# A rest, a wallow or a turn on watch runs its time unless it gets hungry or thirsty.
	if state in ["rest", "wallow", "watch", "shade"]:
		_rest_t -= dt
		if _rest_t > 0.0 and hunger < 0.6 and thirst < SEEK_WATER:
			head_down = false
			if state == "wallow":
				mud = 1.0
			return
		if state == "wallow":
			_wallow_cool = stock.rng.randf_range(200.0, 400.0)
		_wait = 0.5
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
		if _pastime(kin):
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
	# New ground is somewhere else: a look that finds the best where the herd
	# already is looks again.
	for i in 3:
		var best := _fresh_ground(_anchor, WANDER)
		if best != Vector3.INF and best.distance_to(_anchor) > 4.0:
			_anchor = best
			return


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
		# Nor where one of them was killed lately.
		s -= stock.dread_at(p, r) * 10.0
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
				and map.fence_between(c, q) <= 0.0 and not (Game.reserve and map.sea[map.idx_v(q)] == 1):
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
		if c.distance_squared_to(_bad_water) <= 4 or not _by_water(c):
			continue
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
	_water_age = 0.0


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


## Whether a step of `reach` meters along `d` keeps it, nose and all, on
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


## How much of its speed it still has (Matt, 2026-12-11: the very old and the
## weakened slow down, so hunters take them; ours): from 1 down to 0.6 over the
## last fifth of its life, to 0.55 at no health, 0.8 starving or parched.
func vigor() -> float:
	var old := lerpf(1.0, 0.6, clampf((age / maxf(0.01, life) - 0.8) / 0.2, 0.0, 1.0))
	var hurt := lerpf(0.55, 1.0, clampf(health / 0.6, 0.0, 1.0))
	var weak := 0.8 if maxf(hunger, thirst) >= 0.95 else 1.0
	return minf(old, minf(hurt, weak))


func _move(dt: float) -> void:
	var want := 0.0
	var dir := Vector3.ZERO
	var flee := state == "flee"
	if flee:
		var away := Vector3(position.x - _threat.x, 0, position.z - _threat.z)
		if away.length() < 0.1:
			away = Vector3(sin(heading), 0, cos(heading))
		dir = away.normalized()
		# They bolt together: each leans toward the middle of the herd.
		if herd > 1 and _center != Vector3.INF:
			var to_herd := Vector3(_center.x - position.x, 0, _center.z - position.z)
			if to_herd.length() > 2.0 and to_herd.normalized().dot(dir) > -0.5:
				dir = (dir + to_herd.normalized() * 0.7).normalized()
		want = float(data["run"]) * lerpf(0.7, 1.0, growth)
	elif _goal != Vector3.INF:
		var charge := state == "defend" or (state == "butt" and _rushing)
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
			want = float(data["run"]) if charge else float(data["walk"]) * (2.6 if _trot else 1.0)
			# Eases up as it arrives (a charge does not).
			if _route.is_empty() and not charge:
				want *= clampf(to.length() / 1.2, 0.45, 1.0)
	want *= vigor()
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
		mother.number if mother != null and is_instance_valid(mother) and not mother.dead else -1, wins]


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
	wins = int(row[18]) if row.size() > 18 else 0
	meat = full_meat()
	display_name = "%s %d" % [data["name"], number]


# --- With others (2026-12-11) ------------------------------------------------

## Herd mates bolting close by set it running too, from the same hunter: the
## alarm passes from the one that saw it through RELAY_HOPS more at most.
func _hear_alarm(kin: Array[Stock]) -> void:
	var src: Stock = null
	var best := RELAY_HOPS
	for o in kin:
		if o.state == "flee" and o._scare_t > 0.5 and o._threat != Vector3.INF and o._hops < best \
				and o.position.distance_squared_to(position) < RELAY_REACH * RELAY_REACH:
			src = o
			best = o._hops
	if src != null and (_scare_t <= 0.5 or src._hops + 1 < _hops):
		_threat = src._threat
		_scare_t = 2.0
		_hops = src._hops + 1


## A pig stands up to a small hunter after it or one of its herd (a sow only
## for herself and her own young) instead of running. True if it does.
func _stand_up(h: Dinosaur) -> bool:
	if h == null or not data.get("tusks", false) or not adult() or health < 0.45:
		return false
	if state == "defend" and _foe == h:
		return true
	if h.weight_kg() > GUARD_MASS or not is_instance_valid(h._target) or not (h._target is Stock):
		return false
	var prey := h._target as Stock
	if prey != self and (prey.band != band or prey.region != region):
		return false
	if not male and prey != self and prey.mother != self:
		return false
	_end_bout()
	state = "defend"
	_foe = h
	_defend_t = DEFEND_TIME
	_scare_t = 0.0
	head_down = false
	return true


## Goes on at the hunter, or gives it up: then it runs like the rest.
func _defending(dt: float) -> bool:
	_defend_t -= dt
	var f: Dinosaur = _foe if is_instance_valid(_foe) else null
	var on := f != null and is_instance_valid(f) and not f.dead and not f.carried and f.state == Dinosaur.State.HUNT
	if on and _defend_t > 0.0 and health >= 0.3 and position.distance_to(f.position) < 30.0:
		_head_for(f.position, true)
		return true
	state = "graze"
	_foe = null
	_goal = Vector3.INF
	_route.clear()
	if on:
		_threat = f.position
		_scare_t = 2.0
		_hops = 0
	return false


## What happens on touching another: a pig's tusks in the hunter it stands up
## to, two males' heads meeting. Every step, not every decision.
func _contact(dt: float) -> void:
	if state == "defend":
		if is_instance_valid(_foe) and not _foe.dead and _flat(position, _foe.position) < 1.0 + _foe.girth() + 0.5 * size():
			_foe.take_damage(GORE * dt, self)
		return
	if state != "butt" or not is_instance_valid(_rival):
		return
	var o: Stock = _rival if is_instance_valid(_rival) else null
	var gap := _flat(position, o.position)
	if _rushing and gap < 0.55 * (size() + o.size()) + 0.35:
		# Heads meet: both stop dead and stand a moment.
		for a: Stock in [self, o]:
			a._rushing = false
			a._clashed_in = int(a._bout / BUTT_CYCLE)
			a._goal = Vector3.INF
			a._route.clear()
			a.speed = 0.0
			a.clashes += 1
		if Game.fx != null and close:
			Game.fx.dust((position + o.position) * 0.5 + Vector3(0, 0.3, 0), 0.4)
	elif not _rushing and speed < 0.05 and _goal == Vector3.INF:
		# Squares up to him.
		var diff := wrapf(atan2(o.position.x - position.x, o.position.z - position.z) - heading, -PI, PI)
		heading = wrapf(heading + clampf(diff, -3.0 * dt, 3.0 * dt), -PI, PI)
		rotation.y = heading


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## A big animal coming its way, one running past, or a carnivore that is not
## hunting: it gets out of the way, bolts or keeps its distance. True if it
## is busy with that.
func _keep_clear(stock: Livestock) -> bool:
	if state in ["aside", "wary"]:
		if _goal != Vector3.INF and is_instance_valid(_foe) and not _foe.dead:
			return true
		state = "graze"
		_foe = null
	if state in ["shy", "traffic", "curious"]:
		# A curious one walking over thinks again when you start to move.
		if _goal != Vector3.INF and not (state == "curious" and Game.player != null and (Game.player as Player).moving):
			return true
		if state == "curious" and _rest_t > 0.0 and _people_near() and not (Game.player as Player).moving:
			# Stands and looks at you a while.
			_rest_t -= 0.5
			var pl: Player = Game.player
			heading = lerp_angle(heading, atan2(pl.position.x - position.x, pl.position.z - position.z), 0.6)
			rotation.y = heading
			head_down = false
			return true
		state = "graze"
	var map := Game.map
	for it: Variant in stock.dinos_near(position, 26.0):
		var d := it as Dinosaur
		if d.state == Dinosaur.State.SLEEP or d._in_water():
			continue
		var off := Vector3(position.x - d.position.x, 0, position.z - d.position.z)
		var dist := off.length()
		var g := d.girth()
		if dist > 26.0 or map.region_of(d.cell()) != region:
			continue
		if dist < 0.05:
			off = Vector3(sin(heading), 0, cos(heading))
			dist = 1.0
		var away := off / dist
		var walk := float(d.data["walk_speed"])
		# Something big running close by: they bolt from it.
		if d._speed > walk * 1.5 and dist < BOLT_REACH + g * 2.5 and (d.is_carnivore() or g > 0.9):
			_threat = d.position
			_scare_t = 2.5
			_hops = 0
			state = "flee"
			_goal = Vector3.INF
			_route.clear()
			head_down = false
			return true
		# A carnivore that is not after them: kept at a distance.
		var clear := WARY + g * 2.0
		if d.is_carnivore() and d.growth > 0.3 and d.state != Dinosaur.State.DOZE and dist < clear:
			if _head_for(position + away * (clear - dist + 3.0), dist < clear * 0.5):
				state = "wary"
				_foe = d
				return true
		# A big animal walking at it: out of its way, to the side it is on.
		if d._speed > 0.3 and dist < g * 2.0 + 3.0:
			var fwd := Vector3(sin(d._heading), 0, cos(d._heading))
			if fwd.dot(away) > 0.3:
				var side := Vector3(fwd.z, 0, -fwd.x)
				if side.dot(off) < 0.0:
					side = -side
				var step := g * 2.0 + 3.0 - absf(side.dot(off))
				if _head_for(position + side * step, true) or _head_for(position - side * step, true):
					state = "aside"
					_foe = d
					return true
	return _people(map)


## An idle moment in the day: a pig by the water wallows, one of a herd goes
## on watch if none is, a full goat lies down to chew the cud, and a grown
## billy may take on another. True if it took one up.
func _pastime(kin: Array[Stock]) -> bool:
	var stock := Game.livestock
	var rng := stock.rng
	if mother != null:
		return false
	if kind == "goat" and _midday() and hunger < 0.35 and thirst < 0.5 and rng.randf() < 0.3:
		var shade := _shade_near(SHADE_REACH)
		if shade != Vector3.INF and (_flat(shade, position) < 0.8 or _head_for(shade, false)):
			state = "shade"
			_rest_t = rng.randf_range(30.0, 60.0)
			head_down = false
			return true
	if data.get("wallow", false) and _midday() and _wallow_cool <= 0.0 and hunger < 0.55 and thirst < 0.6 and _fresh_bank(cell()):
		state = "wallow"
		_rest_t = rng.randf_range(25.0, 45.0)
		mud = 1.0
		head_down = false
		return true
	if herd >= WATCH_HERD and adult() and hunger < 0.6 and rng.randf() < 0.5:
		var watched := false
		for o in kin:
			if o.state == "watch":
				watched = true
				break
		if not watched:
			state = "watch"
			_rest_t = rng.randf_range(4.0, 9.0)
			head_down = false
			return true
	if data.get("butt", false) and male and adult() and _butt_cool <= 0.0 and hunger < 0.5 and thirst < 0.5 and health > 0.6:
		for o in kin:
			# Its partner need only not have had a bout lately (a failed look
			# leaves 30 s, a bout three minutes or more), or two would miss each other.
			if o.male and o.adult() and o.state == "graze" and o._butt_cool < 60.0 and o.health > 0.6 \
					and o.position.distance_squared_to(position) < BUTT_REACH * BUTT_REACH:
				var rounds := rng.randi_range(2, 4)
				_start_bout(o, rounds)
				o._start_bout(self, rounds)
				return true
		_butt_cool = 30.0
	if kind == "goat" and hunger < 0.15 and rng.randf() < 0.15:
		state = "rest"
		_rest_t = rng.randf_range(20.0, 40.0)
		head_down = false
		return true
	return false


static func _midday() -> bool:
	return Game.day_time > 0.36 and Game.day_time < 0.62


func _start_bout(o: Stock, rounds: int) -> void:
	_rival = o
	state = "butt"
	_bout = 0.0
	_rounds = rounds
	_rushing = false
	_clashed_in = -1
	_butt_cool = Game.livestock.rng.randf_range(180.0, 360.0)
	_goal = Vector3.INF
	_route.clear()
	head_down = false


## A decision in a bout: back off and square up, then run at him with the
## head down (`_contact` has them meet). False once it is over.
func _butting(dt: float) -> bool:
	var o: Stock = _rival if is_instance_valid(_rival) else null
	if o == null or not is_instance_valid(o) or o.dead or o.state != "butt" or o._rival != self or o.region != region:
		_end_bout()
		return false
	_bout += dt
	if _bout >= _rounds * BUTT_CYCLE:
		if number < o.number:
			_settle_bout(o)
		return true
	var away := Vector3(position.x - o.position.x, 0, position.z - o.position.z)
	away = away.normalized() if away.length() > 0.05 else Vector3(sin(heading + PI), 0, cos(heading + PI))
	var round_now := int(_bout / BUTT_CYCLE)
	if fmod(_bout, BUTT_CYCLE) < 1.6:
		_rushing = false
		head_down = false
		if _flat(position, o.position) < 3.2:
			var mid := (position + o.position) * 0.5
			if not _head_for(mid + away * 1.9, false):
				_goal = Vector3.INF
	elif _clashed_in != round_now:
		_rushing = true
		if not _head_for(o.position, true):
			_end_bout()
			return false
		head_down = true
	return true


func _settle_bout(o: Stock) -> void:
	var rng := Game.livestock.rng
	var mine := health * (1.0 + 0.1 * mini(wins, 5)) * rng.randf_range(0.8, 1.2) * (1.0 + minf(age, 10.0) * 0.02)
	var theirs := o.health * (1.0 + 0.1 * mini(o.wins, 5)) * rng.randf_range(0.8, 1.2) * (1.0 + minf(o.age, 10.0) * 0.02)
	var winner := self if mine >= theirs else o
	var loser := o if winner == self else self
	winner.wins += 1
	winner._end_bout()
	loser._end_bout()
	# The loser walks off a way.
	var away := Vector3(loser.position.x - winner.position.x, 0, loser.position.z - winner.position.z)
	if away.length() > 0.05 and loser._head_for(loser.position + away.normalized() * 8.0, false):
		loser.state = "move"


func _end_bout() -> void:
	if state == "butt":
		state = "graze"
	_rival = null
	_rushing = false
	head_down = false


## The herd's oldest: before dark it takes them to ground for the night (goats
## up a rise, pigs into cover); at midday pigs to a wallow; and away from
## ground where one of them was killed.
func _lead(dt: float) -> void:
	var stock := Game.livestock
	var t := Game.day_time
	if t > 0.86 and t < 0.93:
		if not _bedded:
			_bedded = true
			var bed := _bed_ground()
			if bed != Vector3.INF:
				_anchor = bed
	elif t > 0.1 and t < 0.8:
		_bedded = false
	_dread_t -= dt
	if _dread_t <= 0.0:
		_dread_t = 3.0
		if stock.dread_at(_anchor, region) > 0.2:
			# The least dreaded of a few looks.
			var best := Vector3.INF
			var best_dread := INF
			for k in 4:
				var g := _fresh_ground(position, WANDER * 2)
				if g == Vector3.INF:
					continue
				var dread := stock.dread_at(g, region)
				if dread < best_dread:
					best_dread = dread
					best = g
				if dread <= 0.05:
					break
			if best != Vector3.INF:
				_anchor = best
				_lead_t = maxf(_lead_t, 60.0)
	# A storm: into the trees.
	if Game.events != null and Game.events.is_stormy():
		if not _sheltered:
			_sheltered = true
			var cover := _cover_near(10)
			if cover != Vector3.INF:
				_anchor = cover
				_lead_t = maxf(_lead_t, 60.0)
	else:
		_sheltered = false
	# With a carnivore about, beside an armed dinosaur: the hunter keeps off it.
	_guard_t -= dt
	if _guard_t <= 0.0:
		_guard_t = stock.rng.randf_range(40.0, 70.0)
		# Only a herd that is not hungry, and only onto grass: armored herds graze
		# their ground bare, and a herd led there again and again starves.
		if hunger < GUARD_FED and stock.carnivore_in(region):
			var g := stock.guard_near(_anchor, region, GUARD_SEEK)
			if g != null and _flat(g.position, _anchor) > 14.0:
				var a := stock.rng.randf() * TAU
				var c := Game.map.world_to_cell(g.position + Vector3(sin(a), 0, cos(a)) * (g.girth() * 2.0 + 8.0))
				if Game.map.in_bounds(c) and Game.map.is_walkable(c) and Game.map.region_of(c) == region \
						and stock.pasture(c) >= GUARD_GRASS:
					_anchor = Game.map.cell_center(c)
					_lead_t = maxf(_lead_t, 50.0)
	_pool_t -= dt
	if data.get("wallow", false) and _midday() and _pool_t <= 0.0 and hunger < 0.5 and thirst < SEEK_WATER:
		_pool_t = stock.rng.randf_range(240.0, 420.0)
		var bank := _bank_near(WALLOW_REACH)
		if bank.x >= 0:
			_anchor = Game.map.cell_center(bank)
			_lead_t = maxf(_lead_t, 90.0)


func _bed_ground(cover := false) -> Vector3:
	var map := Game.map
	var stock := Game.livestock
	var rng := stock.rng
	var here := map.world_to_cell(_anchor if _anchor != Vector3.INF else position)
	var best := Vector3.INF
	var best_s := -INF
	for k in 8:
		var c := here + Vector2i(rng.randi_range(-WANDER, WANDER), rng.randi_range(-WANDER, WANDER))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != region or map.building_at(c) != null:
			continue
		var p := map.cell_center(c)
		var s := rng.randf() + stock.pasture(c) * 2.0 - stock.dread_at(p, region) * 10.0
		if float(data["hill"]) > 0.0 and not cover:
			s += Game.terrain.height_at(p.x, p.z) * 0.6
		else:
			s += map.tree_fraction(c, 2) * 12.0
		if s > best_s:
			best_s = s
			best = p
	return best


## Whether fresh water (not the sea, not under a bridge) lies beside `c`.
func _fresh_bank(c: Vector2i) -> bool:
	var map := Game.map
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var q := c + d
		if map.in_bounds(q) and map.water[map.idx_v(q)] != 0 and map.bridge[map.idx_v(q)] == 0 and map.sea[map.idx_v(q)] != 1:
			return true
	return false


## The nearest bank of fresh water in its region within `reach` meters (x < 0: none).
func _bank_near(reach: float) -> Vector2i:
	var map := Game.map
	var best := Vector2i(-1, -1)
	var best_d := reach * reach
	for i in map.fresh_shore.get(region, PackedInt32Array()):
		var c := map.cell_of(i)
		var p := map.cell_center(c)
		var dist := Vector2(p.x - position.x, p.z - position.z).length_squared()
		if dist < best_d and map.is_walkable(c):
			best_d = dist
			best = c
	return best


# --- The weather, people and the dinosaurs about (2026-12-11) ---------------

## The dinosaurs close by: a grown plant-eater in sight is company (it sees a
## hunter first, so they see further), and one of them bolting sets them off.
func _look_round(stock: Livestock) -> void:
	_company = 1.0
	_bolter = Vector3.INF
	var map := Game.map
	for it: Variant in stock.dinos_near(position, COMPANY_REACH):
		var d := it as Dinosaur
		if d.is_carnivore() or d.growth < 0.5 or d._in_water():
			continue
		var gap := _flat(position, d.position)
		if gap > COMPANY_REACH or map.region_of(d.cell()) != region:
			continue
		if d.state != Dinosaur.State.SLEEP:
			_company = COMPANY_SIGHT
		if d.state == Dinosaur.State.FLEE and gap < BOLT_WITH + d.girth() and d._speed > float(d.data["walk_speed"]):
			# What it runs from lies behind it.
			_bolter = d.position - Vector3(sin(d._heading), 0, cos(d._heading)) * 8.0


## The best cover from the weather within `r` cells of it: the thickest trees,
## the nearer the better (INF: no trees).
func _cover_near(r: int) -> Vector3:
	var map := Game.map
	var here := cell()
	var best := Vector3.INF
	var best_s := 0.0
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var c := here + Vector2i(dx, dz)
			if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != region or map.building_at(c) != null:
				continue
			var trees := map.tree_fraction(c, 1)
			if trees <= 0.0:
				continue
			var s := trees * 10.0 - sqrt(float(dx * dx + dz * dz)) * 0.15
			if best == Vector3.INF or s > best_s:
				best_s = s
				best = map.cell_center(c)
	return best


## The nearest shade within `r` cells: ground it can stand on under trees.
func _shade_near(r: int) -> Vector3:
	var map := Game.map
	var here := cell()
	var best := Vector3.INF
	var best_d := INF
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var c := here + Vector2i(dx, dz)
			if not map.in_bounds(c) or map.tree[map.idx_v(c)] == 0 or map.region_of(c) != region:
				continue
			var p := map.cell_center(c)
			var dist := float(dx * dx + dz * dz)
			if dist < best_d and _ok(p):
				best_d = dist
				best = p
	return best


## Whether you are on foot near it, where it can reach you.
func _people_near() -> bool:
	var pl: Player = Game.player
	var reach := (WILD_WARY if Game.reserve else CURIOUS_LOOK) + 4.0
	if pl == null or not pl.exposed() or _flat(position, pl.position) > reach:
		return false
	return Game.map.region_of(Game.map.world_to_cell(pl.position)) == region


## You on foot, and vehicles driving by. Some goats come over to look at you
## when you stand still, the rest keep their distance; anything moves off a
## moving vehicle's way. True if it is busy with that.
func _people(map: ParkMap) -> bool:
	var stock := Game.livestock
	if _people_near():
		var pl: Player = Game.player
		var gap := _flat(position, pl.position)
		# In a nature reserve they are wild game: one that sees you runs, and
		# its herd with it. How far off it sees you goes by your stance
		# (`Player.noticed_by`: crouched about half, prone under a third).
		if Game.reserve:
			if pl.noticed_by(position + Vector3(0, 0.8, 0), WILD_WARY):
				_threat = pl.position
				_scare_t = 4.0
				_hops = 0
				state = "flee"
				_goal = Vector3.INF
				_route.clear()
				head_down = false
				return true
			return false
		var shy := PEOPLE_SHY + (2.0 if kind == "pig" else 0.0) + (3.0 if pl.moving else 0.0)
		if kind == "goat" and number % 3 == 0 and not pl.moving and _curious_cool <= 0.0 and gap > 3.5 and gap < CURIOUS_LOOK:
			var to := Vector3(pl.position.x - position.x, 0, pl.position.z - position.z) / gap
			if _head_for(pl.position - to * 2.5, false):
				state = "curious"
				_rest_t = stock.rng.randf_range(6.0, 10.0)
				_curious_cool = stock.rng.randf_range(80.0, 140.0)
				return true
		if gap < shy:
			var away := Vector3(position.x - pl.position.x, 0, position.z - pl.position.z)
			away = away / gap if gap > 0.05 else Vector3(sin(heading), 0, cos(heading))
			if _head_for(position + away * (shy - gap + 4.0), gap < 4.0 and pl.moving):
				state = "shy"
				return true
	if Game.staff == null:
		return false
	for v in Game.staff.vehicles:
		if not is_instance_valid(v) or absf(v._speed) < 2.0:
			continue
		var off := Vector3(position.x - v.position.x, 0, position.z - v.position.z)
		var dist := off.length()
		if dist > TRAFFIC or dist < 0.05:
			continue
		# Off to the side it is on, away from the line the vehicle drives.
		var fwd := v.global_transform.basis.z.normalized()
		fwd.y = 0.0
		var side := Vector3(fwd.z, 0, -fwd.x)
		if side.dot(off) < 0.0:
			side = -side
		if fwd.dot(off) < -2.0:
			continue          # it is past them
		var clear := v.drive.width * 0.5 + 4.0 if v.drive != null else 5.0
		if absf(side.dot(off)) > clear:
			continue          # already off its line
		if _head_for(position + side * (clear - absf(side.dot(off)) + 2.0), dist < 9.0) or _head_for(position + off / dist * 6.0, true):
			state = "traffic"
			return true
	return false
