# Run with --demo --slottest. Only the private test project receives these slots.
	SaveSystem.current = ""
	for raw: String in ["Slot Test: Alpha!", "Slot Test: Alpha!", "  Fern  Bay / Río!   ", "fern  bay / RÍO!", "A\\B / C", "0123456789012345678901234567890123456789overflow", "", "quick", "autosave"]:
		var slot := SaveSystem.save_new(raw)
		if slot.is_empty():
			push_error("Save failed")
			break
		var name := SaveSystem.name_of(slot)
		var exported := SaveSystem.export_text(slot)
		var valid := SaveSystem.import_problem(exported).is_empty()
		print("PROBE SAVE ",JSON.stringify([raw, name, SaveSystem.export_name(slot),valid]))
	print("SLOT PROBE PASS")
	get_tree().quit()
