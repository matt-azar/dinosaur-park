# Measure owner actions from the original main scene with reference.py
# --probe tools/comparison/drive.gd --marker "DRIVE PROBE PASS"
# -- --brushtest --cells=128 --speed=0
	if _frame != 10:
		return
	var clinic := BuildTool.spawn_building("first_aid", _dry_spot(-2, 7, -2, 7, 1.5))
	var target := BuildTool.spawn_building("restaurant", _dry_spot(-2, 7, -2, 7, 1.5))
	var basket := Balloon.new()
	var waits := []
	for seconds: float in [0.0, 4.0, 7.0]:
		basket._t = seconds
		basket.board_player()
		waits.append(Balloon.BOARD_WAIT - basket._t)
	print("DRIVE balloon remaining=", waits, " eye=", Balloon.PASSENGER_EYE)
	basket.free()
	var base := map.cell_center(Game.terrain.landing_cell())
	var medic := Medic.new()
	medic.drive = Drive.new(medic)
	medic.position = base
	var cart := SecurityCart.new()
	cart.drive = Drive.new(cart)
	var heli := Helicopter.new()
	heli.position = base
	for i in 2:
		var v := Visitor.new()
		v.profile = NpcProfile.new(i)
		v.profile.first_name = ["Paul", "Robert"][i]
		v.display_name = v.first_name + " Smith"
		v.position = base + Vector3(0, 0, 5 - 3 * i)
		Game.medical.cases.append({"guest":v, "by":null, "critical":i == 1})
	medic.drive.speed = 1.0
	print("DRIVE medic moving=",OwnerJobs.action(medic).prompt)
	medic.drive.speed = 0.0
	print("DRIVE medic nearby=",OwnerJobs.action(medic).prompt," air nearby=",OwnerJobs.action(heli).prompt)
	var guest: Visitor = Game.medical.cases[1].guest
	medic.cargo = guest
	heli.cargo = guest
	medic.position = clinic.center() + Vector3(50,0,0)
	heli.position = medic.position
	print("DRIVE carried=",OwnerJobs.action(medic).prompt," air=",OwnerJobs.action(heli).prompt)
	medic.position = clinic.center()
	heli.position = medic.position
	print("DRIVE clinic=",OwnerJobs.action(medic).prompt," air=",OwnerJobs.action(heli).prompt)
	heli.position = base + Vector3(-64,0,-64)
	print("DRIVE pilot=",heli.waiting_call().text)
	heli.position.x = -41
	print("DRIVE mainland=",OwnerJobs.action(heli).prompt)
	medic.cargo = null
	heli.cargo = null
	guest.hidden = true
	medic.position = base
	print("DRIVE minor=",OwnerJobs.action(medic).prompt)
	Game.security.scenes.append({"building":target})
	for offset: Vector3 in [Vector3(30,0,-40), Vector3(-56,0,0), Vector3(0,0,2)]:
		cart.position = target.center() + offset
		cart.drive.speed = 1.0
		print("DRIVE scene=",OwnerJobs.action(cart).prompt)
	cart.drive.speed = 0.0
	print("DRIVE calm=",OwnerJobs.action(cart).prompt)
	var drive := medic.drive
	var nose := drive.length * 0.5
	var width := drive.width * 0.5 + 0.4
	var line := PackedVector2Array([Vector2.ZERO,Vector2(0,6)])
	for at: Vector3 in [Vector3(0,0,nose+0.7),Vector3(0,0,nose-0.51),Vector3(width-0.01,0,4),Vector3(width+0.01,0,4),Vector3(0,0,-3)]:
		drive._gap = INF
		drive._person_on(guest,at,line,width,nose+0.3,true)
		print("DRIVE strip=",at," gap=",drive._gap)
	# Recenter between substeps. Exercise Drive.manual on an unoccupied
	# surface without letting scenery or the length of the strip end the run.
	var spec := Vehicle.new()
	drive.fences = false
	var ci := map.idx_v(map.world_to_cell(base))
	var paving := map.road[ci]
	for type: String in ["ranger", "maintenance", "tour", "bus", "medic", "security", "old_truck"]:
		spec.kind = type
		var buggy := type in ["medic", "security"]
		var top := medic.top_speed() if buggy else spec.top_speed()
		drive.wheelbase = 1.9 if buggy else spec._wheelbase()
		drive.brake = 14.0 if buggy else spec._brake_rate()
		drive.accel = 6.0 if buggy else spec._accel_rate()
		drive.lock = 0.85 if type == "bus" else (0.9 if type == "tour" else 0.8)
		drive.offroad_factor = 1.0 if type in ["tour","old_truck"] else (Medic.OFFROAD_FACTOR if buggy else Vehicle.OFFROAD_FACTOR)
		var curve := []
		for road: int in [1,0]:
			map.road[ci] = road
			drive.speed = 0
			drive.heading = 0
			drive.steer = 0
			drive.traveled = 0
			for i in 360:
				medic.position = base
				drive.manual(1,0,1.0/60.0,top)
				if i == 119:
					curve.append([drive.speed,drive.traveled])
			curve.append(drive.speed)
			drive.speed = 0
			for i in 360:
				medic.position = base
				drive.manual(-1,0,1.0/60.0,top)
			curve.append(drive.speed)
		map.road[ci] = 1
		for pedal: int in [0,-1]:
			drive.speed = drive.accel * 2
			drive.traveled = 0
			var step := 0
			while drive.speed > 1e-6 and step < 360:
				medic.position = base
				drive.manual(pedal,0,1.0/60.0,top)
				step += 1
			curve.append([step,drive.traveled,drive.speed])
		for rate: float in [0.0,3.0,top,-top * 0.4]:
			drive.speed = rate
			drive.heading = 0
			drive.steer = 0
			for i in 60:
				medic.position = base
				drive.speed = rate
				drive.manual(0,1,1.0/60.0,top)
			curve.append([drive.steer,drive.heading])
		print("DRIVE curve ",type,"=",curve)
	map.road[ci] = paving
	spec.free()
	# Rotor start, climb, bank, drift, reverse and approach to a roof.
	heli.position = base
	heli.position.y = heli._floor(base.x,base.z)
	heli._heading = 0.0
	heli._vel = Vector3.ZERO
	heli._roll = 0.0
	heli.rotor = 0.99
	var height := heli.position.y
	heli.steer(1,1,1,1.0/60.0)
	print("DRIVE cold height=",heli.position.y-height," yaw=",heli._heading)
	heli.rotor = 1
	for step in 60:
		heli.steer(0,0,1,1.0/60.0)
	print("DRIVE climb=",heli.position.y-height," vertical=",heli._vel.y)
	for step in 30:
		heli.steer(0,1,0,1.0/60.0)
	print("DRIVE bank=",heli._roll," yaw=",heli._heading)
	heli.position.y += 40
	heli._heading = 0.0
	for rate: int in [1,0,-1]:
		for step in 210:
			heli.position.x = base.x
			heli.position.z = base.z
			heli.steer(rate,0,0,1.0/60.0)
		print("DRIVE flight rate=",rate," forward=",heli._vel.z," tilt=",heli._vel.z/Helicopter.CRUISE_SPEED*0.22," roll=",heli._roll)
	heli.position = clinic.center()
	heli.position.y = heli._floor(heli.position.x,heli.position.z)
	heli._vel = Vector3(0,0,0.5)
	print("DRIVE over clinic=",heli.position.y-heli._ground(heli.position.x,heli.position.z)," landed moving=",heli.landed())
	heli._vel = Vector3.ZERO
	print("DRIVE landed stopped=",heli.landed()," sea=",heli._floor(-5,-5)-Game.WATER_LEVEL)
	heli.position = Vector3(-10,Game.WATER_LEVEL+1,-10)
	for step in 120:
		heli.steer(0,0,-1,1.0/60.0)
	print("DRIVE sea clearance=",heli.position.y-Game.WATER_LEVEL," vertical=",heli._vel.y)
	# Isolate the contextual job selector from automatic dispatch.
	for person in Game.medical.cases:
		person.guest.hidden = true
	var jeep := Vehicle.new()
	jeep.drive = Drive.new(jeep)
	jeep.kind = "tour"
	jeep.home = BuildTool.spawn_building("tour_station", _dry_spot(-2, 7, -2, 7, 1.5))
	var edge_cell := jeep.home.origin + Vector2i.LEFT
	map.add_tracks([edge_cell])
	var platform := map.access_cells(jeep.home, "track")
	if platform.is_empty():
		push_error("No track at the safari station")
		get_tree().quit(1)
		return
	jeep.riders.append(guest)
	for offset: float in [9.01, 9.00]:
		jeep.position = map.cell_center(platform[0]) + Vector3(0, 0, offset)
		print("DRIVE safari ",offset," stopped ",OwnerJobs.action(jeep).get("prompt","none"))
	jeep.drive.speed = 1.0
	print("DRIVE safari moving ",OwnerJobs.action(jeep).get("prompt","none"))
	jeep.riders.clear()
	var spur: Array[Vector2i] = []
	for i in 5:
		spur.append(edge_cell + Vector2i.DOWN * (i + 1))
	map.add_tracks(spur)
	var retrace := map.tour_route(edge_cell)
	map.remove_track(edge_cell)
	print("DRIVE safari interrupted line ",retrace.size()," retraces ",retrace.size() > 3 and retrace[1] == retrace[-2]," missing station ",map.tour_route(edge_cell).size())
	jeep.drive.speed = 0.0
	jeep.home = null
	jeep.kind = "ranger"
	jeep.position = base
	var tame := BuildTool.spawn_dino("edmontosaurus",map.world_to_cell(base))
	var loose := BuildTool.spawn_dino("thescelosaurus",map.world_to_cell(base))
	tame.display_name = "Pen"
	loose.display_name = "Runaway"
	tame.position = base + Vector3(2,0,0)
	tame.loose = false
	loose.loose = true
	for reach: float in [18.01,18.0,8.0]:
		loose.position = base + Vector3(reach,0,0)
		print("DRIVE ranger range=",reach," ",OwnerJobs.action(jeep).get("prompt","none"))
	tame.sick = true
	print("DRIVE ranger sick=",OwnerJobs.action(jeep).prompt)
	tame.sick = false
	tame.spay_wanted = true
	print("DRIVE ranger spay=",OwnerJobs.action(jeep).prompt)
	tame.spay_wanted = false
	tame.position = base + Vector3(80,0,0)
	heli.position = base + Vector3(0,22,0)
	for reach: float in [32.01,32.0,28.0]:
		loose.position = base + Vector3(reach,0,0)
		print("DRIVE air range=",reach," ",OwnerJobs.action(heli).get("prompt","none"))
	loose.position = base + Vector3(7,0,0)
	loose.position.y = 20.0
	loose.state = Dinosaur.State.SLEEP
	for altitude: float in [6.99,7.0,8.5,16.0,16.01]:
		heli.position.y = loose.position.y + altitude
		print("DRIVE sling height=",altitude," ",OwnerJobs.action(heli).get("prompt","none"))
	heli.sling = loose
	for altitude: float in [13.99,14.0,14.01]:
		heli.position.y = heli._ground(heli.position.x,heli.position.z) + altitude
		print("DRIVE release height=",altitude," ",OwnerJobs.action(heli).get("prompt","none"))
	heli.sling = null
	loose.position = base + Vector3(6,0,0)
	print("DRIVE ranger load=",OwnerJobs.action(jeep).get("prompt","none"))
	Jobs.pick_up(loose,jeep)
	print("DRIVE jeep cargo carried=",loose.carried," visible=",loose.visible," passenger=",jeep.carrying == loose)
	Jobs.set_down(loose,map.world_to_cell(base),jeep,true)
	Jobs.pick_up(loose,heli)
	print("DRIVE air cargo carried=",loose.carried," visible=",loose.visible," passenger=",heli.sling == loose)
	heli.position = target.center() + Vector3(0,27,0)
	Game.medical.helis.append(heli)
	var sight := heli.position + Vector3(0,1.5,0)
	var eye := sight + Vector3(45,52,-37)
	print("DRIVE air pick above roof=",build_tool.pick_at(eye,eye.direction_to(sight)) == heli," across sky=",build_tool.pick_at(sight + Vector3.LEFT * 82,Vector3.RIGHT) == heli)
	Game.medical.helis.erase(heli)
	Jobs.set_down(loose,map.world_to_cell(base),heli,true)
	print("DRIVE landed carried=",loose.carried," visible=",loose.visible)
	jeep.kind = "maintenance"
	jeep.position = target.center()
	target.broken = true
	var seam := Vector3i(map.world_to_cell(jeep.position).x,map.world_to_cell(jeep.position).y,0)
	map.damaged[seam] = true
	print("DRIVE maintenance at building=",OwnerJobs.action(jeep).get("prompt","none"))
	target.broken = false
	for reach: float in [7.99,8.0]:
		jeep.position = map.edge_midpoint(seam) + Vector3(reach,0,0)
		print("DRIVE maintenance fence=",reach," ",OwnerJobs.action(jeep).get("prompt","none"))
	map.damaged.erase(seam)
	# Use a separate 16 m strip. All four tires cross a 20 percent
	# crest pitched sideways by 12 percent. Brake on the downhill side.
	var rim := _dry_spot(-5, 6, -5, 6, 1.5)
	for z in range(-4, 5):
		for x in range(-4, 5):
			terrain.heights[terrain._vi(rim.x + x, rim.y + z)] = 10.0 + 0.24 * x - 0.40 * absi(z)
			map.road[map.idx(rim.x + x, rim.y + z)] = 1
	terrain._after_edit(rim.x - 4, rim.y - 4, rim.x + 4, rim.y + 4)
	map.touch()
	jeep.drive.wheelbase = jeep._wheelbase()
	jeep.drive.track = jeep._track()
	for fps: int in [15, 60]:
		jeep._heading = 0.0
		jeep._speed_prev = 8.0
		jeep._pitch = 0.0
		jeep._roll = 0.0
		jeep._pitch_v = 0.0
		jeep._roll_v = 0.0
		var poses := []
		for frame in range(1, 2 * fps + 1):
			var sec := float(frame) / fps
			var brake := clampf(sec - 0.6, 0.0, 0.8)
			jeep._speed = 8.0 - 10.0 * brake
			jeep._yaw_rate = 0.65 if brake > 0 else 0.0
			jeep.position = Vector3(rim.x * Game.CELL, 10.0, rim.y * Game.CELL + 8.0 * minf(sec - 0.6, 0.8) - 5.0 * brake * brake)
			jeep._settle(1.0 / fps)
			if frame * 5 % fps == 0:
				poses.append([jeep.position.y,jeep._pitch,jeep._roll])
		print("DRIVE bank ",fps," ",poses)
	jeep.drive.retire()
	jeep.free()
	Game.security.scenes.clear()
	for c in Game.medical.cases:
		c.guest.free()
	Game.medical.cases.clear()
	medic.drive.retire()
	cart.drive.retire()
	medic.free()
	cart.free()
	heli.free()
	# Keep the reference's listener, loop allocator and actual imported
	# clips, supplying only three controlled vehicle positions.
	Audio.start()
	var motors: Array[Node3D] = []
	Audio._listener.global_position = base
	for dist: float in [1.0, 9.0, 69.9]:
		var emitter := Node3D.new()
		add_child(emitter)
		emitter.global_position = base + Vector3.RIGHT * dist
		Audio.attach_loop(emitter, "engine_truck")
		Audio._emitters[emitter]["vehicle"] = true
		motors.append(emitter)
	Game.speed = 1
	var counts := []
	for scan in 12:
		Audio._assign_loops()
		if scan in [0,8,9,10,11]:
			var audible := 0
			for node in motors:
				if Audio._loop_owner.has(node):
					audible += 1
			counts.append(audible)
	var truck := motors[1]
	truck.position.x -= 1.0
	Audio._assign_loops()
	var slot := Audio._loop_owner.find(truck)
	assert(slot >= 0)
	Game.speed = 0
	for i in 6:
		truck.position.x -= 0.2
		Audio._update_loops(0.05)
	var backing := Audio._loops[slot].pitch_scale
	truck.global_position = base + Vector3.RIGHT * 70.1
	Audio._assign_loops()
	var remote := Audio._loop_owner.has(truck)
	Audio._hush(0.1)
	print("DRIVE loops=", counts, " reverse=", backing, " at70.1=", remote, " after switch=", Audio._emitters.size())
	for node in motors:
		node.free()
	print("DRIVE PROBE PASS")
	get_tree().quit()
