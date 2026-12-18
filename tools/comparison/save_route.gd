# Replace _slot_test in an isolated 0.3.1 project. Stage is deliberately held
# outside the game scene. Each transition reloads the real scene and its park.
	var stage := int(Engine.get_meta("route_stage", 0))
	Engine.set_meta("route_stage", stage + 1)
	Game.set_speed(0)
	if stage == 0:
		assert(SaveSystem.list().is_empty() and SaveSystem.latest().is_empty())
		var own := SaveSystem.park_id
		Engine.set_meta("park_a", own)
		Game.money = 123456
		assert(SaveSystem.autosave())
		SaveSystem.settle()
		print("SAVE unnamed ", SaveSystem.name_of(SaveSystem.AUTO))
		assert(SaveSystem.save_current())
		var first := SaveSystem.current
		var middle := SaveSystem.save_new("")
		var third := SaveSystem.save_new("")
		var names := [SaveSystem.name_of(first), SaveSystem.name_of(middle), SaveSystem.name_of(third)]
		SaveSystem.delete(middle)
		var other := SaveSystem.save_new("")
		names.append(SaveSystem.name_of(other))
		print("SAVE blank ", names)
		assert(names == ["My park", "My park 2", "My park 3", "My park 2"])
		for slot: String in [first, third, other]:
			SaveSystem.delete(slot)
		var a := SaveSystem.save_new("Fern Bay")
		assert(SaveSystem.save(SaveSystem.QUICK))
		assert(int(SaveSystem.read(a)["game"]["money"]) == 123456)
		Engine.set_meta("file_a", a)
		print("SAVE first ", SaveSystem.name_of(a), " ", SaveSystem.head(a)["summary"])
		SaveSystem.new_park(get_tree())
		return
	if stage == 1:
		assert(SaveSystem.park_id != String(Engine.get_meta("park_a")) and SaveSystem.current == "")
		Game.money = 234567
		var b := SaveSystem.save_new("fern bay")
		Engine.set_meta("file_b", b)
		Engine.set_meta("park_b", SaveSystem.park_id)
		assert(SaveSystem.name_of(b) == "fern bay 2")
		# Sorting is by whole seconds and then by filename.
		OS.delay_msec(1050)
		assert(SaveSystem.save(SaveSystem.QUICK))
		assert(SaveSystem.latest()["slot"] == SaveSystem.QUICK)
		print("SAVE second ", SaveSystem.name_of(b), " quick ", SaveSystem.latest()["data"]["summary"])
		Game.set_speed(4)
		Game.day_time = 0.999999
		Game.sim_tick(Game.sim_dt(1.0 / 60))
		Game.set_speed(0)
		assert(Game.day == 2)
		# auto_wanted deliberately excludes headless checks. Invoke the same save
		# action explicitly after the real midnight transition.
		OS.delay_msec(1050)
		assert(SaveSystem.autosave())
		SaveSystem.settle()
		var last := SaveSystem.latest()
		assert(last["slot"] == SaveSystem.AUTO)
		print("SAVE end ", SaveSystem.name_of(SaveSystem.AUTO), " ", last["data"]["summary"], " file count ", SaveSystem.list().size())
		Engine.set_meta("balance", Game.money)
		Engine.set_meta("population", Game.alive_dinosaurs())
		Game.pending_load = SaveSystem.latest()["data"]
		Loading.reload(get_tree())
		return
	if stage == 2:
		var a := String(Engine.get_meta("file_a"))
		var b := String(Engine.get_meta("file_b"))
		print("SAVE continued ", SaveSystem.current, " ", Game.day, " ", Game.money, " ", Game.alive_dinosaurs())
		assert(SaveSystem.current == b and Game.day == 2)
		assert(SaveSystem.park_id == String(Engine.get_meta("park_b")))
		assert(int(Engine.get_meta("balance")) == Game.money and int(Engine.get_meta("population")) == Game.alive_dinosaurs())
		assert(int(SaveSystem.read(a)["game"]["money"]) == 123456)
		var out := SaveSystem.export_text(SaveSystem.AUTO)
		var imported := SaveSystem.import_text(out)
		assert(not imported.is_empty() and SaveSystem.current == b)
		var saved := SaveSystem.read(imported)
		print("SAVE exported ", SaveSystem.export_name(SaveSystem.AUTO), " imported ", SaveSystem.name_of(imported), " day ", saved["game"]["day"])
		var date := int(Time.get_unix_time_from_system())
		var bias := int(Time.get_time_zone_from_system()["bias"]) * 60
		var midnight := date - (date + bias) % 86400
		print("SAVE dates ", [SaveSystem.when(midnight - 1), SaveSystem.when(midnight), SaveSystem.when(midnight + 86399), SaveSystem.when(946684800 - bias), SaveSystem.when(0)])
		print("SAVE refused ", [SaveSystem.import_problem("{"), SaveSystem.import_problem('{"version":999,"summary":"bad"}'), SaveSystem.import_problem('{"version":10,"summary":"bad"}')])
		var legacy := JSON.parse_string(out) as Dictionary
		legacy["version"] = 2
		legacy["game"]["entrance_fee"] = 19
		legacy["manager"]["posted"] = {"water": 0.0}
		var upgraded := SaveSystem._parse(JSON.stringify(legacy), "oldpark")
		assert(int(upgraded["game"]["entrance_fee"]) == 57)
		print("SAVE v2 ", upgraded["version"], " advice ", upgraded["manager"]["posted"]["water"], " ticket ", upgraded["game"]["entrance_fee"], " buildings ", upgraded["buildings"].size(), " animals ", upgraded["dinosaurs"].size())
		var list_before := SaveSystem.list()
		print("SAVE list ", list_before.map(func(row: Dictionary) -> String: return row["name"]))
		OS.delay_msec(1050)
		assert(SaveSystem.save(SaveSystem.QUICK))
		SaveSystem.forget_latest()
		assert(SaveSystem.latest()["slot"] == SaveSystem.QUICK)
		SaveSystem.forget_latest()
		# Keep the valid list header and make only the disposable payload invalid.
		var text := SaveSystem.export_text(SaveSystem.QUICK)
		var f := FileAccess.open(SaveSystem.path(SaveSystem.QUICK), FileAccess.WRITE)
		f.store_string(text.substr(0, text.find("\n") + 1) + '"version":999}')
		f.close()
		var fallback := SaveSystem.latest()
		assert(not fallback.is_empty() and fallback["slot"] != SaveSystem.QUICK)
		print("SAVE broken newest fell back to ", fallback["slot"], " ", fallback["data"]["summary"])
		assert(SaveSystem.load_slot(String(fallback["slot"]), get_tree()))
		return
	assert(stage == 3)
	print("SAVE recovered ", SaveSystem.current, " ", Game.day, " ", Game.money)
	assert(Game.day == 2 and int(Engine.get_meta("balance")) == Game.money)
	print("SAVE ROUTE PASS")
	get_tree().quit()
