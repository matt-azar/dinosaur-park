# The same 36-second itinerary as the controlled Zig guest journey.
# Freeze travel and queue choice so the group arrives together at each stop.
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
	for z in [42,60]:
		map.add_fences(map.fence_line_edges(Vector2i(42,z), Vector2i(78,z)))
	for x in [42,78]:
		map.add_fences(map.fence_line_edges(Vector2i(x,42), Vector2i(x,60)))
	var path: Array[Vector2i] = []
	for x in range(42,78):
		path.append(Vector2i(x,40))
	map.add_paths(path)
	var cafe := BuildTool.spawn_building("restaurant", Vector2i(45,38))
	var museum := BuildTool.spawn_building("fossil_museum", Vector2i(53,37))
	var animal := BuildTool.spawn_dino("edmontosaurus", Vector2i(50,48))
	animal.comfort = 0.8
	animal.loose = false
	Exhibit.clear()
	check.call("on display", Exhibit.of_dino(animal).on_display)
	Game.entrance_fee = 300
	Visitor.rng.seed = 12345
	var group := ParkSim.spawn_party({"kind":"family","ages":["Adult","Adult","Child"]})
	var lead := group.leader
	var guests := group.members.duplicate()
	lead.cash = 2109
	lead.budget = 2109
	var report := func(tick: int, stage: String) -> void:
		var result: Array = []
		for v: Visitor in guests:
			v.time_in_park = tick / 15.0
			v._update_happiness()
			result.append([v.age_group,v.taste,v.total_spent(),v.hunger,v.thirst,v.bladder,v.energy,v.species_seen(),v.thoughts.keys(),v.happiness])
		print("FAMILY ",tick," ",stage," ",lead.cash," ",result)
	for i in guests.size():
		var v: Visitor = guests[i]
		v.taste = ["nature","learner","family"][i]
		v.hunger = 0.1 if i == 1 else 0.9
		v.thirst = 0.2
		v.energy = 0.55
		v.bladder = 0.1
		v.amenity = 0
		v.excitement = 0
		check.call("ticket",v.total_spent() == (150 if i == 2 else 300))
	report.call(0,"admitted")
	var serve := func(b: Building, arrival: int, duration: int) -> void:
		lead._goal_building = b
		lead._use = ""
		lead.plan = ""
		for v: Visitor in guests:
			v.position = map.cell_center(Vector2i(b.origin.x,40))
		lead.state = Visitor.S.WALK
		lead._arrive()
		check.call(b.type, lead.state == Visitor.S.USE and is_equal_approx(lead.service_duration,duration/15.0))
		print("FAMILY service ",[b.type,lead._service_price,lead._service_party.size(),lead.service_duration])
		report.call(arrival,b.type)
		# The quote at the door survives a price change before they finish.
		b.price += 7
		lead._finish_wait()
		report.call(arrival + duration,"finished")
	serve.call(cafe,15,150)
	check.call("meal",cafe.customers == 2 and cafe.revenue == 120 and lead.cash == 1989)
	Visitor.look_about()
	for step in 7:
		for v: Visitor in guests:
			v.position = map.cell_center(Vector2i(50,40))
			if step:
				v.state = Visitor.S.PAUSE
				v.hidden = false
				v._think(1.0)
			check.call("view", v.thoughts.has("saw:edmontosaurus") == (step == 6))
		report.call(180 + step * 15,"rail")
	serve.call(museum,300,225)
	check.call("museum", museum.customers == 3 and museum.revenue == 90 and lead.cash == 1899)
	Visitor.log_exits = true
	Visitor.exit_log.clear()
	report.call(540,"leaving")
	lead._exit_park()
	check.call("reviews",Visitor.exit_log.size() == 3)
	for trace: Dictionary in Visitor.exit_log:
		check.call("museum credited",trace.museum and trace.seen.has("edmontosaurus"))
		var paid: int = {"nature":390,"learner":330,"family":240}[trace.taste]
		check.call("receipt", trace.spent == paid and is_equal_approx(trace.time,36.0))
		print("FAMILY review ",trace)
	print("FAMILY ROUTE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
