class_name Events
extends Node
## Weather (clear, cloudy, storm, with lightning that damages fences),
## dinosaur illness, and the park's objectives.

var weather := "clear"
var storm := 0.0     # 0..1, eased storm intensity (drives visuals and behaviour)
var cloud := 0.0     # 0..1, eased overcast
var flash := 0.0     # lightning flash brightness, fades in real time
var completed := {}  # objective id -> true

var _left := 200.0
var _next := "clear"
var _warned := false
var _bolt := 6.0
var _ill_t := 10.0
var _obj_t := 2.0


func _ready() -> void:
	_left = randf_range(220.0, 380.0)
	_next = "cloudy"


func to_dict() -> Dictionary:
	return {"weather": weather, "left": _left, "next": _next, "completed": completed.keys()}


func from_dict(d: Dictionary) -> void:
	weather = String(d.get("weather", "clear"))
	_left = float(d.get("left", 200.0))
	_next = String(d.get("next", "clear"))
	completed.clear()
	for id: String in d.get("completed", []):
		completed[id] = true
	storm = 1.0 if weather == "storm" else 0.0
	cloud = 0.0 if weather == "clear" else 1.0


func weather_name() -> String:
	return weather.capitalize()


func force_storm(duration := 60.0) -> void:
	weather = "storm"
	_left = duration
	_next = "cloudy"
	Game.post("A storm has hit the park!", "warn")


func _process(delta: float) -> void:
	flash = maxf(0.0, flash - delta * 4.0)
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	_left -= dt
	if _next == "storm" and not _warned and _left < 25.0:
		_warned = true
		Game.post("A storm is approaching. Guests will want shelter.", "warn")
	if _left <= 0.0:
		_advance_weather()
	storm = move_toward(storm, 1.0 if weather == "storm" else 0.0, dt / 8.0)
	cloud = move_toward(cloud, 0.0 if weather == "clear" else 1.0, dt / 10.0)
	if weather == "storm" and storm > 0.6:
		_bolt -= dt
		if _bolt <= 0.0:
			_bolt = randf_range(5.0, 11.0)
			_lightning()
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


func _advance_weather() -> void:
	var was := weather
	weather = _next
	_warned = false
	match weather:
		"clear":
			_left = randf_range(160.0, 400.0)
			_next = "cloudy" if randf() < 0.65 else "clear"
		"cloudy":
			_left = randf_range(60.0, 140.0)
			# No storms on the first day, to give a new park time to settle.
			_next = "storm" if was != "storm" and Game.day > 1 and randf() < 0.4 else "clear"
		"storm":
			_left = randf_range(45.0, 80.0)
			_next = "cloudy"
			Game.post("A storm has hit the park!", "warn")
	if was == "storm":
		Game.post("The storm has passed.", "good")


func _lightning() -> void:
	flash = 1.0
	if randf() > 0.4:
		return
	var edges := Game.map.all_fence_edges()
	if edges.is_empty():
		return
	var e: Vector3i = edges[randi() % edges.size()]
	# A strike weakens a sound fence; it takes a second strike on the same
	# section (or an angry dinosaur) to break through.
	var rangers := Game.count_buildings("maintenance") > 0
	if Game.map.damage_fence(e, randf_range(120.0, 260.0)):
		Game.post("Lightning destroyed a section of fence!", "alert")
		if not rangers:
			Game.post("With no Maintenance Workshop, nobody will fix it: drag the Fence tool over the gap to rebuild it.", "warn")
	elif not rangers:
		Game.post("Lightning damaged a fence. Drag the Fence tool along it to repair it ($%d a section), or build a Maintenance Workshop." % Game.REPAIR_COST, "warn")


## Busy buildings wear out: each has about a 1-in-4 chance a day of breaking
## down, more if it's been used heavily since it was last fixed.
func _roll_breakdowns(seconds: float) -> void:
	for b in Game.buildings:
		if b.broken or not b.can_break():
			continue
		var per_day := 0.12 + minf(0.3, (b.customers - b.customers_at_fix) * 0.003)
		if randf() < per_day * seconds / Game.DAY_LENGTH:
			b.set_broken(true)
			if Game.count_buildings("maintenance") > 0:
				Game.post("The %s has broken down. A mechanic is on the way." % b.display_name(), "warn")
			else:
				Game.post("The %s has broken down. Build a Maintenance Workshop, or click it to call a contractor." % b.display_name(), "warn")


var _litter_warned_day := 0


func _check_litter() -> void:
	var stats := Game.map.litter_stats()
	if stats.y > 0.12 and _litter_warned_day != Game.day:
		_litter_warned_day = Game.day
		if Game.count_buildings("cleaning") == 0:
			Game.post("Litter is piling up on the paths and guests don't like it. Build a Cleaning Hut.", "warn")
		else:
			Game.post("The cleaners can't keep up with the litter. Build another Cleaning Hut.", "warn")


func _roll_illness(seconds: float) -> void:
	for d in Game.dinosaurs:
		if d.dead or d.sick:
			continue
		var per_day := 0.03 * (2.0 - d.genome) * (1.6 - d.comfort) * (1.5 if storm > 0.5 else 1.0)
		if randf() < per_day * seconds / Game.DAY_LENGTH:
			d.make_sick()


# --- Objectives --------------------------------------------------------------

func objective_done(id: String) -> bool:
	return completed.has(id)


func _is_met(id: String) -> bool:
	match id:
		"first_dino":
			return Game.alive_dinosaurs() >= 1
		"guests30":
			return Game.visitors.size() >= 30
		"guests100":
			return Game.visitors.size() >= 100
		"expedition":
			return Game.research != null and Game.research.completed >= 1
		"species3":
			return Game.species_on_show().size() >= 3
		"species6":
			return Game.species_on_show().size() >= 6
		"species_all":
			return Game.species_on_show().size() >= Game.SPECIES.size()
		"rating3":
			return Game.feedback.size() >= 20 and Game.rating >= 3.0
		"rating45":
			return Game.feedback.size() >= 40 and Game.rating >= 4.5
		"profit5k":
			return Game.last_profit >= 5000
	return false


func _check_objectives() -> void:
	for o in Game.OBJECTIVES:
		var id: String = o["id"]
		if completed.has(id) or not _is_met(id):
			continue
		completed[id] = true
		Game.earn(int(o["reward"]), "Rewards")
		Game.post("Objective complete: %s. Reward $%d." % [o["text"], o["reward"]], "good")
