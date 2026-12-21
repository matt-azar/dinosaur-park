# reference.py --probe tools/comparison/landing.gd --marker "LANDING PASS"
# -- --brushtest --cells=128 --seed=1234 --speed=0
	if _frame != 10:
		return
	var gate := LANDING
	var center := BuildTool.entrance_origin(gate)
	var initial := BuildTool.site_problem("entrance",center,0)
	_place_entrance()
	var hq := _buy_building("park_hq",gate+Vector2i(-8,4),false,false,6)
	var path: Array[Vector2i] = []
	for z in range(6,18):
		var tile := gate+Vector2i(0,z)
		if map.can_place_path(tile):
			path.append(tile)
	map.add_paths(path)
	var road := map.lay_road(_line(gate+Vector2i(2,7),gate+Vector2i(2,14)))
	var dry := 0
	for z in range(18):
		var tile := gate+Vector2i(0,z)
		if not map.is_water(tile):
			dry += 1
	map.ensure_regions()
	print("PROBE LANDING size=",map.n," gate=",gate," front=",map.entrance_cell," site=",JSON.stringify(initial)," hq=",hq.origin if hq else "none"," road=",road," path=",path.size()," dry=",dry,"/18")
	print("LANDING PASS")
	get_tree().quit()
