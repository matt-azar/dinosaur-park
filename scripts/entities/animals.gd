class_name Animals
## The animals' rows in the native library (workstream D of the performance
## overhaul; docs/perf/animals.md). Every goat, pig and dinosaur has a row of
## numbers in the one native world (native/src/animals.zig), and one spatial
## index over all of them answers who is near whom. `K`, the `AnimalKernel`
## (native/src/animal_kernel.zig), is the script's side of it.
##
## A goat or a pig lives in its row: place, heading, needs, what it is doing.
## `Stock` is a thin object over the row (its fields are properties that read
## and write it) and keeps what only decisions use. Each tick the kernel moves
## every animal and looks about for each one whose decision is due
## (`stock_sense`), and the script decides from what it saw (`Stock._choose`).
##
## The constants below are the library's: the fields of a row in order
## (`S_...` a goat's or pig's, `D_...` a dinosaur's), flags, states, what a
## sensed record holds (`R_...`, `RF_...`), what an action answers (`ACT_...`)
## and the index's bits (`E_...`). `check()` compares them with the library's
## own lists (`--animaltest`), so the two cannot drift apart.

## The version of `AnimalKernel` these scripts were written for.
const VERSION := 14

const S_X := 0
const S_Y := 1
const S_Z := 2
const S_PX := 3
const S_PY := 4
const S_PZ := 5
const S_HEADING := 6
const S_PHEADING := 7
const S_SPEED := 8
const S_PHASE := 9
const S_KIND := 10
const S_NUMBER := 11
const S_FLAGS := 12
const S_STATE := 13
const S_AGE := 14
const S_LIFE := 15
const S_GROWTH := 16
const S_HEALTH := 17
const S_HUNGER := 18
const S_THIRST := 19
const S_MUD := 20
const S_REGION := 21
const S_BAND := 22
const S_MOTHER := 23
const S_HERD := 24
const S_CENTER_X := 25
const S_CENTER_Z := 26
const S_ANCHOR_X := 27
const S_ANCHOR_Z := 28
const S_GOAL_X := 29
const S_GOAL_Z := 30
const S_THREAT_X := 31
const S_THREAT_Z := 32
const S_SCARE_T := 33
const S_HOPS := 34
const S_STUCK := 35
const S_SIDE := 36
const S_THINK := 37
const S_COMPANY := 38
const S_BOLTER_X := 39
const S_BOLTER_Z := 40
const S_HEAD := 41
const S_LIE := 42

const D_X := 0
const D_Y := 1
const D_Z := 2
const D_PX := 3
const D_PY := 4
const D_PZ := 5
const D_HEADING := 6
const D_PHEADING := 7
const D_SPEED := 8
const D_TURN := 9
const D_FLAGS := 10
const D_STATE := 11
const D_NUMBER := 12
const D_GROWTH := 13
const D_GIRTH := 14
const D_WALK := 15
const D_TARGET := 16
const D_RUN := 17
const D_HUNGER := 18
const D_THIRST := 19
const D_HEALTH := 20
const D_AGE := 21
const D_LIFE := 22
const D_BEATEN := 23
const D_FIGHT_COOL := 24
const D_HUNT_REST := 25
const D_RAID_REST := 26
const D_PROWL_T := 27
const D_SHUN_T := 28
const D_STRUCK_T := 29
const D_LAME := 30
const D_STAGGER := 31
const D_MEAL := 32
const D_THIRST_RATE := 33
const D_GROW := 34
const D_STARVE := 35
const D_ARMED := 36
const D_DFLAGS := 37
const D_SHY_X := 38
const D_SHY_Z := 39
const D_SHY_T := 40
const D_ROUTE_N := 41
const D_W0X := 42
const D_W0Z := 43
const D_W1X := 44
const D_W1Z := 45
const D_WN := 46
const D_GO := 47
const D_SKIP := 48
const D_LEASE := 49
const D_STAG := 50
const D_OWED := 51
const D_SHOWN := 52
const D_LOD := 53
const D_POSE_OWED := 54
const D_AWAY := 55
const D_TRUNK_FRONT := 56
const D_TRUNK_BACK := 57
const D_TRUNK_HALF := 58
const D_HEAD_FRONT := 59
const D_HEAD_HALF := 60
const D_TAIL_BACK := 61
const D_TAIL_HALF := 62
const D_NECK_AT := 63
const D_TAIL_AT := 64
const D_NECK_BEND := 65
const D_TAIL_BEND := 66
const D_FREE_T := 67
const D_FENCE_SEEN := 68
const D_BACK := 69
const D_SPIN := 70
const D_HELD := 71
const D_BEST := 72
const D_OX := 73
const D_OZ := 74

## A dinosaur's `D_DFLAGS`.
const DF_SICK := 1
const DF_CONTROLLED := 2
## How it walks its way (`AnimalKernel.dino_go`).
const GO_RUN := 1
const GO_STALK := 2
## `Dinosaur.State`, as far as the library tells them apart.
const DS_IDLE := 0
const DS_EAT := 3
const DS_HUNT := 6
const DS_FLEE := 7
const DS_SLEEP := 9
const DS_DOZE := 12
const DS_WATCH := 13
const DS_GREET := 15
const DS_SWIM := 19
const DS_RETURN_BANK := 21
const DS_FIGHT := 23
const DS_AMBUSH := 24
const DS_DEFEND := 25
const DS_PLAY := 28
const DS_BASK := 30
## What `dino_needs` and `dino_move` answer for a row.
const DE_GREW := 1
const DE_END := 2
const DE_POPS := 3
const DE_BLOCKED := 16

const SF_DEAD := 1
const SF_HEAD_DOWN := 2
const SF_GOAL := 4
const SF_TROT := 8
const SF_PLANNED := 16
const SF_RUSHING := 32
const SF_THREAT := 64
const SF_CENTER := 128
const SF_ANCHOR := 256
const SF_BOLTER := 512
const SF_GONE := 1024
const SF_MALE := 2048
const SF_CONTROLLED := 4096

const ST_GRAZE := 0
const ST_MOVE := 1
const ST_FOLLOW := 2
const ST_REJOIN := 3
const ST_FLEE := 4
const ST_REST := 5
const ST_WATER := 6
const ST_DRINK := 7
const ST_FORAGE := 8
const ST_SCAVENGE := 9
const ST_WATCH := 10
const ST_WALLOW := 11
const ST_BUTT := 12
const ST_DEFEND := 13
const ST_WARY := 14
const ST_ASIDE := 15
const ST_SHELTER := 16
const ST_SHADE := 17
const ST_SHY := 18
const ST_CURIOUS := 19
const ST_TRAFFIC := 20

const R_ROW := 0
const R_FLAGS := 1
const R_T := 2
const R_STATE := 3
const R_AGE := 4
const R_GROWTH := 5
const R_HEALTH := 6
const R_HUNGER := 7
const R_THIRST := 8
const R_REGION := 9
const R_HERD := 10
const R_CENTER_X := 11
const R_CENTER_Z := 12
const R_FROM_HERD := 13
const R_FROM_ANCHOR := 14
const R_ANCHOR_X := 15
const R_ANCHOR_Z := 16
const R_GOAL_X := 17
const R_GOAL_Z := 18
const R_LEAD := 19
const R_FIRST := 20
const R_HUNTER := 21
const R_HUNTER_X := 22
const R_HUNTER_Z := 23
const R_SCARE := 24
const R_PASTURE := 25
const R_X := 26
const R_Z := 27
const REC := 28

const RF_OFF_MAP := 1
const RF_OLD := 2
const RF_DIED := 4
const RF_DIED_THIRST := 8
const RF_GROWING := 16
const RF_MATES := 32
const RF_KIN_FULL := 64
const RF_BY_WATER := 128
const RF_HUNTER := 256
const RF_GOAL := 512
const RF_ADULT := 1024
const RF_SUCKLED := 2048
const RF_CROWDED := 4096
const RF_DINO_NEAR := 8192
const RF_PEOPLE := 16384
const RF_VEHICLE := 32768
const RF_WATCHED := 65536
const RF_HEAD_DOWN := 131072
const RF_LEAD := 262144

const ACT_NONE := 0
const ACT_BOLT := 1
const ACT_WARY := 2
const ACT_ASIDE := 3
const ACT_MOVED := 4
const ACT_STAYED := 5
const ACT_MASK := 15
const ACT_PLAN := 16
const ACT_SHIFT := 8

const E_DEAD := 1
const E_CARRIED := 2
const E_CARNIVORE := 4
const E_IN_WATER := 8
const E_ASLEEP := 16
const E_DOZING := 32
const E_HUNTING := 64
const E_STALKING := 128
const E_GUARD := 256
const E_FLEEING := 512
const E_GONE := 1024
const E_MALE := 2048
const E_GROWN := 4096
const E_AFTER_STOCK := 8192
const E_BASKING := 16384
const E_MOVING := 32768
const E_WILD := 65536

## A kind of livestock in a row and in the index (0 is a dinosaur).
const GOAT := 1
const PIG := 2
const KIND_IDS := {"goat": GOAT, "pig": PIG}
## The index's kinds as bits (`count_near`'s `kinds`).
const K_DINO := 1
const K_GOAT := 2
const K_PIG := 4
const K_STOCK := 6
## `Stock.state` by its code (`ST_...`).
const STATES: Array[String] = ["graze", "move", "follow", "rejoin", "flee", "rest", "water", "drink", "forage", "scavenge", "watch",
	"wallow", "butt", "defend", "wary", "aside", "shelter", "shade", "shy", "curious", "traffic"]

## The kernel. Typed, so a call is the library's own function and not a
## lookup by name.
static var K: AnimalKernel = Native.make("AnimalKernel", VERSION) as AnimalKernel
## Who has each row: a `Stock` or a `Dinosaur`, or null.
static var stock: Array = []
static var dinos: Array = []
## Rows were added, placed by hand or let go since the index was built: ask
## for `refresh()` before questions outside a tick.
static var stale := true
static var _codes := {}
static var _epoch := -1
static var _moving := PackedFloat32Array()
## The dinosaurs' own random numbers (their decisions, routines, flight, the
## water and the fish): never the global `randf()`, which drawing, sound and
## effects draw from every frame, so that a tick gets the same numbers at any
## frame rate (docs/perf/tick-rest.md). Seeded from the run by `reseed`
## (`Livestock._init`, as a park is built). Goats and pigs draw from
## `Livestock.rng`, the reserve's births and herds from `Wildlife.rng`.
static var rng := RandomNumberGenerator.new()


## The dinosaurs' generator from the start of the run (a new park).
static func reseed() -> void:
	rng.seed = Sim.seed_of("animals")


## A test that starts a part from a seed of its own: the global generator and
## the animals' alike.
static func seed_all(n: int) -> void:
	seed(n)
	rng.seed = n


## One of `items` at random from the animals' generator (never `pick_random`).
static func pick(items: Array) -> Variant:
	return items[rng.randi() % items.size()] if not items.is_empty() else null


## The kernel, checked: after a new park's world was made, the lists of rows
## start empty and the library is handed the scripts' tuning again.
static func kernel() -> AnimalKernel:
	var e := K.epoch()
	if e != _epoch:
		_epoch = e
		stock.clear()
		dinos.clear()
		stale = true
		_tune()
	return K


## `Stock.state`'s code for its name.
static func state_code(state: String) -> int:
	if _codes.is_empty():
		for i in STATES.size():
			_codes[STATES[i]] = i
	return int(_codes.get(state, ST_GRAZE))


static func _names(what: int) -> PackedStringArray:
	return K.names(what).get_string_from_ascii().split(",", false)


## The scripts' constants the kernels use, each from the script that owns it
## (the library names them `SCRIPT_NAME`), and the kinds of livestock.
static func _tune() -> void:
	var owners := {
		"GAME": (Game.get_script() as Script).get_script_constant_map(),
		"STOCK": (Stock as Script).get_script_constant_map(),
		"LIVESTOCK": (Livestock as Script).get_script_constant_map(),
		"DINOSAUR": (Dinosaur as Script).get_script_constant_map(),
	}
	var names := _names(7)
	for i in names.size():
		var cut := names[i].find("_")
		K.set_tune(i, float((owners[names[i].substr(0, cut)] as Dictionary)[names[i].substr(cut + 1)]))
	var fields := _names(8)
	for kind: String in KIND_IDS:
		var data: Dictionary = Stock.KINDS[kind]
		for i in fields.size():
			K.set_kind(int(KIND_IDS[kind]), i, float(data.get(fields[i].to_lower(), 0.0)))


## A row for a new goat or pig.
static func add_stock(a: Stock) -> int:
	var row := kernel().stock_add(a.get_instance_id())
	if row >= stock.size():
		stock.resize(row + 1)
	if row >= 0:
		stock[row] = a
	stale = true
	return row


## Lets `a`'s row go (it is given out again from the next tick).
static func drop_stock(a: Stock) -> void:
	var row := a.row
	if row < 0:
		return
	K.stock_remove(row, a.get_instance_id())
	if row < stock.size() and stock[row] == a:
		stock[row] = null
	stale = true


static func add_dino(d: Dinosaur) -> int:
	var row := kernel().dino_add(d.get_instance_id())
	if row >= dinos.size():
		dinos.resize(row + 1)
	if row >= 0:
		dinos[row] = d
	stale = true
	return row


static func drop_dino(d: Dinosaur) -> void:
	var row := d.row
	if row < 0:
		return
	K.dino_remove(row, d.get_instance_id())
	if row < dinos.size() and dinos[row] == d:
		dinos[row] = null
	stale = true


## Every dinosaur drawn between two places stands where the simulation has
## it again. Part of `Eased.restore()`, so it runs first in every tick (the
## `Eased.Restorer`), and before a checksum or a save.
static func restore() -> void:
	K.restore()


## The goat or pig of a row (null: none, or it is gone).
static func stock_of(row: int) -> Stock:
	if row < 0 or row >= stock.size():
		return null
	var a: Variant = stock[row]
	return a if is_instance_valid(a) else null


## The dinosaur of a row (null: none, or it is gone).
static func dino_of(row: int) -> Dinosaur:
	if row < 0 or row >= dinos.size():
		return null
	var d: Variant = dinos[row]
	return d if is_instance_valid(d) else null


## Before a tick of the animals: the moment (dark, reserve, the grass clock,
## the owner on foot) and the vehicles on the move.
static func sync(grass_clock: float) -> void:
	var k := kernel()
	var pl := Game.player
	var on := pl != null and is_instance_valid(pl) and pl.exposed()
	var at := pl.position if on else Vector3.ZERO
	k.set_env(int(Game.dark()), int(Game.reserve), grass_clock, int(on), at.x, at.z)
	_moving.clear()
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if is_instance_valid(v) and absf(v._speed) >= 2.0:
				_moving.append(v.position.x)
				_moving.append(v.position.z)
	k.set_vehicles(_moving)


## Gunfire at `at` (Matt, 2026-12-09 and 2026-12-11): goats and pigs within
## `stock_reach` bolt, dinosaurs within `dino_reach` hear it (`heard_shot`:
## a herbivore bolts and warns its herd, a hungry carnivore comes for the
## owner). The rifle's shot is heard by both, and where a bullet strikes and
## the helicopter's gun hits frighten both alike (Matt, 2026-12-13: dinosaurs
## bolt from gunfire nearby, not only when hit). A dart's strike only
## frightens livestock (`dino_reach` 0).
static func gunfire(at: Vector3, stock_reach: float, dino_reach := 0.0) -> void:
	if Game.livestock != null:
		Game.livestock.scare(at, stock_reach)
	if dino_reach <= 0.0:
		return
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		var dist := Vector2(d.position.x - at.x, d.position.z - at.z).length()
		if dist < dino_reach:
			d.heard_shot(at, dist)


## The index as things stand now, for questions asked outside a tick after
## animals were added, set down by hand or let go (tests, a scene being set up).
static func refresh() -> void:
	var k := kernel()
	k.pull()
	k.build_index()
	stale = false


## "" if every constant above is the library's, else what differs.
static func check() -> String:
	var consts := (Animals as Script).get_script_constant_map()
	var bad: Array[String] = []
	# Lists of fields: a name's place is its number.
	for what: int in [0, 1, 4]:
		var names := _names(what)
		for i in names.size():
			if not consts.has(names[i]):
				bad.append("%s is not in the script" % names[i])
			elif int(consts[names[i]]) != i:
				bad.append("%s is %d in the library and %d in the script" % [names[i], i, int(consts[names[i]])])
	if REC != _names(4).size():
		bad.append("a record is %d numbers in the library and %d in the script" % [_names(4).size(), REC])
	# Flags and codes: NAME=value.
	for what: int in [2, 3, 5, 6, 9, 10, 11, 12, 13]:
		for pair in _names(what):
			var kv := pair.split("=")
			if not consts.has(kv[0]):
				bad.append("%s is not in the script" % kv[0])
			elif int(consts[kv[0]]) != int(kv[1]):
				bad.append("%s is %s in the library and %d in the script" % [kv[0], kv[1], int(consts[kv[0]])])
	for i in STATES.size():
		if int(consts.get("ST_" + STATES[i].to_upper(), -1)) != i:
			bad.append("state %s is not code %d" % [STATES[i], i])
	for pair in _names(12):
		var name := pair.split("=")[0].substr(3)
		if int(Dinosaur.State.get(name, -1)) != int(pair.split("=")[1]):
			bad.append("Dinosaur.State.%s is not %s" % [name, pair.split("=")[1]])
	# The tuning the library asks for must exist in the scripts.
	var owners := {"GAME": Game.get_script(), "STOCK": Stock, "LIVESTOCK": Livestock, "DINOSAUR": Dinosaur}
	for name in _names(7):
		var cut := name.find("_")
		var sc: Script = owners.get(name.substr(0, cut))
		if sc == null or not sc.get_script_constant_map().has(name.substr(cut + 1)):
			bad.append("no constant for the library's %s" % name)
	return ", ".join(bad)
