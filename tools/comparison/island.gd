# reference.py --probe tools/comparison/island.gd --method _brush_test
# --marker "ISLAND PASS" -- --brushtest --speed=0 --seed=7 --cells=128
# The paired island.py reader uses the same cell order for both engines.
	if _frame != 10:
		return
	var path := OS.get_environment("PARK_SURVEY_PATH")
	assert(not path.is_empty())
	var out := FileAccess.open(path,FileAccess.WRITE)
	assert(out != null)
	var n := int(map.n)
	var stride := n+1
	assert(terrain.heights.size()==stride*stride)
	assert(terrain.cell==2.0 and Game.WATER_LEVEL==0)
	var drift := 0.0
	for z: int in range(1,n,5):
		for x: int in range(1,n,5):
			var actual := float(terrain.height_at(x*2.0,z*2.0))
			drift = maxf(drift,absf(actual-terrain.heights[z*stride+x]))
	out.store_buffer(terrain.heights.to_byte_array())
	map.ensure_regions()
	assert(map.sea.size()==n*n)
	var tags := PackedByteArray()
	tags.resize(n*n)
	for i: int in n*n:
		tags[i] = (1 if map.water[i] else 0) + (2 if map.sea[i] else 0) + (4 if map.tree[i] else 0) + (8 if map.tree[i]==ParkMap.TREE_GIANT else 0) + (16 if map.rock[i] else 0)
	out.store_buffer(tags)
	out.close()
	print("ISLAND cells=",n," meters=",n*terrain.cell," landing=",LANDING," height_bytes=",terrain.heights.to_byte_array().size()," drift=",drift)
	assert(drift<0.001)
	print("ISLAND PASS")
	get_tree().quit()
