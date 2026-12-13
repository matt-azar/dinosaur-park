extends Node
## --makeshowcase[=PATH] (headless; added by main.gd only with that flag): builds
## the showcase park and writes it to PATH as an ordinary save file. The
## shipped file is assets/parks/showcase.json, the park the title's Showcase
## park opens on the desktop and in the browser:
##
##   godot --headless --path . --fixed-fps 60 -- --makeshowcase --nodraw
##
## A Medium island (CELLS) on a fixed seed (SEED), laid out by hand below.
## Matt, 2026-12-13, asked for "a well thought out showcase park on a medium
## sized park, aesthetically pleasing and a good demonstration of all the
## features", rejected a first layout (buildings facing away from their paths,
## paths not in loops, staff buildings in guest sight, an exhibit for every
## species) and approved this scheme: a road perimeter round about half the
## island with four mixed exhibits and every amenity and attraction inside it,
## and a small staff village outside it. Guests cross the road from the gate on
## a footbridge into Main Street, which leads to the Grand Garden at the hub. A
## promenade runs north from the hub, past the Fossil Camp, to the lake with
## the tower and the balloon, and walks in loops run beside the exhibits:
## Savanna (Triceratops, Edmontosaurus, Ankylosaurus, the safari ring), Lagoon
## (Spinosaurus, Deinosuchus, Quetzalcoatlus), Predator Ridge (Tyrannosaurus,
## Allosaurus, Deinonychus, the dome) and Giant Forest (Brachiosaurus,
## Stegosaurus, Thescelosaurus). Every building opens onto its path or road
## (placed through BuildTool.site_problem). Cleaning huts, security posts and
## landscaping sheds sit in staff pockets behind bollards and trees, and the
## headquarters, labs, lodges, garages, depot and helipad in the village. The
## park is put up at no cost on its first morning (as --demo's is), with every
## project and study done and each species' genome part decoded, then the real
## game runs it to day DAY, SAVE_TIME (guests, staff, breeding, the labs with a
## dig team always out, Dave's ticket price) and it is saved. `--fixed-fps 60`
## makes the same park every time. Without --cells/--seed the island is chosen
## here (the scene is reloaded once with it).
##
##   --survey=FILE.png    builds, paints the map (debug) and quits
##   --dumpmap=FILE.json  after building, writes the map's layers and buildings
##                        as JSON (for drawing a plan outside the game)
##   --showdays=N         saves on day N instead of DAY

const SEED := 3
const CELLS := 192
const DAY := 8               # the day the park is saved on
const SAVE_TIME := 0.3       # in the morning, so the player has the day ahead
const NAME := "Showcase park"

var main: Node
var args: Dictionary
var out_path := ""
var _frame := 0
var _t := 0.0
var _done := false
var _built := false
var _titan := false          # the giant came (the run is no good then)
var _day := 0
var _save_day := DAY


func _init(m: Node, a: Dictionary) -> void:
	main = m
	args = a
	out_path = String(a.get("makeshowcase", ""))
	if out_path == "" or out_path == "1":
		out_path = "res://assets/parks/showcase.json"
	_save_day = int(a.get("showdays", DAY))


func _process(delta: float) -> void:
	_frame += 1
	if _done:
		return
	if _frame == 1:
		if not _right_island():
			return
		Game.test_state = {}
		_build()
		_setup()
		for f in _fails:
			print("MAKESHOWCASE could not place ", f)
		if args.has("dumpmap"):
			_dump(String(args["dumpmap"]))
		if args.has("survey"):
			paint(String(args["survey"]))
			_done = true
			get_tree().quit()
			return
		Game.set_speed(4.0)
		_built = true
		return
	if Game.titan != null and Game.titan.active():
		_titan = true
	_t -= Game.sim_dt(delta)
	if _t <= 0.0:
		_t = 2.0
		_step()
	if Game.day != _day:
		_day = Game.day
		_report_line()
	if Game.day >= _save_day and Game.day_time >= SAVE_TIME:
		_finish()


## The island must be the showcase's: a new park on CELLS cells from SEED.
func _right_island() -> bool:
	var ok := true
	if Sim._fixed_fps <= 0:
		print("MAKESHOWCASE FAIL: run with the engine's --fixed-fps 60 (before --), or the park is not the same each time")
		ok = false
	if Game.map.n == CELLS and Game.island_seed == SEED and not main._loaded and not main._args.has("demo") and not main._args.has("scratch"):
		if ok:
			return true
	elif not args.has("seed") and not args.has("cells") and not main._loaded and Game.test_state.get("makeshowcase", 0) == 0:
		# Pick the island ourselves: once, with the seed and size the title would pass.
		Game.test_state = {"makeshowcase": 1}
		Game.pending_seed = SEED
		Settings.map_size = Game.MAP_SIZES.find(CELLS)   # for this run only: not saved
		get_tree().reload_current_scene.call_deferred()
		_done = true
		return false
	else:
		print("MAKESHOWCASE FAIL: the showcase is a new park on --cells=%d --seed=%d (no --demo, --scratch or --load)" % [CELLS, SEED])
	_done = true
	get_tree().quit(1)
	return false


# --- The layout ------------------------------------------------------------------
# Cells: x grows to the west, z to the north (the gate is on the south coast,
# the mountains to the west). Matt's plan (2026-12-13): a perimeter road round
# about half the island with everything guests use inside it, four exhibits of
# three species each, the lands round a hub joined by loops of path, every door
# on its path or road, and a small staff village outside the road.
#
# The core is laid out on the gate's axis, x = 96: Main Street (x 95-97) from
# the footbridge over the road to the Grand Garden, the promenade on to the
# lake. The East Walk (x 81-82) and the West Walk (x 110-111) run north beside
# the exhibits, one cell off each fence so viewing platforms fit between.

## Exhibits: the corners of the fence (cell edges, in order round it), high
## fence or not. Each has a bay where a plaza looks in.
const EXHIBITS := {
	"savanna": [[Vector2i(48, 24), Vector2i(80, 24), Vector2i(80, 48), Vector2i(76, 48), Vector2i(76, 60), Vector2i(80, 60), Vector2i(80, 76), Vector2i(48, 76)], false],
	"lagoon": [[Vector2i(46, 80), Vector2i(80, 80), Vector2i(80, 122), Vector2i(46, 122)], true],
	"ridge": [[Vector2i(113, 38), Vector2i(138, 38), Vector2i(138, 85), Vector2i(113, 85), Vector2i(113, 60), Vector2i(117, 60), Vector2i(117, 50), Vector2i(113, 50)], true],
	"forest": [[Vector2i(113, 89), Vector2i(138, 89), Vector2i(138, 145), Vector2i(113, 145), Vector2i(113, 124), Vector2i(117, 124), Vector2i(117, 114), Vector2i(113, 114)], true],
}

## The vehicle gate of each exhibit, on the side away from the guests, facing
## the perimeter road (dir 1: along z on the line x).
const GATES: Array[Vector3i] = [Vector3i(48, 40, 1), Vector3i(46, 100, 1), Vector3i(138, 66, 1), Vector3i(138, 106, 1)]

## Who lives where: species, how many, where they are let out, how many young.
const ANIMALS := [
	["triceratops", 4, Vector2i(58, 54), 1],
	["edmontosaurus", 5, Vector2i(62, 36), 1],
	["ankylosaurus", 2, Vector2i(72, 66), 0],
	["spinosaurus", 2, Vector2i(56, 112), 0],
	["deinosuchus", 3, Vector2i(64, 84), 0],
	["quetzalcoatlus", 3, Vector2i(70, 116), 0],
	["tyrannosaurus", 2, Vector2i(126, 72), 0],
	["allosaurus", 2, Vector2i(124, 46), 0],
	["deinonychus", 3, Vector2i(120, 64), 0],
	["brachiosaurus", 3, Vector2i(124, 112), 1],
	["stegosaurus", 3, Vector2i(122, 96), 1],
	["thescelosaurus", 4, Vector2i(120, 136), 1],
]

## How far each species' genome has come (what the labs carry on with).
const GENOME := {
	"edmontosaurus": 1.0, "thescelosaurus": 0.95, "deinonychus": 0.9, "deinosuchus": 0.9,
	"stegosaurus": 0.85, "allosaurus": 0.8, "ankylosaurus": 0.8, "triceratops": 0.75,
	"quetzalcoatlus": 0.7, "brachiosaurus": 0.7, "spinosaurus": 0.65, "tyrannosaurus": 0.6,
}

## The way a building's front looks, by its turn (Building.front_cell).
const FRONTS: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]
const N := Vector2i(0, 1)
const S := Vector2i(0, -1)
const W := Vector2i(1, 0)    # x grows to the west
const E := Vector2i(-1, 0)


func _build() -> void:
	var map: ParkMap = Game.map
	_ground()
	# The gate on the south shore.
	BuildTool.place_entrance(BuildTool.entrance_origin(Vector2i(96, 7)))
	# The staff crossing from the village into the park (a path the road
	# crosses), then the perimeter road and the village's loop off it.
	_wide(Vector2i(37, 77), Vector2i(44, 77), 2)
	_wide(Vector2i(33, 50), Vector2i(33, 60), 2)           # the village lane's south end
	for leg: Array in [[Vector2i(42, 16), Vector2i(128, 16)], [Vector2i(128, 16), Vector2i(128, 36)], [Vector2i(128, 36), Vector2i(140, 36)],
			[Vector2i(140, 36), Vector2i(140, 147)], [Vector2i(140, 147), Vector2i(42, 147)], [Vector2i(42, 147), Vector2i(42, 16)],
			[Vector2i(42, 58), Vector2i(26, 58)], [Vector2i(26, 58), Vector2i(26, 82)], [Vector2i(26, 82), Vector2i(42, 82)]]:
		_road(leg[0], leg[1])
	_paths()
	# Over the road on a footbridge from the gate into Main Street.
	_bridge(Vector2i(95, 14), Vector2i(95, 18), ParkMap.BRIDGE_FOOT, 3, "the gate's footbridge")
	# The lake promenade over the mouth of the Lagoon.
	_bridge(Vector2i(81, 98), Vector2i(81, 110), ParkMap.BRIDGE_FOOT, 2, "the lagoon footbridge")
	# Bollards: the staff pockets and the village are staff only.
	for c: Vector2i in [Vector2i(109, 39), Vector2i(109, 90), Vector2i(80, 130), Vector2i(84, 22), Vector2i(38, 77), Vector2i(38, 78)]:
		if not map.add_bollard(c):
			_fails.append("bollard at %s" % c)
	# The exhibits, each with its gate on the road side.
	for k: String in EXHIBITS:
		var e: Array = EXHIBITS[k]
		_fence_poly(e[0], e[1])
	for g: Vector3i in GATES:
		if map.can_place_gate(g):
			map.place_gate(g)
		else:
			_fails.append("gate at %s" % g)
	map.ensure_regions()
	_buildings()
	_village()
	_safari()
	_scenery()
	map.trees_changed.emit()
	map.ensure_regions()


## Water: a pond in each exhibit that has no lake, and the reflecting pond
## between Main Street and the East Walk.
func _ground() -> void:
	_pond(Vector2(60, 44), 4.0)
	_pond(Vector2(60, 63), 3.5)
	_pond(Vector2(126, 62), 4.0)
	# The ground between Main Street and the East Walk lies in a hollow at sea
	# level: raised to a meter first, so only the pond holds water.
	_raise(Rect2i(79, 28, 17, 22), 1.0)
	_pond(Vector2(88, 39), 2.8, 2.5)


func _paths() -> void:
	# The entry plaza, Main Street, the cross streets and the hub's ring.
	for z in range(7, 13):
		_path(Vector2i(93, z), Vector2i(99, z))
	_path(Vector2i(98, 13), Vector2i(101, 13))             # to the gate's bus stop
	_wide(Vector2i(95, 19), Vector2i(95, 46), 3)
	_wide(Vector2i(81, 20), Vector2i(122, 20), 2)          # Station Row
	_wide(Vector2i(81, 30), Vector2i(122, 30), 2)          # Garden Row
	_wide(Vector2i(121, 22), Vector2i(121, 29), 2)         # round the hotel
	_wide(Vector2i(90, 47), Vector2i(102, 47), 2)          # the hub's ring
	_wide(Vector2i(90, 58), Vector2i(102, 58), 2)
	_wide(Vector2i(90, 49), Vector2i(90, 57), 2)
	_wide(Vector2i(101, 49), Vector2i(101, 57), 2)
	_wide(Vector2i(83, 53), Vector2i(89, 53), 2)           # spokes east and west
	_wide(Vector2i(103, 53), Vector2i(109, 53), 2)
	_wide(Vector2i(95, 60), Vector2i(95, 94), 3)           # the promenade to the lake
	# The walks beside the exhibits, and the passes between them out to the
	# bus stops on the road.
	_wide(Vector2i(81, 22), Vector2i(81, 98), 2)           # East Walk
	_wide(Vector2i(81, 110), Vector2i(81, 142), 2)
	_wide(Vector2i(110, 22), Vector2i(110, 142), 2)        # West Walk
	_wide(Vector2i(45, 77), Vector2i(80, 77), 2)           # the east pass
	_wide(Vector2i(83, 77), Vector2i(94, 77), 2)           # Camp Crossing
	_wide(Vector2i(98, 77), Vector2i(109, 77), 2)
	_wide(Vector2i(112, 86), Vector2i(137, 86), 2)         # the west pass
	# The plazas in the bays.
	for z in range(49, 59):
		_path(Vector2i(79, z), Vector2i(80, z))            # Savanna bay
	for z in range(50, 60):
		_path(Vector2i(112, z), Vector2i(114, z))          # Ridge bay
	for z in range(115, 123):
		_path(Vector2i(112, z), Vector2i(114, z))          # Forest bay
	# Round the lake: the south shore, the north shore.
	_wide(Vector2i(83, 95), Vector2i(109, 95), 2)
	_wide(Vector2i(83, 143), Vector2i(109, 143), 2)
	# Staff only, past the bollards: the pocket behind Main Street, the one in
	# the grove by the lake, the one in the north woods.
	_path(Vector2i(103, 39), Vector2i(109, 39))
	_path(Vector2i(103, 90), Vector2i(109, 90))
	_path(Vector2i(73, 130), Vector2i(80, 130))
	_path(Vector2i(84, 22), Vector2i(84, 27))
	# The village's lane, from the crossing to its bus stop.
	_wide(Vector2i(33, 61), Vector2i(33, 79), 2)
	_path(Vector2i(35, 77), Vector2i(36, 77))
	_path(Vector2i(35, 78), Vector2i(36, 78))


func _buildings() -> void:
	# Main Street. West side (doors on x 97, the buildings face east), then
	# the east side (doors on x 95, facing west).
	_at("garden", Vector2i(97, 23), E)
	_at("food_stand", Vector2i(97, 25), E)
	_at("drinks_stand", Vector2i(97, 26), E)
	_at("restroom", Vector2i(97, 28), E)
	_at("restaurant", Vector2i(97, 33), E)
	_at("guest_office", Vector2i(97, 36), E)
	_at("food_stand", Vector2i(97, 39), E)
	_at("drinks_stand", Vector2i(97, 41), E)
	_at("first_aid", Vector2i(95, 23), W)
	_at("drinks_stand", Vector2i(95, 25), W)
	_at("souvenir_shop", Vector2i(95, 27), W)
	_at("restaurant", Vector2i(95, 33), W)
	_at("food_stand", Vector2i(95, 36), W)
	_at("restroom", Vector2i(95, 39), W)
	_at("drinks_stand", Vector2i(95, 41), W)
	_at("statue", Vector2i(95, 45), W)
	_at("statue", Vector2i(97, 45), E)
	_at("billboard", Vector2i(99, 10), E)
	# The hub: gardens round the Grand Garden's ring.
	_b("grand_garden", Vector2i(92, 49))
	_at("topiary", Vector2i(90, 49), W)
	_at("garden", Vector2i(90, 56), W)
	_at("topiary", Vector2i(102, 49), E)
	_at("garden", Vector2i(102, 56), E)
	_at("flower_garden", Vector2i(92, 59), S)
	_at("flower_garden", Vector2i(100, 59), S)
	# The hotel on Garden Row, its garden beside it.
	_at("resort", Vector2i(117, 30), N)
	_at("flower_garden", Vector2i(122, 26), E)
	# Round the reflecting pond and along Garden Row.
	_at("gazebo", Vector2i(82, 37), E)
	_at("picnic_area", Vector2i(88, 30), N)
	_at("garden", Vector2i(105, 31), S)
	# The staff pocket behind Main Street (past the bollard on the West Walk).
	_at("cleaning_hut", Vector2i(104, 39), N)
	_at("security_post", Vector2i(107, 39), N)
	_at("landscaping_shed", Vector2i(107, 39), S)
	_b("landscaping_shed", Vector2i(104, 42))
	# Savanna bay: the safari station by the track, platforms either side.
	_at("tour_station", Vector2i(79, 53), W)
	_at("viewing_platform", Vector2i(79, 49), W)
	_at("viewing_platform", Vector2i(79, 58), W)
	# Ridge bay: the dome's entrance at its head, the dome out on the ridge.
	var door := _at("dome_entrance", Vector2i(114, 54), E)
	var dome := _b("viewing_dome", Vector2i(120, 53))
	if door != null and dome != null:
		door.dome_at = dome.origin
	_at("viewing_platform", Vector2i(114, 50), E)
	_at("viewing_platform", Vector2i(114, 59), E)
	_at("restroom", Vector2i(110, 50), W)
	_at("drinks_stand", Vector2i(110, 57), W)
	# The Forest's bay.
	_at("viewing_platform", Vector2i(114, 116), E)
	_at("viewing_platform", Vector2i(114, 121), E)
	_at("picnic_area", Vector2i(110, 118), W)
	# Fossil Camp, between the promenade and the East Walk.
	_at("fossil_museum", Vector2i(95, 65), W)
	_at("playground", Vector2i(95, 69), W)
	_at("dig_pit", Vector2i(95, 73), W)
	_at("picnic_area", Vector2i(82, 63), E)
	_at("food_stand", Vector2i(82, 66), E)
	_at("restroom", Vector2i(82, 69), E)
	_at("drinks_stand", Vector2i(82, 71), E)
	_at("fossil_display", Vector2i(82, 74), E)
	_at("food_stand", Vector2i(85, 77), N)
	_at("gazebo", Vector2i(88, 78), S)
	# Ridge side, between the promenade and the West Walk.
	_at("restaurant", Vector2i(97, 65), E)
	_at("souvenir_shop", Vector2i(97, 68), E)
	_at("food_stand", Vector2i(97, 71), E)
	_at("drinks_stand", Vector2i(97, 73), E)
	_at("restroom", Vector2i(97, 75), E)
	_at("shelter", Vector2i(110, 63), W)
	_at("gazebo", Vector2i(110, 67), W)
	_at("picnic_area", Vector2i(110, 71), W)
	_at("flower_garden", Vector2i(110, 74), W)
	_at("topiary", Vector2i(104, 78), S)
	# Gardens where the promenade meets the lake.
	_at("flower_garden", Vector2i(95, 82), W)
	_at("garden", Vector2i(95, 86), W)
	_at("flower_garden", Vector2i(97, 82), E)
	_at("garden", Vector2i(97, 86), E)
	_at("picnic_area", Vector2i(82, 84), E)
	_at("gazebo", Vector2i(110, 84), W)
	# The staff pocket in the grove by the lake (past the bollard on the West
	# Walk): two cleaning huts for the busiest part of the park, and a shed.
	_at("cleaning_hut", Vector2i(104, 90), N)
	_at("cleaning_hut", Vector2i(107, 90), N)
	_at("landscaping_shed", Vector2i(105, 90), S)
	# The lake: the tower at the head of the promenade, the balloon beside it,
	# somewhere to eat on the shore, and on the far shore.
	_at("viewing_tower", Vector2i(96, 96), S)
	_at("balloon_field", Vector2i(102, 96), S)
	_at("restaurant", Vector2i(91, 96), S)
	_at("souvenir_shop", Vector2i(87, 96), S)
	_at("drinks_stand", Vector2i(85, 96), S)
	_at("food_stand", Vector2i(106, 96), S)
	_at("restroom", Vector2i(108, 96), S)
	_at("shelter", Vector2i(88, 95), N)
	_at("gazebo", Vector2i(85, 143), N)
	_at("topiary", Vector2i(89, 143), N)
	_at("restroom", Vector2i(100, 143), N)
	_at("picnic_area", Vector2i(104, 143), N)
	# The staff pocket off Station Row, behind the east side of Main Street.
	_at("cleaning_hut", Vector2i(84, 24), E)
	_b("landscaping_shed", Vector2i(85, 26))
	# The north staff pocket (past the bollard on the East Walk).
	_at("cleaning_hut", Vector2i(75, 130), N)
	_at("security_post", Vector2i(78, 130), S)
	_b("landscaping_shed", Vector2i(70, 134))
	# Bus stops: at the gate, the east pass, the north shore, the west pass,
	# each opening onto the road with the path behind.
	_b("bus_stop", Vector2i(100, 14), 0)
	_at("shelter", Vector2i(104, 21), S)                   # for rain at the gate end of Main Street
	_b("bus_stop", Vector2i(44, 79), 3)
	_b("bus_stop", Vector2i(95, 145), 0)
	_b("bus_stop", Vector2i(138, 86), 1)
	# Restrooms and drinks where the east bus stop lets guests off.
	_at("restroom", Vector2i(46, 77), N)
	_at("drinks_stand", Vector2i(44, 77), N)
	# Feeders inside the exhibits.
	_b("herbivore_feeder", Vector2i(72, 34))
	_b("herbivore_feeder", Vector2i(72, 70))
	_b("herbivore_feeder", Vector2i(130, 98))
	_b("herbivore_feeder", Vector2i(130, 128))
	_b("carnivore_feeder", Vector2i(50, 88))
	_b("carnivore_feeder", Vector2i(52, 118))
	_b("carnivore_feeder", Vector2i(132, 44))
	_b("carnivore_feeder", Vector2i(132, 78))
	# Viewing platforms along the walks, between path and fence.
	for z: int in [28, 36, 42, 64, 70]:
		_at("viewing_platform", Vector2i(81, z), W)        # East Walk, Savanna
	for z: int in [84, 90, 114, 119]:
		_at("viewing_platform", Vector2i(81, z), W)        # East Walk, Lagoon
	for x: int in [52, 60, 68, 74]:
		_at("viewing_platform", Vector2i(x, 77), N)        # east pass, Savanna side
		_at("viewing_platform", Vector2i(x, 78), S)        # Lagoon side
	for z: int in [42, 66, 74, 80]:
		_at("viewing_platform", Vector2i(111, z), E)       # West Walk, Ridge
	for z: int in [94, 102, 108, 130, 138]:
		_at("viewing_platform", Vector2i(111, z), E)       # West Walk, Forest
	for x: int in [118, 124, 130]:
		_at("viewing_platform", Vector2i(x, 86), N)        # west pass, Ridge side
		_at("viewing_platform", Vector2i(x, 87), S)        # Forest side


## The staff village outside the road, on the east coast: the lane down the
## middle of the loop with the homes and offices on it, the garages and the
## depot on the loop's far side facing the road, the helipad behind them.
func _village() -> void:
	_at("park_hq", Vector2i(34, 63), E)
	_at("fossil_lab", Vector2i(34, 66), E)
	_at("fossil_lab", Vector2i(34, 69), E)
	_at("hatchery", Vector2i(34, 72), E)
	_at("rd_workshop", Vector2i(34, 75), E)
	_at("staff_lodge", Vector2i(33, 64), W)
	_at("staff_lodge", Vector2i(33, 70), W)
	_at("staff_lodge", Vector2i(33, 76), W)
	_at("staff_lodge", Vector2i(34, 53), E)
	_b("bus_stop", Vector2i(33, 80), 0)
	_garage_at("ranger_station", Vector2i(25, 62), W)
	_garage_at("ranger_station", Vector2i(25, 68), W)
	_garage_at("maintenance", Vector2i(25, 74), W)
	_at("bus_depot", Vector2i(25, 79), W)
	_b("helipad", Vector2i(16, 64))


## The safari: a loop through the Savanna from the station in its bay, in by
## one gate and out by another.
func _safari() -> void:
	var ring: Array[Vector2i] = []
	for leg: Array in [[Vector2i(76, 50), Vector2i(76, 58)], [Vector2i(76, 58), Vector2i(68, 58)], [Vector2i(68, 58), Vector2i(68, 72)],
			[Vector2i(68, 72), Vector2i(52, 72)], [Vector2i(52, 72), Vector2i(52, 28)], [Vector2i(52, 28), Vector2i(68, 28)],
			[Vector2i(68, 28), Vector2i(68, 50)], [Vector2i(68, 50), Vector2i(76, 50)]]:
		for c in _line(leg[0], leg[1]):
			if ring.is_empty() or ring[ring.size() - 1] != c:
				ring.append(c)
	Game.map.add_tracks(ring)
	Game.map.widen_tracks()


## Trees, giant trees and rocks: the Forest's giants and woods, cover in every
## exhibit, the promenade's rows, and belts that hide the road and the staff.
func _scenery() -> void:
	var map: ParkMap = Game.map
	# The Giant Forest.
	for c: Vector3i in [Vector3i(126, 96, 4), Vector3i(128, 104, 4), Vector3i(126, 134, 4), Vector3i(130, 140, 3), Vector3i(124, 120, 3), Vector3i(134, 114, 3)]:
		_clump(Vector2i(c.x, c.y), c.z, 0.5, c.x)
	for c: Vector2i in [Vector2i(116, 104), Vector2i(124, 98), Vector2i(132, 108), Vector2i(122, 126), Vector2i(130, 120), Vector2i(116, 138), Vector2i(134, 134)]:
		_giant(c)
	# Cover in the other exhibits.
	for c: Vector3i in [Vector3i(56, 30, 2), Vector3i(64, 68, 2), Vector3i(50, 50, 2), Vector3i(74, 40, 2),
			Vector3i(50, 84, 2), Vector3i(76, 90, 2), Vector3i(48, 108, 2), Vector3i(72, 118, 2), Vector3i(66, 106, 2),
			Vector3i(134, 56, 3), Vector3i(132, 80, 2)]:
		_clump(Vector2i(c.x, c.y), c.z, 0.5, c.x)
	for c: Vector2i in [Vector2i(58, 50), Vector2i(64, 38)]:
		_giant(c)
	for c: Vector3i in [Vector3i(128, 70, 3), Vector3i(118, 80, 2), Vector3i(134, 50, 2), Vector3i(54, 100, 2), Vector3i(74, 96, 2)]:
		_rocks(Vector2i(c.x, c.y), c.z, 4, c.y)
	# Rows of trees along the promenade and the walks' outer sides.
	for z in range(61, 94, 4):
		_tree(Vector2i(94, z))
		_tree(Vector2i(98, z))
	for z in range(22, 46, 3):
		_tree(Vector2i(83, z))
		_tree(Vector2i(109, z))
	# Belts: inside the road, round the staff pockets, round the village.
	for x in range(44, 127, 2):
		_tree(Vector2i(x, 19))
	for z in range(26, 145, 3):
		_tree(Vector2i(44, z))
		_tree(Vector2i(45, z + 1))
	for x in range(48, 136, 3):
		_tree(Vector2i(x, 145))
	_clump(Vector2i(104, 44), 3, 0.6, 1)
	_clump(Vector2i(74, 134), 4, 0.6, 2)
	_clump(Vector2i(105, 90), 5, 0.7, 3)
	_clump(Vector2i(86, 25), 3, 0.6, 5)
	# Groves in the middle of the blocks, so the lawns between the paths read
	# as parkland.
	for c: Vector3i in [Vector3i(103, 69, 3), Vector3i(88, 68, 2), Vector3i(88, 89, 3), Vector3i(106, 25, 2)]:
		_clump(Vector2i(c.x, c.y), c.z, 0.45, c.y)
	_clump(Vector2i(85, 45), 2, 0.6, 4)
	for z in range(56, 86, 2):
		_tree(Vector2i(39, z))
	for x in range(14, 40, 3):
		_tree(Vector2i(x, 86))
		_tree(Vector2i(x, 54))
	# The woods north of the Lagoon and round the lake.
	for c: Vector3i in [Vector3i(56, 134, 5), Vector3i(66, 140, 3), Vector3i(48, 128, 3), Vector3i(104, 132, 1), Vector3i(106, 122, 1)]:
		_clump(Vector2i(c.x, c.y), c.z, 0.55, c.x)


func _tree(c: Vector2i) -> void:
	var map: ParkMap = Game.map
	if map.in_bounds(c) and map.can_place_path(c) and map.is_walkable(c) and map.road[map.idx_v(c)] == 0:
		map.add_tree(c, false)


## A building whose door opens onto `door` (the path or road cell just
## outside the middle of its front), its front looking `facing` (N, S, E, W).
func _at(type: String, door: Vector2i, facing: Vector2i) -> Building:
	var r := FRONTS.find(facing)
	return _b(type, _origin_for(type, door, r), r)


## The origin that puts a building's front cell (Building.front_cell) on `door`.
static func _origin_for(type: String, door: Vector2i, r: int) -> Vector2i:
	var s := Building.footprint(type, r)
	for dz in range(-s.y - 1, s.y + 2):
		for dx in range(-s.x - 1, s.x + 2):
			var o := door + Vector2i(dx, dz)
			if Building.front_cell(type, o, r) == door:
				return o
	return door


## A building with a garage, its doors opening onto `door` (a road).
func _garage_at(type: String, door: Vector2i, facing: Vector2i) -> Building:
	var r := FRONTS.find(facing)
	var o := _origin_for(type, door, r)
	var why := BuildTool.site_problem(type, o, r)
	if why.begins_with("Can't build there"):
		_level(o, Building.footprint(type, r))
		why = BuildTool.site_problem(type, o, r)
	if why == "" and not Garage.site_ok(type, o, r):
		why = "no room in front of its garage"
	if why != "":
		_fails.append("%s at %s r%d: %s" % [type, o, r, why])
		return null
	return BuildTool.spawn_building(type, o, r)


## A footbridge or road bridge from bank `a` to bank `b`, `wide` cells.
func _bridge(a: Vector2i, b: Vector2i, kind: int, wide: int, what: String) -> void:
	var plan: Dictionary = Game.map.bridge_plan(a, b, kind, false, wide)
	if String(plan["problem"]) == "":
		Game.map.build_bridge(plan, kind)
	else:
		_fails.append("%s: %s" % [what, plan["problem"]])


## A fence round the corners `pts` (cell edges, in order, closed).
func _fence_poly(pts: Array, high: bool) -> void:
	var edges: Array[Vector3i] = []
	for i in pts.size():
		edges.append_array(Game.map.fence_line_edges(pts[i], pts[(i + 1) % pts.size()]))
	Game.map.add_fences(edges, ParkMap.FENCE_HIGH if high else ParkMap.FENCE_BASIC)

# --- Research, animals, marketing ------------------------------------------------

func _setup() -> void:
	var r := Game.research
	r.unlock_all()
	r.projects_done = Game.TECH.size()
	for sp: String in GENOME:
		r.genome[sp] = float(GENOME[sp])
	r.unlocked_changed.emit()
	var map: ParkMap = Game.map
	for a: Array in ANIMALS:
		var sp: String = a[0]
		var at: Vector2i = a[2]
		for i in int(a[1]):
			var c := map.nearest_walkable(at + Vector2i((i % 3) * 3 - 3, (i / 3) * 3 - 2), 6)
			var young := i >= int(a[1]) - int(a[3])
			var d := BuildTool.spawn_dino(sp, c, float(GENOME[sp]), 0.55 if young else 1.0)
			if d.loose:
				_fails.append("%s let out loose at %s" % [d.display_name, c])
	for pair: Array in [["tyrannosaurus", "Ember"], ["spinosaurus", "Driftwood"], ["brachiosaurus", "Willow"], ["triceratops", "Bramble"]]:
		for d in Game.dinosaurs:
			if d.species == pair[0]:
				d.rename(pair[1])
				break
	Game.marketing.start_campaign("families", 7)
	Game.marketing.set_mascot("triceratops")


# --- Every two game-seconds ----------------------------------------------------

## The labs kept busy (a dig team out where the least decoded species are
## found) and the ticket at Dave's price.
func _step() -> void:
	var r := Game.research
	if r.expeditions.size() < r.max_expeditions() and Game.money > 60000:
		var best := ""
		var want := 0.0
		for site: String in Game.DIG_SITES:
			if r.send_problem(site) != "":
				continue
			var w := 0.0
			var finds: Dictionary = Game.DIG_SITES[site]["species"]
			for sp: String in finds:
				w += (1.0 - float(r.genome.get(sp, 0.0))) * float(finds[sp])
			if w > want:
				want = w
				best = site
		if best != "":
			r.send(best)
	for it: Dictionary in Game.manager.items:
		if String(it["id"]) == "fee":
			Game.manager.apply("fee")
			print("MAKESHOWCASE day %d: ticket set to $%d on Dave's advice" % [Game.day, Game.entrance_fee])
			break


# --- Reporting and the save ----------------------------------------------------

func _report_line() -> void:
	var sp := {}
	for d in Game.dinosaurs:
		if not d.dead:
			sp[d.species.substr(0, 5)] = int(sp.get(d.species.substr(0, 5), 0)) + 1
	print("MAKESHOWCASE day %d money=%d rating=%.2f guests=%d dinos=%d %s eggs=%d" % [
		Game.day, Game.money, Game.rating, Game.visitors.size(), Game.alive_dinosaurs(), str(sp), Game.research.eggs.size()])
	for it: Dictionary in Game.manager.items:
		var show: Dictionary = it.get("show", {})
		print("MAKESHOWCASE advice: %s at %s" % [String(it.get("title", it["id"])), str(show.get("cell", "-"))])
	var fb := Game.feedback_summary()
	var top := []
	for t: Array in fb["thoughts"]:
		if top.size() < 10:
			top.append("%s %.2f" % [t[0], float(t[1])])
	print("MAKESHOWCASE feedback (%d): parts %s; said %s" % [int(fb["count"]), str(fb["parts"]), ", ".join(top)])


func _finish() -> void:
	_done = true
	var fails: Array[String] = []
	if _titan:
		fails.append("the giant came")
	# The island's story must not have begun: the journal's first entry (written
	# by itself on day two) is cleared, and the rest must be a new park's.
	var plot: Plot = Game.plot
	plot.journal.clear()
	plot.unread = 0
	plot.built = 0
	plot.grew = true
	var fresh := Plot.new()
	var blank := fresh.to_dict()
	fresh.free()
	if JSON.stringify(plot.to_dict()) != JSON.stringify(blank):
		fails.append("the story has begun: %s" % JSON.stringify(plot.to_dict()))
	if not Game.stories.is_empty():
		fails.append("staff stories heard")
	for d in Game.dinosaurs:
		if not d.dead and d.loose:
			fails.append("%s is loose" % d.display_name)
	var counts := {}
	for d in Game.dinosaurs:
		if not d.dead:
			counts[d.species] = int(counts.get(d.species, 0)) + 1
	var types := {}
	for b in Game.buildings:
		types[b.type] = int(types.get(b.type, 0)) + 1
	print("MAKESHOWCASE park: day %d %.2f, $%d, rating %.2f, %d guests, %d dinosaurs %s" % [Game.day, Game.day_time, Game.money, Game.rating, Game.visitors.size(), Game.alive_dinosaurs(), str(counts)])
	print("MAKESHOWCASE buildings (%d): %s" % [Game.buildings.size(), str(types)])
	var told := {}
	for d in Game.dinosaurs:
		var e := Exhibit.of_dino(d)
		if e != null and not told.has(e.region):
			told[e.region] = true
			print("MAKESHOWCASE exhibit %s: %.1f / 10, %d animals, welfare %.2f, visibility %.2f" % [Game.map.exhibit_name(e.region), e.mark, e.animals.size(), e.welfare, e.visibility])
	if args.has("picture"):
		paint(String(args["picture"]))
	if not fails.is_empty():
		print("MAKESHOWCASE FAIL: %s" % "; ".join(fails))
		get_tree().quit(1)
		return
	# As SaveSystem.save writes a file, but to `out_path` and as no park's own.
	var data := SaveSystem.collect()
	data.erase("park_id")
	data["name"] = NAME
	data["saved_at"] = int(Time.get_unix_time_from_system())
	var top := {"name": NAME, "summary": data["summary"], "saved_at": data["saved_at"], "version": SaveSystem.VERSION, "cells": int(data["cells"])}
	var text: String = SaveSystem._text(top, data)
	var path := out_path if out_path.contains("://") or out_path.is_absolute_path() else "res://" + out_path
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("MAKESHOWCASE FAIL: cannot write %s" % path)
		get_tree().quit(1)
		return
	f.store_string(text)
	f.close()
	var back := SaveSystem._parse(FileAccess.get_file_as_string(path), "")
	if back.is_empty():
		print("MAKESHOWCASE FAIL: %s does not load" % path)
		get_tree().quit(1)
		return
	print("MAKESHOWCASE PASS wrote %s (%d bytes): %s" % [path, text.length(), data["summary"]])
	get_tree().quit()

# --- Helpers -------------------------------------------------------------------

var _fails: Array[String] = []

func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	return main._line(a, b)


## A building at exactly `origin` turned `r` (its ground cleared and leveled
## first where it has to be), or a note of why not.
func _b(type: String, origin: Vector2i, r := 0) -> Building:
	var why := BuildTool.site_problem(type, origin, r)
	if why.begins_with("Can't build there"):
		_level(origin, Building.footprint(type, r))
		why = BuildTool.site_problem(type, origin, r)
	if why != "":
		_fails.append("%s at %s r%d: %s" % [type, origin, r, why])
		return null
	return BuildTool.spawn_building(type, origin, r)


func _path(a: Vector2i, b: Vector2i) -> void:
	var cells: Array[Vector2i] = []
	for c in _line(a, b):
		if Game.map.can_place_path(c):
			cells.append(c)
	Game.map.add_paths(cells)


## A path `w` cells wide: the line from a to b and its neighbors to +x or +z.
func _wide(a: Vector2i, b: Vector2i, w: int) -> void:
	var step := Vector2i(1, 0) if a.x == b.x else Vector2i(0, 1)
	for k in w:
		_path(a + step * k, b + step * k)


func _road(a: Vector2i, b: Vector2i) -> void:
	Game.map.lay_road(_line(a, b))


## A fenced exhibit: cells p.x .. q.x - 1, p.y .. q.y - 1.
func _fence(p: Vector2i, q: Vector2i, high := false) -> void:
	var edges: Array[Vector3i] = []
	edges.append_array(Game.map.fence_line_edges(p, Vector2i(q.x, p.y)))
	edges.append_array(Game.map.fence_line_edges(Vector2i(q.x, p.y), q))
	edges.append_array(Game.map.fence_line_edges(q, Vector2i(p.x, q.y)))
	edges.append_array(Game.map.fence_line_edges(Vector2i(p.x, q.y), p))
	Game.map.add_fences(edges, ParkMap.FENCE_HIGH if high else ParkMap.FENCE_BASIC)


## Trees and rocks off a footprint, and its ground leveled to its mean height.
func _level(origin: Vector2i, size: Vector2i) -> void:
	var t: Terrain = Game.terrain
	var sum := 0.0
	var k := 0
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			Game.map.remove_tree(Vector2i(x, z))
			Game.map.remove_rock(Vector2i(x, z))
			sum += t.cell_height(Vector2i(x, z))
			k += 1
	t.blend_rect(Rect2i(origin, size), maxf(0.3, sum / maxf(1.0, k)), 2.0)


## A pond: open water `radius` cells across, its banks easing back up to the
## ground over `bank` cells (by default wider where the ground is higher, so a
## pond on a rise does not sit in a crater). Only ever lowers the ground.
func _pond(c: Vector2, radius: float, bank := -1.0) -> void:
	var t: Terrain = Game.terrain
	var h0 := t.cell_height(Vector2i(c))
	if bank < 0.0:
		bank = maxf(3.0, (h0 + 1.3) * 1.3)
	var reach := radius + bank
	var x0 := maxi(0, floori(c.x - reach))
	var z0 := maxi(0, floori(c.y - reach))
	var x1 := mini(t.n, ceili(c.x + reach))
	var z1 := mini(t.n, ceili(c.y + reach))
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(x, z).distance_to(c)
			if d > reach:
				continue
			var i := t._vi(x, z)
			var want := -1.3 - 0.5 * (1.0 - d / radius) if d <= radius else lerpf(-0.9, t.heights[i], smoothstep(0.0, 1.0, (d - radius) / bank))
			t.heights[i] = minf(t.heights[i], want)
	t._after_edit(x0, z0, x1, z1)


## The ground in `rect` raised to at least `h` (never lowered).
func _raise(rect: Rect2i, h: float) -> void:
	var t: Terrain = Game.terrain
	for z in range(rect.position.y, rect.end.y + 1):
		for x in range(rect.position.x, rect.end.x + 1):
			var i := t._vi(x, z)
			t.heights[i] = maxf(t.heights[i], h)
	t._after_edit(rect.position.x, rect.position.y, rect.end.x, rect.end.y)


## Trees in a round clump (`share` of the cells), chosen by the cell.
func _clump(c: Vector2i, radius: int, share: float, salt := 0) -> void:
	var map: ParkMap = Game.map
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dz * dz > radius * radius + radius:
				continue
			var t := c + Vector2i(dx, dz)
			if map.in_bounds(t) and Terrain._hash01(t.x * 7 + salt, t.y * 13 + 5) < share:
				map.add_tree(t, false)


func _giant(c: Vector2i) -> void:
	var map: ParkMap = Game.map
	if map.tree[map.idx_v(c)] != 0:
		map.remove_tree(c)
	if not map.giant_near(c, 3):
		map.add_tree(c, false, ParkMap.TREE_GIANT)


func _rocks(c: Vector2i, radius: int, count: int, salt := 0) -> void:
	var map: ParkMap = Game.map
	var k := 0
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if k >= count:
				return
			var t := c + Vector2i(dx, dz)
			if map.in_bounds(t) and Terrain._hash01(t.x * 11 + salt, t.y * 3 + 17) < float(count) / float((2 * radius + 1) * (2 * radius + 1)) * 1.6:
				if map.add_rock(t, Rocks.mixed_shape(t), 2 + int(Terrain._hash01(t.x, t.y) * 5.0)):
					k += 1


## The map as a picture (--survey, --picture): 4 px a cell, x to the right and
## z down (north is down, east to the left); exhibits' fences black or red
## (high), dinosaurs orange.
static func paint(path: String, scale := 4) -> void:
	var map: ParkMap = Game.map
	var n := map.n
	var img := IslandPreview.paint(Game.terrain.heights, n)
	img.flip_x()
	img.flip_y()
	var big := Image.create(n * scale, n * scale, false, Image.FORMAT_RGB8)
	for z in n:
		for x in n:
			var i := z * n + x
			var c := img.get_pixel(x, z)
			if x % 16 == 0 or z % 16 == 0:
				c = c.darkened(0.25 if (x % 64 == 0 or z % 64 == 0) else 0.1)
			if map.path[i] == 1:
				c = Color(0.93, 0.9, 0.8)
			if map.road[i] != 0:
				c = Color(0.25, 0.25, 0.27)
			if map.track[i] != 0:
				c = Color(0.6, 0.42, 0.25)
			if map.bridge[i] != 0:
				c = Color(0.75, 0.55, 0.85)
			if map.bollard[i] != 0:
				c = Color(1, 1, 0)
			var b = map.bld[i]
			if b != null:
				c = Game.BUILDINGS[b.type]["color"]
			big.fill_rect(Rect2i(x * scale, z * scale, scale, scale), c)
			if map.tree[i] == ParkMap.TREE:
				big.fill_rect(Rect2i(x * scale + 1, z * scale + 1, scale - 2, scale - 2), Color(0.05, 0.25, 0.08))
			elif map.tree[i] == ParkMap.TREE_GIANT:
				big.fill_rect(Rect2i(x * scale, z * scale, scale, scale), Color(0.0, 0.12, 0.0))
			if map.rock[i] != 0:
				big.fill_rect(Rect2i(x * scale + 1, z * scale + 1, scale - 2, scale - 2), Color(0.55, 0.55, 0.55))
	for z in n:
		for x in n:
			if map.fence_h[z * n + x] > 0.0:
				var hi := map.fence_kind_h[z * n + x] == ParkMap.FENCE_HIGH
				big.fill_rect(Rect2i(x * scale, z * scale - 1, scale, 2), Color(0.8, 0.1, 0.1) if hi else Color(0.1, 0.1, 0.1))
			if map.fence_v[z * (n + 1) + x] > 0.0:
				var hi2 := map.fence_kind_v[z * (n + 1) + x] == ParkMap.FENCE_HIGH
				big.fill_rect(Rect2i(x * scale - 1, z * scale, 2, scale), Color(0.8, 0.1, 0.1) if hi2 else Color(0.1, 0.1, 0.1))
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var cell := map.world_to_cell(d.position)
		big.fill_rect(Rect2i(cell.x * scale - 2, cell.y * scale - 2, 5, 5), Color(1, 0.4, 0.0))
	big.save_png(path)


func _dump(path: String) -> void:
	var map: ParkMap = Game.map
	var t: Terrain = Game.terrain
	var n := map.n
	var h := []
	var w := []
	var tr := []
	var ok := []
	for z in n:
		for x in n:
			var c := Vector2i(x, z)
			h.append(snappedf(t.cell_height(c), 0.01))
			w.append(1 if map.is_water(c) else 0)
			tr.append(int(map.tree[map.idx_v(c)]))
			ok.append(1 if map.is_walkable(c) else 0)
	var f := FileAccess.open(path, FileAccess.WRITE)
	var pa := []
	var ro := []
	var tk := []
	var br := []
	var bo := []
	var fh := []
	var fv := []
	for i in n * n:
		pa.append(int(map.path[i]))
		ro.append(int(map.road[i]))
		tk.append(int(map.track[i]))
		br.append(int(map.bridge[i]))
		bo.append(int(map.bollard[i]))
		fh.append(int(map.fence_kind_h[i]) if map.fence_h[i] > 0.0 else 0)
	for z in n:
		for x in n + 1:
			fv.append(int(map.fence_kind_v[z * (n + 1) + x]) if map.fence_v[z * (n + 1) + x] > 0.0 else 0)
	var bl := []
	for b in Game.buildings:
		bl.append([b.type, b.origin.x, b.origin.y, b.size.x, b.size.y, b.rot, Building.front_cell(b.type, b.origin, b.rot).x, Building.front_cell(b.type, b.origin, b.rot).y])
	var dn := []
	for d in Game.dinosaurs:
		var cc := map.world_to_cell(d.position)
		dn.append([d.species, cc.x, cc.y])
	var gates := []
	for g in map.gate_edges():
		gates.append([g.x, g.y, g.z])
	f.store_string(JSON.stringify({"n": n, "h": h, "water": w, "tree": tr, "walk": ok, "path": pa, "road": ro, "track": tk, "bridge": br,
		"bollard": bo, "fh": fh, "fv": fv, "buildings": bl, "dinos": dn, "gates": gates, "fails": _fails}))
	f.close()
