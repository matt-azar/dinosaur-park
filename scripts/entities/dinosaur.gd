class_name Dinosaur
extends Node3D
## An animal's needs, survival decisions and movement. DinoRoutine chooses
## what it does with the rest of the day.

enum State { IDLE, WANDER, TO_FOOD, EAT, TO_WATER, DRINK, HUNT, FLEE, RAMPAGE, SLEEP, DEAD,
	TO_REST, DOZE, WATCH, FOLLOW, GREET, PATROL, INVESTIGATE, TO_SWIM, SWIM, FISH, RETURN_BANK, WADE, FIGHT, AMBUSH,
	DEFEND, YIELD, SPAR, PLAY, WALLOW, BASK }
const STATE_NAMES: Array[String] = [
	"Resting", "Exploring", "Going to eat", "Eating", "Going to drink",
	"Drinking", "Hunting", "Fleeing", "Attacking a fence", "Tranquilized", "Dead",
	"Returning to its resting spot", "Dozing", "Keeping watch", "Following",
	"Exchanging calls", "Patrolling", "Investigating the ground", "Heading to the water", "Swimming", "Catching fish", "Swimming to shore", "Wading", "Fighting a rival", "Lunging from the water",
	"Defending its herd", "Waiting for its turn at the kill", "Sparring", "Playing", "Wallowing in the mud", "Basking in the sun",
]

var row := -1            # its row in the native library (`Animals.dinos`), -1 once let go
## The library's side of it (docs/perf/animals.md). Its place is the node's
## and the row's alike: the library walks it and takes in where other code
## puts the node. Hunger, thirst, health, age, growth, heading, speed and the
## timers below marked "row" are properties over the row, which the library
## steps for every dinosaur at once (`Herd`). What it must know at once of the
## rest (`state`, `dead`, `carried`, `sick`, `stalking`, `_target`) is written
## through by their setters.
var _k: AnimalKernel = Animals.K
var water_habitat: WaterHabitat
var routine: DinoRoutine
var species := ""
var data: Dictionary = {}
var carnivore := false     # data["diet"] == "carnivore", read thousands of times a frame
var display_name := ""
## The name the player gave it ("" = none: the species and its number).
var custom_name := ""
var number := 0
var variant := 0
var hunger: float:   # row
	get:
		return _k.dget(row, Animals.D_HUNGER)
	set(v):
		_k.dset(row, Animals.D_HUNGER, v)
var thirst: float:   # row
	get:
		return _k.dget(row, Animals.D_THIRST)
	set(v):
		_k.dset(row, Animals.D_THIRST, v)
var _thirst_warned := false
var comfort := 0.8
var health: float:   # row
	get:
		return _k.dget(row, Animals.D_HEALTH)
	set(v):
		_k.dset(row, Animals.D_HEALTH, v)
var growth: float:   # row: 0..1, hatchling to adult
	get:
		return _k.dget(row, Animals.D_GROWTH)
	set(v):
		_k.dset(row, Animals.D_GROWTH, v)
var hatched := false     # came out of an egg here (it started small), rather than arriving grown
## Its share of the newborn crowd bonus (Game.NEWBORN_WOW): a park's first
## hatchling of a species gets all of it, each one after ParkSim.EXTRA_DRAW of
## the one before (Matt, 2026-12-13: "Only the first unveiling of a species
## should give the full bonus"). Set when it hatches (`first_buzz`), saved.
var buzz := 1.0
var age: float:   # row: days
	get:
		return _k.dget(row, Animals.D_AGE)
	set(v):
		_k.dset(row, Animals.D_AGE, v)
var genome := 1.0:        # 0.5..1, fixed at hatching
	set(v):
		genome = v
		_set_life()
var life_factor := 1.0:   # this animal's natural lifespan relative to its species
	set(v):
		life_factor = v
		_set_life()
## Its own build and pace relative to its species (Matt, 2026-12-10: variation
## within a species, inherited). A bigger animal weighs more, takes more
## killing and eats more. `life_factor` is the third trait. In a reserve a
## hatchling gets its parents' (Wildlife.inherit).
var build := 1.0
var pace := 1.0
var sire := -1           # its father's number (reserve hatchlings)
const TRAIT_LOW := 0.8
const TRAIT_HIGH := 1.25
var sick := false:
	set(v):
		sick = v
		_k.dput(row, Animals.D_DFLAGS, Animals.DF_SICK, int(v))
var state := State.IDLE:
	set(v):
		state = v
		_k.dset(row, Animals.D_STATE, v)
var loose := false
var dead := false:
	set(value):
		dead = value
		changes += 1
		_k.dput(row, Animals.D_FLAGS, Animals.E_DEAD, int(value))
var carried := false:     # riding in a ranger jeep
	set(v):
		carried = v
		_k.dput(row, Animals.D_FLAGS, Animals.E_CARRIED, int(v))
var meat := 0.0                # kilograms of meat on its carcass, once dead (`Carcass`)
var cause_of_death := ""
var sleep_left := 0.0
## Tranquilizer darts (`dart`): the dose so far (1 puts it down), seconds
## until a full dose takes hold (-1: none working), how long it will sleep
## then, and whether it lies asleep from a dart (easy prey in a reserve,
## `Predation.takes`).
var dart_dose := 0.0
var dart_in := -1.0
var _dart_sleep := 0.0
var darted := false
## Last cell where this animal was safely inside an enclosure.
var home_cell := ParkMap.NO_CELL

var model: DinoModel
var _fx_t := 0.0
var _route: Array[Vector3] = []
var _route_version := -1
## Ways it gave up because its body could not walk them (tests read it).
var blocked_n := 0
var _goal_cell := ParkMap.NO_CELL
var _target = null:                 # Dinosaur, Visitor or Building, depending on state
	set(v):
		_target = v
		# The library hears of a goat or pig it hunts and of a dinosaur it makes for.
		var stock_row := -1
		var dino_row := -1
		if v != null and is_instance_valid(v):
			if v is Stock:
				stock_row = (v as Stock).row
			elif v is Dinosaur:
				dino_row = (v as Dinosaur).row
		_k.dino_target(row, stock_row, dino_row)
var _browse_tree := ParkMap.NO_CELL
var _food_kind := ""               # "feeder", "carcass", "goat" or "browse"
## Swimmers: kilograms of fish eaten less kilograms of goat, kept within a day's food
## either way. At or below zero it fishes for its next meal, above it hunts (half and half).
var fish_balance := 0.0
## Game-seconds it leaves fish alone after the water it fished came up empty
## (`WaterHabitat.fish_tick`): it eats meat meanwhile. Not saved.
var fish_poor := 0.0
## Shot in a leg (Matt, 2026-12-12: a leg hit slows them): 0..LAME_MAX, takes
## LAME_SLOW of that share off its speed (`vigor`) and shows as a limp
## (DinoModel.limp). It heals off at LAME_HEAL a game day. Saved.
var lame: float:   # row
	get:
		return _k.dget(row, Animals.D_LAME)
	set(v):
		_k.dset(row, Animals.D_LAME, v)
## Seconds left of the stumble after any bullet hit: it all but stops, then
## goes on (STAGGER, longer for a heavier blow).
var _stagger: float:   # row
	get:
		return _k.dget(row, Animals.D_STAGGER)
	set(v):
		_k.dset(row, Animals.D_STAGGER, v)
const FISH_POOR := 90.0
var _fish_misses := 0
var _fish_flash := 0.0             # game-seconds the last catch still shows in its jaws
var _fish_cell := ParkMap.NO_CELL  # the water a shore fisher is fishing
var flight: Flight                 # flyers only (species data "flies")
var _fly_check := false            # a new route to look at for flying
var stray_why := ""                # a flyer that strayed from its exhibit: "storm" or "fish" (Flight)
## A park's flyer out hunting wild goats and pigs (Flight "Hunting outside its
## exhibit"): the cell of its exhibit it flew out from (saved), NO_CELL at home.
var foray := ParkMap.NO_CELL
var carry: Stock = null            # the carcass it is flying home (not saved)
var _foray_t := 0.0                # game-seconds out
var _foray_rest := 0.0             # game-seconds before it looks for wild prey again
## When a hungry flyer over a fished-out pool may take off to fish elsewhere (Flight).
const STRAY_STATES := [State.IDLE, State.WANDER, State.TO_FOOD, State.TO_WATER, State.TO_REST, State.PATROL, State.INVESTIGATE, State.WATCH]
## What a flyer takes to the air for (Flight).
const FLY_STATES := [State.WANDER, State.TO_FOOD, State.TO_WATER, State.TO_REST, State.PATROL]
var _target_edge := ParkMap.NO_EDGE
var _timer := 0.0
var _think := 0.0
var _repath := 0.0
var _comfort_t := 0.0
var _heading: float:   # row
	get:
		return _k.dget(row, Animals.D_HEADING)
	set(v):
		_k.dset(row, Animals.D_HEADING, v)
var _speed: float:   # row
	get:
		return _k.dget(row, Animals.D_SPEED)
	set(v):
		_k.dset(row, Animals.D_SPEED, v)
var _dead_time := 0.0
var lonely := false                # a reserve's carcass with nothing alive near it (`Livestock` says)
var vulture_t := 0.0               # game-seconds the vultures have had it to themselves
const VULTURE_KG := 4.0            # kg of a carcass vultures eat a game-second
const CROWDED_ROT := 0.25          # how fast a reserve carcass spoils with animals beside it

## Days a carcass lies before it is gone: 0.75, and in a reserve a day more
## for every tonne of meat, at most three in all.
func spoil_days() -> float:
	if not Game.reserve:
		return 0.75
	return minf(3.0, 0.75 + weight_kg() * 0.5 / 1000.0)


## Kilograms of meat on its carcass when it dies: about half its weight.
func full_meat() -> float:
	return weight_kg() * Carcass.MEAT_SHARE


## The share of its meat still on it, 0..1.
func meat_share() -> float:
	return clampf(meat / maxf(0.01, full_meat()), 0.0, 1.0)


## A carcass sinks flatter as it is eaten, so how much is left shows.
func _show_meat() -> void:
	var k := lerpf(0.35, 1.0, meat_share())
	model.scale = Vector3(model._size * k, model._size * lerpf(0.8, 1.0, meat_share()), model._size)
var _look := Vector3.INF           # world point the head turns to
var _turn := 0.0                   # smoothed turning rate, for the model
## Male or female: in a reserve and, since 2026-12-13, in a park, they breed (Wildlife).
var male := false:
	set(v):
		male = v
		_k.dput(row, Animals.D_FLAGS, Animals.E_MALE, int(v))
## Nature reserve (Wildlife): its herd or pack (0: none yet), the herd it was
## driven from and may not rejoin, its mother's number, days toward a female's
## next clutch, days a beaten male keeps his head down, fights won.
var band := 0
var exile := 0
var mother := -1
var breed_t := 0.0
## Spayed or neutered (Matt, 2026-12-13: park dinosaurs breed unless they
## are): it neither lays nor sires. `spay_wanted`: the player asked for it and
## a ranger is to come and do it (`Staff`, job "spay"). Never in a reserve.
var sterile := false
var spay_wanted := false
## In a holding pen no guest can see into (`Exhibit.on_display`, set each
## time its exhibit's card is measured; not saved): guests pay it no heed and
## it draws none. Read it with `loose`: an animal out of its pen is seen.
var pen_hidden := false


## Out of every guest's sight in a holding pen: not loose, and not out
## hunting either (a Quetzalcoatlus's trip, Flight).
func in_hidden_pen() -> bool:
	return pen_hidden and not loose and foray == ParkMap.NO_CELL


var beaten: float:   # row
	get:
		return _k.dget(row, Animals.D_BEATEN)
	set(v):
		_k.dset(row, Animals.D_BEATEN, v)
var fight_cool: float:   # row
	get:
		return _k.dget(row, Animals.D_FIGHT_COOL)
	set(v):
		_k.dset(row, Animals.D_FIGHT_COOL, v)
var wins := 0
var kills := 0           # animals it has killed (reserve records, Wildlife.note_kill)
var _hunt_t := 0.0
var _hunt_rest: float:   # row
	get:
		return _k.dget(row, Animals.D_HUNT_REST)
	set(v):
		_k.dset(row, Animals.D_HUNT_REST, v)
var _prowl_t: float:   # row
	get:
		return _k.dget(row, Animals.D_PROWL_T)
	set(v):
		_k.dset(row, Animals.D_PROWL_T, v)
var _mom: Dinosaur
var _edge := 1.0                   # this fight's luck and strength
var _roar_t := 0.0
## Hunting at a walk, low and unseen, until it is near enough to rush or its
## prey has seen it (see "Stalking"). Never saved: a loaded hunt is a chase.
var stalking := false:
	set(v):
		stalking = v
		_k.dput(row, Animals.D_FLAGS, Animals.E_STALKING, int(v))
var _stalk_t := 0.0
## The kill a stronger animal drove it from, and for how long it keeps off it.
var _shunned: Object = null
var _shun_t: float:   # row
	get:
		return _k.dget(row, Animals.D_SHUN_T)
	set(v):
		_k.dset(row, Animals.D_SHUN_T, v)
var _struck_t: float:   # row: game-seconds since a defender last struck it
	get:
		return _k.dget(row, Animals.D_STRUCK_T)
	set(v):
		_k.dset(row, Animals.D_STRUCK_T, v)
var _think_n := 0                  # decisions made (some things are looked at only every few)
var _nest: Dictionary = {}         # the nest it is raiding
var _egg_t := 0.0
var _chorus_day := -1              # the day it last called at dusk
var _answer_t := -1.0              # game-seconds until it answers another's call


func _make_model() -> DinoModel:
	return DinoModel.new()


func setup(sp: String, pos: Vector3, num: int, genome_value := 1.0, growth_value := 1.0) -> void:
	species = sp
	data = Game.SPECIES[sp]
	carnivore = data["diet"] == "carnivore"
	changes += 1
	number = num
	routine = DinoRoutine.new(self)
	water_habitat = WaterHabitat.new()
	water_habitat.swims = bool(data.get("aquatic", false))
	if data.get("flies", false):
		flight = Flight.new()
	display_name = "%s #%d" % [data["name"], num]
	variant = num % DinoModel.VARIANTS
	genome = genome_value
	life_factor = Animals.rng.randf_range(0.85, 1.15)
	build = trait_of(sp, num, "build", 0.92, 1.08)
	pace = trait_of(sp, num, "pace", 0.94, 1.06)
	male = sex_of(sp, num)
	growth = growth_value
	hatched = growth_value < 1.0
	if hatched and not Game.reserve:
		buzz = first_buzz(sp)
	model = _make_model()
	add_child(model)
	model.build(sp, data, variant)
	model.bend_of = _drawn_bend
	_fill_row()
	Game.set_view_range(self)
	position = pos
	_heading = Animals.rng.randf() * TAU
	rotation.y = _heading
	_think = Animals.rng.randf()
	hunger = Animals.rng.randf_range(0.1, 0.3)
	thirst = Animals.rng.randf_range(0.1, 0.3)


## What the library must know of it that seldom changes: who it is, its
## speeds, how fast it hungers, thirsts and grows, how long it lives, and its
## size. After `setup`, a load, and when its traits are set (Wildlife.inherit).
func _fill_row() -> void:
	var k := _k
	k.dset(row, Animals.D_NUMBER, number)
	k.dput(row, Animals.D_FLAGS, Animals.E_CARNIVORE, int(carnivore))
	k.dput(row, Animals.D_FLAGS, Animals.E_MALE, int(male))
	k.dset(row, Animals.D_WALK, float(data["walk_speed"]))
	var run := float(data["run_speed"])
	if Game.reserve:
		run = Wildlife.run_speed(species, run)
	k.dset(row, Animals.D_RUN, run * pace)
	k.dset(row, Animals.D_MEAL, float(data["meal"]))
	k.dset(row, Animals.D_THIRST_RATE, float(data["thirst_rate"]) * (Wildlife.THIRST if Game.reserve else 1.0))
	k.dset(row, Animals.D_GROW, Wildlife.grow_days(species) if Game.reserve else Game.GROW_DAYS)
	k.dset(row, Animals.D_STARVE, Wildlife.STARVE_HUNTER if carnivore and float(data["mass"]) >= Wildlife.BIG_HUNTER else Wildlife.STARVE)
	k.dset(row, Animals.D_ARMED, float(float(data["defense"]) >= STAND))
	_set_life()
	_resize()
	Animals.stale = true


## Its days, for the library (`lifespan`).
func _set_life() -> void:
	if row >= 0 and not data.is_empty():
		_k.dset(row, Animals.D_LIFE, lifespan())


## Sizes the model to its growth and tells the library how wide it stands
## and how far its body reaches (`body()`, kept off the fences).
func _resize() -> void:
	if model == null:
		return
	model.set_size(size())
	_k.dset(row, Animals.D_GIRTH, girth())
	_k.dset(row, Animals.D_SHOWN, growth)
	var b := body()
	for i in b.size():
		_k.dset(row, Animals.D_TRUNK_FRONT + i, b[i])


## Its body against the fences at its size, meters (DinoModel.BODY): trunk
## ahead, behind and to each side, head ahead and to each side, tail behind
## and to each side, the neck's joint ahead and the tail's behind. To the
## side no more than SIDE_MOST.
func body() -> PackedFloat64Array:
	var out := PackedFloat64Array(DinoModel.BODY[String(data["model"])])
	var k := size()
	for i in out.size():
		out[i] *= k
	for i in [2, 4, 6]:
		out[i] = minf(out[i], SIDE_MOST)
	return out


## The most a body reaches to the side as far as fences go, meters: any
## animal fits a cell beside a fence, its middle 1 m from the fence's line
## less a high fence's 0.2 m half thickness, so the routes, banks and
## feeders by a fence are still its to use. A broad animal's flank may brush
## the fence by the rest of its width; its nose, tail and legs ahead and
## behind never pass one.
const SIDE_MOST := 0.75


## The most its neck and tail bend at their joints to keep off a fence,
## radians either way (animals.zig `BODY_BEND`): a long animal in a narrow
## strip of land or a corner turns with its neck and tail swung round, as a
## real one would, where a rigid body 16 m long could not turn at all. The
## bends are kept in its row from step to step (saved as "bend").
const BODY_BEND := 1.0


## The same as the library's shapes (map.zig `Shape`: front, back, half,
## round, pivot, angle, most each; animals.zig `bodyOf`), for
## `ParkMap.body_fence`: trunk, then neck and head (1), then tail (2), the
## neck and tail at their bends now.
func body_shapes() -> PackedFloat64Array:
	if _shapes.is_empty() or _shapes_at != size():
		var b := body()
		_shapes = PackedFloat64Array([b[0], b[1], b[2], 0.0, 0.0, 0.0, 0.0,
				b[3] - b[7], 0.0, b[4], 0.0, b[7], 0.0, BODY_BEND,
				0.0, b[5] - b[8], b[6], 0.0, -b[8], 0.0, BODY_BEND])
		_shapes_at = size()
	_shapes[12] = _k.dget(row, Animals.D_NECK_BEND)
	_shapes[19] = _k.dget(row, Animals.D_TAIL_BEND)
	return _shapes


var _shapes := PackedFloat64Array()
var _shapes_at := 0.0


## DinoModel.bend_of: the angle its neck (1) or tail (2) is drawn at where
## it is drawn now, from the bend the library keeps it at as far toward
## `want` (the drawing's own swing) as stays off the fences.
func _drawn_bend(which: int, want: float) -> float:
	if Game.map == null:
		return want
	# No fence within its reach at its last step: drawn as it swings.
	var seen: float = _k.dget(row, Animals.D_FENCE_SEEN)
	if seen == 1.0:
		return want
	# Far off (POSE_FULL), the bend the library keeps it at, clear of them.
	if _lod > 1 and seen > 1.0:
		return _k.dget(row, Animals.D_NECK_BEND if which == 1 else Animals.D_TAIL_BEND)
	var at := global_position
	return Game.map.body_bend(at.x, at.z, global_rotation.y, body_shapes(), which, want)


## Moves it by (dx, dz) and turns it to `heading`, as far as its body clears
## the fences on the way, its neck and tail bending as they do in its walk
## (animals.zig `bodyTo`, the same step as the library's walk): for what
## moves it outside that walk (wading, swimming, a lunge from the water, a
## nudge, facing something). The share of the move made.
func body_move(dx: float, dz: float, heading: float) -> float:
	var f: float = _k.dino_body_move(row, position.x, position.z, dx, dz, heading)
	position.x += dx * f
	position.z += dz * f
	return f


## A park saved before 2026-12-13 counted lives in years (a Tyrannosaurus
## lived about 11,000 days), so its animals' ages are far past the reserve's
## lifespans they have now: each is put a fifth to a half of the way through
## its new life (by its number, so they do not all grow old together), or
## left as it is if younger. Saves from then on carry `"life_v"`.
func _age_to_days() -> void:
	var share := 0.2 + 0.3 * float(hash("%s/%d/age" % [species, number]) % 1000) / 1000.0
	age = minf(age, maxf(float(Game.GROW_DAYS), lifespan() * share))


const NAME_MAX := 24


func default_name() -> String:
	return "%s #%d" % [data["name"], number]


## The player's name for it, tidied. An empty one gives back the usual name.
func rename(text: String) -> void:
	var clean := ""
	for ch in text:
		if ch.unicode_at(0) >= 32:
			clean += ch
	custom_name = " ".join(clean.split(" ", false)).left(NAME_MAX)
	if custom_name == default_name():
		custom_name = ""
	display_name = custom_name if custom_name != "" else default_name()


func to_dict() -> Dictionary:
	# Jobs are not saved, so one being carried would wake where the jeep or the
	# helicopter happened to be: it is saved back in its exhibit, asleep.
	var at := position
	if carried and not dead and Game.map.is_walkable(home_cell) and Game.map.is_exhibit(Game.map.region_of(home_cell)):
		at = Game.map.cell_center(home_cell)
	elif flight != null and flight.active and Game.map.in_bounds(flight.home):
		at = Game.map.cell_center(flight.home)   # a flight is not saved: it stands where it took off
	return {
		"name": custom_name,
		"swim_bank": [water_habitat.bank.x, water_habitat.bank.y],
		"species": species, "number": number, "x": at.x, "z": at.z, "heading": _heading,
		"hunger": hunger, "thirst": thirst, "comfort": comfort, "health": health, "lame": lame,
		"growth": growth, "hatched": hatched, "buzz": buzz, "age": age, "genome": genome, "life_factor": life_factor, "sick": sick,
		"build": build, "pace": pace, "sire": sire,
		"dead": dead, "meat": meat, "cause": cause_of_death, "dead_time": _dead_time,
		"routine": routine.to_dict(), "doze": _timer if state == State.DOZE else 0.0,
		"sleep": sleep_left, "home": [home_cell.x, home_cell.y], "fish_balance": fish_balance,
		"watch": [watch_raw, watch_clear, watch_show],
		"male": male, "band": band, "exile": exile, "mother": mother, "breed_t": breed_t,
		"sterile": sterile, "spay_wanted": spay_wanted, "life_v": 2, "pen": pen_hidden,
		"beaten": beaten, "wins": wins, "kills": kills, "stray": stray_why,
		"foray": [foray.x, foray.y],
		"bend": [_k.dget(row, Animals.D_NECK_BEND), _k.dget(row, Animals.D_TAIL_BEND)] if at == position else [0.0, 0.0],
		"fight_cool": snappedf(fight_cool, 0.01), "hunt_rest": snappedf(_hunt_rest, 0.01),
		"dart_dose": snappedf(dart_dose, 0.001), "dart_in": snappedf(dart_in, 0.01),
		"dart_sleep": snappedf(_dart_sleep, 0.1), "darted": darted,
		"water": water_habitat.mode,
	}


func load_dict(d: Dictionary) -> void:
	routine.load_dict(d.get("routine", {}))
	rename(String(d.get("name", "")))
	_heading = float(d.get("heading", 0.0))
	rotation.y = _heading
	var bend: Array = d.get("bend", [0.0, 0.0])
	_k.dset(row, Animals.D_NECK_BEND, float(bend[0]))
	_k.dset(row, Animals.D_TAIL_BEND, float(bend[1]))
	hunger = float(d.get("hunger", 0.2))
	thirst = float(d.get("thirst", 0.2))
	fish_balance = float(d.get("fish_balance", 0.0))
	comfort = float(d.get("comfort", 0.8))
	var w: Array = d.get("watch", [])
	if w.size() == 3:
		watch_raw = float(w[0])
		watch_clear = float(w[1])
		watch_show = float(w[2])
	health = float(d.get("health", 1.0))
	lame = float(d.get("lame", 0.0))
	male = bool(d.get("male", male))
	band = int(d.get("band", 0))
	exile = int(d.get("exile", 0))
	mother = int(d.get("mother", -1))
	breed_t = float(d.get("breed_t", 0.0))
	sterile = bool(d.get("sterile", false))
	spay_wanted = bool(d.get("spay_wanted", false))
	pen_hidden = bool(d.get("pen", false))
	beaten = float(d.get("beaten", 0.0))
	wins = int(d.get("wins", 0))
	kills = int(d.get("kills", 0))
	age = float(d.get("age", 0.0))
	hatched = bool(d.get("hatched", growth < 1.0))
	buzz = float(d.get("buzz", 1.0))
	life_factor = float(d.get("life_factor", 1.0))
	build = float(d.get("build", build))
	pace = float(d.get("pace", pace))
	sire = int(d.get("sire", -1))
	if model != null:
		_fill_row()
	if not Game.reserve and int(d.get("life_v", 1)) < 2:
		_age_to_days()
	sick = bool(d.get("sick", false))
	stray_why = String(d.get("stray", ""))
	var out: Array = d.get("foray", [])
	foray = Vector2i(int(out[0]), int(out[1])) if out.size() == 2 else ParkMap.NO_CELL
	var h: Array = d.get("home", [-1, -1])
	home_cell = Vector2i(int(h[0]), int(h[1]))
	var shore: Array = d.get("swim_bank", [])
	if shore.size() == 2:
		water_habitat.bank = Vector2i(int(shore[0]), int(shore[1]))
	if bool(d.get("dead", false)):
		dead = true
		state = State.DEAD
		# Before 2026-12-13 its meat was kept in units of its health.
		meat = float(d["meat"]) if d.has("meat") else float(d.get("carcass", 0.0)) * maxf(1.0, full_meat() / maxf(0.01, max_health() / 100.0))
		cause_of_death = String(d.get("cause", ""))
		_dead_time = float(d.get("dead_time", 0.0))
		model.set_dead(true)
	elif float(d.get("sleep", 0.0)) > 0.0:
		sleep_left = float(d["sleep"])
		state = State.SLEEP
	elif float(d.get("doze", 0.0)) > 0.0:
		state = State.DOZE
		_timer = float(d["doze"])
	# After _fill_row, which runs above and does not keep these. A save from
	# before this has none of them: no fight to cool, no dart on the way, on land.
	fight_cool = float(d.get("fight_cool", 0.0))
	_hunt_rest = float(d.get("hunt_rest", 0.0))
	dart_dose = float(d.get("dart_dose", 0.0))
	dart_in = float(d.get("dart_in", -1.0))
	_dart_sleep = float(d.get("dart_sleep", 0.0))
	darted = bool(d.get("darted", false))
	water_habitat.mode = String(d.get("water", ""))


# --- Derived values ----------------------------------------------------------

## The sex an animal has until something says otherwise: always the same for
## the same animal, so older saves agree with themselves (no random number used).
## A founder's trait: fixed by species and number, so it needs no saving in
## old parks and takes nothing from the random numbers.
static func trait_of(sp: String, num: int, what: String, low: float, high: float) -> float:
	return lerpf(low, high, float(absi(("%s/%d/%s" % [sp, num, what]).hash()) % 1000) / 999.0)


## Body weight in kilograms: the species' adult mass, by its build and growth.
func weight_kg() -> float:
	var g := lerpf(0.4, 1.0, growth)
	return float(data["mass"]) * build * build * build * g * g * g


static func weight_text(kg: float) -> String:
	if kg >= 1000.0:
		return "%.1f t" % (kg / 1000.0)
	return "%d kg" % roundi(kg)


static func trait_word(v: float, low: String, high: String) -> String:
	var pct := roundi((v - 1.0) * 100.0)
	if pct == 0:
		return "average"
	return "%s (%s%d%%)" % [high if pct > 0 else low, "+" if pct > 0 else "", pct]


## One line on how it differs from its species.
func traits_text() -> String:
	return "Build %s. Pace %s." % [trait_word(build, "small", "large"), trait_word(pace, "slow", "quick")]


static func sex_of(sp: String, num: int) -> bool:
	return ("%s/%d/sex" % [sp, num]).hash() % 2 == 0


func is_carnivore() -> bool:
	return carnivore


## Bumped whenever a dinosaur is set up or one's `dead` is written: what is
## counted over all of them (`Wildlife.count`) is kept until this moves.
static var changes := 0
static var _hunters: Array[Dinosaur] = []
static var _hunters_changes := -1
static var _hunters_size := -1


## The carnivores among `Game.dinosaurs`, in the same order, listed again
## only when one is set up, removed or dies: the scans for threats ran over every dinosaur for each animal
## (3 ms a frame in a full reserve, measured 2026-12-12).
static func hunters() -> Array[Dinosaur]:
	if changes != _hunters_changes or Game.dinosaurs.size() != _hunters_size:
		_hunters_changes = changes
		_hunters_size = Game.dinosaurs.size()
		_hunters.clear()
		for d in Game.dinosaurs:
			if d.carnivore:
				_hunters.append(d)
	return _hunters


## Visual and physical size relative to the species' adult model.
## Whether only a high-security fence holds this species.
func needs_high_fence() -> bool:
	return int(data.get("security", 0)) > 0


## In an enclosure that has basic fence somewhere on its border.
func in_weak_pen() -> bool:
	var r := exhibit_region()
	return r >= 0 and not loose and Game.map.is_region_weak(r)


func size() -> float:
	return float(data["scale"]) * lerpf(0.4, 1.0, growth) * build


func bulk() -> float:
	return float(data["bulk"]) * lerpf(0.4, 1.0, growth)


## Kilograms of food it needs a day (species data `"food"`; less while growing).
func food_per_day() -> float:
	return float(data["food"]) * lerpf(0.25, 1.0, growth) * build * build


## Kilograms a full stomach holds: `"meal"` days of food.
func stomach() -> float:
	return food_per_day() * float(data["meal"])


func eat_kg(kg: float) -> void:
	hunger = maxf(0.0, hunger - kg / stomach())


## Swimmers: whether to start fishing. Like hunting, only when hungry, and
## only when fish, not goat, is due (see `fish_balance`); a starving one
## takes whichever it can get.
func wants_fish() -> bool:
	if fish_poor > 0.0:
		return false
	return hunger > 0.75 or (hunger > 0.5 and fish_balance <= 0.0)


## Whether to go on fishing after a catch: until it has had its share of fish.
func fish_due() -> bool:
	return fish_balance < food_per_day() * 0.5 or hunger > 0.75


func ate_fish(kg: float) -> void:
	eat_kg(kg)
	fish_balance = minf(fish_balance + kg, food_per_day())


## Its species' health at its age, whatever its own build: what a park's
## hunters judge prey by (so who hunts what there does not turn on a few percent).
func rated_health() -> float:
	return float(data["health"]) * lerpf(0.4, 1.0, growth)


func max_health() -> float:
	return float(data["health"]) * lerpf(0.4, 1.0, growth) * build * build


## A new hatchling's share of the crowd bonus: all of it with none of its
## species alive in the park, then ParkSim.EXTRA_DRAW for each one there is.
static func first_buzz(sp: String) -> float:
	var n := 0
	for d in Game.dinosaurs:
		if d.species == sp and not d.dead:
			n += 1
	return pow(ParkSim.EXTRA_DRAW, n)


## Hatched in this park within the last few days: people come to see a baby
## (it draws more than an adult at first, see Game.NEWBORN_WOW). Animals that
## arrived full-grown (the demo's, a test's) are never newborn.
func newborn() -> bool:
	return hatched and age < Game.NEWBORN_DAYS and not dead


## How much guests enjoy seeing this animal.
func wow() -> float:
	var f := lerpf(0.6, 1.0, growth)
	if newborn():
		f = maxf(f, lerpf(1.0 + (Game.NEWBORN_WOW - 1.0) * buzz, 1.0, age / Game.NEWBORN_DAYS))
	var w := float(data["wow"]) * f
	if sick or state == State.SLEEP:
		w *= 0.5
	return w


## How good a show it is putting on right now, beside how impressive it is
## (`wow`): a hunt, a meal, a swim or a herd calling to each other hold a
## crowd; an animal asleep, or plainly miserable in its pen, does not. Only
## what guests feel while watching: never guest numbers (`ParkSim.report`).
const SHOW := {
	State.HUNT: 1.6, State.AMBUSH: 1.6, State.RAMPAGE: 1.0, State.EAT: 1.25, State.DRINK: 1.1,
	State.SWIM: 1.4, State.FISH: 1.5, State.WADE: 1.25, State.TO_SWIM: 1.1, State.RETURN_BANK: 1.2,
	State.GREET: 1.2, State.FOLLOW: 1.1, State.PATROL: 1.05, State.FLEE: 1.2,
	State.DOZE: 0.6, State.SLEEP: 1.0,
	State.DEFEND: 1.5, State.SPAR: 1.45, State.PLAY: 1.35, State.WALLOW: 1.25, State.BASK: 0.9, State.YIELD: 1.1,
}
const UNHAPPY := 0.35          # comfort below which guests can tell
const UNHAPPY_SHOW := 0.7


func showing() -> float:
	var f: float = SHOW.get(state, 1.0)
	if state == State.EAT and is_carnivore():
		f = 1.5
	elif state == State.EAT and _food_kind == "browse" and Game.map.is_giant(_browse_tree):
		f = GIANT_SHOW   # head up in the crown of a giant tree
	if comfort < UNHAPPY:
		f *= UNHAPPY_SHOW
	return f


## What guests notice the animal doing, as a memory and as something worth
## walking over to see (`ParkSim.shows`, `Visitor._go_to_show`): "hunt" (a
## hunt, an ambush, a carnivore at its kill), "swim" (real swimming and
## fishing: wading is too common to remember), "giant" (a Brachiosaurus in the
## crown of a giant tree), "newborn" (a hatchling up and about in its first
## days) or "".
func spectacle() -> String:
	if dead or carried:
		return ""
	if carry != null:
		return "hunt"   # flying its kill home (Flight "Hunting outside its exhibit")
	match state:
		State.HUNT, State.AMBUSH:
			return "hunt"
		State.EAT:
			if is_carnivore():
				return "hunt"
			if _food_kind == "browse" and Game.map.is_giant(_browse_tree):
				return "giant"
		State.SWIM, State.FISH:
			return "swim"
	if newborn() and state != State.SLEEP and state != State.DOZE:
		return "newborn"
	return ""


## What guests have had of it lately (Exhibit): time looked at, weighted by
## how near they stood; that times how clearly they saw it; and that times
## what it was doing. All fade over Exhibit.WATCH_HALF_LIFE days.
var watch_raw := 0.0
var watch_clear := 0.0
var watch_show := 0.0


func watched(weight: float, clear: float) -> void:
	watch_raw += weight
	watch_clear += weight * clear
	watch_show += weight * clear * showing()
	if clear < 0.5 and weight > 0.0:
		_note_hidden()


## Where it was when guests looked and could hardly see it: the last few
## cells, for the manager's advice on what is in the way (`Exhibit.blockers`).
## Not saved.
var hid_cells: Array[Vector2i] = []
const HID_KEPT := 8


func _note_hidden() -> void:
	var c := cell()
	if not hid_cells.is_empty() and absi(hid_cells[-1].x - c.x) + absi(hid_cells[-1].y - c.y) < 3:
		return
	hid_cells.erase(c)
	hid_cells.append(c)
	if hid_cells.size() > HID_KEPT:
		hid_cells.remove_at(0)


## The share of guests' looks that saw it clearly, or -1 before enough looks.
func seen_share() -> float:
	return watch_clear / watch_raw if watch_raw >= Exhibit.WATCHED_ENOUGH else -1.0


## The point guests look at: most of the way up to its head.
func sight_point() -> Vector3:
	return position + Vector3(0.0, (model.head_height() if model != null else 2.0) * 0.8, 0.0)


## How much of its speed it still has (Matt, 2026-12-11: the very old and the
## weakened slow down, so hunters pick them off; ours): from 1 down to 0.65
## over the last fifth of its life (in parks too since 2026-12-13, with the
## reserve's lifespans), to 0.55 at no health, 0.8 starving or parched.
## A lame leg takes LAME_SLOW of that share off. The library's `vigorOf`,
## one formula with the goats' and pigs' (theirs go down to 0.6 when old).
func vigor() -> float:
	return _k.dino_vigor(row)


## Natural lifespan in game days, the same in a park and a reserve (Matt,
## 2026-12-13: the reserve's lifespans in parks too): its species' days
## (`Wildlife.ECO` "life") by its own `life_factor`, shortened for an
## incomplete genome (`Wildlife.genome_life`; a reserve's animals are whole).
## Illness, hunger, thirst and injury can of course end it much sooner.
func lifespan() -> float:
	return Wildlife.life_days(self) * Wildlife.genome_life(genome)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func exhibit_region() -> int:
	if foray != ParkMap.NO_CELL:
		return Game.map.region_of(foray)   # out hunting: it counts as in its exhibit
	if flight != null and flight.active:
		return Game.map.region_of(flight.home)
	if _in_water():
		return Game.map.region_of(water_habitat.bank)
	return Game.map.region_of(cell())


## Standing or swimming in open water (not up on a bridge).
func _in_water() -> bool:
	var at := position
	return _k.wet(at.x, at.z) != 0


## Swimmers: only species with `"aquatic"`.
func swims() -> bool:
	return water_habitat.swims


## Fishers: the swimmers, and the Quetzalcoatlus, which fishes from the bank
## (species data `"fisher"`). Half their food is fish (`fish_balance`) while
## the water has any (`Fishery`).
func fishes() -> bool:
	return water_habitat.swims or data.get("fisher", false)


## Flyers (species data `"flies"`: the Quetzalcoatlus) past half grown.
func flies() -> bool:
	return flight != null and growth >= 0.5


## Whether its head comes up to the crowns of the giant trees (ParkMap
## "Giant trees"): of the roster only a Brachiosaurus past about half grown.
func reaches_giants() -> bool:
	return not is_carnivore() and model != null and model.head_height() >= ParkMap.GIANT_REACH


## Guests' gain from an animal feeding in a giant's crown, and how much faster
## than from an ordinary tree its leaves fill it (a feeder is 1.5).
## In a park a carnivore takes its time over a kill (a goat, a pig or a
## carcass), so the guests who hear of it can get there and watch
## (`Visitor._look_for_show`): about this many game-seconds for a full
## stomach. The kilograms it eats a day do not change. A reserve keeps the
## quick meal it was tuned with. Ours.
const MEAL_TIME := 50.0


func _feeds_at_kill() -> bool:
	return not Game.reserve and is_carnivore() and (_food_kind == "goat" or _food_kind == "carcass")


## Game-seconds a full stomach of meat takes: at a dinosaur's carcass, and at
## a goat or pig (`MEAL_TIME` at a park's kill, the carcass's at the same
## 8:5 as in a reserve).
const CARCASS_FULL_IN := 5.0
const STOCK_FULL_IN := 10.0


## A mouthful of the carcass it is at (`_target`, a dinosaur's or a goat's
## or pig's), in kilograms off its meat (`Carcass.take`). Until 2026-12-13 a
## dinosaur's carcass lost units of its health instead, hundreds of kg a meal.
func _eat_meat(dt: float) -> void:
	var at_carcass := _food_kind == "carcass"
	var full_in := CARCASS_FULL_IN if at_carcass else STOCK_FULL_IN
	if _feeds_at_kill():
		full_in = MEAL_TIME * (CARCASS_FULL_IN / 8.0 if at_carcass else 1.0)
	var kg := Carcass.take(_target, minf(stomach() * dt / full_in, hunger * stomach()))
	eat_kg(kg)
	if fishes():
		fish_balance = maxf(fish_balance - kg, -food_per_day())


const GIANT_SHOW := 1.45
const GIANT_BITE := 1.8
## Browsing (2026-12-13): a tree with this much of its leaves is worth the
## walk to, a giant first; under hunger THIN_FROM thinner trees are left alone.
const LEAFY := 0.6
const THIN_FROM := 0.6


## A giant tree of its exhibit within `radius` cells, for an animal that reaches them.
func _nearest_giant(r: int, radius: int) -> Vector2i:
	if not reaches_giants():
		return ParkMap.NO_CELL
	return _nearest_tree(r, radius, true)


## The deepest water it will walk into, meters: up to its chin.
func wade_depth() -> float:
	return model.head_height() * 0.8


func state_name() -> String:
	if foray != ParkMap.NO_CELL and not dead:
		if carry != null:
			return "Flying its kill home"
		if flight.active:
			return "Flying home" if Game.map.region_of(Game.map.world_to_cell(flight.bound_for())) == exhibit_region() else "Flying out to hunt"
		if state == State.HUNT:
			return "Stalking prey outside its exhibit" if stalking else "Hunting outside its exhibit"
	if water_habitat.mode == "wade":
		match state:
			State.TO_SWIM:
				return "Going for a wade"
			State.RETURN_BANK:
				return "Wading to the bank"
	if state in [State.FOLLOW, State.GREET] and is_instance_valid(routine.partner):
		var verb := "Following" if state == State.FOLLOW else "Exchanging calls with"
		return "%s %s" % [verb, routine.partner.display_name]
	if state == State.EAT and _food_kind == "browse":
		return "Browsing foliage"
	if state == State.EAT and _food_kind == "graze":
		return "Grazing"
	if state == State.FIGHT and is_instance_valid(_target):
		return "Fighting %s" % (_target as Dinosaur).display_name
	if state == State.HUNT and stalking:
		return "Stalking its prey"
	if state == State.DEFEND and is_instance_valid(_target) and _target is Dinosaur and (_target as Dinosaur)._food_kind == "eggs":
		return "Guarding its nest"
	if state == State.DEFEND and is_instance_valid(_target):
		return "Facing down %s" % (_target as Dinosaur).display_name
	if state == State.SPAR and is_instance_valid(routine.partner):
		return "Sparring with %s" % routine.partner.display_name
	if state == State.PLAY and routine.quarry != null:
		return "Practicing its hunt"
	if state == State.PLAY:
		return "Playing with %s" % routine.partner.display_name if is_instance_valid(routine.partner) else "Playing"
	if state == State.WALLOW and routine.bath == "dust":
		return "Taking a dust bath"
	if state in [State.TO_FOOD, State.EAT] and _food_kind == "eggs":
		return "Raiding a nest" if state == State.EAT else "Going for a nest's eggs"
	if routine.errand == "crowd" and state in [State.WANDER, State.PATROL, State.WATCH]:
		if state != State.WATCH:
			return "Going to look at the guests"
		return "Eyeing the guests" if is_carnivore() else "Watching the guests"
	if routine.errand == "wallow" and state in [State.WANDER, State.PATROL]:
		return "Going for a wallow"
	if routine.errand == "bask" and state in [State.WANDER, State.PATROL]:
		return "Going to bask on the bank"
	if routine.on_watch and state == State.WATCH:
		return "Keeping watch for the herd"
	if state == State.DOZE and night_rest():
		return "Asleep for the night"
	return STATE_NAMES[state]


## A short list of what is wrong with this animal, for the UI.
func problems() -> Array[String]:
	var out: Array[String] = []
	if dead:
		out.append("Dead")
		return out
	if loose:
		out.append("LOOSE")
	if state == State.SLEEP:
		out.append("Asleep")
	if sick:
		out.append("Sick")
	if hunger > 0.75:
		out.append("Hungry")
	if thirst > 0.75:
		out.append("Thirsty")
	if not carried and not Game.reserve and not has_water():
		out.append("No water")
	if comfort < 0.35:
		out.append("Unhappy")
	if health < 0.4:
		out.append("Injured")
	if age > lifespan() * 0.9:
		out.append("Old")
	return out


## Why comfort is low, in words.
func comfort_notes() -> Array[String]:
	return _comfort_notes


var _comfort_notes: Array[String] = []


# --- The tick and the frame ---------------------------------------------------

## The dinosaurs' system on the simulation tick (`Sim`, slot "animals";
## `Livestock._ready` registers `Dinosaur.herd` for each park), see
## docs/perf/animals.md. A tick: the library takes in where every animal
## stands and builds the index (`Livestock.begin_tick`), steps every
## dinosaur's needs and timers, says which are due a step of their own
## script (`_live`: decisions and what each state does), and then walks
## every one that is on its feet. A frame: the library places each dinosaur
## in view between the last tick's start and its end, and those are posed.
class Herd extends RefCounted:
	func sim_tick(dt: float) -> void:
		var stock: Variant = Game.livestock
		if is_instance_valid(stock):
			(stock as Livestock).begin_tick(dt)
		var k := Animals.kernel()
		var t0 := Sim.clock()
		var ev := k.dino_needs(dt)
		Sim.charge("jobs.dino needs", t0)   # the library's loops, named in the COST lines (docs/perf/threads.md)
		var i := 0
		while i < ev.size():
			var d := Animals.dino_of(ev[i])
			if d != null:
				d._needs_event(ev[i + 1])
			i += 2
		# The library does not read the camera (the arguments stay so the call
		# does not change). A park steps every living dinosaur every tick. A
		# reserve steps every living one every third tick, staggered by its
		# number, and every tick while it is busy. Where the camera looks, and
		# which preset is on, does not change the run.
		var cam := _camera() if Sim.tick >= Dinosaur.VIEW_FROM else null
		var eye := cam.global_position if cam != null else Vector3.ZERO
		var fwd := -cam.global_transform.basis.z if cam != null else Vector3.FORWARD
		var due := k.dino_due(dt, Sim.tick, eye, fwd, Settings.sim_view_distance(), int(cam != null))
		Dinosaur._batch = true
		i = 0
		while i < due.size():
			var d := Animals.dino_of(int(due[i]))
			if d != null and d.is_inside_tree() and not d.is_queued_for_deletion():
				d.sim_tick(due[i + 1])
			i += 2
		Dinosaur._batch = false
		t0 = Sim.clock()
		ev = k.dino_move(dt)
		Sim.charge("jobs.dino move", t0)
		i = 0
		while i < ev.size():
			var d := Animals.dino_of(ev[i])
			if d != null:
				d._moved(ev[i + 1])
			i += 2

	static func _camera() -> Camera3D:
		var tree := Engine.get_main_loop() as SceneTree
		return tree.root.get_camera_3d() if tree != null else null

	func draw_frame(delta: float, alpha: float) -> void:
		var dt := Game.sim_dt(delta)
		var cam := _camera()
		var eye := cam.global_position if cam != null else Vector3.ZERO
		var fwd := -cam.global_transform.basis.z if cam != null else Vector3.FORWARD
		var t0 := Sim.clock()
		var shown := Animals.kernel().dino_draw(eye, fwd, Settings.view_distance(), int(cam != null), alpha, Engine.get_process_frames(), dt)
		Sim.charge("jobs.dino draw", t0)
		var i := 0
		while i < shown.size():
			var d := Animals.dino_of(int(shown[i]))
			if d != null and d.is_inside_tree():
				d._lod = int(shown[i + 1])
				if not d.carried:
					d.rotation.y = shown[i + 3]
				if dt > 0.0 and d.model != null:
					d._pose(dt, shown[i + 2])
			i += 7


static var herd := Herd.new()
## Ticks from the start of a run before an animal out of view steps less
## often (`Herd.sim_tick`): two game-seconds.
const VIEW_FROM := 30
## True while `Herd` steps every dinosaur: what each hands the library to
## walk is walked for all of them afterward. Otherwise (a test stepping one
## by hand) `_move` walks it at once.
static var _batch := false
var _drawn_yaw := 0.0
static var _hand_t := 0.0
## The index is as of the tick's start. Asked outside the dinosaurs' tick (a
## test, a shot heard) it is made anew first.
static func _fresh() -> void:
	if not _batch:
		Animals.refresh()


## The first two waypoints of its way as it last handed them to the library.
var _w0 := Vector3.ZERO
var _w1 := Vector3.ZERO


func _ready() -> void:
	# It steps on the tick (`Herd`), not by the engine's frames. `_process`
	# is kept for the tests that step one animal by hand.
	set_process(false)


## A test steps one animal by hand: its needs, its tick, then its pose.
func _process(delta: float) -> void:
	if _target != null and not is_instance_valid(_target):
		_target = null
	if _shunned != null and not is_instance_valid(_shunned):
		_shunned = null
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	# The index of who stands where, as fresh as a tick's a few times a second.
	_hand_t -= dt
	if _hand_t <= 0.0 or Animals.stale:
		_hand_t = 0.2
		Animals.refresh()
	if not dead:
		_needs_event(_k.dino_needs_row(row, dt))
	_live(dt)
	if is_queued_for_deletion() or row < 0:
		return
	rotation.y = _heading
	_lod = 0
	_pose(dt, dt)


## One tick of its own script: what it decides and what its state has it do.
## `dt` is the game time since its last (a tick, or more for one that is
## stepped less often, see `AnimalKernel.dino_due`).
func sim_tick(dt: float) -> void:
	# What it was after may have been freed (a carcass eaten up or rotted away,
	# an animal removed): forget it before anything reads it.
	if _target != null and not is_instance_valid(_target):
		_target = null
	if _shunned != null and not is_instance_valid(_shunned):
		_shunned = null
	if dt > 0.0:
		_live(dt)


## The library found it grown enough to show (1) or at the end of its
## strength or its days (2): `AnimalKernel.dino_needs`.
func _needs_event(what: int) -> void:
	if what == Animals.DE_GREW:
		_resize()
	elif what == Animals.DE_END and not dead:
		if health > 0.0:
			die("old age")
		elif hunger >= 1.0:
			die("starvation")
		elif thirst >= 1.0:
			die("dehydration")
		elif sick:
			die("illness")
		else:
			die("its injuries")


## The library walked it (`AnimalKernel.dino_move`): the waypoints it
## reached come off its way, and a way it could not walk is given up.
func _moved(what: int) -> void:
	var pops := what & Animals.DE_POPS
	while pops > 0 and not _route.is_empty():
		var w := _route[0]
		if absf(w.x - _w0.x) > 0.01 or absf(w.z - _w0.z) > 0.01:
			break   # its way was changed since: these are other waypoints
		_route.pop_front()
		_w0 = _w1
		pops -= 1
	if what & Animals.DE_BLOCKED:
		# A real give-up (no headway for 15 s, or the waypoint lies across a
		# fence). The same goal is not planned again at once from here. A
		# bank it could not drink at is the one the finder skips. A rampage
		# is at that fence on purpose: the route still clears, so the attack
		# starts, and the cell is not refused, or the next rampage cannot
		# set out. A hunt plans again too, and if that bank was the only
		# shore it can reach the chase ends; the walker has to get there.
		if state != State.RAMPAGE and not _route.is_empty() and Game.map != null and Game.map.in_bounds(_goal_cell):
			_pass(_goal_cell)
			if state == State.TO_WATER:
				_bad_water = _goal_cell
		_route.clear()
		blocked_n += 1


func _live(dt: float) -> void:
	if flight != null and flight.active:
		if carried:
			flight.land(self)
		elif dead or state in [State.SLEEP, State.DOZE, State.HUNT, State.FLEE, State.FIGHT, State.DEFEND]:
			# Darted, shot or called away: it comes down from where it is,
			# limp if dead or asleep, in a dive if not (Flight.come_down), and
			# nothing else happens to it until it is down.
			flight.come_down(self, dead or state in [State.SLEEP, State.DOZE])
		if flight.falling:
			flight.step(self, dt, dt)
			_carry_along()
			if flight.active:
				return
	if dead:
		# In a reserve a carcass with animals about keeps (Matt, 2026-12-11:
		# large dead dinosaurs should not vanish while there are animals near
		# to eat them): it spoils at CROWDED_ROT of the pace, and a big one
		# keeps longer anyway (`spoil_days`). Vultures (Matt, 2026-12-11: they
		# eat it, so a kill left lying is soon no meal for anyone) take
		# VULTURE_KG a second (later the same day: a big carcass is no longer
		# gone in a minute and a half).
		if Carcass.rot(self, dt, spoil_days(), CROWDED_ROT if Game.reserve and not lonely else 1.0, VULTURE_KG):
			remove()
		return
	_after_needs(dt)
	if carried:
		return
	routine.tick(dt)
	if dart_in >= 0.0:
		dart_in -= dt
		if dart_in < 0.0:
			_put_down(_dart_sleep)
	if state == State.SLEEP:
		sleep_left -= dt
		if sleep_left <= 0.0:
			state = State.IDLE
			darted = false
			dart_dose = 0.0
		position.y = _surface_height()
		return
	water_habitat.cooldown = maxf(0.0, water_habitat.cooldown - dt)
	water_habitat.snub = maxf(0.0, water_habitat.snub - dt)
	fish_poor = maxf(0.0, fish_poor - dt)
	_fish_flash = maxf(0.0, _fish_flash - dt)
	_foray_rest = maxf(0.0, _foray_rest - dt)
	if foray != ParkMap.NO_CELL:
		_foray_t += dt
	if flight != null and flight.active:
		flight.step(self, dt, dt)
		_carry_along()
		return
	if flight != null and state in STRAY_STATES and not _in_water() and Flight.wants_out(self, dt):
		# Its water is fished out: it flies off to fish elsewhere (Flight "Why
		# a park's flyers come home").
		var c := Flight.stray_spot(self, true)
		if c != ParkMap.NO_CELL:
			state = State.WANDER
			_route.clear()
			_speed = 0.0
			_fly_check = false
			flight.start_to(self, Game.map.cell_center(c), "fish")
			return
	if _fly_check:
		# A long walk on an errand is flown instead (Flight). Never a chase or a fight.
		_fly_check = false
		if state in FLY_STATES and not _in_water() and Flight.worth(self, _route):
			flight.start(self, _route)
			_route.clear()
			_speed = 0.0
			return
	if state == State.FISH and not swims():
		# A shore fisher: it stands on the bank, head down to the water.
		if _fish_cell == ParkMap.NO_CELL or not water_habitat.fish_tick(self, dt, _fish_cell):
			state = State.IDLE
			_fish_cell = ParkMap.NO_CELL
		position.y = _surface_height()
		return
	if water_habitat.mode == "chase":
		# After the owner through the water (WaterHabitat "After the owner in the water").
		if water_habitat.chasing(self):
			water_habitat.step_chase(self, dt)
			position.y = _surface_height()
			return
		water_habitat.end_chase(self)
	if _in_water() and state not in WATER_STATES:
		# Woke up or was set down in the water: make for the bank.
		state = State.RETURN_BANK
		water_habitat.path.clear()
		if water_habitat.mode == "":
			water_habitat.mode = "swim" if swims() else "wade"
			water_habitat._home_cell = home_cell
	if state in WATER_AND_TO:
		water_habitat.step(self, dt)
		position.y = _surface_height()
		return
	_think -= dt
	if _think <= 0.0:
		_think = Animals.rng.randf_range(0.5, 0.9)
		_think_n += 1
		_decide()
		if flight != null and flight.active:
			return   # it took off to hunt outside (Flight): the flight steps from the next tick
	if _answer_t >= 0.0:
		_answer_t -= dt
		if _answer_t < 0.0 and state in [State.IDLE, State.WATCH, State.PATROL, State.INVESTIGATE, State.WANDER, State.DOZE, State.WALLOW, State.BASK]:
			_call_out_loud()
	_act(dt)
	_move(dt)


## In the water or on the way out of it (`_live` leaves these to
## `water_habitat`), and those with the way in.
const WATER_STATES := [State.SWIM, State.FISH, State.RETURN_BANK, State.WADE, State.AMBUSH]
const WATER_AND_TO := [State.TO_SWIM, State.SWIM, State.FISH, State.RETURN_BANK, State.WADE, State.AMBUSH]


## Backing and sidling have the same row speed. Read the actual tick
## displacement, even on the last step when the walker clears its backoff.
## The model faces +Z. Ignore sideways slips and small corrections in turns.
func _pose_speed() -> float:
	var speed := _speed
	if speed > 0.0:
		var dx: float = _k.dget(row, Animals.D_X) - _k.dget(row, Animals.D_PX)
		var dz: float = _k.dget(row, Animals.D_Z) - _k.dget(row, Animals.D_PZ)
		var yaw: float = _k.dget(row, Animals.D_PHEADING)
		if dx * sin(yaw) + dz * cos(yaw) < -0.5 * sqrt(dx * dx + dz * dz):
			return -speed
	return speed


## The skeleton's pose and what it kicks up. `adt` is the time to pose it by
## (0: leave it as it is).
func _pose(dt: float, adt: float) -> void:
	var yaw := rotation.y
	var swing := wrapf(yaw - _drawn_yaw, -PI, PI)
	_drawn_yaw = yaw
	var limp := lame
	if limp > 0.0 or model.limp > 0.0:
		model.limp = limp
	if flight != null and flight.active:
		return   # shown by its flight
	if dead:
		if adt > 0.0:
			model.animate(adt, 0.0, false, 0.0, false)
		_show_meat()
		return
	if carried:
		return
	if state == State.SLEEP:
		if adt > 0.0:
			model.animate(adt, 0.0, false, 0.0, true)
		return
	if state == State.FISH and not swims():
		if adt > 0.0:
			model.animate(adt, 0.0, true, 0.0, false)
			model.fishing_pose(_fish_flash - 0.1 if _fish_flash > 0.1 else -1.0)
		return
	# A hatchling covers less ground per stride, even below half adult size.
	var speed_f := (_pose_speed() if adt > 0.0 else _speed) * float(data["scale"]) / (float(data["walk_speed"]) * size())
	if state in WATER_AND_TO or (water_habitat.mode == "chase" and _in_water()):
		var wet := _in_water()
		if water_habitat.mode == "swim" or state == State.FISH or (water_habitat.mode == "chase" and water_habitat.afloat):
			if adt > 0.0:
				model.animate(adt, 0.0 if wet else speed_f, state == State.FISH, 0.0, false,
					DinoModel.Attention.SWIM if wet else DinoModel.Attention.NEUTRAL)
				model.fishing_pose(_fish_flash - 0.1 if state == State.FISH and _fish_flash > 0.1 else -1.0)
		else:
			# Wading: it walks on the bed, and now and then lowers its head to drink.
			if adt > 0.0:
				model.animate(adt, speed_f, wet and _speed < 0.05 and fmod(water_habitat._float, 6.0) > 3.5 and Game.WATER_LEVEL - position.y < wade_depth() * 0.5, 0.0, false)
			_fx_t -= dt
			if wet and _speed > 0.3 and _fx_t <= 0.0 and Game.fx != null:
				_fx_t = 0.55
				Game.fx.splash(Vector3(position.x, Game.WATER_LEVEL, position.z), size() * maxf(0.7, float(data["bulk"])) * 0.6)
		return
	_turn = lerpf(_turn, swing / dt, minf(1.0, dt * 6.0))
	model.turn_rate = _turn
	if adt > 0.0:
		var look_yaw := 0.0
		var look_pitch := 0.0
		# What its business has it looking at (a point on the ground: lifted a
		# little), or else whatever catches its eye.
		var aim := _look + Vector3(0, 1.0, 0) if _look != Vector3.INF else Vector3.INF
		if aim == Vector3.INF and _lod <= 1 and state in [State.IDLE, State.WATCH, State.WANDER, State.PATROL]:
			aim = _gaze_point(dt)
		if aim != Vector3.INF and state != State.EAT and state != State.DRINK:
			look_yaw = wrapf(atan2(aim.x - position.x, aim.z - position.z) - yaw, -PI, PI)
			if absf(look_yaw) < 1.3:
				# Up at a helicopter or a tower, down at people by the fence.
				var flat := maxf(2.0, Vector2(aim.x - position.x, aim.z - position.z).length())
				look_pitch = clampf(atan2(position.y + model.head_height() * 0.9 - aim.y, flat) * 0.8, -GAZE_UP, GAZE_DOWN)
		var attention := DinoModel.Attention.NEUTRAL
		match state:
			State.WATCH:
				attention = DinoModel.Attention.WATCH
			State.INVESTIGATE:
				attention = DinoModel.Attention.INVESTIGATE
			State.HUNT:
				if stalking:
					attention = DinoModel.Attention.WATCH
			State.EAT:
				if _food_kind == "browse":
					attention = DinoModel.Attention.BROWSE
		# Feeding in a giant tree's crown the head stays up where the leaves are.
		var head_up := state == State.EAT and _food_kind == "browse" and Game.map.is_giant(_browse_tree)
		model.animate(adt, speed_f, (state == State.EAT and not head_up) or state == State.DRINK or (state == State.SPAR and routine.locked),
				look_yaw, state == State.DOZE or state == State.BASK or (state == State.WALLOW and routine.down), attention, look_pitch,
				# Foot placement only near, and not at Low model detail (it more than doubles the cost of posing).
				Game.map.road_y if _lod == 0 and Settings.models > 0 else Callable())
	if _lod == 3:
		return
	_fx_t -= dt
	if _fx_t <= 0.0 and Game.fx != null:
		_fx_t = 0.18
		var k := size() * maxf(0.7, float(data["bulk"]))
		if absf(speed_f) > 1.3:
			pass   # no dust from running (Matt, 2026-12-12: it did not look good)
		elif state == State.DRINK and randf() < 0.35:
			var fwd := Vector3(sin(yaw), 0, cos(yaw))
			var p := position + fwd * 3.0 * size()
			Game.fx.splash(Vector3(p.x, Game.WATER_LEVEL, p.z), k)
		elif _lod <= 1 and ((state == State.WALLOW and randf() < 0.3) or (state == State.SPAR and routine.locked and randf() < 0.5)):
			Game.fx.dust(position + Vector3(randf_range(-1.0, 1.0) * k, 0.2, randf_range(-1.0, 1.0) * k), k * 0.8)


## How closely it is watched, as of the last frame (`AnimalKernel.dino_draw`):
## 0 within POSE_NEAR of the camera, 1 in view within POSE_FULL, 2 in view
## further off, 3 behind the camera or beyond the render distance. Posing the
## skeleton is the dearest thing an animal does (about 35 microseconds), and
## a reserve holds hundreds: 0 and 1 are posed every frame (footsteps are
## heard near the camera), 2 every third frame, 3 twice a second so it is
## not found frozen when the view turns. Who is stepped is separate from this
## drawn level. In a reserve the script is due every third tick, or every tick
## while the animal is busy, and `dino_due` does not read the camera, so a run
## is the same wherever the player looks and on any graphics preset. Its
## decisions and movement are made for long steps anyway (game speed 4).
const POSE_NEAR := 70.0
const POSE_FULL := 160.0
var _lod := 0


func _surface_height() -> float:
	if not _in_water():
		return Game.map.road_y(position.x, position.z)
	var ground := Game.terrain.height_at(position.x, position.z)
	if swims() and water_habitat.mode != "wade":
		return maxf(ground, Game.WATER_LEVEL - float(data.get("float", 1.5)) * size())
	# A wader stands on the bed, never deeper than its chin.
	return maxf(ground, Game.WATER_LEVEL - wade_depth())


func remove() -> void:
	Game.dinosaurs.erase(self)
	changes += 1
	if Game.selected == self:
		Game.select(null)
	# Nothing that keeps a list of animals from one tick to the next may keep
	# this one: it is freed now, and a sold animal left on a cached exhibit
	# card crashed the inspector (Matt, 2026-12-13). Lists that check each
	# animal as they read it (is_instance_valid, Game.live) need nothing here.
	Exhibit.forget(self)
	ParkSim.shows.erase(self)
	if Game.wildlife != null:
		Game.wildlife.forget(self)
	if Game.staff != null:
		Game.staff.manual_tranq.erase(self)
		Game.staff.manual_treat.erase(self)
	# Its row at once: nothing counts it from now on.
	Animals.drop_dino(self)
	row = -1
	queue_free()


func _init() -> void:
	row = Animals.add_dino(self)
	hunger = 0.2
	thirst = 0.2


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		Animals.drop_dino(self)
		row = -1


# --- Needs -------------------------------------------------------------------

## Hunger, thirst, age, growth, health and the timers are the library's to
## step (`AnimalKernel.dino_needs`, animals.zig `needsOne`): this is one
## animal's, for whoever steps it by hand.
func _update_needs(dt: float) -> void:
	_needs_event(_k.dino_needs_row(row, dt))
	if not dead:
		_after_needs(dt)


## What its needs lead to that is the script's to do.
func _after_needs(dt: float) -> void:
	if not Game.reserve:
		if thirst > 0.75:
			if not _thirst_warned and not loose and not has_water():
				_thirst_warned = true
				Game.post("%s is thirsty and has no water. Dig a pond inside its enclosure (Terrain)." % display_name, "warn")
		elif _thirst_warned and thirst < 0.5:
			_thirst_warned = false
	elif carnivore and growth < 0.5:
		# A hunter's young are fed by their mother while she is near: no
		# hungrier than she is (a little, so they still go to her kills).
		if not is_instance_valid(_mom) or _mom.number != mother:
			_mom = Game.wildlife.by_number(mother) if mother >= 0 else null
		if _mom != null and not _mom.dead and position.distance_squared_to(_mom.position) < Wildlife.FED_REACH * Wildlife.FED_REACH:
			hunger = minf(hunger, maxf(_mom.hunger, 0.45))
	_comfort_t -= dt
	if _comfort_t <= 0.0:
		_comfort_t = 3.0
		comfort = _compute_comfort()
		var fade := pow(0.5, 3.0 / (Exhibit.WATCH_HALF_LIFE * Game.DAY_LENGTH))
		watch_raw *= fade
		watch_clear *= fade
		watch_show *= fade


## The tree cover an animal feels, against its species' `"forest"` (content
## from `COVER_OK` of it). In an exhibit it is the trees round where it stands
## or the exhibit's share of trees as a whole, whichever is more: it lives in
## the whole exhibit, not on the spot it stands on now (Matt, 2026-12-12: the
## spot alone sent Paula after trees every time an animal went to the water
## or the open ground, however wooded the exhibit). In a reserve and loose,
## the spot.
func cover() -> float:
	var map := Game.map
	var here := map.tree_fraction(cell(), COVER_REACH)
	if Game.reserve or loose:
		return here
	var r := exhibit_region()
	if not map.is_exhibit(r):
		return here
	return maxf(here, map.region_tree_share(r))


func _compute_comfort() -> float:
	if Game.reserve:
		return _wild_comfort()
	var map := Game.map
	var my := cell()
	var r := exhibit_region()
	var others := 0
	var kin := 0
	var predators := 0
	for d in Game.dinosaurs:
		if d == self or d.dead or d.carried or d.exhibit_region() != r:
			continue
		others += 1
		if d.species == species:
			kin += 1
		elif d.is_carnivore():
			predators += 1
	var notes: Array[String] = []
	var c := 1.0
	var needed := int(data["space"]) * (others + 1)
	var room := map.region_size(r)
	# Swimmers live in their pool as much as on the land round it.
	room += swim_area(r)
	if room < needed:
		c -= 0.45 * (1.0 - float(room) / needed)
		notes.append("Enclosure too small or crowded")
	var social: Vector2i = data["social"]
	var group := kin + 1
	if group < social.x:
		c -= minf(0.3, 0.15 * (social.x - group))
		notes.append("Lonely: wants a group of %d or more" % social.x)
	elif group > social.y:
		c -= minf(0.3, 0.1 * (group - social.y))
		notes.append("Too many of its own kind")
	var want_forest: float = data["forest"]
	var forest := cover()
	if forest < want_forest * COVER_OK:
		c -= 0.3 * (1.0 - forest / want_forest)
		notes.append(NOTE_TREES)
	if needs_high_fence() and in_weak_pen():
		c -= 0.15
		notes.append("Needs high-security fences: it can break ordinary ones")
	if predators > 0 and not is_carnivore():
		c -= 0.35
		notes.append("Predators in its enclosure")
	if swims():
		var area := swim_area(r)
		if area < WaterHabitat.REQUIRED:
			c -= 0.75 * (1.0 - float(area) / WaterHabitat.REQUIRED)
			notes.append("Needs more enclosed swimming water (%d / %d m²)" % [area * 4, WaterHabitat.REQUIRED * 4])
		elif area < WaterHabitat.LIKED:
			c -= 0.15 * (1.0 - float(area - WaterHabitat.REQUIRED) / (WaterHabitat.LIKED - WaterHabitat.REQUIRED))
			notes.append("Would like more swimming water (%d / %d m²)" % [area * 4, WaterHabitat.LIKED * 4])
	elif not has_water():
		c -= 0.1
		notes.append("No water to drink in its enclosure")
	if hunger > 0.6 or thirst > 0.6:
		c -= maxf(0.0, hunger - 0.6) * 0.6 + maxf(0.0, thirst - 0.6) * 0.6
		notes.append("Hungry or thirsty")
	if sick:
		c -= 0.2
		notes.append("Sick")
	if Game.events != null and Game.events.is_stormy():
		c -= 0.15
		notes.append("Frightened by the storm")
	_comfort_notes = notes
	return clampf(c + EASE_COMFORT * routine.ease, 0.0, 1.0)


## A reserve has no enclosures: what troubles an animal is being alone,
## hunger and thirst, too little cover and storms.
func _wild_comfort() -> float:
	var notes: Array[String] = []
	var c := 1.0
	var social: Vector2i = data["social"]
	var group: int = Game.wildlife.herd_size(self)
	if group < social.x:
		c -= minf(0.3, 0.15 * (social.x - group))
		notes.append("Alone: wants a %s of %d or more" % [Wildlife.group_word(species), social.x])
	var want_forest: float = data["forest"]
	var forest := Game.map.tree_fraction(cell(), 6)
	if forest < want_forest * COVER_OK:
		c -= 0.2 * (1.0 - forest / want_forest)
		notes.append("Wants more trees nearby")
	if hunger > 0.6 or thirst > 0.6:
		c -= maxf(0.0, hunger - 0.6) * 0.6 + maxf(0.0, thirst - 0.6) * 0.6
		notes.append("Hungry or thirsty")
	if beaten > 0.0:
		c -= 0.15
		notes.append("Beaten by a rival")
	if Game.events != null and Game.events.is_stormy():
		c -= 0.15
		notes.append("Frightened by the storm")
	_comfort_notes = notes
	return clampf(c + EASE_COMFORT * routine.ease, 0.0, 1.0)


## What an animal that has lately wallowed, basked, played or won a bout is
## the better for, at most (`DinoRoutine.ease`, 0..1, gone in half a day). Ours.
const EASE_COMFORT := 0.06
const COVER_OK := 0.9      # share of its "forest" an animal is content with (cover)
## The comfort note of a park animal short of cover: since 2026-12-12 cover is
## the exhibit's share of trees (cover()), so it asks for trees in the exhibit.
const NOTE_TREES := "Wants more trees in its exhibit"
const COVER_REACH := 6     # cells round it that count as the trees near it


func _update_loose() -> void:
	if foray != ParkMap.NO_CELL:
		return   # out hunting from its exhibit (Flight): not loose, and its home stays where it is
	var c := cell()
	var r := Game.map.region_of(c)
	if r < 0 and _in_water():
		# Open water is no region: a wader or swimmer is where its bank is, and a
		# loose animal in a lake has not been contained by walking into it.
		var b := water_habitat.bank
		if water_habitat.mode == "" or not Game.map.in_bounds(b) or Game.map.region_of(b) < 0:
			return
		r = Game.map.region_of(b)
	var now := r >= 0 and Game.map.is_region_public(r)
	if now and not loose:
		if stray_why != "":
			_strayed_notice()
		else:
			Game.post("%s has escaped into the park!" % display_name, "alert" if is_carnivore() else "warn")
	elif loose and not now:
		Game.post("%s is contained again." % display_name, "good")
	if not now:
		stray_why = ""
	loose = now
	if not now and r >= 0 and Game.map.region_of(c) == r:
		home_cell = c


## A flyer down outside its exhibit (Flight): Paula says why and what to do.
func _strayed_notice() -> void:
	var why := "The storm blew it off course." if stray_why == "storm" else "Its water is fished out, so it went looking for fish."
	var rangers := Game.count_buildings("ranger") > 0
	var then := "Its collar shows where it is. The rangers will dart it and bring it home." if rangers \
		else "Its collar shows where it is, but we have no rangers to bring it home. Build a %s." % Game.BUILDINGS["ranger_station"]["name"]
	if stray_why == "fish":
		then += " Give its exhibit more water, or fewer animals fishing there, or it will stray again."
	var p := Game.paleo
	if p == null:
		Game.post("%s has strayed from its exhibit. %s %s" % [display_name, why, then], "warn")
		return
	Game.post_actions(_stray_message(weakref(self), {"title": "%s has strayed" % display_name, "text": "%s %s" % [why, then], "kind": "warn",
		"from": "%s %s" % [p.role(), p.person_name], "icon": p.icon()}))


## The buttons, made where no node is captured (a lambda made in a method keeps
## its node, which may be freed before the message goes).
static func _stray_message(me: WeakRef, msg: Dictionary) -> Dictionary:
	msg["actions"] = [["Show me", func() -> void: Dinosaur._show_stray(me), "Select it and follow it with the camera."], ["Close", func() -> void: pass, "Close this."]]
	msg["alive"] = func() -> bool: return Dinosaur._still_astray(me)
	return msg


static func _show_stray(me: WeakRef) -> void:
	var d := me.get_ref() as Dinosaur
	if d != null and not d.dead:
		Game.select(d)
		Game.follow_requested.emit(d)


static func _still_astray(me: WeakRef) -> bool:
	var d := me.get_ref() as Dinosaur
	return d != null and d.loose and not d.dead


func cure() -> void:
	sick = false
	health = minf(1.0, health + 0.15)


## Spayed or neutered by a ranger (`Staff.request_spay`, job "spay"): for good.
func spay() -> void:
	sterile = true
	spay_wanted = false
	breed_t = 0.0


## "spayed" or "neutered".
func spay_word() -> String:
	return "neutered" if male else "spayed"


## A tranquilizer dart: one way to put an animal down for the owner's rifle
## (Rifle, a mission's darts), a ranger's jeep, the helicopter and the owner
## doing their jobs (OwnerJobs) (2026-12-13: the crews' instant
## `tranquilize` was a second version). `dose` is the part of a full dose the
## dart holds for this animal and doses add up. Once they reach 1 the animal
## falls asleep `onset` game-seconds later (it goes about meanwhile) and
## sleeps `sleep`. A dart into a sleeping animal tops its sleep up to `sleep`.
## `from`, where the dart came from, makes it run as from a shot (Vector3.INF:
## it does not). The defaults are the crews' darts, made up for the animal and
## fired from close by: asleep at once, no fright. The rifle's dart holds
## `Rifle.DART_KG` of animal, takes hold `Rifle.DART_ONSET` later and startles.
func dart(sleep: float, dose := 1.0, onset := 0.0, from := Vector3.INF) -> void:
	if dead:
		return
	if state == State.SLEEP:
		sleep_left = maxf(sleep_left, sleep)   # topped up
		return
	dart_dose += dose
	if dart_dose >= 1.0 and onset <= 0.0:
		_put_down(sleep)
		return
	if dart_dose >= 1.0 and dart_in < 0.0:
		dart_in = onset
		_dart_sleep = sleep
	if from != Vector3.INF and state != State.FLEE and startle(from):
		_warn_herd(from, ALARM_NEAR)


## A full dose has taken hold (`dart`).
func _put_down(sleep: float) -> void:
	state = State.SLEEP
	model.fishing_pose(-1.0)
	sleep_left = maxf(sleep_left, sleep)
	_route.clear()
	_speed = 0.0
	_target = null
	stalking = false
	darted = true


## Puts the animal down somewhere else (after a jeep or helicopter move).
func place_at(c: Vector2i) -> void:
	position = Game.map.cell_center(c)
	if foray != ParkMap.NO_CELL:
		_end_foray()
	pen_hidden = false   # until its new exhibit is measured
	routine.bed = ParkMap.NO_CELL
	routine.patrol_post = ParkMap.NO_CELL
	_route.clear()
	_speed = 0.0
	carried = false
	visible = true
	_update_loose()


# --- Decisions ---------------------------------------------------------------

## A reserve's night (Game.dark): the day animals sleep in their herd's bed,
## waking only to a hunter close by, real hunger or thirst. The night
## hunters (`Wildlife.nocturnal`) go about as by day, and prey sees any
## hunter from only NIGHT_SIGHT of the usual distance. The figures are ours.
const NIGHT_SIGHT := 0.6
const NIGHT_APPETITE := 0.75   # hunger from which a day animal leaves its bed to eat
const NIGHT_THIRST := 0.8

func night_rest() -> bool:
	return Game.reserve and Game.dark() and not Wildlife.nocturnal(species)


## Desperation in a reserve (Matt, 2026-12-11: a Deinosuchus starved dozing on
## an islet in a pond; "the animals should get desperate when starving", hunters
## and herbivores alike). The figures are ours. A hunter past DESPERATE hunger
## looks twice as far for a carcass or prey (DESPERATE_SENSE), stops lying in
## wait in the water, gets over being driven off three times as fast, swims off
## an islet with no prey on it and, with nothing in reach, goes far afield
## (`_range_far`) instead of resting. A herbivore past it walks much further for
## grass, sees a hunter from only STARVING_NERVE of the usual distance and does
## not step aside from carnivores that are not hunting: it takes its chances.
const DESPERATE := 0.8
const DESPERATE_SENSE := 2.0
const THIRST_FIRST := 0.8
const DESPERATE_REST := 3.0
const STARVING_NERVE := 0.6

func desperate() -> bool:
	return Game.reserve and growth > 0.3 and (hunger > DESPERATE or (not is_carnivore() and thirst > DESPERATE))


func _decide() -> void:
	_update_loose()
	if state in [State.FLEE, State.RAMPAGE, State.FIGHT]:
		return
	if foray != ParkMap.NO_CELL and _foraging():
		return
	if state != State.HUNT:
		stalking = false
	# A mother's nest and young, in a park too since it breeds there (2026-12-13).
	if _think_n % 2 == 0 and state != State.DEFEND and _guard_brood():
		return
	if is_carnivore() and growth < 0.6 and mother >= 0 and _think_n % 2 == 1 and _hide_from_hunter():
		return
	if is_carnivore() and growth > 0.6:
		_dusk_call()
	if not is_carnivore():
		# The grown of an armed species keep an eye out for their herd.
		var alert := routine.temperament == DinoRoutine.Temperament.WATCHFUL or state == State.WATCH or guards()
		var threat := _nearest_threat((25.0 if alert else 16.0) if not Game.reserve else (Wildlife.ALERT + (10.0 if alert else 0.0)) * (NIGHT_SIGHT if Game.dark() else 1.0) * (STARVING_NERVE if desperate() else 1.0))
		if threat != null:
			if guards():
				if state == State.DEFEND or _confront(threat):
					return
				_route.clear()
				state = State.WATCH
				_timer = 2.0
				_look = threat.position
			else:
				# The young and the unarmed of an armed species run to a grown one.
				if not _run_to_guard(threat.position):
					_flee_from(threat.position)
				if state == State.FLEE:
					# One that was keeping watch saw it from further and calls louder.
					_warn_herd(threat.position, ALARM_WATCH if alert else ALARM_NEAR)
					if alert:
						routine.call_out()
			return
		if state == State.DEFEND:
			return
		if Game.has(&"wary") and _wary_of_owner():
			return
	# Off a fence or a ranger's lane: choosing water again would walk straight back.
	if _vehicle_shy > 0.0 or _for_ranger:
		return
	if state in [State.HUNT, State.TO_FOOD] and thirst > 0.85 and thirst > hunger and _go_drink():
		return
	# The owner on foot nearby comes before anything but a chase already on.
	if is_carnivore() and state != State.HUNT and _hunt_owner():
		return
	if is_carnivore() and state in [State.TO_FOOD, State.EAT] and _food_kind in ["carcass", "goat"] and _give_way():
		return
	match state:
		State.EAT, State.DRINK, State.TO_FOOD, State.TO_WATER, State.YIELD, State.SPAR, State.PLAY, State.DEFEND:
			return
		State.HUNT:
			if _valid_prey(_target):
				return
			state = State.IDLE
			_route.clear()
			_target = null
	var forage := routine.feeding_time() and not is_carnivore()
	var appetite := 0.32 if forage else 0.5
	if Game.reserve and is_carnivore():
		appetite = Wildlife.SCAVENGE   # a carcass sooner than a hunt (see _hunter_eat)
	var dry := 0.55
	if night_rest():
		appetite = maxf(appetite, NIGHT_APPETITE)
		dry = NIGHT_THIRST
	# Near dying of thirst it drinks first, however hungry (2026-12-11: hunters
	# ranging far in desperation died of thirst on the way).
	if thirst > dry and (thirst >= hunger or thirst > THIRST_FIRST) and _go_drink():
		return
	if hunger > appetite and _go_eat():
		return
	if thirst > dry and _go_drink():
		return
	if is_carnivore() and loose and stray_why == "" and hunger > 0.3 and _hunt_visitor():
		return
	if state in [State.IDLE, State.WANDER, State.WATCH, State.INVESTIGATE] and not desperate() and _keep_clear():
		return
	if Game.reserve:
		if state == State.IDLE:
			if Animals.rng.randf() < water_chance() and water_habitat.start(self):
				return
			_look = Vector3.INF
			routine.choose()
		return
	if comfort < 0.3 and growth > 0.6 and Animals.rng.randf() < float(data["aggression"]) * 0.25 + 0.04 and _start_rampage():
		return
	# The biggest animals lean on ordinary fence about twice a day, content or not
	# (a decision comes every 0.7 s or so: about 690 a day).
	if needs_high_fence() and growth > 0.6 and Animals.rng.randf() < 1.0 / 340.0 and in_weak_pen() and _start_rampage(true):
		return
	if state == State.IDLE:
		if Animals.rng.randf() < water_chance() and water_habitat.start(self):
			return
		_look = Vector3.INF
		routine.choose()


func _go_eat() -> bool:
	var my_r := Game.map.region_of(cell())
	if my_r < 0:
		return false
	if not is_carnivore():
		return _land_eat(my_r)
	# A fisher takes half its food from the water: fish when fish is due,
	# unless the water has lately come up empty (`fish_poor`). It waits for
	# that until it is hungrier, in a reserve only with water there to fish
	# in (with none it takes meat like any hunter).
	if fishes() and fish_balance <= 0.0 and fish_poor <= 0.0:
		if _go_fish():
			return true
		if Game.reserve:
			if hunger < 0.6 and swims() and water_habitat.has_pool(self):
				return false
		elif hunger < 0.75 and swims():
			return false
	return _hunter_eat(my_r)


## A hunter's meal, in every mode (Matt, 2026-12-13: one implementation per
## feature; a park's and a reserve's were two ladders until then). The steps
## both take are written once, and the mode gates the others:
##   meat lying about, a dinosaur's carcass before a goat's or a pig's (a
##   reserve's hunter only within its senses, `Wildlife.SENSE`), then a
##   reserve's nest to guard, then the ambush from the water (in a park
##   until it is really hungry, in a reserve until desperate), then a chase
##   (`Predation.pick`: a park's goats and pigs first; a reserve's scored
##   prey from `Wildlife.HUNT_FROM`, easy prey from `OPPORTUNE`), a reserve's
##   raid on a nest, a starving fisher's fish, and then a park's hunter waits
##   for its Livestock Feeder before turning on the dinosaurs it lives with,
##   a reserve's goes looking (its quarry, the nearest herd, the main land,
##   anywhere).
func _hunter_eat(r: int) -> bool:
	var wild := Game.reserve
	var sense := Wildlife.SENSE * (DESPERATE_SENSE if desperate() else 1.0) if wild else INF
	for kinds: int in [Carcass.DINOS, Carcass.STOCK]:
		var meat := Carcass.nearest(position, r, INF, kinds)
		if meat != null and not _shuns(meat) and _flat_dist(meat.position) < sense and _route_to(meat.cell()):
			_target = meat
			_food_kind = "carcass" if kinds == Carcass.DINOS else "goat"
			state = State.TO_FOOD
			return true
	if wild and _tend_nest():
		return true
	if (not desperate() if wild else hunger < 0.75) and water_habitat.lurk(self) > 0:
		return state == State.TO_SWIM
	if not wild:
		var goat: Object = Predation.pick(self, r, Predation.STOCK)
		if goat != null:
			_start_hunt(goat)
			return true
		# A park's Quetzalcoatlus flies out for a wild one (Flight "Hunting outside its exhibit").
		if flight != null and _fly_out():
			return true
	elif _hunt_rest <= 0.0 and growth > 0.3 and hunger > Wildlife.HUNT_FROM:
		var prey: Object = Predation.pick(self, r)
		if prey != null:
			_start_hunt(prey)
			return true
	elif _hunt_rest <= 0.0 and growth > 0.3 and hunger > Wildlife.OPPORTUNE:
		var easy: Object = Predation.easy(self)
		if easy != null:
			_start_hunt(easy)
			return true
	# Eggs come after live prey (Matt, 2026-12-11: the raptors were living
	# on the big hunters' eggs): a nest close by once peckish, one anywhere
	# in its senses only when hungry and nothing else is in reach.
	if wild and hunger > Wildlife.OPPORTUNE and _go_raid(Wildlife.SENSE if hunger > Wildlife.HUNT_FROM else RAID_NEAR):
		return true
	# Nothing else on land: a starving fisher fishes whatever the balance.
	if fishes() and hunger > 0.75 and fish_poor <= 0.0 and _go_fish():
		return true
	if not wild:
		# With a Livestock Feeder it waits for the next goat before turning on
		# the animals it lives with, until it is nearly starving.
		if hunger < 0.85 and Livestock.feeders_in(r) > 0:
			return false
		# Driven off by the herd's defenders: it leaves them be for a while.
		var prey: Object = Predation.pick(self, r, Predation.DINOS) if _hunt_rest <= 0.0 else null
		if prey != null:
			_start_hunt(prey)
			return true
		return false
	# A small hunter goes looking for its natural quarry before it is hungry.
	if hunger > Wildlife.OPPORTUNE and growth > 0.3 and _hunt_rest <= 0.0:
		if state == State.PATROL and _prowl_t > 0.0 and not _route.is_empty():
			return true
		var quarry: Vector2i = Predation.quarry_cell(self)
		if quarry != ParkMap.NO_CELL and _route_to(quarry):
			_prowl_t = 10.0
			state = State.PATROL
			return true
	# Nothing in reach of its senses: it goes looking, toward the nearest herd.
	if hunger > Wildlife.PROWL_FROM and growth > 0.3:
		if state == State.PATROL and _prowl_t > 0.0 and not _route.is_empty():
			return true
		var toward: Vector2i = Game.wildlife.prowl_cell(self)
		if toward != ParkMap.NO_CELL and _route_to(toward):
			_prowl_t = 10.0
			state = State.PATROL
			return true
	# Stranded on land with nothing to eat (an islet): a swimmer swims for
	# the main land. With still nothing, a desperate hunter ranges far.
	if hunger > Wildlife.HUNT_FROM and swims() and water_habitat.leave_islet(self):
		return true
	return desperate() and _range_far()


# --- Hunting outside its exhibit (a park's Quetzalcoatlus, Flight) ----------

## At home, with meat due and none in its exhibit: it flies out to the nearest
## wild goat or pig in reach (`Flight.may_foray`, `foray_prey`) and comes down
## short of it. True if it went.
func _fly_out() -> bool:
	if _foray_rest > 0.0 or not Flight.may_foray(self):
		return false
	_foray_rest = Flight.FORAY_LOOK
	var found: Array = Flight.foray_prey(self)
	if found[0] == null:
		return false
	var prey: Stock = found[0]
	foray = cell()
	_foray_t = 0.0
	_target = null   # chosen again once down: it will have moved
	_route.clear()
	_speed = 0.0
	_fly_check = false
	stalking = false
	state = State.PATROL
	flight.start_to(self, Game.map.cell_center(found[1]), "")
	Game.post("%s flew out of its exhibit to hunt a wild %s." % [display_name, prey.kind], "info", true)
	return true


## Out hunting (first in `_decide`): it hunts the wild goats and pigs near
## it, takes up meat lying near, and with neither, or out too long, flies
## home. False once the trip is over: home, or its exhibit is gone (then it
## is loose where it stands, and the rangers bring it home).
func _foraging() -> bool:
	var map := Game.map
	var home := map.region_of(foray)
	if Game.reserve or flight == null or not map.is_exhibit(home):
		_end_foray()
		_update_loose()
		return false
	if flight.active:
		return true
	var r := map.region_of(cell())
	if r == home:
		_end_foray()
		return false
	if state == State.TO_FOOD and is_instance_valid(_target) and _target is Stock:
		return true   # on its way to its kill (or meat lying near): it takes that home
	if _foray_t < Flight.FORAY_MOST:
		if state == State.HUNT and _valid_prey(_target):
			return true
		var meat := Carcass.nearest(position, r, Flight.FORAY_NEAR, Carcass.STOCK)
		if meat != null and _route_to(meat.cell()):
			_target = meat
			_food_kind = "goat"
			state = State.TO_FOOD
			return true
		var prey: Stock = Game.livestock.nearest(position, r) if Game.livestock != null else null
		if prey != null and _flat_dist(prey.position) < Flight.FORAY_NEAR:
			_start_hunt(prey)
			return true
	_fly_home(null)
	return true


## Out hunting: it flies home to the cell it left from, with `meat` (a
## carcass, or null) hanging under it (`_carry_along`).
func _fly_home(meat: Stock) -> void:
	if meat != null and meat.dead and not meat.aloft and not meat.is_queued_for_deletion():
		carry = meat
		meat.aloft = true
		_target = meat
		_food_kind = "goat"
		state = State.TO_FOOD   # on to eat it, once home
	else:
		_target = null
		state = State.WANDER
		_foray_rest = Flight.FORAY_REST   # an empty trip: not again for a while
	_route.clear()
	_speed = 0.0
	_fly_check = false
	stalking = false
	flight.start_to(self, Game.map.cell_center(foray), "")
	_carry_along()


## The carcass it is flying home hangs under it. Moved in its row in the
## library, so it is drawn between ticks as the flyer is (`Flight.carry_point`).
func _carry_along() -> void:
	if carry == null:
		return
	if not is_instance_valid(carry) or carry.is_queued_for_deletion() or carry.row < 0:
		carry = null
		return
	if flight == null or not flight.active:
		return
	var p := Flight.carry_point(self)
	_k.sset(carry.row, Animals.S_X, p.x)
	_k.sset(carry.row, Animals.S_Y, p.y)
	_k.sset(carry.row, Animals.S_Z, p.z)
	_k.sset(carry.row, Animals.S_HEADING, _heading)


## Down from a flight (`Flight.land`): a carcass it carried is set down before
## it, and back in its exhibit a hunting trip is over (it goes on to eat).
func _landed() -> void:
	if carry != null:
		_set_down()
	if foray == ParkMap.NO_CELL:
		return
	if dead or Game.map.region_of(cell()) == Game.map.region_of(foray):
		_end_foray()
	else:
		_think = 0.0   # out there: it looks about at once
		if state == State.PATROL:
			state = State.IDLE


## The carcass it carried, on the ground before it.
func _set_down() -> void:
	if not is_instance_valid(carry) or carry.is_queued_for_deletion():
		carry = null
		return
	var meat: Stock = carry
	carry = null
	meat.aloft = false
	var map := Game.map
	var p := position + Vector3(sin(_heading), 0.0, cos(_heading)) * (girth() + 0.6)
	var c := map.world_to_cell(p)
	if not map.in_bounds(c) or not map.is_walkable(c) or map.is_water(c) or map.region_of(c) != map.region_of(cell()):
		p = position
	meat.place(p)
	meat.region = map.region_of(meat.cell())


## The trip is over: home, dead, set down by hand, or its exhibit gone. A
## carcass it holds is set down, unless it is still in the air with it.
func _end_foray() -> void:
	foray = ParkMap.NO_CELL
	_foray_t = 0.0
	if carry != null and (flight == null or not flight.active):
		_set_down()


## A Herbivore Feeder of its exhibit (`r`), for when the land is eaten down.
## A reserve has none.
func _go_feeder(r: int) -> bool:
	if is_carnivore():
		return false
	var map := Game.map
	var best_b: Building = null
	var best_c := Vector2i.ZERO
	var best_d := INF
	for b in Game.buildings:
		if b.data.get("kind", "") != "feeder" or b.data.get("diet", "") != data["diet"]:
			continue
		for c in map.access_cells(b, "dino"):
			if map.region_of(c) != r or _was_missed(c) or not _cell_fits(c):
				continue
			var dist := position.distance_squared_to(map.cell_center(c))
			if dist < best_d:
				best_d = dist
				best_b = b
				best_c = c
	if best_b != null and _route_to(best_c):
		_target = best_b
		_food_kind = "feeder"
		state = State.TO_FOOD
		return true
	return false


## Kilograms of plants a day one Herbivore Feeder counts as. They store none.
const FEEDER_KG := 400.0
## Of the eating decisions that still take the land when feeders cover the herd.
const LAND_SHARE := 0.15


## 0..1, the exhibit's herbivore feeders against what its herbivores eat in a
## day. No feeders, or no herbivores, is 0: `_land_eat` then draws no extra
## number, so a reserve with none keeps its old run.
func _feeder_coverage(r: int) -> float:
	var n := 0
	var map := Game.map
	for b in Game.buildings:
		if b.data.get("kind", "") != "feeder" or b.data.get("diet", "") != "herbivore":
			continue
		# No player switch on a herbivore feeder (that button is the Livestock
		# Feeder's), so every one that opens into the region counts.
		for c in map.access_cells(b, "dino"):
			if map.region_of(c) == r:
				n += 1
				break
	if n == 0:
		return 0.0
	var need := 0.0
	for d in Game.dinosaurs:
		if d.dead or d.carnivore or d.loose or d.carried or d.exhibit_region() != r:
			continue
		need += d.food_per_day()
	if need <= 0.0:
		return 0.0
	return clampf(float(n) * FEEDER_KG / need, 0.0, 1.0)


## What herbivores eat, in a park and a reserve alike (Matt, 2026-12-15: enough
## Herbivore Feeders, and they eat much less of the land; one way for both).
## Coverage 0 is the land path below and draws no extra number. Otherwise the
## chance of trying a feeder first is coverage times (1 - LAND_SHARE); a miss,
## or a feeder that cannot be reached, falls through to the land, and the land
## path still tries the feeder once at the end so the roll cannot starve it.
## Browsers feed from trees, grazers from grass, some from both (Wildlife.ECO
## "browse"); a pure browser grazes only when it is starving.
func _land_eat(r: int) -> bool:
	var coverage := _feeder_coverage(r)
	if coverage > 0.0:
		if Animals.rng.randf() < coverage * (1.0 - LAND_SHARE) and _go_feeder(r):
			return true
	var share := Wildlife.browse_share(species)
	if share > 0.0 and Animals.rng.randf() < share and _go_browse(r):
		return true
	if share >= 1.0 and hunger < 0.85:
		return _go_browse(r) or _go_feeder(r)
	var here := cell()
	if Game.livestock.pasture(here) >= 0.25:
		_route.clear()
		_target = null
		_goal_cell = here
		_food_kind = "graze"
		state = State.EAT
		_timer = 8.0
		return true
	var fresh: Vector2i = Game.wildlife.fresh_ground(self, here, 60 if desperate() else 28 if hunger > 0.7 else 9)
	if fresh != ParkMap.NO_CELL and _route_to(fresh):
		_target = null
		_food_kind = "graze"
		state = State.TO_FOOD
		return true
	if share > 0.0 and _go_browse(r):
		return true
	if _go_feeder(r):
		return true
	return desperate() and _range_far()


## A desperate animal with nothing in reach sets off 50 to 120 m in a random
## direction on its own land, so it ends up where it has not looked.
func _range_far() -> bool:
	if state == State.PATROL and _prowl_t > 0.0 and not _route.is_empty():
		return true
	var map := Game.map
	var r := map.region_of(cell())
	for k in 8:
		var ang := Animals.rng.randf() * TAU
		var dist := Animals.rng.randf_range(25.0, 60.0)
		var c := cell() + Vector2i(roundi(cos(ang) * dist), roundi(sin(ang) * dist))
		if map.in_bounds(c) and map.region_of(c) == r and _route_to(c):
			_prowl_t = 20.0
			_target = null
			state = State.PATROL
			return true
	return false


## Which tree to feed from (2026-12-13, so browsers spread over their trees
## and a herd that has the trees for it kills none): a leafy giant for one that
## reaches it, else the best of the trees close by, else, when those are thin
## (or there are none and it is hungry), of those further off. Under hunger `THIN_FROM` it leaves trees with less
## than Wildlife.STRAIN_BELOW of their leaves alone (eating into them strains
## them); hungrier, it takes anything with a quarter left.
func _go_browse(r: int) -> bool:
	var tree_c := _nearest_giant(r, 24)
	if tree_c != ParkMap.NO_CELL and Game.wildlife.browse(tree_c) < LEAFY:
		tree_c = ParkMap.NO_CELL
	if tree_c == ParkMap.NO_CELL:
		tree_c = _nearest_tree(r, 10)
		# None close by and hungry, or only thin ones: further off.
		if (tree_c == ParkMap.NO_CELL and hunger > 0.5) or (tree_c != ParkMap.NO_CELL and Game.wildlife.browse(tree_c) < LEAFY):
			var far := _nearest_tree(r, 24)
			if far != ParkMap.NO_CELL:
				tree_c = far
	if tree_c == ParkMap.NO_CELL:
		tree_c = _nearest_giant(r, 24)
	if tree_c == ParkMap.NO_CELL:
		return false
	# Stand beside the foliage, on a cell its body can occupy. The nearest
	# such cell first; one it cannot stand on is not a goal. With none, the
	# tree itself (the old fallback) and then the tree is passed over.
	var stands: Array[Vector2i] = []
	for dir in ParkMap.DIRS8:
		var c := tree_c + dir
		if Game.map.can_step(c, tree_c):
			stands.append(c)
	if stands.is_empty():
		stands.append(tree_c)
	var left: Array[Vector2i] = []
	left.assign(stands)
	var fitted := false
	while not left.is_empty():
		var stand := left[0]
		var best := _stand_score(stand)
		for c in left:
			var score := _stand_score(c)
			if score < best:
				best = score
				stand = c
		left.erase(stand)
		if not _cell_fits(stand):
			continue
		fitted = true
		if not _route_to(stand):
			continue
		_browse_tree = tree_c
		_target = null
		_food_kind = "browse"
		state = State.TO_FOOD
		return true
	if not fitted:
		_miss(tree_c)
	return false


## Cells of swimming water enclosed in exhibit `r` (swimmers only).
func swim_area(r: int) -> int:
	if not swims():
		return 0
	water_habitat.survey(r)
	return water_habitat.parent.size()


## How likely an idle moment is spent going into the water: swimmers most of
## the time, the rest now and then (species data `"wade"`), more in the
## midday heat and when a little thirsty.
func water_chance() -> float:
	if swims():
		return 0.9 if data.get("ambush", false) else 0.65
	var p := float(data.get("wade", 0.07))
	if Game.day_time > 0.36 and Game.day_time < 0.62:
		p *= 1.6
	if thirst > 0.3:
		p *= 1.5
	return p if growth > 0.3 else 0.0


## Whether there is water this animal can reach from where it stands.
func has_water() -> bool:
	if _in_water():
		return true
	var r := Game.map.region_of(cell())
	return r >= 0 and not Game.map.drink_shore(r).is_empty()


## To the water: the bank the library picks for it (`AnimalKernel.dino_find_water`,
## the goats' and pigs' own finder). Drinking neighbors occupy a little
## shoreline, so a herd gathers at one bend of the pond without all walking
## onto the same cell; `near`, a companion's bank, draws it alongside.
func _go_drink(near := ParkMap.NO_CELL) -> bool:
	var map := Game.map
	var r := map.region_of(cell())
	if r < 0:
		return false
	var busy := PackedInt64Array()
	for d in Game.dinosaurs:
		if d != self and not d.carried and d.state in [State.TO_WATER, State.DRINK] and map.in_bounds(d._goal_cell):
			busy.append(map.idx_v(d._goal_cell))
	var near_i := map.idx_v(near) if map.in_bounds(near) else -1
	# One bad bank is not enough when several along a fence will not do: try
	# a few, each time skipping the neighborhood of the last refusal, and do
	# not take a bank its body cannot face the water from.
	var bad := _bad_water
	var tried := {}
	for _attempt in 6:
		var best := _k.dino_find_water(position.x, position.z, r, near_i, busy, bad.x, bad.y)
		if best < 0:
			break
		var c := map.cell_of(best)
		if tried.has(c):
			break
		tried[c] = true
		if not _bank_fits(c):
			_pass(c)
			bad = c
			continue
		if _route_to(c):
			_target = null
			state = State.TO_WATER
			return true
		bad = c
	if bad != _bad_water:
		_bad_water = bad
	return false


## Where on the carcass they stand, from its place: on the flank that lies uppermost
## (the model falls onto its side, back toward its own -X).
func vulture_perch() -> Vector3:
	return global_transform.basis * Vector3(-0.8 * model._hip * model._size, 0.8 * model._size + 0.8 * girth(), 0.0)


func _hunt_visitor() -> bool:
	var best: Visitor = null
	var best_d := 40.0 * 40.0
	for v in Game.visitors:
		if v.dead or v.hidden or v.emergency != "":
			continue
		var dist := position.distance_squared_to(v.position)
		if dist < best_d and _valid_prey(v):
			best_d = dist
			best = v
	if best == null:
		return false
	_target = best
	state = State.HUNT
	stalking = false
	_repath = 0.0
	return true


## The owner on foot (Matt, 2026-12-11): a carnivore in his region goes for
## him within OWNER_NOTICE meters whatever its hunger, and within
## OWNER_HUNGRY once it is hungry (`hunger` over 0.3, as for guests). A
## dozing animal notices only at half the distance; the young leave him be.
const OWNER_NOTICE := 22.0
const OWNER_HUNGRY := 45.0

## Raptors by night (Matt, 2026-12-12, from the survival list he approved:
## "Raptors stalk in packs after dark and circle your fire."). After dark in a
## reserve a pack hunter that is nocturnal (`night_pack`: the Deinonychus)
## looks for him from OWNER_HUNGRY whatever its hunger, and the one that finds
## him brings its packmates within Wildlife.PACK_REACH (`_rally`). A burning
## fire still keeps them off him, but they do not give up: they circle it at
## CIRCLE meters (`_circle`), each at its own place on the ring, until the
## fire burns out (then they come) or day breaks (then they leave). Ours.
const CIRCLE := 13.0
const CIRCLE_TURN := 0.18      # radians a second round the fire
const CIRCLE_TRIES := 6        # places round the ring tried for one it can reach

## One step of a chase's clock, on land and in the water: in a mode whose hunts
## give up (`Game.has(&"hunts_give_up")`), a chase not won in `Wildlife.CHASE`
## is given up and the hunter rests `Wildlife.HUNT_REST` (true: the caller
## drops the chase).
func chase_spent(dt: float) -> bool:
	if not Game.has(&"hunts_give_up"):
		return false
	_hunt_t += dt
	if _hunt_t <= Wildlife.CHASE:
		return false
	_hunt_rest = Wildlife.HUNT_REST
	return true


func night_pack() -> bool:
	return Game.reserve and Game.dark() and Wildlife.nocturnal(species) and is_carnivore() and int(Wildlife.ECO[species]["herd"]) >= Wildlife.PACK_LEADS and growth >= 0.4


func _rally(pl: Player) -> void:
	var n := 0
	for m in Game.dinosaurs:
		if m == self or m.dead or m.carried or m.species != species or m.band != band or not m.night_pack() \
				or m.state in [State.HUNT, State.FIGHT, State.SLEEP, State.FLEE, State.EAT] \
				or position.distance_squared_to(m.position) > Wildlife.PACK_REACH * Wildlife.PACK_REACH or not m._valid_prey(pl):
			continue
		m._target = pl
		m.state = State.HUNT
		m.stalking = false
		m._hunt_t = 0.0
		m._repath = 0.0
		m._menace_t = 0.0
		n += 1
	if n > 0:
		var pack := String(Game.SPECIES[species]["name"])
		pl.say("You", "%s %s pack is hunting you!" % [Article.choose(pack), pack])


## One step of the ring round the fire that guards him: true while it circles.
func _circle(pl: Player, dt: float) -> bool:
	var fire := Campfire.near(pl.position, Campfire.GUARD)
	if fire == null or hunger >= Campfire.STARVING:
		return false
	_hunt_t = 0.0   # a siege is no chase: it does not tire of it
	# The park number, not the instance id: which way it circles has to be the
	# same whenever this animal is loaded.
	_circle_a += CIRCLE_TURN * dt * (1.0 if number % 2 == 0 else -1.0)
	_repath -= dt
	if _repath <= 0.0 or _route.is_empty():
		_repath = 1.2
		# Its place on the ring can be a tree or water: the nearest open
		# cell, or a step further round (it stood still before 2026-12-13).
		var routed := false
		for i in CIRCLE_TRIES:
			var a := _circle_a + float(number % 628) * 0.01
			var at := Game.map.nearest_walkable(Game.map.world_to_cell(fire.global_position + Vector3(sin(a), 0, cos(a)) * CIRCLE), 1)
			if at != ParkMap.NO_CELL and _route_to(at):
				routed = true
				break
			_circle_a += TAU / float(CIRCLE_TRIES)
		if not routed:
			_face(fire.global_position)
	if pl.alive_time - pl.circled_at > 60.0:
		pl.circled_at = pl.alive_time
		pl.say("You", "They circle the fire. Keep it burning.")
	return true


var _circle_a := 0.0


func _hunt_owner() -> bool:
	var pl: Player = Game.player
	if pl == null or growth < 0.4:
		return false
	# The hidden camera driver is never prey. On land the herd judges
	# livestock as usual. In water the played swimmer has no land region.
	var target: Node3D = pl
	if pl.animal != null:
		if not pl.animal.alive() or not pl.animal.body is Stock or not pl.animal.body.in_water():
			return false
		target = pl.animal.body
	elif not pl.exposed():
		return false
	if water_habitat.snub > 0.0 and target.in_water():
		return false   # it waited for him at the bank and gave up (WaterHabitat.BANK_SNUB)
	var reach := OWNER_HUNGRY if hunger > 0.3 or night_pack() else OWNER_NOTICE
	if state == State.DOZE:
		reach *= 0.5
	if Game.dark() and Wildlife.nocturnal(species):
		reach /= Player.NIGHT_SEEN   # it sees in the dark
	var dist := _flat_dist(target.position)
	if target is Stock:
		if dist > reach:
			return false
	elif dist > reach * Player.STEALTH_MOST or not pl.noticed_by(eye_point(), reach):
		return false
	if not _valid_prey(target):
		return false
	_start_owner_hunt(target)
	return true


func _start_owner_hunt(pl: Node3D) -> void:
	_target = pl
	state = State.HUNT
	stalking = false
	_hunt_t = 0.0
	_repath = 0.0
	if pl is Player:
		pl.hunted_by(self)
	# In a reserve one that sees him from a way off stops and roars before it
	# comes (2026-12-11, ours): he hears it, and has a moment to shoot or run.
	_menace_t = 0.0
	if Game.reserve and _flat_dist(pl.position) > OWNER_MENACE_FROM and not _in_water():
		_menace_t = OWNER_MENACE
		model.roar()
		Audio.contact_call(self)
	if pl is Player and night_pack():
		_rally(pl)


const OWNER_MENACE_FROM := 14.0   # meters beyond which a hunter roars at him first (reserve)
const OWNER_MENACE := 1.5         # game-seconds it stands roaring
var _menace_t := 0.0


## These bodies can leave the land graph while a hunter follows.
static func player_prey(t: Object) -> bool:
	return t is Player or (t is Stock and t.controlled)


func _valid_prey(t) -> bool:
	if t == null or not is_instance_valid(t) or t.dead:
		return false
	if player_prey(t):
		if _flat_dist(t.position) > Player.outran():
			return false
		if t is Player:
			if not t.exposed():
				return false
			if Game.reserve and Campfire.guards(t.position, hunger) and not night_pack():
				return false   # a burning fire keeps him safe except from a pack at night
			if Game.staff != null and Game.staff.guard_near(t.position, Guard.SHIELD):
				return false
		# From the water it is after him on its own region's land (its bank
		# says which), and him in the water if that water reaches its region.
		var mine := exhibit_region()
		if t.in_water():
			return WaterHabitat.owner_touches(t, mine)
		var r := Game.map.region_of(Game.map.world_to_cell(t.position))
		return r >= 0 and r == mine
	if t is Visitor and (t.hidden or t.emergency != ""):
		return false
	# A security guard keeps it off the guests round him (Guard.SHIELD).
	if t is Visitor and Game.staff != null and Game.staff.guard_near(t.position, Guard.SHIELD):
		return false
	if t is Dinosaur and t.carried:
		return false
	return Game.map.region_of(Game.map.world_to_cell(t.position)) == Game.map.region_of(cell())


## The tree of exhibit `r` within `radius` cells it would rather feed from:
## near and leafy, leaves counting for much more (see `_go_browse`). Giants
## only for those that reach them (`giants`: only giants).
func _nearest_tree(r: int, radius: int, giants := false) -> Vector2i:
	var map := Game.map
	var my := cell()
	var best := ParkMap.NO_CELL
	var best_d := INF
	var tall := reaches_giants()
	var least := 0.25 if hunger >= THIN_FROM else Wildlife.STRAIN_BELOW
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var c := my + Vector2i(dx, dz)
			if not map.in_bounds(c):
				continue
			var kind := map.tree[map.idx_v(c)]
			if kind == 0 or map.region_of(c) != r:
				continue
			if (kind == ParkMap.TREE_GIANT and not tall) or (giants and kind != ParkMap.TREE_GIANT):
				continue
			if _was_missed(c):
				continue   # its body could not get to it lately
			var left: float = Game.wildlife.browse(c)
			if left < least:
				continue   # stripped (or dead): its leaves grow back in a few days
			# The leafier tree a good way off before a thin one close by, so a
			# herd spreads over its trees instead of stripping the nearest.
			var score := (dx * dx + dz * dz + 4.0) / (left * left * left * left)
			if score < best_d:
				best_d = score
				best = c
	return best


func _nearest_threat(radius: float) -> Dinosaur:
	var my_r := Game.map.region_of(cell())
	var nearest: Dinosaur
	var best := radius * radius
	if my_r < 0:
		return null
	# The carnivores about, from the index (as of the tick's start: a little wider).
	_fresh()
	for hr in _k.dinos_near(position.x, position.z, radius + 3.0, Animals.E_CARNIVORE, Animals.E_DEAD | Animals.E_CARRIED):
		var d := Animals.dino_of(hr)
		if d == null or d.dead or d.carried:
			continue
		var distance := position.distance_squared_to(d.position)
		# In a reserve a hungry hunter on the prowl is a threat too, nearer.
		if d.state != State.HUNT and not (Game.reserve and d.state == State.PATROL and d.growth > 0.5 \
				and distance < radius * radius * PROWL_SEEN * PROWL_SEEN):
			continue
		if distance >= best or my_r < 0:
			continue
		if d.stalking:
			# One coming in low is seen from closer (see "Stalking").
			var k := _notice(d)
			if distance >= radius * radius * k * k:
				continue
		if Game.map.region_of(d.cell()) == my_r:
			nearest = d
			best = distance
	return nearest


## Only a direct sighting starts an alarm, so it cannot echo around the herd.
## Those of its kind within `reach` meters run from `from` (the armed and
## grown stay: they face it).
func _warn_herd(from: Vector3, reach := ALARM_NEAR) -> void:
	var r := Game.map.region_of(cell())
	_fresh()
	for hr in _k.dinos_near(position.x, position.z, reach + 3.0, 0, Animals.E_DEAD | Animals.E_CARRIED):
		var d := Animals.dino_of(hr)
		if d == null or d == self or d.species != species or d.dead or d.carried or d.state in [State.FLEE, State.SLEEP, State.RAMPAGE, State.DEFEND]:
			continue
		if d.guards() or d._in_water():
			continue
		if position.distance_squared_to(d.position) < reach * reach and Game.map.region_of(d.cell()) == r:
			if not d._run_to_guard(from):
				d._flee_from(from)


func _flee_from(from: Vector3) -> void:
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	var away := Vector3(position.x - from.x, 0, position.z - from.z).normalized()
	var far := WILD_FLEE if Game.reserve else 1.0
	for dist: int in [12, 8, 5]:
		var c := my + Vector2i(roundi(away.x * dist * far), roundi(away.z * dist * far))
		if map.region_of(c) == r and _route_to(c):
			state = State.FLEE
			return
	var best := ParkMap.NO_CELL
	var best_score := -INF
	for k in 16:
		var c := my + Vector2i(Animals.rng.randi_range(-12, 12), Animals.rng.randi_range(-12, 12))
		if map.region_of(c) != r:
			continue
		var p := map.cell_center(c)
		var score := p.distance_to(from) - p.distance_to(position) * 0.3
		if score > best_score:
			best_score = score
			best = c
	if best != ParkMap.NO_CELL and _route_to(best):
		state = State.FLEE


## Goes for the nearest fence; `testing`: the nearest basic fence, further
## afield, by a big animal that doesn't need to be unhappy to try it.
func _start_rampage(testing := false) -> bool:
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	var best_e := ParkMap.NO_EDGE
	var best_c := my
	var best_d := 1 << 30
	var reach := 24 if testing else 10
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c := my + Vector2i(dx, dz)
			if map.region_of(c) != r:
				continue
			for e in map.cell_edges(c):
				if testing and map.edge_kind(e) != ParkMap.FENCE_BASIC:
					continue
				if map.edge_hp(e) > 0.0 and dx * dx + dz * dz < best_d:
					best_d = dx * dx + dz * dz
					best_e = e
					best_c = c
	if best_e == ParkMap.NO_EDGE or not _route_to(best_c):
		return false
	_target_edge = best_e
	_timer = 40.0
	state = State.RAMPAGE
	if testing:
		Game.post("%s is leaning on an ordinary fence! %s need high-security fences." % [display_name, data["name"]], "alert")
	else:
		Game.post("%s is unhappy and attacking a fence!" % display_name, "warn")
	return true


# --- Stalking ----------------------------------------------------------------
## A hunter does not run at its prey from wherever it first wants it: it comes
## in at a walk, low, and breaks into its run only within `rush_reach()`, when
## its prey has seen it, or after STALK_MOST game-seconds. Prey sees a stalker
## at STALK_SEEN of the usual distance: less with its head down or the hunter
## among trees, more for one keeping watch (`DinoRoutine.on_watch`, a
## watchful temperament). The figures are ours.
const STALK_RUSH := 10.0      # meters, beside its own reach, from which it rushes
const STALK_MOST := 45.0
const STALK_PACE := 0.85      # of its walking speed
const STALK_SEEN := 0.55
const ALARM_NEAR := 12.0      # meters within which its kind runs when it bolts
const ALARM_WATCH := 28.0     # and when the one that saw it was keeping watch


func rush_reach() -> float:
	return STALK_RUSH + 3.4 * size()


## Whether prey already knows it is hunted.
static func on_guard(prey: Object) -> bool:
	if prey is Dinosaur:
		return (prey as Dinosaur).state in [State.FLEE, State.DEFEND]
	if prey is Stock:
		return (prey as Stock).state == "flee"
	return true


func _start_hunt(prey: Object) -> void:
	_target = prey
	state = State.HUNT
	_hunt_t = 0.0
	_repath = 0.0
	_stalk_t = 0.0
	stalking = _flat_dist(prey.position) > rush_reach() and not on_guard(prey)
	if stalking:
		# A packmate already running at it: no use creeping.
		for d in Game.dinosaurs:
			if d != self and d.state == State.HUNT and d._target == prey and not d.stalking:
				stalking = false
				break


func _stalk(dt: float) -> void:
	_stalk_t += dt
	if _stalk_t < STALK_MOST and _flat_dist(_target.position) >= rush_reach() and not on_guard(_target):
		return
	# The rush: the whole pack goes at once.
	for d in Game.dinosaurs:
		if d.state == State.HUNT and d._target == _target:
			d.stalking = false
	if _lod <= 1 and bulk() >= 1.0:
		model.roar()


## How much of the usual distance it sees stalking hunter `h` at.
func _notice(h: Dinosaur) -> float:
	var k := STALK_SEEN
	if state == State.WATCH or routine.temperament == DinoRoutine.Temperament.WATCHFUL:
		k *= 1.6
	elif state in [State.EAT, State.DRINK, State.DOZE, State.WALLOW, State.BASK, State.SPAR]:
		k *= 0.7
	if Game.map.tree_fraction(h.cell(), 1) > 0.3:
		k *= 0.75
	return minf(1.0, k)


# --- Defending the herd ------------------------------------------------------
## The grown animals of an armed species (Triceratops, Stegosaurus,
## Ankylosaurus, and a Brachiosaurus by its bulk) do not only stand their
## ground: when a hunter comes for one of their kind within DEFEND_REACH they
## put themselves in its way and strike it when it comes in reach
## (`State.DEFEND`). The young and the half-grown run to the nearest of them
## instead of away. A hunter struck by a defender breaks off once its health is
## under `break_at()`: BREAK_FED when it is only hungry, down to BREAK_STARVING
## as it starves (Matt, 2026-12-11: hunters gave up too easily against an
## armored herd; it was 0.8, and 0.5 when starving), and then leaves dinosaurs
## alone for DRIVEN_OFF game-seconds. The figures are ours.
const STAND := 18.0           # the `defense` from which a grown animal faces a hunter
const DEFEND_REACH := 24.0    # meters from it to the one of its kind that is hunted
const DEFEND_CHARGE := 14.0   # meters from which it goes at the hunter itself
const DEFEND_TIME := 14.0
const DEFEND_HIT := 0.6       # of its `defense` a second, on a hunter in reach
const SHELTER := 30.0         # meters the young run to a grown one from
const NIGHT_BURN := 0.5        # hunger asleep at night in a reserve, as a share of awake
const OUTMATCHED := 90.0      # game-seconds an outmatched hunter leaves dinosaurs alone (2026-12-11)
const FRAGILE := 16.0         # a hunter with less health than this many seconds of a defender's blows breaks off at the first (2026-12-11)
const DRIVEN_OFF := 25.0       # it was 40
const BREAK_FED := 0.6          # health a hunter at hunger 0.5 breaks off under
const BREAK_STARVING := 0.3     # ... and one at hunger 0.95


## Health under which a hunter struck by a defender gives up its hunt.
func break_at() -> float:
	return lerpf(BREAK_FED, BREAK_STARVING, clampf((hunger - 0.5) / 0.45, 0.0, 1.0))


func guards() -> bool:
	return float(data["defense"]) >= STAND and growth > 0.7


func _confront(threat: Dinosaur) -> bool:
	if health < 0.35 or _in_water():
		return false
	var quarry: Variant = threat._target
	var mine: bool = quarry == self
	if not mine and is_instance_valid(quarry) and quarry is Dinosaur:
		var q := quarry as Dinosaur
		mine = q.species == species and (_flat_dist(q.position) < DEFEND_REACH or q.mother == number)
	if not mine:
		return false
	if state != State.DEFEND:
		_roar_t = 0.0
	_target = threat
	state = State.DEFEND
	_timer = DEFEND_TIME
	_repath = 0.0
	return true


func _defend(dt: float) -> void:
	var foe := _target as Dinosaur
	_timer -= dt
	if foe == null or not is_instance_valid(foe) or foe.dead or foe.carried or not foe._menacing() or _timer <= 0.0 \
			or Game.map.region_of(foe.cell()) != Game.map.region_of(cell()):
		_route.clear()
		state = State.WATCH
		_timer = 3.0
		_look = foe.position if foe != null and is_instance_valid(foe) else Vector3.INF
		_target = null
		return
	_look = foe.position
	var dist := _flat_dist(foe.position)
	if dist < 2.6 * size() + 1.2 + foe.bulk() * 1.2 and clear_ground_to(foe.position):
		_route.clear()
		_face(foe.position)
		foe.take_damage(power() * DEFEND_HIT * dt, self, Blow.DEFENDER)
		_roar_t -= dt
		if _roar_t <= 0.0:
			_roar_t = Animals.rng.randf_range(3.0, 5.0)
			model.roar()
			Audio.contact_call(self)
		return
	_repath -= dt
	if _repath > 0.0 and not _route.is_empty():
		return
	_repath = 0.7
	var quarry: Variant = foe._target
	if foe._food_kind == "eggs" and foe.state in [State.TO_FOOD, State.EAT]:
		quarry = null   # a nest raider: straight at it
		dist = 0.0
	var goal := foe.position
	if dist > DEFEND_CHARGE:
		if quarry == self or not is_instance_valid(quarry) or not (quarry is Node3D or quarry is Visitor):
			# It is the one hunted: it turns to face it and waits.
			_route.clear()
			_face(foe.position)
			return
		# Between the hunter and the one it is after.
		var quarry_at: Vector3 = quarry.position
		goal = quarry_at.lerp(foe.position, 0.35)
	if not _route_to(Game.map.world_to_cell(goal)):
		_face(foe.position)


## A hunter struck by an animal defending its herd (`take_damage` with
## `Blow.DEFENDER`): a dinosaur, or a pig standing up to it (`Stock.power`).
## A small hunter does not trade blows with an armed animal
## it cannot outlast (FRAGILE: a raptor gives way to the first blow of a
## Triceratops, an Allosaurus only to an Ankylosaurus): one horn or tail is
## its death.
func _driven_off(by: Node3D) -> void:
	var blows := (by as Dinosaur).power() if by is Dinosaur else (by as Stock).power()
	if state == State.HUNT and max_health() < blows * FRAGILE:
		# Outmatched: it stays off armed herds longer than one merely beaten back.
		break_off(by.position, OUTMATCHED)
	elif _food_kind == "eggs" and state in [State.TO_FOOD, State.EAT]:
		# Caught at a nest: it keeps off nests for a good while.
		_raid_rest = RAID_SCARED
		break_off(by.position)
	elif state == State.HUNT and health < break_at():
		break_off(by.position)


## Gives up its hunt and gets clear of `from`.
func break_off(from: Vector3, rest := DRIVEN_OFF) -> void:
	stalking = false
	_nest = {}
	_target = null
	_route.clear()
	state = State.IDLE
	_hunt_rest = maxf(_hunt_rest, rest)
	_flee_from(from)


## One of an armed species that is not itself grown: to the nearest grown one
## of its kind, on the side away from the danger at `from`. False: none near.
func _run_to_guard(from: Vector3) -> bool:
	if float(data["defense"]) < STAND or guards():
		return false
	var r := Game.map.region_of(cell())
	var best: Dinosaur = null
	var best_d := SHELTER * SHELTER
	for d in Game.dinosaurs:
		if d == self or d.species != species or d.dead or d.carried or d.state == State.SLEEP or not d.guards():
			continue
		var dist := position.distance_squared_to(d.position)
		if dist < best_d and Game.map.region_of(d.cell()) == r:
			best_d = dist
			best = d
	if best == null:
		return false
	if best_d < (5.0 + best.girth()) * (5.0 + best.girth()):
		# There already: it keeps behind and watches.
		_route.clear()
		state = State.WATCH
		_timer = 2.0
		_look = from
		return true
	var away := Vector3(best.position.x - from.x, 0, best.position.z - from.z).normalized()
	for k: float in [3.0, 1.5, 0.0]:
		var c := Game.map.world_to_cell(best.position + away * (best.girth() + k))
		if Game.map.region_of(c) == r and _route_to(c):
			state = State.FLEE
			return true
	return false


# --- Mothers, nests and calls (nature reserve) -------------------------------
## A grown female that can fight (`power()`) stands up for her own young
## when a hunter not much bigger than she is comes for one, and for her nest
## when an egg thief comes to it: as a herd's defenders do (`State.DEFEND`).
## A young hunter that is hunted itself runs to its mother. A small hunter
## (a stomach under NEST_STOMACH kg: the raptor) that finds a nest of another
## species with nobody guarding it within its senses eats the eggs, one every
## EGG_TIME game-seconds, each EGG_KG. A mother stays about her nest while
## it lies (`Wildlife.roam_goal`). The figures are ours.
const NEST_GUARD := 16.0      # meters from her nest within which she guards it
const NEST_STOMACH := 60.0
const EGG_KG := 4.0
const EGG_TIME := 3.0
const MOTHER_TAKES := 2.5     # how much bigger than her a hunter may be and she still faces it
## Hunters guard their nests (Matt, 2026-12-11: raptors were eating the big
## hunters' eggs unopposed). Both parents of a carnivore's nest watch it from
## NEST_WATCH, take turns at it (one goes back while it is fed under
## TEND_HUNGER and the other is away) and see off a thief there. A thief they
## strike keeps off nests for RAID_SCARED game-seconds. Figures ours.
const NEST_WATCH := 45.0
const TEND_HUNGER := 0.7
const RAID_NEAR := 30.0
const RAID_SCARED := 480.0
var _raid_rest: float:   # row
	get:
		return _k.dget(row, Animals.D_RAID_REST)
	set(v):
		_k.dset(row, Animals.D_RAID_REST, v)


## What it strikes with in defense: its armor's `defense`, or a hunter's bite.
func power() -> float:
	return maxf(float(data["defense"]), float(data["attack"]) * 0.6)


## Hunting something of its own, or raiding a nest: what a defender goes for.
func _menacing() -> bool:
	return state == State.HUNT or (_food_kind == "eggs" and state in [State.TO_FOOD, State.EAT])


func _guard_brood() -> bool:
	if growth < 1.0 or power() <= 0.0 or health < 0.4 or _in_water():
		return false
	var nest: Dictionary = Game.wildlife.nest_of(number)
	if male:
		# A hunter's sire guards the nest with her (not a herbivore's).
		if not is_carnivore():
			return false
		nest = Game.wildlife.nest_of_sire(number)
		if nest.is_empty():
			return false
	var watch := Game.wildlife.nest_watch(self)
	var r := Game.map.region_of(cell())
	for d in hunters():
		# (`_menacing`, written out: this runs for every hunter on the island)
		if d.state != State.HUNT and d._food_kind != "eggs":
			continue
		if d.dead or d.carried or d.species == species or not d._menacing():
			continue
		if d.weight_kg() > weight_kg() * MOTHER_TAKES:
			continue
		var mine := false
		# (an armed herbivore's young are the herd's to defend: see _confront)
		if not male and d.state == State.HUNT and is_instance_valid(d._target) and d._target is Dinosaur and not guards():
			var q := d._target as Dinosaur
			mine = q.mother == number and q.growth < 0.6 and _flat_dist(q.position) < DEFEND_REACH
		elif d._food_kind == "eggs" and not nest.is_empty() and d._nest == nest:
			mine = _flat_dist(d._nest_point()) < watch + 8.0
		if not mine or Game.map.region_of(d.cell()) != r:
			continue
		_target = d
		state = State.DEFEND
		_timer = DEFEND_TIME
		_repath = 0.0
		_roar_t = 0.0
		return true
	return false


## A young hunter with something after it: to its mother if she is near.
func _hide_from_hunter() -> bool:
	if state in [State.FLEE, State.SLEEP] or mother < 0:
		return false
	var after: Dinosaur = null
	for d in Game.dinosaurs:
		if d.state == State.HUNT and d._target == self and not d.dead:
			after = d
			break
	if after == null:
		return false
	var mom: Dinosaur = Game.wildlife.by_number(mother)
	if mom == null or mom.dead or _flat_dist(mom.position) > SHELTER or Game.map.region_of(mom.cell()) != Game.map.region_of(cell()):
		_flee_from(after.position)
		return state == State.FLEE
	var away := Vector3(mom.position.x - after.position.x, 0, mom.position.z - after.position.z).normalized()
	if _route_to(Game.map.world_to_cell(mom.position + away * (mom.girth() + 1.5))):
		state = State.FLEE
		return true
	return false


func _nest_point() -> Vector3:
	return Vector3(float(_nest.get("x", position.x)), position.y, float(_nest.get("z", position.z)))


## A parent of a hunter's nest, fed enough, with the other parent away: back
## to it (state PATROL) rather than off after prey.
func _tend_nest() -> bool:
	if not Game.reserve or growth < 1.0 or hunger > TEND_HUNGER or desperate():
		return false
	var nest: Dictionary = Game.wildlife.nest_of_sire(number) if male else Game.wildlife.nest_of(number)
	if nest.is_empty():
		return false
	var p := Vector3(float(nest["x"]), position.y, float(nest["z"]))
	if _flat_dist(p) < NEST_GUARD or Game.wildlife.guarded(nest, self):
		return false
	if not _route_to(Game.map.world_to_cell(p)):
		return false
	_target = null
	state = State.PATROL
	_prowl_t = 20.0
	return true


## A small hunter: an unguarded nest of another species within `reach`.
func _go_raid(reach := Wildlife.SENSE) -> bool:
	if stomach() >= NEST_STOMACH or growth < 0.5 or Game.wildlife == null or _raid_rest > 0.0:
		return false
	var best: Dictionary = {}
	var best_d := reach * reach
	for nest: Dictionary in Game.wildlife.nests:
		if String(nest["species"]) == species or int(nest["eggs"]) <= 0:
			continue
		var p := Vector3(float(nest["x"]), 0, float(nest["z"]))
		var d2 := Vector2(p.x - position.x, p.z - position.z).length_squared()
		if d2 >= best_d or Game.wildlife.guarded(nest):
			continue
		best_d = d2
		best = nest
	if best.is_empty():
		return false
	_nest = best
	if not _route_to(Game.map.world_to_cell(_nest_point())):
		_nest = {}
		return false
	_target = null
	_food_kind = "eggs"
	state = State.TO_FOOD
	return true


func _eat_eggs(dt: float) -> bool:
	if not Game.wildlife.nests.has(_nest) or int(_nest["eggs"]) <= 0:
		state = State.IDLE
		_nest = {}
		return false
	_egg_t += dt
	if _egg_t < EGG_TIME:
		return true
	_egg_t = 0.0
	Game.wildlife.take_egg(_nest, self)
	eat_kg(EGG_KG)
	if hunger <= 0.05 or not Game.wildlife.nests.has(_nest):
		state = State.IDLE
		_nest = {}
		return false
	return true


## Dusk: a grown hunter calls once (CHORUS_CHANCE a decision in the hour
## after sunset), and others of its kind within CHORUS_REACH answer a few
## seconds later, each once a day. Sound and the roar only.
const CHORUS_CHANCE := 0.12
const CHORUS_REACH := 220.0


func _dusk_call() -> void:
	if _chorus_day == Game.day or Game.day_time < 0.86 or Game.day_time > 0.96 or Animals.rng.randf() > CHORUS_CHANCE:
		return
	if state not in [State.IDLE, State.WATCH, State.PATROL, State.INVESTIGATE, State.WANDER]:
		return
	_call_out_loud()
	for d in Game.dinosaurs:
		if d != self and d.species == species and not d.dead and not d.carried and d.growth > 0.6 and d._chorus_day != Game.day \
				and _flat_dist(d.position) < CHORUS_REACH:
			d._answer_t = Animals.rng.randf_range(1.5, 5.0)


func _call_out_loud() -> void:
	_chorus_day = Game.day
	_answer_t = -1.0
	model.roar()
	Audio.contact_call(self)


# --- Rank at a kill ----------------------------------------------------------
## Hunters of different species do not share a carcass. What counts is the
## bite each species has at it (`clout()`: attack by growth and health, added
## up over those of one species eating there), so a pack of raptors holds its
## kill against one Allosaurus and loses it to a Tyrannosaurus. The weaker
## draws off about KILL_BACK meters and waits (`State.YIELD`), and goes back
## in when the stronger has left. A starving animal does not give way. Ours.
const KILL_REACH := 14.0
const KILL_BACK := 11.0
const KILL_EDGE := 1.2        # how much more clout drives the other off
const KILL_WAIT := 24.0


func clout() -> float:
	return float(data["attack"]) * lerpf(0.4, 1.0, growth) * health


## The strongest other species eating at kill `k`, if it outranks this one's.
func _boss_at(k: Object) -> Dinosaur:
	var at: Vector3 = k.position
	var sums := {}
	var first := {}
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.is_carnivore() or d._target != k or d.state not in [State.EAT, State.TO_FOOD]:
			continue
		if d != self and d._flat_dist(at) > KILL_REACH:
			continue
		sums[d.species] = float(sums.get(d.species, 0.0)) + d.clout()
		if d.state == State.EAT or not first.has(d.species):
			first[d.species] = d
	var mine: float = sums.get(species, 0.0)
	if not (_target == k and state in [State.EAT, State.TO_FOOD]):
		mine += clout()   # it was not counted with them
	var boss: Dinosaur = null
	var most := mine * KILL_EDGE
	for sp: String in sums:
		if sp != species and float(sums[sp]) > most:
			most = sums[sp]
			boss = first[sp]
	return boss


func _give_way() -> bool:
	if _target == null or not is_instance_valid(_target) or hunger > 0.92:
		return false
	if _flat_dist(_target.position) > KILL_REACH:
		return false
	var boss := _boss_at(_target)
	if boss == null:
		return false
	var kill: Vector3 = _target.position
	_shunned = _target
	_shun_t = KILL_WAIT + 6.0
	_route.clear()
	state = State.YIELD
	_timer = KILL_WAIT
	_repath = 2.0
	_look = kill
	if boss._lod <= 1:
		boss.model.roar()
	# Off to one side, away from the one that drove it off.
	var away := Vector3(position.x - boss.position.x, 0, position.z - boss.position.z)
	if away.length() < 0.5:
		away = Vector3(position.x - kill.x, 0, position.z - kill.z)
	if away.length() < 0.5:
		away = Vector3(sin(_heading), 0, cos(_heading))
	away = away.normalized()
	var r := Game.map.region_of(cell())
	for turn: float in [0.0, 0.7, -0.7, 1.5, -1.5]:
		var c := Game.map.world_to_cell(kill + away.rotated(Vector3.UP, turn) * KILL_BACK)
		if Game.map.region_of(c) == r and _route_to(c):
			break
	return true


func _wait_at_kill(dt: float) -> void:
	_timer -= dt
	var k: Variant = _shunned
	if _timer <= 0.0 or k == null or not is_instance_valid(k) or Carcass.meat_on(k) <= Carcass.GONE:
		state = State.IDLE
		return
	if _route.is_empty():
		turn_toward(k.position, dt)
	_repath -= dt
	if _repath <= 0.0:
		_repath = 2.0
		_target = k
		if _boss_at(k) == null:
			# Its turn: back to it at the next decision.
			_shun_t = 0.0
			state = State.IDLE
		_target = null


func _shuns(o: Object) -> bool:
	return _shun_t > 0.0 and o == _shunned


# --- Keeping clear, and frights ----------------------------------------------
## An animal with nothing pressing does not stand beside a hunter that is
## awake, whatever the hunter is doing: within WARY meters (beside both their
## girths) it walks off. The armed and grown do not trouble, and a hunter
## moves only for one of another species at least twice its size. An animal
## lying in the water is not seen. Ours.
const WARY := 7.0
## Herbivores in a reserve keep further from carnivores (Matt, 2026-12-11, to
## balance desperate hunters; ours): twice WARY from an awake one, a hunter on
## the prowl seen from PROWL_SEEN of the alert distance, and they flee
## WILD_FLEE times as far. Wildlife.ALERT went from 28 to 36 m too.
const WILD_WARY := 2.0
const PROWL_SEEN := 0.6
const WILD_FLEE := 1.5
var _wary_t := 0.0
## Game-seconds left to keep a step off a stopped ranger's lane.
var _vehicle_shy := 0.0
## Standing clear of the fence while a ranger drives up to treat this animal.
var _for_ranger := false


## The grown carnivores awake on dry land within about 30 m of it (the index).
func _around() -> Array:
	var out := []
	_fresh()
	var rows := Animals.K.dinos_near(position.x, position.z, WARY * WILD_WARY + 16.0, Animals.E_CARNIVORE | Animals.E_GROWN,
		Animals.E_DEAD | Animals.E_CARRIED | Animals.E_ASLEEP | Animals.E_DOZING | Animals.E_BASKING | Animals.E_IN_WATER)
	for r in rows:
		var o := Animals.dino_of(r)
		if o != null and o != self:
			out.append(o)
	return out


## How long a herbivore keeps the step off a stopped ranger, so a new errand
## does not walk it straight back into the lane.
const VEHICLE_HELD := 20.0


## A herbivore out of the lane of a ranger that has stopped short of it.
## Carnivores, and anything in the water, keep their way. A ranger still
## driving up to treat, catch or dart this animal is left to arrive: the
## jam is the drive out afterwards, once the job is done and the jeep is
## held. The side the animal is already on is often the fence.
func _yield_stopped_vehicle() -> bool:
	if is_carnivore() or Game.staff == null:
		return false
	if _vehicle_shy > 0.0 and not _route.is_empty():
		return false
	if state in [State.HUNT, State.FLEE, State.FIGHT, State.RAMPAGE, State.EAT, State.DRINK, State.SLEEP, State.DEAD]:
		return false
	if state in WATER_AND_TO:
		return false
	if _stand_for_treatment():
		return true
	for v in Game.staff.vehicles:
		if not is_instance_valid(v) or v.kind != "ranger" or v._parked or absf(v._speed) > 0.5:
			continue
		if v._route.is_empty() and not v.has_job():
			continue
		if v.has_job() and v.phase == "go" and is_same(v.job.get("target"), self):
			continue
		if not _blocks_ranger(v):
			continue
		if _clear_lane(v):
			_vehicle_shy = VEHICLE_HELD
			return true
	return false


## A ranger on the way to treat this animal meets it in the open. The jeep
## drives up to wherever the animal is standing and ignores it while it
## closes in, so one waiting on the fence leaves the jeep with its nose on
## that fence and no way to turn out. Step off the fence once, then wait.
func _stand_for_treatment() -> bool:
	var coming := false
	for v in Game.staff.vehicles:
		if not is_instance_valid(v) or v.kind != "ranger" or not v.has_job():
			continue
		if String(v.job.get("type", "")) not in ["treat", "spay"]:
			continue
		if is_same(v.job.get("target"), self):
			coming = true
			break
	if not coming:
		_for_ranger = false
		return false
	if _for_ranger:
		return true
	var edge := Game.map.fence_edge_near(position, 8.0)
	if edge != ParkMap.NO_EDGE:
		var mid := Game.map.edge_midpoint(edge)
		if not step_off(position - mid) and not _step_near(position - mid):
			return false
	else:
		_route.clear()
		routine.errand = ""
		_look = Vector3.INF
		state = State.WANDER
	_for_ranger = true
	return true


## A two-cell step, for when a longer one would leave the pen.
func _step_near(dir: Vector3) -> bool:
	if dir.length() < 0.1:
		return false
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	var away := dir.normalized()
	for turn: float in [0.0, 0.8, -0.8]:
		var way := away.rotated(Vector3.UP, turn)
		var c := my + Vector2i(roundi(way.x * 2.0), roundi(way.z * 2.0))
		if map.region_of(c) == r and r >= 0 and _route_to(c):
			routine.errand = ""
			_look = Vector3.INF
			state = State.WANDER
			return true
	return false


## True when this animal is inside the cone `Drive._scan` stops a vehicle for.
func _blocks_ranger(v: Node3D) -> bool:
	var d: Drive = v.drive
	var fwd := Vector2(sin(d.heading), cos(d.heading))
	if d._way_back > 0.0 or (d.reversing and d._way_going()):
		fwd = -fwd
	var rel := Vector2(position.x - v.position.x, position.z - v.position.z)
	var ahead := rel.dot(fwd)
	var reach := 4.0 + d.speed * d.speed / maxf(d.brake, 0.1) + d.length
	if ahead <= 0.2 or ahead > reach + 6.0:
		return false
	var span := size() * maxf(0.8, float(data.get("bulk", 1.0)))
	return absf(rel.dot(Vector2(-fwd.y, fwd.x))) <= d.width * 0.5 + span


## Step to the side, the other side, or behind the ranger. True if a route was set.
func _clear_lane(v: Node3D) -> bool:
	var d: Drive = v.drive
	var fwd := Vector3(sin(d.heading), 0.0, cos(d.heading))
	if d._way_back > 0.0 or (d.reversing and d._way_going()):
		fwd = -fwd
	var side := Vector3(fwd.z, 0.0, -fwd.x)
	var off := position - v.position
	off.y = 0.0
	if side.dot(off) < 0.0:
		side = -side
	if step_off(side) or step_off(-side) or step_off(-fwd):
		return true
	# Against the fence, 4 cells can leave the pen. Two cells still gets the
	# middle out of the lane when a longer step has nowhere to stand.
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	for dir: Vector3 in [side, -side, -fwd]:
		for turn: float in [0.0, 0.8, -0.8]:
			var way := dir.rotated(Vector3.UP, turn)
			var c := my + Vector2i(roundi(way.x * 2.0), roundi(way.z * 2.0))
			if map.region_of(c) == r and r >= 0 and _route_to(c):
				routine.errand = ""
				_look = Vector3.INF
				state = State.WANDER
				return true
	return false


func _keep_clear() -> bool:
	if guards() or loose or _think_n % 4 != 0:
		return false
	var mine := rated_health()
	var r := -2
	for it: Variant in _around():
		var o := it as Dinosaur
		if o.species == species or not o.is_carnivore() or o.growth < 0.5 or o.dead or o.carried:
			continue
		if o.state in [State.SLEEP, State.DOZE, State.BASK] or o._in_water():
			continue
		if is_carnivore() and o.rated_health() < mine * 2.0:
			continue
		if _flat_dist(o.position) > (WARY * WILD_WARY if Game.reserve and not is_carnivore() else WARY) + o.girth() + girth():
			continue
		if r == -2:
			r = Game.map.region_of(cell())
		if r >= 0 and Game.map.region_of(o.cell()) == r and step_away(o.position):
			return true
	if is_carnivore():
		return false
	# The owner on foot, and vehicles driving past.
	var pl: Player = Game.player
	if pl != null and pl.exposed() and _flat_dist(pl.position) < OWNER_SHY and pl.noticed_by(eye_point(), OWNER_SHY):
		return react_to_owner(pl.position)
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if not is_instance_valid(v) or absf(v._speed) <= VEHICLE_MOVING or _flat_dist(v.position) >= VEHICLE_SHY + girth():
				continue
			# Off its line to the side it is on, as goats and pigs do (`Drive.aside`).
			var to := Drive.aside(v, position, girth())
			if to != Vector3.INF and step_off(to - position):
				return true
	return false


## In a reserve a herbivore is wild (Matt, 2026-12-11: he hunts them with a
## rifle): one that makes out the owner on foot within OWNER_WARY meters
## (`Player.noticed_by`: less crouched, less again lying down, less among
## trees) runs and warns its herd. The grown of an armed species stand and
## watch him instead unless he is close. Ours.
const OWNER_WARY := 45.0


func _wary_of_owner() -> bool:
	var pl: Player = Game.player
	if pl == null or not pl.exposed() or state in [State.SLEEP, State.FLEE] or growth < 0.15:
		return false
	var reach := OWNER_WARY * (0.6 if state == State.DOZE else 1.0)
	if _flat_dist(pl.position) > reach * Player.STEALTH_MOST or not pl.noticed_by(eye_point(), reach):
		return false
	if guards() and _flat_dist(pl.position) > OWNER_SHY + girth():
		_route.clear()
		state = State.WATCH
		_timer = 3.0
		_look = pl.position
		return true
	_flee_from(pl.position)
	if state == State.FLEE:
		_warn_herd(pl.position, ALARM_NEAR)
		return true
	return false


## Where it looks from: its head, as it stands.
func eye_point() -> Vector3:
	return position + Vector3.UP * (model.head_height() if model != null else 2.0)


## A person on foot within OWNER_SHY meters: the curious come to look at him
## (they stop OWNER_LOOK off and watch), the rest walk off. Ours.
const OWNER_SHY := 10.0
const OWNER_LOOK := 6.0
const VEHICLE_SHY := 9.0
const VEHICLE_MOVING := 2.0


func react_to_owner(at: Vector3) -> bool:
	if routine.temperament == DinoRoutine.Temperament.CURIOUS and growth > 0.3:
		_route.clear()
		state = State.WATCH
		_timer = Animals.rng.randf_range(4.0, 7.0)
		_look = at
		var gap := _flat_dist(at)
		if gap > OWNER_LOOK + girth():
			var c := Game.map.world_to_cell(at.lerp(position, (OWNER_LOOK + girth()) / gap))
			if Game.map.region_of(c) == Game.map.region_of(cell()) and _route_to(c):
				state = State.WANDER
		return true
	return step_away(at)


## Shifts it a short way without a route (sparring), if the ground allows.
func nudge(by: Vector3) -> void:
	var np := position + by
	if _may_step(cell(), Game.map.world_to_cell(np)):
		body_move(by.x, by.z, _heading)


## Walks a little way off from `from`. False if there is nowhere to go.
func step_away(from: Vector3) -> bool:
	return step_off(Vector3(position.x - from.x, 0, position.z - from.z))


## A few steps along `way` (7 cells, else 4, straight or turned a little to
## either side) within its own region. True if it set off.
func step_off(way: Vector3) -> bool:
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	var away := way
	if away.length() < 0.1:
		away = Vector3(sin(_heading), 0, cos(_heading))
	away = away.normalized()
	for turn: float in [0.0, 0.8, -0.8]:
		var dir := away.rotated(Vector3.UP, turn)
		for dist: int in [7, 4]:
			var c := my + Vector2i(roundi(dir.x * dist), roundi(dir.z * dist))
			if map.region_of(c) == r and r >= 0 and _route_to(c):
				routine.errand = ""
				_look = Vector3.INF
				state = State.WANDER
				return true
	return false


## A fright at `from` (gunfire, thunder): it runs, if it is doing nothing it
## cannot leave. True if it ran.
func startle(from: Vector3) -> bool:
	if dead or carried or state in [State.SLEEP, State.FLEE, State.RAMPAGE, State.FIGHT, State.HUNT, State.DEFEND,
			State.AMBUSH, State.TO_SWIM, State.SWIM, State.FISH, State.RETURN_BANK, State.WADE]:
		return false
	_flee_from(from)
	return state == State.FLEE


## Lightning close by (`Events._lightning`): the big hunters roar back at it,
## the armed stand, and of the rest some bolt and take those near them along.
const THUNDER_BOLT := 0.25


func thunder() -> void:
	if dead or carried or state == State.SLEEP:
		return
	if is_carnivore():
		if bulk() >= 1.0 and Animals.rng.randf() < 0.3 and state in [State.IDLE, State.WATCH, State.PATROL, State.INVESTIGATE]:
			model.roar()
		return
	if guards() or Animals.rng.randf() > THUNDER_BOLT:
		return
	var a := Animals.rng.randf() * TAU
	var from := position + Vector3(sin(a), 0, cos(a)) * 10.0
	if startle(from):
		_warn_herd(from)


# --- Actions -----------------------------------------------------------------

## An animal on its way to food, water, a swim or wade (`WaterHabitat`) or a
## prowl that has stood still for STILL_GIVE_UP game-seconds (its goal raised,
## filled in or cut off under it) drops the errand and thinks again (Matt,
## 2026-12-11: more adaptable animals; the swim or wade since 2026-12-15, when
## a Brachiosaurus stood by a fence "going for a wade" until it died of thirst).
const STILL_GIVE_UP := 8.0
var _still_t := 0.0

## Food its body could not get to (Matt, 2026-12-15: a
## Brachiosaurus starved beside a giant tree by the fence, walking at it
## again and again while the feeders stood full): the cells it gave up on,
## each with the game time (`Sim.now`) it may try again. Its next choice
## passes them over for MISS_TIME, so it goes to another tree or the
## feeder. At most MISS_MOST, the oldest
## forgotten first. Not saved: after a load it may walk at one once more.
const MISS_TIME := 120.0
const MISS_MOST := 4
var _missed := {}   # Vector2i -> float


func _miss(c: Vector2i) -> void:
	var now := Sim.now()
	for k: Vector2i in _missed.keys():
		if float(_missed[k]) <= now:
			_missed.erase(k)
	_missed.erase(c)
	if _missed.size() >= MISS_MOST:
		_missed.erase(_missed.keys()[0])
	_missed[c] = now + MISS_TIME


func _was_missed(c: Vector2i) -> bool:
	return not _missed.is_empty() and float(_missed.get(c, -1.0)) > Sim.now()


## A goal the body could not follow from where the animal was standing
## (Matt, 2026-12-15: a way given up and planned again from the same spot).
## The cell, the game time it may be tried again, and where the animal stood
## when it gave up. While it is still within PASS_NEAR of that spot the goal
## is refused, by every errand, in `_route_to`. Food a mouth cannot use stays
## on `_miss` (bad everywhere for MISS_TIME): a route is only bad from here.
## Not saved.
const PASS_TIME := 60.0
const PASS_NEAR := 10.0
const PASS_MOST := 8
var _passed := {}   # Vector2i -> [until, from x, from z]
## The last bank it could not drink at. `dino_find_water` skips the shore
## within two cells of it, as a goat's `_bad_water` does. Not saved.
var _bad_water := Vector2i(-1000, -1000)


func _pass(c: Vector2i) -> void:
	var now := Sim.now()
	for k: Vector2i in _passed.keys():
		if float(_passed[k][0]) <= now:
			_passed.erase(k)
	_passed.erase(c)
	if _passed.size() >= PASS_MOST:
		_passed.erase(_passed.keys()[0])
	_passed[c] = [now + PASS_TIME, position.x, position.z]


func _passed_here(c: Vector2i) -> bool:
	if _passed.is_empty() or not _passed.has(c):
		return false
	var e: Array = _passed[c]
	if float(e[0]) <= Sim.now():
		return false
	var dx := position.x - float(e[1])
	var dz := position.z - float(e[2])
	return dx * dx + dz * dz <= PASS_NEAR * PASS_NEAR


## A goal `_route_to` will not take: food it cannot use, a way it gave up
## from here, or (for a caller that asks) a cell its body cannot stand on.
func _refuses(c: Vector2i) -> bool:
	return _was_missed(c) or _passed_here(c)


## Whether its body can stand on `c` facing some way, neck and tail bent as
## the fences need (ParkMap.body_fits). A cell with no such pose is not a
## place to feed from.
func _cell_fits(c: Vector2i) -> bool:
	if row < 0 or Game.map == null or not Game.map.in_bounds(c):
		return false
	var at := Game.map.cell_center(c)
	var shapes := _straight_shapes()
	for i in 8:
		if Game.map.body_fits(at.x, at.z, float(i) * TAU / 8.0, shapes):
			return true
	return false


## A bank it can drink at: some pose facing the water beside it, a little
## either way, with the body clear. No open water beside it, any standing
## pose will do.
func _bank_fits(c: Vector2i) -> bool:
	var map := Game.map
	if not map.in_bounds(c):
		return false
	var at := map.cell_center(c)
	var shapes := _straight_shapes()
	var water := false
	for dir in ParkMap.DIRS4:
		var w := c + dir
		if not map.is_water(w) or map.is_bridge(w) or map.fence_between(c, w) > 0.0:
			continue
		water = true
		var h := atan2(float(dir.x), float(dir.y))
		for turn in [0.0, 0.4, -0.4, 0.8, -0.8]:
			if map.body_fits(at.x, at.z, h + turn, shapes):
				return true
	return _cell_fits(c) if not water else false


func _straight_shapes() -> PackedFloat64Array:
	var shapes := body_shapes().duplicate()
	if shapes.size() > 19:
		shapes[12] = 0.0
		shapes[19] = 0.0
	return shapes


## How good a cell is to stand on while browsing `tree_c`: nearer, and not
## on another tree.
func _stand_score(c: Vector2i) -> float:
	var score := position.distance_squared_to(Game.map.cell_center(c))
	if Game.map.in_bounds(c) and Game.map.tree[Game.map.idx_v(c)] != 0:
		score += 100.0
	return score


## Whether it has stood still on its errand for STILL_GIVE_UP (counting
## while it stands, from nothing again once it moves or gives up).
func _stood_still(dt: float) -> bool:
	if _speed >= 0.05:
		_still_t = 0.0
		return false
	_still_t += dt
	if _still_t <= STILL_GIVE_UP:
		return false
	_still_t = 0.0
	return true




func _act(dt: float) -> void:
	if state in [State.TO_FOOD, State.TO_WATER, State.PATROL]:
		if _stood_still(dt):
			if state == State.TO_FOOD:
				_miss(_browse_tree if _food_kind == "browse" else _goal_cell)
			_route.clear()
			_target = null
			_prowl_t = 0.0
			state = State.IDLE
			return
	else:
		_still_t = 0.0
	if _vehicle_shy > 0.0:
		_vehicle_shy = maxf(0.0, _vehicle_shy - dt)
	# A ranger held in this animal's lane cannot edge past while the errand
	# keeps walking at it. A moving vehicle is already handled from idle, and
	# a shove in the walker walked the day's animals off the spots the checks expect.
	if _yield_stopped_vehicle():
		return
	var map := Game.map
	match state:
		State.TO_FOOD:
			if _food_kind not in ["browse", "graze", "eggs", "fish"] and (_target == null or not is_instance_valid(_target)):
				state = State.IDLE
				return
			if _route.is_empty():
				if _food_kind == "eggs":
					if _flat_dist(_nest_point()) > 3.0 + size() or int(_nest.get("eggs", 0)) <= 0:
						state = State.IDLE
						return
					state = State.EAT
					_timer = 20.0
					_egg_t = 0.0
					_face(_nest_point())
					return
				# There, or stopped short by a fence with its mouth there: a long
				# neck feeds over ground its body has no room to stand on.
				if _food_kind == "browse":
					if not _can_browse():
						_miss(_browse_tree)
						state = State.IDLE
						return
				elif _food_kind not in ["carcass", "goat"] and cell() != _goal_cell and not _mouth_at(map.cell_center(_goal_cell)):
					if _food_kind == "feeder":
						_miss(_goal_cell)
					state = State.IDLE
					return
				if _food_kind == "fish":
					_fish_cell = _fishing_edge()
					if _fish_cell == ParkMap.NO_CELL:
						state = State.IDLE
						return
					_face(map.cell_center(_fish_cell))
					state = State.FISH
					_timer = 2.2
					_fish_misses = 0
					return
				if _food_kind in ["carcass", "goat"] and _flat_dist(_target.position) > (6.0 if _food_kind == "carcass" else 2.0 + 3.4 * size()):
					if not _route_to(_target.cell()):
						state = State.IDLE
					return
				if foray != ParkMap.NO_CELL and _target is Stock:
					_fly_home(_target as Stock)   # out hunting: it carries it home (Flight)
					return
				state = State.EAT
				_timer = 8.0
				if _feeds_at_kill():
					_timer = MEAL_TIME
				if _food_kind == "browse":
					_face(map.cell_center(_browse_tree))
				elif _target != null:
					_face(_target.center() if _target is Building else _target.position)
		State.EAT:
			_timer -= dt
			var bite := dt / 6.0
			match _food_kind:
				"carcass", "goat":
					if _target == null or not is_instance_valid(_target) or not (_target is Dinosaur or _target is Stock) \
							or Carcass.meat_on(_target) <= Carcass.GONE:
						state = State.IDLE
						_target = null
						return
					_eat_meat(dt)
				"feeder":
					if not is_instance_valid(_target) or _target.is_queued_for_deletion():
						state = State.IDLE
						return
					hunger -= bite * 1.5
				"browse":
					if not _can_browse():
						state = State.IDLE
						return
					if not _strip(_browse_tree, dt):
						return
				"graze":
					if not _crop(cell(), dt):
						return
				"eggs":
					if not _eat_eggs(dt):
						return
			hunger = maxf(0.0, hunger)
			if hunger <= 0.02 or _timer <= 0.0:
				state = State.IDLE
				_target = null
		State.TO_WATER:
			if _route.is_empty():
				var water := _drinking_edge()
				if water == ParkMap.NO_CELL:
					state = State.IDLE
					return
				_face(map.cell_center(water))
				state = State.DRINK
				_timer = 6.0
		State.DRINK:
			if _route_version != map.graph_version:
				if _drinking_edge() == ParkMap.NO_CELL:
					state = State.IDLE
					return
				_route_version = map.graph_version
			_timer -= dt
			thirst = maxf(0.0, thirst - dt / 4.0)
			if thirst <= 0.02 or _timer <= 0.0:
				state = State.IDLE
		State.FIGHT:
			_fight(dt)
		State.HUNT:
			if not _valid_prey(_target):
				state = State.IDLE
				_target = null
				return
			_look = _target.position
			if _menace_t > 0.0 and player_prey(_target):
				_menace_t -= dt
				_route.clear()
				_face(_target.position)
				return
			if _target is Player and night_pack() and _circle(_target as Player, dt):
				return
			if stalking:
				_stalk(dt)
			elif chase_spent(dt):
				state = State.IDLE
				_target = null
				_route.clear()
				return
			if can_bite(_target):
				bite(dt)
			else:
				_repath -= dt
				if _repath <= 0.0 or _route.is_empty():
					_repath = 0.7
					if player_prey(_target) and _target.in_water():
						# He is in the water: to the bank nearest him, and in after him.
						if not water_habitat.to_owner_water(self, _target):
							state = State.IDLE
							_target = null
					elif not _route_to(map.world_to_cell(_target.position)):
						state = State.IDLE
						_target = null
		State.FLEE:
			if _route.is_empty():
				state = State.IDLE
		State.DEFEND:
			_defend(dt)
		State.YIELD:
			_wait_at_kill(dt)
		State.RAMPAGE:
			_timer -= dt
			if _timer <= 0.0 or map.edge_hp(_target_edge) <= 0.0:
				state = State.IDLE
				return
			if _route.is_empty():
				var mid := map.edge_midpoint(_target_edge)
				if Vector2(mid.x - position.x, mid.z - position.z).length() > Game.CELL * 1.5 + girth():
					# Its way there was cut (a new fence): it cannot reach the fence it meant to.
					state = State.IDLE
					return
				_face(mid)
				var dmg := (30.0 if is_carnivore() else 15.0) * bulk()
				if needs_high_fence() and map.edge_kind(_target_edge) == ParkMap.FENCE_BASIC:
					dmg *= 4.0
				if map.damage_fence(_target_edge, dmg * dt):
					Game.post("%s broke through a fence!" % display_name, "alert")
					comfort = minf(1.0, comfort + 0.2)
					state = State.IDLE
		_:
			routine.act(dt)


func can_bite(target: Node) -> bool:
	var reach := 3.4 * size() + 1.2
	if target is Dinosaur:
		reach += target.bulk() * 1.5
	return _flat_dist(target.position) < reach and clear_ground_to(target.position)


## The hunt applies a continuous bite. A player's strike lands its share at jaw closure.
func bite(dt: float) -> void:
	_route.clear()
	_face(_target.position)
	stalking = false
	_hunt_t = 0.0   # it has caught up: the fight goes on to the end
	_target.take_damage(float(data["attack"]) * lerpf(0.4, 1.0, growth) * dt, self)
	if _target.dead:
		if _target is Dinosaur:
			_food_kind = "carcass"
			state = State.TO_FOOD
		elif _target is Stock:
			_food_kind = "goat"
			state = State.TO_FOOD
		else:
			hunger = maxf(0.0, hunger - 0.35)
			state = State.IDLE
			_target = null


## Eats from the pasture at `c` (Livestock.pasture, the grass the goats and
## pigs share), a full stomach in about twenty seconds. False once
## the patch is bare: it looks for better ground.
func _crop(c: Vector2i, dt: float) -> bool:
	var kg := minf(stomach() * dt / 20.0, hunger * stomach())
	var got: float = Game.livestock.graze(c, kg / Wildlife.PASTURE_KG) * Wildlife.PASTURE_KG
	eat_kg(got)
	if got < kg * 0.3:
		state = State.IDLE
		return false
	return true


## Leaves off the tree at `c`, as `_crop` takes grass (faster at a giant).
func _strip(c: Vector2i, dt: float) -> bool:
	var kg := minf(stomach() * dt / 20.0 * (GIANT_BITE if Game.map.is_giant(c) else 1.0), hunger * stomach())
	var got: float = Game.wildlife.take_browse(c, kg / Wildlife.BROWSE_KG) * Wildlife.BROWSE_KG
	eat_kg(got)
	if got < kg * 0.3:
		state = State.IDLE
		return false
	return true


# --- Rivals (nature reserve) -------------------------------------------------

func start_fight(foe: Dinosaur) -> void:
	_target = foe
	_route.clear()
	state = State.FIGHT
	_timer = Wildlife.FIGHT_TIME
	_repath = 0.0
	_roar_t = Animals.rng.randf_range(0.0, 1.5)
	# The fitter one and the one that has won before has the edge. Luck too.
	_edge = Animals.rng.randf_range(0.75, 1.25) * lerpf(0.8, 1.0, health) * (1.0 + 0.05 * mini(wins, 4)) * life_factor


func end_fight(won: bool, foe: Dinosaur) -> void:
	_target = null
	_route.clear()
	fight_cool = 60.0
	if dead:
		return
	state = State.IDLE
	if won:
		wins += 1
		model.roar()
		Audio.contact_call(self)
	else:
		beaten = Wildlife.BEATEN_DAYS
		_flee_from(foe.position)


func _fight(dt: float) -> void:
	var foe := _target as Dinosaur
	if foe == null or not is_instance_valid(foe) or foe.dead or foe.state != State.FIGHT or foe._target != self:
		state = State.IDLE
		_target = null
		return
	_timer -= dt
	_look = foe.position
	var reach := 3.0 * size() + 1.2 + foe.bulk() * 1.2
	if _flat_dist(foe.position) < reach and clear_ground_to(foe.position):
		_route.clear()
		_face(foe.position)
		_roar_t -= dt
		if _roar_t <= 0.0:
			_roar_t = Animals.rng.randf_range(2.5, 5.0)
			model.roar()
			Audio.contact_call(self)
		if foe.lose_health(float(data["attack"]) * Wildlife.FIGHT_HIT * _edge * dt / foe.max_health(), self, "a fight with %s" % display_name):
			Game.wildlife.settle(self, foe)
			return
	else:
		_repath -= dt
		if _repath <= 0.0 or _route.is_empty():
			_repath = 0.7
			if not _route_to(foe.cell()):
				_timer = 0.0
	# It gives way when badly hurt, clearly losing, or when time is up.
	if health < 0.3 or health < foe.health - 0.22 or (_timer <= 0.0 and health <= foe.health):
		Game.wildlife.settle(foe, self)


func _can_browse() -> bool:
	var map := Game.map
	if not map.in_bounds(_browse_tree) or map.tree[map.idx_v(_browse_tree)] == 0:
		return false
	var here := cell()
	if here == _browse_tree or (here.distance_squared_to(_browse_tree) <= 2 and map.can_step(here, _browse_tree)):
		return true
	# A long neck reaches the crown from where its body has room to stand (a
	# fence beside the tree stops its middle short of the cells round it), as
	# it reaches the water (`_drinking_edge`).
	return _mouth_at(map.cell_center(_browse_tree), CROWN)


## How far a tree's leaves spread from its trunk, meters: a mouth this near
## the trunk's cell is in them.
const CROWN := 3.0
## How far past the tip of its nose (`body()`) a mouth counts as at what it
## makes for: the library's own reach, at which a fence that stops its body
## leaves a waypoint done (animals.zig `walkStep`).
const HEAD_REACH := 2.0


## Whether its mouth is at `p` (`more` meters further for something that
## spreads, a tree's crown): its nose within HEAD_REACH of it, with no fence
## between. It reaches over water and rocks it could not walk.
func _mouth_at(p: Vector3, more := 0.0) -> bool:
	var reach: float = _k.dget(row, Animals.D_HEAD_FRONT) + HEAD_REACH + more
	return _flat_dist(p) <= reach and clear_ground_to(p, true)


## Face the water at the actual shoreline, including after terrain or fence edits.
## To the fish: a swimmer swims out to the fullest water of its pool, a shore
## fisher walks (or flies) to the bank beside the fullest water in reach.
func _go_fish() -> bool:
	if swims():
		return water_habitat.start(self)
	if growth < 0.3 or Game.fishery == null:
		return false
	var map := Game.map
	var r := map.region_of(cell())
	if r < 0:
		return false
	var shore := map.drink_shore(r)   # in a reserve, fresh water only, like the swimmers
	if shore.is_empty():
		return false
	var here := cell()
	var reach := 320 if flies() else 90   # cells: a flyer goes much further for its fish
	var best := ParkMap.NO_CELL
	var best_s := 0.15                    # less than this much fish is not worth the trip
	for k in mini(48, shore.size()):
		var c := map.cell_of(shore[Animals.rng.randi() % shore.size()] if shore.size() > 48 else shore[k])
		var far := sqrt(float(c.distance_squared_to(here)))
		if far > reach:
			continue
		var water := _water_beside(c)
		if water == ParkMap.NO_CELL:
			continue
		var s := Game.fishery.density(water) - far / (reach * 3.0)
		if s > best_s:
			best_s = s
			best = c
	if best == ParkMap.NO_CELL or not _route_to(best):
		return false
	_target = null
	_food_kind = "fish"
	state = State.TO_FOOD
	return true


func _water_beside(c: Vector2i) -> Vector2i:
	var map := Game.map
	var best := ParkMap.NO_CELL
	var best_d := -1.0
	for dir in ParkMap.DIRS4:
		var w := c + dir
		if map.is_water(w) and not map.is_bridge(w) and map.fence_between(c, w) <= 0.0:
			var dens := Game.fishery.density(w) if Game.fishery != null else 1.0
			if dens > best_d:
				best_d = dens
				best = w
	return best


## The water a shore fisher on the bank fishes: the fullest beside it.
func _fishing_edge() -> Vector2i:
	return _water_beside(cell())


## The water it drinks from where it stands (the library's `drink_edge`, as
## for goats and pigs: open water beside it, not under a bridge, no fence
## between, not the sea in a reserve), or NO_CELL.
func _drinking_edge() -> Vector2i:
	var here := cell()
	var i := _k.drink_edge(here.x, here.y)
	if i < 0:
		# A long neck reaches the water from where its body has room to stand
		# (a fence near the bank stops its nose short of the bank's cell).
		var reach := body()[3] * 0.9
		var fwd := Vector3(sin(_heading), 0.0, cos(_heading))
		var r := Game.map.region_of(here)
		for k in range(1, ceili(reach / Game.CELL) + 1):
			var c := Game.map.world_to_cell(position + fwd * minf(k * Game.CELL, reach))
			if c != here and Game.map.in_bounds(c) and Game.map.region_of(c) == r:
				i = _k.drink_edge(c.x, c.y)
				if i >= 0:
					break
	return Game.map.cell_of(i) if i >= 0 else ParkMap.NO_CELL


## How a blow lands (`take_damage`): a bite, a gore or a shot it may answer
## (`BITE`), a blow it gave back, never answered in turn or two armed animals
## trade the whole fight inside one bite (`BACK`), a blow from an animal
## defending its herd, which can drive a hunter off (`DEFENDER`).
enum Blow { BITE, BACK, DEFENDER }


## Every blow, bite, gore, fight, shot and bleeding takes its health here: `share` of
## it, by `by` (a dinosaur, a goat or pig, the giant; null for a gun). Dying
## of it, the kill is `by`'s (`Wildlife.note_kill`), it dies of `why`, and
## guests in sight of it react to a dinosaur's kill (`Visitor.witness_kill`).
## True if it died.
func lose_health(share: float, by: Node, why: String) -> bool:
	health -= share
	if health > 0.0:
		return false
	if by is Dinosaur and Game.wildlife != null:
		Game.wildlife.note_kill(by, species)
	die(why)
	if by is Dinosaur:
		Visitor.witness_kill(self, by)
	return true


func take_damage(amount: float, attacker: Node, blow := Blow.BITE) -> void:
	if dead:
		return
	if blow == Blow.DEFENDER:
		_struck_t = 0.0
	var who: String = attacker.get("display_name") if attacker != null else "an attack"
	if lose_health(amount / max_health(), attacker, "killed by %s" % who):
		return
	if state == State.SLEEP:
		return
	if blow == Blow.DEFENDER:
		_driven_off(attacker as Node3D)
		return
	var defense := float(data["defense"]) * lerpf(0.3, 1.0, growth)
	if attacker is Dinosaur:
		var foe := attacker as Dinosaur
		_look = foe.position
		if defense > 0.0 and blow == Blow.BITE:
			# Hits back: scaled so a second of defense answers a second of attack.
			foe.take_damage(defense * amount / maxf(1.0, float(foe.data["attack"])), self, Blow.BACK)
		if not is_carnivore() and state not in [State.FLEE, State.DEFEND] and not guards():
			if not _run_to_guard(foe.position):
				_flee_from(foe.position)


## The helicopter's gun on it (Matt, 2026-12-09: anything can be shot).
## Hit by a gun: the helicopter's (no `shooter`), or the owner's rifle in a
## reserve (`shooter` is where he stood, `reason` "shot by you").
## `leg`: the bullet struck a leg (Rifle's LIMB zone), which lames it.
func shot(amount: float, reason := "shot from the helicopter", shooter := Vector3.INF, leg := false) -> void:
	if dead:
		return
	if lose_health(amount / max_health(), null, reason):
		return
	if shooter != Vector3.INF:
		Tracks.wound(self, amount / max_health())   # it bleeds, and leaves a trail
	_react_to_hit(amount / max_health(), shooter, leg)
	# A wounded carnivore on the ground turns on the man who shot it.
	if shooter != Vector3.INF and is_carnivore() and growth >= 0.4 and state not in [State.SLEEP, State.FIGHT] \
			and _flat_dist(shooter) < WOUNDED_CHARGE:
		var pl: Player = Game.player
		if pl != null and _valid_prey(pl):
			_start_owner_hunt(pl)
			return
	# It runs from the gunfire, and those of its kind near it with it.
	var from := position + Vector3(sin(_heading), 0, cos(_heading)) * 8.0
	if shooter != Vector3.INF:
		from = shooter
	elif Game.medical != null:
		for h in Game.medical.helis:
			if is_instance_valid(h) and h.position.y - position.y > 2.0:
				from = h.position
	if state != State.FLEE and startle(from):
		_warn_herd(from, ALARM_WATCH)


## How a hit shows (Matt, 2026-12-12: dinosaurs react to being shot; figures
## ours): it jolts away from the side it was hit on and stumbles for STAGGER
## seconds (more for a heavier blow), a grown carnivore roars, any other cries
## out as it bolts (the bolt itself is `startle`, in `shot`). A leg hit adds
## LAME_HIT to `lame`. Asleep, it only jolts.
const STAGGER := 0.5
const STAGGER_MAX := 1.2
const STAGGER_SLOW := 0.85
const LAME_HIT := 0.5
const LAME_MAX := 0.9
const LAME_SLOW := 0.6
const LAME_HEAL := 0.5


func _react_to_hit(share: float, shooter: Vector3, leg: bool) -> void:
	var k := clampf(0.35 + share * 3.0, 0.35, 1.0)
	var side := 0.0
	if shooter != Vector3.INF:
		var away := Vector2(position.x - shooter.x, position.z - shooter.z).normalized()
		# Negative when the shot came from its left (its left is +x of the model).
		side = away.x * cos(_heading) - away.y * sin(_heading)
	if model != null:
		model.flinch(k, side)
	if leg:
		lame = minf(LAME_MAX, lame + LAME_HIT)
		if model != null:
			model.limp = lame
	if state == State.SLEEP:
		return
	_stagger = maxf(_stagger, lerpf(STAGGER, STAGGER_MAX, (k - 0.35) / 0.65))
	if model != null:
		if is_carnivore() and growth >= 0.4:
			model.roar()
			Audio.contact_call(self)
		else:
			model.contact_call()
			Audio.contact_call(self)


## The owner's rifle went off `dist` meters away at `at` (Rifle._heard): an
## herbivore bolts from the sound, a hungry grown carnivore within
## Rifle.CARNIVORE_HEARS comes for him.
const WOUNDED_CHARGE := 100.0


func heard_shot(at: Vector3, dist: float) -> void:
	if dead or carried or state == State.SLEEP:
		return
	if is_carnivore():
		if dist < Rifle.CARNIVORE_HEARS and hunger > 0.3 and growth >= 0.4 and state not in [State.HUNT, State.FIGHT, State.AMBUSH]:
			var pl: Player = Game.player
			if pl != null and _valid_prey(pl):
				_start_owner_hunt(pl)
		return
	if state != State.FLEE and state != State.DEFEND and startle(at):
		_warn_herd(at, ALARM_NEAR)


func die(reason: String) -> void:
	if dead:
		return
	dead = true
	state = State.DEAD
	health = 0.0
	sick = false
	cause_of_death = reason
	if foray != ParkMap.NO_CELL:
		_end_foray()
	meat = full_meat()
	if Game.livestock != null:
		Game.livestock.bodies.append(self)   # a carcass for the hunters and pigs from now on (`Carcass.nearest`)
	_route.clear()
	_speed = 0.0
	visible = true
	carried = false
	model.set_dead()
	if Game.reserve:
		# In a reserve death is part of the day: it goes in the log, not on the screen.
		Game.wildlife.note_death(self, reason)
		Game.post("%s has died (%s)." % [display_name, reason], "info", true)
		return
	Game.post("%s has died (%s)." % [display_name, reason], "alert")


# --- Movement ----------------------------------------------------------------

func _route_to(c: Vector2i) -> bool:
	var map := Game.map
	# Every errand comes through here. A cell it gave up, or food it cannot
	# use, is not planned again at once.
	if not map.in_bounds(c) or _refuses(c):
		return false
	var from := map.nearest_walkable(cell(), 3)
	if from == ParkMap.NO_CELL:
		return false
	var ids := map.dino_path(map.idx_v(from), map.idx_v(c))
	if ids.is_empty():
		return false
	_route.clear()
	var last := ids.size() - 1
	for k in ids.size():
		var p := map.cell_center(map.cell_of(int(ids[k])))
		if k > 0 and k < last:
			p += Vector3(Animals.rng.randf_range(-0.4, 0.4), 0, Animals.rng.randf_range(-0.4, 0.4))
		_route.append(p)
	if _route.size() > 1:
		_route.pop_front()
	_route_version = map.graph_version
	_goal_cell = c
	_fly_check = flight != null
	return true


## How much room this animal takes up on the ground: about half its length (meters).
## How far the head tips up and down to look at something, and how far off
## a guest, a vehicle and a helicopter in the air catch its eye (meters).
const GAZE_UP := 0.55
const GAZE_DOWN := 0.4
const GAZE_GUEST := 28.0
const GAZE_VEHICLE := 45.0
const GAZE_HELI := 110.0
var _gaze: Node   # (a guest is a Node with a place, not a Node3D)
var _gaze_t := 0.0
var _gaze_n := 0


## Where an animal with nothing to look at is looking (Vector3.INF: nowhere
## in particular). A few seconds on something that moves near it, then a few
## of its own business. Only asked for animals near the camera. No RNG.
func _gaze_point(dt: float) -> Vector3:
	_gaze_t -= dt
	if _gaze_t <= 0.0:
		_gaze_n += 1
		var h := hash(number * 7919 + _gaze_n * 31)
		_gaze = _interest() if h % 4 != 0 else null
		_gaze_t = 2.5 + float((h >> 4) % 100) * (0.04 if _gaze != null else 0.02)
	if not is_instance_valid(_gaze) or not _gaze.is_inside_tree():
		_gaze = null
		return Vector3.INF
	var p: Vector3 = _gaze.position
	if p.distance_squared_to(position) > GAZE_HELI * GAZE_HELI:
		_gaze = null
		return Vector3.INF
	return p + Vector3(0, 1.6, 0)


## The likeliest thing to look at: a helicopter in the air, the owner on
## foot, a vehicle on the move, else the nearest guest.
func _interest() -> Node:
	if Game.medical != null:
		for h in Game.medical.helis:
			if is_instance_valid(h) and h.position.y - position.y > 6.0 and h.position.distance_to(position) < GAZE_HELI:
				return h
	var pl := Game.player
	if pl != null and pl.rig != null and pl.rig.mode != "orbit" and pl.busy == "" and pl.position.distance_to(position) < GAZE_GUEST:
		return pl
	var best: Node = null
	var best_d := GAZE_VEHICLE * GAZE_VEHICLE
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if is_instance_valid(v) and absf(v._speed) > 1.0:
				var d2 := v.position.distance_squared_to(position)
				if d2 < best_d:
					best_d = d2
					best = v
	if best != null:
		return best
	best_d = GAZE_GUEST * GAZE_GUEST
	for g in Game.visitors:
		if g.hidden:
			continue
		var d2 := g.position.distance_squared_to(position)
		if d2 < best_d:
			best_d = d2
			best = g
	return best


## How fast it gathers speed, meters a second each second: a raptor is at a
## walk in half a second, a Brachiosaurus takes about two. The same holds
## when it runs for its life or its meal (Matt, 2026-12-11: hunters were
## overpowered. Until then every runner had `QUICK_MOST`, so a big hunter was
## at full speed at once and prey had no start on it).
func quickness() -> float:
	return clampf(6.5 / (0.5 + girth()), QUICK_LEAST, QUICK_MOST)


func girth() -> float:
	return clampf(model._hip * 0.55, 0.45, 2.6) * model._size


## Hands its way to the library, which walks it (animals.zig `walkStep`:
## steering round the animals it is about to walk into, its weight in setting
## off and pulling up, fences checked stride by stride). With `Herd` every
## dinosaur is walked once all have had their tick. Stepped by hand it walks at once.
func _move(dt: float) -> void:
	var n := _route.size()
	if n > 0 and _route_version != Game.map.graph_version:
		if not _route_to(_goal_cell):
			_route.clear()
		n = _route.size()
	if n == 0:
		_k.dino_stand(row)
	else:
		_w0 = _route[0]
		_w1 = _route[1] if n > 1 else _w0
		var go := 0
		if (state == State.HUNT and not stalking) or state == State.FLEE or state == State.FIGHT \
				or state == State.DEFEND or (state == State.PLAY and routine.dashing):
			go = Animals.GO_RUN
		elif stalking:
			go = Animals.GO_STALK
		_k.dino_go(row, n, _w0.x, _w0.z, _w1.x, _w1.z, go)
	if not _batch:
		_moved(_k.dino_move_row(row, dt))
		rotation.y = _heading


## Limits of `quickness()`, and how much quicker an animal pulls up than it
## sets off.
const QUICK_LEAST := 1.0
const QUICK_MOST := 5.0
const BRAKE := 1.6
## The longest stretch of a move checked as one step (meters): under half a cell.
const STRIDE := 0.9
## The furthest it goes between looks at where it is heading (meters).
const STEER := 0.45


## One stride from cell `c0` into `c1`. An animal standing where it cannot
## (a building put up over it) may walk off, but never through a fence.
func _may_step(c0: Vector2i, c1: Vector2i) -> bool:
	if c1 == c0:
		return true
	var map := Game.map
	if map.is_walkable(c0):
		return map.can_step(c0, c1)
	return not map.fenced(c0, c1)


## Short-range contacts need clear ground even in one connected region, for
## example when two animals stand on opposite sides of a fence spur.
## `reach`: only a fence stops it (a neck over water, rocks and buildings).
func clear_ground_to(p: Vector3, reach := false) -> bool:
	var steps := ceili(_flat_dist(p) / (Game.CELL * 0.45))
	var last := cell()
	for i in range(1, steps + 1):
		var next := Game.map.world_to_cell(position.lerp(p, float(i) / steps))
		if last != next and (Game.map.fenced(last, next) if reach else not Game.map.can_step(last, next)):
			return false
		last = next
	return true


func turn_toward(p: Vector3, dt: float) -> void:
	_look = p
	var diff := wrapf(atan2(p.x - position.x, p.z - position.z) - _heading, -PI, PI)
	body_move(0.0, 0.0, _heading + clampf(diff, -1.6 * dt, 1.6 * dt))


func _face(p: Vector3) -> void:
	var to := p - position
	if Vector2(to.x, to.z).length() > 0.1:
		body_move(0.0, 0.0, atan2(to.x, to.z))
		rotation.y = _heading


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()
