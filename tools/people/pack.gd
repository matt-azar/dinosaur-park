extends SceneTree
## godot --headless --script tools/people/pack.gd -- /absolute/path/to/mesh.json

func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uv := PackedVector2Array()
		var rig := PackedVector2Array()
		var masks := PackedColorArray()
		var samples := PackedByteArray()
		for row: Array in data.vertices:
			vertices.append(Vector3(row[0], row[1], row[2]))
			normals.append(Vector3(row[3], row[4], row[5]).normalized())
			uv.append(Vector2(row[6], row[7]))
			rig.append(Vector2(row[8], row[9]))
			masks.append(Color(row[10], row[11], row[12], row[13]))
			for channel in range(14, 17):
				samples.append(roundi(row[channel] * 255.0))
			samples.append(255)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = rig
		arrays[Mesh.ARRAY_COLOR] = masks
		arrays[Mesh.ARRAY_CUSTOM0] = samples
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(data.indices)
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var stem := "res://assets/people/" + path.get_file().get_basename()
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/person.gdshader")
		mat.set_shader_parameter("albedo_tex", load(stem + ".jpg"))
		mesh.surface_set_material(0, mat)
		if ResourceSaver.save(mesh, stem + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
	quit()
