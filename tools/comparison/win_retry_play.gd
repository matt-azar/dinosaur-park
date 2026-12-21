# Real reviewer and transport goals in the running reference park. No forced wins.
	if _frame < 10:
		return
	var ex := Game.exercise
	if ex == null:
		print("EXERCISE absent")
		get_tree().quit(1)
		return
	if _frame == 10:
		ex._close_dialog()
		Game.set_speed(24.0)
		print("EXERCISE start ", ex.id, " money ",Game.money, " ", ex.goal_line())
		if _args.has("improve"):
			var basket: Array
			if ex.id == "five_star":
				Game.entrance_fee = 80
				_buy_paths(_line(Vector2i(96,42), Vector2i(96,43)))
				basket = [
					["guest_office",97,14,3], ["drinks_stand",95,22,1], ["drinks_stand",97,33,3],
					["viewing_platform",95,26,1], ["viewing_platform",97,24,3], ["viewing_platform",97,30,3],
					["picnic_area",97,16,3], ["picnic_area",97,42,3],
				]
			else:
				_buy_terrain(func() -> void: terrain.blend_rect(Rect2i(136,23,6,74),1.8,5.0))
				for x in range(137,141):
					var lane := _line(Vector2i(x,15),Vector2i(x,99))
					if not _pay(Game.COST_ROAD * lane.size()):
						get_tree().quit(1)
						return
					map.add_roads(lane)
				for path in [[135,22,135,22],[129,99,135,99],[129,100,129,100],[135,97,135,98]]:
					_buy_paths(_line(Vector2i(path[0],path[1]),Vector2i(path[2],path[3])))
				basket = [["bus_depot",141,17,3], ["bus_stop",136,21,1], ["bus_stop",136,96,1]]
			for order: Array in basket:
				var kind := String(order[0])
				var site := Vector2i(order[1], order[2])
				var rot := int(order[3])
				var dims := Building.footprint(kind, rot)
				if not Game.research.is_unlocked(kind) or not map.footprint_ok(site,dims) or not _pay(int(Game.BUILDINGS[kind]["cost"])):
					print("EXERCISE cannot place ", kind," at ",site," size ",dims," money ",Game.money)
					get_tree().quit(1)
					return
				BuildTool.spawn_building(kind,site,rot)
			map.ensure_regions()
			print("EXERCISE built ",basket.size()," money ",Game.money)
	if _args.has("repairs"):
		var broken: Array[Building] = []
		for b: Building in Game.buildings:
			if b.broken:
				broken.append(b)
		if not broken.is_empty():
			if not Jobs.contract(broken):
				get_tree().quit(1)
				return
			print("EXERCISE paid contractors ", broken.size(), " at tick ", Sim.tick)
	if _frame % 300 == 0 or ex.status != "running":
		if Game.feedback.size() > 0:
			print("EXERCISE parts ",Game.feedback_summary().parts)
		print("EXERCISE frame ",_frame," day ",Game.day," tick ",Sim.tick," rating ",Game.rating," reviews ",Game.feedback.size()," riders ",ex.riders," status ",ex.status)
	if ex.status != "running":
		print("EXERCISE JOURNEY PASS ", ex.id," ",ex.status," ",ex.goal_line())
		get_tree().quit()
	elif _frame > 24000:
		get_tree().quit(1)
