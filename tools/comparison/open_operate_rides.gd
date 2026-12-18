# Drive the original balloon and safari with several actual visitors and one short purse.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	# Same road geometry as bus_service.Fixture. The two admissions
	# sides have no connecting path and must change at the shared platform.
	var roads := BusLines.new()
	var stops := {}
	var fleet := {}
	var graph := AStar2D.new()
	for x in [112,4]:
		var depot := Building.new()
		depot.origin = Vector2i(x,10)
		fleet[depot] = [Vehicle.new()]
	for x in [12,30,48,86,102]:
		var stop := Building.new()
		stop.origin = Vector2i(x,13)
		stops[stop] = Vector2i(x,12)
		for dx in 5:
			var cell := Vector2i(x+dx,12)
			graph.add_point(map.idx_v(cell),Vector2(cell))
			if dx != 0:
				graph.connect_points(map.idx_v(cell)-1,map.idx_v(cell))
	roads.update(stops,fleet)
	check.call("lines",roads.lines.size() == 2)
	for pair in [[12,102],[102,12]]:
		var plan := roads.plan(Vector2i(pair[0],12),Vector2i(pair[1]+4,12),-1,graph,1.55,4,1.05,60)
		check.call("legs",plan.has("legs") and plan.legs.size() == 2)
		if plan.has("legs") and plan.legs.size() == 2:
			var start: Building = plan.from
			var via: Building = plan.to
			var last: Building = plan.legs[1][2]
			check.call("hub",roads.names_at(via) == "Lines 1 and 2" and via == plan.legs[1][1])
			check.call("direction",start.origin.x == pair[0] and last.origin.x == pair[1])
			print("RIDES transfer ",[start.origin.x,via.origin.x,last.origin.x,roads.names_at(start),roads.names_at(via),roads.names_at(last)])
	for depot: Building in fleet:
		fleet[depot][0].free()
		depot.free()
	for stop: Building in stops:
		stop.free()
	var field := BuildTool.spawn_building("balloon_field",Vector2i(55,31))
	var station := BuildTool.spawn_building("tour_station",Vector2i(65,33))
	var balloon := field.get_node("Balloon") as Balloon
	var groups: Array[Party] = []
	for count in [3,2,4,3]:
		var group := Party.new()
		groups.append(group)
		for i in count:
			var v := Visitor.new()
			v.setup(map.entrance_cell,Game.next_visitor_number(),"Adult" if i < 2 else "Child","Jones","Local","m")
			v.cash = 50000
			v.hunger = 0.1
			v.thirst = 0.1
			v.bladder = 0.1
			v.energy = 0.95
			v.amenity = 0.0
			v.party = group
			group.members.append(v)
		group.leader = group.members.front()
		group.leader._goal_building = field
	groups[0].leader.cash = field.price * 3 - 1
	for i in 2:
		groups[i].leader._queue_balloon(field)
		check.call("patience", groups[i].leader._wait == 90.0)
	balloon._fly(1.0/15)
	check.call("short purse", balloon._aboard() == 2 and field.queue.size() == 1)
	for i in 5 * 15:
		balloon._fly(1.0/15)
	groups[2].leader._queue_balloon(field)
	balloon._fly(1.0/15)
	check.call("second party", balloon._aboard() == 6 and balloon.phase == "ground")
	var waiting := 76
	while balloon.phase == "ground" and waiting < 180:
		balloon._fly(1.0/15)
		waiting += 1
	check.call("wait", waiting >= 120 and waiting <= 122)
	check.call("price", field.revenue == 6 * field.price and field.customers == 6)
	check.call("budget", groups[0].leader.cash == field.price * 3 - 1)
	groups[0].leader._queue_over()
	check.call("missed", groups[0].leader.thoughts.has("balloon_queue"))
	var changes: Array[String] = []
	var height := 0.0
	var arc := 0
	var bounds := Vector2.ZERO
	for tick in 4000:
		if balloon.phase == "ground":
			break
		if not balloon.phase in changes:
			changes.append(balloon.phase)
		balloon._fly(1.0/15)
		height = maxf(height,balloon._alt)
		var delta := balloon._xz - balloon._target
		if balloon._alt > 27.99 and absf(delta.length() - 16.0) < 0.05:
			arc += 1
			bounds = Vector2(minf(bounds.x,delta.x),maxf(bounds.y,delta.x))
	check.call("land",balloon.flights == 1 and balloon.riders.is_empty() and changes == ["up","out","circle","back","down"])
	for group in [groups[1],groups[2]]:
		for v in group.members:
			check.call("memory",v._viewed and v.thoughts.has("balloon") and is_equal_approx(v.amenity,0.04))
	print("RIDES balloon ",[field.customers, field.revenue, waiting, height, arc, bounds, changes, groups[1].leader.amenity])
	groups[3].leader.cash = 149
	check.call("tour short",not groups[3].leader._accepts_price(station))
	groups[3].leader.cash = 50000
	check.call("tour affordable",groups[3].leader._accepts_price(station))
	groups[3].leader.board_tour(station)
	check.call("tour board", station.customers == 3 and station.revenue == 3 * station.price)
	groups[3].leader.finish_tour(map.entrance_cell)
	for v in groups[3].members:
		check.call("tour",v.rode_tour and v.thoughts.has("tour") and is_equal_approx(v.amenity,0.05))
	print("RIDES safari ",[station.customers,station.revenue,groups[3].leader.amenity])
	for group in groups:
		for v in group.members:
			v.free()
	print("RIDES ROUTE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
