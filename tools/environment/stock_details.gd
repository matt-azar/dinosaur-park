extends SceneTree
## Round the shins of the installed livestock and restore the pig's tail.
## godot --headless --script tools/environment/stock_details.gd -- SOURCE OUTPUT
## Use the original pair from 03f85fe (see docs/models.md) each time.

# The tail repair addresses specific faces. A re-export can reorder
# them without changing the counts, so check the exact source.
const SOURCE_SHA256 := {
	"goat": "5053dacf658d3c4e0478416abdeca673153862bd084d798dfccddfc3c76bc5e2",
	"pig": "2a262d653b8c763944526eb82259b4486b78a9189cc7feeca297112748b28352",
}

var points: PackedVector3Array
var normals: PackedVector3Array
var uv: PackedVector2Array
var weights: PackedVector2Array
var faces: PackedInt32Array
var cuts: Dictionary[Vector2i, int]


# One extra cross section between each hoof and knee or hock. Split both
# sides of every edge, including where the coat changes UV islands.
func _cut(i: int, j: int, height: float) -> int:
	var key := Vector2i(mini(i, j), maxi(i, j))
	if cuts.has(key):
		return cuts[key]
	if points[i].y > points[j].y:
		return _cut(j, i, height)
	var k := points.size()
	cuts[key] = k
	var t := inverse_lerp(points[i].y, points[j].y, height)
	points.append(points[i].lerp(points[j], t))
	normals.append(normals[i].lerp(normals[j], t).normalized())
	uv.append(uv[i].lerp(uv[j], t))
	weights.append(weights[i].lerp(weights[j], t))
	return k


func _shin(a: int, b: int, c: int, height: float) -> void:
	var ab := _cut(a, b, height)
	var ac := _cut(a, c, height)
	faces.append_array([a, ab, ac, ab, b, c, ab, c, ac])


func _round_legs(pig: bool, height: float) -> void:
	# Centers and radii in X,Z (meters). Narrow the cannon bone below
	# the hock, with a slight forward bow below the front knee.
	for i in points.size():
		var p := points[i]
		var blend := 0.72 * smoothstep(0.055, height, p.y) * (1.0 - smoothstep(height, 0.225, p.y))
		if blend == 0.0:
			continue
		var center: Vector2
		var radius: Vector2
		if p.z > 0:
			center = Vector2(0.094, 0.261) if pig else Vector2(0.071, 0.274)
			radius = Vector2(0.025, 0.031) if pig else Vector2(0.023, 0.026)
		else:
			center = Vector2(0.093, -0.306) if pig else Vector2(0.079, -0.298)
			radius = Vector2(0.026, 0.030) if pig else Vector2(0.023, 0.027)
		center.x *= signf(p.x)
		var radial := ((Vector2(p.x, p.z) - center) / radius).normalized()
		var target := center + radius * radial
		points[i] = p.lerp(Vector3(target.x, p.y, target.y), blend)
		var n := radial / radius
		normals[i] = normals[i].lerp(Vector3(n.x, 0, n.y).normalized(), blend).normalized()


# The old stalk narrows from three faces to a single edge with a pair
# of coincident triangles. Carry its cross section into the brush instead.
func _tail_side(tip: int, a: int, b: int) -> void:
	var root := Vector3(0.00479, 0.63623, -0.39225)
	var left := a
	var right := b
	for center: Vector3 in [Vector3(-0.009, 0.543, -0.463), Vector3(0, 0.431, -0.491)]:
		var start := points.size()
		var upper := left == a
		for v in [a, b]:
			var offset := points[v] - root
			var radial := Vector3(offset.x, 0, offset.z - offset.y * 0.65).normalized()
			points.append(center + radial * (0.020 if upper else 0.014))
			normals.append(radial)
			uv.append(uv[v].lerp(uv[tip], 0.47 if upper else 0.81))
			weights.append(Vector2.ZERO)
		faces.append_array([start, left, right, start, right, start + 1])
		left = start
		right = start + 1
	points[tip] = Vector3(0, 0.385, -0.492)
	normals[tip] = Vector3.DOWN
	faces.append_array([tip, left, right])


func _brush() -> void:
	# The fitting tool originally assigned this tuft opposite leg swings
	# across its width. Keep it with the rump and clear of the folded legs.
	for i in points.size():
		var p := points[i]
		if p.z < -0.45 and p.y < 0.41:
			weights[i] = Vector2.ZERO
			p.x += 0.035 * smoothstep(-0.35, -0.24, -p.y)
			p.y = 0.34 + (p.y - 0.242) * 0.64
			points[i] = p


func _bake(kind: String, source: String, output: String) -> Error:
	var mesh := load(source.path_join(kind + ".res")) as ArrayMesh
	if not mesh or mesh.get_surface_count() != 1:
		return ERR_INVALID_DATA
	var pig := kind == "pig"
	var height := 0.155 if pig else 0.135
	var arrays := mesh.surface_get_arrays(0)
	points = arrays[Mesh.ARRAY_VERTEX]
	normals = arrays[Mesh.ARRAY_NORMAL]
	uv = arrays[Mesh.ARRAY_TEX_UV]
	weights = arrays[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if pig:
		_brush()
	cuts.clear()
	faces = PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if pig:
			# The duplicate faces and the three sides at the tail root in 03f85fe.
			match i / 3:
				2, 13:
					continue
				11, 12, 218:
					_tail_side(a, b, c)
					continue
		var low_a := points[a].y < height
		var low_b := points[b].y < height
		var low_c := points[c].y < height
		if low_a != low_b and low_a != low_c:
			_shin(a, b, c, height)
		elif low_b != low_a and low_b != low_c:
			_shin(b, c, a, height)
		elif low_c != low_a and low_c != low_b:
			_shin(c, a, b, height)
		else:
			faces.append_array([a, b, c])
	_round_legs(pig, height)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = weights
	arrays[Mesh.ARRAY_INDEX] = faces
	var material := mesh.surface_get_material(0)
	# Saving a loaded mesh under another name embeds its source path.
	var fit: Dictionary = mesh.get_meta("fit")
	mesh = ArrayMesh.new()
	mesh.resource_scene_unique_id = "ArrayMesh_" + kind  # Avoid a random ID per bake.
	mesh.set_meta("fit", fit)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mesh.get_surface_count() != 1:
		return ERR_INVALID_DATA
	mesh.surface_set_material(0, material)
	print(kind, " ", faces.size() / 3, " triangles, ", points.size(), " vertices")
	return ResourceSaver.save(mesh, output.path_join(kind + ".res"), ResourceSaver.FLAG_COMPRESS)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0].simplify_path() == args[1].simplify_path():
		printerr("Specify separate source and output directories")
		quit(1)
		return
	for kind: String in SOURCE_SHA256:
		if FileAccess.get_sha256(args[0].path_join(kind + ".res")) != SOURCE_SHA256[kind]:
			printerr("Expected the original ", kind, " mesh from 03f85fe")
			quit(1)
			return
	if DirAccess.make_dir_recursive_absolute(args[1]) != OK:
		quit(1)
		return
	for kind: String in SOURCE_SHA256:
		if _bake(kind, args[0], args[1]) != OK:
			quit(1)
			return
	quit()
