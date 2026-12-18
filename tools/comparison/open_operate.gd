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
	for share in [1.0, 0.75, 0.5, 0.0]:
		for age in ["Child", "Senior"]:
			Game.set_concession(age, share)
			var fee := Game.ticket_for(age)
			check.call(age, fee == roundi(301 * share))
			print("OPEN ticket ", age, " ", share, " ", fee)
		check.call("adult", Game.ticket_for("Adult") == 301)
	for i in 101:
		Game.record_feedback(1.0 if i < 50 else 0.0, {}, ["hungry"], "nature")
		if i+1 in [1, 50, 51, 100, 101]:
			print("OPEN rating ", i+1, " ", Game.rating, " count=", Game.feedback.size(), " stars=",Game.star_counts()," tastes=", Game.feedback_summary()["tastes"])
			check.call("rating%d" % i, is_equal_approx(Game.rating, 5.0 if i < 50 else 4.9 if i == 50 else 0.0) and Game.feedback.size() == mini(i+1,100))
	Game.feedback.clear()
	Game._update_rating()
	var stats: Dictionary = {"Dinosaurs":0.45,"Amenities":0.2,"Value":0.1}
	for kind in ["unhappy_dino","far_seat","combo","expensive","pricey_drink","weak","clear"]:
		Game.feedback.clear()
		for i in 22:
			var parts := stats.duplicate()
			var issues := []
			if kind == "unhappy_dino":
				parts["Dinosaurs"]=0.2
				if i==0:
					issues.append(kind)
			if kind in ["far_seat","combo"]:
				parts["Amenities"]=0.1
				if i==0:
					issues.append("far_seat")
					if kind=="combo":
						issues.append("no_food")
			if kind in ["expensive","pricey_drink"]:
				parts["Value"]=0
				if i<3:
					issues.append(kind)
			var weak: bool = kind=="weak" and i<3
			Game.record_feedback(0.4 if weak else 0.9,parts,issues,"family" if weak else "nature")
		var tips:=Game.rating_advice()
		print("OPEN remedy ",kind," ",tips)
		check.call("remedy "+kind,tips.size()==(2 if kind in ["unhappy_dino","combo"] else 0 if kind=="clear" else 1))
	Game.feedback.clear()
	Game._update_rating()
	var saved_gate := map.entrance_cell
	map.entrance_cell = LANDING
	map.add_paths([LANDING])
	for plain in [199.0, 200.0, 201.0, 600.0, 1200.0]:
		print("OPEN soft ", plain, " ", ParkSim.eased(plain))
	for severity in [0.4,0.75,0.9]:
		Game.events.severity = severity
		Game.events.storm = severity
		var estimate := ParkSim.forecast()
		var want := 1.0 if severity < 0.5 else 0.55 if severity < 0.85 else 0.3
		check.call("weather", estimate["storm_f"] == want)
		check.call("tips", hud.guests_tooltip().contains("no rating yet") and (want == 1.0 or hud.guests_tooltip().contains("Storm")))
		print("OPEN weather ",severity," ",estimate["storm_f"]," ticket=",estimate["price_f"]," rating=",estimate["rating_f"]," rate=",estimate["rate"])
	Game.events.storm = 0.0
	for kitchens in 3:
		if kitchens > 0:
			BuildTool.spawn_building("restaurant", LANDING + Vector2i(8+kitchens*6, 8))
		Game.livestock.shot_today = 5
		var rebate := Game.kitchen_rebate()
		var part := 0
		if kitchens > 0:
			part = Game.rebate_share(Game.buildings.back())
		print("OPEN kitchens ",kitchens," ",rebate," share=",part)
		check.call("reset",Game.livestock.shot_today == 0)
		check.call("kitchen", (kitchens == 0 and rebate==0) or (kitchens > 0 and rebate==500 and part*kitchens==rebate))
	Game.livestock.shot_today=1000
	var maximum := Game.kitchen_rebate()
	print("OPEN kitchens max ",maximum)
	check.call("cap", maximum==2*Game.buildings.back().daily_upkeep() and Game.kitchen_rebate()==0)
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
	var mk := Game.marketing
	var before_ads := Game.money
	var bought := 0
	for key: String in Marketing.AUDIENCES:
		for days in Marketing.CAMPAIGN_DAYS:
			var old := Game.money
			check.call("campaign "+key, mk.start_campaign(key,days))
			check.call("bill "+key, old - Game.money == Marketing.AUDIENCES[key]["cost"] and mk.days_left(key)==days)
			if days == 3:
				print("OPEN launch ",key," ",old - Game.money)
			check.call("duplicate "+key, not mk.campaign_problem(key, days).is_empty())
			bought += 1
			mk.campaigns.clear()
	print("OPEN ad combinations=", bought, " total=", before_ads-Game.money)
	check.call("ad prices", bought == 18 and before_ads-Game.money == 25500)
	for count in [0,1,2,3,5,10,20]:
		print("OPEN billboard ",count," ",Marketing.billboard_draw_of(count))
	for mode in ["base", "families", "thrill", "nature", "learners", "seniors", "wealthy", "all"]:
		mk.campaigns.clear()
		for key: String in Marketing.AUDIENCES:
			if mode == key or mode == "all":
				mk.campaigns[key] = {"start": Marketing.now()-1, "end": Marketing.now()+6, "paid":Game.day}
		var mix := [0,0,0,0,0,0,0]
		Visitor.rng.seed = 12345
		for i in 4096:
			var ages: Array = Party.roll()["ages"]
			var kids := ages.has("Child")
			for age: String in ages:
				mix[["Child","Adult","Senior"].find(age)] += 1
				mix[3+["nature","thrill","family","learner"].find(Taste.roll(age,kids,Visitor.rng))] += 1
		print("OPEN mix ",mode," ",mix)
	mk._rng.seed = 12345
	var visitors_upgraded := 0
	for i in 200:
		var local_guest := Visitor.new()
		local_guest.setup(map.entrance_cell, Game.next_visitor_number(), "Adult", "", "Local")
		local_guest.happiness = 1.0
		mk.on_arrival(local_guest)
		if local_guest.audience == "wealthy":
			visitors_upgraded += 1
			check.call("wealthy", local_guest.origin == "Tourist" and local_guest.cash >= 1000)
			local_guest.cash = 50000
			check.call("wealthy nights", local_guest.resort_plan(resort)["nights"] == 4)
		local_guest.free()
	print("OPEN wealthy locals upgraded ",visitors_upgraded)
	check.call("upgrades", visitors_upgraded >= 75 and visitors_upgraded <= 125)
	mk.campaigns.clear()
	for i in 31:
		mk.headline("species", "News%d" % i)
	print("OPEN headlines ",mk.press.size()," ",mk.press.front()," ",mk.press.back())
	check.call("headlines",mk.press.size()==30 and mk.press.front()["text"].contains("News1 ") and mk.press.back()["text"].contains("News30"))
	map.entrance_cell = saved_gate
	first._leave()
	print("OPEN no gates ", map.gates().size(), " reviews=", Game.feedback.size())
	check.call("disconnected", Game.feedback.size() == 4)
	Crowd.alarms.clear()
	Crowd.clock = 0.0
	Crowd.alarm(Vector3.ZERO, 0)
	Crowd.clock += 12.0 / 15.0
	check.call("fear delay", Crowd.spooked(Vector3(11.9, 0, 0)) == -1)
	Crowd.clock += 1.0 / 15.0
	check.call("radius", Crowd.spooked(Vector3(11.9, 0, 0)) == 0 and Crowd.spooked(Vector3(12, 0, 0)) == -1)
	Crowd.alarm(Vector3(11.9, 0, 0), 1)
	Crowd.clock += 13.0 / 15.0
	check.call("second party", Crowd.spooked(Vector3(23.8, 0, 0)) == 1)
	Crowd.alarm(Vector3(23.8, 0, 0), 2)
	Crowd.clock += 13.0 / 15.0
	check.call("last party", Crowd.spooked(Vector3(35.7, 0, 0)) == -1)
	for i in 64:
		Crowd.alarm(Vector3(100 + i, 0, 0), 0)
	print("OPEN panic ", Crowd.alarms.size(), " alarms, last x=", Crowd.alarms.back()[0])
	check.call("alarm cap", Crowd.alarms.size() == 64 and Crowd.alarms.back()[0] == 160)
	Crowd.alarms.clear()
	sim.free()
	print("OPEN OPERATE PROBE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
