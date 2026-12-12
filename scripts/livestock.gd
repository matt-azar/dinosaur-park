class_name Livestock
extends Node
## The park's livestock (`Game.livestock`): goats and pigs (`Stock`), live
## prey for the carnivores. Every Livestock Feeder that is switched on
## (`Building.feeder_on`, the player's switch) lets one out every
## `RELEASE_DAYS`, a goat or a pig with equal chance, wherever it stands: in an
## exhibit they are hunted, outside one they wander the park in herds. Nothing
## holds a feeder back but the park-wide `CEILING`, so the herds are the
## player's to manage: switch feeders off, keep hunters, or shoot from the
## helicopter. A grown female that has been here `mature` days with a
## grown male of her herd in sight has young (`birth`), and each lives
## `Stock.life` days at most.
##
## This node steps every animal (those far from the camera in coarse steps)
## and draws them: one MultiMesh per kind (`shaders/livestock.gdshader` swings
## the legs and lowers the head), only the animals within `SHOW_REACH`.
## Saved with the park (`to_dict`), carcasses apart.

const RELEASE_DAYS := 0.25
const FIRST := 8.0            # game-seconds until a feeder's first animal
const CEILING := 1000         # living animals in the whole park (Matt, 2026-12-09: it was 300)
const FAR_SLICES := 10        # animals out of sight take their half-second steps in this many turns
const SHOW_REACH := 150.0
const CLOSE_REACH := 60.0      # meters within which an animal is moved every frame
const BUCKET := 16.0          # meters: the grid animals find each other by
const VULTURE_CLEAR := 6.0    # meters: nothing alive this near a carcass, or no vultures (Matt, 2026-12-11: it was 12)
const VULTURES := 2           # birds drawn at one, at most
const KINDS: Array[String] = ["goat", "pig"]
const STALK_SEEN := 0.55      # share of its alarm distance at which livestock sees a stalking hunter
const DREAD_REACH := 28.0     # meters round a kill a herd keeps off for a while (2026-12-11, ours)
const DREAD_DAYS := 0.5       # days until the ground is forgotten
const DREAD_KEPT := 40
var _kills: Array = []        # [where, `clock` then, region] of the latest kills, not saved
var _dinos := {}              # bucket -> Array of living dinosaurs there, as of the last look
var _hand_turn := {}          # kind -> how many were released by hand (sexes alternate)
const STOCK_DAYS := 2.0       # days of meat an exhibit's feeders keep on the hoof
const STOCK_LEAST := 6        # animals they keep at least, whatever lives there
const STOCK_FLOOR := 3        # and the least a small exhibit's limit can be
const GRASS_SHARE := 0.75     # of the animals the exhibit's grass could feed
const PATCH := 4              # cells: a patch of pasture is this many square (8 m)
const REGROW_DAYS := 12.0     # days for an eaten-off patch to grow back

var animals: Array[Stock] = []
var rng := RandomNumberGenerator.new()
var released := 0             # animals let out since the park was loaded
var born := 0                 # young born since then
var shot_today := 0           # and today: the restaurants' kitchens take them (saved)
var wild_count := 0           # living outside any exhibit, as of the last second
var _wild := {}               # bucket -> Array[Stock] of the wild ones
var shot := 0                 # shot by the owner since then
var _timers := {}             # feeder instance id -> game-seconds to its next animal
var _acc := 0.0
var _counter := 0
var _grid := {}               # Vector3i(kind index, bucket x, bucket z) -> Array[Stock]
var _grid_t := 0.0
var _bands := 0               # herd numbers given out so far (saved)
var _members := {}            # the same key -> Array[Stock], that herd
var _grounds := {}            # Vector3i(kind index, region, band) -> the ground that herd grazes
var starved := 0              # starved since then
var aged := 0                 # died of old age since the park was loaded
var splits := 0               # herds that have parted since the park was loaded
var _hunts: Array[Vector3] = []   # where a hunter after livestock is, this moment
var _hunt_seen: Array[float] = [] # and the share of the usual distance it is seen from (a stalker: less)
var _hunt_who: Array[Dinosaur] = []   # and who it is
var _hunt_t := 0.0
var _carn_regions := {}           # regions with a grown carnivore in them, this moment
var _guards: Array[Dinosaur] = [] # grown armed plant-eaters (`Dinosaur.guards`), this moment
var _flash := 0.0                 # the lightning's brightness as last seen
var _far_t := 0.0
var _slice := 0
var _band_t := 0.5
var _full_told := false
var clock := 0.0              # game-seconds the park's pasture has known (saved)
var grass_clock := 0.0        # the same at the season's growing rate (Wildlife.season_rate): pasture regrows by it
var lost := {}                # cause -> animals lost to hunger or thirst today
var _lost_day := -1
var _pasture := {}            # block (PATCH cells square) -> Vector2(grass left 0..1, clock then)
var coarse := true            # tests turn this off to see every animal move every step
var _turn := 0
var _paused := {}             # feeder instance id -> true while it holds back by itself
var _carcasses: Array[Stock] = []   # the dead lying about, as of the last second
var _fallen: Array[Dinosaur] = []   # a reserve's dead dinosaurs, as of the last second
var _vultures: MultiMeshInstance3D
var _sets := {}               # kind -> MultiMeshInstance3D


func _init() -> void:
	rng.seed = 0x51ee9


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for k in KINDS:
		var mesh: ArrayMesh = load("res://assets/environment/%s.res" % k)
		if mesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true      # this renderer: custom data alone becomes the color
		mm.mesh = mesh
		mm.instance_count = maxi(CEILING, Wildlife.CEILING) + 40   # and the carcasses lying about
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 600, 8000))
		add_child(mmi)
		_sets[k] = mmi
	var vm := MultiMesh.new()
	vm.transform_format = MultiMesh.TRANSFORM_3D
	# The generated vulture (tools/environment/vulture.py); the code-built bird if it is missing.
	var bird: ArrayMesh = load("res://assets/environment/vulture.res") if ResourceLoader.exists("res://assets/environment/vulture.res") else null
	vm.mesh = bird if bird != null else Effects.bird_mesh(Color(0.13, 0.11, 0.1, 1.0), Color(0.2, 0.17, 0.15, 0.0))
	vm.instance_count = VULTURES * 40
	vm.visible_instance_count = 0
	_vultures = MultiMeshInstance3D.new()
	_vultures.multimesh = vm
	_vultures.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vultures.custom_aabb = AABB(Vector3(-4000, -200, -4000), Vector3(8000, 600, 8000))
	add_child(_vultures)


static func per_day() -> float:
	return 1.0 / RELEASE_DAYS


## Kilograms of meat one feeder supplies a day, on average (half goats, half pigs).
static func supply() -> float:
	return per_day() * mean_meat()


static func mean_meat() -> float:
	var kg := 0.0
	for k in KINDS:
		kg += float(Stock.KINDS[k]["meat"])
	return kg / KINDS.size()


static func is_feeder(b: Building) -> bool:
	return b.data.get("kind", "") == "feeder" and b.data.get("diet", "") == "carnivore"


## Livestock Feeders, switched on, that open into exhibit region `r`.
static func feeders_in(r: int) -> int:
	var n := 0
	for b in Game.buildings:
		if is_feeder(b) and b.feeder_on and _opens_into(b, r):
			n += 1
	return n


static func _opens_into(b: Building, r: int) -> bool:
	for c in Game.map.access_cells(b, "dino"):
		if Game.map.region_of(c) == r:
			return true
	return false


## Kilograms of meat a day the carnivores living in region `r` need from the
## feeders (a Spinosaurus catches the other half of its food itself).
static func demand(r: int) -> float:
	var kg := 0.0
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore() and not d.loose and d.exhibit_region() == r:
			kg += d.food_per_day() * (0.5 if d.swims() else 1.0)
	return kg


var _tally: Dictionary[String, int] = {}
var _tally_changes := -1
var _tally_size := -1


## Living animals: all, or of one kind.
func count(kind := "") -> int:
	# Asked many times a frame (every birth and feeder asks for room), so the
	# answers are kept until an animal is added, removed or dies.
	if _tally_changes != Stock.changes or _tally_size != animals.size():
		_tally_changes = Stock.changes
		_tally_size = animals.size()
		_tally.clear()
	if _tally.has(kind):
		return _tally[kind]
	var n := 0
	for a in animals:
		if not a.dead and (kind == "" or a.kind == kind):
			n += 1
	_tally[kind] = n
	return n


## Animals that may still be born or let out: `CEILING` less the living, or in
## a nature reserve the island's one limit shared with the dinosaurs and their
## eggs (`Wildlife.room`).
func room() -> int:
	if Game.reserve and Game.wildlife != null:
		return Game.wildlife.room()
	return CEILING - count()


func full() -> bool:
	return room() <= 0


## Living animals from feeder `b`.
func alive(b: Building) -> int:
	var n := 0
	for a in animals:
		if a.feeder == b and not a.dead:
			n += 1
	return n


## Game-seconds until `b` lets its next animal out; -1 while it does not.
## Living goats and pigs in region `r`.
func in_region(r: int) -> int:
	var n := 0
	for a in animals:
		if not a.dead and a.region == r:
			n += 1
	return n


## The numbers a feeder that opens into an exhibit keeps it between:
## (starts again at, pauses at); zero for one that stands in the open. Enough
## is `STOCK_DAYS` days of meat for the carnivores living there, at least
## `STOCK_LEAST` animals, and never more than the exhibit's grass can feed.
func limits(b: Building, c := Vector2i(-9, -9)) -> Vector2i:
	if c == Vector2i(-9, -9):
		c = _release_cell(b)
	if c == ParkMap.NO_CELL:
		return Vector2i.ZERO
	return limits_region(Game.map.region_of(c))


## The same for exhibit `r` itself (zero if it is not an exhibit).
func limits_region(r: int) -> Vector2i:
	if not Game.map.is_exhibit(r):
		return Vector2i.ZERO
	var high := maxi(STOCK_LEAST, ceili(demand(r) * STOCK_DAYS / mean_meat()))
	var grass := floori(Game.map.region_size(r) / float(PATCH * PATCH) * GRASS_SHARE)
	high = maxi(STOCK_FLOOR, mini(high, grass))
	return Vector2i(maxi(1, high / 3), high)


## Wild: living outside any exhibit, in the open country or about the park.
func is_wild(a: Stock) -> bool:
	return not a.dead and a.region >= 0 and not Game.map.is_exhibit(a.region)


## Wild goats and pigs within `r` meters of `p` (as of the last second).
func wild_near(p: Vector3, r: float) -> int:
	if wild_count == 0:
		return 0
	var n := 0
	var x0 := floori((p.x - r) / BUCKET)
	var x1 := floori((p.x + r) / BUCKET)
	var z0 := floori((p.z - r) / BUCKET)
	var z1 := floori((p.z + r) / BUCKET)
	for bx in range(x0, x1 + 1):
		for bz in range(z0, z1 + 1):
			var cell: Variant = _wild.get(Vector2i(bx, bz))
			if cell == null:
				continue
			for a: Stock in cell:
				if is_instance_valid(a) and not a.dead and Vector2(a.position.x - p.x, a.position.z - p.z).length_squared() < r * r:
					n += 1
	return n


## The wild animal nearest `p`, grown ones first (null: none).
func wild_nearest(p: Vector3) -> Stock:
	var best: Stock = null
	var best_d := INF
	for a in animals:
		if not is_wild(a) or a.is_queued_for_deletion():
			continue
		var dist := a.position.distance_squared_to(p) + (0.0 if a.growth >= 1.0 else 1.0e6)
		if dist < best_d:
			best_d = dist
			best = a
	return best


## Exhibits with a carnivore living in them: region -> true.
func hunters_exhibits() -> Dictionary:
	var out := {}
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore() and not d.loose and not d.carried:
			var r := d.exhibit_region()
			if Game.map.is_exhibit(r):
				out[r] = true
	return out


## Carnivores' exhibits that have run low on livestock (at or under the
## number at which their feeders start again).
func needy() -> Array[int]:
	var out: Array[int] = []
	for r: int in hunters_exhibits():
		if in_region(r) <= limits_region(r).x:
			out.append(r)
	return out


## The carnivores' exhibit that could best do with another animal (-1: none).
func best_exhibit() -> int:
	var best := -1
	var best_s := INF
	for r: int in hunters_exhibits():
		var s := float(in_region(r)) / float(maxi(1, limits_region(r).y))
		if s < best_s:
			best_s = s
			best = r
	return best


## Where to let an animal out in exhibit `r`: at a feeder that opens into it,
## else the open cell of it nearest `near`.
func exhibit_cell(r: int, near: Vector3) -> Vector2i:
	var map := Game.map
	for b in Game.buildings:
		if is_feeder(b):
			for c in map.access_cells(b, "dino"):
				if map.is_walkable(c) and map.region_of(c) == r:
					return c
	var cells: PackedInt32Array = map.region_cells.get(r, PackedInt32Array())
	var best := ParkMap.NO_CELL
	var best_d := INF
	var stride := maxi(1, cells.size() / 60)
	for k in range(0, cells.size(), stride):
		var c := map.cell_of(cells[k])
		var dist := map.cell_center(c).distance_squared_to(near)
		if dist < best_d and map.is_walkable(c):
			best_d = dist
			best = c
	return best


## Puts an animal that was carried (its `to_row`) down at cell `c`.
func put(row: Array, c: Vector2i) -> Stock:
	var a := Stock.new()
	a.from_row(row)
	a.position = Game.map.cell_center(c)
	a.position.y = Game.map.road_y(a.position.x, a.position.z)
	a._anchor = a.position
	a.region = Game.map.region_of(c)
	a.band = 0
	a._think = rng.randf() * 0.5
	a._wait = rng.randf_range(1.0, 4.0)
	a._lead_t = rng.randf_range(30.0, 90.0)
	Game.entities.add_child(a)
	animals.append(a)
	_grid_t = 0.0
	return a


## Animals shot from the helicopter today: the count, which starts again.
func take_shot_today() -> int:
	var n := shot_today
	shot_today = 0
	return n


## Whether `b` has paused itself because its exhibit has enough.
func paused(b: Building) -> bool:
	return _paused.has(b.get_instance_id())


func next_release(b: Building) -> float:
	if not b.feeder_on or paused(b) or full() or _release_cell(b) == ParkMap.NO_CELL:
		return -1.0
	return maxf(0.0, float(_timers.get(b.get_instance_id(), FIRST)))


## Dusk to dawn: the herds stand together and rest (a reserve's whole night too).
func night() -> bool:
	return Game.dark() or Game.day_time > 0.93 or Game.day_time < 0.02


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt > 0.0:
		_step(dt)
	if not _sets.is_empty():
		_draw(delta)


func _step(dt: float) -> void:
	clock += dt
	grass_clock += dt * (Wildlife.season_rate() if Game.reserve else 1.0)
	_grid_t -= dt
	if _grid_t <= 0.0:
		_grid_t = 1.0
		_rebuild_grid()
		_watch_carcasses()
	# The herds half a second after the grid, so the two never share a frame.
	_band_t -= dt
	if _band_t <= 0.0:
		_band_t = 1.0
		_band()
	_hunt_t -= dt
	if _hunt_t <= 0.0:
		_hunt_t = 0.3
		_hunts.clear()
		_hunt_seen.clear()
		_hunt_who.clear()
		_dinos.clear()
		_carn_regions.clear()
		_guards.clear()
		for d in Game.dinosaurs:
			if d.dead or d.carried or d.is_queued_for_deletion():
				continue
			if d.is_carnivore() and d.growth > 0.3:
				_carn_regions[d.exhibit_region()] = true
			elif d.guards():
				_guards.append(d)
			var key := Vector2i(floori(d.position.x / BUCKET), floori(d.position.z / BUCKET))
			if not _dinos.has(key):
				_dinos[key] = []
			(_dinos[key] as Array).append(d)
			if d.state == Dinosaur.State.HUNT and is_instance_valid(d._target) and d._target is Stock:
				_hunt_who.append(d)
				_hunts.append(d.position)
				# A hunter still creeping up (`Dinosaur.stalking`) is seen from closer.
				_hunt_seen.append((STALK_SEEN if d.get("stalking") == true else 1.0) * (Dinosaur.NIGHT_SIGHT if Game.dark() else 1.0))
	# A lightning strike: some of every herd start and run a few steps.
	var ev: Events = Game.events
	if ev != null:
		if ev.flash > _flash + 0.5:
			thunder()
		_flash = ev.flash
	# Animals out of sight move in half-second steps, the rest every frame;
	# a tenth of them at a time, so a thousand never step in one frame.
	_far_t += dt
	var far := _far_t >= 0.5 / FAR_SLICES
	if far:
		_far_t = 0.0
		_slice = (_slice + 1) % FAR_SLICES
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := cam.global_position if cam != null else Vector3.INF
	_turn += 1
	var i := animals.size() - 1
	while i >= 0:
		var a := animals[i]
		i -= 1
		var due := far and (i + 1) % FAR_SLICES == _slice
		if due:
			var gap := 0.0 if eye == Vector3.INF else a.position.distance_squared_to(eye)
			a.near_camera = gap < SHOW_REACH * SHOW_REACH
			a.close = gap < CLOSE_REACH * CLOSE_REACH
		# Close to the camera every frame, further off every third, out of
		# sight in half-second steps.
		a.owed += dt
		if due or (a.near_camera and eye != Vector3.INF and (a.close or not coarse or (i + _turn) % 3 == 0)):
			a.step(a.owed)
			a.owed = 0.0
	_acc += dt
	if _acc < 1.0:
		return
	var step := _acc
	_acc = 0.0
	var seen := {}
	var room := not full()
	if room:
		_full_told = false
	for b in Game.buildings:
		if not is_feeder(b) or b.is_queued_for_deletion():
			continue
		var id := b.get_instance_id()
		seen[id] = true
		var left := float(_timers.get(id, FIRST))
		var c := _release_cell(b)
		# A feeder in an exhibit pauses itself when the exhibit has enough
		# and starts again when they run low (Matt, 2026-12-09).
		var lim := limits(b, c)
		if lim.y > 0 and b.feeder_on:
			var n := in_region(Game.map.region_of(c))
			if n >= lim.y:
				_paused[id] = true
			elif n <= lim.x:
				_paused.erase(id)
		else:
			_paused.erase(id)
		if _paused.has(id):
			left = minf(left, FIRST)
		elif b.feeder_on and room:
			if c != ParkMap.NO_CELL:
				left -= step
				if left <= 0.0:
					release(b, c)
					left = RELEASE_DAYS * Game.DAY_LENGTH
					room = not full()
		_timers[id] = left
	for id: int in _timers.keys():
		if not seen.has(id):
			_timers.erase(id)
			_paused.erase(id)
	if not room and not _full_told:
		_full_told = true
		if Game.reserve:
			Game.post("The island is full: %d animals in all. No more eggs are laid or young born until there are fewer." % Wildlife.CEILING, "warn")
		else:
			Game.post("The park is overrun: %d goats and pigs. The feeders let no more out and none are born until there are fewer. Switch feeders off, or thin the herds from the helicopter." % count(), "warn")


## Where `b` lets an animal out: a walkable cell beside it, in an exhibit with
## a living carnivore if it opens into one, else any. NO_CELL if it is walled in.
func _release_cell(b: Building) -> Vector2i:
	var map := Game.map
	var wanted := {}
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore() and not d.loose and not d.carried:
			wanted[d.exhibit_region()] = true
	var any := ParkMap.NO_CELL
	for c in map.access_cells(b, "dino"):
		if not map.is_walkable(c):
			continue
		var r := map.region_of(c)
		if r >= 0 and wanted.has(r) and map.is_exhibit(r):
			return c
		if any == ParkMap.NO_CELL and r >= 0:
			any = c
	return any


## Lets an animal out of `b` at `c`: `kind`, or a goat or a pig with equal chance.
func release(b: Building, c: Vector2i, kind := "") -> Stock:
	if kind == "":
		kind = KINDS[rng.randi() % KINDS.size()]
	var a := _make(kind, c, b)
	released += 1
	return a


## A grown animal set down by hand (a nature reserve): males and females in
## turn, old enough to breed. Null at the ceiling.
func release_grown(kind: String, c: Vector2i) -> Stock:
	if full():
		return null
	var a := _make(kind, c, null)
	_hand_turn[kind] = int(_hand_turn.get(kind, 0)) + 1
	a.male = int(_hand_turn[kind]) % 2 == 0
	a.age = float(a.data["mature"])
	a.life += a.age
	a.by_hand = true
	a.display_name = "%s %d" % [a.data["name"], a.number]
	return a


func _make(kind: String, c: Vector2i, from: Building) -> Stock:
	var a := Stock.new()
	a.setup(kind, c, from, rng)
	_counter += 1
	a.number = _counter
	a.display_name = "%s %d" % [a.data["name"], a.number]
	a.region = Game.map.region_of(c)
	Game.entities.add_child(a)
	animals.append(a)
	_grid_t = 0.0
	return a


## `mother` has her young beside her, as many as the park has room for.
func birth(mother: Stock) -> int:
	var litter: Array = mother.data["litter"]
	var n := mini(rng.randi_range(int(litter[0]), int(litter[1])), room())
	for i in maxi(n, 0):
		var a := _make(mother.kind, mother.cell(), null)
		var at := mother.position + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
		# Never the far side of a fence from her.
		a.position = at if mother._clear(mother.position, at) else mother.position
		a.region = mother.region
		a.born = true
		a.growth = 0.0
		a.age = 0.0
		a.meat = a.full_meat()
		a.mother = mother
		a._anchor = mother._anchor
		a.band = mother.band
		born += 1
	if Game.reserve and Game.wildlife != null:
		Game.wildlife.born_today += maxi(n, 0)
	return maxi(n, 0)


## One has been killed: the herd about it bolts.
func died(a: Stock) -> void:
	if Game.reserve and Game.wildlife != null:
		Game.wildlife.note_stock_death(a)
	if a.cause == "died of old age":
		aged += 1
		return
	if a.cause == "starved" or a.cause == "died of thirst":
		if a.cause == "starved":
			starved += 1
		# Nothing to run from; the player is told once a day.
		if _lost_day != Game.day:
			_lost_day = Game.day
			lost.clear()
		lost[a.cause] = int(lost.get(a.cause, 0)) + 1
		if int(lost[a.cause]) == 1:
			if Game.reserve:
				pass   # a reserve only logs deaths (the Reserve window counts them)
			elif a.cause == "starved":
				Game.post("Livestock are starving: %s has died. They live on grass, and where too many graze one piece of ground it is eaten bare. Give them more room, switch feeders off or thin the herd." % a.display_name, "warn")
			else:
				Game.post("Livestock are dying of thirst: %s has died. They drink from ponds and lakes they can walk to: dig a pond where they are kept." % a.display_name, "warn")
		return
	if a.cause == "shot":
		shot += 1
		shot_today += 1
	scare(a.position, 30.0)


## Grass left on the patch cell `c` is in, 0..1; none on paving, road or track.
func pasture(c: Vector2i) -> float:
	var map := Game.map
	var i := map.idx_v(c)
	if map.path[i] != 0 or map.road[i] != 0 or map.track[i] != 0:
		return 0.0
	var e: Variant = _pasture.get(Vector2i(c.x / PATCH, c.y / PATCH))
	if e == null:
		return 1.0
	return minf(1.0, (e as Vector2).x + (grass_clock - (e as Vector2).y) / (REGROW_DAYS * Game.DAY_LENGTH))


## An animal at `c` eats up to `want` of its patch: what it got.
func graze(c: Vector2i, want: float) -> float:
	var have := pasture(c)
	var got := minf(have, want)
	if got > 0.0:
		_pasture[Vector2i(c.x / PATCH, c.y / PATCH)] = Vector2(have - got, grass_clock)
	return got


func forget(a: Stock) -> void:
	animals.erase(a)
	# Out of its herd's list too, at once: the lists are made again only once
	# a second, and a herd mate deciding before then met a freed animal
	# (an error each time on Matt's Day 48 park, and its decision lost).
	for g: Array in _members.values():
		g.erase(a)
	_grid_t = 0.0


## A fright at `p` (gunfire): every animal within `r` runs from it.
func scare(p: Vector3, r: float) -> void:
	for a in animals:
		if not a.dead and a.position.distance_squared_to(p) < r * r:
			a.scare(p)


func _rebuild_grid() -> void:
	_grid.clear()
	_wild.clear()
	wild_count = 0
	_carcasses.clear()
	for a in animals:
		if a.dead:
			if not a.is_queued_for_deletion():
				_carcasses.append(a)
			continue
		var key := Vector3i(KINDS.find(a.kind), floori(a.position.x / BUCKET), floori(a.position.z / BUCKET))
		if not _grid.has(key):
			_grid[key] = []
		(_grid[key] as Array).append(a)
		if is_wild(a):
			wild_count += 1
			var wkey := Vector2i(key.y, key.z)
			if not _wild.has(wkey):
				_wild[wkey] = []
			(_wild[wkey] as Array).append(a)


## Vultures (Matt, 2026-12-09) come to a carcass in the wild only while no
## living animal, livestock or dinosaur, is within `VULTURE_CLEAR` of it.
## In a nature reserve they come to a dinosaur's carcass on land too
## (Matt, 2026-12-11): there they are only drawn and take nothing.
func _watch_carcasses() -> void:
	for a in _carcasses:
		a.lonely = a.region >= 0 and not Game.map.is_exhibit(a.region) and _left_alone(a.position)
	_fallen.clear()
	if not Game.reserve:
		return
	for d: Dinosaur in Game.dinosaurs:
		if d.dead and not d.is_queued_for_deletion():
			d.lonely = Game.map.region_of(d.cell()) >= 0 and _left_alone(d.position)
			_fallen.append(d)


func _left_alone(at: Vector3) -> bool:
	var r := VULTURE_CLEAR
	var x0 := floori((at.x - r) / BUCKET)
	var x1 := floori((at.x + r) / BUCKET)
	var z0 := floori((at.z - r) / BUCKET)
	var z1 := floori((at.z + r) / BUCKET)
	for k in KINDS.size():
		for bx in range(x0, x1 + 1):
			for bz in range(z0, z1 + 1):
				var cell: Variant = _grid.get(Vector3i(k, bx, bz))
				if cell == null:
					continue
				for o: Stock in cell:
					if is_instance_valid(o) and not o.dead and o.position.distance_squared_to(at) < r * r:
						return false
	for d: Dinosaur in Game.dinosaurs:
		if not d.dead and d.position.distance_squared_to(at) < r * r:
			return false
	return true


## The nearest carcass with meat on it that pig `a` can see and reach: a
## goat's, or a dinosaur's that no living dinosaur is standing over.
func carrion(a: Stock) -> Node3D:
	var best: Node3D = null
	var best_d := Stock.SENSE * Stock.SENSE
	for c in _carcasses:
		if not is_instance_valid(c) or c.kind != "goat" or c.meat <= 0.05 or c.region != a.region:
			continue
		var dist := c.position.distance_squared_to(a.position)
		if dist < best_d:
			best_d = dist
			best = c
	for d: Dinosaur in Game.dinosaurs:
		if not d.dead or d.carcass <= 0.0 or d.is_queued_for_deletion():
			continue
		var dist := d.position.distance_squared_to(a.position)
		if dist >= best_d or Game.map.region_of(d.cell()) != a.region:
			continue
		var guarded := false
		for o: Dinosaur in dinos_near(d.position, Stock.CARRION_CLEAR):
			if o != d and o.position.distance_squared_to(d.position) < Stock.CARRION_CLEAR * Stock.CARRION_CLEAR:
				guarded = true
				break
		if not guarded:
			best_d = dist
			best = d
	return best


## Kilograms of meat left on a carcass, a goat's or a dinosaur's.
static func meat_on(c: Node3D) -> float:
	if c is Stock:
		return (c as Stock).meat
	var d := c as Dinosaur
	return d.carcass * _kg_per_unit(d)


## Takes `kg` off a carcass (a dinosaur's is counted in its own units).
static func take_meat(c: Node3D, kg: float) -> void:
	if c is Stock:
		(c as Stock).meat -= kg
	else:
		var d := c as Dinosaur
		d.carcass = maxf(0.0, d.carcass - kg / _kg_per_unit(d))


static func _kg_per_unit(d: Dinosaur) -> float:
	# About half its weight is meat; `carcass` starts at its health over 100.
	return maxf(1.0, d.weight_kg() * 0.5 / maxf(0.01, d.max_health() / 100.0))


## Herds (Matt, 2026-12-09: a herd that gets too big parts in two). Every
## animal has a herd number, `Stock.band`, and heeds only its own herd. Once a
## second: one with none joins the nearest herd of its kind with room, or
## starts one; a herd too small to breed joins a neighbor with room; and one
## that has reached its kind's `split` parts down the middle, the half
## further out leaving behind its own oldest for ground of its own.
func _band() -> void:
	var groups := {}
	for a in animals:
		if a.dead or a.band == 0 or a.is_queued_for_deletion():
			continue
		var key := _band_key(a)
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(a)
	for a in animals:
		if a.dead or a.band != 0 or a.is_queued_for_deletion():
			continue
		var split := int(a.data["split"])
		var best: Stock = null
		var best_d := INF
		for o: Stock in near(a, Stock.SENSE):
			var dist := o.position.distance_squared_to(a.position)
			if o.band != 0 and dist < best_d and (groups.get(_band_key(o), []) as Array).size() < split:
				best_d = dist
				best = o
		if best != null:
			a.band = best.band
			a._anchor = best._anchor
		else:
			_bands += 1
			a.band = _bands
		var key := _band_key(a)
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(a)
	for key: Vector3i in groups.keys():
		var g: Array = groups[key]
		if g.is_empty():
			continue
		var first: Stock = g[0]
		var split := int(first.data["split"])
		if g.size() < Stock.SMALL:
			# Too few to breed: in with a neighbor.
			var best: Stock = null
			var best_d := Stock.JOIN_REACH * Stock.JOIN_REACH
			for o: Stock in near(first, Stock.JOIN_REACH):
				var dist := o.position.distance_squared_to(first.position)
				if o.band != first.band and o.band != 0 and dist < best_d and (groups.get(_band_key(o), []) as Array).size() + g.size() <= split:
					best_d = dist
					best = o
			if best != null:
				var to: Array = groups.get(_band_key(best), [])
				for a: Stock in g:
					a.band = best.band
					a._anchor = best._anchor
					to.append(a)
				g.clear()
		elif g.size() >= split:
			_part(g)
	_grounds.clear()
	_members.clear()
	for a in animals:
		if a.dead or a.band == 0 or a.is_queued_for_deletion():
			continue
		var key := _band_key(a)
		if not _members.has(key):
			_members[key] = []
		(_members[key] as Array).append(a)
		if not _grounds.has(key) and a._anchor != Vector3.INF:
			_grounds[key] = a._anchor


## The herd `a` belongs to, itself among them, as of the last second.
func band_of(a: Stock) -> Array:
	return _members.get(_band_key(a), [])


func _band_key(a: Stock) -> Vector3i:
	return Vector3i(KINDS.find(a.kind), a.region, a.band)


## Parts herd `g` in two: the half furthest out along its longest line goes
## (the young with their mothers), behind its oldest, to ground of its own.
func _part(g: Array) -> void:
	var center := Vector3.ZERO
	for a: Stock in g:
		center += a.position
	center /= float(g.size())
	var far: Stock = g[0]
	for a: Stock in g:
		if a.position.distance_squared_to(center) > far.position.distance_squared_to(center):
			far = a
	var dir := Vector3(far.position.x - center.x, 0, far.position.z - center.z)
	if dir.length() < 0.1:
		var turn := rng.randf() * TAU
		dir = Vector3(sin(turn), 0, cos(turn))
	dir = dir.normalized()
	var order := g.duplicate()
	order.sort_custom(func(a: Stock, b: Stock) -> bool:
		var da := (a.position - center).dot(dir)
		var db := (b.position - center).dot(dir)
		return da > db if da != db else a.number < b.number)
	_bands += 1
	var gone: Array[Stock] = []
	for i in order.size() / 2:
		var a: Stock = order[i]
		a.band = _bands
		gone.append(a)
	for a: Stock in g:
		if a.mother != null and is_instance_valid(a.mother) and not a.mother.dead and a.mother.band != a.band and g.has(a.mother):
			a.band = a.mother.band
			if a.band == _bands:
				gone.append(a)
			else:
				gone.erase(a)
	if gone.is_empty() or gone.size() == g.size():
		return
	var lead: Stock = gone[0]
	for a in gone:
		if a.age > lead.age or (a.age == lead.age and a.number < lead.number):
			lead = a
	# Somewhere out the way they already stand, as far as a herd wanders.
	var spread: float = lead.data["spread"]
	var ground := Vector3.INF
	for reach: float in [5.0, 3.5, 2.0]:
		ground = lead._fresh_ground(center + dir * spread * reach, 4)
		if ground != Vector3.INF:
			break
	if ground == Vector3.INF:
		ground = lead.position
	for a in gone:
		a._anchor = ground
	lead._lead_t = rng.randf_range(90.0, 160.0)
	splits += 1


## Whether another herd of `a`'s kind grazes within reach of `p`.
func ground_taken(a: Stock, p: Vector3) -> bool:
	var k := KINDS.find(a.kind)
	var apart: float = float(a.data["spread"]) * 3.0
	for key: Vector3i in _grounds:
		if key.x == k and key.y == a.region and key.z != a.band and (_grounds[key] as Vector3).distance_squared_to(p) < apart * apart:
			return true
	return false


## The living animals of `a`'s kind within `r` meters of it (not itself).
func near(a: Stock, r: float, most := 1000) -> Array:
	var out := []
	var k := KINDS.find(a.kind)
	var x0 := floori((a.position.x - r) / BUCKET)
	var x1 := floori((a.position.x + r) / BUCKET)
	var z0 := floori((a.position.z - r) / BUCKET)
	var z1 := floori((a.position.z + r) / BUCKET)
	for bx in range(x0, x1 + 1):
		for bz in range(z0, z1 + 1):
			var cell: Variant = _grid.get(Vector3i(k, bx, bz))
			if cell == null:
				continue
			for o: Stock in cell:
				if o != a and not o.dead and is_instance_valid(o) and o.region == a.region and o.position.distance_squared_to(a.position) < r * r:
					out.append(o)
					if out.size() >= most:
						return out
	return out


## The nearest living animal of `a`'s kind in the same region, within `r`.
func nearest_kin(a: Stock, r: float) -> Stock:
	var best: Stock = null
	var best_d := r * r
	var region := Game.map.region_of(a.cell())
	for o in animals:
		if o == a or o.dead or o.kind != a.kind:
			continue
		var dist := o.position.distance_squared_to(a.position)
		if dist < best_d and Game.map.region_of(o.cell()) == region:
			best_d = dist
			best = o
	return best


## Where the nearest dinosaur hunting livestock within `r` of `p` is (INF: none).
func hunter_near(p: Vector3, r: float) -> Vector3:
	var best := Vector3.INF
	var best_d := r * r
	var i := _hunt_index(p, r)
	return _hunts[i] if i >= 0 else Vector3.INF


## The hunter `hunter_near` would see, itself (null: none).
func hunter_at(p: Vector3, r: float) -> Dinosaur:
	var i := _hunt_index(p, r)
	if i < 0 or not is_instance_valid(_hunt_who[i]) or _hunt_who[i].dead:
		return null
	return _hunt_who[i]


func _hunt_index(p: Vector3, r: float) -> int:
	var best := -1
	var best_d := r * r
	for i in _hunts.size():
		var dist := _hunts[i].distance_squared_to(p)
		var seen := r * _hunt_seen[i]
		if dist < best_d and dist < seen * seen:
			best_d = dist
			best = i
	return best


## Living dinosaurs within about `r` meters of `p` (by the grid of the last
## look, a few times a second: check the distance yourself).
func dinos_near(p: Vector3, r: float) -> Array:
	var out := []
	for bx in range(floori((p.x - r) / BUCKET), floori((p.x + r) / BUCKET) + 1):
		for bz in range(floori((p.z - r) / BUCKET), floori((p.z + r) / BUCKET) + 1):
			var here: Variant = _dinos.get(Vector2i(bx, bz))
			if here != null:
				for d: Variant in here:
					if is_instance_valid(d) and not (d as Dinosaur).dead:
						out.append(d)
	return out


## Whether a grown carnivore lives in region `r` (as of the last look).
func carnivore_in(r: int) -> bool:
	return _carn_regions.has(r)


## The nearest grown armed plant-eater in region `r` within `reach` of `p` (null: none).
func guard_near(p: Vector3, r: int, reach: float) -> Dinosaur:
	var best: Dinosaur = null
	var best_d := reach * reach
	for d in _guards:
		if not is_instance_valid(d) or d.dead:
			continue
		var dist := d.position.distance_squared_to(p)
		if dist < best_d and Game.map.region_of(d.cell()) == r:
			best_d = dist
			best = d
	return best


## Thunder: a third of the animals start and run a few steps (the rest of
## their herds follow the alarm).
func thunder() -> void:
	for a in animals:
		if not a.dead and rng.randf() < 0.35:
			var ang := rng.randf() * TAU
			a.scare(a.position + Vector3(sin(ang), 0, cos(ang)) * 8.0, rng.randf_range(1.5, 3.0))


## One of them was killed at `p`: the herds keep off that ground for a while.
func mark_kill(p: Vector3, r: int) -> void:
	_kills.append([p, clock, r])
	if _kills.size() > DREAD_KEPT:
		_kills.remove_at(0)


## How much livestock shuns the ground at `p` in region `r`, 0 to 1: nearer a
## kill and sooner after it is worse.
func dread_at(p: Vector3, r: int) -> float:
	var worst := 0.0
	var span := DREAD_DAYS * Game.DAY_LENGTH
	var i := _kills.size() - 1
	while i >= 0:
		var k: Array = _kills[i]
		var age := clock - float(k[1])
		if age > span or age < 0.0:
			_kills.remove_at(i)
		elif int(k[2]) == r:
			var at: Vector3 = k[0]
			var dist := Vector2(at.x - p.x, at.z - p.z).length()
			if dist < DREAD_REACH:
				worst = maxf(worst, (1.0 - age / span) * (1.0 - dist / DREAD_REACH))
		i -= 1
	return worst


## The nearest animal in region `r`: alive (to hunt) or a carcass with meat on it.
func nearest(from: Vector3, r: int, carcass: bool) -> Stock:
	var best: Stock = null
	var best_d := INF
	for a in animals:
		if a.dead != carcass or (carcass and a.meat <= 0.05) or a.is_queued_for_deletion():
			continue
		var dist := from.distance_squared_to(a.position)
		if dist < best_d and Game.map.region_of(a.cell()) == r:
			best_d = dist
			best = a
	return best


## The animal a ray from `from` along `dir` passes nearest to, within `slack`
## meters of its body and `reach` along the ray. With `living` only the living.
func pick(from: Vector3, dir: Vector3, reach: float, slack: float, living := false) -> Stock:
	var best: Stock = null
	var best_t := reach
	for a in animals:
		if living and a.dead:
			continue
		var p := a.position + Vector3(0, 0.4 * a.size(), 0)
		var t := (p - from).dot(dir)
		if t > 0.0 and t < best_t and (from + dir * t).distance_to(p) < slack + 0.5 * a.size():
			best_t = t
			best = a
	return best


func _draw(step: float) -> void:
	if Game.no_draw:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var used := {}
	for k in KINDS:
		used[k] = 0
	for a in animals:
		if not _sets.has(a.kind) or a.position.distance_squared_to(eye) > SHOW_REACH * SHOW_REACH:
			continue
		var mm: MultiMesh = _sets[a.kind].multimesh
		var i: int = used[a.kind]
		if i >= mm.instance_count:
			continue
		used[a.kind] = i + 1
		var s := a.size()
		var basis := Basis(Vector3.UP, a.heading)
		var at := a.position
		if a.dead:
			# Lies on its side.
			basis = basis * Basis(Vector3.BACK, PI * 0.5)
			at.y += 0.16 * s
		mm.set_instance_transform(i, Transform3D(basis.scaled(Vector3(s, s, s)), at))
		# The stride grows with its pace and the head goes down and comes
		# up over a moment: nothing snaps.
		var stride := 0.0
		if not a.dead:
			stride = maxf(clampf(a.speed / float(a.data["run"]) * 1.3, 0.0, 1.0), 0.35 * clampf(a.speed / (0.5 * float(a.data["walk"])), 0.0, 1.0))
		# Head down to graze when still, and to butt a rival on the run.
		var lowered := a.head_down and not a.dead and (a.speed < 0.05 or a.state == "butt")
		a.head = move_toward(a.head, 1.0 if lowered else 0.0, step * (5.0 if a.state == "butt" else 2.2))
		# Lying down (resting, wallowing) folds the legs under it over a second or two.
		a.lie = move_toward(a.lie, 1.0 if a.lying() else 0.0, step * 1.2)
		# w: whole part the mud on it in fifteenths, fraction how far it is lying down.
		var w := floorf(clampf(a.mud, 0.0, 1.0) * 15.0) + minf(a.lie, 0.99)
		mm.set_instance_custom_data(i, Color(fposmod(a.phase * 0.5, 1.0), stride, a.head * a.head * (3.0 - 2.0 * a.head), w))
		mm.set_instance_color(i, Color.WHITE)
	for k in KINDS:
		if _sets.has(k):
			(_sets[k].multimesh as MultiMesh).visible_instance_count = used[k]
	# Vultures: one or two circle down over a carcass left alone, then stand on it.
	var vm := _vultures.multimesh
	var n := 0
	for a in _carcasses:
		if is_instance_valid(a):
			n = _draw_vultures(vm, n, eye, a.position, a.vulture_t - (a.vulture_wait() - Stock.VULTURE_GLIDE), a.vulture_count(), a.number, Vector3(0, 0.35, 0), 0.9)
	for d in _fallen:
		if is_instance_valid(d):
			n = _draw_vultures(vm, n, eye, d.position, d.vulture_t - (d.vulture_wait() - Stock.VULTURE_GLIDE), d.vulture_count(), d.number, d.vulture_perch(), d.girth() * 0.35)
	vm.visible_instance_count = n


## Writes the birds of one carcass at `at0` from instance `n` on and returns
## the next free instance. `since`: seconds since the first was seen, `out`:
## how far from `perch`, the place on or by it where they stand, each one is.
func _draw_vultures(vm: MultiMesh, n: int, eye: Vector3, at0: Vector3, since: float, count: int, number: int, perch: Vector3, out: float) -> int:
	if n + VULTURES > vm.instance_count or since <= 0.0 or at0.distance_squared_to(eye) > SHOW_REACH * SHOW_REACH:
		return n
	for j in count:
		# The second comes a little behind the first.
		var down := clampf((since - j * 4.0) / Stock.VULTURE_GLIDE, 0.0, 1.0)
		if down <= 0.0:
			continue
		var at := at0
		var basis: Basis
		if down >= 1.0:
			# Down and feeding: reared up at its side, wings going.
			var side := j * PI + number
			at += perch + Vector3(sin(side), 0.0, cos(side)) * out
			basis = Basis(Vector3.UP, side + PI) * Basis(Vector3.RIGHT, -0.9)
		else:
			var turn := clock * 0.5 + j * PI + number
			var rad := lerpf(9.0, 1.5, down)
			at += Vector3(perch.x, 0.0, perch.z) * down + Vector3(cos(turn) * rad, lerpf(18.0, perch.y + 0.25, down), sin(turn) * rad)
			basis = Basis.looking_at(-Vector3(-sin(turn), 0, cos(turn)), Vector3.UP)
		vm.set_instance_transform(n, Transform3D(basis, at))
		n += 1
	return n


func to_dict() -> Dictionary:
	var rows := []
	for a in animals:
		if not a.dead:
			rows.append(a.to_row())
	var timers := {}
	for b in Game.buildings:
		if is_feeder(b) and _timers.has(b.get_instance_id()):
			timers["%d,%d" % [b.origin.x, b.origin.y]] = snappedf(float(_timers[b.get_instance_id()]), 0.1)
	# Pasture that has been eaten into, as it stands now.
	var eaten := []
	for b: Vector2i in _pasture:
		var e: Vector2 = _pasture[b]
		var left := minf(1.0, e.x + (grass_clock - e.y) / (REGROW_DAYS * Game.DAY_LENGTH))
		if left < 0.97:
			eaten.append([b.x, b.y, snappedf(left, 0.01)])
	# One in the back of a ranger's jeep is saved where it was caught.
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if not v.caught.is_empty():
				rows.append(v.caught)
	return {"animals": rows, "timers": timers, "counter": _counter, "pasture": eaten, "shot_today": shot_today, "bands": _bands}


func from_dict(d: Dictionary) -> void:
	for a in animals.duplicate():
		a.remove()
	_counter = int(d.get("counter", 0))
	_pasture.clear()
	shot_today = int(d.get("shot_today", 0))
	_bands = int(d.get("bands", 0))
	clock = 0.0
	grass_clock = 0.0
	for row: Array in d.get("pasture", []):
		_pasture[Vector2i(int(row[0]), int(row[1]))] = Vector2(float(row[2]), 0.0)
	for row: Array in d.get("animals", []):
		if row.size() < 13 or not Stock.KINDS.has(String(row[0])):
			continue
		var a := Stock.new()
		a.from_row(row)
		a.region = Game.map.region_of(a.cell())
		a._think = rng.randf() * 0.5
		a._wait = rng.randf_range(1.0, 4.0)
		a._lead_t = rng.randf_range(30.0, 90.0)
		Game.entities.add_child(a)
		animals.append(a)
	# The young find their mothers again (saved by her number).
	var by_number := {}
	for a in animals:
		by_number[a.number] = a
	for a in animals:
		if a.mother_number >= 0 and a.growth < 1.0 and by_number.has(a.mother_number) and by_number[a.mother_number] != a:
			a.mother = by_number[a.mother_number]
		a.mother_number = -1
	var timers: Dictionary = d.get("timers", {})
	for b in Game.buildings:
		var key := "%d,%d" % [b.origin.x, b.origin.y]
		if is_feeder(b) and timers.has(key):
			_timers[b.get_instance_id()] = float(timers[key])
	_grid_t = 0.0
