# reference.py --probe tools/comparison/tunnel.gd --marker "TUNNEL PROBE PASS"
# -- --brushtest --cells=128 --speed=0
	if _frame != 10:
		return
	var terrain := Game.terrain
	terrain.set_rect_height(Vector2i(44,5),Vector2i(40,49),2.0)
	build_tool.set_tool("pond")
	build_tool._hover_valid = true
	build_tool._hover_point = Vector3(52.5*Game.CELL,2,38.0*Game.CELL)
	build_tool.terrain_size = 3
	Game.money = 1000000
	for i in 8:
		build_tool._apply_brush()
	var hut := BuildTool.spawn_building("dome_entrance", Vector2i(52,26),2)
	var dome := BuildTool.spawn_building("viewing_dome", Vector2i(51,47))
	hut.dome_at = dome.origin
	var tunnel := Tunnel.of(hut)
	assert(tunnel != null and tunnel.way != null)
	var way := tunnel.way
	var grade := 0.0
	var wet := 0
	for i in range(4, way.pts.size()-2):
		var a := way.pts[i-1]
		var b := way.pts[i]
		var d := b-a
		grade = maxf(grade,absf(d.y) / Vector2(d.x,d.z).length())
		if terrain.height_at(b.x,b.z)<0.0:
			wet+=1
	print("TUNNEL PROBE wet=",wet," grade=",grade," length=",way.length," stations=",way.pts.size()," triangles=",tunnel._mesh.mesh.get_faces().size()/3)
	for f in [0, 0.08, 0.25, 0.5, 0.75, 0.92, 1.0, 0.5, 0]:
		print("TUNNEL PROBE sample ", f, " xyz=",way.at(way.length*f)," yaw=",way.yaw(way.length*f))
	assert(grade < 0.301 and wet > 0)
	print("TUNNEL PROBE PASS")
	get_tree().quit()
