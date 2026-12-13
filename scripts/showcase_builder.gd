extends Node
## --makeshowcase[=PATH] (headless; added by main.gd only with that flag): builds
## the showcase park and writes it to PATH as an ordinary save file. The
## shipped file is assets/parks/showcase.json, the park the title's Showcase
## park opens on the desktop and in the browser:
##
##   godot --headless --path . --fixed-fps 60 -- --makeshowcase --nodraw
##
## A Medium island (CELLS) on a fixed seed (SEED) with every kind of thing the
## game has, laid out by hand below (Matt, 2026-12-13: "a well thought out
## showcase park on a medium sized park, aesthetically pleasing and a good
## demonstration of all the features"): Main Street from the gate to the Grand
## Garden, the gardens and children's corner on Garden Row, the hotel, a staff
## yard with garages, lodges and the helipad, a service road with buses and a
## footbridge over it, ten exhibits with all twelve species round the lakes, a
## safari ring through the Triceratops plains, the balloon, the tower and the
## dome. The park is put up at no cost on its first morning (as --demo's is),
## with every project and study done and each species' genome part decoded,
## then the real game runs it to day DAY, SAVE_TIME (guests, staff, breeding,
## the labs with a dig team always out, which finish most genomes by then,
## Dave's ticket price) and it is saved. `--fixed-fps 60` makes the
## same park every time. Without --cells/--seed the island is chosen here (the
## scene is reloaded once with it).
##
##   --survey=FILE.png    builds, paints the map (debug) and quits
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
# the mountains to the west).

## Exhibits: fence corners p, q (cells p .. q - 1), high-security or not.
const EXHIBITS := {
	"duckbill": [Vector2i(22, 36), Vector2i(59, 75), false],
	"armored": [Vector2i(62, 44), Vector2i(95, 75), false],
	"trike": [Vector2i(99, 40), Vector2i(139, 75), false],
	"rex": [Vector2i(113, 81), Vector2i(137, 123), true],
	"spino": [Vector2i(82, 96), Vector2i(109, 147), true],
	"lagoon": [Vector2i(42, 83), Vector2i(78, 121), false],
	"ptero": [Vector2i(113, 126), Vector2i(137, 153), false],
	"brachio": [Vector2i(18, 124), Vector2i(78, 162), true],
	"allo": [Vector2i(82, 151), Vector2i(110, 179), false],
	"raptor": [Vector2i(18, 83), Vector2i(39, 121), false],
}

## A gate in each exhibit's fence (edges: dir 0 runs along x on the line z,
## dir 1 along z on the line x), facing open ground the vehicles can reach.
const GATES: Array[Vector3i] = [
	Vector3i(40, 36, 0), Vector3i(70, 44, 0), Vector3i(128, 81, 0), Vector3i(104, 96, 0), Vector3i(46, 83, 0),
	Vector3i(133, 126, 0), Vector3i(30, 124, 0), Vector3i(98, 151, 0), Vector3i(28, 83, 0),
]

## Who lives where: species, how many, where they are let out, how many young.
const ANIMALS := [
	["edmontosaurus", 5, Vector2i(42, 52), 1],
	["thescelosaurus", 4, Vector2i(30, 64), 1],
	["stegosaurus", 3, Vector2i(76, 52), 1],
	["ankylosaurus", 2, Vector2i(86, 66), 0],
	["triceratops", 4, Vector2i(112, 52), 1],
	["tyrannosaurus", 2, Vector2i(126, 100), 0],
	["spinosaurus", 2, Vector2i(105, 104), 0],
	["deinosuchus", 3, Vector2i(47, 92), 0],
	["quetzalcoatlus", 3, Vector2i(131, 136), 0],
	["brachiosaurus", 3, Vector2i(44, 132), 1],
	["allosaurus", 2, Vector2i(92, 158), 0],
	["deinonychus", 4, Vector2i(26, 92), 0],
]

## How far each species' genome has come (what the labs carry on with).
const GENOME := {
	"edmontosaurus": 1.0, "thescelosaurus": 0.95, "deinonychus": 0.9, "deinosuchus": 0.9,
	"stegosaurus": 0.85, "allosaurus": 0.8, "ankylosaurus": 0.8, "triceratops": 0.75,
	"quetzalcoatlus": 0.7, "brachiosaurus": 0.7, "spinosaurus": 0.65, "tyrannosaurus": 0.6,
}


func _build() -> void:
	var map: ParkMap = Game.map
	var t: Terrain = Game.terrain
	# Ground first: the two lakes kept apart, the lagoon's two pools joined,
	# and a pond in every exhibit that has no lake, and one in the gardens.
	t.blend_rect(Rect2i(74, 97, 8, 14), 1.4, 2.0)
	_pond(Vector2(57, 103), 3.5, 2.0)
	_pond(Vector2(62, 102), 2.5, 2.0)
	_pond(Vector2(36, 56), 4.0)
	_pond(Vector2(31, 59), 3.0)
	_pond(Vector2(80, 60), 3.5)
	_pond(Vector2(119, 57), 4.0)
	_pond(Vector2(124, 110), 4.0)
	_pond(Vector2(40, 141), 4.5)
	_pond(Vector2(96, 165), 4.0)
	_pond(Vector2(28, 101), 3.5)
	_pond(Vector2(82, 38), 4.5, 3.0)
	# The gate and Main Street.
	var gate := Vector2i(96, 7)
	BuildTool.place_entrance(BuildTool.entrance_origin(gate))
	_wide(Vector2i(95, 7), Vector2i(95, 26), 3)
	_b("grand_garden", Vector2i(92, 27))
	_wide(Vector2i(96, 36), Vector2i(96, 74), 2)
	# Garden Row across Main Street, out to the staff yard (staff only past
	# the bollards), and the walk round the pond garden.
	_path(Vector2i(60, 22), Vector2i(138, 22))
	_path(Vector2i(90, 31), Vector2i(66, 31))
	_path(Vector2i(66, 32), Vector2i(66, 42))
	_path(Vector2i(102, 31), Vector2i(110, 31))
	# The service road: in beside Main Street, west past the staff yard, up
	# the island's west side and back east between the plains and the valley
	# to the lakes.
	_road(Vector2i(100, 17), Vector2i(141, 17))
	_road(Vector2i(141, 18), Vector2i(141, 78))
	_road(Vector2i(140, 78), Vector2i(92, 78))
	# Walks between the exhibits.
	_path(Vector2i(60, 23), Vector2i(60, 81))          # Meadow Walk
	_path(Vector2i(98, 75), Vector2i(138, 75))         # Ridge Walk
	_path(Vector2i(40, 81), Vector2i(111, 81))         # Lake Walk
	_path(Vector2i(40, 82), Vector2i(40, 122))         # East Walk
	_path(Vector2i(41, 122), Vector2i(80, 122))        # Brachiosaurus Walk
	_path(Vector2i(80, 82), Vector2i(80, 149))         # Causeway
	_path(Vector2i(81, 149), Vector2i(111, 149))       # North Walk
	_path(Vector2i(111, 82), Vector2i(111, 156))       # Valley Walk
	_path(Vector2i(112, 124), Vector2i(136, 124))      # Cliff Walk
	_path(Vector2i(81, 94), Vector2i(110, 94))         # Spinosaurus Shore
	_path(Vector2i(81, 87), Vector2i(110, 87))         # through Lakeside Plaza
	_path(Vector2i(92, 82), Vector2i(92, 93))
	# Main Street over the road on a footbridge.
	var plan: Dictionary = map.bridge_plan(Vector2i(96, 76), Vector2i(96, 80), ParkMap.BRIDGE_FOOT, false, 2)
	if String(plan["problem"]) == "":
		map.build_bridge(plan, ParkMap.BRIDGE_FOOT)
	else:
		_fails.append("footbridge over the road: %s" % plan["problem"])
	# Bollards: the staff yard is staff only.
	map.add_bollard(Vector2i(111, 22))
	# Fences, each exhibit with a gate the rangers and mechanics drive in by
	# (the Triceratops plains have the safari's).
	for k: String in EXHIBITS:
		var e: Array = EXHIBITS[k]
		_fence(e[0], e[1], e[2])
	for g: Vector3i in GATES:
		if map.can_place_gate(g):
			map.place_gate(g)
		else:
			_fails.append("gate at %s" % g)
	map.ensure_regions()
	_buildings()
	_safari()
	_scenery()
	map.trees_changed.emit()
	map.ensure_regions()


func _buildings() -> void:
	# Main Street, west side (shops facing the street).
	_b("food_stand", Vector2i(98, 8), 3)
	_b("souvenir_shop", Vector2i(98, 10), 3)
	_b("drinks_stand", Vector2i(98, 12), 3)
	_b("restroom", Vector2i(98, 13), 3)
	_b("bus_stop", Vector2i(98, 16), 1)
	_b("restaurant", Vector2i(98, 19), 3)
	_b("souvenir_shop", Vector2i(98, 23), 3)
	# East side.
	_b("park_hq", Vector2i(91, 8), 1)
	_b("food_stand", Vector2i(93, 11), 1)
	_b("drinks_stand", Vector2i(94, 13), 1)
	_b("restroom", Vector2i(93, 14), 1)
	_b("first_aid", Vector2i(93, 16), 1)
	_b("guest_office", Vector2i(93, 19), 1)
	_b("gazebo", Vector2i(93, 23), 1)
	# Garden Row: the gardens and the children's corner east of Main Street.
	_b("fossil_museum", Vector2i(88, 23), 2)
	_b("garden", Vector2i(85, 23), 2)
	_b("flower_garden", Vector2i(81, 23), 2)
	_b("topiary", Vector2i(78, 23), 2)
	_b("playground", Vector2i(74, 23), 2)
	_b("dig_pit", Vector2i(70, 23), 2)
	_b("picnic_area", Vector2i(67, 23), 2)
	_b("restroom", Vector2i(62, 23), 2)
	_b("statue", Vector2i(89, 20))
	_b("picnic_area", Vector2i(85, 20))
	_b("restaurant", Vector2i(81, 20))
	_b("food_stand", Vector2i(78, 20))
	_b("drinks_stand", Vector2i(76, 21))
	_b("cleaning_hut", Vector2i(72, 20))
	_b("shelter", Vector2i(68, 20))
	_b("security_post", Vector2i(63, 20))
	_b("billboard", Vector2i(101, 13))
	# The pond garden.
	_b("gazebo", Vector2i(86, 32))
	_b("picnic_area", Vector2i(72, 32))
	_b("fossil_display", Vector2i(78, 32))
	# West of Main Street: the hotel and its garden.
	_b("resort", Vector2i(102, 23), 2)
	_b("flower_garden", Vector2i(104, 32))
	_b("topiary", Vector2i(108, 32))
	# The staff yard, south of the road: garages, helipad, lodges, buses.
	_garage("ranger_station", Vector2i(104, 11), 0)
	_garage("maintenance", Vector2i(110, 11), 0)
	_b("helipad", Vector2i(116, 11))
	_b("staff_lodge", Vector2i(121, 11))
	_b("staff_lodge", Vector2i(127, 11))
	_b("bus_depot", Vector2i(133, 14))
	# North of the road: research and the rest of the staff.
	_b("fossil_lab", Vector2i(113, 19))
	_b("fossil_lab", Vector2i(116, 19))
	_b("hatchery", Vector2i(119, 19))
	_b("rd_workshop", Vector2i(122, 19))
	_b("landscaping_shed", Vector2i(126, 19))
	_b("staff_lodge", Vector2i(113, 23))
	_b("cleaning_hut", Vector2i(119, 23))
	_b("security_post", Vector2i(122, 23))
	# Between the meadows and the lakes: a second ranger station and
	# workshop, nearer the exhibits up north.
	_garage("ranger_station", Vector2i(64, 76), 0)
	_garage("maintenance", Vector2i(71, 76), 0)
	# Lakeside Plaza, where the footbridge comes down.
	_b("bus_stop", Vector2i(91, 80))
	_b("balloon_field", Vector2i(100, 82))
	_b("viewing_tower", Vector2i(106, 82))
	_b("restaurant", Vector2i(85, 82), 2)
	_b("restroom", Vector2i(82, 82), 2)
	_b("drinks_stand", Vector2i(88, 82), 2)
	_b("souvenir_shop", Vector2i(93, 82))
	_b("food_stand", Vector2i(93, 88))
	_b("picnic_area", Vector2i(89, 88))
	_b("garden", Vector2i(85, 88))
	_b("cleaning_hut", Vector2i(82, 88))
	_b("gazebo", Vector2i(100, 88))
	_b("flower_garden", Vector2i(104, 88))
	_b("security_post", Vector2i(96, 88))
	_b("landscaping_shed", Vector2i(97, 91))
	_b("landscaping_shed", Vector2i(64, 27))
	# The Ridge: a bus stop between the plains and the valley.
	_b("bus_stop", Vector2i(124, 76))
	_b("drinks_stand", Vector2i(130, 76))
	# The dome: its door on the Valley Walk, the dome out among the tyrannosaurs.
	var door := _b("dome_entrance", Vector2i(110, 88))
	var dome := _b("viewing_dome", Vector2i(121, 92))
	if door != null and dome != null:
		door.dome_at = dome.origin
	# Up north: somewhere to eat and rest, and a second ranger station.
	_b("drinks_stand", Vector2i(79, 123))
	_b("restroom", Vector2i(38, 122))
	_b("picnic_area", Vector2i(112, 153))
	_b("drinks_stand", Vector2i(110, 145))
	_b("cleaning_hut", Vector2i(112, 155))
	_b("food_stand", Vector2i(84, 147))
	_b("restroom", Vector2i(88, 147))
	_b("food_stand", Vector2i(44, 79))
	_b("drinks_stand", Vector2i(47, 80))
	_b("restroom", Vector2i(50, 79))
	for c: Vector2i in [Vector2i(81, 135), Vector2i(110, 120), Vector2i(112, 140), Vector2i(58, 123), Vector2i(41, 110), Vector2i(124, 123)]:
		_b("drinks_stand", c)
	_b("landscaping_shed", Vector2i(78, 145))
	# Feeders.
	_b("herbivore_feeder", Vector2i(30, 44))
	_b("herbivore_feeder", Vector2i(50, 66))
	_b("herbivore_feeder", Vector2i(70, 66))
	_b("herbivore_feeder", Vector2i(130, 46))
	_b("herbivore_feeder", Vector2i(26, 150))
	_b("carnivore_feeder", Vector2i(132, 116))
	_b("carnivore_feeder", Vector2i(104, 99))
	_b("carnivore_feeder", Vector2i(44, 86))
	_b("carnivore_feeder", Vector2i(132, 148))
	_b("carnivore_feeder", Vector2i(104, 174))
	_b("carnivore_feeder", Vector2i(22, 116))
	# Viewing platforms along the walks.
	for c: Vector2i in [Vector2i(59, 40), Vector2i(59, 56), Vector2i(59, 70), Vector2i(61, 50), Vector2i(61, 64),
			Vector2i(95, 50), Vector2i(95, 64), Vector2i(98, 46), Vector2i(98, 60), Vector2i(110, 76), Vector2i(118, 76),
			Vector2i(112, 96), Vector2i(112, 110), Vector2i(110, 100), Vector2i(110, 128), Vector2i(86, 95), Vector2i(102, 95),
			Vector2i(79, 90), Vector2i(79, 106), Vector2i(81, 110), Vector2i(81, 132), Vector2i(50, 82), Vector2i(66, 82),
			Vector2i(39, 92), Vector2i(39, 108), Vector2i(41, 100), Vector2i(50, 123), Vector2i(66, 123), Vector2i(50, 121),
			Vector2i(118, 125), Vector2i(130, 125), Vector2i(112, 138), Vector2i(96, 148), Vector2i(90, 150), Vector2i(102, 150)]:
		_b("viewing_platform", c)


## The safari: a ring from the station by Main Street, out through the
## Triceratops plains and back, with a gate wherever it crosses the fence.
func _safari() -> void:
	_b("tour_station", Vector2i(98, 37))
	var ring: Array[Vector2i] = []
	ring.append_array(_line(Vector2i(100, 38), Vector2i(126, 38)))
	ring.append_array(_line(Vector2i(126, 39), Vector2i(126, 69)))
	ring.append_array(_line(Vector2i(125, 69), Vector2i(102, 69)))
	ring.append_array(_line(Vector2i(102, 68), Vector2i(102, 40)))
	ring.append_array(_line(Vector2i(101, 40), Vector2i(100, 39)))
	Game.map.add_tracks(ring)
	Game.map.widen_tracks()


## Trees, giant trees and rocks: cover in every exhibit, the giants in the
## Brachiosaurus forest, shade on Main Street.
func _scenery() -> void:
	for c: Vector3i in [Vector3i(28, 42, 4), Vector3i(48, 70, 3), Vector3i(24, 70, 3), Vector3i(66, 48, 3), Vector3i(90, 50, 3),
			Vector3i(134, 66, 3), Vector3i(104, 46, 2), Vector3i(132, 90, 4), Vector3i(118, 118, 3), Vector3i(106, 140, 3),
			Vector3i(46, 112, 3), Vector3i(70, 90, 2), Vector3i(132, 140, 3), Vector3i(26, 132, 5), Vector3i(60, 140, 5),
			Vector3i(68, 156, 4), Vector3i(88, 172, 4), Vector3i(106, 158, 3), Vector3i(24, 110, 3), Vector3i(32, 86, 3)]:
		_clump(Vector2i(c.x, c.y), c.z, 0.55, c.x)
	for c: Vector2i in [Vector2i(24, 128), Vector2i(30, 138), Vector2i(52, 134), Vector2i(58, 146), Vector2i(66, 130),
			Vector2i(34, 154), Vector2i(48, 156), Vector2i(72, 150), Vector2i(20, 146)]:
		_giant(c)
	for c: Vector3i in [Vector3i(128, 96, 3), Vector3i(120, 104, 2), Vector3i(30, 106, 2), Vector3i(124, 146, 2), Vector3i(100, 166, 3), Vector3i(36, 150, 3)]:
		_rocks(Vector2i(c.x, c.y), c.z, 4, c.y)
	# Shade along Main Street and the pond garden.
	for z in range(9, 26, 3):
		Game.map.add_tree(Vector2i(90, z), false)
		Game.map.add_tree(Vector2i(101, z), false)
	_clump(Vector2i(74, 40), 2, 0.5, 3)
	_clump(Vector2i(90, 41), 2, 0.5, 4)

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


## A building with a garage: the first turn whose doors open onto open ground,
## `prefer` first.
func _garage(type: String, origin: Vector2i, prefer: int) -> Building:
	for k in 4:
		var r := (prefer + k) % 4
		if BuildTool.site_problem(type, origin, r) == "" and Garage.site_ok(type, origin, r):
			return BuildTool.spawn_building(type, origin, r)
	_fails.append("%s at %s: no turn has room for its garage" % [type, origin])
	return null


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
