class_name Stock
extends Node3D
## One head of livestock: a goat or a pig (`kind`, data in `KINDS`), let out by
## a Livestock Feeder or born in the park. It lives in a herd: grazes with the
## others of its kind, follows the oldest to new ground, keeps its young
## beside it, bolts with the rest when a hunter comes for any of them, breeds
## (see `Livestock`), and once killed lies as a carcass with `meat` kilograms
## on it until that is eaten or it spoils.
##
## A thin object over a row of numbers in the native library (`Animals`,
## docs/perf/animals.md). Its place, heading, needs and what it is doing live
## in the row, and the fields below that are properties read and write it.
## Each tick the library moves every animal and looks about for each one
## whose half-second is up (`AnimalKernel.stock_sense`: its herd, the hunters
## and dinosaurs in sight, the water and grass where it stands), and what the
## animal then does is decided here (`_choose`) from what the library saw.
## `Livestock` runs the tick and draws them (one MultiMesh per kind, filled by
## the library).
##
## The node is kept where the row is, so `position` is true for everyone
## else, and a `position` set by other code is taken in at the next tick
## (`place` does it at once). The places it is going to or keeping to (`_goal`,
## `_anchor`, `_threat`, `_center`) are flat: x and z, with y 0.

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

const WATER_PATIENCE := 90.0  # game-seconds it makes for one bank before it looks for another

var row := -1                 # its row in the native library (`Animals.stock`), -1 once let go
var _k: AnimalKernel = Animals.K
var kind := "goat":
	set(value):
		kind = value
		data = KINDS[value]
		_pig = value == "pig"
		_k.sset(row, Animals.S_KIND, float(Animals.KIND_IDS[value]))
var data: Dictionary = KINDS["goat"]
var _pig := false
var number := 0:
	set(value):
		number = value
		_k.sset(row, Animals.S_NUMBER, float(value))
var display_name := "a goat"
var male := false:
	set(value):
		male = value
		_k.sput(row, Animals.SF_MALE, int(value))
var born := false             # in the park, not let out by a feeder
var feeder: Building          # the feeder that let it out, while that stands
var mother: Stock:
	set(value):
		mother = value
		_k.sset(row, Animals.S_MOTHER, float(value.row) if value != null else -1.0)
var mother_number := -1    # hers in a save, until Livestock.from_dict finds her again
var dead := false:
	set(value):
		dead = value
		changes += 1
		_k.sput(row, Animals.SF_DEAD, int(value))
## Bumped whenever one's `dead` is written: `Livestock.count` keeps its answers until this moves.
static var changes := 0
var lonely := false           # a carcass in the wild with nothing alive near it (`Livestock` says)
var vulture_t := 0.0          # game-seconds the vultures have had it to themselves
var _carrion: Node3D          # the carcass a pig is eating of: a goat's or a dinosaur's
var _carrion_t := 0.0
var meat := 45.0
var cause := ""               # what killed it
var by_hand := false          # released by hand in a nature reserve (not saved)
var life := 12.0:             # days in the park it will live (saved)
	set(value):
		life = value
		_k.sset(row, Animals.S_LIFE, value)
var band := 0:                # the herd it belongs to (0: none yet; `Livestock._band`)
	set(value):
		band = value
		_k.sset(row, Animals.S_BAND, float(value))
var mates := false            # an adult of the other sex among them
var breed_t := 0.0            # days in a herd since her last young
var dry := false              # it looked for water and can reach none
var region := -2:             # the exhibit or country it is in (as it last looked)
	set(value):
		region = value
		_k.sset(row, Animals.S_REGION, float(value))

# --- In the row ---------------------------------------------------------------

var age: float:               # days in the park
	get:
		return _k.sget(row, Animals.S_AGE)
	set(value):
		_k.sset(row, Animals.S_AGE, value)
var growth: float:            # 0 newborn .. 1 adult
	get:
		return _k.sget(row, Animals.S_GROWTH)
	set(value):
		_k.sset(row, Animals.S_GROWTH, value)
var health: float:
	get:
		return _k.sget(row, Animals.S_HEALTH)
	set(value):
		_k.sset(row, Animals.S_HEALTH, value)
var hunger: float:            # 0 full .. 1 empty stomach (the young are suckled)
	get:
		return _k.sget(row, Animals.S_HUNGER)
	set(value):
		_k.sset(row, Animals.S_HUNGER, value)
var thirst: float:            # 0 .. 1 parched
	get:
		return _k.sget(row, Animals.S_THIRST)
	set(value):
		_k.sset(row, Animals.S_THIRST, value)
var herd: int:                # itself and those of its herd nearby
	get:
		return int(_k.sget(row, Animals.S_HERD))
	set(value):
		_k.sset(row, Animals.S_HERD, float(value))
## graze, move, follow, rejoin, flee, rest, water, drink, forage, ... (`Animals.STATES`; a number in the row).
var state: String:
	get:
		return Animals.STATES[int(_k.sget(row, Animals.S_STATE))]
	set(value):
		_k.sset(row, Animals.S_STATE, float(Animals.state_code(value)))
var head_down: bool:
	get:
		return _k.sflag(row, Animals.SF_HEAD_DOWN) != 0
	set(value):
		_k.sput(row, Animals.SF_HEAD_DOWN, int(value))
## Set from outside it faces that way at once (the library turns it step by step).
var heading: float:
	get:
		return _k.sget(row, Animals.S_HEADING)
	set(value):
		_k.sset(row, Animals.S_HEADING, value)
		_k.sset(row, Animals.S_PHEADING, value)
var speed: float:
	get:
		return _k.sget(row, Animals.S_SPEED)
	set(value):
		_k.sset(row, Animals.S_SPEED, value)
var phase: float:
	get:
		return _k.sget(row, Animals.S_PHASE)
	set(value):
		_k.sset(row, Animals.S_PHASE, value)
var head: float:              # how far down its head is, as drawn (eased)
	get:
		return _k.sget(row, Animals.S_HEAD)
	set(value):
		_k.sset(row, Animals.S_HEAD, value)
var lie: float:               # as drawn: 0 standing .. 1 lying down
	get:
		return _k.sget(row, Animals.S_LIE)
	set(value):
		_k.sset(row, Animals.S_LIE, value)
var mud: float:               # 1 out of a wallow, drying off over half a day
	get:
		return _k.sget(row, Animals.S_MUD)
	set(value):
		_k.sset(row, Animals.S_MUD, value)
var _goal: Vector3:           # where it is going (INF: nowhere)
	get:
		return _k.spair(row, Animals.S_GOAL_X, Animals.SF_GOAL)
	set(value):
		if value == Vector3.INF:
			_k.stock_stop(row)
		else:
			_k.spair_set(row, Animals.S_GOAL_X, Animals.SF_GOAL, value.x, value.z, 1)
var _anchor: Vector3:         # the ground its herd is grazing
	get:
		return _k.spair(row, Animals.S_ANCHOR_X, Animals.SF_ANCHOR)
	set(value):
		_k.spair_set(row, Animals.S_ANCHOR_X, Animals.SF_ANCHOR, value.x, value.z, int(value != Vector3.INF))
var _threat: Vector3:         # what it runs from
	get:
		return _k.spair(row, Animals.S_THREAT_X, Animals.SF_THREAT)
	set(value):
		_k.spair_set(row, Animals.S_THREAT_X, Animals.SF_THREAT, value.x, value.z, int(value != Vector3.INF))
var _center: Vector3:         # the middle of the herd, as it last saw it
	get:
		return _k.spair(row, Animals.S_CENTER_X, Animals.SF_CENTER)
	set(value):
		_k.spair_set(row, Animals.S_CENTER_X, Animals.SF_CENTER, value.x, value.z, int(value != Vector3.INF))
var _bolter: Vector3:         # where a plant-eating dinosaur bolting close by is running from
	get:
		return _k.spair(row, Animals.S_BOLTER_X, Animals.SF_BOLTER)
	set(value):
		_k.spair_set(row, Animals.S_BOLTER_X, Animals.SF_BOLTER, value.x, value.z, int(value != Vector3.INF))
var _trot: bool:
	get:
		return _k.sflag(row, Animals.SF_TROT) != 0
	set(value):
		_k.sput(row, Animals.SF_TROT, int(value))
var _planned: bool:           # a way round has been looked for, for this goal
	get:
		return _k.sflag(row, Animals.SF_PLANNED) != 0
	set(value):
		_k.sput(row, Animals.SF_PLANNED, int(value))
var _rushing: bool:           # running at its rival in a bout
	get:
		return _k.sflag(row, Animals.SF_RUSHING) != 0
	set(value):
		_k.sput(row, Animals.SF_RUSHING, int(value))
var _scare_t: float:
	get:
		return _k.sget(row, Animals.S_SCARE_T)
	set(value):
		_k.sset(row, Animals.S_SCARE_T, value)
var _hops: int:               # how many animals the alarm it is running from passed through
	get:
		return int(_k.sget(row, Animals.S_HOPS))
	set(value):
		_k.sset(row, Animals.S_HOPS, float(value))
var _stuck: float:            # game-seconds it has made no headway
	get:
		return _k.sget(row, Animals.S_STUCK)
	set(value):
		_k.sset(row, Animals.S_STUCK, value)
var _side: float:
	get:
		return _k.sget(row, Animals.S_SIDE)
	set(value):
		_k.sset(row, Animals.S_SIDE, value)
var _think: float:            # game-seconds to its next decision
	get:
		return _k.sget(row, Animals.S_THINK)
	set(value):
		_k.sset(row, Animals.S_THINK, value)
var _company: float:          # COMPANY_SIGHT with a plant-eating dinosaur near, else 1
	get:
		return _k.sget(row, Animals.S_COMPANY)
	set(value):
		_k.sset(row, Animals.S_COMPANY, value)

# --- What only its decisions use ------------------------------------------------

var _wait := 1.0
var _lead_t := 0.0
var _dead_time := 0.0
var _hold := 0.0              # game-seconds it stays put after giving up a goal
var _water := Vector2i(-1, -1)    # the bank it is making for
var _water_t := 0.0           # game-seconds until it looks for water again
var _water_age := 0.0         # game-seconds it has been making for this bank
var _bad_water := Vector2i(-1, -1)   # the last bank it gave up on
var wins := 0                 # contests with other males won (saved)
var _foe: Dinosaur            # the hunter it stands up to, the carnivore it keeps clear of, the giant it makes way for
var _defend_t := 0.0
var _rest_t := 0.0            # game-seconds more of a rest, a wallow or a watch
var _rival: Stock             # the male it is butting heads with
var _bout := 0.0
var _rounds := 3
var _clashed_in := -1
var clashes := 0
var _butt_cool := 0.0
var _wallow_cool := 0.0
var _pool_t := 0.0            # the herd's oldest: game-seconds until it leads them to a wallow again
var _dread_t := 0.0
var _bedded := false          # the herd's oldest has chosen tonight's ground
var _sheltered := false       # the herd's oldest has taken them into cover from this storm
var _guard_t := 0.0           # the herd's oldest: game-seconds until it looks for armed company again
var _curious_cool := 0.0      # game-seconds before it comes over to you again
## Left from when each animal stepped itself and kept its own way round (the
## library holds the route now): tests still write them.
var _route: Array[Vector3] = []
var close := true
var owed := 0.0
var near_camera := true
var _idle := 0.0


func _init() -> void:
	row = Animals.add_stock(self)
	_k.sset(row, Animals.S_LIFE, life)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		Animals.drop_stock(self)
		row = -1


func setup(k: String, c: Vector2i, from: Building, rng: RandomNumberGenerator) -> void:
	kind = k
	feeder = from
	male = rng.randf() < 0.5
	place(_mid(c) + Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)))
	heading = rng.randf() * TAU
	life = rng.randf_range(float(data["life"][0]), float(data["life"][1]))
	_side = 1.0 if rng.randf() < 0.5 else -1.0
	_think = rng.randf() * 0.5
	_wait = rng.randf_range(1.0, 4.0)
	_lead_t = rng.randf_range(30.0, 90.0)
	_butt_cool = rng.randf_range(60.0, 240.0)
	_pool_t = rng.randf_range(0.0, 120.0)
	meat = full_meat()


## Puts it on the ground at `p`, at once (it is not drawn walking there).
func place(p: Vector3) -> void:
	p.y = Game.map.road_y(p.x, p.z)
	position = p
	_k.stock_place(row, p.x, p.y, p.z)
	Animals.stale = true


## The middle of cell `c`, flat.
static func _mid(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * Game.CELL, 0.0, (c.y + 0.5) * Game.CELL)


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
	if Game.livestock != null and Game.livestock.breed_pace() <= 0.0:
		return "Will not breed: the reserve's grass can feed no more goats and pigs."
	return "Will have %s in about %s." % [young, _days(float(data["breed"]) - breed_t)]


static func _days(d: float) -> String:
	if d < 0.75:
		return "half a day"
	var n := maxi(1, roundi(d))
	return "%d day%s" % [n, "" if n == 1 else "s"]


func take_damage(amount: float, attacker: Node) -> void:
	if dead:
		return
	var left := health - amount / (float(data["hp"]) * lerpf(0.4, 1.0, growth))
	health = left
	if left <= 0.0:
		if attacker is Dinosaur and Game.wildlife != null:
			Game.wildlife.note_kill(attacker, kind)
		_perish("killed by %s" % attacker.display_name if attacker is Dinosaur else "shot")


func _perish(why: String) -> void:
	# What it weighs now, before the row is marked.
	var kg := full_meat()
	dead = true
	_k.stock_die(row)
	meat = kg * (0.6 if why == "starved" else 1.0)
	cause = why
	if why.begins_with("killed by") and Game.livestock != null:
		Game.livestock.mark_kill(position, region)
	if Game.livestock != null:
		Game.livestock.died(self)


## Something frightening at `from` (a hunt, gunfire): run from it for a while.
func scare(from: Vector3, time := 6.0) -> void:
	_k.stock_scare(row, from.x, from.z, time)


## Lying down: resting or wallowing, and still.
func lying() -> bool:
	if dead:
		return false
	var st := int(_k.sget(row, Animals.S_STATE))
	return (st == Animals.ST_REST or st == Animals.ST_WALLOW or st == Animals.ST_SHADE) and speed < 0.05


func remove() -> void:
	if Game.livestock != null:
		Game.livestock.forget(self)
	if Game.selected == self:
		Game.select(null)
	# Its row at once: nothing counts it from now on.
	Animals.drop_stock(self)
	row = -1
	queue_free()


## How long this carcass must lie alone before its vultures are on it, and how many come.
func vulture_wait() -> float:
	return VULTURE_WAIT + float((number * 37) % VULTURE_STAGGER)


func vulture_count() -> int:
	return 1 + (number / 2) % 2


## `dt` game-seconds of a carcass: vultures come down on one left alone in
## the wild and strip it, and what is left spoils.
func rot(dt: float) -> void:
	_dead_time += dt
	if lonely:
		vulture_t += dt
		if vulture_t > vulture_wait():
			meat -= VULTURE_RATE * dt
	else:
		vulture_t = 0.0
	if meat <= 0.05 or _dead_time > Game.DAY_LENGTH * SPOIL_DAYS:
		remove()


## `dt` game-seconds of its life, by itself: for a test that steps one animal
## (the game steps them all at once, `Livestock._step`).
func step(dt: float) -> void:
	if dead:
		rot(dt)
		return
	if row < 0:
		return
	var stock := Game.livestock
	Animals.refresh()
	stock._moment()
	var rec := _k.stock_sense_row(row, dt, 0)
	if rec.size() >= Animals.REC:
		_choose(rec, 0, stock)
	if row < 0 or dead:
		return
	_contact(dt)
	match _k.stock_move_row(row, dt):
		1: _plan()
		2: _gave_up()


## A decision now, `dt` game-seconds after its last (a test).
func _decide(dt: float) -> void:
	if dead or row < 0:
		return
	Animals.refresh()
	Game.livestock._moment()
	var rec := _k.stock_sense_row(row, dt, 1)
	if rec.size() >= Animals.REC:
		_choose(rec, 0, Game.livestock)


## What it does next, from what the library saw when it looked about for it:
## its record is the `Animals.REC` numbers of `recs` from `o` on (`Animals.R_...`).
## Its age, needs and herd have been brought up to now there; the fright of a
## hunter in sight or a herd mate bolting is already in its row.
func _choose(recs: PackedFloat64Array, o: int, stock: Livestock) -> void:
	var rf := int(recs[o + Animals.R_FLAGS])
	if rf & Animals.RF_OFF_MAP != 0:
		remove()
		return
	var k := _k
	var dt := recs[o + Animals.R_T]
	region = int(recs[o + Animals.R_REGION])
	if rf & Animals.RF_OLD != 0:
		_perish("died of old age")
		return
	if rf & Animals.RF_GROWING != 0:
		meat = full_meat()
	if rf & Animals.RF_DIED != 0:
		_perish("died of thirst" if rf & Animals.RF_DIED_THIRST != 0 else "starved")
		return
	var days := dt / Game.DAY_LENGTH
	var st := int(recs[o + Animals.R_STATE])
	var food := recs[o + Animals.R_HUNGER]       # its hunger and thirst, kept up with below
	var drink := recs[o + Animals.R_THIRST]
	var grown := rf & Animals.RF_ADULT != 0
	var going := rf & Animals.RF_GOAL != 0
	var spread: float = data["spread"]
	# In a storm they huddle.
	var stormy := stock.stormy
	if stormy:
		spread *= 0.6
	var n_herd := int(recs[o + Animals.R_HERD])
	# A big herd takes up more ground.
	var kin_full := rf & Animals.RF_KIN_FULL != 0
	if kin_full:
		spread *= 2.2
	mates = rf & Animals.RF_MATES != 0
	if not male and grown and mates and food <= BREED_NEED and drink <= BREED_NEED:
		breed_t += days * stock.breed_pace()
		if breed_t >= float(data["breed"]):
			breed_t = 0.0
			stock.birth(self)
	_butt_cool -= dt
	_wallow_cool -= dt
	_curious_cool -= dt
	# A hunt close by, or a fright, and the whole herd goes. A pig may stand up
	# to the hunter instead.
	var scare_t := recs[o + Animals.R_SCARE]
	if rf & Animals.RF_HUNTER != 0:
		if _stand_up(Animals.dino_of(int(recs[o + Animals.R_HUNTER]))):
			scare_t = 0.0
			st = Animals.ST_DEFEND
		else:
			k.stock_alarm(row, recs[o + Animals.R_HUNTER_X], recs[o + Animals.R_HUNTER_Z], 2.0, 0)
			scare_t = 2.0
	if st == Animals.ST_DEFEND:
		if _defending(dt):
			stock.busy(self)
			return
		st = Animals.ST_GRAZE
		going = false
		scare_t = k.sget(row, Animals.S_SCARE_T)
	if scare_t > 0.0:
		if st == Animals.ST_BUTT or _rival != null:
			_end_bout()
		k.stock_flee(row)
		_hold = 0.0
		return
	if st == Animals.ST_FLEE:
		st = Animals.ST_GRAZE
		k.sset(row, Animals.S_STATE, st)
		_wait = 2.0
	if st == Animals.ST_BUTT:
		if _butting(dt):
			stock.busy(self)
			return
		st = int(k.sget(row, Animals.S_STATE))
		going = k.sflag(row, Animals.SF_GOAL) != 0
	_hold -= dt
	# The herd grazes the ground its oldest member chose (the library has
	# handed it on): the oldest looks to where that is.
	var px := recs[o + Animals.R_X]
	var pz := recs[o + Animals.R_Z]
	var lead_me := rf & Animals.RF_LEAD != 0
	var from_anchor := recs[o + Animals.R_FROM_ANCHOR]
	if lead_me:
		_lead_t -= dt
		if _lead_t <= 0.0 and not stock.night_now:
			_lead_t = stock.rng.randf_range(50.0, 130.0)
			_new_ground()
		_lead(dt, food, drink)
		var ground := _anchor
		from_anchor = Vector2(ground.x - px, ground.z - pz).length()
	var from_herd := recs[o + Animals.R_FROM_HERD]
	# The young keep to their mother's side.
	if mother != null:
		if not is_instance_valid(mother) or mother.dead or recs[o + Animals.R_GROWTH] >= 1.0:
			mother = null
		else:
			var hers := mother.position
			var gap := position.distance_to(hers)
			if gap > 2.2 and mother.region == region and _hold <= 0.0:
				k.sset(row, Animals.S_STATE, Animals.ST_FOLLOW)
				# Its own place at her side, so it does not dither.
				var a := float(number) * 2.4
				if not _head_for(hers + Vector3(sin(a), 0, cos(a)) * 1.1, gap > 5.0):
					_head_for(hers, gap > 5.0)
				return
	# Water: it drinks where it stands by any, and sets out for the nearest
	# bank it can walk to once it is thirsty; the herd comes with its oldest.
	if drink > 0.02 and (st == Animals.ST_DRINK or drink > 0.3) and rf & Animals.RF_BY_WATER != 0:
		if st != Animals.ST_DRINK:
			k.stock_stop(row)
		dry = false
		if k.stock_drink(row, dt) <= 0.02:
			k.stock_pose(row, Animals.ST_GRAZE, -1)
			_water = Vector2i(-1, -1)
			_wait = 1.0
		return
	if st == Animals.ST_DRINK:
		st = Animals.ST_GRAZE
		k.sset(row, Animals.S_STATE, st)
	_water_t -= dt
	if drink > SEEK_WATER and _hold <= 0.0:
		if _water.x < 0 and _water_t <= 0.0:
			_find_water()
		# The bank it was making for is no bank any more (the ground there was
		# raised or the pond filled in), or it stands there and cannot drink, or
		# it has been at it too long: it gives that bank up and looks again
		# (Matt, 2026-12-11: a goat froze where its water had been until it died).
		if _water.x >= 0:
			_water_age += dt
			var at := _mid(_water)
			var there := Vector2(at.x - px, at.z - pz).length() < 1.6
			if there or _water_age > WATER_PATIENCE or not _by_water(_water):
				_bad_water = _water
				_water = Vector2i(-1, -1)
				k.stock_stop(row)
				going = false
				_water_t = 0.0
				_find_water()
		if _water.x >= 0:
			k.sset(row, Animals.S_STATE, Animals.ST_WATER)
			var bank := _mid(_water)
			if not going or _flat(_goal, bank) > 1.5:
				if not _head_for(bank, drink > 0.8):
					_water = Vector2i(-1, -1)
			if lead_me:
				_anchor = bank
			return
	# A hungry pig eats of a goat's carcass in sight (Matt, 2026-12-09).
	if _pig and mother == null and _hold <= 0.0 and (food > SCAVENGE_FROM or st == Animals.ST_SCAVENGE):
		if _carrion != null and (not is_instance_valid(_carrion) or _carrion.is_queued_for_deletion() or Livestock.meat_on(_carrion) <= 0.05):
			_carrion = null
		if _carrion == null:
			_carrion_t -= dt
			if _carrion_t <= 0.0:
				_carrion_t = 2.0
				_carrion = stock.carrion(self)
		if _carrion != null:
			st = Animals.ST_SCAVENGE
			k.sset(row, Animals.S_STATE, st)
			var body := (_carrion as Dinosaur).girth() if _carrion is Dinosaur else 0.0
			var lies := _carrion.position
			if position.distance_to(lies) < 2.0 + body:
				k.stock_stop(row)
				k.sput(row, Animals.SF_HEAD_DOWN, 1)
				var kg := minf(Livestock.meat_on(_carrion), minf(food, days / MEAL_DAYS) * SCAVENGE_KG)
				Livestock.take_meat(_carrion, kg)
				food = maxf(0.0, food - kg / SCAVENGE_KG)
				k.sset(row, Animals.S_HUNGER, food)
				if food <= 0.05:
					_carrion = null
					k.sset(row, Animals.S_STATE, Animals.ST_GRAZE)
					_wait = 2.0
				return
			var side := float(number) * 2.4
			if going and _flat(_goal, lies) < 2.0:
				return
			if _head_for(lies + Vector3(sin(side), 0, cos(side)) * (1.1 + body), food > 0.8) or _head_for(lies, food > 0.8):
				return
			_carrion = null
		if st == Animals.ST_SCAVENGE:
			st = Animals.ST_GRAZE
			k.sset(row, Animals.S_STATE, st)
	if _keep_clear(rf, st, going):
		return
	if st >= Animals.ST_WARY:
		st = int(k.sget(row, Animals.S_STATE))
	if _hold > 0.0:
		pass
	elif n_herd <= 1 and band != 0:
		# Alone: back to its herd, or to the nearest of its kind it can reach.
		var act := k.stock_rejoin(row, 80.0)
		if act != Animals.ACT_NONE:
			if act & Animals.ACT_PLAN != 0:
				_plan()
			return
	elif from_herd > spread * 1.3 and not kin_full:
		k.sset(row, Animals.S_STATE, Animals.ST_REJOIN)
		# The middle of the herd may be a pond or a shed: then the oldest.
		var trot := from_herd > spread * 2.2
		if not _head_for(Vector3(recs[o + Animals.R_CENTER_X], 0.0, recs[o + Animals.R_CENTER_Z]), trot):
			var to := Animals.stock_of(int(recs[o + (Animals.R_FIRST if lead_me else Animals.R_LEAD)]))
			if to != null:
				_head_for(to.position, trot)
		return
	elif from_anchor > spread * 1.6:
		k.sset(row, Animals.S_STATE, Animals.ST_MOVE)
		var ground := _anchor
		if not going or _flat(_goal, ground) > spread:
			if not _head_for(ground + _scatter(spread * 0.7), false) and not _head_for(ground, false):
				_anchor = position
		return
	if going:
		return
	# Not on top of one another, whatever herd the other is of.
	if rf & Animals.RF_CROWDED != 0:
		var act := k.stock_make_room(row)
		if act & Animals.ACT_MASK == Animals.ACT_MOVED:
			if act & Animals.ACT_PLAN != 0:
				_plan()
			return
		if act != Animals.ACT_NONE:
			st = Animals.ST_GRAZE
	if stock.night_now and (not stock.dark_now or (food < NIGHT_HUNGER and drink < SEEK_WATER)):
		# A reserve's night is long: real hunger or thirst gets one up.
		k.stock_pose(row, Animals.ST_REST, 0)
		return
	if stormy and food < 0.5 and drink < SEEK_WATER:
		k.stock_pose(row, Animals.ST_SHELTER, 0)
		return
	# A rest, a wallow or a turn on watch runs its time unless it gets hungry or thirsty.
	if st == Animals.ST_REST or st == Animals.ST_WALLOW or st == Animals.ST_WATCH or st == Animals.ST_SHADE:
		_rest_t -= dt
		if _rest_t > 0.0 and food < 0.6 and drink < SEEK_WATER:
			k.sput(row, Animals.SF_HEAD_DOWN, 0)
			if st == Animals.ST_WALLOW:
				k.sset(row, Animals.S_MUD, 1.0)
			return
		if st == Animals.ST_WALLOW:
			_wallow_cool = stock.rng.randf_range(200.0, 400.0)
		_wait = 0.5
	if st != Animals.ST_GRAZE:
		k.sset(row, Animals.S_STATE, Animals.ST_GRAZE)
	# Eating: head down on grass that has not been eaten off.
	var down := k.sflag(row, Animals.SF_HEAD_DOWN) != 0
	var grass := recs[o + Animals.R_PASTURE]
	if down and food > 0.1:
		food = k.stock_eat(row, days)
		if food >= 2.0:
			food -= 2.0
			_wait = 0.0       # nothing here
		grass = k.pasture(floori(px / Game.CELL), floori(pz / Game.CELL))
	if food > SEEK_GRASS and _hold <= 0.0 and grass < 0.08:
		var fresh := _fresh_ground(position, 10)
		if fresh != Vector3.INF and _head_for(fresh, false):
			k.sset(row, Animals.S_STATE, Animals.ST_FORAGE)
			if lead_me:
				_anchor = fresh
			return
	_wait -= dt
	if _wait <= 0.0:
		var rng := stock.rng
		if food > SEEK_GRASS and grass >= 0.08:
			k.sput(row, Animals.SF_HEAD_DOWN, 1)
			_wait = rng.randf_range(6.0, 12.0)
			return
		if _pastime(rf, n_herd, food, drink, grown):
			return
		if down and rng.randf() < 0.45:
			# Looks up and about.
			k.sput(row, Animals.SF_HEAD_DOWN, 0)
			_wait = rng.randf_range(1.5, 4.0)
		elif rng.randf() < 0.5:
			k.sput(row, Animals.SF_HEAD_DOWN, 1)
			_wait = rng.randf_range(4.0, 11.0)
		else:
			k.sput(row, Animals.SF_HEAD_DOWN, 0)
			_wait = rng.randf_range(2.0, 5.0)
			_head_for(position + _scatter(3.5), false)


func _scatter(r: float) -> Vector3:
	var rng := Game.livestock.rng
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * r
	return Vector3(sin(a) * d, 0, cos(a) * d)


## Sets out for `p`, straight there or round what is in the way. False if
## it is nowhere it can go.
func _head_for(p: Vector3, trot: bool) -> bool:
	var go := _k.stock_head_for(row, p.x, p.z, int(trot))
	if go == 2:
		_plan()
	return go != 0


## The oldest of a herd picks its next ground: somewhere it can stand in the
## same enclosure (or the same open country), where the grass is good, goats
## uphill, pigs down.
func _new_ground() -> void:
	# New ground is somewhere else: a look that finds the best where the herd
	# already is looks again.
	var ground := _anchor
	for i in 3:
		var best := _fresh_ground(ground, WANDER)
		if best != Vector3.INF and _flat(best, ground) > 4.0:
			_anchor = best
			return


## The best ground of a few looked at within `reach` cells of `from` (INF: none).
func _fresh_ground(from: Vector3, reach: int) -> Vector3:
	var map := Game.map
	var stock := Game.livestock
	var rng := stock.rng
	if from == Vector3.INF:
		from = position
	var here := map.world_to_cell(from)
	var r := map.region_of(cell())
	var best := Vector3.INF
	var best_s := -INF
	for k in 6:
		var c := here + Vector2i(rng.randi_range(-reach, reach), rng.randi_range(-reach, reach))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r or map.building_at(c) != null:
			continue
		var p := _mid(c)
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


## Whether open water it can drink lies beside cell `c`.
func _by_water(c: Vector2i) -> bool:
	return _k.by_water(c.x, c.y) != 0


## Picks the bank it will drink at: a near one in the region it lives in, not
## the very same cell as everyone else. None in reach: `dry`, and it looks
## again in a while.
func _find_water() -> void:
	var best := _k.stock_find_water(row, _bad_water.x, _bad_water.y)
	if best < 0:
		dry = true
		_water_t = 30.0
		return
	dry = false
	_water = Game.map.cell_of(best)
	_water_age = 0.0


## Whether it may stand at `p`: dry open ground in the region it lives in.
func _ok(p: Vector3) -> bool:
	return _k.stock_ok(row, p.x, p.z) != 0


## Whether it can walk straight from `a` to `b` (no fence, water or building between).
func _clear(a: Vector3, b: Vector3) -> bool:
	return _k.clear_line(a.x, a.z, b.x, b.z) != 0


## The way round to its goal, cell by cell, when the straight line is shut:
## the path finder's, handed to the library, which walks it.
func _plan() -> void:
	var goal := _goal
	if goal == Vector3.INF:
		return
	var map := Game.map
	var ids := map.dino_path(map.idx_v(cell()), map.idx_v(map.world_to_cell(goal)))
	if _k.stock_route(row, ids) == 0:
		_gave_up()


## It cannot get there: stays where it is for a while instead of pushing on.
func _give_up() -> void:
	_k.stock_stop(row)
	_gave_up()


## The library gave its goal up (no way, or it made no headway): the rest of that.
func _gave_up() -> void:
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


func to_row() -> Array:
	var ground := _anchor
	return [kind, snappedf(position.x, 0.01), snappedf(position.z, 0.01), snappedf(heading, 0.01), int(male), int(born),
		snappedf(age, 0.001), snappedf(growth, 0.001), snappedf(health, 0.001), snappedf(breed_t, 0.001), number,
		snappedf(ground.x, 0.1) if ground != Vector3.INF else -1.0, snappedf(ground.z, 0.1) if ground != Vector3.INF else -1.0,
		snappedf(hunger, 0.001), snappedf(thirst, 0.001), band, snappedf(life, 0.01),
		mother.number if mother != null and is_instance_valid(mother) and not mother.dead else -1, wins]


func from_row(saved: Array) -> void:
	kind = String(saved[0])
	place(Vector3(float(saved[1]), 0, float(saved[2])))
	heading = float(saved[3])
	male = int(saved[4]) == 1
	born = int(saved[5]) == 1
	age = float(saved[6])
	growth = float(saved[7])
	health = float(saved[8])
	breed_t = float(saved[9])
	number = int(saved[10])
	if float(saved[11]) >= 0.0:
		_anchor = Vector3(float(saved[11]), 0, float(saved[12]))
	if saved.size() > 14:
		hunger = float(saved[13])
		thirst = float(saved[14])
	if saved.size() > 15:
		band = int(saved[15])
	if saved.size() > 16:
		life = float(saved[16])
	else:
		# An older save: a life of its kind's length, by its number.
		var span: Array = data["life"]
		life = maxf(age + 1.0, lerpf(float(span[0]), float(span[1]), fmod(float(int(saved[10])) * 0.618, 1.0)))
	mother_number = int(saved[17]) if saved.size() > 17 else -1
	wins = int(saved[18]) if saved.size() > 18 else 0
	meat = full_meat()
	display_name = "%s %d" % [data["name"], number]


# --- With others (2026-12-11) ------------------------------------------------

## A pig stands up to a small hunter after it or one of its herd (a sow only
## for herself and her own young) instead of running. True if it does.
func _stand_up(h: Dinosaur) -> bool:
	if h == null or not data.get("tusks", false) or not adult() or health < 0.45:
		return false
	if int(_k.sget(row, Animals.S_STATE)) == Animals.ST_DEFEND and _foe == h:
		return true
	if h.weight_kg() > GUARD_MASS or not is_instance_valid(h._target) or not (h._target is Stock):
		return false
	var prey := h._target as Stock
	if prey != self and (prey.band != band or prey.region != region):
		return false
	if not male and prey != self and prey.mother != self:
		return false
	_end_bout()
	_k.stock_pose(row, Animals.ST_DEFEND, 0)
	_foe = h
	_defend_t = DEFEND_TIME
	_k.sset(row, Animals.S_SCARE_T, 0.0)
	Game.livestock.busy(self)
	return true


## Goes on at the hunter, or gives it up: then it runs like the rest.
func _defending(dt: float) -> bool:
	_defend_t -= dt
	var f: Dinosaur = _foe if is_instance_valid(_foe) else null
	var on := f != null and not f.dead and not f.carried and f.state == Dinosaur.State.HUNT
	if on and _defend_t > 0.0 and health >= 0.3 and position.distance_to(f.position) < 30.0:
		_head_for(f.position, true)
		return true
	_k.stock_pose(row, Animals.ST_GRAZE, -1)
	_foe = null
	_k.stock_stop(row)
	if on:
		_k.stock_alarm(row, f.position.x, f.position.z, 2.0, 0)
	return false


## What happens on touching another: a pig's tusks in the hunter it stands up
## to, two males' heads meeting. Every tick while it stands up to a hunter or
## is in a bout (`Livestock.busy`): false once it is in neither.
func _contact(dt: float) -> bool:
	if dead or row < 0:
		return false
	var st := int(_k.sget(row, Animals.S_STATE))
	if st == Animals.ST_DEFEND:
		if is_instance_valid(_foe) and not _foe.dead and _flat(position, _foe.position) < 1.0 + _foe.girth() + 0.5 * size():
			_foe.take_damage(GORE * dt, self)
		return true
	if st != Animals.ST_BUTT or not is_instance_valid(_rival):
		return false
	var o: Stock = _rival
	var here := position
	var his := o.position
	var gap := _flat(here, his)
	var rushing := _rushing
	if rushing and gap < 0.55 * (size() + o.size()) + 0.35:
		# Heads meet: both stop dead and stand a moment.
		for a: Stock in [self, o]:
			a._rushing = false
			a._clashed_in = int(a._bout / BUTT_CYCLE)
			a._k.stock_stop(a.row)
			a.speed = 0.0
			a.clashes += 1
		if Game.fx != null and Game.livestock.in_close(here):
			Game.fx.dust((here + his) * 0.5 + Vector3(0, 0.3, 0), 0.4)
	elif not rushing and speed < 0.05 and _k.sflag(row, Animals.SF_GOAL) == 0:
		# Squares up to him.
		var facing := _k.sget(row, Animals.S_HEADING)
		var diff := wrapf(atan2(his.x - here.x, his.z - here.z) - facing, -PI, PI)
		_k.sset(row, Animals.S_HEADING, wrapf(facing + clampf(diff, -3.0 * dt, 3.0 * dt), -PI, PI))
	return true


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## A big animal coming its way, one running past, or a carnivore that is not
## hunting: it gets out of the way, bolts or keeps its distance (the library
## looks at the dinosaurs about it: `stock_keep_clear`). Then you on foot and
## vehicles. True if it is busy with that. `rf` are its record's flags, `st`
## its state and `going` whether it has a goal.
func _keep_clear(rf: int, st: int, going: bool) -> bool:
	var k := _k
	if st == Animals.ST_ASIDE or st == Animals.ST_WARY:
		if going and is_instance_valid(_foe) and not _foe.dead:
			return true
		k.sset(row, Animals.S_STATE, Animals.ST_GRAZE)
		_foe = null
	elif st == Animals.ST_SHY or st == Animals.ST_TRAFFIC or st == Animals.ST_CURIOUS:
		var pl: Player = Game.player
		var moving := pl != null and pl.moving
		# A curious one walking over thinks again when you start to move.
		if going and not (st == Animals.ST_CURIOUS and moving):
			return true
		if st == Animals.ST_CURIOUS and _rest_t > 0.0 and rf & Animals.RF_PEOPLE != 0 and not moving:
			# Stands and looks at you a while.
			_rest_t -= 0.5
			var here := position
			k.sset(row, Animals.S_HEADING, lerp_angle(k.sget(row, Animals.S_HEADING), atan2(pl.position.x - here.x, pl.position.z - here.z), 0.6))
			k.sput(row, Animals.SF_HEAD_DOWN, 0)
			return true
		k.sset(row, Animals.S_STATE, Animals.ST_GRAZE)
	if rf & Animals.RF_DINO_NEAR != 0:
		var act := k.stock_keep_clear(row)
		var what := act & Animals.ACT_MASK
		if what != Animals.ACT_NONE:
			if what != Animals.ACT_BOLT:
				_foe = Animals.dino_of(act >> Animals.ACT_SHIFT)
			if act & Animals.ACT_PLAN != 0:
				_plan()
			return true
	return _people(rf)


## An idle moment in the day: a pig by the water wallows, one of a herd goes
## on watch if none is, a full goat lies down to chew the cud, and a grown
## billy may take on another. True if it took one up.
func _pastime(rf: int, n_herd: int, food: float, drink: float, grown: bool) -> bool:
	var stock := Game.livestock
	var rng := stock.rng
	var k := _k
	if mother != null:
		return false
	if not _pig and _midday() and food < 0.35 and drink < 0.5 and rng.randf() < 0.3:
		var shade := _shade_near(SHADE_REACH)
		if shade != Vector3.INF and (_flat(shade, position) < 0.8 or _head_for(shade, false)):
			k.stock_pose(row, Animals.ST_SHADE, 0)
			_rest_t = rng.randf_range(30.0, 60.0)
			return true
	if data.get("wallow", false) and _midday() and _wallow_cool <= 0.0 and food < 0.55 and drink < 0.6 and _fresh_bank(cell()):
		k.stock_pose(row, Animals.ST_WALLOW, 0)
		_rest_t = rng.randf_range(25.0, 45.0)
		k.sset(row, Animals.S_MUD, 1.0)
		return true
	if n_herd >= WATCH_HERD and grown and food < 0.6 and rng.randf() < 0.5:
		if rf & Animals.RF_WATCHED == 0:
			k.stock_pose(row, Animals.ST_WATCH, 0)
			_rest_t = rng.randf_range(4.0, 9.0)
			return true
	if data.get("butt", false) and male and grown and _butt_cool <= 0.0 and food < 0.5 and drink < 0.5 and health > 0.6:
		var here := position
		for r in k.stock_kin(row):
			# Its partner need only not have had a bout lately (a failed look
			# leaves 30 s, a bout three minutes or more), or two would miss each other.
			var other := Animals.stock_of(r)
			if other != null and other.male and other.adult() and int(k.sget(r, Animals.S_STATE)) == Animals.ST_GRAZE and other._butt_cool < 60.0 \
					and other.health > 0.6 and other.position.distance_squared_to(here) < BUTT_REACH * BUTT_REACH:
				var rounds := rng.randi_range(2, 4)
				_start_bout(other, rounds)
				other._start_bout(self, rounds)
				return true
		_butt_cool = 30.0
	if not _pig and food < 0.15 and rng.randf() < 0.15:
		k.stock_pose(row, Animals.ST_REST, 0)
		_rest_t = rng.randf_range(20.0, 40.0)
		return true
	return false


static func _midday() -> bool:
	return Game.day_time > 0.36 and Game.day_time < 0.62


func _start_bout(o: Stock, rounds: int) -> void:
	_rival = o
	_bout = 0.0
	_rounds = rounds
	_rushing = false
	_clashed_in = -1
	_butt_cool = Game.livestock.rng.randf_range(180.0, 360.0)
	_k.stock_stop(row)
	_k.stock_pose(row, Animals.ST_BUTT, 0)
	Game.livestock.busy(self)


## A decision in a bout: back off and square up, then run at him with the
## head down (`_contact` has them meet). False once it is over.
func _butting(dt: float) -> bool:
	var o: Stock = _rival if is_instance_valid(_rival) else null
	if o == null or o.dead or o.row < 0 or int(_k.sget(o.row, Animals.S_STATE)) != Animals.ST_BUTT or o._rival != self or o.region != region:
		_end_bout()
		return false
	_bout += dt
	if _bout >= _rounds * BUTT_CYCLE:
		if number < o.number:
			_settle_bout(o)
		return true
	var here := position
	var his := o.position
	var away := Vector3(here.x - his.x, 0, here.z - his.z)
	if away.length() > 0.05:
		away = away.normalized()
	else:
		var back := heading + PI
		away = Vector3(sin(back), 0, cos(back))
	var round_now := int(_bout / BUTT_CYCLE)
	if fmod(_bout, BUTT_CYCLE) < 1.6:
		_rushing = false
		_k.sput(row, Animals.SF_HEAD_DOWN, 0)
		if _flat(here, his) < 3.2:
			var mid := (here + his) * 0.5
			if not _head_for(mid + away * 1.9, false):
				_k.stock_stop(row)
	elif _clashed_in != round_now:
		_rushing = true
		if not _head_for(his, true):
			_end_bout()
			return false
		_k.sput(row, Animals.SF_HEAD_DOWN, 1)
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
	if int(_k.sget(row, Animals.S_STATE)) == Animals.ST_BUTT:
		_k.sset(row, Animals.S_STATE, Animals.ST_GRAZE)
	_rival = null
	_k.sput(row, Animals.SF_RUSHING, 0)
	_k.sput(row, Animals.SF_HEAD_DOWN, 0)


## The herd's oldest: before dark it takes them to ground for the night (goats
## up a rise, pigs into cover); at midday pigs to a wallow; and away from
## ground where one of them was killed. `food` and `drink` are its hunger and thirst.
func _lead(dt: float, food: float, drink: float) -> void:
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
		if stock.dreaded() and stock.dread_at(_anchor, region) > 0.2:
			# The least dreaded of a few looks.
			var best := Vector3.INF
			var best_dread := INF
			for i in 4:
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
	if stock.stormy:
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
		if food < GUARD_FED and stock.carnivore_in(region):
			var ground := _anchor
			var g := stock.guard_near(ground, region, GUARD_SEEK)
			if g != null and _flat(g.position, ground) > 14.0:
				var a := stock.rng.randf() * TAU
				var c := Game.map.world_to_cell(g.position + Vector3(sin(a), 0, cos(a)) * (g.girth() * 2.0 + 8.0))
				if Game.map.in_bounds(c) and Game.map.is_walkable(c) and Game.map.region_of(c) == region \
						and stock.pasture(c) >= GUARD_GRASS:
					_anchor = _mid(c)
					_lead_t = maxf(_lead_t, 50.0)
	_pool_t -= dt
	if data.get("wallow", false) and _midday() and _pool_t <= 0.0 and food < 0.5 and drink < SEEK_WATER:
		_pool_t = stock.rng.randf_range(240.0, 420.0)
		var bank := _bank_near(WALLOW_REACH)
		if bank.x >= 0:
			_anchor = _mid(bank)
			_lead_t = maxf(_lead_t, 90.0)


func _bed_ground(cover := false) -> Vector3:
	var map := Game.map
	var stock := Game.livestock
	var rng := stock.rng
	var ground := _anchor
	var here := map.world_to_cell(ground if ground != Vector3.INF else position)
	var best := Vector3.INF
	var best_s := -INF
	for k in 8:
		var c := here + Vector2i(rng.randi_range(-WANDER, WANDER), rng.randi_range(-WANDER, WANDER))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != region or map.building_at(c) != null:
			continue
		var p := _mid(c)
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
	return _k.fresh_bank(c.x, c.y) != 0


## The nearest bank of fresh water in its region within `reach` meters (x < 0: none).
func _bank_near(reach: float) -> Vector2i:
	var i := _k.stock_bank_near(row, reach)
	return Game.map.cell_of(i) if i >= 0 else Vector2i(-1, -1)


# --- The weather, people and the dinosaurs about (2026-12-11) ---------------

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
				best = _mid(c)
	return best


## The nearest shade within `r` cells: ground it can stand on under trees.
func _shade_near(r: int) -> Vector3:
	var i := _k.stock_shade_near(row, r)
	return _mid(Game.map.cell_of(i)) if i >= 0 else Vector3.INF


## You on foot, and vehicles driving by. Some goats come over to look at you
## when you stand still, the rest keep their distance; anything moves off a
## moving vehicle's way. True if it is busy with that. `rf` are its record's
## flags: whether you are in reach and a vehicle is close.
func _people(rf: int) -> bool:
	var stock := Game.livestock
	var here := position
	if rf & Animals.RF_PEOPLE != 0 and Game.player != null:
		var pl: Player = Game.player
		var yours := pl.position
		var gap := _flat(here, yours)
		# In a nature reserve they are wild game: one that sees you runs, and
		# its herd with it. How far off it sees you goes by your stance
		# (`Player.noticed_by`: crouched about half, prone under a third).
		if Game.reserve:
			if pl.noticed_by(here + Vector3(0, 0.8, 0), WILD_WARY):
				_k.stock_alarm(row, yours.x, yours.z, 4.0, 0)
				_k.stock_flee(row)
				return true
			return false
		var shy := PEOPLE_SHY + (2.0 if _pig else 0.0) + (3.0 if pl.moving else 0.0)
		if not _pig and number % 3 == 0 and not pl.moving and _curious_cool <= 0.0 and gap > 3.5 and gap < CURIOUS_LOOK:
			var to := Vector3(yours.x - here.x, 0, yours.z - here.z) / gap
			if _head_for(yours - to * 2.5, false):
				_k.sset(row, Animals.S_STATE, Animals.ST_CURIOUS)
				_rest_t = stock.rng.randf_range(6.0, 10.0)
				_curious_cool = stock.rng.randf_range(80.0, 140.0)
				return true
		if gap < shy:
			var away := Vector3(here.x - yours.x, 0, here.z - yours.z)
			if gap > 0.05:
				away = away / gap
			else:
				var facing := heading
				away = Vector3(sin(facing), 0, cos(facing))
			if _head_for(here + away * (shy - gap + 4.0), gap < 4.0 and pl.moving):
				_k.sset(row, Animals.S_STATE, Animals.ST_SHY)
				return true
	if rf & Animals.RF_VEHICLE == 0 or Game.staff == null:
		return false
	for v in Game.staff.vehicles:
		if not is_instance_valid(v) or absf(v._speed) < 2.0:
			continue
		var off := Vector3(here.x - v.position.x, 0, here.z - v.position.z)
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
		if _head_for(here + side * (clear - absf(side.dot(off)) + 2.0), dist < 9.0) or _head_for(here + off / dist * 6.0, true):
			_k.sset(row, Animals.S_STATE, Animals.ST_TRAFFIC)
			return true
	return false
