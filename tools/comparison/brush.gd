# Inserted into the 0.3.1 main scene in a disposable copy.
# Only the --brushtest entry point changes. Run the standard brush test separately.
	if _frame != 10:
		return
	for z in range(30, 60):
		for x in range(35, 85):
			var i := map.idx_v(Vector2i(x,z))
			assert(map.building_at(Vector2i(x,z)) == null)
			map.road[i] = 0
			map.water[i] = 0
			map.path[i] = 0
			map.track[i] = 0
			map.bridge[i] = 0
			map.tree[i] = 0
	map.touch()
	build_tool.set_tool("tree")
	build_tool._hover_valid = true
	build_tool._hover_cell = Vector2i(45,40)
	build_tool.paint_size = 4
	print("PROBE circle=",build_tool._paint_cells().size()," corner=",build_tool._paint_cells().has(Vector2i(41,36)))
	build_tool.paint_size = 1
	Game.money = 50
	var cells := build_tool.tree_plan()
	build_tool._paint(true)
	var planted: Array[Vector2i] = []
	for c in cells:
		if map.tree[map.idx_v(c)] != 0:
			planted.append(c)
	print("PROBE trees=",cells.size()," planted=",planted," cash=",Game.money)
	# At the top of the circle the brush first touches block 16.
	# Block 15 sits farther left and enters on the following row.
	build_tool.set_tool("grass")
	build_tool._hover_valid = true
	build_tool._hover_cell = Vector2i(66,38)
	build_tool.paint_size = 5
	Game.livestock.set_patch(Vector2i(15,8),0.5)
	Game.livestock.set_patch(Vector2i(16,8),0.5)
	Game.money = Game.COST_GRASS
	print("PROBE patch order=",build_tool.grass_plan())
	build_tool._paint(true)
	print("PROBE grass left=",Game.livestock.patch_left(Vector2i(15,8))," center=",Game.livestock.patch_left(Vector2i(16,8))," cash=",Game.money)
	Game.money = 10000
	map.add_paths([Vector2i(62,39),Vector2i(62,40),Vector2i(62,41)])
	build_tool.set_tool("fence")
	build_tool._drag_vertex = Vector2i(60,40)
	build_tool._hover_vertex = Vector2i(65,40)
	var before := Game.money
	build_tool._commit_fence()
	print("PROBE path-fence paid=",before-Game.money," middle=",map.edge_hp(Vector3i(62,40,0))," path=",map.path[map.idx_v(Vector2i(62,40))])
	map.water[map.idx_v(Vector2i(62,45))] = 1
	map.touch()
	map.add_bridge([Vector2i(62,45)], ParkMap.BRIDGE_FOOT, [], 1)
	build_tool._drag_vertex = Vector2i(60,45)
	build_tool._hover_vertex = Vector2i(65,45)
	before = Game.money
	build_tool._commit_fence()
	print("PROBE mixed-fence paid=",before-Game.money," left=",map.edge_hp(Vector3i(60,45,0))," middle=",map.edge_hp(Vector3i(62,45,0))," right=",map.edge_hp(Vector3i(64,45,0)))
	for z in range(50,55):
		var vs: Array[Vector2i] = [Vector2i(55,z)]
		Game.terrain.set_corners(vs, float(z-49))
	var span: Array[Vector2i] = [Vector2i(55,50), Vector2i(55,51), Vector2i(55,52), Vector2i(55,53)]
	map._level_banks(span,false,55,55)
	map.touch()
	print("PROBE leveled=", [Game.terrain.vh(55,50),Game.terrain.vh(55,51),Game.terrain.vh(55,52),Game.terrain.vh(55,53),Game.terrain.vh(55,54)])
	print("BRUSH PROBE PASS")
	get_tree().quit()
