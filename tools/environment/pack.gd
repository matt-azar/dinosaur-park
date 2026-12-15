extends SceneTree
## Run after importing textures. Each argument is a fitted mesh JSON from prepare.py.

func _number(value: Variant) -> bool:
	# JSON numbers are doubles, but mesh components are stored as floats.
	return (value is float or value is int) and absf(value) <= 3.40282346e38


func _row(row: Variant, width: int) -> bool:
	if not row is Array or row.size() != width:
		return false
	for value: Variant in row:
		if not _number(value):
			return false
	return true


func _invalid(data: Variant) -> String:
	if not data is Dictionary or not data.get("vertices") is Array or data.vertices.is_empty():
		return "expected a fitted mesh with vertices"
	var count: int = data.vertices.size()
	if data.has("uv2") and (not data.uv2 is Array or data.uv2.size() != count):
		return "expected one UV2 pair per vertex"
	for i in count:
		if not _row(data.vertices[i], 8):
			return "vertex %d needs eight finite components" % i
		if data.has("uv2") and not _row(data.uv2[i], 2):
			return "invalid UV2 pair at vertex %d" % i
	# Check before packing into int32. A fraction or an overflowing index
	# could otherwise turn into a valid index pointing at the wrong vertex.
	for key: String in ["indices", "lod"]:
		if key == "lod" and not data.has(key):
			continue
		if not data.get(key) is Array or data[key].is_empty() or data[key].size() % 3 != 0:
			return "%s must contain complete triangles" % key
		for i in data[key].size():
			var index: Variant = data[key][i]
			if not _number(index) or index < 0 or index >= count or index != floorf(index):
				return "%s[%d] = %s outside integer range 0..%d" % [key, i, index, count - 1]
	if data.has("lod") and (not _number(data.get("error")) or data.error <= 0):
		return "expected positive LOD error"
	if not data.get("tree") is bool or not data.get("texture") is String or data.texture.is_empty():
		return "expected tree flag and texture name"
	if not data.get("shader", "") is String:
		return "expected shader name"
	if data.has("meta") and (not data.meta is Dictionary or not _number(data.meta.get("hip")) or not _row(data.meta.get("shoulder"), 2)):
		return "invalid livestock fit"
	if data.has("budget"):
		if not data.budget is Dictionary:
			return "expected budget dictionary"
		for key: Variant in data.budget:
			if key not in ["near", "far", "pixels"] or not _number(data.budget[key]) or data.budget[key] <= 0:
				return "invalid budget for %s" % key
	return ""


func _report(path: String, data: Dictionary, mesh: ArrayMesh, texture: Texture2D) -> void:
	var close: int = data.indices.size() / 3
	var far: int = mini(close, data.lod.size() / 3) if data.has("lod") else close
	var size := mesh.get_aabb().size
	var width := texture.get_width()
	var height := texture.get_height()
	# Furniture meshes are normalized before placement by the game.
	print("PACK %s %.3f x %.3f x %.3f %s, triangles near %d far %d, texture %d x %d px" % [
		path.get_file(), size.x, size.y, size.z, "units" if data.texture == "furniture" else "m",
		close, far, width, height])
	var actual := {"near": close, "far": far, "pixels": maxi(width, height)}
	var budget: Dictionary = data.get("budget", {})
	for key: String in budget:
		if actual[key] > budget[key]:
			printerr("BUDGET %s %s %d exceeds %d" % [path.get_file(), key, actual[key], budget[key]])


func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		var problem := _invalid(parsed)
		if not problem.is_empty():
			printerr("INVALID ", path, ": ", problem)
			quit(1)
			return
		var data: Dictionary = parsed
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uv := PackedVector2Array()
		for row: Array in data.vertices:
			vertices.append(Vector3(row[0], row[1], row[2]))
			normals.append(Vector3(row[3], row[4], row[5]))
			uv.append(Vector2(row[6], row[7]))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(data.indices)
		if data.has("uv2"):
			# Livestock (livestock.py): leg and head weights for the shader.
			var uv2 := PackedVector2Array()
			for row: Array in data.uv2:
				uv2.append(Vector2(row[0], row[1]))
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
		var mesh := ArrayMesh.new()
		var lods := {}
		if data.has("lod") and data.lod.size() < data.indices.size():
			var distant := PackedInt32Array(data.lod)
			lods[float(data.error)] = distant
			if data.texture == "furniture" or data.texture in ["ranger", "tour", "maintenance", "balloon", "resort", "bus", "viewing_dome", "viewing_platform", "viewing_tower", "restroom", "hatchery"] or bool(data.get("batch", false)):
				mesh.set_meta("batch_lod", distant)
				mesh.set_meta("lod_error", float(data.error))
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
		if mesh.get_surface_count() != 1:
			printerr("INVALID ", path, ": failed to build surface")
			quit(1)
			return
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/environment_foliage.gdshader" if data.tree else "res://shaders/%s.gdshader" % String(data.get("shader", "environment_art")))
		if data.has("meta"):
			mesh.set_meta("fit", data.meta)
			mat.set_shader_parameter("hip", float(data.meta.hip))
			mat.set_shader_parameter("shoulder", Vector2(data.meta.shoulder[0], data.meta.shoulder[1]))
		var texture := load("res://assets/environment/%s.%s" % [data.texture, "png" if data.tree else "jpg"]) as Texture2D
		if texture == null or mat.shader == null:
			printerr("INVALID ", path, ": check imported texture and shader")
			quit(1)
			return
		_report(path, data, mesh, texture)
		mat.set_shader_parameter("albedo_tex", texture)
		mesh.surface_set_material(0, mat)
		var target := "res://assets/environment/%s.res" % path.get_file().get_basename()
		if ResourceSaver.save(mesh, target, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
	quit()
