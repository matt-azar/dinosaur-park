# Run in a disposable project with reference.py and --brushtest --speed=0.
# The same lodge, cleaner, stand and straight path as staff_shifts.zig.
	if _frame != 10:
		return
	Game.research.unlock_all()
	Game.day_time = 0.25
	Game.terrain.blend_rect(Rect2i(44, 21, 36, 12), 1.8, 5.0)
	Game.map.add_paths(_line(Vector2i(48, 28), Vector2i(75, 28)))
	var hut := BuildTool.spawn_building("cleaning_hut", Vector2i(72, 26))
	var lodge := BuildTool.spawn_building("staff_lodge", Vector2i(50, 24))
	var stand := BuildTool.spawn_building("food_stand", Vector2i(61, 26))
	stand.price = 47
	Game.staff.set_employed("cleaning", 1)
	Game.staff._sync()
	Game.map.ensure_regions()
	var sh := Game.staff.shifts
	var w: Cleaner = Game.staff.cleaners[0]
	w.position = Game.map.cell_center(Shifts.door(hut))
	var id := w.get_instance_id()
	sh._beds = {id: lodge}
	var post := sh._new_post(w)
	sh._posts = {id: post}
	print("OUTINGS hut=", Shifts.door(hut), " lodge=", Shifts.door(lodge), " stand=", Shifts.door(stand), " lead=", sh._travel(w))
	var old := Game.money
	for from_bed in [true, false]:
		# Pick a draw that sends the employee to the only eligible shop.
		var draw := RandomNumberGenerator.new()
		var found := false
		for value in range(500000):
			draw.seed = value
			if from_bed:
				if draw.randf() * Game.DAY_LENGTH >= Shifts.OUTINGS:
					continue
				draw.randi()
			elif draw.randf() >= Shifts.AFTER_WORK:
				continue
			if draw.randf() < 0.8:
				found = true
				break
		assert(found)
		if from_bed:
			post["done"] = Shifts.index_at(Shifts.now(),0.0)
			for remain in [89.99, 90.0]:
				post["off"] = Shifts.now() + remain / Game.DAY_LENGTH - Shifts.due_of(int(post["done"]) + 1, 0.0)
				sh._rng.seed = draw.seed
				sh._maybe_outing()
				assert((post["out"] != null) == (remain == 90.0))
		else:
			post["relief"] = sh._spawn(post["other"], w, w.position)
			sh._rng.seed = draw.seed
			sh._hand_over(w, post, true)
		var c: Commuter = post["out"]
		assert(c.venue == stand)
		var start := c.cell()
		assert(start == (Shifts.door(lodge) if from_bed else Shifts.door(hut)))
		var ticks := 0
		var dwell := 0.0
		while not c.is_queued_for_deletion() and ticks < 1200:
			c.sim_tick(1.0 / 15.0)
			ticks += 1
			if c.go == Commuter.Go.AT_OUTING and dwell == 0:
				dwell = c.stay
				assert(c.cell() == Shifts.door(stand))
		assert(dwell >= 14.4 and dwell <= 23.4 and c.is_queued_for_deletion())
		assert(Game.money == old + 47)
		old = Game.money
		print("OUTINGS bed=", from_bed, " start=", start, " stay=", dwell, " home_tick=", ticks, " revenue=", stand.revenue)
	assert(stand.revenue == 94)
	print("OUTINGS PROBE PASS")
	get_tree().quit()
