class_name Titan
extends Node3D
## The island's legend, an easter egg: on about one day in a thousand a white
## tyrannosaur over thirty feet tall comes out of an empty corner of the map,
## charges the park, tears open the tyrannosaurs' exhibits, tramples fences,
## trees, some of the other dinosaurs and some guests, wrecks a few buildings
## (they stand, broken down, for the mechanics), and after a few in-game hours
## walks back to where it came from and is gone.
##
## It is not a Dinosaur and not in `Game.dinosaurs`: nothing can dart, treat,
## carry or select it. One node (`Game.titan`) lives in every park and does
## nothing until `summon()`; the model (one skinned mesh, the Tyrannosaurus's,
## with its own white material) exists only while it is here. It walks in
## straight lines over everything, so it needs no pathfinding. Not saved: a
## park loaded in the middle of a visit finds it gone (the damage stays).

enum Mode { AWAY, RAGE, LEAVING, DYING, LAST }  # LAST: beaten on the third day of The Chase, he makes for the headquarters

const NAME := "Moby"
const CHANCE := 0.001          # that it comes, per game day
const HEIGHT := 10.2           # meters to the top of the head: a third of the 100 feet first asked for (Matt, 2026-12-09)
const RUN := 11.0              # m/s
const WALK := 4.5              # the model's walking speed at this size
const TURN := 1.1              # radians a second
## Game-seconds it stays once it has reached the park: a day's 16 hours take
## Game.DAY_LENGTH, so this is a little over three of them.
const STAY := 100.0
const LIMIT := 260.0           # all told, however far it had to come
const FOOT := 3.0              # meters round it that are trampled
const TREAD := 1.8             # fences and trees go down this near its feet
## It flattens at most this share of the park's fence sections (at least
## MIN_FENCES) as it goes; after that it steps over them. An exhibit it has
## come to tear open is opened whatever the count.
const FENCE_SHARE := 0.2
const MIN_FENCES := 24
const SCARE := 50.0            # guests this near run for the gate
const MAX_GUESTS := 8          # guests it strikes at most (most of them live: see Visitor.take_damage)
const MAX_BUILDINGS := 5
const MAX_DINOS := 4           # and never more than a third of the park's other dinosaurs (at least one)
const MAX_HEALTH := 12000.0    # nothing hurts it but the helicopter's gun: about 55 seconds of fire on target (Matt, 2026-12-09)
const LIE := 14.0              # game-seconds its body lies before it is gone
const TINT := Vector3(2.3, 2.5, 3.0)   # the brown hide times this is near white (Matt, 2026-12-09: white, not green)

var display_name := NAME       # read by Dinosaur.take_damage for the cause of death
var mode := Mode.AWAY
var model: DinoModel
var origin := Vector3.ZERO     # where it came from and goes back to
var tally := {"fences": 0, "trees": 0, "buildings": 0, "dinosaurs": 0, "guests": 0, "freed": 0}
var visits := 0
var health := MAX_HEALTH
var kills := 0                 # times it has been shot down (it comes back all the same)
var chase := 0                 # the day of The Chase this visit is (Plot), 0 for any other visit

var _rng := RandomNumberGenerator.new()
var _due := -1.0               # game-seconds until a visit that was rolled this morning
var _goal := Vector3.ZERO
var _kind := ""                # what it is making for: "pen", "dino", "building", "guests", "fence"
var _prey: Dinosaur
var _pen := -1
var _pen_edge := ParkMap.NO_EDGE
var _heading := 0.0
var _speed := 0.0
var _stay := 0.0
var _age := 0.0
var _arrived := false
var _opened := {}              # exhibit regions it has torn open
var _dino_cap := 1
var _fence_cap := MIN_FENCES
var _step := 0
var _tick := 0.0
var _think := 0.0
var _roar_t := 0.0
var _scale := 1.0
var _lie := 0.0
var _half := false
var _flinch := 0.0
var _limit := LIMIT
var _turn_rate := 0.0          # radians a second it turned in its last tick (the model leans into it)
## It steps on the tick (slot "animals", after the dinosaurs) and is drawn
## between its last two places (docs/perf/tick-rest.md).
var _ease := Eased.new(self)


func _ready() -> void:
	# Its own generator, seeded from the run like every simulated one.
	_rng.seed = Animals.run_seed("titan")
	Game.day_started.connect(_on_day)
	Sim.register("animals", self)


func active() -> bool:
	return mode != Mode.AWAY


## Whether a guest standing at `p` should run from it.
func scares(p: Vector3) -> bool:
	return mode != Mode.AWAY and mode != Mode.DYING and Vector2(p.x - position.x, p.z - position.z).length_squared() < SCARE * SCARE


## Only an open park that is not an exercise gets a visit.
func can_come() -> bool:
	if Game.plot != null and Game.plot.active() and Game.plot.stage >= 1:
		return false       # the island's story has begun: he comes only as it says (Plot)
	return mode == Mode.AWAY and Game.exercise == null and Game.map.in_bounds(Game.map.entrance_cell)


func _on_day(_day: int) -> void:
	if can_come() and _due < 0.0 and _rng.randf() < CHANCE:
		# Some time in the morning or afternoon, so it is gone before dark.
		_due = _rng.randf_range(0.08, 0.5) * Game.DAY_LENGTH


## Brings it now (at cell `at`, for pictures; otherwise somewhere empty).
## Returns false if it is here already or finds no ground.
func summon(at := ParkMap.NO_CELL, quiet := false) -> bool:
	if mode != Mode.AWAY:
		return false
	var c := at if Game.map.in_bounds(at) else _empty_cell()
	if c == ParkMap.NO_CELL:
		return false
	var map := Game.map
	origin = map.cell_center(c)
	origin.y = Game.terrain.height_at(origin.x, origin.z)
	position = origin
	for k: String in tally:
		tally[k] = 0
	_opened.clear()
	chase = 0
	_limit = LIMIT
	_stay = STAY
	health = MAX_HEALTH
	_half = false
	_age = 0.0
	_arrived = false
	_prey = null
	_speed = 0.0
	var others := 0
	for d in Game.dinosaurs:
		if not d.dead and d.species != "tyrannosaurus":
			others += 1
	_dino_cap = clampi(others / 3, 1, MAX_DINOS)
	_fence_cap = maxi(MIN_FENCES, int(map.all_fence_edges().size() * FENCE_SHARE))
	_build_model()
	mode = Mode.RAGE
	visits += 1
	_pick()
	_heading = atan2(_goal.x - position.x, _goal.z - position.z)
	rotation.y = _heading
	_roar()
	if Game.plot != null:
		Game.plot.moby_came()
	if quiet:
		return true
	var center := _park_center()
	Game.post("The ground is shaking. Something enormous is coming out of the wilds to the %s: %s, the island's old legend, a white tyrannosaur as tall as a house. No dart will stop it. It will leave when it has had enough, unless the helicopter's gun brings it down first." % [_compass(origin - center), NAME], "alert")
	return true


## A day of The Chase (Plot): he comes with `left` of his health. On the
## first two days he turns for home at two thirds and one third of it. On
## the third he makes for the Park Headquarters first and stays twice as long.
func summon_chase(day: int, left: float) -> bool:
	if not summon(ParkMap.NO_CELL, true):
		return false
	chase = day
	health = clampf(left, 1.0, MAX_HEALTH)
	_half = health <= MAX_HEALTH * 0.5
	if day >= 3:
		_stay = STAY * 2.0
		_limit = LIMIT * 2.0
		for b in Game.buildings:
			if b.type == "park_hq":
				_kind = "building"
				_prey = null
				_pen = -1
				_goal = b.center()
				_heading = atan2(_goal.x - position.x, _goal.z - position.z)
				rotation.y = _heading
	return true


## What his health may not fall under on this visit.
func health_floor() -> float:
	return MAX_HEALTH * (2.0 / 3.0 if chase == 1 else 1.0 / 3.0 if chase == 2 else 0.0)


func _build_model() -> void:
	var data: Dictionary = (Game.SPECIES["tyrannosaurus"] as Dictionary).duplicate()
	data["walk_speed"] = WALK
	model = DinoModel.new()
	add_child(model)
	model.build("tyrannosaurus", data, 0)
	_scale = HEIGHT / maxf(model.head_height(), 0.1)
	model.set_size(_scale)
	model.stride_scale(_scale)
	model.own_hide(TINT, 20.0, 1.8)


## The middle of what has been built (the gate if nothing has).
func _park_center() -> Vector3:
	var map := Game.map
	var sum := map.cell_center(map.entrance_cell)
	var count := 1
	for b in Game.buildings:
		sum += b.center()
		count += 1
	return sum / float(count)


## Dry open ground as far as can be from every building, dinosaur and gate.
func _empty_cell() -> Vector2i:
	var map := Game.map
	var keep: Array[Vector3] = [map.cell_center(map.entrance_cell)]
	for b in Game.buildings:
		keep.append(b.center())
	for d in Game.dinosaurs:
		if not d.dead:
			keep.append(d.position)
	var best := ParkMap.NO_CELL
	var best_d := -1.0
	for k in 300:
		var c := Vector2i(_rng.randi_range(4, map.n - 5), _rng.randi_range(4, map.n - 5))
		if map.is_water(c) or map.building_at(c) != null:
			continue
		var p := map.cell_center(c)
		var near := INF
		for q in keep:
			near = minf(near, Vector2(p.x - q.x, p.z - q.z).length_squared())
		if near > best_d:
			best_d = near
			best = c
	return best


static func _compass(v: Vector3) -> String:
	return ParkMap.compass(v.x, v.z)


func sim_tick(dt: float) -> void:
	if dt <= 0.0:
		return
	if mode == Mode.AWAY:
		if _due >= 0.0:
			_due -= dt
			if _due < 0.0 and can_come():
				summon()
		return
	if mode == Mode.DYING:
		_lie -= dt
		if _lie <= 0.0:
			_gone()
		else:
			_ease.ticked(_heading)
		return
	_age += dt
	_flinch = maxf(0.0, _flinch - dt)
	if _arrived:
		_stay -= dt
	if mode == Mode.RAGE and (_stay <= 0.0 or _age > _limit):
		mode = Mode.LEAVING
		_goal = origin
		_kind = ""
		_roar()
		Game.post("%s has had enough and is heading back the way it came." % NAME, "warn")
	if mode == Mode.RAGE:
		_think -= dt
		if _think <= 0.0:
			_think = 1.0
			_follow()
	_walk(dt)
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.2
		_trample()
	_roar_t -= dt
	if _roar_t <= 0.0 and mode == Mode.RAGE:
		_roar()
	if mode == Mode.LAST:
		var hq := _headquarters()
		if hq == null or _flat(hq.center()) < FOOT + 2.0:
			_wreck(hq)
		else:
			_goal = hq.center()
	elif _flat(_goal) < FOOT:
		if mode == Mode.LEAVING:
			_vanish()
		else:
			_reached()
	_ease.ticked(_heading)


## Between ticks: where it stands and how it faces, eased, its stride and the
## thud and splash of its footfalls.
func draw_frame(delta: float, alpha: float) -> void:
	if mode == Mode.AWAY or model == null:
		return
	var dt := Game.sim_dt(delta)
	if _ease.draw(alpha):
		rotation.y = _ease.yaw(alpha)
	if dt <= 0.0:
		return
	if mode == Mode.DYING:
		model.animate(dt, 0.0, false, 0.0, false)
		return
	model.turn_rate = _turn_rate
	model.animate(dt, _speed / WALK, false, 0.0, false)
	# A footfall: spray in the water and a thud.
	var step := model.step_count()
	if step != _step:
		_step = step
		var side := 1.0 if step % 2 == 0 else -1.0
		var foot := position + Vector3(cos(rotation.y), 0, -sin(rotation.y)) * side * 0.35 * _scale
		if Game.fx != null:
			if position.y < Game.WATER_LEVEL - 0.3:
				Game.fx.splash(Vector3(foot.x, Game.WATER_LEVEL, foot.z), 3.5)
		Audio.at("step_heavy" if step % 2 == 0 else "step_heavy2", foot, 6.0, 0.75)


func _flat(p: Vector3) -> float:
	return Vector2(p.x - position.x, p.z - position.z).length()


func _walk(dt: float) -> void:
	var want := atan2(_goal.x - position.x, _goal.z - position.z)
	var off := wrapf(want - _heading, -PI, PI)
	var turn := clampf(off, -TURN * dt, TURN * dt)
	_heading += turn
	# It slows to turn and eases off on the way home.
	var top := (RUN * 0.75 if mode == Mode.LEAVING and not (chase == 3 and health <= 0.0) else RUN) * clampf(1.2 - absf(off), 0.25, 1.0)
	if _half:
		top *= 0.8          # hurt, it slows
	_speed = move_toward(_speed, top, 9.0 * dt)
	var map := Game.map
	var edge := map.n * Game.CELL - 4.0
	position.x = clampf(position.x + sin(_heading) * _speed * dt, 4.0, edge)
	position.z = clampf(position.z + cos(_heading) * _speed * dt, 4.0, edge)
	# It wades the lakes on their beds; the sea would only be knee-deep.
	position.y = Game.terrain.height_at(position.x, position.z)
	_turn_rate = turn / maxf(dt, 0.0001)


func _roar() -> void:
	_roar_t = _rng.randf_range(14.0, 24.0)
	if model != null:
		model.roar()
	Audio.at("roar_tyrannosaurus", position + Vector3.UP * HEIGHT * 0.8, 6.0, 0.8)


# --- What it goes for ----------------------------------------------------------

func _pick() -> void:
	var map := Game.map
	_prey = null
	_pen = -1
	# First of all, its own kind: the nearest exhibit holding a tyrannosaur.
	var best := INF
	for d in Game.dinosaurs:
		if d.dead or d.species != "tyrannosaurus" or d.loose:
			continue
		var r := d.exhibit_region()
		if r < 0 or _opened.has(r) or not map.is_exhibit(r):
			continue
		for e in map.region_fence(r):
			var dist := _flat(map.edge_midpoint(e))
			if dist < best:
				best = dist
				_pen = r
				_pen_edge = e
	if _pen >= 0:
		_kind = "pen"
		_goal = map.edge_midpoint(_pen_edge)
		return
	var choices: Array[String] = ["fence"]
	if tally["dinosaurs"] < _dino_cap and _nearest_prey() != null:
		choices.append_array(["dino", "dino"])
	if tally["buildings"] < MAX_BUILDINGS and _a_building() != null:
		choices.append_array(["building", "building"])
	if tally["guests"] < MAX_GUESTS and not Game.visitors.is_empty():
		choices.append("guests")
	_kind = choices[_rng.randi() % choices.size()]
	match _kind:
		"dino":
			_prey = _nearest_prey()
			_goal = _prey.position
		"building":
			_goal = _a_building().center()
		"guests":
			var v: Visitor = Game.visitors[_rng.randi() % Game.visitors.size()]
			_goal = v.position
		_:
			var edges := map.all_fence_edges()
			if edges.is_empty():
				_goal = _park_center() + Vector3(_rng.randf_range(-30, 30), 0, _rng.randf_range(-30, 30))
			else:
				_goal = map.edge_midpoint(edges[_rng.randi() % edges.size()])


func _nearest_prey() -> Dinosaur:
	var best: Dinosaur = null
	var best_d := INF
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.species == "tyrannosaurus":
			continue
		var dist := _flat(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	return best


func _a_building() -> Building:
	var open: Array[Building] = []
	for b in Game.buildings:
		if b.can_break() and not b.broken:
			open.append(b)
	return null if open.is_empty() else open[_rng.randi() % open.size()]


## Once a second: keeps after prey that moves, and gives up on what is gone.
func _follow() -> void:
	if _kind == "dino":
		if is_instance_valid(_prey) and not _prey.dead and tally["dinosaurs"] < _dino_cap:
			_goal = _prey.position
		else:
			_pick()


func _reached() -> void:
	_arrived = true
	if _kind == "pen":
		_open_pen()
	_pick()
	if _flat(_goal) < FOOT:
		# Already standing on it: somewhere else, then.
		_kind = "fence"
		_goal = _park_center() + Vector3(_rng.randf_range(-40, 40), 0, _rng.randf_range(-40, 40))


## Tears a wide gap in the exhibit's fence where it stands.
func _open_pen() -> void:
	var map := Game.map
	_opened[_pen] = true
	var gone := 0
	for e in map.region_fence(_pen):
		if e == _pen_edge or _flat(map.edge_midpoint(e)) < FOOT * 2.4:
			map.remove_fence(e, true)
			gone += 1
	tally["fences"] += gone
	tally["freed"] += 1
	_roar()
	Game.post("%s has torn open the Tyrannosaurus exhibit!" % NAME, "alert")


# --- What happens under its feet -------------------------------------------------

func _trample() -> void:
	var map := Game.map
	var here := map.world_to_cell(position)
	var reach := ceili(FOOT / Game.CELL)
	if not _arrived and (map.building_at(here) != null or tally["fences"] > 0):
		_arrived = true
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c := here + Vector2i(dx, dz)
			if not map.in_bounds(c) or _flat(map.cell_center(c)) > FOOT:
				continue
			var close := _flat(map.cell_center(c)) <= TREAD
			if close and tally["fences"] < _fence_cap:
				for e in map.cell_edges(c):
					if map.edge_hp(e) > 0.0:
						map.remove_fence(e, true)
						tally["fences"] += 1
			if close and map.tree[map.idx_v(c)] != 0:
				map.remove_tree(c)
				tally["trees"] += 1
			var b := map.building_at(c)
			if b != null and b.can_break() and not b.broken and tally["buildings"] < MAX_BUILDINGS:
				b.set_broken(true)
				tally["buildings"] += 1
				_arrived = true
				Game.post("%s has wrecked the %s. It still stands, but it is closed until a mechanic has put it right." % [NAME, b.display_name()], "alert")
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		var dist := _flat(d.position)
		if d.species == "tyrannosaurus":
			continue
		if dist < FOOT + d.girth() * 0.5 and tally["dinosaurs"] < _dino_cap:
			d.take_damage(1.0e6, self)
			tally["dinosaurs"] += 1
			_arrived = true
		elif dist < 45.0 and d.state != Dinosaur.State.FLEE and d.state != Dinosaur.State.SLEEP and _rng.randf() < 0.2:
			d._flee_from(position)
	if tally["guests"] < MAX_GUESTS:
		for v: Visitor in Game.visitors.duplicate():
			if v.dead or v.hidden or _flat(v.position) > FOOT * 0.8:
				continue
			v.take_damage(1.0e6, self)
			tally["guests"] += 1
			_arrived = true
			if tally["guests"] >= MAX_GUESTS:
				break


# --- Shot at --------------------------------------------------------------------

## Where a ray meets its body: the distance along `dir` (a unit vector), or -1.
## The body is taken as four balls from the tail to the head, `slack` wider.
func ray_hit(from: Vector3, dir: Vector3, reach: float, slack := 0.0) -> float:
	if mode == Mode.AWAY or mode == Mode.DYING:
		return -1.0
	var along := Vector3(sin(_heading), 0, cos(_heading))
	var r := HEIGHT * 0.2 + slack
	var best := -1.0
	for k in 4:
		var c := position + along * (k - 1.5) * HEIGHT * 0.3 + Vector3.UP * HEIGHT * (0.5 + 0.1 * k)
		var t := (c - from).dot(dir)
		if t < 0.0 or t > reach + r:
			continue
		var off := (from + dir * t).distance_to(c)
		if off > r:
			continue
		var d := maxf(0.0, t - sqrt(r * r - off * off))
		if d <= reach and (best < 0.0 or d < best):
			best = d
	return best


## Only the helicopter's gun calls this. Returns true when this killed it.
func take_damage(amount: float, _attacker: Variant = null) -> bool:
	if mode == Mode.AWAY or mode == Mode.DYING or mode == Mode.LAST or (chase == 3 and health <= 0.0):
		return false
	health -= amount
	if _flinch <= 0.0:
		# It answers being shot, but not with every round.
		_flinch = 6.0
		_roar()
	if chase in [1, 2] and health <= health_floor():
		# Hurt enough for one day: he turns away, and will be back.
		health = health_floor()
		if mode == Mode.RAGE:
			mode = Mode.LEAVING
			_goal = origin
			_kind = ""
			Game.post("%s is hurt and turns back for the wilds. He will come again tomorrow." % NAME, "warn")
		return false
	if not _half and health <= MAX_HEALTH * 0.5:
		_half = true
		Game.post("%s is bleeding and slowing. Keep the gun on it." % NAME, "warn")
	if health > 0.0:
		return false
	health = 0.0
	if chase == 3:
		# The end of The Chase (Matt, 2026-12-10): he does not die. With
		# nothing left he goes straight for the headquarters, destroys it and
		# runs back into the wilds. Nothing hurts him any more.
		mode = Mode.LAST
		_kind = ""
		_prey = null
		_half = false
		var hq := _headquarters()
		_goal = hq.center() if hq != null else origin
		_roar()
		Achievements.unlock(Achievements.SECRET)
		Game.post("%s should be dead. He is on his feet and making for the headquarters." % NAME, "alert")
		if Game.plot != null:
			Game.plot.moby_beaten()
		return false
	mode = Mode.DYING
	_lie = LIE
	_speed = 0.0
	_prey = null
	kills += 1
	_turn_rate = 0.0
	model.turn_rate = 0.0
	model.set_dead()
	Audio.at("roar_tyrannosaurus", position + Vector3.UP * HEIGHT * 0.5, 6.0, 0.6)
	if Game.fx != null:
		for k in 5:
			Game.fx.dust(position + Vector3(_rng.randf_range(-4, 4), 0.3, _rng.randf_range(-4, 4)), 5.0)
	Achievements.unlock(Achievements.SECRET)
	Game.post("%s is down, shot from the helicopter. %s The island's stories say it never stays dead." % [NAME, summary()], "good")
	return true


func _headquarters() -> Building:
	for b in Game.buildings:
		if b.type == "park_hq":
			return b
	return null


## The last thing he does: the headquarters is torn down (nothing is left of
## it, and it is free to build again), and he runs for the wilds.
func _wreck(hq: Building) -> void:
	mode = Mode.LEAVING
	_goal = origin
	_roar()
	if hq == null:
		return
	var at := hq.center()
	if Game.player != null and Game.player.inside != null and Game.player.busy == "inside":
		Game.player.leave_building()
	Game.map.remove_building(hq)
	Game.buildings.erase(hq)
	if Game.selected == hq:
		Game.select(null)
	hq.queue_free()
	if Game.fx != null:
		for k in 10:
			Game.fx.dust(at + Vector3(_rng.randf_range(-6, 6), _rng.randf_range(0.3, 4.0), _rng.randf_range(-6, 6)), 6.0)
	Game.post("%s has torn the Park Headquarters down and is running for the wilds." % NAME, "alert")
	if Game.plot != null:
		Game.plot.hq_wrecked()


func _gone() -> void:
	mode = Mode.AWAY
	if Game.fx != null:
		for k in 6:
			Game.fx.dust(position + Vector3(_rng.randf_range(-3, 3), _rng.randf_range(0, 5), _rng.randf_range(-3, 3)), 5.0)
	if model != null:
		model.queue_free()
		model = null


func _vanish() -> void:
	_gone()
	if Game.plot != null:
		Game.plot.moby_left()
	Game.post("%s is gone, as suddenly as it came. %s" % [NAME, summary()], "good")


## What it did this visit, in a sentence.
func summary() -> String:
	var parts: Array[String] = []
	if tally["fences"] > 0:
		parts.append("%d fence section%s flattened" % [tally["fences"], "" if tally["fences"] == 1 else "s"])
	if tally["buildings"] > 0:
		parts.append("%d building%s broken down" % [tally["buildings"], "" if tally["buildings"] == 1 else "s"])
	if tally["dinosaurs"] > 0:
		parts.append("%d dinosaur%s killed" % [tally["dinosaurs"], "" if tally["dinosaurs"] == 1 else "s"])
	if tally["guests"] > 0:
		parts.append("%d guest%s struck" % [tally["guests"], "" if tally["guests"] == 1 else "s"])
	if tally["freed"] > 0:
		parts.append("%d Tyrannosaurus exhibit%s torn open" % [tally["freed"], "" if tally["freed"] == 1 else "s"])
	if parts.is_empty():
		return "It did no harm."
	return "It left " + ", ".join(parts) + "."
