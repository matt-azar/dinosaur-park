extends SceneTree
## Run after importing textures. Each argument is a fitted mesh JSON from prepare.py.

func _initialize() -> void:
	for path in OS.get_cmdline_user_args():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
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
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/environment_foliage.gdshader" if data.tree else "res://shaders/%s.gdshader" % String(data.get("shader", "environment_art")))
		if data.has("meta"):
			mesh.set_meta("fit", data.meta)
			mat.set_shader_parameter("hip", float(data.meta.hip))
			mat.set_shader_parameter("shoulder", Vector2(data.meta.shoulder[0], data.meta.shoulder[1]))
		var texture := load("res://assets/environment/%s.%s" % [data.texture, "png" if data.tree else "jpg"])
		if texture == null:
			quit(1)
			return
		mat.set_shader_parameter("albedo_tex", texture)
		mesh.surface_set_material(0, mat)
		var target := "res://assets/environment/%s.res" % path.get_file().get_basename()
		if ResourceSaver.save(mesh, target, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
	quit()
