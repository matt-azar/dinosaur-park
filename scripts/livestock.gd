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
## The animals live in rows of the native library (`Animals`,
## docs/perf/animals.md). This node runs their tick (`sim_tick`, the
## "livestock" slot of `Sim`): the library takes in the moment and builds the
## index of who is where, looks about for every animal whose half-second is
## up, each of those decides (`Stock._choose`), and the library moves them
## all. It draws them between ticks (`draw_frame`): one MultiMesh per kind
## whose buffer the library fills with the animals within `SHOW_REACH`
## (`shaders/livestock.gdshader` swings the legs and lowers the head).
## Saved with the park (`to_dict`), carcasses apart.

const RELEASE_DAYS := 0.25
const FIRST := 8.0            # game-seconds until a feeder's first animal
const CEILING := 1000         # living animals in the whole park (Matt, 2026-12-09: it was 300)
const SHOW_REACH := 150.0
const INSTANCE := 20          # floats an animal takes in a MultiMesh buffer: transform, color, custom data
const CLOSE_REACH := 60.0      # meters from the camera within which a clash of heads raises dust
const VULTURE_CLEAR := 6.0    # meters: nothing alive this near a carcass, or no vultures (Matt, 2026-12-11: it was 12)
const VULTURES := 2           # birds drawn at one, at most
const KINDS: Array[String] = ["goat", "pig"]
const DREAD_REACH := 28.0     # meters round a kill a herd keeps off for a while (2026-12-11, ours)
const DREAD_DAYS := 0.5       # days until the ground is forgotten
const DREAD_KEPT := 40
var _kills: Array = []        # [where, `clock` then, region] of the latest kills, not saved
var _hand_turn := {}          # kind -> how many were released by hand (sexes alternate)
const STOCK_DAYS := 2.0       # days of meat an exhibit's feeders keep on the hoof
const STOCK_LEAST := 6        # animals they keep at least, whatever lives there
const STOCK_FLOOR := 3        # and the least a small exhibit's limit can be
const GRASS_SHARE := 0.75     # of the animals the exhibit's grass could feed
const WILD_SHARE := 0.15      # a nature reserve: goats and pigs a pasture patch of its land, where they stop breeding (2026-12-13, ours)
const PATCH := 4              # cells: a patch of pasture is this many square (8 m)
const REGROW_DAYS := 12.0     # days for an eaten-off patch to grow back

var animals: Array[Stock] = []
var rng := RandomNumberGenerator.new()
var released := 0             # animals let out since the park was loaded
var born := 0                 # young born since then
var shot_today := 0           # and today: the restaurants' kitchens take them (saved)
var wild_count := 0           # living outside any exhibit, as of the last tick
var shot := 0                 # shot by the owner since then
var _timers := {}             # feeder instance id -> game-seconds to its next animal
var _acc := 0.0
var _counter := 0
var _grid_t := 0.0            # game-seconds to the next count of carcasses
var _bands := 0               # herd numbers given out so far (saved)
var _grounds := {}            # Vector3i(kind index, region, band) -> the ground that herd grazes
var starved := 0              # starved since then
var aged := 0                 # died of old age since the park was loaded
var splits := 0               # herds that have parted since the park was loaded
var _hunt_t := 0.0
var _carn_regions := {}           # regions with a grown carnivore in them, this moment
var _guards: Array[Dinosaur] = [] # grown armed plant-eaters (`Dinosaur.guards`), this moment
var _flash := 0.0                 # the lightning's brightness as last seen
var _band_t := 0.5
var _full_told := false
var clock := 0.0              # game-seconds the park's pasture has known (saved)
var _wild_most := 0.0         # wild_most, as of the last census (once a second)
var grass_clock := 0.0        # the same at the season's growing rate (Season.rate): pasture regrows by it
var lost := {}                # cause -> animals lost to hunger or thirst today
var _lost_day := -1
var coarse := true            # from when far animals moved in coarse steps: every animal moves every tick now (tests still set it)
var _paused := {}             # feeder instance id -> true while it holds back by itself
var carcasses: Array = []    # the dead lying about (`Stock`, `Carcass`). Untyped: a test may free one without `remove()`
var _fallen: Array[Dinosaur] = []   # a reserve's dead dinosaurs, as of the last second
var bodies: Array = []            # dead dinosaurs with meat on them (`Carcass`), as of the last second and since
var _busy: Array = []             # animals standing up to a hunter or in a bout: `Stock._contact` every tick
var night_now := false            # this tick: `night()`
var dark_now := false             # this tick: `Game.dark()`
var stormy := false               # this tick: a storm
var _eye := Vector3.INF           # the camera, as of the last frame drawn (INF: none)
var _k: AnimalKernel
var _begun := false   # this tick's `begin_tick` has run (the dinosaurs' system calls it first)
var _vultures: MultiMeshInstance3D
var _sets := {}               # kind -> MultiMeshInstance3D


func _init() -> void:
	# Seeded from the run (`--rng`), as the dinosaurs' are: a park is built
	# after `Sim.begin`, so the run's seed is known.
	rng.seed = Sim.seed_of("livestock")
	Animals.reseed()
	_k = Animals.kernel()
	_k.pasture_clock(0.0)
	_k.pasture_wipe()


func _ready() -> void:
	Sim.register("animals", Dinosaur.herd)   # the dinosaurs step first
	Sim.register("livestock", self)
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
		mm.instance_count = 0     # as many as are in view, in blocks (`draw_frame`)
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


## How fast a female's time to her next young runs (`Stock.breed_t`). 1 in a
## park, where the feeders keep the numbers to the exhibit's grass. In a nature
## reserve only the hunters kept goats and pigs down, and herds that got past
## their first weeks ran to the island's ceiling within forty days (2026-12-13
## balance runs, 1,000 and more). Now it slows as they fill `WILD_SHARE` of the
## island's pasture (`wild_most`) and stops there.
func breed_pace() -> float:
	if not Game.reserve:
		return 1.0
	if _wild_most <= 0.0:
		_wild_most = wild_most()
	return clampf(1.0 - float(count()) / _wild_most, 0.0, 1.0)


## The goats and pigs a nature reserve's grass feeds before they stop
## breeding: `WILD_SHARE` of the pasture patches of its land (every region a
## dinosaur can roam, `ParkMap.region_cells`).
func wild_most() -> float:
	var map := Game.map
	map.ensure_regions()
	var cells := 0
	for r: int in map.region_cells:
		cells += (map.region_cells[r] as PackedInt32Array).size()
	return maxf(1.0, cells / float(PATCH * PATCH) * WILD_SHARE)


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


## Wild goats and pigs within `r` meters of `p` (as of the last tick).
func wild_near(p: Vector3, r: float) -> int:
	if wild_count == 0:
		return 0
	return _k.count_near(p.x, p.z, r, Animals.K_STOCK, Animals.E_WILD, Animals.E_DEAD)


## The wild animal nearest `p`, grown ones first (null: none). Within `reach`
## meters only (a Quetzalcoatlus flying out to hunt, `Flight.foray_prey`).
func wild_nearest(p: Vector3, reach := INF) -> Stock:
	var best: Stock = null
	var best_d := INF
	for a in animals:
		if not is_wild(a) or a.is_queued_for_deletion():
			continue
		var far := a.position.distance_squared_to(p)
		if far > reach * reach:
			continue
		var dist := far + (0.0 if a.growth >= 1.0 else 1.0e6)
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
	a.place(Game.map.cell_center(c))
	a._anchor = a.position
	a.region = Game.map.region_of(c)
	a.band = 0
	a._think = rng.randf() * 0.5
	a._wait = rng.randf_range(1.0, 4.0)
	a._lead_t = rng.randf_range(30.0, 90.0)
	Game.entities.add_child(a)
	animals.append(a)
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


## One tick of the animals' lives (`Sim`, the "livestock" slot).
func sim_tick(dt: float) -> void:
	_step(dt)


## What every decision of this tick reads: night, dark, a storm.
func _moment() -> void:
	dark_now = Game.dark()
	night_now = dark_now or Game.day_time > 0.93 or Game.day_time < 0.02
	stormy = Game.events != null and Game.events.is_stormy()


## The start of the animals' tick, before the dinosaurs live theirs
## (`Dinosaur.Herd`, slot "animals"): the library takes in the moment, the
## dinosaurs as they stand and the animals other code moved or freed, and
## builds the index of who is where.
func begin_tick(dt: float) -> void:
	var control := Game.player.animal if Game.player != null else null
	if control != null and control.alive():
		Survival.tick_animal(control.body, dt)
	_begun = true
	clock += dt
	grass_clock += dt * Season.rate()
	_moment()
	Animals.sync(grass_clock)
	var t0 := Sim.clock()
	_k.begin_tick()
	Sim.charge("jobs.animals index", t0)   # the library's loops, named in the COST lines (docs/perf/threads.md)
	Animals.stale = false
	wild_count = _k.wild_count()


func _step(dt: float) -> void:
	var k := _k
	if not _begun:
		begin_tick(dt)
	_begun = false
	_grid_t -= dt
	if _grid_t <= 0.0:
		_grid_t = 1.0
		_census()
		_watch_carcasses()
	# The herds half a second after that, so the two never share a tick.
	_band_t -= dt
	if _band_t <= 0.0:
		_band_t = 1.0
		_band()
	_hunt_t -= dt
	if _hunt_t <= 0.0:
		_hunt_t = 0.3
		_look_at_dinosaurs()
	# A lightning strike: some of every herd start and run a few steps.
	var ev: Events = Game.events
	if ev != null:
		if ev.flash > _flash + 0.5:
			thunder()
		_flash = ev.flash
	# The carcasses lie and spoil.
	var i := carcasses.size() - 1
	while i >= 0:
		var lying: Variant = carcasses[i]
		if is_instance_valid(lying) and not (lying as Stock).is_queued_for_deletion():
			(lying as Stock).rot(dt)
		else:
			carcasses.remove_at(i)
		i -= 1
	# Each animal whose half-second is up decides, from what the library saw
	# when it looked about for it. All have looked before any decides.
	var t0 := Sim.clock()
	var recs := k.stock_sense(dt)
	Sim.charge("jobs.stock sense", t0)
	var whose := Animals.stock
	var o := 0
	var total := recs.size()
	while o < total:
		var a: Stock = whose[int(recs[o])]
		if a != null:
			a._choose(recs, o, self)
		o += Animals.REC
	# Tusks in a hunter, two heads meeting.
	i = _busy.size() - 1
	while i >= 0:
		var a: Variant = _busy[i]
		if not is_instance_valid(a) or not (a as Stock)._contact(dt):
			_busy.remove_at(i)
		i -= 1
	# They all walk and run. The few that met a fence need a way round from
	# the path finder, or gave their goal up.
	var control := Game.player.animal if Game.player != null else null
	var played := control.body as Stock if control != null and control.alive() else null
	var stride := control.steer_stock(played, dt) if played != null else 0.0
	t0 = Sim.clock()
	var plans := k.stock_move(dt)
	if played != null:
		played.speed = stride
	Sim.charge("jobs.stock move", t0)
	for j in range(0, plans.size(), 2):
		var a := Animals.stock_of(plans[j])
		if a == null:
			continue
		if plans[j + 1] == 1:
			a._plan()
		else:
			a._gave_up()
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
	return a


## `mother` has her young beside her, as many as the park has room for.
func birth(mother: Stock) -> int:
	var n := Breeding.brood(rng, mother.data["litter"], room())
	for i in maxi(n, 0):
		var a := _make(mother.kind, mother.cell(), null)
		var at := mother.position + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
		# Never the far side of a fence from her.
		a.place(at if mother._clear(mother.position, at) else mother.position)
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
	if not carcasses.has(a):
		carcasses.append(a)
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
## The grass is the library's (animals.zig `Pasture`): what is left on each
## patch of `PATCH` cells square, growing back by `grass_clock`.
func pasture(c: Vector2i) -> float:
	return _k.pasture(c.x, c.y)


## An animal at `c` eats up to `want` of its patch: what it got.
func graze(c: Vector2i, want: float) -> float:
	return _k.graze(c.x, c.y, want)


## Sets the grass left on patch `block` (cells / `PATCH`), 0..1, as of now.
func set_patch(block: Vector2i, left: float) -> void:
	_k.pasture_put(block.x, block.y, left)


## Grass left on patch `block` (cells / `PATCH`), 0..1, or -1 where none
## grows on any of its cells (water, paving, road, track or a building).
func patch_left(block: Vector2i) -> float:
	var map := Game.map
	for dz in PATCH:
		for dx in PATCH:
			var c := block * PATCH + Vector2i(dx, dz)
			if not map.in_bounds(c) or map.is_water(c) or map.path[map.idx_v(c)] == 1 or map.is_road(c) or map.is_track(c) or map.building_at(c) != null:
				continue
			return pasture(c)
	return -1.0


## Every patch full again.
func regrow_all() -> void:
	_k.pasture_wipe()


## The grass of every patch as a byte (255 full), a row of patches after
## another: `ceil(cells / PATCH)` a side.
func grass_bytes() -> PackedByteArray:
	return _k.pasture_bytes()


## Patches with less than `under` of their grass left.
func bare_patches(under: float) -> int:
	var n := 0
	var most := int(under * 255.0)
	for b in _k.pasture_bytes():
		if b < most:
			n += 1
	return n


func forget(a: Stock) -> void:
	animals.erase(a)
	carcasses.erase(a)
	_busy.erase(a)


## `a` stands up to a hunter or is in a bout: it is asked every tick what
## comes of touching the other (`Stock._contact`) until it is in neither.
func busy(a: Stock) -> void:
	if not _busy.has(a):
		_busy.append(a)


## Whether `p` is near enough the camera for small effects (always, with no camera).
func in_close(p: Vector3) -> bool:
	return _eye == Vector3.INF or p.distance_squared_to(_eye) < CLOSE_REACH * CLOSE_REACH


## Whether any ground is dreaded at the moment (`dread_at` is then worth asking).
func dreaded() -> bool:
	return not _kills.is_empty()


## A fright at `p` (gunfire): every animal within `r` runs from it.
func scare(p: Vector3, r: float) -> void:
	_k.stock_scare_near(p, r, 6.0)


## The index and the counts as things stand now (after animals were let out
## or set down by hand, outside a tick).
func _rebuild_grid() -> void:
	Animals.refresh()
	wild_count = _k.wild_count()
	_census()


## Once a second: the carcasses lying about, goats' and pigs' and dinosaurs'.
func _census() -> void:
	if Game.reserve:
		_wild_most = wild_most()
	carcasses.clear()
	for a in animals:
		if a.dead and not a.is_queued_for_deletion():
			carcasses.append(a)
	bodies.clear()
	for d in Game.dinosaurs:
		if d.dead and d.meat > Carcass.GONE and not d.is_queued_for_deletion():
			bodies.append(d)


## A few times a second: which regions have a grown carnivore, and the armed
## plant-eaters a herd may graze beside. (Where the hunters are is each
## animal's own look, the library's `stockSense`.)
func _look_at_dinosaurs() -> void:
	_carn_regions.clear()
	_guards.clear()
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.is_queued_for_deletion():
			continue
		if d.is_carnivore() and d.growth > 0.3:
			_carn_regions[d.exhibit_region()] = true
		elif d.guards():
			_guards.append(d)


## Vultures (Matt, 2026-12-09) come to a carcass in the wild only while no
## living animal, livestock or dinosaur, is within `VULTURE_CLEAR` of it.
## In a nature reserve they come to a dinosaur's carcass on land too
## (Matt, 2026-12-11): there they are only drawn and take nothing.
func _watch_carcasses() -> void:
	for it: Variant in carcasses:
		if not is_instance_valid(it):
			continue
		var a: Stock = it
		a.lonely = a.region >= 0 and not Game.map.is_exhibit(a.region) and _left_alone(a.position)
	_fallen.clear()
	if not Game.reserve:
		return
	for d: Dinosaur in Game.dinosaurs:
		if d.dead and not d.is_queued_for_deletion():
			d.lonely = Game.map.region_of(d.cell()) >= 0 and _left_alone(d.position)
			_fallen.append(d)


func _left_alone(at: Vector3) -> bool:
	return _k.count_near(at.x, at.z, VULTURE_CLEAR, Animals.K_DINO | Animals.K_STOCK, 0, Animals.E_DEAD) == 0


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
	# A feeder can release a whole crowd on one spot. Track which rows
	# belong to a herd with room before fetching a Stock node or measuring
	# distance. Only newcomers need this table. Neighbors still come in the
	# index's order, so the first at the nearest distance still wins.
	var available := PackedByteArray()
	for a in animals:
		if a.dead or a.band != 0 or a.is_queued_for_deletion():
			continue
		if available.is_empty():
			available.resize(Animals.stock.size())
			available.fill(0)
			for herd: Array in groups.values():
				if herd.size() < int((herd[0] as Stock).data["split"]):
					for member: Stock in herd:
						available[member.row] = 1
		var split := int(a.data["split"])
		var best: Stock = null
		var best_d := INF
		var at := a.position
		for row in _k.stock_near(a.row, Stock.SENSE, CEILING):
			if not available[row]:
				continue
			var o := Animals.stock_of(row)
			var dist := o.position.distance_squared_to(at)
			if dist < best_d:
				best_d = dist
				best = o
				if dist == 0.0:
					break
		if best != null:
			a.band = best.band
			a._anchor = best._anchor
		else:
			_bands += 1
			a.band = _bands
		var key := _band_key(a)
		if not groups.has(key):
			groups[key] = []
		var joined: Array = groups[key]
		joined.append(a)
		if joined.size() < split:
			available[a.row] = 1
		else:
			for member: Stock in joined:
				available[member.row] = 0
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
	for a in animals:
		if a.dead or a.band == 0 or a.is_queued_for_deletion():
			continue
		var key := _band_key(a)
		if not _grounds.has(key):
			var ground := a._anchor
			if ground != Vector3.INF:
				_grounds[key] = ground


func _band_key(a: Stock) -> Vector3i:
	return Vector3i(int(a._pig), a.region, a.band)


## Parts herd `g` in two (`Herds`): the half furthest out along its longest
## line goes (the young with their mothers), behind its oldest, to ground of
## its own.
func _part(g: Array) -> void:
	var center := Vector3.ZERO
	for a: Stock in g:
		center += a.position
	center /= float(g.size())
	var dir := Herds.part_way(g, center, 0.1)
	if dir == Vector3.ZERO:
		var turn := rng.randf() * TAU
		dir = Vector3(sin(turn), 0, cos(turn)).normalized()
	var order := Herds.by_way_out(g, center, dir)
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
	var k := int(a._pig)
	var r := a.region
	var b := a.band
	var apart: float = float(a.data["spread"]) * 3.0
	for key: Vector3i in _grounds:
		if key.x == k and key.y == r and key.z != b:
			var g: Vector3 = _grounds[key]
			if (g.x - p.x) * (g.x - p.x) + (g.z - p.z) * (g.z - p.z) < apart * apart:
				return true
	return false


## The living animals of `a`'s kind in its region within `r` meters of it (not itself).
func near(a: Stock, r: float, most := 1000) -> Array:
	var out := []
	for row in _k.stock_near(a.row, r, most):
		var o := Animals.stock_of(row)
		if o != null:
			out.append(o)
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
		var at := d.position
		var dist := (at.x - p.x) * (at.x - p.x) + (at.z - p.z) * (at.z - p.z)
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
func nearest(from: Vector3, r: int) -> Stock:
	return Animals.stock_of(_k.stock_nearest(from, r))


## The animal a ray from `from` along `dir` passes nearest to, within `slack`
## meters of its body and `reach` along the ray. With `living` only the living.
func pick(from: Vector3, dir: Vector3, reach: float, slack: float, living := false) -> Stock:
	return Animals.stock_of(_k.stock_pick(from, dir, reach, slack, int(living)))


## Draws the animals between the last two ticks (`alpha`): the library fills
## each kind's MultiMesh buffer with those within `SHOW_REACH` of the camera.
func draw_frame(delta: float, alpha: float) -> void:
	if _sets.is_empty() or Game.no_draw:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_eye = Vector3.INF
		return
	var eye := cam.global_position
	_eye = eye
	var k := _k
	if Game.speed <= 0.0:
		# The game stands still: animals set down by hand show where they were put.
		k.pull()
	for kind: String in KINDS:
		if not _sets.has(kind):
			continue
		var id := int(Animals.KIND_IDS[kind])
		var mm: MultiMesh = (_sets[kind] as MultiMeshInstance3D).multimesh
		var t0 := Sim.clock()
		var buf := k.stock_render(id, eye, SHOW_REACH * SHOW_REACH, alpha, delta)
		Sim.charge("jobs.stock render", t0)
		# Whole blocks of animals, so the MultiMesh is seldom made anew.
		var room := buf.size() / INSTANCE
		if mm.instance_count != room:
			mm.instance_count = room
		if room > 0:
			mm.buffer = buf
		mm.visible_instance_count = k.shown(id)
	# Vultures: one or two circle down over a carcass left alone, then stand on it.
	var vm := _vultures.multimesh
	var n := 0
	for it: Variant in carcasses:
		if is_instance_valid(it):
			var a: Stock = it
			n = _draw_vultures(vm, n, eye, a.position, a.vulture_t - (Carcass.vulture_wait(a) - Carcass.VULTURE_GLIDE), Carcass.vulture_count(a), a.number, Vector3(0, 0.35, 0), 0.9)
	for d in _fallen:
		if is_instance_valid(d):
			n = _draw_vultures(vm, n, eye, d.position, d.vulture_t - (Carcass.vulture_wait(d) - Carcass.VULTURE_GLIDE), Carcass.vulture_count(d), d.number, d.vulture_perch(), d.girth() * 0.35)
	vm.visible_instance_count = n


## One of each mesh in front of the camera for the frame about to be drawn, so
## the livestock shader compiles under the loading screen (and again when a
## benchmark changes preset) instead of the first time a goat or a pig is
## within `SHOW_REACH`. The overview camera sits right at that distance, so
## the first animal used to be drawn mid-sweep. Called from `_process` of a
## node that runs after `Sim` (priority -1000; the engine runs lower
## priorities first), so it lands after `draw_frame` has filled the buffers
## and is what that frame renders. A speck already on screen is left alone.
## Headless runs have no meshes.
static var _specks: Array = []

static func present_for_compile(main: Node) -> void:
	if DisplayServer.get_name() == "headless" or Game.livestock == null:
		return
	var cam := main.get_viewport().get_camera_3d()
	if cam == null and main.get("rig") != null and main.rig != null:
		cam = main.rig.camera
	if cam == null:
		return
	stow_after_compile()
	var at := cam.global_position - cam.global_transform.basis.z * 12.0
	var xf := Transform3D(Basis.from_scale(Vector3.ONE * 0.001), at)
	var stock := Game.livestock
	for kind: String in stock._sets:
		_speck((stock._sets[kind] as MultiMeshInstance3D).multimesh, xf)
	if stock._vultures != null:
		_speck(stock._vultures.multimesh, xf)


static func _speck(mm: MultiMesh, xf: Transform3D) -> void:
	if mm == null or mm.mesh == null:
		return
	# -1 draws every instance. Nothing drawn yet stays a speck for this frame.
	var shown := mm.visible_instance_count
	if shown < 0:
		shown = mm.instance_count
	if shown > 0:
		return
	var count := mm.instance_count
	_specks.append([mm, count, mm.visible_instance_count])
	if count < 1:
		mm.instance_count = 1
	mm.set_instance_transform(0, xf)
	if mm.use_colors:
		mm.set_instance_color(0, Color.WHITE)
	if mm.use_custom_data:
		mm.set_instance_custom_data(0, Color(0, 0, 0, 0))
	mm.visible_instance_count = 1


## Puts back whatever `present_for_compile` changed, unless a later draw has
## already replaced the speck with real animals.
static func stow_after_compile() -> void:
	for row: Array in _specks:
		var mm: MultiMesh = row[0]
		if mm == null:
			continue
		var count := maxi(int(row[1]), 1)
		if mm.instance_count == count and mm.visible_instance_count == 1:
			mm.instance_count = int(row[1])
			mm.visible_instance_count = int(row[2])
	_specks.clear()


## Writes the birds of one carcass at `at0` from instance `n` on and returns
## the next free instance. `since`: seconds since the first was seen, `out`:
## how far from `perch`, the place on or by it where they stand, each one is.
func _draw_vultures(vm: MultiMesh, n: int, eye: Vector3, at0: Vector3, since: float, count: int, number: int, perch: Vector3, out: float) -> int:
	if n + VULTURES > vm.instance_count or since <= 0.0 or at0.distance_squared_to(eye) > SHOW_REACH * SHOW_REACH:
		return n
	for j in count:
		# The second comes a little behind the first.
		var down := clampf((since - j * 4.0) / Carcass.VULTURE_GLIDE, 0.0, 1.0)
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
	var bare := _k.pasture_eaten()
	for i in range(0, bare.size(), 3):
		eaten.append([int(bare[i]), int(bare[i + 1]), snappedf(bare[i + 2], 0.01)])
	# One in the back of a ranger's jeep is saved where it was caught.
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if not v.caught.is_empty():
				rows.append(v.caught)
	# Dead goats and pigs, apart from "animals": an older build would read a row there as alive.
	var carrion: Array = []
	for a in animals:
		if is_instance_valid(a) and a.dead and not a.is_queued_for_deletion():
			carrion.append({"row": a.to_row(), "meat": snappedf(a.meat, 0.01), "cause": a.cause,
				"vulture_t": snappedf(a.vulture_t, 0.01), "dead_time": snappedf(a._dead_time, 0.1)})
	var out := {"animals": rows, "timers": timers, "counter": _counter, "pasture": eaten, "shot_today": shot_today, "bands": _bands}
	if not carrion.is_empty():
		out["carcasses"] = carrion
	return out


func from_dict(d: Dictionary) -> void:
	for a in animals.duplicate():
		a.remove()
	_counter = int(d.get("counter", 0))
	shot_today = int(d.get("shot_today", 0))
	_bands = int(d.get("bands", 0))
	clock = 0.0
	grass_clock = 0.0
	_k.pasture_clock(0.0)
	_k.pasture_wipe()
	for row: Array in d.get("pasture", []):
		_k.pasture_put(int(row[0]), int(row[1]), float(row[2]))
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
	# After the living animals, so their random draws stay what they were, and a
	# living young is not given a dead mother. No new draw here.
	for raw in d.get("carcasses", []):
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var saved: Dictionary = raw
		var row: Array = saved.get("row", [])
		if row.size() < 13 or not Stock.KINDS.has(String(row[0])):
			continue
		var body := Stock.new()
		body.from_row(row)
		body.region = Game.map.region_of(body.cell())
		body.dead = true
		body._k.stock_die(body.row)
		body.meat = float(saved.get("meat", body.meat))
		body.cause = String(saved.get("cause", ""))
		body.vulture_t = float(saved.get("vulture_t", 0.0))
		body._dead_time = float(saved.get("dead_time", 0.0))
		body.mother = null
		body.mother_number = -1
		_counter = maxi(_counter, body.number)
		Game.entities.add_child(body)
		animals.append(body)
		carcasses.append(body)
	var timers: Dictionary = d.get("timers", {})
	for b in Game.buildings:
		var key := "%d,%d" % [b.origin.x, b.origin.y]
		if is_feeder(b) and timers.has(key):
			_timers[b.get_instance_id()] = float(timers[key])
	_grid_t = 0.0
