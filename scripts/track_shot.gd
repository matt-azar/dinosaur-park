extends Node
## --trackshot (item-44). Lays a turn, an S-bend, both diagonals and a loop
## on flat ground and either prints whether each corner is a span-4 bend
## (`--trackshot=check`) or saves a picture of each from above and from jeep
## height (`--trackshot=shots`). The layout is the same either way, so the
## before and after pictures show the same track.

var main: Node
var _mode := "check"
var _frame := 0
var _shot_i := 0
var _views_l: Array[Dictionary] = []
var _dir := ""
var _when := "before"

func _init(m: Node, args: Dictionary) -> void:
	main = m
	_mode = String(args.get("trackshot", "check"))
	_dir = String(args.get("trackdir", "/home/mja/.cache/dinopark-agents/shots/item-44"))
	_when = String(args.get("trackwhen", "before"))


func _ready() -> void:
	var map: ParkMap = main.map
	_prepare(map, Vector2i(4, 4), Vector2i(70, 70))
	var shapes := _lay(map)
	if _mode == "shots":
		_views_l = _views(map, shapes)
		DirAccess.make_dir_recursive_absolute(_dir)
		var vp := get_viewport().get_visible_rect().size
		print("TRACKSHOT window %.0fx%.0f shots=%d" % [vp.x, vp.y, _views_l.size()])
		return
	_report(map, shapes)
	var bad := _misses(map, shapes)
	print("TRACKCHECK %s" % ("PASS" if bad == 0 else "FAIL misses=%d" % bad))
	get_tree().quit(0 if bad == 0 else 1)


func _process(_dt: float) -> void:
	if _mode != "shots":
		return
	# A new park puts up the welcome dialog, which covers the ground.
	if main.hud != null and main.hud._welcome != null:
		main.hud._close_welcome()
	_frame += 1
	# Let the dirty chunks rebuild, then aim one frame and save the next,
	# so the picture is the frame after the camera moved.
	if _frame < 12 or _shot_i >= _views_l.size():
		return
	var phase := (_frame - 12) % 3
	if phase == 0:
		_aim(_views_l[_shot_i])
		return
	if phase == 1:
		return
	var shot: Dictionary = _views_l[_shot_i]
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s-%s.png" % [_dir, _when, String(shot["name"])]
	img.save_png(path)
	print("TRACKSHOT saved %s" % path)
	_shot_i += 1
	if _shot_i >= _views_l.size():
		get_tree().quit()


func _prepare(map: ParkMap, origin: Vector2i, size: Vector2i) -> void:
	map.terrain.set_rect_height(origin, size, 5.0)
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if map.tree[map.idx_v(c)] != 0:
				map.remove_tree(c)
			if map.rock[map.idx_v(c)] != 0:
				map.remove_rock(c)


func _lay(map: ParkMap) -> Dictionary:
	var turn := _orth([Vector2i(10, 10), Vector2i(22, 10), Vector2i(22, 22)])
	var sbend := _orth([Vector2i(32, 10), Vector2i(44, 10), Vector2i(44, 18), Vector2i(56, 18)])
	var diag := _diag(Vector2i(10, 32), Vector2i(1, 1), 14)
	var diag2 := _diag(Vector2i(10, 62), Vector2i(1, -1), 14)
	var loop := _orth([Vector2i(36, 36), Vector2i(50, 36), Vector2i(50, 50), Vector2i(36, 50), Vector2i(36, 36)])
	var out := {"turn": turn, "sbend": sbend, "diag": diag, "diag2": diag2, "loop": loop}
	for key in out:
		var n := map.lay_track(out[key])
		print("TRACKLAY %s cells=%d mids=%d" % [key, n, (out[key] as Array).size()])
	return out


func _orth(corners: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in corners.size() - 1:
		var seg := _line(corners[i], corners[i + 1])
		if not out.is_empty():
			seg.pop_front()
		out.append_array(seg)
	return out


func _diag(a: Vector2i, step: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in n:
		out.append(a + step * i)
	return out


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := b - a
	var steps := maxi(absi(d.x), absi(d.y))
	for i in steps + 1:
		var t := 0.0 if steps == 0 else float(i) / float(steps)
		out.append(a + Vector2i(roundi(float(d.x) * t), roundi(float(d.y) * t)))
	return out


## Span-4 whole bend and fillet, the same rule roads use with span 6.
## Printed before the library grows a track code, so the pattern can be
## checked against the cells `lay_track` already writes.
func _track_kind(map: ParkMap, x: int, z: int) -> int:
	if x < 0 or z < 0 or x >= map.n or z >= map.n:
		return 2
	var i := map.idx(x, z)
	if map.bridge[i] != 0:
		return 2
	if map.road[i] == 1 or map.path[i] == 1:
		return 2
	return 1 if map.track[i] == 1 else 0


func _is_bend(map: ParkMap, gx: int, gz: int, sx: int, sz: int) -> bool:
	if _track_kind(map, gx, gz) != 0:
		return false
	var n := map.n
	for iu in 4:
		for iv in 4:
			if iu + iv == 0:
				continue
			var x := gx + iu * sx
			var z := gz + iv * sz
			var k := _track_kind(map, x, z)
			if iu == 3 or iv == 3:
				var cx := clampi(x, 0, n - 1)
				var cz := clampi(z, 0, n - 1)
				if k == 1 or map.bridge[map.idx(cx, cz)] != 0 or map.is_track(Vector2i(x, z)):
					return false
			elif k != 1:
				return false
	return true


func _code(map: ParkMap, x: int, z: int) -> int:
	var mine := _track_kind(map, x, z)
	if mine == 2:
		return 0
	for q in 4:
		var sx := -1 if q & 1 else 1
		var sz := -1 if q & 2 else 1
		for iu in 4:
			for iv in 4:
				var outside := iu == 3 or iv == 3
				if (iu == 3 and iv == 3) or (mine == 1) == (outside or iu + iv == 0):
					continue
				var gx := x - iu * sx
				var gz := z - iv * sz
				if _track_kind(map, gx + 2 * sx, gz + 2 * sz) != 1:
					continue
				if _track_kind(map, gx + 3 * sx, gz + 2 * sz) == 1 or _track_kind(map, gx + 2 * sx, gz + 3 * sz) == 1:
					continue
				if _is_bend(map, gx, gz, sx, sz):
					return 401 + q * 16 + iu * 4 + iv
	for q in 4:
		var sx := -1 if q & 1 else 1
		var sz := -1 if q & 2 else 1
		for k in 3:
			var iu := 1 if k == 1 else 0
			var iv := 1 if k == 2 else 0
			if (mine == 1) == (k == 0):
				continue
			var gx := x - iu * sx
			var gz := z - iv * sz
			if _track_kind(map, gx, gz) == 0 and _track_kind(map, gx + sx, gz) == 1 and _track_kind(map, gx, gz + sz) == 1 and _track_kind(map, gx + sx, gz + sz) == 1:
				return 601 + q * 16 + iu * 4 + iv
	return 0


func _report(map: ParkMap, shapes: Dictionary) -> void:
	for key in ["turn", "sbend", "loop"]:
		var line: Array = shapes[key]
		for i in range(1, line.size() - 1):
			var a: Vector2i = line[i - 1]
			var b: Vector2i = line[i]
			var c: Vector2i = line[i + 1]
			if b - a == c - b:
				continue
			_corner(map, key, b)
	for key in ["diag", "diag2"]:
		var line: Array = shapes[key]
		var route := map.tour_route(line[0])
		var closes := route.size() > 2 and route[route.size() - 1] == route[0]
		var whole := 0
		var fillet := 0
		for mid: Vector2i in line:
			for o in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				var code := _code(map, mid.x + o.x, mid.y + o.y)
				if code >= 601:
					fillet += 1
				elif code >= 401:
					whole += 1
		print("TRACKROUTE %s mids=%d route=%d closes=%s whole=%d fillet=%d" % [key, line.size(), route.size(), closes, whole, fillet])
	var loop: Array = shapes["loop"]
	var route := map.tour_route(loop[0])
	var straight: Vector2i = shapes["turn"][4]
	print("TRACKROUTE loop mids=%d route=%d closes=%s straight=%s code=%d" % [loop.size(), route.size(), route.size() > 2 and route[route.size() - 1] == route[0], straight, _code(map, straight.x, straight.y)])


func _corner(map: ParkMap, key: String, mid: Vector2i) -> void:
	var codes := ""
	for dz in range(0, 3):
		for dx in range(0, 3):
			var c := mid + Vector2i(dx - 1, dz - 1)
			codes += " %s:%d" % [c, _code(map, c.x, c.y)]
	print("TRACKCORNER %s %s%s" % [key, mid, codes])
	var rows := ""
	for dz in range(-1, 4):
		var row := ""
		for dx in range(-1, 4):
			var c := mid + Vector2i(dx, dz)
			var ch := "."
			if map.in_bounds(c) and map.track_mid[map.idx_v(c)] == 1:
				ch = "M"
			elif map.in_bounds(c) and map.is_track(c):
				ch = "t"
			row += ch
		rows += row + " "
	print("TRACKGRID %s" % rows)


func _misses(map: ParkMap, shapes: Dictionary) -> int:
	var bad := 0
	for key in ["turn", "sbend", "loop"]:
		var line: Array = shapes[key]
		for i in range(1, line.size() - 1):
			var a: Vector2i = line[i - 1]
			var b: Vector2i = line[i]
			var c: Vector2i = line[i + 1]
			if b - a == c - b:
				continue
			var whole := false
			for o in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var code := _code(map, b.x + o.x, b.y + o.y)
				if code >= 401 and code < 601:
					whole = true
			if not whole:
				bad += 1
				print("TRACKMISS %s %s" % [key, b])
	return bad


func _views(map: ParkMap, shapes: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append(_above("turn-above", shapes["turn"][12]))
	out.append(_jeep(map, "turn-jeep", shapes["turn"], 10))
	out.append(_above("sbend-above", shapes["sbend"][14]))
	out.append(_jeep(map, "sbend-jeep", shapes["sbend"], 12))
	out.append(_above("diag-above", shapes["diag"][7]))
	out.append(_jeep(map, "diag-jeep", shapes["diag"], 6))
	out.append(_above("loop-above", shapes["loop"][0] + Vector2i(7, 7)))
	out.append(_jeep(map, "loop-jeep", shapes["loop"], 12))
	return out


func _above(name: String, cell: Vector2i) -> Dictionary:
	return {"name": name, "kind": "above", "cell": cell}


func _jeep(map: ParkMap, name: String, line: Array, at: int) -> Dictionary:
	var i := mini(at, line.size() - 2)
	return {"name": name, "kind": "jeep", "from": map.track_point(line[i]), "to": map.track_point(line[i + 1])}


func _aim(shot: Dictionary) -> void:
	var rig = main.rig
	if String(shot["kind"]) == "above":
		var cell: Vector2i = shot["cell"]
		rig.target = main.map.cell_center(cell)
		rig.target.y = main.map.ground_y(rig.target.x, rig.target.z)
		rig.set_view(0.6, deg_to_rad(80.0), 34.0)
		return
	rig.set_process(false)
	var cam: Camera3D = rig.camera
	var frm: Vector3 = shot["from"]
	var to: Vector3 = shot["to"]
	cam.global_position = frm + Vector3(0.0, 1.6, 0.0)
	cam.look_at(to + Vector3(0.0, 1.2, 0.0), Vector3.UP)
