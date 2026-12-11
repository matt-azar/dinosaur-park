class_name PlotTest
extends Node
## --plottest (with --demo; added by main.gd): the island's story (Plot).
##   Every staff character has a greeting for a second visit and for after
##   the story, and a journal entry. They greet the owner by how well they
##   know him. Rupert's goal: his hotel moved to the sea is noticed, he is
##   grateful once and warm after, and his hotel earns more. His log starts
##   the search: a tooth on empty ground, then Starbuck names Moby and the nights start. A
##   herbivore vanishes (never the last of its kind), fence goes down, the
##   chance grows. After three nights Rupert's log brings the choice. Peace:
##   a fence across the island and a feeder beyond it, kept until something
##   is built beyond the line. Left until morning that begins The Chase:
##   three days, he turns away hurt on the first two and dies on the third
##   (or walks away). All of it is saved.
## Prints PLOTTEST PASS or the checks that failed.

var main: Node
var _frame := 0
var _fails: Array[String] = []
var _made: Array[Building] = []


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok and what not in _fails:
		_fails.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 20:
		return
	_data()
	_memory()
	_rupert()
	_tooth()
	_nights()
	_finale()
	for b in _made:
		Game.buildings.erase(b)
		b.free()
	if _fails.is_empty():
		print("PLOTTEST PASS (%d journal entries)" % Game.plot.journal.size())
	else:
		print("PLOTTEST FAIL: %s" % "; ".join(_fails))
	get_tree().quit()


func _data() -> void:
	var keys := 0
	for id: String in StaffStory.ids():
		var c := StaffStory.character(id)
		for key: String in ["again", "told", "journal"]:
			_check("%s has no %s" % [id, key], String(c.get(key, "")) != "")
			_check("%s: a semicolon in %s" % [id, key], not String(c.get(key, "")).contains(";"))
		if bool(c.get("key", false)):
			keys += 1
	_check("five characters carry the story", keys == 5)
	_check("the stranger is cast into a building", not (StaffStory.roles() as Dictionary).has("stranger") and StaffStory.character(Plot.STRANGER).size() > 0)


func _loose(type: String, persona: String, origin: Vector2i) -> Building:
	var b := Building.new()
	b.type = type
	b.data = Game.BUILDINGS[type]
	b.origin = origin
	b.size = Vector2i(4, 4)
	b.persona = persona
	Game.buildings.append(b)
	_made.append(b)
	return b


func _memory() -> void:
	var id := "winifred"
	Game.stories.erase(id)
	_check("a stranger is not greeted as one", StaffStory.greeting(id) == "hello")
	StaffStory.mark(id, "a")
	_check("she does not remember the owner", StaffStory.greeting(id) == "again")
	_check("a greeting counts as part of the story", StaffStory.progress(id) == Vector2i(1, 6))
	for node: String in StaffStory.tree(id):
		if StaffStory.in_story(StaffStory.tree(id), node) and node != "hello":
			StaffStory.mark(id, node)
	_check("the story is not complete", StaffStory.complete(id))
	_check("she has nothing new to say once it is told", StaffStory.greeting(id) == "told")
	var asks := StaffStory.choices(id, "told")
	_check("a later greeting offers no questions", asks.size() >= 3)
	var before := Game.plot.journal.size()
	Plot.heard(id, "z")
	Plot.heard(id, "z")
	_check("her story is not in the journal once", Game.plot.journal.size() == before + 1 and Game.plot.unread > 0)


## A cell `far` cells or more from any sea, and one beside it.
func _inland() -> Vector2i:
	var map := Game.map
	return Vector2i(map.n / 2, map.n / 2)


func _shore() -> Vector2i:
	var map := Game.map
	for z in range(8, map.n - 8):
		for x in range(8, map.n - 8):
			if map.sea[z * map.n + x] != 0:
				return Vector2i(x, z)
	return ParkMap.NO_CELL


func _rupert() -> void:
	var plot := Game.plot
	for b in Game.buildings:
		if b.persona == "rupert":
			b.persona = StaffStory.NONE
	var hotel := _loose("resort", "rupert", _inland())
	Game.stories.erase("rupert")
	_check("the test's hotel stands by the sea", not plot.rupert_by_sea())
	Plot.heard("rupert", "b1")
	_check("Rupert's wish is not a goal", plot.quests.get("sea", "") == "open")
	_check("the goal is not listed", plot.quest_lines().size() == 1 and not plot.quest_lines()[0][1])
	_check("his hotel earns more before it is moved", Plot.room_bonus(hotel, 1000) == 0)
	var shows: Array = plot.quest_lines()[0][2]
	_check("the goal does not show Rupert's hotel", shows.size() == 1 and (shows[0]["pos"] as Vector3).distance_to(hotel.center()) < 0.1)
	hotel.origin = _shore()
	plot._tick = 0.0
	plot._process(0.1)
	_check("the hotel by the sea is not noticed", plot.quests.get("sea", "") == "done" and Plot.holds("sea_done"))
	_check("his hotel does not earn more", Plot.room_bonus(hotel, 1000) == 100)
	StaffStory.mark("rupert", "b1")
	_check("Rupert does not thank the owner", StaffStory.greeting("rupert") == "g1")
	StaffStory.mark("rupert", "g1")
	_check("Rupert thanks him the same way twice", StaffStory.greeting("rupert") == "g5")


func _tooth() -> void:
	var plot := Game.plot
	var map := Game.map
	Plot.heard("rupert", "a1")
	_check("the log does not start the search", plot.quests.get("noises", "") == "open" and map.in_bounds(plot.tooth))
	if not map.in_bounds(plot.tooth):
		return
	_check("the tooth lies in water, under a tree or on a building", not map.is_water(plot.tooth) and map.building_at(plot.tooth) == null and map.tree[map.idx_v(plot.tooth)] == 0)
	var r := map.region_of(plot.tooth)
	_check("the tooth lies in an exhibit", r < 0 or not map.is_exhibit(r))
	_check("the goal does not say where to look", plot.quest_lines()[1][0].contains(" m to the "))
	_check("the search is shown", (plot.quest_lines()[1][2] as Array).is_empty() and (plot.quest_lines()[0][2] as Array).is_empty())
	var at := map.cell_center(plot.tooth)
	_check("the tooth can be picked up from afar", not plot.near_tooth(at + Vector3(20, 0, 0)) and plot.near_tooth(at + Vector3(1, 0, 1)))
	_check("nights come before the tooth", plot.night_chance() == 0.0)
	plot.find_tooth()
	_check("finding the tooth starts nothing", plot.stage == 1 and Plot.holds("tooth") and plot.quests.get("noises", "") == "done" and plot.quests.has("read") and plot.quests.has("seen") and not plot.quests.has("nights"))
	_check("the tooth is still there", not plot.near_tooth(at))
	var asks := StaffStory.choices("rupert", StaffStory.greeting("rupert"))
	_check("Rupert is not shown the tooth", not asks.is_empty() and String(asks[0]["node"]) == "m1")
	Plot.heard("ansel", "m1")
	_check("Ansel's reading is not noted", plot.quests.get("read", "") == "done")
	StaffStory.mark("silas", "z")
	StaffStory.mark("horatio", "z")
	Plot.heard("horatio", "z")
	_check("the witnesses are not counted", plot.quests.get("seen", "") == "done")
	# Nothing comes in the night until Starbuck has named it.
	_check("the nights begin before Starbuck's warning", plot.night_chance() == 0.0 and not Plot.holds("warned"))
	_check("Silas does not send the owner on", StaffStory.greeting("silas") == "g2")
	Plot.heard("silas", "g2")
	StaffStory.mark("silas", "g2")
	_check("Silas's word opens no goal", plot.quests.get("starbuck", "") == "open" and plot.night_chance() == 0.0)
	var star := StaffStory.at_work("starbuck")
	var shown: Array = plot.quest_targets("starbuck")
	_check("the goal does not lead to Starbuck", (star == null and shown.is_empty()) or (star != null and shown.size() == 1))
	if star == null:
		_check("the goal does not ask for his post", plot._quest_text("starbuck").contains("Build another Ranger Station"))
	var asked := false
	for q in StaffStory.choices("starbuck", "hello"):
		if String(q["node"]) == "m4":
			asked = true
	_check("Starbuck cannot be asked", asked)
	Plot.heard("starbuck", "m4")
	_check("Starbuck's warning starts nothing", Plot.holds("warned") and plot.quests.get("starbuck", "") == "done" and plot.quests.get("nights", "") == "open"
		and plot.night_chance() > 0.0 and plot.journal[-1]["title"] == "Moby")
	_check("Silas still sends the owner on", StaffStory.greeting("silas") != "g2")


func _nights() -> void:
	var plot := Game.plot
	var map := Game.map
	var first := plot.night_chance()
	_check("the first nights are as likely as set", is_equal_approx(first, Plot.CHANCE_FIRST) or is_equal_approx(first, Plot.CHANCE_FIRST * Plot.QUIET))
	var herbs := 0
	var kinds := {}
	for d in Game.dinosaurs:
		if not d.dead and String(d.data.get("diet", "")) == "herbivore":
			herbs += 1
		if not d.dead:
			kinds[d.species] = true
	var took := 0
	while plot.incident("vanish") == "vanish" and took < 50:
		took += 1
	var left := {}
	var herbs_left := 0
	for d in Game.dinosaurs:
		if not d.dead and not d.is_queued_for_deletion():
			left[d.species] = true
			if String(d.data.get("diet", "")) == "herbivore":
				herbs_left += 1
	_check("no herbivore vanished", took >= 1 and herbs_left == herbs - took)
	_check("the last of a species vanished", left.size() == kinds.size())
	_check("three nights do not bring Rupert's log", took < 3 or (plot.stage == 2 and plot.quests.get("log", "") == "open"))
	var loud := plot.night_chance()
	plot.grew = false
	_check("a day with nothing built is not quieter", plot.night_chance() < loud)
	plot.grew = true
	var fences := 0
	for e in map.all_fence_edges():
		if map.edge_hp(e) > 0.0:
			fences += 1
	var what := plot.incident("fence")
	var after := 0
	for e in map.all_fence_edges():
		if map.edge_hp(e) > 0.0:
			after += 1
	_check("no fence went down", what == "fence" and after < fences and after >= fences - 5)
	while plot.incidents < Plot.INCIDENTS_TO_LOG:
		plot.incident("fence")
	_check("the nights do not come more often", plot.night_chance() > first + 0.2 and plot.night_chance() <= Plot.CHANCE_MOST)
	print("PLOT %d vanished, fence %d > %d, chance %.2f > %.2f" % [took, fences, after, first, plot.night_chance()])


func _fence_line(z: int) -> int:
	# A fence along one side of row `z`, from edge to edge of the map.
	var map := Game.map
	var edges: Array[Vector3i] = []
	for x in map.n:
		edges.append(Vector3i(x, z, 0))
	map.add_fences(edges)
	return edges.size()


func _take(b: Building) -> void:
	Game.map.remove_building(b)
	Game.buildings.erase(b)
	b.queue_free()


func _finale() -> void:
	var plot := Game.plot
	var titan := Game.titan
	var map := Game.map
	_check("three nights do not make stage 2", plot.stage == 2 and Plot.holds("arc2"))
	Plot.heard("rupert", "m2")
	_check("Rupert's log is not the evidence only", plot.stage == 2 and plot.quests.get("log", "") == "done" and plot.quests.get("counsel", "") == "open"
		and not plot.quests.has("choice") and Plot.holds("logged"))
	var offered := false
	for q in StaffStory.choices("starbuck", "hello"):
		if String(q["node"]) == "m5":
			offered = true
	_check("Starbuck cannot be told of the log", offered)
	Plot.heard("starbuck", "m5")
	_check("Starbuck does not lay out the choice", plot.stage == 3 and plot.quests.get("counsel", "") == "done" and plot.quests.get("choice", "") == "open"
		and Plot.holds("decide") and not Plot.holds("logged"))
	_check("he comes unasked during the story", not titan.can_come())
	# Peace: the line and the offering.
	plot.decide(true)
	_check("choosing peace gives no goal", plot.quests.get("line", "") == "open" and plot.stage == 3)
	_check("the island is in two before any fence", not bool(plot.line_status()["split"]))
	var z := map.n * 5 / 8
	var laid := _fence_line(z)
	map.ensure_regions()
	var st := plot.line_status()
	_check("a fence across the island (%d sections) does not part it" % laid, bool(st["split"]) and not bool(st["feeder"]))
	var wild := ParkMap.NO_CELL
	for x in range(map.n / 4, map.n * 3 / 4):
		var c := Vector2i(x, z + 12)
		if map.is_walkable(c) and map.is_walkable(c + Vector2i(1, 0)) and map.is_walkable(c + Vector2i(0, 1)) and map.is_walkable(c + Vector2i(1, 1)) and map.building_at(c) == null:
			wild = c
			break
	var feeder := BuildTool.spawn_building("carnivore_feeder", wild, 0)
	map.ensure_regions()
	_check("a feeder beyond the line is no offering", bool(plot.line_status()["feeder"]))
	plot._slow = 1
	plot._tick = 0.0
	plot._process(0.1)
	_check("the line and the feeder do not make peace", plot.stage == 6 and Plot.holds("peace") and plot.quests.get("line", "") == "done" and plot.night_chance() == 0.0)
	# Saved at peace.
	var kept: Dictionary = JSON.parse_string(JSON.stringify(plot.to_dict()))
	var copy := Plot.new()
	copy.from_dict(kept)
	_check("the story is not saved", copy.stage == 6 and copy.incidents == plot.incidents and copy.journal.size() == plot.journal.size()
		and copy.quests.keys() == plot.quests.keys() and copy.flags.has("sea_done") and copy.flags.has("tooth"))
	copy.free()
	# A park saved before the story (the showcase park) starts it from nothing.
	var blank := Plot.new()
	blank.from_dict({})
	_check("a save with no story has story progress", blank.stage == 0 and blank.quests.is_empty() and blank.flags.is_empty()
		and blank.journal.is_empty() and blank.incidents == 0 and blank.tooth == ParkMap.NO_CELL)
	blank.free()
	# Building beyond the line is a breach, put right in time it is forgiven.
	var hut := BuildTool.spawn_building("restroom", wild + Vector2i(6, 0), 0)
	map.ensure_regions()
	plot._watch_line()
	_check("the tool does not warn beyond the line", Plot.warn_beyond([plot.wild]) != "" and Plot.warn_beyond([plot.wild], true) == ""
		and Plot.warn_beyond([Vector2i(wild.x, z - 6)]) == "")
	_check("the offering is not known", Plot.is_offering(feeder))
	_check("building beyond the line is not noticed", plot.flags.has("breach") and plot.quests.get("line", "") == "open")
	_check("the breach does not name the building", String(Game.notices[-1]["text"]).contains(hut.display_name() + " stands beyond the line"))
	_take(hut)
	map.ensure_regions()
	plot._watch_line()
	_check("a breach put right is not forgiven", not plot.flags.has("breach") and plot.stage == 6)
	# Only the owner's own doing counts: a section a storm took is no breach.
	var gap := ParkMap.NO_EDGE
	for x in range(map.n / 4, map.n * 3 / 4):
		if map.is_walkable(Vector2i(x, z)) and map.is_walkable(Vector2i(x, z - 1)):
			gap = Vector3i(x, z, 0)
			break
	_check("the line is not known", Plot.is_line(gap) and not Plot.is_line(Vector3i(gap.x, z + 5, 0)))
	map.remove_fence(gap, true)
	map.ensure_regions()
	plot._watch_line()
	_check("storm damage to the line is held against the owner", not plot.flags.has("breach") and plot.flags.has("line_down") and plot.stage == 6)
	map.repair_fence(gap)
	map.ensure_regions()
	plot._watch_line()
	_check("the mended line is not seen", not plot.flags.has("line_down") and not plot.flags.has("breach"))
	map.remove_fence(gap)
	map.ensure_regions()
	plot._watch_line()
	_check("opening the line is not a breach", plot.flags.has("breach") and String(Game.notices[-1]["text"]).begins_with("You opened the fence line."))
	map.add_fences([gap])
	map.ensure_regions()
	plot._watch_line()
	_check("the line closed again is not forgiven", not plot.flags.has("breach"))
	feeder.feeder_on = false
	plot._watch_line()
	_check("taking the offering away is not a breach", plot.flags.has("breach") and String(Game.notices[-1]["text"]).begins_with("You switched off the feeder"))
	# Left until morning: The Chase, three days.
	plot._on_day(Game.day)
	_check("the breach does not begin The Chase", plot.stage == 4 and plot.chase_day == 1 and titan.active() and titan.chase == 1 and Plot.holds("hunt"))
	_check("the first day has the wrong title", plot.chase_title() == "The Chase\u2014First Day" and plot.journal[-1]["title"] == plot.chase_title())
	titan.take_damage(1.0e9)
	_check("he does not turn away hurt on the first day", titan.mode == Titan.Mode.LEAVING and is_equal_approx(titan.health, Titan.MAX_HEALTH * 2.0 / 3.0))
	titan._vanish()
	_check("his wounds are not kept", is_equal_approx(plot.moby_health, Titan.MAX_HEALTH * 2.0 / 3.0) and plot.stage == 4)
	_check("a broken peace still offers a way back", plot.flags.has("final") and plot.flags.has("rachel") and plot.flags.has("gave_up") and not plot.quests.has("rachel"))
	_check("Starbuck is glad of the hunt", StaffStory.greeting("starbuck") == "g1")
	plot._on_day(Game.day)
	_check("the second day does not come", plot.chase_day == 2 and titan.active() and is_equal_approx(titan.health, Titan.MAX_HEALTH * 2.0 / 3.0))
	titan.take_damage(1.0e9)
	titan._vanish()
	_check("the second day does not leave him a third", is_equal_approx(plot.moby_health, Titan.MAX_HEALTH / 3.0))
	plot._on_day(Game.day)
	_check("the third day does not come", plot.chase_day == 3 and titan.chase == 3 and plot.chase_title() == "The Chase\u2014Third Day")
	# Brought to nothing he does not die: he tears the headquarters down and runs.
	var hq: Building = null
	for b in Game.buildings:
		if b.type == "park_hq":
			hq = b
	if hq == null:
		hq = BuildTool.spawn_building("park_hq", main.LANDING + Vector2i(20, 6), 0)
	var money := Game.money
	_check("the gun kills him on the third day", not titan.take_damage(1.0e9) and titan.mode == Titan.Mode.LAST and titan.health == 0.0 and titan.active())
	_check("the story ends before he has gone", plot.stage == 4 and plot.flags.has("beaten"))
	titan.position = hq.center()
	titan._wreck(hq)
	var left := false
	for b in Game.buildings:
		left = left or b.type == "park_hq"
	_check("the headquarters still stands", not left and titan.mode == Titan.Mode.LEAVING and plot.journal[-1]["title"] == "The headquarters")
	titan.take_damage(1.0e9)
	titan._vanish()
	_check("his going does not end the story", plot.over() and Plot.holds("beaten") and plot.quests.get("chase", "") == "done" and Game.money == money and plot.journal[-1]["title"] in ["Into the trees", "The search"])
	_check("the nights go on after he has gone", plot.night_chance() == 0.0)
	_check("Rupert has nothing to say about it", StaffStory.greeting("rupert") == "g3")
	_check("he comes again afterward", not titan.can_come())
	# The other ending: he walks away on the third day.
	var other := Plot.new()
	other.stage = 4
	other.chase_day = 3
	Game.plot = other
	other.moby_left()
	_check("walking away on the third day does not end it", other.over() and other.flags.has("escaped") and not Plot.holds("beaten"))
	_check("the search that was given up is not written", not other.flags.has("rachel_left"))
	other.free()
	# The hunt chosen outright: after the first day Rachel's son is lost, and
	# the owner may turn back once.
	other = Plot.new()
	Game.plot = other
	other.stage = 4
	other.chase_day = 1
	other.moby_health = Titan.MAX_HEALTH
	other.quests["chase"] = "open"
	titan.health = Titan.MAX_HEALTH * 2.0 / 3.0
	other.moby_left()
	_check("the park stays open with the boy missing", Game.closed and other.shut())
	Game.set_closed(false)
	_check("the player can open the park during the search", Game.closed)
	_check("the lost boy does not stop The Chase", other.stage == 7 and other.quests.get("rachel", "") == "open" and Plot.holds("lost") and other.journal[-1]["title"] == "Rachel")
	other._on_day(Game.day)
	_check("he comes while the owner decides", other.chase_day == 1 and not titan.active())
	var m3 := false
	for row: Dictionary in StaffStory.choices("starbuck", "hello"):
		m3 = m3 or String(row.get("node", "")) == "m3"
	_check("Starbuck does not speak for the boy", m3)
	other.decide(true)
	_check("turning back does not ask for the line", other.stage == 3 and other.flags.has("turned") and other.quests.get("line", "") == "open" and other.quests.get("rachel", "") == "done")
	feeder.feeder_on = true
	map.ensure_regions()
	other._slow = 1
	other._tick = 0.0
	other._process(0.1)
	_check("the park stays closed after peace", not Game.closed and not other.shut())
	_check("the line after turning back is no peace", other.stage == 6 and Plot.holds("search") and other.quests.get("chase", "") == "done" and not other.flags.has("gave_up"))
	_check("Starbuck says the boy is found, or lost", StaffStory.greeting("starbuck") in ["g2", "g3"])
	# Turned back and then hunting after all: the search is given up, the second day comes.
	other.stage = 3
	other.quests["chase"] = "open"
	other.decide(false)
	_check("going on after turning back", other.stage == 4 and other.chase_day == 1 and other.flags.has("gave_up") and is_equal_approx(other.moby_health, Titan.MAX_HEALTH * 2.0 / 3.0))
	other.chase_day = 3
	other.moby_left()
	_check("the hunt's cost is not written", other.flags.has("rachel_left") and other.journal[-1]["title"] == "The search")
	other.free()
	# The stranger at the gate, early on.
	other = Plot.new()
	main.add_child(other)
	Game.plot = other
	var day := Game.day
	Game.day = maxi(day, Plot.STRANGER_DAY)
	other._show_stranger()
	_check("no stranger at the gate", other.stranger() != null and other.near_stranger(other.stranger().position) and other.stranger_name() != "Elijah")
	if other.stranger() != null:
		_check("the stranger stands on the path", map.path[map.idx_v(map.world_to_cell(other.stranger().position))] == 0)
	Plot.heard(Plot.STRANGER, "z")
	_check("the stranger's warning leads nowhere", other.stranger_name() == "Elijah" and other.quests.has("noises") and other.journal[-1]["title"] != "")
	other.stage = 2
	other._show_stranger()
	other._on_day(Game.day)
	_check("the stranger stays once the nights are logged", other.stranger() == null and other.flags.has("stranger_gone"))
	Game.day = day
	Game.plot = plot
	other.queue_free()
	_take(feeder)


var _gone: Array[Building] = []
