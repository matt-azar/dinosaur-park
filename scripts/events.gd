class_name Events
extends Node
## Weather (clear, cloudy, storm, with lightning that damages fences),
## dinosaur illness, and the park's objectives.
##
## Storms are rare (about one every nine or ten days, never in the first two
## days and never within STORM_GAP_DAYS of the last) and come in three
## strengths, set by `severity`:
##   rain shower   (below SHOWER_MAX): wet and gray, but nobody minds;
##   storm         guests want shelter, fewer arrive, dinosaurs are uneasy,
##                 the odd lightning strike weakens a fence;
##   severe storm  (SEVERE_MIN and up): longer, with frequent, harder strikes.
## `storm` eases toward the severity, so code that asks `storm > 0.5` ("is it
## bad enough to matter?") is false all through a shower.
##
## The season (`Season`, 2026-12-13) moves the odds: cloudy spells and storms
## come more often in the wet season and less in the dry (`STORM_CHANCE` and
## the chance of clouds scaled by `Season.rate()`, so the year as a whole has
## about as many storms as before), and severe storms come only in the wet.
## Events also browns the grass for the dry season (`Season.paint`) and posts
## the turn of each season, once a second on the tick, in parks and reserves.

const STORM_CHANCE := 0.3       # that a cloudy spell turns to rain, when one is allowed
const STORM_GAP_DAYS := 2       # clear days guaranteed after a storm
const FIRST_STORM_DAY := 2
const SHOWER_MAX := 0.5
const SEVERE_MIN := 0.85
const CLOUDY_CHANCE := 0.65     # that a clear spell clouds over: +- CLOUDY_SWING with the season
const CLOUDY_SWING := 0.2

var weather := "clear"
var severity := 0.0  # strength of the current (or coming) storm, 0.3..1
var storm := 0.0     # 0..1, eased storm intensity (drives visuals and behavior)
var cloud := 0.0     # 0..1, eased overcast
var flash := 0.0     # lightning flash brightness, fades in real time
var completed := {}  # objective id -> true

var _left := 200.0
var _next := "clear"
var _last_storm_day := -100
var _warned := false
var _bolt := 6.0
var _ill_t := 10.0
var _obj_t := 2.0
var _season_t := 0.0
var _wet := -1       # the season last seen, 1 wet, 0 dry, -1 not yet (not saved: a load posts nothing)
## The weather, the lightning, illness and breakdowns draw from a generator
## of their own, seeded from the run (not the global one, which code that
## runs every frame draws from too).
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = Sim.seed_of("events")
	_left = rng.randf_range(220.0, 380.0)
	_next = "cloudy"
	Sim.register("events", self)
	Season.paint()


func to_dict() -> Dictionary:
	return {"weather": weather, "left": _left, "next": _next, "completed": completed.keys(),
		"severity": severity, "last_storm_day": _last_storm_day}


func from_dict(d: Dictionary) -> void:
	weather = String(d.get("weather", "clear"))
	_left = float(d.get("left", 200.0))
	_next = String(d.get("next", "clear"))
	completed.clear()
	for id: String in d.get("completed", []):
		completed[id] = true
	severity = float(d.get("severity", 0.7))
	_last_storm_day = int(d.get("last_storm_day", -100))
	storm = severity if weather == "storm" else 0.0
	cloud = 0.0 if weather == "clear" else 1.0
	Season.paint()


func weather_name() -> String:
	if weather == "storm":
		return storm_name().capitalize()
	return weather.capitalize()


## What to call a storm of the current severity.
func storm_name() -> String:
	return "rain shower" if severity < SHOWER_MAX else ("severe storm" if severity >= SEVERE_MIN else "storm")


## True while the weather is bad enough to bother guests and animals.
func is_stormy() -> bool:
	return storm > 0.5


func force_storm(duration := 60.0, strength := 0.75) -> void:
	weather = "storm"
	severity = strength
	_left = duration
	_next = "cloudy"
	_last_storm_day = Game.day
	_announce_storm()


## Picks how strong the next storm will be: half are only showers, about one
## in eight is severe.
## Severe storms come only in the wet season: in the dry one an ordinary
## storm comes instead.
func _roll_severity() -> float:
	var r := rng.randf()
	if r < 0.5:
		return rng.randf_range(0.3, 0.45)
	if r < 0.87 or not Season.wet():
		return rng.randf_range(0.6, 0.8)
	return rng.randf_range(0.9, 1.0)


func _announce_storm() -> void:
	if severity < SHOWER_MAX:
		Game.post("A rain shower is passing over the park.", "info", true)
	elif severity >= SEVERE_MIN:
		Game.post("A severe storm has hit the park! Expect lightning damage to fences.", "alert")
	else:
		Game.post("A storm has hit the park!", "warn")


## The lightning's flash fades in real time: drawing only.
func draw_frame(delta: float, _alpha: float) -> void:
	if flash > 0.0:
		flash = maxf(0.0, flash - delta * 4.0)


## On the tick (slot "events"; 2026-12-12, docs/perf/tick-rest.md).
func sim_tick(dt: float) -> void:
	_left -= dt
	if _next == "storm" and not _warned and _left < 25.0 and severity >= SHOWER_MAX:
		_warned = true
		Game.post("A %s is approaching." % storm_name() if Game.reserve else "A %s is approaching. Guests will want shelter." % storm_name(), "warn", Game.reserve)
	if _left <= 0.0:
		_advance_weather()
	_season_t -= dt
	if _season_t <= 0.0:
		_season_t += 1.0
		_season()
	storm = move_toward(storm, severity if weather == "storm" else 0.0, dt / 8.0)
	cloud = move_toward(cloud, 0.0 if weather == "clear" else 1.0, dt / 10.0)
	if weather == "storm" and storm > 0.55:
		_bolt -= dt
		if _bolt <= 0.0:
			# Lightning comes thick and fast in a severe storm, now and then in an ordinary one.
			_bolt = rng.randf_range(5.0, 11.0) * (0.6 if severity >= SEVERE_MIN else 1.6)
			_lightning()
	if not Game.has(&"park_events"):
		return   # weather only: no vets, no machines, no objectives
	_ill_t -= dt
	if _ill_t <= 0.0:
		_ill_t = 10.0
		_roll_illness(10.0)
		_roll_breakdowns(10.0)
		_check_litter()
	_obj_t -= dt
	if _obj_t <= 0.0:
		_obj_t = 2.0
		_check_objectives()


## The grass's color for the season, and a notice when a new season begins.
func _season() -> void:
	Season.paint()
	var wet := 1 if Season.wet() else 0
	if _wet >= 0 and wet != _wet:
		Game.post(Season.news(), "info")
	_wet = wet


func _advance_weather() -> void:
	var was := weather
	weather = _next
	_warned = false
	match weather:
		"clear":
			_left = rng.randf_range(160.0, 400.0)
			_next = "cloudy" if rng.randf() < CLOUDY_CHANCE + CLOUDY_SWING * Season.swing() else "clear"
		"cloudy":
			_left = rng.randf_range(60.0, 140.0)
			# No storms in a new park's first days, and a good spell of calm after each one.
			var allowed := was != "storm" and Game.day >= FIRST_STORM_DAY and Game.day - _last_storm_day > STORM_GAP_DAYS
			_next = "storm" if allowed and rng.randf() < STORM_CHANCE * Season.rate() else "clear"
			if _next == "storm":
				severity = _roll_severity()
		"storm":
			_left = rng.randf_range(40.0, 70.0) * (1.5 if severity >= SEVERE_MIN else 1.0)
			_next = "cloudy"
			_last_storm_day = Game.day
			_announce_storm()
	if was == "storm" and severity >= SHOWER_MAX:
		Game.post("The storm has passed.", "good")


func _lightning() -> void:
	flash = 1.0
	for d in Game.dinosaurs:
		d.thunder()
	var severe := severity >= SEVERE_MIN
	if rng.randf() > (0.5 if severe else 0.25):
		return
	var edges := Game.map.all_fence_edges()
	if edges.is_empty():
		return
	var e: Vector3i = edges[rng.randi() % edges.size()]
	# A strike weakens a sound fence; it takes a second strike on the same
	# section (or an angry dinosaur) to break through.
	var rangers := Game.count_buildings("maintenance") > 0
	if Game.map.damage_fence(e, rng.randf_range(120.0, 260.0) * (1.3 if severe else 0.8)):
		Game.post("Lightning destroyed a section of fence!", "alert")
		if not rangers:
			Game.post("With no Maintenance Workshop, nobody will fix it: drag the Fence tool over the gap to rebuild it.", "warn")
	elif not rangers:
		Game.post("Lightning damaged a fence. Drag the Fence tool along it to repair it ($%d a section), or build a Maintenance Workshop." % Game.REPAIR_COST, "warn")


## Busy buildings wear out: each has about a 1-in-4 chance a day of breaking
## down, up to more than three times that if it's been used heavily since it
## was last fixed.
func _roll_breakdowns(seconds: float) -> void:
	for b in Game.buildings:
		if b.broken or not b.can_break():
			continue
		var per_day := 0.24 + minf(0.6, (b.customers - b.customers_at_fix) * 0.006)
		if rng.randf() < per_day * seconds / Game.DAY_LENGTH:
			b.set_broken(true)
			if Game.staff.employed("maintenance") > 0:
				# The mechanics have it in hand: no pop-up.
				Game.post("The %s has broken down. A mechanic is on the way." % b.display_name(), "warn", true)
			elif Game.count_buildings("maintenance") > 0:
				Game.post("The %s has broken down and you employ no mechanics. Hire some in the Staff window, or click it to call a contractor." % b.display_name(), "warn")
			else:
				Game.post("The %s has broken down. Build a Maintenance Workshop, or click it to call a contractor." % b.display_name(), "warn")


var _litter_warned_day := 0


func _check_litter() -> void:
	var stats := Game.map.litter_stats()
	if stats.y > 0.12 and _litter_warned_day != Game.day:
		_litter_warned_day = Game.day
		var can := Game.staff.cleaning_capacity()
		var hired := Game.staff.employed("cleaning")
		var cap := Game.staff.capacity("cleaning")
		if cap > 0 and hired < cap:
			Game.post("The cleaners can't keep up: %d guests, and your %d cleaners manage about %d. You employ %d of the %d your huts can take: hire more in the Staff window." % [Game.visitors.size(), Game.staff.cleaners.size(), can, hired, cap], "warn")
		elif Game.count_buildings("cleaning") == 0:
			Game.post("The bins are overflowing: %d guests is more than a park without cleaners can cope with (about %d). Build a Cleaning Hut." % [Game.visitors.size(), can], "warn")
		else:
			Game.post("The cleaners can't keep up: %d guests, and your %d cleaners manage about %d. Build another Cleaning Hut." % [Game.visitors.size(), Game.staff.cleaners.size(), can], "warn")


func _roll_illness(seconds: float) -> void:
	for d in Game.dinosaurs:
		if d.dead or d.sick:
			continue
		var per_day := 0.06 * (2.0 - d.genome) * (1.6 - d.comfort) * (1.5 if storm > 0.5 else 1.0)
		if rng.randf() < per_day * seconds / Game.DAY_LENGTH:
			start_illness(d)


## A busy crew will take the job in turn. Only warn when the player has to act.
static func start_illness(d: Dinosaur) -> void:
	if d.dead or d.sick:
		return
	d.sick = true
	if Game.staff.employed("ranger") > 0 and Game.staff.ranger_reaches(d.cell()):
		Game.post("%s is sick. The rangers will treat it." % d.display_name, "warn", true)
	else:
		Game.post("%s is sick. A ranger can treat it." % d.display_name, "warn")


# --- Objectives --------------------------------------------------------------

func objective_done(id: String) -> bool:
	return completed.has(id)


func _is_met(id: String) -> bool:
	match id:
		"open":
			return Game.map.in_bounds(Game.map.entrance_cell)
		"first_dino":
			return Game.alive_dinosaurs() >= 1
		"guests30":
			return Game.visitors.size() >= 30
		"guests100":
			return Game.visitors.size() >= 100
		"expedition":
			return Game.research != null and Game.research.completed >= 1
		"tech1":
			return Game.research != null and Game.research.projects_done >= 1
		"species3":
			return Game.species_on_show(true).size() >= 3
		"species6":
			return Game.species_on_show(true).size() >= 6
		"species_all":
			return Game.species_on_show(true).size() >= Game.SPECIES.size()
		"rating3":
			return Game.rating_counts(3.0, 20)
		"rating45":
			return Game.rating_counts(4.5, 40)
		"profit5k":
			return Game.last_profit >= 10000
	return false


## How far a goal has come, for the Goals window's bar: [now, target, unit
## text], or [] for a goal that is done or not done with nothing between.
func objective_progress(id: String) -> Array:
	var shown := Game.species_on_show(true).size()
	match id:
		"guests30":
			return [Game.visitors.size(), 30, "guests"]
		"guests100":
			return [Game.visitors.size(), 100, "guests"]
		"species3":
			return [shown, 3, "species"]
		"species6":
			return [shown, 6, "species"]
		"species_all":
			return [shown, Game.SPECIES.size(), "species"]
		"rating3":
			return [Game.rating, 3.0, "stars"]
		"rating45":
			return [Game.rating, 4.5, "stars"]
		"profit5k":
			return [maxi(0, Game.last_profit), 10000, "profit"]
	return []


func _check_objectives() -> void:
	for o in Game.OBJECTIVES:
		var id: String = o["id"]
		if completed.has(id) or not _is_met(id):
			continue
		completed[id] = true
		if int(o["reward"]) <= 0:
			# The opening has its own message; nothing to say in a park loaded already open.
			continue
		Game.earn(int(o["reward"]), "Rewards")
		# The goal line is no longer on the screen: say what comes next here.
		var next := ""
		for n in Game.OBJECTIVES:
			if not completed.has(n["id"]):
				next = " Next goal: %s." % n["text"]
				break
		Game.post("Objective complete: %s. Reward $%d.%s" % [o["text"], o["reward"], next], "good")
