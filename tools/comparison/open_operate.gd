# Included in the reference main scene through reference.py in a disposable copy.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	var route := BusLines.new()
	var line := BusLines.Line.new()
	line.depot = Building.new()
	line.stops = [Building.new(), Building.new()]
	line.stops[0].origin = Vector2i(4, 8)
	line.stops[1].origin = Vector2i(24, 8)
	line.legs = PackedFloat32Array([20, 20])
	line.room = PackedFloat32Array([11, 11])
	route._legs[route._leg_key(line.stops[0], line.stops[1])] = 20.0
	var estimates := [route.wait_at(line, 0, 4)]
	for i in 4:
		route.learn_room(line, line.stops[0], 0)
	estimates.append(route.wait_at(line, 0, 4))
	estimates.append(route.wait_at(line, 0, 8))
	route.learn_wait(line, line.stops[0], 100)
	estimates.append(route.wait_at(line, 0, 1))
	route.learn_leg(line, line.stops[0], line.stops[1], 40)
	estimates.append(route.wait_at(line, 0, 4))
	estimates.append(route.wait_at(line, 0, 8))
	print("OPEN bus waits=", estimates, " lap=", line.lap())
	check.call("bus", estimates == [20.0,60.0,100.0,40.0,67.5,112.5] and line.lap() == 45.0)
	line.depot.free()
	for stop in line.stops:
		stop.free()
	Game.entrance_fee = 301
	for share in [1.0, 0.5, 0.0]:
		for age in ["Child", "Senior"]:
			Game.set_concession(age, share)
			var fee := Game.ticket_for(age)
			check.call(age, fee == roundi(301 * share))
			print("OPEN ticket ", age, " ", share, " ", fee)
		check.call("adult", Game.ticket_for("Adult") == 301)
	for i in 101:
		Game.record_feedback(1.0 if i < 50 else 0.0, {}, ["hungry"], "nature")
		if i+1 in [1, 50, 51, 100, 101]:
			print("OPEN rating ", i+1, " ", Game.rating, " count=", Game.feedback.size())
			check.call("rating%d" % i, is_equal_approx(Game.rating, 5.0 if i < 50 else 4.9 if i == 50 else 0.0) and Game.feedback.size() == mini(i+1,100))
	Game.feedback.clear()
	Game._update_rating()
	var saved_gate := map.entrance_cell
	map.entrance_cell = LANDING
	var sim := ParkSim.new()
	sim._drawn = {"rate": 15.0, "cap": 5}
	sim._drawn_t = 30.0
	Visitor.rng.seed = 12345
	var group := Party.roll()
	while group["ages"].size() != 4:
		group = Party.roll()
	sim._next_party = group
	for i in 4:
		sim._arrivals(1.0/15)
		print("OPEN step ", i+1, " ", Game.visitors.size(), " waiting=", sim._spawn_acc)
		check.call("accrual", Game.visitors.size() == (0 if i < 3 else 4))
	sim._next_party = group
	for i in 6:
		sim._arrivals(1.0/15)
	check.call("queue", Game.visitors.size() == 4 and sim._spawn_acc == 4.0 and sim._next_party == group)
	sim._drawn["cap"] = 8
	sim._arrivals(1.0/15)
	print("OPEN second family ", Game.visitors.size(), " residual=", sim._spawn_acc)
	check.call("two families", Game.visitors.size() == 8 and sim._spawn_acc == 1.0)
	var first: Visitor = Game.visitors[0]
	var second: Visitor = Game.visitors[1]
	first.cash = 50000
	first.happiness = 1.0
	BuildTool.spawn_building("resort",LANDING + Vector2i(5,5))
	var resort: Building = Game.buildings.back()
	first._pay(resort, 13, "hunger")
	first._pay(resort, 19, "meal", second)
	first._pay(resort, 300, "room")
	print("OPEN spent ", first.spent, " follower=", second.spent, " balance=", first.cash)
	check.call("shared", first.spent.get("Food & drink") == 13 and second.spent.get("Food & drink") == 19 and first.spent.get("Resort") == 300 and first.cash == 49668)
	first.origin = "Tourist"
	var fair := resort.fair_price()
	for ratio in [1.0, 0.5, 1.5]:
		resort.price = roundi(fair * ratio)
		var plan := first.resort_plan(resort)
		print("OPEN stay ", ratio, " ", plan)
		check.call("nights", plan["nights"] == (4 if ratio == 1.0 else 5 if ratio < 1.0 else 2))
	first.origin = "Local"
	resort.price = fair
	var local := first.resort_plan(resort)
	check.call("local", local["nights"] == 1)
	print("OPEN local ", local)
	map.entrance_cell = saved_gate
	first._leave()
	print("OPEN no gates ", map.gates().size(), " reviews=", Game.feedback.size())
	check.call("disconnected", Game.feedback.size() == 4)
	sim.free()
	print("OPEN OPERATE PROBE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
