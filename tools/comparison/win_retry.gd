# Inserted in _brush_test of a temporary reference checkout by reference.py.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	var trial := Exercises.new()
	for key in Exercises.LIST:
		var level: Dictionary = Exercises.LIST[key]
		print("WIN exercise ", key, " ", level["money"], " ", level["fee"], " ", level.get("guests",0), " ", level["days"], " ", level.get("hold", 0), " ", level["win"], " ", level.get("lose",[]), " ", level.get("storms",[]))
	for key in Missions.LIST:
		var level: Dictionary = Missions.LIST[key]
		print("WIN mission ", key, " ", level["title"], " ", level.get("cells",0), " ", level.get("seed",0), " ", level.get("darts",0), " ", level.get("reach",0))
	check.call("all levels", Missions.LIST.size() == 5 and Exercises.LIST.size() == 6)
	for level in ["turnaround", "transit"]:
		var limit := 25000 if level == "turnaround" else 20000
		var loss: Array = Exercises.LIST[level]["lose"][0]
		for extra in [0, 1]:
			Game.money = -limit - extra
			var result := trial._check(loss)
			print("WIN debt ", Game.money, " ", result)
			check.call(level + " credit", result[1] == (extra == 1))
	check.call("fixed budgets", not Game.has_method("borrow") and not Game.has_method("loan"))
	for value in [4999, 5000]:
		Game.day = 4
		Game.last_profit = value
		var result := trial._check(["profit",5000])
		check.call("profit", result[1] == (value == 5000))
		print("WIN profit ", value, " ", result)
	for value in [39, 40]:
		trial.riders = value
		var result := trial._check(["bus_riders",40])
		check.call("riders",result[1] == (value == 40))
		print("WIN bus ",value," ",result)
	for value in [150.0, 151.0]:
		trial.loose_t = value
		var result := trial._check(["loose_time",150])
		check.call("loose", result[1] == (value > 150))
		print("WIN loose ", value, " ", result)
	for limit in [2,3]:
		for value in [limit-1, limit]:
			Game.visitor_deaths = value
			var result := trial._check(["deaths", limit])
			check.call("deaths", result[1] == (value == limit))
			print("WIN deaths ", limit, " ", value, " ", result)
	for stars in [3,4]:
		var minimum := 20 if stars == 3 else 30
		for fraction in [float(stars)/5.0-0.002, float(stars)/5.0]:
			Game.feedback.clear()
			for n in minimum:
				# Avoid adding 0.6 twenty times: that is microscopically
				# under the threshold. Use an exactly integral total at the boundary.
				var exact: bool = is_equal_approx(fraction,float(stars)/5)
				var review: float = (1.0 if n < minimum * fraction else 0.0) if exact else fraction
				Game.record_feedback(review, {}, [], "nature")
				if n+2 >= minimum:
					var result := trial._check(["rating",stars,minimum])
					print("WIN reviews ", stars, " ", n+1, " ", Game.rating, " ", result)
					check.call("reviews",result[1] == (n + 1 == minimum and is_equal_approx(fraction,float(stars)/5)))
	trial.free()
	var sky := Events.new()
	for intensity in [0.45, 0.5, 0.84, 0.85, 0.9]:
		sky.force_storm(60.0, intensity)
		print("WIN severity ", intensity, " ", sky.storm_name())
		check.call("rain thresholds", sky.storm_name() == ("rain shower" if intensity < 0.5 else ("severe storm" if intensity >= 0.85 else "storm")))
	sky.storm = 0.5
	check.call("calm", not sky.is_stormy())
	sky.storm = 0.501
	check.call("stormy", sky.is_stormy())
	sky.free()
	Missions.testing = true
	var mission := Missions.new()
	add_child(mission)
	mission.id = "stray"
	mission.def = Missions.LIST["stray"]
	var patient := Dinosaur.new()
	patient.display_name = "Jessica"
	mission.stray = patient
	mission.status = "running"
	mission._fix_t = 6.0
	patient.flight = Flight.new()
	patient.flight.active = true
	patient.flight.falling = true
	patient.darted = true
	patient.state = Dinosaur.State.SLEEP
	mission._stray_step(1.0/15.0)
	check.call("rangers called on sedation", mission.phase == "wait" and mission.rangers_left == 120.0)
	for tick in 15:
		mission._stray_step(1.0/15.0)
	print("WIN Jessica falling ", patient.flight.falling, " pickup ", mission.rangers_left)
	check.call("rangers on route", is_equal_approx(mission.rangers_left, 119.0))
	patient.flight.active = false
	patient.flight.falling = false
	patient.darted = false
	patient.state = Dinosaur.State.IDLE
	mission._stray_step(1.0/15.0)
	check.call("rangers reset", mission.phase == "find")
	patient.darted = true
	patient.state = Dinosaur.State.SLEEP
	mission._stray_step(1.0/15.0)
	check.call("rangers called again", mission.phase == "wait" and mission.rangers_left == 120.0)
	patient.dead = true
	for cause in ["dehydration", "killed by Allosaurus #12", "shot by you"]:
		mission.status = "running"
		patient.cause_of_death = cause
		mission._stray_step(1.0/15.0)
		print("WIN Jessica ", cause, " ", mission.reason)
		check.call("loss cause", mission.status == "failed" and mission.reason == ("You shot Jessica" if cause == "shot by you" else "Jessica is dead (%s)" % cause))
		mission._close_dialog()
	patient.free()
	mission.free()
	check.call("record", Runs.beats(11,12,true) and not Runs.beats(12,12,true) and not Runs.beats(13,12,true))
	print("WIN RETRY PROBE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
