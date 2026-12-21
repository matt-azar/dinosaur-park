# reference.py --title --probe tools/comparison/options.gd --method _test
# --marker "OPTIONS PROBE PASS" -- --title --titletest
	for index: int in 4:
		Settings.apply_preset(index)
		var target: Dictionary = Settings.PRESETS[index]
		for key: String in ["shadows", "effects", "water", "detail"]:
			Settings.set_value(key, 1 if int(target[key]) == 0 else 0)
			assert(Settings.preset == Settings.CUSTOM)
			for other: String in target:
				if key != other:
					assert(is_equal_approx(float(Settings.get(other)), float(target[other])))
			Settings.set_value(key, target[key])
			assert(Settings.preset == index)
		Settings.set_value("night_light", 3)
		var file := ConfigFile.new()
		assert(file.load(Settings.PATH) == OK)
		assert(file.get_value("graphics", "preset", -1) == index)
		print("OPTIONS PROBE preset=", index, " stored=", file.get_value("graphics", "preset"), " details=", JSON.stringify(target))
	var remap := {"use": KEY_F6, "walk_mode": KEY_F7, "stats": KEY_F8, "quick_save": KEY_F10}
	for key: String in remap:
		assert(Keys.bind(key, remap[key]))
		print("OPTIONS PROBE ", key, "=", Keys.short(key))
		assert(Keys.hit(remap[key], key))
	Keys.reset_all()
	print("OPTIONS PROBE PASS")
	get_tree().quit()
