extends Node
## Bake young shoots and blossoms into the close gardens. The distant models
## keep their packed indices and the original painted beds underneath.

# Triangle counts of the unplanted shells and pale limestone patches in
# their albedos (centers of 8 px squares on the 1024 px textures).
const SHELLS := {
	"topiary": [4452, Vector2(52.5, 99.5)],
	"flower_garden": [5000, Vector2(75.5, 127.5)],
	"garden": [6000, Vector2(87.5, 23.5)],
}

var points: PackedVector3Array
var normals: PackedVector3Array
var colors: PackedColorArray
var indices: PackedInt32Array
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass the directory of original packed gardens after --")
		get_tree().quit(1)
		return
	for key: String in SHELLS:
		var source := load(args[0].path_join(key + ".res")) as ArrayMesh
		if source == null or source.get_surface_count() != 1 or source.surface_get_array_index_len(0) != SHELLS[key][0] * 3:
			push_error("Expected the original packed " + key)
			get_tree().quit(1)
			return
		var result := _plant(source, key)
		if result != OK:
			push_error(error_string(result))
			get_tree().quit(1)
			return
	get_tree().quit()


func _plant(source: ArrayMesh, key: String) -> Error:
	rng.seed = key.hash()
	var arrays := source.surface_get_arrays(0)
	points = arrays[Mesh.ARRAY_VERTEX]
	normals = arrays[Mesh.ARRAY_NORMAL]
	indices = arrays[Mesh.ARRAY_INDEX]
	colors = PackedColorArray()
	colors.resize(points.size())
	colors.fill(Color.WHITE)
	var start := indices.size()
	if key == "topiary":
		_hedge()
	else:
		for quarter in 4:
			_bed(quarter * PI / 2, key == "flower_garden")
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var limestone: Vector2 = SHELLS[key][1] / 128.0
	while uv.size() < points.size():
		uv.append(limestone)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	var lods := {MeshLod.coarsest_error(source, 0): MeshLod.coarsest(source, 0)}
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	mesh.surface_set_material(0, source.surface_get_material(0))
	print(key, " added ", (indices.size() - start) / 3, " triangles, bounds ", mesh.get_aabb())
	return ResourceSaver.save(mesh, "res://assets/environment/" + key + ".res", ResourceSaver.FLAG_COMPRESS)


func _vertex(p: Vector3, normal: Vector3, color: Color) -> void:
	points.append(p)
	normals.append(normal)
	colors.append(color)


# Two facets meet along the midrib. Keep the root inside the parent mass.
func _leaf(root: Vector3, blade: Vector3, face: Vector3, color: Color) -> void:
	var i := points.size()
	var width := face.cross(blade).normalized() * blade.length() * 0.20
	var middle := root + blade * 0.52
	_vertex(root, face, Palette.MOSS)
	_vertex(middle + width, face, color)
	_vertex(root + blade + face * 0.012, face, color.lerp(Palette.DRY_GRASS, 0.14))
	_vertex(middle - width, face, color.darkened(0.14))
	indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])


# Distribute pairs by area so seams and densely triangulated contours get
# the same coverage as the broad flanks. Leave the low border intact.
func _hedge() -> void:
	var share := 0.0
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var p := (a + b + c) / 3.0
		var cross := (c - a).cross(b - a)
		var n := cross.normalized()
		if n.dot(normals[indices[i]]) < 0.0:
			n = -n
		if p.y < 0.34 or n.y < -0.6 or absf(p.z) > 1.76 or p.y > 2.76:
			continue
		share += cross.length() * 20.0
		while share >= 1.0:
			share -= 1.0
			var axis := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
			var along := n.cross(axis).rotated(n, rng.randf_range(-0.6, 0.6)).normalized()
			var green := Palette.MOSS.lerp(Palette.LEAF, rng.randf_range(0.1, 0.8))
			for side: float in [-1.0, 1.0]:
				var blade := (along * side + along.cross(n) * 0.8) * rng.randf_range(0.055, 0.095)
				_leaf(p - n * 0.014, blade + n * 0.037, n, green)


# A fan of lance-shaped foliage cups each flower. Alternate petal tips
# with shorter points to scallop the rim around a warm central disk.
func _bloom(root: Vector3, color: Color, height: float) -> void:
	var phase := rng.randf_range(0, TAU)
	var tilt := Vector3.RIGHT.rotated(Vector3.UP, phase)
	var head := root + Vector3.UP * height + tilt * 0.035
	# Crossed stems stay visible from either side of a path.
	for j in 2:
		var width := tilt.rotated(Vector3.UP, j * PI / 2.0) * 0.009
		var i := points.size()
		for p: Vector3 in [root - width, root + width, head + width, head - width]:
			_vertex(p, Vector3.UP, Palette.MOSS)
		indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
	for j in 4:
		var out := tilt.rotated(Vector3.UP, j * 2.4)
		var blade := Vector3.UP * height * rng.randf_range(0.46, 0.88) + out * rng.randf_range(0.08, 0.155)
		_leaf(root, blade, (Vector3.UP - out).normalized(), Palette.JADE.lerp(Palette.LEAF, j / 4.0))
	var axis := (Vector3.UP + tilt * 0.38).normalized()
	var radius := rng.randf_range(0.052, 0.087)
	var start := points.size()
	_vertex(head, axis, color.darkened(0.36))
	var across := axis.cross(tilt).normalized()
	for j in 10:
		var out := across.rotated(axis, j * TAU / 10.0)
		var tip := j % 2 == 0
		var p := head + out * radius * (1.0 if tip else 0.72)
		_vertex(p + axis * (0.04 if tip else 0.024), (axis - out * 0.32).normalized(),
				color.lerp(Palette.FLOWER_CREAM, 0.18) if tip else color)
		indices.append_array([start, start + 1 + (j + 1) % 10, start + 1 + j])
	var center := points.size()
	for j in 5:
		_vertex(head + axis * 0.009 + across.rotated(axis, j * TAU / 5.0) * 0.023, axis, Palette.FLOWER_OCHRE)
	indices.append_array([center, center + 2, center + 1, center, center + 3, center + 2, center, center + 4, center + 3])


func _bed(turn: float, sundial: bool) -> void:
	# Follow the painted arcs around the dial. The smaller beds leave
	# a cross free beside the fountain and stop inside each box hedge.
	if sundial:
		var bands := [Palette.FLOWER_HEATHER, Palette.FLOWER_CREAM, Palette.FLOWER_OCHRE, Palette.FLOWER_MADDER]
		for row in 4:
			var radius := 1.48 + row * 0.34
			var count := 5 + row
			var margin := asin(0.82 / radius)
			for j in count:
				var angle := lerpf(margin, PI / 2 - margin, float(j) / (count - 1)) + rng.randf_range(-0.03, 0.03)
				var p := Vector3.RIGHT.rotated(Vector3.UP, turn + angle) * (radius + rng.randf_range(-0.06, 0.06))
				_bloom(p + Vector3.UP * 0.13, bands[row], rng.randf_range(0.18, 0.31))
	else:
		for i in 4:
			for j in 4:
				if i + j < 2:
					continue
				var p := Vector3(0.54 + i * 0.3, 0.20, 0.54 + j * 0.3)
				p += Vector3.RIGHT.rotated(Vector3.UP, rng.randf_range(0, TAU)) * 0.048
				var color := Palette.FLOWER_ROSE if i + j < 4 else Palette.FLOWER_CREAM
				_bloom(p.rotated(Vector3.UP, turn), color, rng.randf_range(0.24, 0.39))
