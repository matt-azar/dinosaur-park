extends SceneTree
## Record one independent walk per guest from the demo or showcase.
## Give the tool --walk-out=FILE after --, alongside the usual game flags.

const FRAME := 240
var _path := ""
var _frames := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--walk-out="):
			_path = arg.trim_prefix("--walk-out=")
	if _path.is_empty() or args.has("--demo") == args.has("--showcase"):
		printerr("Expected --walk-out=FILE and either --demo or --showcase")
		quit(2)
		return
	change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene"))


func _process(_delta: float) -> bool:
	if current_scene != null:
		_frames += 1
		if _frames == FRAME:
			quit(0 if _capture() else 1)
	return false


func _read_row(kernel: Object, id: int, width: int) -> PackedFloat64Array:
	var row := PackedFloat64Array()
	row.resize(width)
	for column in width:
		row[column] = kernel.get_f(id, column)
	return row


func _capture() -> bool:
	var game := root.get_node("Game")
	var terrain: Node = game.terrain
	var map: Node = game.map
	var n: int = terrain.n
	var dt: float = root.get_node("Sim").TICK
	var draw = load("res://scripts/entities/guest_draw.gd")
	var live: Object = draw.kernel
	# The private kernel has no vehicles. Leave live rows, routes and traffic alone.
	var copy: Object = draw._make()
	var width: int = draw.ROW
	var ids: Array[int] = []
	for id in draw.owners.size():
		if is_instance_valid(draw.owners[id]):
			ids.append(id)
	if ids.is_empty() or n <= 0 or n != map.n:
		printerr("No park to capture")
		return false

	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		printerr("Cannot open %s (%s)" % [_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_buffer("DPWALK01".to_ascii_buffer())
	file.store_32(n)
	file.store_32(ids.size())
	file.store_32(width)
	file.store_32(0)  # total route points, filled in below
	file.store_double(dt)
	file.store_double(map.graph_version)
	file.store_double(terrain.cell)
	file.store_double(game.WATER_LEVEL)
	file.store_buffer(terrain.heights.to_byte_array())
	file.store_buffer(map.bridge)
	file.store_buffer(map.road)
	file.store_buffer(map.deck.to_byte_array())

	var points := 0
	for id in ids:
		var k: int = copy.add()
		var route: PackedVector3Array = live.route(id)
		var before := _read_row(live, id, width)
		for column in width:
			copy.set_f(k, column, before[column])
		copy.set_route(k, route)
		if before[draw.ROUTE_N] != route.size():
			printerr("Guest %d has inconsistent route length" % id)
			file.close()
			return false
		var code: int = copy.walk_one(k, dt, map.graph_version)
		file.store_32(id)
		file.store_32(route.size())
		file.store_32(code)
		file.store_32(copy.route(k).size())
		for p in route:
			file.store_float(p.x)
			file.store_float(p.z)
		file.store_buffer(before.to_byte_array())
		file.store_buffer(_read_row(copy, k, width).to_byte_array())
		points += route.size()

	file.seek(20)
	file.store_32(points)
	file.flush()
	var size := 56 + 4 * (n + 1) * (n + 1) + 6 * n * n + ids.size() * (16 + 16 * width) + 8 * points
	var ok := file.get_error() == OK and file.get_length() == size
	file.close()
	if not ok:
		printerr("Incomplete walk capture")
		return false
	print("WALK CAPTURE frame=%d cells=%d guests=%d fields=%d points=%d" % [FRAME, n, ids.size(), width, points])
	return true
