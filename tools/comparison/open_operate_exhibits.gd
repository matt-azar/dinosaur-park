# Open the park and change a single enclosure one condition at a time.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	Game.terrain.set_rect_height(Vector2i(30,29), Vector2i(60,40), 2.0)
	for z in range(29,69):
		for x in range(30,90):
			map.tree[map.idx(x,z)] = 0
	map._sight_cache.clear()
	map.touch()
	check.call("bare", BuildTool.opening_problem().contains("Headquarters"))
	BuildTool.spawn_building("park_hq", Vector2i(34,31))
	check.call("hq", BuildTool.opening_problem().contains("enclosure"))
	for z in [42,60]:
		map.add_fences(map.fence_line_edges(Vector2i(42,z), Vector2i(78,z)))
	for x in [42,78]:
		map.add_fences(map.fence_line_edges(Vector2i(x,42), Vector2i(x,60)))
	var animal := BuildTool.spawn_dino("edmontosaurus", Vector2i(50,35))
	animal.loose = true
	check.call("loose", BuildTool.opening_problem().contains("enclosure"))
	animal.home_cell = Vector2i(50,48)
	animal.place_at(animal.home_cell)
	animal.loose = false
	animal.comfort = 0.8
	check.call("enclosed", BuildTool.opening_problem() == "")
	var snapshot := func(stage: String) -> Exhibit:
		Exhibit.clear()
		var card := Exhibit.of_dino(animal)
		var demand := ParkSim.report()
		print("EXHIBIT ", stage, " ", [card.on_display,card.front,card.viewing,card.welfare,card.visibility,card.showing,card.access,card.mark,card.weakest(),card.draw(),demand["attraction"],demand["species"]])
		return card
	var hold: Exhibit = snapshot.call("hold")
	check.call("holding", not hold.on_display and hold.draw() == 0.0)
	var path: Array[Vector2i] = []
	for x in range(48,53):
		path.append(Vector2i(x,40))
	map.add_paths(path)
	var short: Exhibit = snapshot.call("short")
	check.call("short", short.front == 5 and short.on_display)
	path.clear()
	for x in range(42,78):
		if x < 48 or x > 52:
			path.append(Vector2i(x,40))
	map.add_paths(path)
	var long: Exhibit = snapshot.call("long")
	check.call("path", long.front > short.front and long.mark > short.mark)
	var cover := func(kind: int) -> void:
		for z in [43,44]:
			for x in range(42,78):
				map.tree[map.idx(x,z)] = kind
		map._sight_cache.clear()
		map.touch()
	cover.call(1)
	var screen: Exhibit = snapshot.call("screen")
	check.call("cover", screen.visibility < long.visibility)
	BuildTool.spawn_building("viewing_tower", Vector2i(47,37))
	var tower: Exhibit = snapshot.call("tower")
	check.call("tower", tower.viewing == 1 and tower.on_display)
	cover.call(0)
	animal.watch_raw = 100.0
	animal.watch_clear = 10.0
	animal.watch_show = 10.0
	var obstructed: Exhibit = snapshot.call("watched")
	var visitor := Visitor.new()
	visitor.setup(Vector2i(50,40), Game.next_visitor_number(), "Adult")
	Game.entities.add_child(visitor)
	Game.visitors.append(visitor)
	visitor.position = map.cell_center(Vector2i(50,40))
	for i in 40:
		visitor._think(0.5)
	var eased := Exhibit.new()
	eased.region = obstructed.region
	eased._measure(obstructed)
	var fresh: Exhibit = snapshot.call("fresh")
	print("EXHIBIT watchers ", [visitor.favorite_species(), animal.watch_raw, animal.watch_clear, eased.visibility, eased.mark])
	check.call("watch", visitor.favorite_species() == animal.species and fresh.visibility > obstructed.visibility)
	check.call("ease", is_equal_approx(eased.mark, lerpf(obstructed.mark, fresh.mark, 0.35)))
	animal.watch_raw = 0.0
	animal.watch_clear = 0.0
	animal.watch_show = 0.0
	var single := animal._compute_comfort()
	var mate := BuildTool.spawn_dino(animal.species, Vector2i(68,48))
	var together := animal._compute_comfort()
	var comfort := func(value: float) -> int:
		animal.comfort = value
		mate.comfort = value
		var out: Array[Dictionary] = []
		Game.paleo._welfare(out,{})
		for tip in out:
			check.call("priority", tip["prio"] == 1 and tip["score"] == 3.0)
		return out.size()
	check.call("threshold", comfort.call(0.35) == 0 and comfort.call(0.25) == 1)
	var divider := map.fence_line_edges(Vector2i(60,42), Vector2i(60,60))
	map.add_fences(divider)
	var separated := animal._compute_comfort()
	mate.place_at(Vector2i(55,48))
	var moved := animal._compute_comfort()
	check.call("move", is_equal_approx(single,separated) and is_equal_approx(together,moved))
	mate.place_at(Vector2i(68,48))
	for edge in divider:
		map.remove_fence(edge)
	var herd: Array[Dinosaur] = [animal,mate]
	for cell in [Vector2i(47,48),Vector2i(53,48),Vector2i(48,51),Vector2i(52,52),Vector2i(67,48),Vector2i(73,48),Vector2i(69,51),Vector2i(72,52)]:
		herd.append(BuildTool.spawn_dino(animal.species, cell))
	for d in herd:
		d.comfort = 0.8
	print("EXHIBIT company ", [single,together,separated,moved,ParkSim.group_most(animal)])
	check.call("company", together > single)
	snapshot.call("crowd")
	var crowded: float = ParkSim.report()["attraction"]
	map.add_fences(map.fence_line_edges(Vector2i(60,42),Vector2i(60,60)))
	snapshot.call("split")
	var split: float = ParkSim.report()["attraction"]
	check.call("extra", split > crowded)
	var other := BuildTool.spawn_dino("stegosaurus", Vector2i(56,49))
	other.comfort = 0.8
	snapshot.call("adult")
	var adult: float = ParkSim.report()["attraction"]
	other.growth = 0.1
	snapshot.call("hatchling")
	var young: float = ParkSim.report()["attraction"]
	other.growth = 1.0
	other.sick = true
	snapshot.call("sick")
	check.call("crowd draw", is_equal_approx(crowded,9.9366875) and is_equal_approx(split,10.2))
	check.call("adult draw", is_equal_approx(adult,13.7928125))
	check.call("hatchling draw", is_equal_approx(young,13.0890125))
	check.call("sick draw", is_equal_approx(ParkSim.report()["attraction"],12.8153125))
	check.call("marks", is_equal_approx(short.mark,6.9) and is_equal_approx(long.mark,7.8) and is_equal_approx(screen.mark,6.07755913) and is_equal_approx(tower.mark,6.47755913))
	check.call("follow", is_equal_approx(fresh.mark,5.59204545) and is_equal_approx(eased.mark,5.37267045))
	print("EXHIBIT ROUTE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
