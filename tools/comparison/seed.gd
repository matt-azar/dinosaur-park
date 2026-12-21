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
	# The earlier requests can already be on the worker when we change
	# both controls. Wait for the last one, then check the painted relief.
	for i: int in 3:
		Settings.set_value("map_size", 2-i)
		_set_seed(142729+i)
	while _preview.busy:
		await get_tree().process_frame
	assert(_preview._result_seed == 142731 and _preview._result_cells == 128)
	var generated := Terrain.new()
	generated.generate(128,142731)
	assert(_preview._result == generated.heights)
	var pixels := _preview.texture
	assert(pixels != null and pixels.get_width()==128 and pixels.get_height()==128)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(_preview._result.to_byte_array())
	print("PROBE PREVIEW vertices=",_preview._result.size()," pixels=",pixels.get_width()*pixels.get_height()," heights=",digest.finish().hex_encode())
	generated.free()
	print("SEED PROBE PASS")
	get_tree().quit()
