# Run with reference.py --software --marker "ISLAND PROBE PASS" --
# --reserve --seed=987 --rng=987 --cells=192 --brushtest --speed=0 --simtest=40
	if _frame == 5:
		assert(Game.reserve)
		assert(Game.dinosaurs.is_empty() and Game.livestock.count() == 0)
		if hud._welcome != null:
			hud._close_reserve_welcome()
		Game.speed = 1.0
		hud.show_reserve_welcome()
		if hud._welcome == null:
			assert(DisplayServer.get_name() == "headless")
			# UiKit.modal deliberately skips window creation under --headless.
			Game.hold(hud)
		Game.test_state = {"opening": Sim.tick}
	if _frame == 10:
		print("ISLAND tick ", Sim.tick, " opening ", Game.test_state.opening, " speed ", Game.speed)
		assert(Game.speed == 0.0 and Sim.tick == int(Game.test_state.opening))
		if hud._welcome == null:
			Game.release(hud)
		else:
			for btn: Button in hud._welcome.find_children("*", "Button", true, false):
				if btn.text == "Start with an empty island":
					btn.pressed.emit()
					break
		assert(hud._welcome == null and Game.speed == 1.0)
		assert(Game.dinosaurs.is_empty() and Game.livestock.count() == 0)
		print("ISLAND no ticks before selection, empty=0")
		hud.show_reserve_welcome()
		if hud._welcome == null:
			assert(DisplayServer.get_name() == "headless")
			# UiKit.modal deliberately skips window creation under --headless.
			Game.hold(hud)
	if _frame != 15:
		return
	assert(Game.speed == 0.0 and Sim.tick == int(Game.test_state.opening))
	if hud._welcome == null:
		Game.wildlife.stock_island()
		Game.release(hud)
	else:
		for btn: Button in hud._welcome.find_children("*", "Button", true, false):
			if btn.text == "Stock the island for me":
				btn.pressed.emit()
				break
	assert(hud._welcome == null and Game.speed == 1.0)
	var centers: Array[Vector2] = []
	var sexes := {}
	for d: Dinosaur in Game.dinosaurs:
		centers.append(Vector2(d.position.x, d.position.z))
		var by_sex: Vector2i = sexes.get(d.species, Vector2i.ZERO)
		by_sex[int(not d.male)] += 1
		sexes[d.species] = by_sex
	for a: Stock in Game.livestock.animals:
		centers.append(Vector2(a.position.x, a.position.z))
		var by_sex: Vector2i = sexes.get(a.kind, Vector2i.ZERO)
		by_sex[int(not a.male)] += 1
		sexes[a.kind] = by_sex
	var gaps: Array[float] = []
	for i in centers.size():
		var gap := INF
		for j in centers.size():
			if i != j:
				gap = minf(gap, centers[i].distance_to(centers[j]))
		gaps.append(gap)
	gaps.sort()
	var n := gaps.size()
	assert(n > 0 and sexes.size() == 14)
	print("ISLAND count=", n, " males/females=", sexes, " nearest metres min/50/90/max=", [gaps[0], gaps[n / 2], gaps[n * 9 / 10], gaps[-1]], " coincident=", gaps.count(0.0))
	print("ISLAND census=", Game.wildlife.census())
	for note: Array in Game.wildlife.notables():
		print("ISLAND ", note[0], " #", note[1].number, " ", note[2])
	# Stage the same family and daily totals as the Zig report check.
	var hunter: Dinosaur = null
	for d: Dinosaur in Game.dinosaurs:
		if d.is_carnivore():
			hunter = d
			break
	assert(hunter != null)
	hunter.kills = 8
	Game.dinosaurs[2].mother = Game.dinosaurs[1].number
	Game.dinosaurs[3].mother = Game.dinosaurs[1].number
	Game.dinosaurs[4].mother = Game.dinosaurs[2].number
	var web: Wildlife = Game.wildlife
	for completed in range(1, 9):
		web.born_today = completed
		web.died_today = {"old age": 1, "killed": 1}
		web.kills_today[hunter.species] = 1
		web.lost_today["goat"] = 1
		web._close_day(completed + 1)
		assert(web.born_today == 0 and web.died_today.is_empty())
		assert(web.history[-1].born == completed and web.history[-1].died == 2)
	var notes := web.notables()
	assert(notes.size() == 4)
	assert(notes[2][2] == "8 kills" and notes[3][2] == "3 living descendants")
	var body := VBoxContainer.new()
	hud.add_child(body)
	hud._fill_reserve(body)
	var followed := 0
	for note: Array in notes:
		for btn: Button in body.find_children("*", "Button", true, false):
			if btn.text == note[1].display_name:
				btn.pressed.emit()
				assert(Game.selected == note[1])
				followed += 1
				break
	assert(followed == 4)
	for label: Label in body.find_children("*", "Label", true, false):
		if label.text.begins_with("Kills in") or label.text.begins_with("By:") or label.text.begins_with("Taken:"):
			print("ISLAND ", label.text)
	body.free()
	hud.open_window("reserve")
	for subject: String in ["Ecosystem", "Herbivores", "Carnivores", "Edmontosaurus"]:
		for btn: Button in hud._window_body.find_children("*", "Button", true, false):
			if btn.text == subject:
				btn.pressed.emit()
				break
	assert(hud.reserve_tab == 1 and not hud.eco_shown.herbivores and not hud.eco_shown.carnivores and hud.eco_shown.edmontosaurus)
	print("ISLAND ecosystem chosen after toggles=", hud.eco_shown)
	hud._toggle_window("reserve")
	print("ISLAND day rows=", web.history.size(), " last born/deaths=", web.history[-1].born, "/", web.history[-1].died, " selected=", followed, " best=", notes[2][2], " family=", notes[3][2])
	print("ISLAND PROBE PASS")
	get_tree().quit()
