extends SceneTree
## Export the installed near meshes for the offline forest atlas baker.

func _initialize() -> void:
	var output := OS.get_cmdline_user_args()[0]
	for key in ["conifer_a", "conifer_c", "conifer_b", "cycad_a", "cycad_b", "broadleaf_a", "broadleaf_c", "broadleaf_b", "giant_a", "giant_c", "giant_b"]:
		var mesh := load("res://assets/environment/%s.res" % key) as ArrayMesh
		var arrays := mesh.surface_get_arrays(0)
		var vertices := []
		for i in mesh.surface_get_array_len(0):
			var p: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
			var n: Vector3 = arrays[Mesh.ARRAY_NORMAL][i]
			var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
			vertices.append([p.x, p.y, p.z, n.x, n.y, n.z, uv.x, uv.y])
		var path := output.path_join(key + ".json")
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			push_error("Could not open %s for writing" % path)
			quit(1)
			return
		file.store_string(JSON.stringify({"vertices": vertices, "indices": Array(arrays[Mesh.ARRAY_INDEX])}))
	quit()
