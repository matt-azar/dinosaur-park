# reference.py --title --probe tools/comparison/seed.gd --method _test
# --marker "SEED PROBE PASS" -- --title --titletest
	_toggle_new()
	if _seed_box == null or _preview == null:
		push_error("Missing seed controls")
		get_tree().quit()
		return
	for raw: String in ["0", "", "999999999", "1234567890", "18446744073709551616", "12abc", "000009"]:
		_set_seed(42)
		_seed_box.text = raw
		var field := _seed_box.text
		_take_seed_text()
		print("PROBE SEED ",JSON.stringify([raw,field,_seed,_seed_box.text]))
	_set_seed(-1)
	var low := _seed
	_set_seed(SEED_MOST+1)
	print("PROBE STEP ",JSON.stringify([low,_seed]))
	for i: int in 1000:
		var candidate := _random_seed()
		if candidate < 1 or candidate > 999999:
			push_error("Out of bounds")
			get_tree().quit()
			return
	print("SEED PROBE PASS")
	get_tree().quit()
