extends Node
## Bake close fittings into each packed shell. See docs/concepts/building-art.md
## for the source revision. Dimensions are meters, front is +Z.

# Original triangle counts and pale 8 px squares in the 768 px albedos.
const SHELLS := {
	"bus_stop": [3284, Vector2(7.5, 36.5)],
	"shelter": [5400, Vector2(36.5, 23.5)],
	"cleaning_hut": [4500, Vector2(48.5, 95.5)],
}

var parts: MeshBuilder


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass the directory of original packed buildings after --")
		get_tree().quit(1)
		return
	for key: String in SHELLS:
		var source := load(args[0].path_join(key + ".res")) as ArrayMesh
		if source == null or source.get_surface_count() != 1 or source.surface_get_array_index_len(0) != SHELLS[key][0] * 3:
			push_error("Expected the original packed " + key)
			get_tree().quit(1)
			return
		parts = MeshBuilder.new()
		match key:
			"bus_stop": _stop()
			"shelter": _shelter()
			"cleaning_hut": _hut()
		var result := _pack(source, key)
		if result != OK:
			push_error(error_string(result))
			get_tree().quit(1)
			return
	get_tree().quit()


func _pack(source: ArrayMesh, key: String) -> Error:
	var arrays := source.surface_get_arrays(0)
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	colors.fill(Color.WHITE)
	var patch: Vector2 = SHELLS[key][1] / 96.0
	for i in parts.verts.size():
		arrays[Mesh.ARRAY_INDEX].append(colors.size())
		arrays[Mesh.ARRAY_TEX_UV].append(patch)
		colors.append(parts.colors[i])
	arrays[Mesh.ARRAY_VERTEX].append_array(parts.verts)
	arrays[Mesh.ARRAY_NORMAL].append_array(parts.normals)
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	var lods := {MeshLod.coarsest_error(source, 0): MeshLod.coarsest(source, 0)}
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	mesh.surface_set_material(0, source.surface_get_material(0))
	if mesh.get_aabb() != source.get_aabb():
		push_error(key + " fittings outside the shell bounds")
		return ERR_INVALID_DATA
	print(key, " added ", parts.verts.size() / 3, " triangles")
	return ResourceSaver.save(mesh, "res://assets/environment/" + key + ".res", ResourceSaver.FLAG_COMPRESS)


func _box(center: Vector3, size: Vector3, color: Color, turn := 0.0) -> void:
	parts.add_box(Transform3D(Basis(Vector3.UP, turn), center), size, color)


# Shaded throat behind overlapping blades. Turn the entire vent around
# its center so opposite walls get the same outward slope.
func _vent(center: Vector3, width: float, rows: int, turn: float) -> void:
	var face := Basis(Vector3.UP, turn)
	var height := rows * 0.066
	_box(center, Vector3(width, height + 0.08, 0.065), Palette.ENAMEL, turn)
	for i in rows:
		var p := center + face * Vector3(0, (i + 0.5) * 0.066 - height * 0.5, 0.05)
		parts.add_box(Transform3D(face * Basis(Vector3.RIGHT, -0.62), p),
				Vector3(width - 0.065, 0.074, 0.016), Palette.SAGE_ROOF, MeshBuilder.NO_BACK)
	_box(center + face * Vector3(0, height * 0.5 + 0.032, 0.036),
			Vector3(width + 0.04, 0.025, 0.09), Palette.SEA_TRIM, turn)


func _hut() -> void:
	# Standing seams follow the single pitch down to the front drip edge.
	for i in range(-4, 5):
		var x := i * 0.41
		parts.add_box(Transform3D(Basis(Vector3.RIGHT, 0.281), Vector3(x, 2.805, -0.14)),
				Vector3(0.038, 0.052, 3.31), Palette.SAGE_ROOF, MeshBuilder.NO_BOTTOM)
	for side: float in [-1.0, 1.0]:
		_vent(Vector3(side * 1.77, 2.515, -1.07), 0.68, 5, side * PI / 2)
	# A split sash, sill and the rail holding the outside brooms.
	_box(Vector3(-0.9, 1.66, 1.248), Vector3(0.045, 0.64, 0.08), Palette.SEA_TRIM)
	_box(Vector3(-0.9, 1.71, 1.258), Vector3(0.47, 0.043, 0.08), Palette.SEA_TRIM)
	_box(Vector3(-0.9, 1.295, 1.30), Vector3(0.64, 0.055, 0.16), Palette.SEA_TRIM)
	_box(Vector3(1.215, 1.04, 1.30), Vector3(0.83, 0.085, 0.08), Palette.STAINED_TIMBER)
	for x: float in [0.86, 1.58]:
		_box(Vector3(x, 1.04, 1.35), Vector3(0.04, 0.04, 0.03), Palette.BRASS)
	_kick_plate(0.32, 1.248, 0.56, 0.31)


func _kick_plate(x: float, z: float, width: float, y: float) -> void:
	_box(Vector3(x, y, z), Vector3(width, 0.16, 0.04), Palette.BRASS)
	for side: float in [-1.0, 1.0]:
		for offset: float in [-0.05, 0.05]:
			_box(Vector3(x + side * (width * 0.5 - 0.033), y + offset, z + 0.02),
					Vector3(0.019, 0.019, 0.015), Palette.INK)


func _shelter() -> void:
	for i in 4:
		var turn := i * PI / 2.0
		# The cupola sits 10 cm behind the center of the roof.
		_vent(Vector3(0, 3.66, -0.10) + Vector3.BACK.rotated(Vector3.UP, turn) * 0.31, 0.36, 4, turn)
	_kick_plate(0, 1.437, 0.65, 0.185)
	# Paired triangular canopy brackets and steel hinge straps.
	for side: float in [-1.0, 1.0]:
		var x := 1.28 * side
		_box(Vector3(x, 1.72, 1.435), Vector3(0.095, 0.5, 0.085), Palette.ENAMEL)
		parts.add_bar(Vector3(x, 1.54, 1.44), Vector3(x, 1.99, 1.86), 0.065, 0.065, Palette.SEA_TRIM)
		_box(Vector3(x, 1.64, 1.48), Vector3(0.052, 0.052, 0.03), Palette.BRASS)
	for y: float in [0.4, 1.28]:
		_box(Vector3(-0.255, y, 1.447), Vector3(0.25, 0.055, 0.045), Palette.ENAMEL)
		_box(Vector3(-0.17, y, 1.476), Vector3(0.028, 0.028, 0.023), Palette.BRASS)
	_box(Vector3(0.30, 0.76, 1.50), Vector3(0.05, 0.26, 0.055), Palette.BRASS)
	for y: float in [0.65, 0.87]:
		_box(Vector3(0.30, y, 1.47), Vector3(0.07, 0.06, 0.10), Palette.BRASS)


func _stop() -> void:
	# Two lines meet at a transfer. Keep the diagram on the back wall,
	# above the seat and inside the existing timber frame.
	_box(Vector3(0.73, 1.39, -0.625), Vector3(0.92, 0.55, 0.065), Palette.ENAMEL)
	_box(Vector3(0.73, 1.39, -0.586), Vector3(0.83, 0.46, 0.025), Palette.CREAM_PLASTER)
	for line in 2:
		var color := Palette.MADDER_RED if line == 0 else Palette.SEA_TRIM
		var step := 0.105 if line == 0 else -0.105
		for i in range(-2, 3):
			var p := Vector3(0.73 + i * 0.17, 1.39 + clampi(i, -1, 1) * step, -0.568)
			if i < 2:
				var slope := step if i == -1 or i == 0 else 0.0
				parts.add_bar(p, p + Vector3(0.17, slope, 0), 0.015, 0.031, color)
			if i == 0 and line == 0:
				continue
			var radius := 0.053 if i == 0 else 0.036
			parts.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI / 2), p), radius, radius, 0.017, 8, Palette.ENAMEL)
			parts.add_panel(Transform3D(Basis.IDENTITY, p + Vector3.BACK * 0.019), 0.033, 0.033, Palette.PLATE_PAPER)
	for side: float in [-1.0, 1.0]:
		# Short timber knees tie the rear uprights to the header.
		for end: float in [-1.0, 1.0]:
			var corner := side * 0.76 + end * 0.67
			parts.add_bar(Vector3(corner, 1.54, -0.734),
					Vector3(corner - end * 0.38, 1.92, -0.734), 0.07, 0.075, Palette.STAINED_TIMBER)
		var x := side * 1.53
		_box(Vector3(x, 0.276, 0.716), Vector3(0.205, 0.26, 0.21), Palette.ENAMEL)
		for y: float in [0.33, 1.59, 1.86]:
			_box(Vector3(x, y, 0.786), Vector3(0.057, 0.057, 0.09), Palette.BRASS)
		_box(Vector3(side * 0.99, 0.328, -0.38), Vector3(0.082, 0.42, 0.23), Palette.STAINED_TIMBER)
	for i in 4:
		_box(Vector3(-0.02, 0.566, -0.235 - i * 0.111), Vector3(2.65, 0.05, 0.102),
				Palette.UMBER.lerp(Palette.SAND, 0.14 * (i % 2)))

	# The backrest stops below the route board.
	for row in 2:
		_box(Vector3(-0.02, 0.745 + 0.125 * row, -0.606), Vector3(2.65, 0.106, 0.145),
				Palette.UMBER.lerp(Palette.SAND, 0.1 * row))
		for x: float in [-1.18, 0.0, 1.14]:
			_box(Vector3(x, 0.745 + 0.125 * row, -0.53), Vector3(0.032, 0.032, 0.02), Palette.BRASS)
