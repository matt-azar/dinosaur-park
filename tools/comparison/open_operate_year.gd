# Read the original weather transitions and close a controlled day of accounts.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	var weather := Game.events
	var totals := [0,0,0,0,0,0]
	var cloudy := [0,0]
	for year in 128:
		weather.rng.seed = 12345 + year
		weather.weather = "clear"
		weather._left = weather.rng.randf_range(220.0, 380.0)
		weather._next = "cloudy"
		weather._last_storm_day = -100
		var elapsed := 0.0
		while elapsed + weather._left < 24.0 * 480.0:
			elapsed += weather._left
			Game.day = 1 + floori(elapsed / 480.0)
			Game.day_time = fmod(elapsed / 480.0,1.0)
			weather._advance_weather()
			var offset := 0 if Season.wet() else 3
			if weather.weather == "cloudy":
				cloudy[0 if offset == 0 else 1] += 1
				# Severity is rolled when the cloud arrives.
				if weather._next == "storm":
					var bucket := 0 if weather.severity < 0.5 else (2 if weather.severity >= 0.85 else 1)
					totals[offset + bucket] += 1
	print("YEAR schedule ", totals, " clouds ", cloudy)
	check.call("seasonal storms", totals[0] + totals[1] + totals[2] > totals[3] + totals[4] and totals[2] > 0 and totals[5] == 0)
	check.call("seasonal clouds", cloudy[0] > cloudy[1])
	weather._wet = -1
	for date in [1,7,13,19,25]:
		Game.day = date
		Game.day_time = 0.0
		weather._season()
		print("YEAR season ", [date,Season.text(),Season.rate(),Season.dryness(),Season.grown(float(date)),Season.news()])
	check.call("growth", is_equal_approx(Season.grown(25)-Season.grown(1),24.0))
	for strength: float in [0.4,0.7,0.9]:
		weather.weather = "cloudy"
		weather.storm = 0.0
		weather.severity = strength
		weather._next = "storm"
		weather._warned = false
		weather._left = 26.0
		weather._bolt = 1000.0
		weather._obj_t = 1000.0
		weather._ill_t = 1000.0
		var alert := -1.0
		while weather.weather == "cloudy":
			weather.sim_tick(1.0/15.0)
			if weather._warned and alert < 0.0:
				alert = weather._left
		for i in 120:
			weather.sim_tick(1.0/15.0)
		var peak := weather.storm
		var before := weather.to_dict()
		weather.from_dict(before)
		var factor: float = ParkSim.report()["storm_f"]
		print("YEAR warning ",[strength, alert, peak, weather.storm, factor])
		check.call("peak", is_equal_approx(peak, strength) and is_equal_approx(weather.storm, peak))
		check.call("lead", (alert == -1.0 if strength < 0.5 else alert >= 24.93 and alert < 25.0))
		check.call("arrival", is_equal_approx(factor, 1.0 if strength < 0.5 else (0.55 if strength < 0.85 else 0.30)))
		weather._left = 0.0
		for i in 122:
			weather.sim_tick(1.0/15.0)
		check.call("clear", weather.weather == "cloudy" and weather.storm == 0)
	Game.day = 2
	Game.day_time = 0.0
	Game.terrain.set_rect_height(Vector2i(30,30),Vector2i(50,25),2.0)
	var path: Array[Vector2i] = []
	for x in range(30,80):
		path.append(Vector2i(x,40))
	map.add_paths(path)
	for x in [34,42,50,58,66]:
		BuildTool.spawn_building("security_post",Vector2i(x,38))
	BuildTool.spawn_building("staff_lodge",Vector2i(34,45))
	Game.staff._house()
	Game.finance_today = {}
	var balance := Game.money
	Game.earn(753,"Tickets")
	Game.earn(187,"Food & drink")
	Game.earn(62,"Souvenirs")
	Game.earn(5000,"Rewards")
	Game.earn(100,"Refunds")
	Game.charge(60,"Staff work")
	Game.charge(100,"Marketing")
	Game._end_of_day()
	print("YEAR books ", [Game.staff.housing, Game.finance_yesterday, Game.last_profit, Game.money-balance])
	check.call("rent", Game.finance_yesterday.get("Staff rent",0) == 240 and Game.finance_yesterday.get("Staff transport",0) == -450)
	check.call("wages", Game.finance_yesterday.get("Salaries",0) == -1800 and Game.finance_yesterday.get("Upkeep",0) == -920)
	check.call("profit", Game.last_profit == -2088 and Game.money - balance == 3012)
	print("YEAR ROUTE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
