# Extra original livestock measurements for the 0.3.1 herd journey.
# Use reference.py --probe tools/comparison/herd_stock.gd --marker "STOCK PROBE PASS"
# with --brushtest --demo --speed=0 --simtest=14.
	if _frame != 10:
		return
	var trial := HerdTest.new()
	Animals.seed_all(1874)
	Game.speed = 1.0
	Game.day_time = 0.30
	Game.livestock.coarse = false
	trial._ground = trial._open_ground()
	assert(trial._ground != ParkMap.NO_CELL)
	var head := trial._ground
	var group: Array[Stock] = []
	for i in 6:
		group.append(trial._animal("goat", head + Vector2i(i % 3 * 2, i / 3 * 2), i == 0))
	trial._bands()
	var still := 0
	var watched := 0
	var eating := 0
	var seconds := 120
	for step in 20 * seconds:
		Game.day_time = 0.30 + (step + 1) * 0.05 / Game.DAY_LENGTH
		Game.livestock._step(0.05)
		var watch := false
		for goat in group:
			if goat.speed < 0.05:
				still += 1
			if goat.state == "watch":
				watch = true
			if goat.state == "graze" and goat.head_down:
				eating += 1
		watched += int(watch)
	print("STOCK daytime still=", still, " grazing=", eating, " total=", 20 * seconds * group.size(), " lookout=", watched, "/", 20 * seconds)
	assert(watched > 20 * seconds * 0.15 and eating > 0)
	Game.day_time = 0.95
	trial._run(15.0)
	var asleep := 0
	for goat in group:
		asleep += int(goat.state == "rest")
	print("STOCK evening sleeping=", asleep, "/", group.size())
	assert(asleep > 0)
	trial._clear()
	trial._wallow()
	trial._butting()
	trial._weather()
	trial._lost_water()
	assert(trial.failures.is_empty())
	trial.free()
	print("STOCK PROBE PASS")
	get_tree().quit()
