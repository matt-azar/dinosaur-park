# reference.py --probe tools/comparison/grade.gd --marker "GRADE PROBE PASS"
# -- --brushtest --cells=128 --speed=0
	if _frame != 10:
		return
	var terrain := Game.terrain
	var center := Vector2(45,38)
	terrain.set_rect_height(Vector2i(32,27),Vector2i(61,41),2.0)
	build_tool.set_tool("raise")
	var prices: Array[int] = []
	for step: int in 11:
		build_tool.terrain_size = step
		prices.append(build_tool.brush_cost())
	print("GRADE units=",Game.CELL," costs=",prices)
	for at: Vector2 in [center,center+Vector2(0.5,0.5)]:
		for kind: String in ["raise","lower","flatten","pond"]:
			terrain.set_rect_height(Vector2i(35,28), Vector2i(23,23),2.0)
			build_tool.set_tool(kind)
			build_tool._hover_valid = true
			build_tool._hover_point = Vector3(at.x*Game.CELL,2,at.y*Game.CELL)
			build_tool._flatten_target = 1.0
			build_tool.terrain_size = 2
			var cash := Game.money
			build_tool._apply_brush()
			print("GRADE ",at," ",kind," h=",terrain.vh(45,38)," edge=",terrain.vh(47,38)," cost=",cash-Game.money," radius=",build_tool.brush_radius())
	terrain.set_rect_height(Vector2i(35,28),Vector2i(23,23),2.0)
	build_tool.set_tool("flatten")
	build_tool._hover_valid = true
	build_tool._hover_point = Vector3(90,2,76)
	build_tool._flatten_target = 1.998
	var nearly := Game.money
	build_tool._apply_brush()
	print("GRADE sub3mm=",terrain.vh(45,38)," charged=",nearly-Game.money)
	build_tool.set_tool("pond")
	build_tool.terrain_size = 5
	for row: int in 4:
		var c := Vector2i(39+row*14,57)
		terrain.set_rect_height(c-Vector2i(6,6),Vector2i(12,12),2.0)
		match row:
			0: BuildTool.spawn_dino("edmontosaurus",c)
			1: Game.livestock.release_grown("goat",c)
			2:
				var v := Visitor.new()
				v.setup(c,Game.next_visitor_number(),"Adult")
				Game.entities.add_child(v)
				Game.visitors.append(v)
				v.position = map.cell_center(c)
				v.state = Visitor.S.WALK
				v.plan = "stroll"
			3:
				map.bridge[map.idx_v(c)] = 1
				map.touch()
		var locked := map.is_vertex_locked(c.x,c.y)
		build_tool._hover_point = map.cell_center(c)
		var before := Game.money
		for stroke: int in 8:
			build_tool._hover_valid = true
			build_tool._apply_brush()
		print("GRADE ",["dino","goat","guest","deck"][row]," locked=",locked," wet=",map.is_water(c)," h=",terrain.cell_height(c)," two cells away=",terrain.cell_height(c+Vector2i(2,0))," cost=",before-Game.money)
	print("GRADE PROBE PASS")
	get_tree().quit()
