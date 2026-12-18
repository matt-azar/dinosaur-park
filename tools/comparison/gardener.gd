# Replay with reference.py --method _brush_test --probe tools/comparison/gardener.gd
# --marker "GARDENER PROBE PASS" -- --brushtest --speed=0 --cells=128
	if _frame != 10:
		return
	Game.terrain.set_rect_height(Vector2i(32,27), Vector2i(62,51),2.0)
	for z in range(29,74):
		for x in range(35,90):
			var c := Vector2i(x,z)
			var i := map.idx_v(c)
			assert(map.building_at(c) == null)
			map.road[i] = 0
			map.water[i] = 0
			map.path[i] = 0
			map.track[i] = 0
			map.bridge[i] = 0
			map.tree[i] = 0
			map.rock[i] = 0
	map.touch()
	var b := build_tool
	var center := Vector2i(45,40)
	b._hover_valid = true
	b._hover_cell = center
	for variant: String in ["", "giant"]:
		b.set_tool("tree",variant)
		for stroke: int in 2:
			b._tree_stroke = stroke
			var sites: Array[int] = []
			for radius: int in 7:
				b.paint_size = radius
				var cells := b.tree_plan()
				var signature := 0
				for c in cells:
					signature = (signature * 257 + c.x + 128*c.y) % 2147483647
				sites.append(cells.size())
				sites.append(signature)
			print("SCATTER ",variant," n=",stroke," price=",b.tree_cost()," marks=",sites)
	b.set_tool("tree")
	b.paint_size = 4
	b._tree_stroke = 0
	Game.money = 50000
	b._on_press(false)
	print("SCATTER spent=",50000-Game.money," repeat=",b.tree_plan().size())
	b._on_release()
	print("SCATTER next=",b.tree_plan().size())
	b.set_tool("tree","giant")
	var giant := Vector2i(76,60)
	assert(map.add_tree(giant,false,ParkMap.TREE_GIANT))
	for radius: int in [0,1]:
		b.paint_size = radius
		var nearby: Array[bool] = []
		for offset: int in range(1,7):
			b._hover_cell = giant + Vector2i(offset,0)
			nearby.append(map.can_place_tree(b._hover_cell, ParkMap.TREE_GIANT) and (radius == 0 or not map.giant_near(b._hover_cell, BuildTool.GIANT_PATCH_GAP)))
		print("GIANTS size=",radius," allow=",nearby)
	b.set_tool("rock")
	b.rock_shape = -1
	for size: int in 8:
		var c := Vector2i(63+size,37)
		var kind := b.rock_shape_at(c)
		assert(map.add_rock(c,kind,size))
		print("ROCK ",size," shape=",kind," price=",Rocks.cost(size)," width=",Rocks.width(size)," stored=",Rocks.shape_of(map.rock[map.idx_v(c)]))
	for terrain: float in [2.49,2.50,2.51,5.0]:
		var pos := Vector2i(57,64)
		Game.terrain.set_rect_height(pos-Vector2i.ONE,Vector2i(4,4),2.0)
		Game.terrain.set_rect_height(pos+Vector2i.ONE,Vector2i.ONE,2.0+terrain)
		map.touch()
		b.set_tool("tree")
		b.paint_size = 0
		b._hover_cell = pos
		var rock_ok := map.can_place_rock(pos)
		var cost_before := Game.money
		b._on_press(false)
		b._on_release()
		print("SLOPE ",Game.terrain.cell_slope(pos)," planted=",map.tree[map.idx_v(pos)]," cost=",cost_before-Game.money," rock=",rock_ok)
		map.remove_tree(pos)
	b.set_tool("path")
	for width: int in range(1,5):
		b.path_width = width
		for pair: Array in [[Vector2i(52,45),Vector2i(59,48)],[Vector2i(59,48),Vector2i(52,45)]]:
			var cells := b._drag_cells(pair[0],pair[1])
			var footprint := 0
			for c in cells:
				footprint += c.x + 128*c.y
			print("PATH ",width," n=",cells.size()," sum=",footprint)
	for ends: Array in [[Vector2i(2,3),Vector2i(5,6)],[Vector2i(5,6),Vector2i(2,3)],[Vector2i(6,6),Vector2i(6,7)],[Vector2i(127,127),Vector2i(131,127)]]:
		print("FENCE ",map.fence_line_edges(ends[0],ends[1]))
	print("GARDENER PROBE PASS")
	get_tree().quit()
