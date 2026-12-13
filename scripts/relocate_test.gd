class_name RelocateTest
extends Node
## --demo --relocatetest (added by main.gd): moving buildings (BuildTool.move_building).
##   The price is a share of the building's own, with a least. The tool refuses
##   a place off the path, the same place and an entrance, and charges once.
##   The building is the same one afterward: its books, who works there, what
##   they have told the owner. A guest inside comes out served, one on his way
##   and one in a queue walk to the new place, a booked room is kept. A dome
##   takes its entrance's tunnel along and may not leave its reach. A garden
##   keeps its care and a Grand Garden its footpaths. An idle jeep drives to
##   its station's new place. Game.building_moved is emitted. All of it is
##   the same after saving. Buildings face their path or road (Matt,
##   2026-12-13): refused with their backs to it, turned to face it by the
##   build and move tools, round ones on any side; one already standing
##   with its back to the path (an old save) still serves and says so.
## Prints RELOCATETEST PASS or the checks that failed.

var main: Node
var _fails: Array[String] = []
var _frame := 0
var _stand: Building
var _inside: Visitor
var _coming: Visitor
var _served := 0
var _jeep: Vehicle
var _heard: Array = []
var _stage := 0
var _out := false


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok and what not in _fails:
		_fails.append(what)


func _guest(c: Vector2i) -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	g.cash = 2000
	g.hunger = 0.6
	g.max_time = 1.0e9
	return g


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 20:
		_setup()
		_stage = 1
	elif _stage == 1 and _frame > 22:
		# The guest who was inside has been served, the other has come to the new place.
		if not is_instance_valid(_inside) or (_inside.state != Visitor.S.USE and not _inside.hidden):
			_out = true
		var out := _out
		var there := _stand.customers >= _served + 2
		if (out and there and _jeep_home()) or _frame > 4000:
			_check("the guest inside came out", out)
			_check("both guests were served (%d of 2)" % (_stand.customers - _served), there)
			_check("the idle jeep drove to the station's new place", _jeep_home())
			_stage = 2
			if _fails.is_empty():
				print("RELOCATETEST PASS")
			else:
				print("RELOCATETEST FAIL: %s" % "; ".join(_fails))
			get_tree().quit(0 if _fails.is_empty() else 1)


func _jeep_home() -> bool:
	if _jeep == null:
		return true
	var at := Game.map.cell_center(_jeep._park_cell())
	return Vector2(at.x - _jeep.position.x, at.z - _jeep.position.z).length() < 8.0


func _setup() -> void:
	var map := Game.map
	var c := SceneryTest.clearing(56)
	_check("found open ground", c != ParkMap.NO_CELL)
	if c == ParkMap.NO_CELL:
		return
	Game.money = 500000
	Game.building_moved.connect(func(b: Building, from: Vector2i, from_rot: int) -> void: _heard.append([b, from, from_rot]))
	# A path along x with room on both sides.
	var line: Array[Vector2i] = []
	for x in range(c.x - 24, c.x + 25):
		line.append(Vector2i(x, c.y))
	map.add_paths(line)

	# --- The price. (The stand stands with its back to the path, as in a
	# park saved before buildings had to face it: it works all the same.)
	_stand = BuildTool.spawn_building("food_stand", Vector2i(c.x - 20, c.y + 1))
	var resort := BuildTool.spawn_building("resort", Vector2i(c.x - 4, c.y + 1))
	var hq_like := BuildTool.spawn_building("drinks_stand", Vector2i(c.x - 16, c.y + 1))
	_check("a food stand moves for a quarter of its price", BuildTool.move_cost(_stand) == 600 or BuildTool.move_cost(_stand) == 650)
	_check("the hotel for a quarter of its price", BuildTool.move_cost(resort) == 22500)
	_check("nothing moves for less than the least", BuildTool.move_cost(hq_like) >= Game.BUILDING_MOVE_LEAST)
	var gate := BuildTool.entrance_building(0)
	_check("an entrance has its own tool", gate != null and BuildTool.move_problem(gate) != "")

	# --- Where it may go.
	_check("not off the path", BuildTool.move_site_problem(_stand, Vector2i(c.x - 20, c.y + 8), 0) != "")
	_check("not where it stands", BuildTool.move_site_problem(_stand, _stand.origin, _stand.rot) != "")
	_check("not onto another building", BuildTool.move_site_problem(_stand, resort.origin, 0) != "")
	_check("turned on the spot to face the path", BuildTool.move_site_problem(_stand, _stand.origin, 2) == "")
	_check("not turned on the spot to face along it", BuildTool.move_site_problem(_stand, _stand.origin, 1).contains("must face the path"))
	_check("one cell along, over its own ground", BuildTool.move_site_problem(_stand, _stand.origin + Vector2i(1, 0), 2) == "")
	_check("across the path", BuildTool.move_site_problem(_stand, Vector2i(c.x + 14, c.y - 2), 0) == "")
	_facing(c)

	# --- Never over a fence (Matt, 2026-12-13), built or moved; beside one is fine.
	var fenced_at := Vector2i(c.x + 3, c.y - 3)
	_check("a tower fits by the path", BuildTool.site_problem("viewing_tower", fenced_at, 0) == "")
	var through: Array[Vector3i] = []
	for z in range(fenced_at.y, fenced_at.y + 3):
		through.append(Vector3i(fenced_at.x + 1, z, 1))
	map.add_fences(through)
	_check("no tower over a fence", BuildTool.site_problem("viewing_tower", fenced_at, 0).contains("fence"))
	_check("no tower over a fence, turned", BuildTool.site_problem("viewing_tower", fenced_at, 1).contains("fence"))
	_check("no stand moved over a fence", BuildTool.move_site_problem(_stand, Vector2i(fenced_at.x, c.y - 2), 0) != "")
	_check("a tower beside the fence", BuildTool.site_problem("viewing_tower", fenced_at + Vector2i(1, 0), 0) == "")
	for e in through:
		map.remove_fence(e)
	map.add_fences([Vector3i(fenced_at.x + 1, fenced_at.y + 1, 0)] as Array[Vector3i])
	_check("not over one fence section either", BuildTool.site_problem("viewing_tower", fenced_at, 0).contains("fence"))
	map.remove_fence(Vector3i(fenced_at.x + 1, fenced_at.y + 1, 0))
	_check("the place is clear again", BuildTool.site_problem("viewing_tower", fenced_at, 0) == "")

	# --- Its state, and the people.
	StaffStory.of(_stand)
	var who := _stand.persona
	_check("the stand has a character", who != "" and who != StaffStory.NONE)
	Game.stories[who] = ["hello", "a"]
	var face := Interior.cast(_stand)
	_stand.customers = 7
	_stand.revenue = 1234
	_stand.days = [[100, 5, 1, 300]]
	_stand.set_broken(false)
	var index := Game.buildings.find(_stand)
	var door := map.access_cells(_stand, "visitor")[0]
	_inside = _guest(door)
	_inside._goal_building = _stand
	_inside._arrive()
	_check("a guest is inside", _inside.state == Visitor.S.USE)
	_coming = _guest(Vector2i(c.x - 10, c.y))
	_coming.hunger = 0.2
	_check("a guest is on his way", _coming._go_to(_stand))
	_coming.plan = "hunger"
	_served = _stand.customers

	# --- The move itself, through the tool.
	var tool: BuildTool = main.build_tool
	var money := Game.money
	var price := BuildTool.move_cost(_stand)
	var from := _stand.origin
	tool.start_relocate(_stand)
	_check("the tool picks it up", tool.tool == "relocate" and tool.moving == _stand)
	tool.rot = 1   # along the path: the tool turns it to face the path
	tool._hover_valid = true
	tool._hover_cell = Vector2i(c.x + 14, c.y - 2)
	tool._on_press(false)
	var to := _stand.origin
	_check("it stands at the new place, turned to face the path", to != from and map.building_at(to) == _stand and map.building_at(from) == null and _stand.rot == 0)
	_check("and no longer faces away", not BuildTool.faces_away(_stand))
	_check("charged once (%d)" % (money - Game.money), money - Game.money == price)
	_check("the tool is put down", tool.tool == "select")
	_check("the hook was called", _heard.size() == 1 and _heard[0][0] == _stand and _heard[0][1] == from and _heard[0][2] == 0)
	_check("it is the same building", Game.buildings.find(_stand) == index and _stand.revenue == 1234 and _stand.days.size() == 1)
	_check("the same character works there", _stand.persona == who and StaffStory.of(_stand).get("id", "") == who)
	_check("with the same face", Interior.cast(_stand).first_name == face.first_name and Interior.cast(_stand).variant == face.variant and Interior.cast(_stand, 1).first_name == _cast_at(_stand, from, 1))
	_check("what he told the owner is kept", (Game.stories[who] as Array) == ["hello", "a"])
	_check("the guest on his way walks to the new place", _coming._goal_building == _stand and _coming.state == Visitor.S.WALK and not _coming._route.is_empty()
		and map.access_cells(_stand, "visitor").has(map.world_to_cell(_coming._route[_coming._route.size() - 1])))
	_check("it faces the path still", not map.access_cells(_stand, "visitor").is_empty())

	# --- Saving.
	var saved := _stand.to_dict()
	_check("where it was first built is saved", saved.get("founded", []) == [from.x, from.y] and int(saved["x"]) == to.x)
	var copy := Building.new()
	copy.type = _stand.type
	copy.data = _stand.data
	copy.origin = to
	copy.load_dict(saved)
	_check("after loading the same people work there", copy.persona == who and Interior.cast(copy).first_name == face.first_name and Interior.cast(copy, 1).first_name == Interior.cast(_stand, 1).first_name)
	copy.free()
	# A second move keeps the first place.
	BuildTool.move_building(_stand, to + Vector2i(1, 0))
	_check("a second move changes nobody", _stand.founded == from and Interior.cast(_stand).first_name == face.first_name and _stand.rot == 0)

	# --- A queue and a booked room.
	var station := BuildTool.spawn_building("tour_station", Vector2i(c.x + 6, c.y + 1))
	var waiting := _guest(map.access_cells(station, "visitor")[0])
	waiting._goal_building = station
	waiting.state = Visitor.S.QUEUE
	waiting._wait = 80.0
	station.queue.append(waiting)
	var sleeper := _guest(Vector2i(c.x, c.y))
	sleeper.room = resort
	sleeper.staying = true
	resort.occupants.append(sleeper)
	BuildTool.move_building(station, Vector2i(c.x + 6, c.y - 2), 2)
	_check("the queue is let go", station.queue.is_empty() and waiting.state != Visitor.S.QUEUE)
	_check("and walks to the new place", waiting._goal_building == station or waiting._goal_building == null)
	BuildTool.move_building(resort, resort.origin + Vector2i(0, 3 - 3) + Vector2i(-2, 0))
	_check("a booked room is kept", resort.occupants.has(sleeper) and sleeper.room == resort)

	# --- A dome and its entrance.
	var hut := BuildTool.spawn_building("dome_entrance", Vector2i(c.x + 20, c.y + 1))
	var dome := BuildTool.spawn_building("viewing_dome", Vector2i(c.x + 18, c.y + 10))
	hut.dome_at = dome.origin
	_check("the dome has its tunnel", Tunnel.of(hut) != null)
	_check("a dome may not leave its entrance's reach", BuildTool.move_site_problem(dome, dome.origin + Vector2i(-40, 0), 0) != "" )
	var hint := BuildTool.move_site_problem(dome, dome.origin + Vector2i(-3, 4), 1)
	_check("it may move within it (%s)" % hint, hint == "")
	BuildTool.move_building(dome, dome.origin + Vector2i(-3, 4), 1)
	var tunnel := Tunnel.of(hut)
	_check("the entrance still leads to it", hut.dome_at == dome.origin and hut.linked_dome() == dome)
	_check("the tunnel is dug to the new place", tunnel != null and tunnel.dome == dome and tunnel.way != null
		and tunnel.way.at(tunnel.way.length).distance_to(dome.center()) < 12.0)
	_check("the deck is where the dome is", Deck.of(dome) != null and Deck.of(dome).xf.origin.distance_to(dome.center()) < 0.1)

	# --- Gardens.
	var grounds := Game.staff.grounds
	var garden := BuildTool.spawn_building("garden", Vector2i(c.x - 12, c.y - 2))
	grounds.tended_at[garden.origin] = grounds.now() - Grounds.CARE_DAYS * 0.5
	var care := grounds.care(garden)
	BuildTool.move_building(garden, Vector2i(c.x - 8, c.y - 2))
	_check("a garden is as well kept as it was (%.2f, %.2f)" % [care, grounds.care(garden)], absf(grounds.care(garden) - care) < 0.01)
	var grand := BuildTool.spawn_building("grand_garden", Vector2i(c.x - 22, c.y - 22))
	var walks := grand.walk_cells()
	var slide := BuildTool.move_site_problem(grand, grand.origin + Vector2i(3, 0), 0)
	_check("a Grand Garden slides over its own footpaths (%s)" % slide, slide == "")
	BuildTool.move_building(grand, grand.origin + Vector2i(12, 0))
	var left := 0
	for w in walks:
		if map.path[map.idx_v(w)] == 1 and not grand.walk_cells().has(w):
			left += 1
	var laid := 0
	for w in grand.walk_cells():
		laid += 1 if map.path[map.idx_v(w)] == 1 else 0
	_check("its footpaths go with it (%d left behind, %d of %d laid)" % [left, laid, grand.walk_cells().size()], left == 0 and laid == grand.walk_cells().size())

	# --- A balloon in the air stays.
	var field := BuildTool.spawn_building("balloon_field", Vector2i(c.x + 22, c.y - 6))
	var balloon := field.get_node("Balloon") as Balloon
	balloon.phase = "up"
	_check("no move while the balloon is up", BuildTool.move_problem(field) != "")
	balloon.phase = "ground"
	_check("on the ground it may go", BuildTool.move_problem(field) == "")

	# --- An idle jeep follows its station.
	for v in Game.staff.vehicles:
		if v.kind == "ranger" and not v.has_job() and v._parked:
			_jeep = v
			break
	if _jeep != null:
		var home := _jeep.home
		var spot := ParkMap.NO_CELL
		for dz in range(-12, 13):
			for dx in range(-12, 13):
				var o := home.origin + Vector2i(dx, dz)
				if absi(dx) + absi(dz) >= 6 and BuildTool.move_site_problem(home, o, home.rot) == "" and map.region_of(o) == map.region_of(map.world_to_cell(_jeep.position)):
					spot = o
					break
			if spot != ParkMap.NO_CELL:
				break
		if spot == ParkMap.NO_CELL:
			_jeep = null
		else:
			BuildTool.move_building(home, spot)
			_check("the jeep sets off", not _jeep._parked)
	print("RELOCATE jeep %s" % ("followed" if _jeep != null else "not tried: no idle jeep or no room"))


## Buildings face the path or road they need (Matt, 2026-12-13). The path
## runs along x at c.y, the old stand stands south of it with its back to it.
func _facing(c: Vector2i) -> void:
	var map := Game.map
	_check("the old stand faces away and says so", BuildTool.faces_away(_stand))
	var south := Vector2i(c.x - 10, c.y + 1)
	var back := BuildTool.site_problem("food_stand", south, 0)
	_check("no stand with its back to the path (%s)" % back, back.contains("must face the path"))
	_check("nor its side", BuildTool.site_problem("food_stand", south, 1).contains("must face the path") and BuildTool.site_problem("food_stand", south, 3).contains("must face the path"))
	_check("a stand facing the path", BuildTool.site_problem("food_stand", south, 2) == "")
	_check("and north of it, facing it", BuildTool.site_problem("food_stand", Vector2i(c.x - 10, c.y - 2), 0) == "")
	var far := BuildTool.site_problem("food_stand", Vector2i(c.x - 10, c.y + 6), 2)
	_check("none away from a path (%s)" % far, far.contains("next to a path"))
	_check("a restaurant turns to face it", BuildTool.fit_turn("restaurant", Vector2i(c.x - 10, c.y + 1), 1) == 2)
	_check("round ones face any way", BuildTool.site_problem("gazebo", south, 0) == "" and BuildTool.site_problem("picnic_area", south, 1) == "" and BuildTool.site_problem("viewing_tower", south, 0) == "")
	_check("which ones face", BuildTool.faces("restroom") == "path" and BuildTool.faces("gazebo") == "" and BuildTool.faces("grand_garden") == ""
		and BuildTool.faces("bus_stop") == "road" and BuildTool.faces("bus_depot") == "road" and BuildTool.faces("park_hq") == "" and BuildTool.faces("ranger_station") == "")
	# The build tool turns what it holds to face the path, and R can't turn it away.
	var tool: BuildTool = main.build_tool
	tool.set_tool("building", "food_stand")
	tool.rot = 0
	tool._hover_valid = true
	tool._hover_cell = south
	tool._refresh_preview()
	var turned := tool.rot
	tool.rot = (tool.rot + 1) % 4
	tool._refresh_preview()
	_check("the build tool turns it to face the path (%d, then %d)" % [turned, tool.rot], turned == 2 and tool.rot == 2)
	tool._hover_cell = Vector2i(c.x - 10, c.y + 6)
	tool.rot = 1
	tool._refresh_preview()
	_check("away from paths it stays as turned", tool.rot == 1)
	tool.set_tool("select")
	# A Bus Stop faces its road, with the path behind it.
	var road: Array[Vector2i] = []
	for x in range(c.x + 10, c.x + 14):
		road.append(Vector2i(x, c.y + 2))
	map.add_roads(road)
	var stop := Vector2i(c.x + 10, c.y + 1)
	_check("a bus stop facing the road", BuildTool.site_problem("bus_stop", stop, 0) == "")
	_check("not with its back to the road", BuildTool.site_problem("bus_stop", stop, 2).contains("must face the road"))
	_check("a depot needs a road", BuildTool.site_problem("bus_depot", Vector2i(c.x + 10, c.y + 8), 0).contains("next to a road"))
	for r in road:
		map.remove_road(r)


## The name the cast would give slot `slot` of a building of `b`'s type first built at `at`.
func _cast_at(b: Building, at: Vector2i, slot: int) -> String:
	var copy := Building.new()
	copy.type = b.type
	copy.data = b.data
	copy.origin = at
	var name_there: String = Interior.cast(copy, slot).first_name
	copy.free()
	return name_there
