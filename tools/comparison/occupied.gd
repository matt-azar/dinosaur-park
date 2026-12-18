# reference.py --probe tools/comparison/occupied.gd --marker "VACATE PROBE PASS"
# -- --demo --speed=0 --brushtest
	if _frame != 10:
		return
	var pl := Game.player
	if rig.mode == "orbit":
		rig.cycle_mode()
	for kind: String in ["restroom","viewing_platform"]:
		var lot: Building
		for b in Game.buildings:
			if b.type == kind and not map.access_cells(b,"visitor").is_empty():
				lot=b
				break
		if lot == null:
			push_error("No accessible "+kind)
			break
		var entrance: Vector2i = map.access_cells(lot,"visitor")[0]
		pl.cancel_busy()
		pl.position = map.cell_center(entrance)
		if kind == "viewing_platform":
			pl.walk_deck(lot)
		else:
			pl.enter(lot)
		var state := pl.busy
		var why := BuildTool.move_problem(lot)
		var price := int(lot.data["cost"])
		var before := Game.money
		build_tool.set_tool("bulldoze")
		build_tool.paint_size = 0
		build_tool._hover_cell = lot.origin
		build_tool._hover_valid = true
		build_tool._hover_point = map.cell_center(lot.origin)
		build_tool._paint(true)
		var free := not Game.buildings.has(lot) and pl.busy == "" and not Game.indoors
		print("PROBE VACATE ",kind," entered=",state," move=",why," left=",free," refund=",Game.money-before," price=",price," distance=",map.cell_center(entrance).distance_to(pl.position))
		if state == "" or why == "" or not free or (Game.money-before)*2 != price:
			push_error("Unexpected occupied removal")
			break
	print("VACATE PROBE PASS")
	get_tree().quit()
