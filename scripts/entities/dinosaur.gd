class_name Dinosaur
extends Node3D
## An animal's needs, survival decisions and movement. DinoRoutine chooses
## what it does with the rest of the day.

enum State { IDLE, WANDER, TO_FOOD, EAT, TO_WATER, DRINK, HUNT, FLEE, RAMPAGE, SLEEP, DEAD,
	TO_REST, DOZE, WATCH, FOLLOW, GREET, PATROL, INVESTIGATE, TO_SWIM, SWIM, FISH, RETURN_BANK, WADE, FIGHT, AMBUSH }
const STATE_NAMES: Array[String] = [
	"Resting", "Exploring", "Going to eat", "Eating", "Going to drink",
	"Drinking", "Hunting", "Fleeing", "Attacking a fence", "Tranquilized", "Dead",
	"Returning to its resting spot", "Dozing", "Keeping watch", "Following",
	"Exchanging calls", "Patrolling", "Investigating the ground", "Heading to the water", "Swimming", "Catching fish", "Swimming to shore", "Wading", "Fighting a rival", "Lunging from the water",
]

var water_habitat: WaterHabitat
var routine: DinoRoutine
var species := ""
var data: Dictionary = {}
var display_name := ""
## The name the player gave it ("" = none: the species and its number).
var custom_name := ""
var number := 0
var variant := 0
var hunger := 0.2
var thirst := 0.2
var _thirst_warned := false
var comfort := 0.8
var health := 1.0
var growth := 1.0        # 0..1, hatchling to adult
var hatched := false     # came out of an egg here (it started small), rather than arriving grown
var age := 0.0           # days
var genome := 1.0        # 0.5..1, fixed at hatching
var life_factor := 1.0   # this animal's natural lifespan relative to its species
## Its own build and pace relative to its species (Matt, 2026-12-10: variation
## within a species, inherited). A bigger animal weighs more, takes more
## killing and eats more. `life_factor` is the third trait. In a reserve a
## hatchling gets its parents' (Wildlife.inherit).
var build := 1.0
var pace := 1.0
var sire := -1           # its father's number (reserve hatchlings)
const TRAIT_LOW := 0.8
const TRAIT_HIGH := 1.25
var sick := false
var state := State.IDLE
var loose := false
var dead := false
var carried := false     # riding in a ranger jeep
var carcass := 0.0
var cause_of_death := ""
var sleep_left := 0.0
## Last cell where this animal was safely inside an enclosure.
var home_cell := ParkMap.NO_CELL

var model: DinoModel
var _fx_t := 0.0
var _route: Array[Vector3] = []
var _route_version := -1
var _goal_cell := ParkMap.NO_CELL
var _target = null                 # Dinosaur, Visitor or Building, depending on state
var _browse_tree := ParkMap.NO_CELL
var _food_kind := ""               # "feeder", "carcass", "goat" or "browse"
## Swimmers: kilograms of fish eaten less kilograms of goat, kept within a day's food
## either way. At or below zero it fishes for its next meal, above it hunts (half and half).
var fish_balance := 0.0
var _target_edge := ParkMap.NO_EDGE
var _timer := 0.0
var _think := 0.0
var _repath := 0.0
var _comfort_t := 0.0
var _heading := 0.0
var _speed := 0.0
var _dead_time := 0.0
var lonely := false                # a reserve's carcass with nothing alive near it (`Livestock` says)
var vulture_t := 0.0               # game-seconds the vultures have had it to themselves
const VULTURE_STRIP := 90.0        # game-seconds in which vultures strip a whole carcass of any size
var _look := Vector3.INF           # world point the head turns to
## Which way to give ground to animals it is about to walk into (see _look_out).
var _shy := Vector2.ZERO
var _shy_t := 0.0
var _turn := 0.0                   # smoothed turning rate, for the model
## Male or female. It matters only in a nature reserve (Wildlife), where they breed.
var male := false
## Nature reserve (Wildlife): its herd or pack (0: none yet), the herd it was
## driven from and may not rejoin, its mother's number, days toward a female's
## next clutch, days a beaten male keeps his head down, fights won.
var band := 0
var exile := 0
var mother := -1
var breed_t := 0.0
var beaten := 0.0
var fight_cool := 0.0
var wins := 0
var _hunt_t := 0.0
var _hunt_rest := 0.0
var _prowl_t := 0.0
var _mom: Dinosaur
var _edge := 1.0                   # this fight's luck and strength
var _roar_t := 0.0


func setup(sp: String, pos: Vector3, num: int, genome_value := 1.0, growth_value := 1.0) -> void:
	species = sp
	data = Game.SPECIES[sp]
	number = num
	routine = DinoRoutine.new(self)
	water_habitat = WaterHabitat.new()
	water_habitat.swims = bool(data.get("aquatic", false))
	display_name = "%s #%d" % [data["name"], num]
	variant = num % DinoModel.VARIANTS
	genome = genome_value
	life_factor = randf_range(0.85, 1.15)
	build = trait_of(sp, num, "build", 0.92, 1.08)
	pace = trait_of(sp, num, "pace", 0.94, 1.06)
	male = sex_of(sp, num)
	growth = growth_value
	hatched = growth_value < 1.0
	model = DinoModel.new()
	add_child(model)
	model.build(sp, data, variant)
	model.set_size(size())
	Game.set_view_range(self)
	position = pos
	_heading = randf() * TAU
	rotation.y = _heading
	_think = randf()
	hunger = randf_range(0.1, 0.3)
	thirst = randf_range(0.1, 0.3)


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
	return {
		"name": custom_name,
		"swim_bank": [water_habitat.bank.x, water_habitat.bank.y],
		"species": species, "number": number, "x": at.x, "z": at.z, "heading": _heading,
		"hunger": hunger, "thirst": thirst, "comfort": comfort, "health": health,
		"growth": growth, "hatched": hatched, "age": age, "genome": genome, "life_factor": life_factor, "sick": sick,
		"build": build, "pace": pace, "sire": sire,
		"dead": dead, "carcass": carcass, "cause": cause_of_death, "dead_time": _dead_time,
		"routine": routine.to_dict(), "doze": _timer if state == State.DOZE else 0.0,
		"sleep": sleep_left, "home": [home_cell.x, home_cell.y], "fish_balance": fish_balance,
		"watch": [watch_raw, watch_clear, watch_show],
		"male": male, "band": band, "exile": exile, "mother": mother, "breed_t": breed_t,
		"beaten": beaten, "wins": wins,
	}


func load_dict(d: Dictionary) -> void:
	routine.load_dict(d.get("routine", {}))
	rename(String(d.get("name", "")))
	_heading = float(d.get("heading", 0.0))
	rotation.y = _heading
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
	male = bool(d.get("male", male))
	band = int(d.get("band", 0))
	exile = int(d.get("exile", 0))
	mother = int(d.get("mother", -1))
	breed_t = float(d.get("breed_t", 0.0))
	beaten = float(d.get("beaten", 0.0))
	wins = int(d.get("wins", 0))
	age = float(d.get("age", 0.0))
	hatched = bool(d.get("hatched", growth < 1.0))
	life_factor = float(d.get("life_factor", 1.0))
	build = float(d.get("build", build))
	pace = float(d.get("pace", pace))
	sire = int(d.get("sire", -1))
	if model != null:
		model.set_size(size())
	sick = bool(d.get("sick", false))
	var h: Array = d.get("home", [-1, -1])
	home_cell = Vector2i(int(h[0]), int(h[1]))
	var shore: Array = d.get("swim_bank", [])
	if shore.size() == 2:
		water_habitat.bank = Vector2i(int(shore[0]), int(shore[1]))
	if bool(d.get("dead", false)):
		dead = true
		state = State.DEAD
		carcass = float(d.get("carcass", 0.0))
		cause_of_death = String(d.get("cause", ""))
		_dead_time = float(d.get("dead_time", 0.0))
		model.set_dead(true)
	elif float(d.get("sleep", 0.0)) > 0.0:
		sleep_left = float(d["sleep"])
		state = State.SLEEP
	elif float(d.get("doze", 0.0)) > 0.0:
		state = State.DOZE
		_timer = float(d["doze"])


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
	return data["diet"] == "carnivore"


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


## Hatched in this park within the last few days: people come to see a baby
## (it draws more than an adult at first, see Game.NEWBORN_WOW). Animals that
## arrived full-grown (the demo's, a test's) are never newborn.
func newborn() -> bool:
	return hatched and age < Game.NEWBORN_DAYS and not dead


## How much guests enjoy seeing this animal.
func wow() -> float:
	var f := lerpf(0.6, 1.0, growth)
	if newborn():
		f = maxf(f, lerpf(Game.NEWBORN_WOW, 1.0, age / Game.NEWBORN_DAYS))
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


## Natural lifespan in game days: the species' years, shortened by up to 60%
## for an incomplete genome, and varied a little per animal. Illness, hunger,
## thirst and injury can of course end it much sooner.
func lifespan() -> float:
	if Game.reserve:
		return Wildlife.life_days(self)
	return float(data["life_years"]) * Game.DAYS_PER_YEAR * life_factor * lerpf(0.4, 1.0, (genome - 0.5) * 2.0)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position)


func exhibit_region() -> int:
	if _in_water():
		return Game.map.region_of(water_habitat.bank)
	return Game.map.region_of(cell())


## Standing or swimming in open water (not up on a bridge).
func _in_water() -> bool:
	var c := cell()
	return Game.map.is_water(c) and not Game.map.is_bridge(c)


## Swimmers: only species with `"aquatic"`.
func swims() -> bool:
	return water_habitat.swims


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


const GIANT_SHOW := 1.45
const GIANT_BITE := 1.8


## A giant tree of its exhibit within `radius` cells, for an animal that reaches them.
func _nearest_giant(r: int, radius: int) -> Vector2i:
	if not reaches_giants():
		return ParkMap.NO_CELL
	return _nearest_tree(r, radius, true)


## The deepest water it will walk into, meters: up to its chin.
func wade_depth() -> float:
	return model.head_height() * 0.8


func state_name() -> String:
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


# --- Frame update ------------------------------------------------------------

func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	_lod = _watch_level()
	if _lod == 3 and Game.reserve:
		_sim_owed += dt
		if (Engine.get_process_frames() + number) % 3 != 0:
			return
		dt = _sim_owed
		_sim_owed = 0.0
	var adt := _pose_dt(dt)
	if dead:
		_dead_time += dt
		vulture_t = vulture_t + dt if lonely else 0.0
		if vulture_t > vulture_wait():
			# Matt, 2026-12-11: they eat it, so a kill left lying is soon no meal for anyone.
			carcass -= max_health() / 100.0 / VULTURE_STRIP * dt
		if adt > 0.0:
			model.animate(adt, 0.0, false, 0.0, false)
		if carcass <= 0.0 or _dead_time > Game.DAY_LENGTH * 0.75:
			remove()
		return
	_update_needs(dt)
	if dead:
		return
	if carried:
		return
	routine.tick(dt)
	if state == State.SLEEP:
		sleep_left -= dt
		if sleep_left <= 0.0:
			state = State.IDLE
		if adt > 0.0:
			model.animate(adt, 0.0, false, 0.0, true)
		position.y = _surface_height()
		return
	water_habitat.cooldown = maxf(0.0, water_habitat.cooldown - dt)
	if _in_water() and state not in [State.SWIM, State.FISH, State.RETURN_BANK, State.WADE, State.AMBUSH]:
		# Woke up or was set down in the water: make for the bank.
		state = State.RETURN_BANK
		water_habitat.path.clear()
		if water_habitat.mode == "":
			water_habitat.mode = "swim" if swims() else "wade"
			water_habitat._home_cell = home_cell
	if state in [State.TO_SWIM, State.SWIM, State.FISH, State.RETURN_BANK, State.WADE, State.AMBUSH]:
		water_habitat.step(self, dt)
		position.y = _surface_height()
		var wet := _in_water()
		var walk_f := _speed / (float(data["walk_speed"]) * maxf(0.5, size() / float(data["scale"])))
		if water_habitat.mode == "swim" or state == State.FISH:
			if adt > 0.0:
				model.animate(adt, 0.0 if wet else walk_f, state == State.FISH, 0.0, false,
					DinoModel.Attention.SWIM if wet else DinoModel.Attention.NEUTRAL)
				model.fishing_pose(_timer if state == State.FISH else -1.0)
		else:
			# Wading: it walks on the bed, and now and then lowers its head to drink.
			if adt > 0.0:
				model.animate(adt, walk_f, wet and _speed < 0.05 and fmod(water_habitat._float, 6.0) > 3.5 and Game.WATER_LEVEL - position.y < wade_depth() * 0.5, 0.0, false)
			_fx_t -= dt
			if wet and _speed > 0.3 and _fx_t <= 0.0 and Game.fx != null:
				_fx_t = 0.55
				Game.fx.splash(Vector3(position.x, Game.WATER_LEVEL, position.z), size() * maxf(0.7, float(data["bulk"])) * 0.6)
		return
	_think -= dt
	if _think <= 0.0:
		_think = randf_range(0.5, 0.9)
		_decide()
	_act(dt)
	var was := _heading
	_move(dt)
	_turn = lerpf(_turn, wrapf(_heading - was, -PI, PI) / dt, minf(1.0, dt * 6.0))
	model.turn_rate = _turn
	var look_yaw := 0.0
	var look_pitch := 0.0
	# What its business has it looking at (a point on the ground: lifted a
	# little), or else whatever catches its eye.
	var aim := _look + Vector3(0, 1.0, 0) if _look != Vector3.INF else Vector3.INF
	if aim == Vector3.INF and _lod <= 1 and state in [State.IDLE, State.WATCH, State.WANDER, State.PATROL]:
		aim = _gaze_point(dt)
	if aim != Vector3.INF and state != State.EAT and state != State.DRINK:
		look_yaw = wrapf(atan2(aim.x - position.x, aim.z - position.z) - _heading, -PI, PI)
		if absf(look_yaw) < 1.3:
			# Up at a helicopter or a tower, down at people by the fence.
			var flat := maxf(2.0, Vector2(aim.x - position.x, aim.z - position.z).length())
			look_pitch = clampf(atan2(position.y + model.head_height() * 0.9 - aim.y, flat) * 0.8, -GAZE_UP, GAZE_DOWN)
	var speed_f := _speed / (float(data["walk_speed"]) * maxf(0.5, size() / float(data["scale"])))
	var attention := DinoModel.Attention.NEUTRAL
	match state:
		State.WATCH:
			attention = DinoModel.Attention.WATCH
		State.INVESTIGATE:
			attention = DinoModel.Attention.INVESTIGATE
		State.EAT:
			if _food_kind == "browse":
				attention = DinoModel.Attention.BROWSE
	if adt > 0.0:
		# Feeding in a giant tree's crown the head stays up where the leaves are.
		var head_up := state == State.EAT and _food_kind == "browse" and Game.map.is_giant(_browse_tree)
		model.animate(adt, speed_f, (state == State.EAT and not head_up) or state == State.DRINK, look_yaw, state == State.DOZE, attention, look_pitch)
	_fx_t -= dt
	if _fx_t <= 0.0 and Game.fx != null:
		_fx_t = 0.18
		var k := size() * maxf(0.7, float(data["bulk"]))
		if speed_f > 1.3:
			Game.fx.dust(position + Vector3(0, 0.2, 0), k)
		elif state == State.DRINK and randf() < 0.35:
			var fwd := Vector3(sin(_heading), 0, cos(_heading))
			var p := position + fwd * 3.0 * size()
			Game.fx.splash(Vector3(p.x, Game.WATER_LEVEL, p.z), k)


## How closely an animal is being watched, worked out once a frame per
## animal: 0 within POSE_NEAR of the camera, 1 in view within POSE_FULL, 2 in
## view further off, 3 behind the camera or beyond the render distance.
## Posing the skeleton is the dearest thing an animal does (about 35
## microseconds), and a reserve holds hundreds: 0 and 1 are posed every frame
## (footsteps are heard near the camera), 2 every third frame, 3 twice a
## second so it is not found frozen when the view turns. In a reserve an
## animal at 3 also lives in steps of three frames (`_sim_owed`). Its
## decisions and movement are made for long steps anyway (game speed 4).
const POSE_NEAR := 70.0
const POSE_FULL := 160.0
static var _cam_frame := -1
static var _cam_at := Vector3.ZERO
static var _cam_fwd := Vector3.FORWARD
static var _cam_far := 400.0
static var _cam_ok := false
var _pose_owed := 0.0
var _sim_owed := 0.0
var _lod := 0


func _watch_level() -> int:
	var f := Engine.get_process_frames()
	if f != _cam_frame:
		_cam_frame = f
		var cam := get_viewport().get_camera_3d()
		_cam_ok = cam != null
		if _cam_ok:
			_cam_at = cam.global_position
			_cam_fwd = -cam.global_transform.basis.z
			_cam_far = Settings.view_distance()
	if not _cam_ok:
		return 0
	var to := position - _cam_at
	var d2 := to.length_squared()
	if d2 < POSE_NEAR * POSE_NEAR:
		return 0
	if d2 > _cam_far * _cam_far or to.dot(_cam_fwd) < 0.2 * sqrt(d2):
		return 3
	return 2 if d2 > POSE_FULL * POSE_FULL else 1


## The time to pose the skeleton by this frame, 0 to leave it as it is.
func _pose_dt(dt: float) -> float:
	if _lod < 2:
		return dt
	_pose_owed += dt
	if (Engine.get_process_frames() + number) % (30 if _lod == 3 else 3) != 0:
		return 0.0
	var owed := minf(_pose_owed, 0.5)
	_pose_owed = 0.0
	return owed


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
	if Game.selected == self:
		Game.select(null)
	queue_free()


# --- Needs -------------------------------------------------------------------

func _update_needs(dt: float) -> void:
	var slow := 0.3 if state == State.SLEEP else 1.0   # thirst only
	# A day's food a day, asleep or not: empty after `meal` days.
	hunger = minf(1.0, hunger + dt / (float(data["meal"]) * Game.DAY_LENGTH))
	thirst = minf(1.0, thirst + float(data["thirst_rate"]) * dt * slow * (Wildlife.THIRST if Game.reserve else 1.0))
	var day_dt := dt / Game.DAY_LENGTH
	age += day_dt
	beaten = maxf(0.0, beaten - day_dt)
	fight_cool = maxf(0.0, fight_cool - dt)
	_hunt_rest = maxf(0.0, _hunt_rest - dt)
	_prowl_t = maxf(0.0, _prowl_t - dt)
	if growth < 1.0:
		growth = minf(1.0, growth + day_dt / (Wildlife.grow_days(species) if Game.reserve else Game.GROW_DAYS))
		model.set_size(size())
	if thirst > 0.75 and not _thirst_warned and not loose and not Game.reserve and not has_water():
		_thirst_warned = true
		Game.post("%s is thirsty and has no water. Dig a pond inside its enclosure (Terrain)." % display_name, "warn")
	elif thirst < 0.5:
		_thirst_warned = false
	if Game.reserve and growth < 0.5 and is_carnivore():
		# A hunter's young are fed by their mother while she is near: no
		# hungrier than she is (a little, so they still go to her kills).
		if not is_instance_valid(_mom) or _mom.number != mother:
			_mom = Game.wildlife.by_number(mother) if mother >= 0 else null
		if _mom != null and not _mom.dead and position.distance_squared_to(_mom.position) < Wildlife.FED_REACH * Wildlife.FED_REACH:
			hunger = minf(hunger, maxf(_mom.hunger, 0.45))
	if Game.reserve and hunger >= 1.0 and thirst < 1.0:
		health -= dt / Wildlife.STARVE   # a wild animal lasts longer on an empty stomach
	elif hunger >= 1.0 or thirst >= 1.0:
		health -= dt / 90.0
	elif sick:
		health -= dt / 420.0
	elif hunger < 0.7 and thirst < 0.7:
		health = minf(1.0, health + dt / 240.0)
	if health <= 0.0:
		if hunger >= 1.0:
			die("starvation")
		elif thirst >= 1.0:
			die("dehydration")
		elif sick:
			die("illness")
		else:
			die("its injuries")
		return
	if age > lifespan():
		die("old age")
		return
	_comfort_t -= dt
	if _comfort_t <= 0.0:
		_comfort_t = 3.0
		comfort = _compute_comfort()
		var fade := pow(0.5, 3.0 / (Exhibit.WATCH_HALF_LIFE * Game.DAY_LENGTH))
		watch_raw *= fade
		watch_clear *= fade
		watch_show *= fade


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
	var forest := map.tree_fraction(my, 6)
	if forest < want_forest * 0.9:
		c -= 0.3 * (1.0 - forest / want_forest)
		notes.append("Wants more trees nearby")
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
	return clampf(c, 0.0, 1.0)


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
	if forest < want_forest * 0.9:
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
	return clampf(c, 0.0, 1.0)


func _update_loose() -> void:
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
		Game.post("%s has escaped into the park!" % display_name, "alert" if is_carnivore() else "warn")
	elif loose and not now:
		Game.post("%s is contained again." % display_name, "good")
	loose = now
	if not now and r >= 0 and Game.map.region_of(c) == r:
		home_cell = c


func make_sick() -> void:
	if dead or sick:
		return
	sick = true
	Game.post("%s is sick. A ranger can treat it." % display_name, "warn")


func cure() -> void:
	sick = false
	health = minf(1.0, health + 0.15)


func tranquilize(duration: float) -> void:
	if dead:
		return
	state = State.SLEEP
	model.fishing_pose(-1.0)
	sleep_left = maxf(sleep_left, duration)
	_route.clear()
	_speed = 0.0
	_target = null


## Puts the animal down somewhere else (after a jeep or helicopter move).
func place_at(c: Vector2i) -> void:
	position = Game.map.cell_center(c)
	routine.bed = ParkMap.NO_CELL
	routine.patrol_post = ParkMap.NO_CELL
	_route.clear()
	_speed = 0.0
	carried = false
	visible = true
	_update_loose()


# --- Decisions ---------------------------------------------------------------

func _decide() -> void:
	_update_loose()
	if state in [State.FLEE, State.RAMPAGE, State.FIGHT]:
		return
	if not is_carnivore():
		var alert := routine.temperament == DinoRoutine.Temperament.WATCHFUL or state == State.WATCH
		var threat := _nearest_threat((25.0 if alert else 16.0) if not Game.reserve else Wildlife.ALERT + (10.0 if alert else 0.0))
		if threat != null:
			if float(data["defense"]) >= 20.0 and growth > 0.7:
				_route.clear()
				state = State.WATCH
				_timer = 2.0
				_look = threat.position
			else:
				_flee_from(threat.position)
				if state == State.FLEE:
					_warn_herd(threat)
			return
	if state in [State.HUNT, State.TO_FOOD] and thirst > 0.85 and thirst > hunger and _go_drink():
		return
	# The owner on foot nearby comes before anything but a chase already on.
	if is_carnivore() and state != State.HUNT and _hunt_owner():
		return
	match state:
		State.EAT, State.DRINK, State.TO_FOOD, State.TO_WATER:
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
		appetite = Wildlife.SCAVENGE   # a carcass sooner than a hunt (see _wild_eat)
	if thirst > 0.55 and thirst >= hunger and _go_drink():
		return
	if hunger > appetite and _go_eat(forage and hunger < 0.65):
		return
	if thirst > 0.55 and _go_drink():
		return
	if is_carnivore() and loose and hunger > 0.3 and _hunt_visitor():
		return
	if Game.reserve:
		if state == State.IDLE:
			if randf() < water_chance() and water_habitat.start(self):
				return
			_look = Vector3.INF
			routine.choose()
		return
	if comfort < 0.3 and growth > 0.6 and randf() < float(data["aggression"]) * 0.25 + 0.04 and _start_rampage():
		return
	# The biggest animals lean on ordinary fence about twice a day, content or not
	# (a decision comes every 0.7 s or so: about 690 a day).
	if needs_high_fence() and growth > 0.6 and randf() < 1.0 / 340.0 and in_weak_pen() and _start_rampage(true):
		return
	if state == State.IDLE:
		if randf() < water_chance() and water_habitat.start(self):
			return
		_look = Vector3.INF
		routine.choose()


func _go_eat(prefer_browse := false) -> bool:
	var map := Game.map
	var my_r := map.region_of(cell())
	if my_r < 0:
		return false
	if Game.reserve:
		return _wild_eat(my_r)
	# A swimmer takes half its food from the water: fish when fish is due.
	if swims() and fish_balance <= 0.0:
		if water_habitat.start(self):
			return true
		if hunger < 0.75:
			return false
	if is_carnivore():
		var carc := _find_carcass(my_r)
		if carc != null and _route_to(carc.cell()):
			_target = carc
			_food_kind = "carcass"
			state = State.TO_FOOD
			return true
		if Game.livestock != null:
			var left := Game.livestock.nearest(position, my_r, true)
			if left != null and _route_to(left.cell()):
				_target = left
				_food_kind = "goat"
				state = State.TO_FOOD
				return true
			# An ambusher waits for its meat in the water until it is really hungry.
			if hunger < 0.75 and water_habitat.lurk(self) > 0:
				return state == State.TO_SWIM
			var goat := _find_goat(my_r)
			if goat != null:
				_target = goat
				state = State.HUNT
				_repath = 0.0
				return true
	if prefer_browse and _go_browse(my_r):
		return true
	# A giant tree in reach is what a Brachiosaurus would rather eat from.
	if _nearest_giant(my_r, 16) != ParkMap.NO_CELL and _go_browse(my_r):
		return true
	var best_b: Building = null
	var best_c := Vector2i.ZERO
	var best_d := INF
	for b in Game.buildings:
		if is_carnivore() or b.data.get("kind", "") != "feeder" or b.data.get("diet", "") != data["diet"]:
			continue
		for c in map.access_cells(b, "dino"):
			if map.region_of(c) != my_r:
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
	if is_carnivore():
		# Nothing else on land: a starving swimmer fishes whatever the balance.
		if swims() and hunger > 0.75 and water_habitat.start(self):
			return true
		# With a Livestock Feeder it waits for the next goat before turning on
		# the animals it lives with, until it is nearly starving.
		if hunger < 0.85 and Livestock.feeders_in(my_r) > 0:
			return false
		var prey := _find_prey(my_r)
		if prey != null:
			_target = prey
			state = State.HUNT
			_repath = 0.0
			return true
		return false
	return not prefer_browse and _go_browse(my_r)


## A reserve: hunters take a carcass or a kill within their senses, the rest
## graze where they stand or walk to better grass (or to a tree, for browsers).
func _wild_eat(r: int) -> bool:
	if swims() and fish_balance <= 0.0:
		if water_habitat.start(self):
			return true
		# Fish is due and there is water for it: it waits for that until it is
		# hungrier. With no water to fish in it takes meat like any hunter.
		if hunger < 0.6 and water_habitat.has_pool(self):
			return false
	if is_carnivore():
		var sense := Wildlife.SENSE
		var carc := _find_carcass(r)
		if carc != null and _flat_dist(carc.position) < sense and _route_to(carc.cell()):
			_target = carc
			_food_kind = "carcass"
			state = State.TO_FOOD
			return true
		var left := Game.livestock.nearest(position, r, true)
		if left != null and _flat_dist(left.position) < sense and _route_to(left.cell()):
			_target = left
			_food_kind = "goat"
			state = State.TO_FOOD
			return true
		if hunger < 0.85 and water_habitat.lurk(self) > 0:
			return state == State.TO_SWIM
		if _hunt_rest <= 0.0 and growth > 0.3 and hunger > Wildlife.HUNT_FROM:
			var prey: Object = Game.wildlife.prey_for(self)
			if prey != null:
				_target = prey
				state = State.HUNT
				_hunt_t = 0.0
				_repath = 0.0
				return true
		if swims() and hunger > 0.75 and water_habitat.start(self):
			return true
		# Nothing in reach of its senses: it goes looking, toward the nearest herd.
		if hunger > Wildlife.HUNT_FROM and growth > 0.3:
			if state == State.PATROL and _prowl_t > 0.0 and not _route.is_empty():
				return true
			var toward: Vector2i = Game.wildlife.prowl_cell(self)
			if toward != ParkMap.NO_CELL and _route_to(toward):
				_prowl_t = 10.0
				state = State.PATROL
				return true
		return false
	# Browsers feed from trees, grazers from grass, some from both (Wildlife.ECO
	# "browse"). A pure browser grazes only when it is starving.
	var share := Wildlife.browse_share(species)
	if share > 0.0 and randf() < share and _go_browse(r):
		return true
	if share >= 1.0 and hunger < 0.85:
		return _go_browse(r)
	var here := cell()
	if Game.livestock.pasture(here) >= 0.25:
		_route.clear()
		_target = null
		_goal_cell = here
		_food_kind = "graze"
		state = State.EAT
		_timer = 8.0
		return true
	var fresh: Vector2i = Game.wildlife.fresh_ground(self, here, 28 if hunger > 0.7 else 9)
	if fresh != ParkMap.NO_CELL and _route_to(fresh):
		_target = null
		_food_kind = "graze"
		state = State.TO_FOOD
		return true
	return share > 0.0 and _go_browse(r)


func _go_browse(r: int) -> bool:
	var tree_c := _nearest_giant(r, 24 if Game.reserve else 16)
	if tree_c == ParkMap.NO_CELL:
		tree_c = _nearest_tree(r, 10)
	if tree_c == ParkMap.NO_CELL and Game.reserve and hunger > 0.5:
		tree_c = _nearest_tree(r, 24)
	if tree_c == ParkMap.NO_CELL:
		return false
	# Stand beside the foliage, with the head facing the branches.
	var stand := tree_c
	var best := INF
	for dir in ParkMap.DIRS8:
		var c := tree_c + dir
		if not Game.map.can_step(c, tree_c):
			continue
		var score := position.distance_squared_to(Game.map.cell_center(c))
		if Game.map.tree[Game.map.idx_v(c)] != 0:
			score += 100.0
		if score < best:
			best = score
			stand = c
	if not _route_to(stand):
		return false
	_browse_tree = tree_c
	_target = null
	_food_kind = "browse"
	state = State.TO_FOOD
	return true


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


func _go_drink(near := ParkMap.NO_CELL) -> bool:
	var map := Game.map
	var r := map.region_of(cell())
	var shore: PackedInt32Array = map.drink_shore(r)
	if shore.is_empty():
		return false
	# Drinking neighbors occupy a little shoreline. A herd can gather at
	# one bend of the pond without all walking onto the same cell.
	var occupied := {}
	for d in Game.dinosaurs:
		if d != self and not d.carried and d.state in [State.TO_WATER, State.DRINK]:
			occupied[d._goal_cell] = true
	var best := -1
	var best_d := INF
	for i in shore:
		var c := map.cell_of(i)
		var dist := position.distance_squared_to(map.cell_center(c))
		if near != ParkMap.NO_CELL:
			dist += 2.0 * Game.CELL * Game.CELL * c.distance_squared_to(near)
		if occupied.has(c):
			dist += 100.0
		if dist < best_d:
			best_d = dist
			best = i
	if best >= 0 and _route_to(map.cell_of(best)):
		_target = null
		state = State.TO_WATER
		return true
	return false


## How long this carcass must lie alone before its vultures are on it, and how many come (as `Stock`).
func vulture_wait() -> float:
	return Stock.VULTURE_WAIT + float((number * 37) % Stock.VULTURE_STAGGER)


func vulture_count() -> int:
	return 1 + (number / 2) % 2


## Where on the carcass they stand, from its place: on the flank that lies uppermost
## (the model falls onto its side, back toward its own -X).
func vulture_perch() -> Vector3:
	return global_transform.basis * Vector3(-0.8 * model._hip * model._size, 0.8 * model._size + 0.8 * girth(), 0.0)


func _find_carcass(r: int) -> Dinosaur:
	var best: Dinosaur = null
	var best_d := INF
	for d in Game.dinosaurs:
		if not d.dead or d.carcass <= 0.0 or Game.map.region_of(d.cell()) != r:
			continue
		var dist := position.distance_squared_to(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	return best


## A live goat in the region: the one a packmate is already after, else the nearest.
func _find_goat(r: int) -> Stock:
	if Game.livestock == null:
		return null
	for d in Game.dinosaurs:
		if d != self and d.species == species and d.state == State.HUNT and _valid_prey(d._target) and d._target is Stock:
			return d._target as Stock
	return Game.livestock.nearest(position, r, false)


## Nearest living herbivore in the region that is not far too big to tackle.
func _find_prey(r: int) -> Dinosaur:
	var best: Dinosaur = null
	var best_d := INF
	var limit := rated_health() * (4.0 if hunger > 0.85 else 2.4)
	var ally := _hunting_partner(r)
	if ally != null:
		limit += ally.rated_health() * 1.1
		if ally.state == State.HUNT and _valid_prey(ally._target) and ally._target is Dinosaur:
			var quarry := ally._target as Dinosaur
			if quarry.rated_health() <= limit:
				return quarry
	for d in Game.dinosaurs:
		if d.dead or d.is_carnivore() or d.carried or Game.map.region_of(d.cell()) != r:
			continue
		if d.rated_health() > limit:
			continue
		var dist := position.distance_squared_to(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	return best


## A nearby hungry packmate can help with larger prey. Already engaged
## hunters take precedence, so the second animal picks up the same chase.
func _hunting_partner(r: int) -> Dinosaur:
	if (data["social"] as Vector2i).x <= 1 or r < 0:
		return null
	var nearest: Dinosaur
	var best := INF
	for d in Game.dinosaurs:
		if d == self or d.species != species or d.dead or d.carried or d.hunger <= 0.5 or d.thirst > 0.75:
			continue
		if d.state in [State.SLEEP, State.RAMPAGE, State.FLEE, State.DRINK, State.TO_WATER, State.EAT, State.TO_FOOD]:
			continue
		var dist := position.distance_squared_to(d.position)
		if dist > 24.0 * 24.0 or Game.map.region_of(d.cell()) != r:
			continue
		if d.state == State.HUNT:
			return d
		if dist < best:
			best = dist
			nearest = d
	return nearest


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
	_repath = 0.0
	return true


## The owner on foot (Matt, 2026-12-11): a carnivore in his region goes for
## him within OWNER_NOTICE meters whatever its hunger, and within
## OWNER_HUNGRY once it is hungry (`hunger` over 0.3, as for guests). A
## dozing animal notices only at half the distance; the young leave him be.
const OWNER_NOTICE := 22.0
const OWNER_HUNGRY := 45.0

func _hunt_owner() -> bool:
	var pl: Player = Game.player
	if pl == null or not pl.exposed() or growth < 0.4:
		return false
	var reach := OWNER_HUNGRY if hunger > 0.3 else OWNER_NOTICE
	if state == State.DOZE:
		reach *= 0.5
	if _flat_dist(pl.position) > reach or not _valid_prey(pl):
		return false
	_target = pl
	state = State.HUNT
	_hunt_t = 0.0
	_repath = 0.0
	pl.hunted_by(self)
	return true


func _valid_prey(t) -> bool:
	if t == null or not is_instance_valid(t) or t.dead:
		return false
	if t is Player:
		var pl := t as Player
		if not pl.exposed() or _flat_dist(pl.position) > Player.OUTRAN:
			return false
		if Game.staff != null and Game.staff.guard_near(pl.position, Guard.SHIELD):
			return false
		var r := Game.map.region_of(Game.map.world_to_cell(pl.position))
		return r >= 0 and r == Game.map.region_of(cell())
	if t is Visitor and (t.hidden or t.emergency != ""):
		return false
	# A security guard keeps it off the guests round him (Guard.SHIELD).
	if t is Visitor and Game.staff != null and Game.staff.guard_near(t.position, Guard.SHIELD):
		return false
	if t is Dinosaur and t.carried:
		return false
	return Game.map.region_of(Game.map.world_to_cell(t.position)) == Game.map.region_of(cell())


## The nearest tree of exhibit `r` it can feed from: giants only for those
## that reach them (`giants`: only giants).
func _nearest_tree(r: int, radius: int, giants := false) -> Vector2i:
	var map := Game.map
	var my := cell()
	var best := ParkMap.NO_CELL
	var best_d := 1 << 30
	var tall := reaches_giants()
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
			if Game.reserve and Game.wildlife.browse(c) < 0.25:
				continue   # stripped: its leaves grow back in a few days
			var dist := dx * dx + dz * dz
			if dist < best_d:
				best_d = dist
				best = c
	return best


func _nearest_threat(radius: float) -> Dinosaur:
	var my_r := Game.map.region_of(cell())
	var nearest: Dinosaur
	var best := radius * radius
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.is_carnivore() or d.state != State.HUNT:
			continue
		var distance := position.distance_squared_to(d.position)
		if distance < best and my_r >= 0 and Game.map.region_of(d.cell()) == my_r:
			nearest = d
			best = distance
	return nearest


## Only a direct sighting starts an alarm, so it cannot echo around the herd.
func _warn_herd(threat: Dinosaur) -> void:
	var r := Game.map.region_of(cell())
	for d in Game.dinosaurs:
		if d == self or d.species != species or d.dead or d.carried or d.state in [State.FLEE, State.SLEEP, State.RAMPAGE]:
			continue
		if d.growth > 0.7 and float(d.data["defense"]) >= 20.0:
			continue
		if position.distance_squared_to(d.position) < 12.0 * 12.0 and Game.map.region_of(d.cell()) == r:
			d._flee_from(threat.position)


func _flee_from(from: Vector3) -> void:
	var map := Game.map
	var my := cell()
	var r := map.region_of(my)
	var away := Vector3(position.x - from.x, 0, position.z - from.z).normalized()
	for dist: int in [12, 8, 5]:
		var c := my + Vector2i(roundi(away.x * dist), roundi(away.z * dist))
		if map.region_of(c) == r and _route_to(c):
			state = State.FLEE
			return
	var best := ParkMap.NO_CELL
	var best_score := -INF
	for k in 16:
		var c := my + Vector2i(randi_range(-12, 12), randi_range(-12, 12))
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


# --- Actions -----------------------------------------------------------------

func _act(dt: float) -> void:
	var map := Game.map
	match state:
		State.TO_FOOD:
			if _food_kind not in ["browse", "graze"] and (_target == null or not is_instance_valid(_target)):
				state = State.IDLE
				return
			if _route.is_empty():
				if cell() != _goal_cell and _food_kind not in ["carcass", "goat"]:
					state = State.IDLE
					return
				if _food_kind == "browse" and not _can_browse():
					state = State.IDLE
					return
				if _food_kind in ["carcass", "goat"] and _flat_dist(_target.position) > (6.0 if _food_kind == "carcass" else 2.0 + 3.4 * size()):
					if not _route_to(_target.cell()):
						state = State.IDLE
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
				"carcass":
					if _target == null or not is_instance_valid(_target) or _target.carcass <= 0.0:
						state = State.IDLE
						return
					if _feeds_at_kill():
						bite *= 8.0 / MEAL_TIME
					_target.carcass -= bite
					hunger -= bite * 1.2
					if swims():
						fish_balance = maxf(fish_balance - bite * 1.2 * stomach(), -food_per_day())
				"goat":
					if _target == null or not is_instance_valid(_target) or not (_target is Stock) or _target.meat <= 0.0:
						state = State.IDLE
						_target = null
						return
					var goat := _target as Stock
					# A full stomach in about ten seconds, or as much as is left (in
					# a park it takes its time over a kill: MEAL_TIME).
					var kg := minf(minf(stomach() * dt / (MEAL_TIME if _feeds_at_kill() else 10.0), goat.meat), hunger * stomach())
					goat.meat -= kg
					eat_kg(kg)
					if swims():
						fish_balance = maxf(fish_balance - kg, -food_per_day())
				"feeder":
					if not is_instance_valid(_target) or _target.is_queued_for_deletion():
						state = State.IDLE
						return
					hunger -= bite * 1.5
				"browse":
					if not _can_browse():
						state = State.IDLE
						return
					if Game.reserve:
						if not _strip(_browse_tree, dt):
							return
					else:
						hunger -= bite * (GIANT_BITE if map.is_giant(_browse_tree) else 0.8)
				"graze":
					if not _crop(cell(), dt):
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
			if Game.reserve:
				# A chase that is not won in time is given up, and it rests.
				_hunt_t += dt
				if _hunt_t > Wildlife.CHASE:
					state = State.IDLE
					_target = null
					_route.clear()
					_hunt_rest = Wildlife.HUNT_REST
					return
			var reach := 3.4 * size() + 1.2
			if _target is Dinosaur:
				reach += (_target as Dinosaur).bulk() * 1.5
			if _flat_dist(_target.position) < reach and clear_ground_to(_target.position):
				_route.clear()
				_face(_target.position)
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
			else:
				_repath -= dt
				if _repath <= 0.0 or _route.is_empty():
					_repath = 0.7
					if not _route_to(map.world_to_cell(_target.position)):
						state = State.IDLE
						_target = null
		State.FLEE:
			if _route.is_empty():
				state = State.IDLE
		State.RAMPAGE:
			_timer -= dt
			if _timer <= 0.0 or map.edge_hp(_target_edge) <= 0.0:
				state = State.IDLE
				return
			if _route.is_empty():
				_face(map.edge_midpoint(_target_edge))
				var dmg := (30.0 if is_carnivore() else 15.0) * bulk()
				if needs_high_fence() and map.edge_kind(_target_edge) == ParkMap.FENCE_BASIC:
					dmg *= 4.0
				if map.damage_fence(_target_edge, dmg * dt):
					Game.post("%s broke through a fence!" % display_name, "alert")
					comfort = minf(1.0, comfort + 0.2)
					state = State.IDLE
		_:
			routine.act(dt)


## A reserve: eats from the pasture at `c` (Livestock.pasture, the grass the
## goats and pigs share), a full stomach in about twenty seconds. False once
## the patch is bare: it looks for better ground.
func _crop(c: Vector2i, dt: float) -> bool:
	var kg := minf(stomach() * dt / 20.0, hunger * stomach())
	var got: float = Game.livestock.graze(c, kg / Wildlife.PASTURE_KG) * Wildlife.PASTURE_KG
	eat_kg(got)
	if got < kg * 0.3:
		state = State.IDLE
		return false
	return true


## Leaves off the tree at `c`, as `_crop` takes grass.
func _strip(c: Vector2i, dt: float) -> bool:
	var kg := minf(stomach() * dt / 20.0, hunger * stomach())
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
	_roar_t = randf_range(0.0, 1.5)
	# The fitter one and the one that has won before has the edge. Luck too.
	_edge = randf_range(0.75, 1.25) * lerpf(0.8, 1.0, health) * (1.0 + 0.05 * mini(wins, 4)) * life_factor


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
		foe.health -= float(data["attack"]) * Wildlife.FIGHT_HIT * _edge * dt / foe.max_health()
		_roar_t -= dt
		if _roar_t <= 0.0:
			_roar_t = randf_range(2.5, 5.0)
			model.roar()
			Audio.contact_call(self)
		if foe.health <= 0.0:
			foe.die("a fight with %s" % display_name)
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
	return here == _browse_tree or (here.distance_squared_to(_browse_tree) <= 2 and map.can_step(here, _browse_tree))


## Face the water at the actual shoreline, including after terrain or fence edits.
func _drinking_edge() -> Vector2i:
	var here := cell()
	for dir in ParkMap.DIRS4:
		var water := here + dir
		if Game.map.is_water(water) and Game.map.fence_between(here, water) <= 0.0 \
				and not (Game.reserve and Game.map.is_sea(water)):
			return water
	return ParkMap.NO_CELL


func take_damage(amount: float, attacker: Node) -> void:
	if dead:
		return
	health -= amount / max_health()
	if health <= 0.0:
		var who: String = attacker.get("display_name") if attacker != null else "an attack"
		die("killed by %s" % who)
		return
	if state == State.SLEEP:
		return
	var defense := float(data["defense"]) * lerpf(0.3, 1.0, growth)
	if attacker is Dinosaur:
		var foe := attacker as Dinosaur
		_look = foe.position
		if defense > 0.0:
			# Hits back: scaled so a second of defense answers a second of attack.
			foe.take_damage(defense * amount / maxf(1.0, float(foe.data["attack"])), self)
		if not is_carnivore() and state != State.FLEE and defense < 20.0:
			_flee_from(foe.position)


## The helicopter's gun on it (Matt, 2026-12-09: anything can be shot).
func shot(amount: float) -> void:
	if dead:
		return
	health -= amount / max_health()
	if health <= 0.0:
		die("shot from the helicopter")


func die(reason: String) -> void:
	if dead:
		return
	dead = true
	state = State.DEAD
	health = 0.0
	sick = false
	cause_of_death = reason
	carcass = max_health() / 100.0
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
	if not map.in_bounds(c):
		return false
	var from := map.nearest_walkable(cell(), 3)
	if from == ParkMap.NO_CELL:
		return false
	var ids := map.dino_graph.get_id_path(map.idx_v(from), map.idx_v(c))
	if ids.is_empty():
		return false
	_route.clear()
	var last := ids.size() - 1
	for k in ids.size():
		var p := map.cell_center(map.cell_of(int(ids[k])))
		if k > 0 and k < last:
			p += Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
		_route.append(p)
	if _route.size() > 1:
		_route.pop_front()
	_route_version = map.graph_version
	_goal_cell = c
	return true


## How much room this animal takes up on the ground: about half its length (meters).
## How far the head tips up and down to look at something, and how far off
## a guest, a vehicle and a helicopter in the air catch its eye (meters).
const GAZE_UP := 0.55
const GAZE_DOWN := 0.4
const GAZE_GUEST := 28.0
const GAZE_VEHICLE := 45.0
const GAZE_HELI := 110.0
var _gaze: Node3D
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
	var p := _gaze.position
	if p.distance_squared_to(position) > GAZE_HELI * GAZE_HELI:
		_gaze = null
		return Vector3.INF
	return p + Vector3(0, 1.6, 0)


## The likeliest thing to look at: a helicopter in the air, the owner on
## foot, a vehicle on the move, else the nearest guest.
func _interest() -> Node3D:
	if Game.medical != null:
		for h in Game.medical.helis:
			if is_instance_valid(h) and h.position.y - position.y > 6.0 and h.position.distance_to(position) < GAZE_HELI:
				return h
	var pl := Game.player
	if pl != null and pl.rig != null and pl.rig.mode != "orbit" and pl.busy == "" and pl.position.distance_to(position) < GAZE_GUEST:
		return pl
	var best: Node3D = null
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


## Finds the animals it is about to walk into (a few times a second): `_shy`
## points away from them, longer the more they overlap. Its prey, its meal
## and whatever else it is making for do not count.
func _look_out() -> void:
	_shy = Vector2.ZERO
	var mine := girth()
	var f := Engine.get_process_frames()
	if f - _near_frame >= 6 or f < _near_frame:
		# Where everyone stands, in squares of NEAR_CELL meters, made again
		# every few frames: looking at every animal from every animal was
		# the second dearest thing they did.
		_near_frame = f
		_near.clear()
		for o in Game.dinosaurs:
			if o.dead or o.carried:
				continue
			var key := Vector2i(floori(o.position.x / NEAR_CELL), floori(o.position.z / NEAR_CELL))
			if _near.has(key):
				(_near[key] as Array).append(o)
			else:
				_near[key] = [o]
	var kx := floori(position.x / NEAR_CELL)
	var kz := floori(position.z / NEAR_CELL)
	for gz in range(kz - 1, kz + 2):
		for gx in range(kx - 1, kx + 2):
			var here: Variant = _near.get(Vector2i(gx, gz))
			if here == null:
				continue
			for other: Variant in here:
				# The squares outlive an animal by a few frames, and a park by a reload.
				if not is_instance_valid(other):
					continue
				var o := other as Dinosaur
				if o == self or o == _target or o.dead or o.carried or o.is_queued_for_deletion():
					continue
				var dx := position.x - o.position.x
				var dz := position.z - o.position.z
				var room := (mine + o.girth()) * 1.1
				if absf(dx) > room or absf(dz) > room:
					continue
				var d := sqrt(dx * dx + dz * dz)
				if d >= room:
					continue
				if d < 0.05:
					var a := float(get_instance_id() % 628) * 0.01
					dx = cos(a)
					dz = sin(a)
					d = 1.0
				_shy += Vector2(dx, dz) / d * (1.0 - minf(d, room) / room)
	_shy = _shy.limit_length(1.0)


## Squares for `_look_out`: wider than two of the biggest animals side by side.
const NEAR_CELL := 8.0
static var _near := {}
static var _near_frame := -100


## A frame's movement, in steps short enough that it steers and reaches its
## waypoints as it would at a good frame rate (at game speed 4 a slow frame is
## half a second: a running animal used to overshoot every corner).
func _move(dt: float) -> void:
	var left := dt
	while left > 0.0:
		var h := minf(left, STEER / maxf(_speed, 3.0))
		left -= h
		_move_step(h)


func _move_step(dt: float) -> void:
	var map := Game.map
	var want := 0.0
	_shy_t -= dt
	if _shy_t <= 0.0:
		_shy_t = 0.25
		_look_out()
	if _route.is_empty() and _speed < 0.01 and _shy == Vector2.ZERO:
		rotation.y = _heading
		return   # standing still with room round it: nothing to move
	if not _route.is_empty():
		if _route_version != map.graph_version and not _route_to(_goal_cell):
			_route.clear()
	if not _route.is_empty():
		var tgt := _route[0]
		var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
		var dist := to.length()
		if dist < 0.8:
			_route.pop_front()
		else:
			var run := state == State.HUNT or state == State.FLEE or state == State.FIGHT
			want = float(data["run_speed"]) if run else float(data["walk_speed"])
			if run and Game.reserve:
				want = Wildlife.run_speed(species, want)
			if run:
				want *= pace
			want *= lerpf(0.6, 1.0, growth) * (0.6 if sick else 1.0)
			# Steers round animals in its way instead of walking through them,
			# and slows while it is close to one ahead.
			var aim := Vector2(to.x, to.z) / dist
			if _shy != Vector2.ZERO and not run:
				var ahead := -_shy.dot(aim)   # > 0: they are in front
				aim = (aim + _shy * 1.4).normalized()
				want *= 1.0 - 0.5 * clampf(ahead, 0.0, 1.0)
			var diff := wrapf(atan2(aim.x, aim.y) - _heading, -PI, PI)
			# Big animals come round slowly; a running one swings wider.
			var agility := clampf(3.4 - girth() * 0.55, 1.5, 3.2) * (0.8 if run else 1.0)
			_heading += clampf(diff, -agility * dt, agility * dt)
			var fwd := Vector3(sin(_heading), 0, cos(_heading))
			want *= maxf(0.15, fwd.dot(to / dist))
	elif _shy.length() > 0.3 and state in [State.IDLE, State.WATCH, State.GREET]:
		# Standing on top of another: turn away and take a few steps clear.
		var diff := wrapf(atan2(_shy.x, _shy.y) - _heading, -PI, PI)
		_heading += clampf(diff, -2.0 * dt, 2.0 * dt)
		if absf(diff) < 1.0:
			want = float(data["walk_speed"]) * 0.5
	# Weight: a big animal gathers way slowly and takes longer to pull up, and
	# a walking one eases down as it comes to the end of its route instead of
	# stopping dead (a runner keeps its pace to the last: it has prey to reach).
	var gain := quickness()
	var brake := maxf(gain * BRAKE, 2.0) if gain < QUICK_MOST else gain
	if want > 0.0 and _route.size() == 1 and state not in [State.HUNT, State.FLEE, State.FIGHT]:
		var last := _route[0]
		var room := maxf(0.0, Vector2(last.x - position.x, last.z - position.z).length() - 0.8)
		want = minf(want, sqrt(2.0 * brake * room) + 0.35)
	_speed = move_toward(_speed, want, (gain if want > _speed else brake) * dt)
	if _speed > 0.01:
		# In strides of under half a cell, each checked: at a fast game speed
		# or in a slow frame one frame's run is longer than a cell, and a
		# single check from end to end let a running animal through a fence
		# it never touched.
		var fwd := Vector3(sin(_heading), 0, cos(_heading))
		var left := _speed * dt
		while left > 0.0:
			var stride := minf(left, STRIDE)
			left -= stride
			var np := position + fwd * stride
			if not _may_step(cell(), map.world_to_cell(np)):
				_speed = 0.0
				_route.clear()
				break
			position = np
	position.y = map.road_y(position.x, position.z)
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
func clear_ground_to(p: Vector3) -> bool:
	var steps := ceili(_flat_dist(p) / (Game.CELL * 0.45))
	var last := cell()
	for i in range(1, steps + 1):
		var next := Game.map.world_to_cell(position.lerp(p, float(i) / steps))
		if last != next and not Game.map.can_step(last, next):
			return false
		last = next
	return true


func turn_toward(p: Vector3, dt: float) -> void:
	_look = p
	var diff := wrapf(atan2(p.x - position.x, p.z - position.z) - _heading, -PI, PI)
	_heading += clampf(diff, -1.6 * dt, 1.6 * dt)


func _face(p: Vector3) -> void:
	var to := p - position
	if Vector2(to.x, to.z).length() > 0.1:
		_heading = atan2(to.x, to.z)
		rotation.y = _heading


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()
