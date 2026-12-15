class_name WaterHabitat
extends RefCounted
## What an animal does in the water. Land navigation stays the same for every
## species (water is not in the dinosaur graph); a trip into the water is an
## excursion from a bank and back to a bank of the same exhibit, so water
## never lets an animal out.
##
## Every species wades (`mode` "wade"): into water no deeper than
## `Dinosaur.wade_depth()` (about up to its chin), within WADE_REACH cells of
## the bank it went in by, on the bed. It stands a while, drinks, and comes
## out by any bank of its exhibit, so it does walk through a pond.
##
## Swimmers (species data `"aquatic"`, `swims`) also swim (`mode` "swim") in
## water of any depth that is enclosed in their exhibit: `parent` points each
## such water cell back to a dry bank through open cardinal edges (rebuilt
## when terrain or fences change). They need REQUIRED cells of it and are
## happiest with LIKED. In a nature reserve nothing is enclosed: there a
## swimmer's water is every lake and pond of the island, but not the sea.
##
## Ambushers (species data `"ambush"`: the Deinosuchus) lie in their water for
## as long as they are hungry for meat, low and unseen (nothing fears an animal
## that is not hunting), and when prey comes within AMBUSH_REACH on a bank of
## their own exhibit they surge at it (`Dinosaur.State.AMBUSH`), cell by cell so
## no fence is crossed, strike as they land and go on as any hunt does.
const REQUIRED := 48
const LIKED := 120
## One catch, as a share of a day's food (a Spinosaurus: 21 kg of fish).
const CATCH := 0.3
const WADE_REACH := 9
const AMBUSH_REACH := 18.0    # meters from the lurking animal to prey on the bank
const AMBUSH_FROM := 0.3      # hunger at which it takes what comes near
const AMBUSH_SPEED := 1.6     # its surge, times its run speed
const AMBUSH_TIME := 3.5      # seconds a surge may last
const AMBUSH_BITE := 2.5      # seconds' worth of its attack in the first strike
const AMBUSH_REST := 25.0     # seconds before it tries again after a miss
const WADE_CELLS := 260
var swims := false
var mode := ""
var parent := {}
var region := -2
var version := -1
var trip_version := -1
var path: Array[Vector2i] = []
var bank := ParkMap.NO_CELL
var cooldown := 0.0
var _float := -1.0
## A cell of the exhibit a wader went in from (the bank). The exhibit is
## looked up from it each time: region numbers change whenever a fence, a
## building or the ground changes anywhere in the park.
var _home_cell := ParkMap.NO_CELL
## Landings its body could not reach this time in the water (cell -> true):
## the way out is looked for again without them (`_lands`).
var _refused := {}
var _legs := 0
var _scan := 0.0
var _lunge := 0.0
var _rest := 0.0
## Surveys shared by every swimmer: (map's graph version, region) -> the
## water's `parent` map. A reserve's water is the whole island's lakes, the
## same for every swimmer, and a survey of it took about 45 ms (a hitch each
## time another swimmer went for its first swim, 2026-12-13). Read only: a
## swimmer's `parent` is one of these and is never changed in place.
static var _surveys := {}
static var _survey_keys := {}
static var _surveys_version := -1


func survey(r: int) -> void:
	var map := Game.map
	if version == map.graph_version and region == r:
		return
	version = map.graph_version
	region = r
	if _surveys_version != version:
		_surveys_version = version
		_surveys.clear()
		_survey_keys.clear()
	var key := Vector2i(r, 1 if Game.reserve else 0)
	if _surveys.has(key):
		parent = _surveys[key]
		return
	parent = {}
	_surveys[key] = parent
	var wild := Game.reserve and r >= 0
	if not map.is_exhibit(r) and not wild:
		return
	# The arrays themselves, by cell index: a reserve's lakes are tens of
	# thousands of cells, and a call a cell and step cost tens of ms.
	var n := map.n
	map.region_of(Vector2i.ZERO)   # regions settled first
	var water := map.water
	var bridge := map.bridge
	var sea := map.sea
	var reg := map.region
	var fh := map.fence_h
	var fv := map.fence_v
	var seen := PackedByteArray()
	seen.resize(n * n)
	for id: int in map.region_shore.get(r, PackedInt32Array()):
		var sx := id % n
		var sz := id / n
		for k in 4:
			var fx := sx + _DX[k]
			var fz := sz + _DZ[k]
			if fx < 0 or fz < 0 or fx >= n or fz >= n:
				continue
			var fi := fz * n + fx
			if seen[fi] == 1 or water[fi] != 1 or bridge[fi] != 0 or _fence(fh, fv, n, sx, sz, fx, fz):
				continue
			if wild and sea[fi] == 1:
				continue
			var roots := {Vector2i(fx, fz): Vector2i(sx, sz)}
			var cells := PackedInt32Array([fi])
			seen[fi] = 1
			var enclosed := true
			var landed := {}
			var i := 0
			while i < cells.size():
				var ci := cells[i]
				i += 1
				var cx := ci % n
				var cz := ci / n
				for step in 4:
					var nx := cx + _DX[step]
					var nz := cz + _DZ[step]
					if _fence(fh, fv, n, cx, cz, nx, nz):
						continue
					if nx < 0 or nz < 0 or nx >= n or nz >= n:
						enclosed = false
						continue
					var ni := nz * n + nx
					if water[ni] == 1 and bridge[ni] == 0:
						# Open water (never walkable).
						if seen[ni] == 0:
							seen[ni] = 1
							roots[Vector2i(nx, nz)] = Vector2i(cx, cz)
							cells.append(ni)
					elif map.is_walkable(Vector2i(nx, nz)):
						# Dry land that is not the exhibit: the far bank, or an
						# island (land cut off by water is a region of its own).
						var other := reg[ni]
						if other != r:
							landed[other] = true
			for other: int in landed:
				if not enclosed:
					break
				enclosed = _is_island(other, roots)
			if enclosed:
				parent.merge(roots)


const _DX: Array[int] = [1, -1, 0, 0]
const _DZ: Array[int] = [0, 0, 1, -1]


## ParkMap.fence_between(a, b) > 0 for neighbors, from the fence arrays.
static func _fence(fh: PackedFloat32Array, fv: PackedFloat32Array, n: int, ax: int, az: int, bx: int, bz: int) -> bool:
	if ax == bx:
		var z := maxi(az, bz)
		return ax >= 0 and ax < n and z >= 0 and z <= n and fh[z * n + ax] > 0.0
	var x := maxi(ax, bx)
	return az >= 0 and az < n and x >= 0 and x <= n and fv[az * (n + 1) + x] > 0.0


## Land in the pool `pool` (its cells as keys) that leads nowhere else: not the
## open land, not where guests walk, and all the water it touches is that pool.
func _is_island(r: int, pool: Dictionary) -> bool:
	var map := Game.map
	if r < 0 or r == map.region_largest or map.is_region_public(r):
		return false
	for id in map.region_shore.get(r, PackedInt32Array()):
		var shore := map.cell_of(id)
		for dir in ParkMap.DIRS4:
			var next := shore + dir
			if map.is_water(next) and map.fence_between(shore, next) <= 0.0 and not pool.has(next):
				return false
	return true


func _open_water(a: Vector2i, b: Vector2i) -> bool:
	var map := Game.map
	return map.is_water(b) and not map.is_bridge(b) and map.fence_between(a, b) <= 0.0


## Starts a trip into the water: a swim if this animal swims and has a pool,
## else a wade.
func start(d: Dinosaur) -> bool:
	if cooldown > 0.0:
		return false
	_refused.clear()
	if not swims:
		return _start_wade(d)
	survey(Game.map.region_of(d.cell()))
	if parent.is_empty():
		return _start_wade(d)
	mode = "swim"
	var keys := pool_cells()
	var target: Vector2i = Animals.pick(keys)
	if d.wants_fish() and Game.fishery != null:
		# Going for fish: to the water with the most of them (Fishery).
		target = Game.fishery.best_of(keys, d.cell())
	elif Game.reserve:
		# The whole island's lakes are its water: it takes one that is near.
		var here := d.cell()
		for k in 10:
			var other: Vector2i = Animals.pick(keys)
			if other.distance_squared_to(here) < target.distance_squared_to(here):
				target = other
	path.clear()
	while parent.has(target):
		path.push_front(target)
		target = parent[target]
	bank = target
	if not d._route_to(bank):
		return false
	trip_version = version
	d.state = Dinosaur.State.TO_SWIM
	return true


## The cells of the water in `parent`, made once a survey for everyone.
func pool_cells() -> Array:
	var key := Vector2i(region, 1 if Game.reserve else 0)
	var mine := is_same(_surveys.get(key), parent)
	var have: Variant = _survey_keys.get(key) if mine else null
	if have == null:
		have = parent.keys()
		if mine:
			_survey_keys[key] = have
	return have


## Whether this animal has water to swim in where it is.
func has_pool(d: Dinosaur) -> bool:
	if not swims:
		return false
	survey(Game.map.region_of(d.cell()))
	return not parent.is_empty()


## An ambusher hungry for meat goes to lie in wait. 0: it has no water for it,
## 1: not yet (it has only just come out), 2: on its way.
func lurk(d: Dinosaur) -> int:
	if not d.data.get("ambush", false) or not has_pool(d):
		return 0
	return 2 if start(d) else 1


## Prey an ambusher lying in the water would surge at: livestock or a dinosaur
## it could take, alive on the land it came in from and within AMBUSH_REACH.
func _ambush_prey(d: Dinosaur) -> Object:
	var home := Game.map.region_of(bank)
	if home < 0:
		return null
	return Predation.ambush(d, home)


func _end_lunge(d: Dinosaur) -> void:
	d._target = null
	d._speed = 0.0
	_rest = AMBUSH_REST
	_float = Animals.rng.randf_range(6.0, 12.0)
	d.state = Dinosaur.State.SWIM if Game.map.is_water(d.cell()) else Dinosaur.State.RETURN_BANK


## The surge: straight at the prey through the water, a cell at a time, and
## out onto its own exhibit's land if no fence stands between.
func _step_lunge(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var t = d._target
	_lunge += dt
	if t == null or not is_instance_valid(t) or t.dead or _lunge > AMBUSH_TIME:
		_end_lunge(d)
		return
	if t is Player and (t as Player).in_water():
		# He took to the water: after him there.
		d.state = Dinosaur.State.HUNT
		begin_chase(d)
		return
	var home := map.region_of(bank)
	var prey: Vector3 = t.position
	d.body_move(0.0, 0.0, atan2(prey.x - d.position.x, prey.z - d.position.z))
	d.rotation.y = d._heading
	d._speed = float(d.data["run_speed"]) * lerpf(0.6, 1.0, d.growth) * AMBUSH_SPEED
	var left := d._speed * dt
	while left > 0.0:
		var delta := Vector2(prey.x - d.position.x, prey.z - d.position.z)
		var hop := minf(left, 0.8)
		left -= hop
		if delta.length() < 0.5:
			break
		var move := delta.normalized() * hop
		var c := d.cell()
		var next := map.world_to_cell(d.position + Vector3(move.x, 0.0, move.y))
		if next != c and next.x != c.x and next.y != c.y:
			# Across a corner: along one side of it, so each step is to a neighbor.
			if absf(move.x) > absf(move.y):
				move.y = 0.0
			else:
				move.x = 0.0
			next = map.world_to_cell(d.position + Vector3(move.x, 0.0, move.y))
		if next != c:
			if map.fence_between(c, next) > 0.0 or map.is_bridge(next):
				_end_lunge(d)
				return
			if not map.is_water(next):
				if not map.is_walkable(next) or map.region_of(next) != home or d.body_move(move.x, move.y, d._heading) < 1.0:
					_end_lunge(d)
					return
				_land(d)
				return
		if d.body_move(move.x, move.y, d._heading) < 1.0:
			# Its body met a fence (a bank too narrow for it to come out on):
			# it strikes from the water's edge if its prey is in reach, and
			# then makes for a bank it has room on (`_lands`), else it gives up.
			if is_instance_valid(t) and d._flat_dist(t.position) < 3.4 * d.size() + 4.0:
				_land(d)
			else:
				_end_lunge(d)
			return


## Out of the water beside its prey: the first strike, and then it is a hunt.
func _land(d: Dinosaur) -> void:
	var t = d._target
	if Game.fx != null:
		Game.fx.splash(Vector3(d.position.x, Game.WATER_LEVEL, d.position.z), d.size() * 1.6)
	path.clear()
	d._route.clear()
	cooldown = 16.0
	mode = ""
	_float = -1.0
	_rest = 0.0
	d.state = Dinosaur.State.HUNT
	d._repath = 0.0
	d._hunt_t = 0.0
	if not is_instance_valid(t):
		return
	var map := Game.map
	var reach := 3.4 * d.size() + 4.0
	# Only what stands on its own side: never a bite through a fence. From
	# the water's edge (a bank too narrow for its body to come out on), its
	# own side is its bank's.
	var wet := map.is_water(d.cell())
	var own := map.region_of(bank) if wet else map.region_of(d.cell())
	var clear := _unfenced_to(d, t.position) if wet else d.clear_ground_to(t.position)
	if map.region_of(map.world_to_cell(t.position)) == own and clear \
			and d._flat_dist(t.position) < reach + (t.bulk() * 1.5 if t is Dinosaur else 0.0):
		t.take_damage(float(d.data["attack"]) * lerpf(0.4, 1.0, d.growth) * AMBUSH_BITE, d)


## No fence stands on the straight line from it to `p` (cell by cell), the
## ground under it aside: a strike from the water onto the bank.
func _unfenced_to(d: Dinosaur, p: Vector3) -> bool:
	var steps := ceili(d._flat_dist(p) / (Game.CELL * 0.45))
	var last := d.cell()
	for i in range(1, steps + 1):
		var next := Game.map.world_to_cell(d.position.lerp(p, float(i) / steps))
		if last != next and Game.map.fenced(last, next):
			return false
		last = next
	return true


func step(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var c := d.cell()
	if _look_for_owner(d, dt):
		return
	if mode == "wade":
		_step_wade(d, dt)
		return
	if d.state == Dinosaur.State.AMBUSH:
		_step_lunge(d, dt)
		return
	_rest = maxf(0.0, _rest - dt)
	if d.state == Dinosaur.State.TO_SWIM:
		if not d._route.is_empty():
			d._move(dt)
			if d._stood_still(dt):
				finish(d)   # stopped short of the water (a fence its body cannot pass)
			return
		if not _at_bank(d) or trip_version != map.graph_version:
			finish(d)
			return
		d.state = Dinosaur.State.SWIM
	if d.state == Dinosaur.State.RETURN_BANK and path.is_empty() and d._timer > 0.0:
		d._timer -= dt
		return
	if trip_version != map.graph_version or (path.is_empty() and d.state == Dinosaur.State.RETURN_BANK):
		survey(map.region_of(bank))
		trip_version = version
		if not map.is_water(c):
			finish(d)
			return
		path.clear()
		d.state = Dinosaur.State.RETURN_BANK
		var cursor := c
		while parent.has(cursor):
			cursor = parent[cursor]
			path.append(cursor)
		# The nearest bank, if its body has room there to come out; else the
		# nearest that has. If a fence cuts off the old bank, use an open
		# bank of the current pool, even if the keeper has divided or opened
		# the original exhibit.
		if not path.is_empty() and not _lands(d, path[path.size() - 2] if path.size() > 1 else c, path[path.size() - 1]):
			path.clear()
		if path.is_empty():
			_find_exit(c, false, d)
		if path.is_empty() and mode == "swim" and map.is_water(c):
			# No bank its body has room on (a long animal in a pond ringed by
			# narrow banks): it lies in the water a while and looks again.
			_refused.clear()
			d.state = Dinosaur.State.SWIM
			_float = Animals.rng.randf_range(20.0, 40.0)
			return
		if path.is_empty():
			d._timer = 2.0
	if d.state == Dinosaur.State.FISH:
		if not fish_tick(d, dt, c):
			d.state = Dinosaur.State.RETURN_BANK
		return
	if path.is_empty():
		if d.state == Dinosaur.State.SWIM and map.is_water(c):
			var lurks: bool = d.data.get("ambush", false) and d.growth > 0.3
			if lurks and d.hunger > AMBUSH_FROM and _rest <= 0.0:
				_scan -= dt
				if _scan <= 0.0:
					_scan = 0.5
					var prey := _ambush_prey(d)
					if prey != null:
						d._target = prey
						d.state = Dinosaur.State.AMBUSH
						_lunge = 0.0
						return
			if d.wants_fish():
				d.state = Dinosaur.State.FISH
				d._timer = 2.2
			elif _float < 0.0:
				# Not hungry: it lies in the water a while before coming out.
				_float = Animals.rng.randf_range(30.0, 70.0) if lurks else Animals.rng.randf_range(8.0, 18.0)
			else:
				_float -= dt
				d.thirst = maxf(0.0, d.thirst - dt / 6.0)
				if _float <= 0.0 and lurks and d.hunger > AMBUSH_FROM:
					_float = Animals.rng.randf_range(20.0, 40.0)   # still hungry: it waits on
				if _float <= 0.0:
					d.state = Dinosaur.State.RETURN_BANK
					d._timer = 0.0
		return
	var next := path[0]
	var goal := map.cell_center(next)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	d.turn_toward(goal, dt)
	var move := delta.limit_length(dt * 2.4)
	var made := d.body_move(move.x, move.y, d._heading)
	d.rotation.y = d._heading
	if made < 1.0:
		# Its body met a fence: coming out, that landing is no good this
		# time (another way out next); else on to the next spot, or done.
		if d.state == Dinosaur.State.RETURN_BANK and not path.is_empty() and not map.is_water(path[path.size() - 1]):
			_refused[path[path.size() - 1]] = true
			path.clear()
		else:
			path.pop_front()
	elif move.is_equal_approx(delta):
		path.pop_front()
		if d.state == Dinosaur.State.RETURN_BANK and path.is_empty():
			finish(d)


## One moment of fishing, in the water or from the bank, at the water cell
## `at`: every couple of seconds a try at the fish there (`Fishery.catch_at`).
## False once it is done: fed, its share of fish had, or the fish here too few
## (MISSES tries in a row come to nothing, and then it leaves fish alone for
## `Dinosaur.FISH_POOR` game-seconds and eats meat, or comes back to the
## fullest water it knows).
func fish_tick(d: Dinosaur, dt: float, at: Vector2i) -> bool:
	d._timer -= dt
	if d._timer > 0.0:
		return true
	d._timer = 2.2
	d.thirst = maxf(0.0, d.thirst - (0.4 if swims else 0.15))
	var got := Game.fishery.catch_at(at, d.food_per_day() * CATCH) if Game.fishery != null else d.food_per_day() * CATCH
	if got > 0.0:
		d.ate_fish(got)
		d._fish_misses = 0
		d._fish_flash = 1.2
		if Game.fx != null:
			var p := Game.map.cell_center(at)
			Game.fx.splash(Vector3(p.x, Game.WATER_LEVEL, p.z), d.size() * (1.0 if swims else 0.6))
	else:
		d._fish_misses += 1
		if d._fish_misses >= MISSES:
			d._fish_misses = 0
			d.fish_poor = Dinosaur.FISH_POOR
			return false
	# Fishes on until it is fed or has had its share of fish (the rest is meat).
	return d.hunger > 0.25 and d.fish_due()

const MISSES := 4


func _find_exit(start_cell: Vector2i, main_only := false, d: Dinosaur = null) -> void:
	var map := Game.map
	var cells: Array[Vector2i] = [start_cell]
	var previous := {start_cell: start_cell}
	# In a reserve it comes out on the main land if it can, never stranding
	# itself on an islet (2026-12-11: a Deinosuchus starved on one).
	var main := map.region_largest if Game.reserve else -1
	var fallback := ParkMap.NO_CELL
	var fallback_from := ParkMap.NO_CELL
	var i := 0
	while i < cells.size() and i < EXIT_SEARCH:
		var c := cells[i]
		i += 1
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if previous.has(next) or map.fence_between(c, next) > 0.0:
				continue
			if map.is_walkable(next) and not map.is_bridge(next):
				if d != null and not _lands(d, c, next) and not (main_only and map.region_of(next) == map.region_of(start_cell)):
					continue
				if main < 0 or map.region_of(next) == main:
					_exit_path(start_cell, c, next, previous)
					return
				if fallback == ParkMap.NO_CELL and not main_only:
					fallback = next
					fallback_from = c
				# Off an islet it crosses the islet's own land to the water.
				if main_only and map.region_of(next) == map.region_of(start_cell):
					previous[next] = c
					cells.append(next)
				continue
			if _open_water(c, next) and not (Game.reserve and map.is_sea(next) and not map.is_sea(start_cell)):
				previous[next] = c
				cells.append(next)
	if fallback != ParkMap.NO_CELL:
		_exit_path(start_cell, fallback_from, fallback, previous)

const EXIT_SEARCH := 20000


func _exit_path(start_cell: Vector2i, c: Vector2i, landing: Vector2i, previous: Dictionary) -> void:
	path.append(landing)
	while c != start_cell:
		path.push_front(c)
		c = previous[c]


## A swimmer on land in a reserve that is not the main land (an islet in a
## pond) swims to the main land's nearest bank. False if it is on the main land
## or no water leads there.
func leave_islet(d: Dinosaur) -> bool:
	var map := Game.map
	if not Game.reserve or not swims or cooldown > 0.0:
		return false
	var here := d.cell()
	var r := map.region_of(here)
	if r < 0 or r == map.region_largest:
		return false
	path.clear()
	_find_exit(here, true, d)
	if path.is_empty():
		return false
	mode = "swim"
	bank = path[path.size() - 1]
	trip_version = Game.map.graph_version
	version = Game.map.graph_version
	d._route.clear()
	d.state = Dinosaur.State.RETURN_BANK
	d._timer = 0.0
	return true


func finish(d: Dinosaur) -> void:
	path.clear()
	_refused.clear()
	d._route.clear()
	cooldown = 16.0 if mode == "swim" else 45.0
	mode = ""
	_float = -1.0
	d.state = Dinosaur.State.IDLE
	d._speed = 0.0


# --- Wading --------------------------------------------------------------------

func _depth(c: Vector2i) -> float:
	return Game.WATER_LEVEL - Game.terrain.cell_height(c)


## Water cells within `reach` steps of `from` that are no deeper than `limit`,
## each pointing back the way it was reached (`from` points to itself).
func _wade_flood(from: Vector2i, limit: float, reach: int) -> Dictionary:
	var prev := {from: from}
	var cells: Array[Vector2i] = [from]
	var steps := {from: 0}
	var i := 0
	while i < cells.size() and cells.size() < WADE_CELLS:
		var c := cells[i]
		i += 1
		if int(steps[c]) >= reach:
			continue
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if prev.has(next) or not _open_water(c, next) or _depth(next) > limit:
				continue
			prev[next] = c
			steps[next] = int(steps[c]) + 1
			cells.append(next)
	return prev


func _start_wade(d: Dinosaur) -> bool:
	var map := Game.map
	var here := d.cell()
	var r := map.region_of(here)
	# Exhibits only. In a reserve nothing wades (only swimmers use the lakes):
	# tried on 2026-12-10, prey standing in a lake could not be hunted and
	# --reservetest's hunt failed, so it waits for the ecology to be tuned for it.
	if r < 0 or not map.is_exhibit(r):
		return false
	var limit := d.wade_depth()
	# A bank not far off with water it can stand in.
	var shore: PackedInt32Array = map.region_shore.get(r, PackedInt32Array())
	var best := ParkMap.NO_CELL
	var first := ParkMap.NO_CELL
	var best_d := 30.0 * 30.0
	for id in shore:
		var c := map.cell_of(id)
		var dist := float(here.distance_squared_to(c)) * Animals.rng.randf_range(0.6, 1.4)
		if dist >= best_d:
			continue
		for dir in ParkMap.DIRS4:
			if _open_water(c, c + dir) and _depth(c + dir) <= limit:
				best = c
				first = c + dir
				best_d = dist
				break
	if best == ParkMap.NO_CELL:
		return false
	var prev := _wade_flood(first, limit, WADE_REACH)
	# Room for one more: a small pond does not fill up with animals.
	var company := 0
	for o in Game.dinosaurs:
		if o != d and o.water_habitat.mode != "" and o.water_habitat.bank.distance_squared_to(best) < 144:
			company += 1
	if prev.size() < 10 * (company + 1) and company > 0:
		return false
	# Somewhere well out, but any cell will do in a small pool.
	var target := first
	var keys := prev.keys()
	for k in 4:
		var c: Vector2i = Animals.pick(keys)
		if c.distance_squared_to(best) > target.distance_squared_to(best):
			target = c
	path.clear()
	while target != first:
		path.push_front(target)
		target = prev[target]
	path.push_front(first)
	bank = best
	if not d._route_to(bank):
		path.clear()
		return false
	mode = "wade"
	_home_cell = best
	_legs = Animals.rng.randi_range(0, 2)
	trip_version = map.graph_version
	d.state = Dinosaur.State.TO_SWIM
	return true


## The way from water cell `from` to a bank of the exhibit it came from (any
## dry land if that is gone), through water it can stand in if there is any.
func _wade_out(d: Dinosaur, from: Vector2i, far: bool) -> void:
	var map := Game.map
	path.clear()
	var home := home_region()
	for pass_no in 2:
		var prev := _wade_flood(from, d.wade_depth() if pass_no == 0 else INF, 40)
		var exits: Array[Vector2i] = []
		var via := {}
		for c: Vector2i in prev:
			for dir in ParkMap.DIRS4:
				var next := c + dir
				if via.has(next) or map.fence_between(c, next) > 0.0 or not map.is_walkable(next) or map.is_bridge(next):
					continue
				if not _lands(d, c, next):
					continue
				if map.region_of(next) == home or (pass_no == 1 and home < 0):
					via[next] = c
					exits.append(next)
		if exits.is_empty():
			continue
		var out := exits[0]
		if far:
			out = Animals.pick(exits)
		else:
			for e in exits:
				if e.distance_squared_to(from) < out.distance_squared_to(from):
					out = e
		path.append(out)
		var c: Vector2i = via[out]
		while c != from:
			path.push_front(c)
			c = prev[c]
		bank = out
		return
	_find_exit(from, false, d)


## The exhibit a wader belongs to now, or -1.
func home_region() -> int:
	return Game.map.region_of(_home_cell) if _home_cell != ParkMap.NO_CELL else -1


## Its way to the bank is done and it is there: on the bank's cell, or as
## near as its body has room for with its head over the bank (a fence close
## by stops a long animal's nose short of the cell, Dinosaur.body).
func _at_bank(d: Dinosaur) -> bool:
	if d.cell() == bank:
		return true
	var at := Game.map.cell_center(bank)
	return Vector2(at.x - d.position.x, at.z - d.position.z).length() <= d.body()[3] + Game.CELL \
			and Game.map.region_of(d.cell()) == Game.map.region_of(bank)


## Whether its body has room on `landing`, coming out of the water from
## `from`: standing on it facing out, or turned up to about 70 degrees either
## way, its neck and tail bent as need be (ParkMap.body_fits). A long animal
## cannot come out onto a bank narrower than it is, facing a fence (Matt,
## 2026-12-14: no nose or tail over a fence). Not a landing it has already
## failed to reach this time out.
func _lands(d: Dinosaur, from: Vector2i, landing: Vector2i) -> bool:
	if _refused.has(landing):
		return false
	var at := Game.map.cell_center(landing)
	var out := atan2(float(landing.x - from.x), float(landing.y - from.y))
	var shapes := d.body_shapes().duplicate()
	shapes[12] = 0.0
	shapes[19] = 0.0
	for turn: float in [0.0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2]:
		if Game.map.body_fits(at.x, at.z, out + turn, shapes):
			return true
	return false


func _step_wade(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var c := d.cell()
	if d.state == Dinosaur.State.TO_SWIM:
		if not d._route.is_empty():
			d._move(dt)
			if d._stood_still(dt):
				finish(d)   # stopped short of the water (a fence its body cannot pass)
			return
		if not _at_bank(d) or trip_version != map.graph_version:
			finish(d)
			return
		d.state = Dinosaur.State.WADE
		_float = -1.0
	var wet := map.is_water(c)
	if trip_version != map.graph_version:
		# Fences or ground changed: find the way out again from here.
		trip_version = map.graph_version
		if not wet:
			finish(d)
			return
		d.state = Dinosaur.State.RETURN_BANK
		_wade_out(d, c, false)
	if path.is_empty():
		if not wet:
			finish(d)
			return
		if d.state == Dinosaur.State.RETURN_BANK:
			if d._timer > 0.0:
				d._timer -= dt
				return
			_wade_out(d, c, false)
			if path.is_empty():
				# Shut in by fences, or no bank its body has room on: it
				# waits where it stands and looks again.
				_refused.clear()
				d._timer = 3.0
				return
		elif _float < 0.0:
			_float = Animals.rng.randf_range(5.0, 12.0)
			d._speed = 0.0
			return
		else:
			# Standing in the water: it cools off and drinks.
			_float -= dt
			d._speed = 0.0
			d.thirst = maxf(0.0, d.thirst - dt / 5.0)
			if _float > 0.0:
				return
			_float = -1.0
			_legs -= 1
			if _legs >= 0:
				# On through the water to another spot.
				var prev := _wade_flood(c, d.wade_depth(), 5)
				var target: Vector2i = Animals.pick(prev.keys())
				while target != c:
					path.push_front(target)
					target = prev[target]
				if not path.is_empty():
					return
			d.state = Dinosaur.State.RETURN_BANK
			_wade_out(d, c, Animals.rng.randf() < 0.6)
			return
	if path.is_empty():
		return
	var next := path[0]
	if map.fence_between(c, next) > 0.0 and c != next:
		path.clear()
		d.state = Dinosaur.State.RETURN_BANK
		return
	var goal := map.cell_center(next)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	d.turn_toward(goal, dt)
	# The deeper it stands, the slower it pushes through.
	var deep := clampf((Game.WATER_LEVEL - Game.terrain.height_at(d.position.x, d.position.z)) / maxf(0.1, d.wade_depth()), 0.0, 1.0)
	var want := float(d.data["walk_speed"]) * lerpf(0.6, 1.0, d.growth) * lerpf(0.9, 0.45, deep)
	var facing := Vector2(sin(d._heading), cos(d._heading)).dot(delta.normalized()) if delta.length() > 0.01 else 1.0
	d._speed = move_toward(d._speed, want * clampf(facing, 0.2, 1.0), 4.0 * dt)
	var move := delta.limit_length(dt * d._speed)
	var made := d.body_move(move.x, move.y, d._heading)
	d.rotation.y = d._heading
	if made < 1.0:
		# Its body met a fence: going out, that landing is no good this time;
		# going in, back to the bank.
		if d.state == Dinosaur.State.RETURN_BANK and not map.is_water(path[path.size() - 1]):
			_refused[path[path.size() - 1]] = true
		path.clear()
		d._speed = 0.0
		d.state = Dinosaur.State.RETURN_BANK
		d._timer = 0.0
		return
	if move.is_equal_approx(delta):
		path.pop_front()
		if path.is_empty() and not map.is_water(next):
			finish(d)
			d._speed = want * 0.6


# --- After the owner in the water ------------------------------------------------
# Matt, 2026-12-13: "Make sure deinosuchus attacks player while swimming if he
# would be disposed to attack the player on land. Right now all carnivores seem
# to give up when the player enters water." Open water is in no region, so a
# hunter's check that he stood on its own ground failed the moment he stepped
# in, and an animal already in the water never looked for him at all.
#
# Now the water he is in belongs to every region whose bank it reaches without
# a fence (`owner_touches`), so the hunters of those regions keep after him.
# A hunter goes there by land to the bank of his water nearest him, and from
# there moves cell by cell through the water (`mode` "chase", the animal still
# in `State.HUNT`): a swimmer (the Deinosuchus, the Spinosaurus) anywhere in its
# own water (a park: its enclosed pool, `parent`; a reserve: any lake, pond or
# the sea), and every hunter into water no deeper than `Dinosaur.wade_depth()`
# (a tyrannosaur to about 3.5 m, a raptor under a meter). It bites from the
# water as on land. Where it cannot get within a bite of him it waits at the
# nearest point it can stand, following him along the bank, for
# `BANK_WAIT` x (1 + hunger) game-seconds, and then leaves him alone while he
# stays in the water for `BANK_SNUB`. It never lands on ground that is not its
# own region, and once the chase is over it goes back to its own bank as a
# wader or a swimmer does. A lurking ambusher (the Deinosuchus) sees him on its
# bank within AMBUSH_REACH and surges at him as at any prey there. The figures
# are ours.
const BANK_WAIT := 30.0        # game-seconds, times (1 + hunger), it waits at the bank
const BANK_SNUB := 60.0        # and then how long it leaves him be in the water
const CHASE_SWIM := 0.75       # a swimmer's speed in deep water, times its run
const CHASE_CELLS := 1200      # most cells one plan of the way looks at
const OWNER_FLOOD := 1500      # most water cells looked at round him
const CHASE_PLAN := 0.5        # game-seconds between plans of the way
const OWNER_LOOK := 0.5        # game-seconds between looks for him from the water

var snub := 0.0                # game-seconds it leaves him be in the water (`BANK_SNUB`)
var afloat := false            # chasing: swimming, not wading (drawing)
var _wait := 0.0
var _plan_t := 0.0
var _owner_t := 0.0
var _direct := false           # chasing: nothing in the way, straight at him
var _short := false            # chasing: it cannot get within a bite of him

# The water round him, once for every hunter: its cells as reached from his
# (steps), and the dry cells beside it by region (`_o_banks`, `_o_bank_set`).
static var _o_map := 0         # the map's instance id
static var _o_cell := ParkMap.NO_CELL
static var _o_version := -1
static var _o_steps := {}
static var _o_banks := {}
static var _o_bank_set := {}


## Whether the water he stands or swims in reaches a bank of region `r`
## (with no fence between, as far as a hunter could still be after him).
static func owner_touches(pl: Node3D, r: int) -> bool:
	if r < 0:
		return false
	_owner_flood(pl)
	return _o_banks.has(r)


## The dry cells of region `r` beside the water he is in.
static func owner_banks(pl: Player, r: int) -> Array:
	_owner_flood(pl)
	return _o_banks.get(r, [])


static func _owner_flood(pl: Node3D) -> void:
	var map := Game.map
	var start := map.world_to_cell(pl.position)
	if _o_map == map.get_instance_id() and _o_version == map.graph_version:
		# Still the water flooded last: it is enough while he is near where it started.
		if start == _o_cell or (_o_steps.has(start) and maxi(absi(start.x - _o_cell.x), absi(start.y - _o_cell.y)) <= 3):
			return
	_o_map = map.get_instance_id()
	_o_cell = start
	_o_version = map.graph_version
	_o_steps.clear()
	_o_banks.clear()
	_o_bank_set.clear()
	if not map.is_water(start) or map.is_bridge(start):
		return
	var span := ceili(Player.outran() / Game.CELL) + 2
	var cells: Array[Vector2i] = [start]
	_o_steps[start] = 0
	var i := 0
	while i < cells.size():
		var c := cells[i]
		i += 1
		var s := int(_o_steps[c]) + 1
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if _o_steps.has(next) or _o_bank_set.has(next) or not map.in_bounds(next):
				continue
			if absi(next.x - start.x) > span or absi(next.y - start.y) > span or map.fence_between(c, next) > 0.0:
				continue
			if map.is_water(next):
				if not map.is_bridge(next) and cells.size() < OWNER_FLOOD:
					_o_steps[next] = s
					cells.append(next)
			elif map.is_walkable(next):
				var r := map.region_of(next)
				if r >= 0:
					_o_bank_set[next] = r
					if not _o_banks.has(r):
						_o_banks[r] = []
					(_o_banks[r] as Array).append(next)


## A hunter on land after him in the water: on a bank of his water it takes
## to the water after him (true, `mode` "chase" from now), else it makes for
## the bank of its own region nearest him. False if it has no way there.
func to_owner_water(d: Dinosaur, pl: Player) -> bool:
	var map := Game.map
	_owner_flood(pl)
	var home := d.exhibit_region()
	var here := d.cell()
	if d._in_water() or int(_o_bank_set.get(here, -1)) == home:
		begin_chase(d)
		return true
	var best := ParkMap.NO_CELL
	var best_d := INF
	for c: Vector2i in owner_banks(pl, home):
		var p := map.cell_center(c)
		var dist := Vector2(p.x - pl.position.x, p.z - pl.position.z).length_squared()
		if dist < best_d:
			best_d = dist
			best = c
	if best == ParkMap.NO_CELL:
		return false
	if here == best:
		begin_chase(d)
		return true
	return d._route_to(best)


## From now on it goes after him through the water (or, from the water, to
## him on the bank): `step_chase` each tick while `chasing`.
func begin_chase(d: Dinosaur) -> void:
	var map := Game.map
	var c := d.cell()
	if map.is_walkable(c) and not map.is_water(c):
		bank = c
	elif bank == ParkMap.NO_CELL or map.region_of(bank) < 0:
		bank = d.home_cell
	_home_cell = bank
	path.clear()
	d._route.clear()
	_float = -1.0
	_wait = 0.0
	_plan_t = 0.0
	_direct = false
	_short = false
	mode = "chase" if d._in_water() or (d._target != null and d._target.in_water()) else ""


## Whether its chase in the water goes on this tick: it is after him, and it
## is in the water, or he is and it stands on a bank of his water.
func chasing(d: Dinosaur) -> bool:
	if d.state != Dinosaur.State.HUNT or not (d._target is Player or d._target is Stock):
		return false
	if d._in_water():
		return true
	var pl := d._target as Node3D
	if not pl.in_water():
		return false
	_owner_flood(pl)
	return int(_o_bank_set.get(d.cell(), -1)) == Game.map.region_of(bank)


## The chase is over (it gave up, caught him, or he is out on its land): out
## of the water as a wader or a swimmer comes out, back to its own bank.
func end_chase(d: Dinosaur) -> void:
	path.clear()
	_wait = 0.0
	afloat = false
	var c := d.cell()
	if not d._in_water():
		mode = ""
		return
	_home_cell = bank
	# A swimmer in its own water swims back; one out of it (a park's open
	# lake) wades back to its exhibit, as does every other hunter.
	var own := Game.reserve
	if swims and not own:
		survey(Game.map.region_of(bank))
		own = parent.has(c)
	mode = "swim" if swims and own else "wade"
	trip_version = -1
	if d.state not in Dinosaur.WATER_STATES:
		d.state = Dinosaur.State.RETURN_BANK


## Gives the chase up: it was not won in time, or it waited at the bank long
## enough (`snubbed`: it then leaves him be in the water a while).
func _give_up(d: Dinosaur, snubbed: bool) -> void:
	d.state = Dinosaur.State.IDLE
	d._target = null
	d._route.clear()
	d._speed = 0.0
	if snubbed:
		snub = BANK_SNUB
	end_chase(d)


## Whether it may be in cell `c` on the chase, coming from its neighbor `from`.
func _may_be(d: Dinosaur, from: Vector2i, c: Vector2i) -> bool:
	var map := Game.map
	if c == from:
		return true
	if map.fenced(from, c):
		return false
	if map.is_water(c):
		return not map.is_bridge(c) and _deep_ok(d, c)
	return map.is_walkable(c) and map.region_of(c) == map.region_of(bank)


## Water it can be in on the chase: no deeper than it wades, or a swimmer's
## own water (a park: its pool; a reserve: any).
func _deep_ok(d: Dinosaur, c: Vector2i) -> bool:
	if swims and (Game.reserve or parent.has(c)):
		return true
	return _depth(c) <= d.wade_depth()


## Nothing but water or open ground and no fence on the straight line to `p`.
func _line_ok(d: Dinosaur, p: Vector3, standing: bool) -> bool:
	var map := Game.map
	var steps := ceili(d._flat_dist(p) / (Game.CELL * 0.45))
	var last := d.cell()
	for i in range(1, steps + 1):
		var next := map.world_to_cell(d.position.lerp(p, float(i) / steps))
		if next != last:
			if standing:
				if not _may_be(d, last, next):
					return false
			elif map.fenced(last, next) or not (map.is_water(next) or map.is_walkable(next)):
				return false
		last = next
	return true


## The way through the water: straight at him if nothing is in the way, else
## a search from where it is over the cells it may be in (water it can be in
## and its own region's banks) for the one nearest him.
func _plan_chase(d: Dinosaur, pl: Node3D) -> void:
	var map := Game.map
	path.clear()
	if swims and not Game.reserve:
		survey(map.region_of(bank))
	var reach := 3.4 * d.size() + 1.2
	var goal := pl.position
	_direct = _line_ok(d, goal, true)
	if _direct:
		_short = false
		return
	var here := d.cell()
	var target := map.world_to_cell(goal)
	var span := ceili(Player.outran() / Game.CELL)
	var prev := {here: here}
	var cells: Array[Vector2i] = [here]
	var best := here
	var best_d := Vector2(map.cell_center(here).x - goal.x, map.cell_center(here).z - goal.z).length_squared()
	var i := 0
	while i < cells.size() and best != target:
		var c := cells[i]
		i += 1
		for dir in ParkMap.DIRS4:
			var next := c + dir
			if prev.has(next) or cells.size() >= CHASE_CELLS or absi(next.x - here.x) > span or absi(next.y - here.y) > span:
				continue
			if not _may_be(d, c, next):
				continue
			if not map.is_water(next) and not _by_water(next):
				continue   # of the land only the banks: the way by land is the dinosaur graph's
			prev[next] = c
			cells.append(next)
			var p := map.cell_center(next)
			var dist := Vector2(p.x - goal.x, p.z - goal.z).length_squared()
			if dist < best_d:
				best_d = dist
				best = next
	_short = sqrt(best_d) > reach + Game.CELL * 0.5
	var c := best
	while c != here:
		path.push_front(c)
		c = prev[c]


func _by_water(c: Vector2i) -> bool:
	var map := Game.map
	for dir in ParkMap.DIRS4:
		if map.is_water(c + dir) and not map.is_bridge(c + dir):
			return true
	return false


## Its speed on the chase: a run on land, slower the deeper it wades, and a
## swimmer at CHASE_SWIM of its run once it swims.
func _chase_speed(d: Dinosaur) -> float:
	var run: float = d._k.dget(d.row, Animals.D_RUN) * lerpf(0.6, 1.0, d.growth) * (0.6 if d.sick else 1.0) * d.vigor()
	afloat = false
	if not d._in_water():
		return run
	var deep := Game.WATER_LEVEL - Game.terrain.height_at(d.position.x, d.position.z)
	if swims and deep > d.wade_depth() * 0.6:
		afloat = true
		return run * CHASE_SWIM
	return run * lerpf(0.85, 0.35, clampf(deep / maxf(0.1, d.wade_depth()), 0.0, 1.0))


## One tick of the chase in the water (`Dinosaur._live` while `chasing`).
func step_chase(d: Dinosaur, dt: float) -> void:
	var map := Game.map
	var pl := d._target as Node3D
	# Water has no land region. A pig in it is reachable through the same
	# unfenced water as a person. On land it must be on the hunter's bank.
	var valid := false
	if pl is Stock:
		var a := pl as Stock
		valid = not a.dead and d._flat_dist(a.position) <= Player.outran() and (
			owner_touches(a, map.region_of(bank)) if a.in_water() else map.region_of(a.cell()) == map.region_of(bank))
	else:
		valid = d._valid_prey(pl)
	if not valid:
		_give_up(d, false)
		return
	if d.chase_spent(dt):   # as on land
		_give_up(d, true)
		return
	d._look = pl.position
	if d._menace_t > 0.0:
		d._menace_t -= dt
		d._face(pl.position)
		d._speed = 0.0
		return
	var c := d.cell()
	if not map.is_water(c) and map.is_walkable(c) and map.region_of(c) == map.region_of(bank):
		bank = c
		_home_cell = c
	if not pl.in_water() and not d._in_water():
		end_chase(d)   # he is out on its land, and so is it: the hunt goes on there
		return
	# A bite, from the water as on land.
	var reach := 3.4 * d.size() + 1.2
	if d._flat_dist(pl.position) < reach and _line_ok(d, pl.position, false):
		d._face(pl.position)
		d._speed = move_toward(d._speed, 0.0, d.quickness() * 2.0 * dt)
		d._hunt_t = 0.0
		_wait = 0.0
		pl.take_damage(float(d.data["attack"]) * lerpf(0.4, 1.0, d.growth) * dt, d)
		return
	_plan_t -= dt
	if _plan_t <= 0.0 or (path.is_empty() and not _direct):
		_plan_t = CHASE_PLAN
		_plan_chase(d, pl)
	if _short:
		# It cannot get within a bite of him: it waits for him where it is nearest.
		_wait += dt
		if _wait > BANK_WAIT * (1.0 + d.hunger):
			_give_up(d, true)
			return
	var goal := pl.position
	if not path.is_empty():
		goal = map.cell_center(path[0])
	elif not _direct:
		d._face(pl.position)
		d._speed = move_toward(d._speed, 0.0, d.quickness() * 2.0 * dt)
		return
	var want := _chase_speed(d)
	d._speed = move_toward(d._speed, want, d.quickness() * dt)
	var delta := Vector2(goal.x - d.position.x, goal.z - d.position.z)
	if delta.length() > 0.05:
		var agility := clampf(3.4 - d.girth() * 0.55, 1.5, 3.2) * 0.8
		var diff := wrapf(atan2(delta.x, delta.y) - d._heading, -PI, PI)
		d.body_move(0.0, 0.0, d._heading + clampf(diff, -agility * dt, agility * dt))
		d.rotation.y = d._heading
	var left := minf(d._speed * dt, delta.length())
	while left > 0.0:
		var hop := minf(left, 0.8)
		left -= hop
		var move := delta.normalized() * hop
		var at := map.world_to_cell(d.position + Vector3(move.x, 0.0, move.y))
		if (at != d.cell() and not _may_be(d, d.cell(), at)) or d.body_move(move.x, move.y, d._heading) < 1.0:
			# The way is shut (a fence, deep water, a bank not its own, its
			# body against a fence): look again.
			path.clear()
			_direct = false
			_plan_t = 0.0
			d._speed = 0.0
			return
		delta = Vector2(goal.x - d.position.x, goal.z - d.position.z)
	if not path.is_empty() and delta.length() < 0.3:
		path.pop_front()


## From the water (a swim, a wade, lying in wait) it looks for him every
## OWNER_LOOK as it would on land (`Dinosaur._hunt_owner`). True once it is
## after him: a lurker with him on its bank surges at him, the rest swim or
## wade after him.
func _look_for_owner(d: Dinosaur, dt: float) -> bool:
	if not d.is_carnivore() or d.growth < 0.4 or d.state == Dinosaur.State.AMBUSH:
		return false
	_owner_t -= dt
	if _owner_t > 0.0:
		return false
	_owner_t = OWNER_LOOK
	# A pig can now be in open water too. Use the same bank, route,
	# chase clock and contact damage as for a person swimming here.
	if swims and snub <= 0.0 and d._hunt_rest <= 0.0 and Game.player != null and Game.player.animal != null:
		var control := Game.player.animal
		var pig := control.body as Stock if control.alive() else null
		if pig != null and pig.in_water() and d._flat_dist(pig.position) < AMBUSH_REACH and owner_touches(pig, d.exhibit_region()):
			d._start_hunt(pig)
			d.stalking = false
			begin_chase(d)
			return true
	var lying := d.state == Dinosaur.State.SWIM and path.is_empty() and mode == "swim"
	if not d._hunt_owner():
		return false
	var pl := d._target as Player
	if lying and d.data.get("ambush", false) and _rest <= 0.0 and not pl.in_water() \
			and d._flat_dist(pl.position) < AMBUSH_REACH and Game.map.region_of(Game.map.world_to_cell(pl.position)) == Game.map.region_of(bank):
		d.state = Dinosaur.State.AMBUSH
		_lunge = 0.0
		return true
	begin_chase(d)
	return true
