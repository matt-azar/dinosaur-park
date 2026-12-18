# Inject in _slot_test and run each mode with --slottest. Do not use player files.
	var name := "park"
	if not _mission_id.is_empty():
		name = "mission"
	elif Game.reserve:
		name = "reserve"
	elif Game.exercise != null:
		name = "exercise"
	var allowed := Game.has(&"saving")
	var wrote := SaveSystem.save_current()
	var quick := SaveSystem.save(SaveSystem.QUICK)
	var auto := SaveSystem.autosave()
	SaveSystem.settle()
	var list := SaveSystem.list()
	print("SAVE MODE ", name, " allowed ", allowed, " money ", Game.has(&"money"), " guests ", Game.has(&"guests"), " all research ", Game.has(&"all_research"), " manual ", wrote, " quick ", quick, " auto ", auto, " listed ", list.size(), " current ", SaveSystem.current)
	for row: Dictionary in list:
		print("SAVE ENTRY ", row["name"], " ", row["summary"])
	assert(allowed == wrote and wrote == quick and quick == auto)
	assert(list.size() == (3 if allowed else 0))
	print("MODE PROBE PASS")
	get_tree().quit()
