# Produce one private old-format reserve at 04:00 on its fourth day.
# save_route.py captures the exported text, with no writes outside user://.
	assert(Game.reserve and not Game.in_mission())
	Game.set_speed(0)
	Game.day = 4
	Game.day_time = Game.NIGHT_HOLD
	Game.night_left = 60.0
	var park := SaveSystem.save_new("Night walk")
	assert(not park.is_empty())
	print("SAVE NIGHT ", SaveSystem.head(park)["summary"], " clock ", Game.clock_minutes())
	print("RESERVE_JSON ", SaveSystem.export_text(park).replace("\n", ""))
	print("RESERVE SAVE PASS")
	get_tree().quit()
