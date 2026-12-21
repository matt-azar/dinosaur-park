# reference.py --probe tools/comparison/garage_move.gd --marker "BAY PROBE PASS"
# -- --demo --speed=4 --brushtest
	if _frame != 10:
		return
	var jeep: Vehicle
	for v: Vehicle in Game.staff.vehicles:
		if v.kind == "ranger" and not v.has_job() and v._berthed:
			jeep = v
			break
	if jeep == null:
		push_error("No berthed jeep")
		get_tree().quit()
		return
	var station := jeep.home
	var before := station.origin
	var old_spot := jeep.position
	var dest := ParkMap.NO_CELL
	for radius: int in range(6, 100):
		for dz: int in range(-radius, radius+1):
			for dx: int in [-radius, radius]:
				var o := before + Vector2i(dx,dz)
				if BuildTool.move_site_problem(station, o, station.rot) != "":
					continue
				if not Garage.site_ok(station.type, o, station.rot):
					continue
				dest = o
				break
			if dest != ParkMap.NO_CELL:
				break
		if dest != ParkMap.NO_CELL:
			break
	if dest == ParkMap.NO_CELL:
		push_error("Cannot find a new clear bay")
		get_tree().quit()
		return
	print("PROBE BAY from=",before," to=",dest," problem=",BuildTool.move_problem(station)," cost=",BuildTool.move_cost(station))
	BuildTool.move_building(station, dest)
	var target := Garage.spot(station,jeep._bay)
	var off := Vector2(jeep.position.x-target.x,jeep.position.z-target.z).length()
	print("PROBE BAY moved=",jeep.position.distance_to(old_spot)," berthed=",jeep._berthed," home=",jeep.home.origin," off=",off)
	if jeep.home != station or not jeep._berthed or off > 0.35 or old_spot.distance_to(jeep.position)<5:
		push_error("Jeep lost its bay")
		get_tree().quit()
		return
	# A garage with a crew on a call has the same move controls.
	var job := jeep.job
	jeep.job = {"type":"tranq"}
	var occupied := BuildTool.move_problem(station)
	print("PROBE BAY busy allowed=",occupied=="")
	jeep.job = job
	if occupied != "":
		push_error("Busy station unexpectedly locked")
	else:
		print("BAY PROBE PASS")
	get_tree().quit()
