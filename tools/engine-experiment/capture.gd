extends SceneTree
## Capture the generated island and the GDScript height reference for replay in Zig.
## Run with godot --headless --path . -s tools/engine-experiment/capture.gd -- OUTPUT [--edge-brush]

const N := 256
const ISLAND_SEED := 7
# Grid coordinates on either side of the lower and upper clamps, plus the true edges.
const EDGES := [-1.0, -0.0005, 0.0, 0.0005, N - 0.0015, N - 0.001, N - 0.0005, float(N), N + 0.0005, N + 1.0]

var _terrain: Node
var _cell: float
var _data := PackedByteArray()
var _offset := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var brush := args.size() == 2 and args[1] == "--edge-brush"
	if (args.size() != 1 and not brush) or args[0].is_empty() or args[0].begins_with("--"):
		printerr("Expected -- OUTPUT [--edge-brush]")
		quit(2)
		return
	_run.call_deferred(args[0], brush)


func _run(path: String, brush: bool) -> void:
	# Load after the autoloads start. Leave the terrain out of the tree so no chunks draw.
	_terrain = load("res://scripts/world/terrain.gd").new()
	var ok := _capture(path, brush)
	_terrain.free()
	quit(0 if ok else 1)


func _capture(path: String, brush: bool) -> bool:
	_terrain.generate(N, ISLAND_SEED)
	if brush:
		# Seed 7 has a flat seabed at the boundary. Give each upper edge and
		# their shared corner a slope using the park's brush on this copy only.
		for center: Vector2 in [Vector2(N, N / 2), Vector2(N / 2, N), Vector2(N, N)]:
			if not _terrain.apply_brush(center, 2.0, "raise", 2.0):
				printerr("The edge brush did not move the terrain")
				return false
	_cell = _terrain.cell
	var heights: PackedFloat32Array = _terrain.heights
	var corners := (N + 1) * (N + 1)
	if heights.size() != corners or not is_finite(_cell) or _cell <= 0.0:
		printerr("Invalid terrain dimensions")
		return false

	var samples := corners + 4 * N * N + 2 * N * EDGES.size()
	_data = "DPTERR01".to_ascii_buffer()
	_data.resize(32 + 4 * corners + 24 * samples)
	_data.encode_u32(8, N)
	_data.encode_u32(12, ISLAND_SEED)
	_data.encode_double(16, _cell)
	_data.encode_u32(24, samples)
	_data.encode_u32(28, int(brush))
	_offset = 32
	for h in heights:
		_data.encode_float(_offset, h)
		_offset += 4

	for z in N + 1:
		for x in N + 1:
			_sample(x, z)

	var water: float = root.get_node("Game").WATER_LEVEL
	var shore := 0
	var steep := 0
	for z in N:
		for x in N:
			var i := z * (N + 1) + x
			var lo := minf(minf(heights[i], heights[i + 1]), minf(heights[i + N + 1], heights[i + N + 2]))
			var hi := maxf(maxf(heights[i], heights[i + 1]), maxf(heights[i + N + 1], heights[i + N + 2]))
			if lo < water and hi >= water:
				shore += 1
			if hi - lo >= 1.0:
				steep += 1
			_sample(x + 0.75, z + 0.25)
			_sample(x + 0.25, z + 0.75)
			_sample(x + 0.5, z + 0.5)
			_sample(x + 0.1, z + 0.7)
	for edge: float in EDGES:
		for i in N:
			_sample(edge, i + 0.5)
			_sample(i + 0.5, edge)
	if _offset != _data.size() or shore == 0 or steep == 0:
		printerr("Incomplete terrain coverage")
		return false

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("Cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return false
	var stored := file.store_buffer(_data)
	file.flush()
	var ok := stored and file.get_error() == OK and file.get_length() == _data.size()
	file.close()
	if not ok:
		printerr("Failed to write %s" % path)
		return false
	print("CAPTURE seed=%d cells=%d corners=%d samples=%d shoreline_cells=%d steep_cells=%d edge_brush=%d" % [
		ISLAND_SEED, N, corners, samples, shore, steep, int(brush)])
	return true


func _sample(x: float, z: float) -> void:
	# Vector2 would round these coordinates to float32 before the query.
	var wx := x * _cell
	var wz := z * _cell
	_data.encode_double(_offset, wx)
	_data.encode_double(_offset + 8, wz)
	_data.encode_double(_offset + 16, _terrain.height_at_gd(wx, wz))
	_offset += 24
