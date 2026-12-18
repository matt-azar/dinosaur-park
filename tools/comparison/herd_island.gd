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
	# Use two founders of one species to isolate the original feeding rule.
	var dam: Dinosaur = null
	for d: Dinosaur in Game.dinosaurs:
		if d != hunter and d.species == hunter.species and not d.male:
			dam = d
			break
	assert(dam != null)
	var neighbor: Dinosaur = null
	for d: Dinosaur in Game.dinosaurs:
		if d != hunter and d != dam and d.species == dam.species:
			neighbor = d
			break
	assert(neighbor != null)
	var money_before := Game.money
	var other := [neighbor.position, neighbor.growth, neighbor.hunger, neighbor.mother]
	neighbor.position = dam.position + Vector3.RIGHT
	neighbor.growth = 0.3
	neighbor.hunger = 0.9
	neighbor.mother = -1
	var saved := [hunter.position, hunter.growth, hunter.hunger, hunter.mother, dam.hunger]
	hunter.growth = 0.49
	hunter.mother = dam.number
	dam.hunger = 0.2
	hunter.hunger = 0.9
	hunter.position = dam.position + 49.99 * Vector3.RIGHT
	hunter._after_needs(0.0)
	assert(is_equal_approx(hunter.hunger, 0.45))
	neighbor._after_needs(0.0)
	assert(is_equal_approx(neighbor.hunger, 0.9))
	assert(is_equal_approx(dam.hunger, 0.2) and Game.money == money_before)
	print("ISLAND closer unrelated young 0.90, dam 0.20, no money spent")
	neighbor.position = other[0]
	neighbor.growth = other[1]
	neighbor.hunger = other[2]
	neighbor.mother = other[3]
	hunter.position = dam.position + 50.01 * Vector3.RIGHT
	hunter.hunger = 0.9
	hunter._after_needs(0.0)
	assert(is_equal_approx(hunter.hunger, 0.9))
	hunter.position = dam.position
	dam.hunger = 0.63
	hunter._after_needs(0.0)
	assert(is_equal_approx(hunter.hunger, 0.63))
	hunter.growth = 0.5
	hunter.hunger = 0.9
	hunter._after_needs(0.0)
	assert(is_equal_approx(hunter.hunger, 0.9))
	print("ISLAND hunter below half grown, dam within 50 m, shared hunger 0.45 or 0.63, outside 0.90")
	hunter.position = saved[0]
	hunter.growth = saved[1]
	hunter.hunger = saved[2]
	hunter.mother = saved[3]
	dam.hunger = saved[4]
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
