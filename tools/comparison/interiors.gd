# Replace _interior_test for a measured second run alongside INTERIORTEST.
# Use the real room layout, collision query, customer paths and poses.
	var pl := Game.player
	rig.cycle_mode()
	var layouts := {}
	var walked := {}
	for b: Building in Game.buildings.duplicate():
		if not Interior.has_room(b):
			continue
		pl.enter(b)
		var inside := pl.inside as Interior
		assert(inside != null)
		layouts[inside.key] = true
		var open := 0
		var off_edges := 0
		for iz in range(ceili(inside.half.y * 10)):
			for ix in range(ceili(inside.half.x * 10)):
				var pt := Vector3(ix * 0.2 + 0.1 - inside.half.x, 0, iz * 0.2 + 0.1 - inside.half.y)
				open += int(inside.can_stand(inside.position + pt))
				# Repeat away from exact 30 cm wall and furniture boundaries.
				off_edges += int(inside.can_stand(inside.position + pt + Vector3(0.003, 0, 0.007)))
		print("OFF_EDGES ", inside.key, " ", off_edges)
		var seats := {}
		for place in inside.places:
			seats[place.pose] = seats.get(place.pose, 0) + 1
		print("INTERIOR ", b.type, " ", inside.key, " size ", inside.half * 2, " height ", inside.height,
				" walkable ", open, " blocks ", inside._blocks.size(), " places ", seats,
				" posts ", inside.staff.size(), " actions ", inside.uses.size(),
				" lights ", inside.find_children("*", "Light3D", true, false).size())
		if inside.key in ["restaurant","lobby","clinic","museum"] and not walked.has(inside.key):
			walked[inside.key] = true
			var g := inside._guests
			var service := "meal"
			if inside.key == "clinic":
				service = "first_aid"
			if inside.key == "museum":
				service = "museum"
			for age in ["Adult", "Child"]:
				var guest := Visitor.new()
				guest.setup(map.entrance_cell, Game.next_visitor_number(), age, "Jones", "Local", "m")
				guest.scale_factor = 1.0 if age == "Adult" else 0.7
				g._allocate(guest, service, false)
				var id := guest.get_instance_id()
				assert(g._bodies.has(id))
				var item: Dictionary = g._bodies[id]
				var xyz := (item.walker as Node3D).position
				Game.speed = 0
				g._process(0.5)
				assert(item.dist == 0.0 and xyz == item.walker.position)
				Game.speed = 1
				g._process(0.25)
				var first: float = item.dist
				Game.speed = 4
				g._process(0.25)
				assert(is_equal_approx(item.dist, first * 2) or item.stage == "stay")
				var ticks := 0
				while item.stage == "in" and ticks < 1000:
					g._process(1.0 / 30)
					ticks += 1
				assert(item.stage == "stay")
				print("CUSTOMER ", inside.key, " ", age, " scale ", guest.scale_factor, " travel ", item.length,
						" quarter ", first, " steps/m ", Gait.cadence(0.75, guest.scale_factor)/PI,
						" pose ", item.pose, " target ", item.at, " walker ", item.walker.position, " dwell ", item.stay)
				item.stay = 0.0
				for i in 1000:
					g._process(1.0/30)
					if not g._bodies.has(id): break
				assert(not g._bodies.has(id))
				guest.free()
			Game.speed = 1
		if inside.key == "clinic":
			var nurse: Employee = inside.staff[0]
			var old: Vector3 = pl.global_position
			var home := nurse.rotation.y
			pl.global_position = nurse.global_position + Vector3(sin(home + 2.7), 0, cos(home + 2.7))
			nurse._process(0.125)
			var midway := angle_difference(home, nurse.rotation.y)
			nurse._process(0.25)
			var turn := angle_difference(home, nurse.rotation.y)
			pl.global_position += Vector3(6, 0, 0)
			nurse._process(0.25)
			print("NURSE ", nurse.display_name, " turn ", midway, " ", turn, " away ", angle_difference(nurse.rotation.y, home))
			pl.global_position = old
		if inside.key in ["hatchery", "lab"]:
			var previous := Game.research
			var study := Research.new()
			Game.research = study
			for count in [0, 1, 3, 4, 8, 11]:
				study.fossils["edmontosaurus"] = count
				study.eggs.clear()
				study.hatchlings.clear()
				for j in count:
					study.eggs.append({"species":"edmontosaurus", "left":1.0})
					study.hatchlings.append("edmontosaurus")
				var fixture := Interior.open(b)
				var vertices := 0
				for piece in fixture.get_children():
					if piece is MeshInstance3D and piece.mesh != null:
						for surface in piece.mesh.get_surface_count():
							vertices += piece.mesh.surface_get_array_len(surface)
				print("SAMPLE ", inside.key, " ", count, " vertices ", vertices)
				fixture.free()
			Game.research = previous
			study.free()
		pl.leave_building()
	assert(walked.size() == 4)
	print("INTERIORS PROBE PASS ", layouts.size(), " layouts")
	get_tree().quit()
