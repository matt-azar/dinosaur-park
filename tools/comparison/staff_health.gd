# Run with reference.py on a new blank park. Keep the simulation paused
# while varying just the world distance in Medical.report and _dispatch.
	if _frame != 10:
		return
	Game.research.unlock_all()
	Game.terrain.blend_rect(Rect2i(44, 18, 39, 20), 1.8, 5.0)
	Game.map.add_paths(_line(Vector2i(48, 28), Vector2i(75, 28)))
	var clinic := BuildTool.spawn_building("first_aid", Vector2i(50, 28 - Building.footprint("first_aid", 0).y))
	var pad := BuildTool.spawn_building("helipad", Vector2i(65, 22))
	Game.map.ensure_regions()
	var med := Game.medical
	med._sync()
	assert(med.medics.size() == 1 and med.helis.size() == 1)
	var buggy := med.medics[0]
	var heli := med.helis[0]
	assert(heli.home == pad and buggy.home == clinic)
	var test = _test_script("guest_tests").new(self, {})
	var guest: Visitor = test._spawn_guest_at(Vector2i(52, 28))
	var witness: Visitor = test._spawn_guest_at(Vector2i(54, 28))
	test.free()
	assert(med._nearest_free_medic(clinic.center() + 180.0 * Vector3.RIGHT) == buggy)
	assert(med._nearest_free_medic(clinic.center() + 180.001 * Vector3.RIGHT) == null)
	assert(med._nearest_free_medic(clinic.center() + 180.0 * Vector3.RIGHT + Vector3.UP) == null)
	print("MEDICAL clinic coverage 180=yes 180.001=no 180 plus 1 vertical=no")
	for kind in Medical.KINDS:
		guest.position = clinic.center() + 36 * Vector3.RIGHT
		witness.position = guest.position + 20 * Vector3.UP
		buggy.position = guest.position + 75 * Vector3.RIGHT
		heli.position = guest.position
		med.report(guest, kind)
		var c := med.case_of(guest)
		assert(c.by == buggy and c.witnesses.is_empty())
		var label := med.case_text(guest)
		assert(label.contains(buggy.display_name) and label.contains(String(Medical.KINDS[kind][0])))
		assert(float(c.left) == (90.0 if bool(c.critical) else 150.0))
		print("MEDICAL ", kind, " ", label)
		buggy._finish()
		med.cases.clear()
	guest.position = clinic.center() + 75.1 * Vector3.RIGHT
	witness.position = guest.position + 19.999 * Vector3.UP
	buggy.position = clinic.center()
	heli.position = guest.position
	med.report(guest, "heart")
	var urgent := med.case_of(guest)
	assert(urgent.by == heli and urgent.witnesses.has(witness))
	print("MEDICAL airborne ", med.case_text(guest))
	med.reached(urgent, heli)
	assert(med.case_text(guest).contains("Help has arrived."))
	heli._drop_task()
	med.cases.clear()
	heli.position.y += 30
	med.report(guest, "heart")
	assert(med.case_of(guest).by == buggy)
	buggy._finish()
	med.cases.clear()
	guest.position = Game.map.cell_center(Vector2i(52, 28))
	var run := guest.position.distance_squared_to(clinic.center())
	guest.position.y += sqrt(35.99 * 35.99 - run)
	med.report(guest, "fall")
	assert(med.case_of(guest).by == clinic)
	print("MEDICAL walk 35.99=yes 36=no ", med.case_text(guest))
	# The original refreshes a lost walk, then chooses its air destination
	# once at loading. The replacement must also handle a later demolition.
	var patient := med.case_of(guest)
	guest.emergency = "fall"
	patient.left = 112.0
	clinic.broken = true
	guest._lost_way()
	assert(patient.by == heli and patient.left == 112.0)
	clinic.broken = false
	med.reached(patient, heli)
	heli.phase = "load"
	heli._timer = 0.1
	heli._work_case(0.2)
	assert(heli.cargo == guest and patient.to == "clinic")
	Game.buildings.erase(clinic)
	heli._work_case(0.2)
	assert(heli.cargo == guest and patient.to == "clinic")
	print("MEDICAL redispatch with ", patient.left, " seconds. Lost destination in flight still ", patient.to)
	heli.cargo = null
	heli.phase = "load"
	heli._timer = 0.1
	heli._work_case(0.2)
	assert(heli.cargo == guest and patient.to == "mainland")
	Game.buildings.append(clinic)
	print("MEDICAL destination lost before loading ", patient.to)
	print("MEDICAL PROBE PASS")
	get_tree().quit()
