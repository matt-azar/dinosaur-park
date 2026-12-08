extends SceneTree
## Each surface is one rock silhouette with UVs in the shared ground atlas.
func _initialize() -> void:
	var data: Array = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var mesh := ArrayMesh.new()
	for rock in data:
		var p := PackedVector3Array()
		var n := PackedVector3Array()
		var uv := PackedVector2Array()
		for row in rock.vertices:
			p.append(Vector3(row[0], row[1], row[2]))
			n.append(Vector3(row[3], row[4], row[5]))
			uv.append(Vector2(row[6], row[7]))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = p
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(rock.indices)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	quit(0 if ResourceSaver.save(mesh, "res://assets/environment/ground_rocks.res", ResourceSaver.FLAG_COMPRESS) == OK else 1)
