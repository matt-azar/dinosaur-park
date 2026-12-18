# reference.py --probe tools/comparison/basin.gd --marker "BASIN PASS"
# -- --brushtest --seed=12345 --cells=128 --speed=0
	if _frame != 10:
		return
	var shore := Vector2i(45,25)
	var pond := Vector2i(40,24)
	var key := map.idx_v(shore)
	terrain.set_rect_height(Vector2i(26,8),Vector2i(27,27),2)
	terrain.set_rect_height(Vector2i(35,19),Vector2i(10,10),-1)
	for stage: int in 3:
		if stage == 1:
			terrain.set_rect_height(Vector2i(39,0),Vector2i(3,22),-1)
		elif stage == 2:
			terrain.set_rect_height(Vector2i(37,11),Vector2i(7,4),2)
		for loaded: bool in [false,true]:
			if loaded:
				var heights := Marshalls.raw_to_base64(terrain.heights.to_byte_array())
				var records := map.to_dict()
				terrain.load_heights(128,Marshalls.base64_to_raw(heights).to_float32_array())
				map.load_dict(records)
				map.rebuild_all()
			map.ensure_regions()
			var area := int(map.region_of(shore))
			var fresh: PackedInt32Array = map.fresh_shore.get(area,PackedInt32Array())
			var banks: PackedInt32Array = map.region_shore.get(area,PackedInt32Array())
			print("PROBE BASIN stage=",stage," loaded=",loaded," water=",map.is_water(pond)," sea=",map.is_sea(pond)," fresh=",map.is_fresh(pond)," region=",area," park=",banks.has(key)," reserve=",fresh.has(key))
			assert(map.is_water(pond) and map.is_sea(Vector2i(0,0)))
			assert(map.is_sea(pond)==(stage==1) and map.is_fresh(pond)==(stage!=1))
			assert(area>=0 and banks.has(key) and fresh.has(key)==(stage!=1))
	print("BASIN PASS")
	get_tree().quit()
