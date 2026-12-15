extends RefCounted
## --treetest (2026-12-13, workstream E): the near trees merged by chunk
## (ParkVisuals, "Near trees merged by chunk").
##
## 1. TreeKernel writes the engine's own bytes: the busiest chunk's trees,
##    whole with their levels of detail and at their simple level, are made by
##    the kernel and by `ArrayMesh.add_surface_from_arrays` from the same
##    arrays, and the two surfaces must agree (points within a hundredth of a
##    millimeter, normals and tangents within one step of 65,535, the rest to
##    the byte).
## 2. How chunks are drawn: with the camera over a chunk it is drawn whole
##    from one mesh, one further off from a mesh at the simple level, and a
##    merged chunk's MultiMeshes are hidden. A change of trees puts the
##    chunk back on its MultiMeshes until its mesh is made again with the
##    new tree.
## 3. Each silhouette occurs in the demo and has three rows in both
##    distant atlases. Giants stay separate from the ordinary merged mesh.
## Headless works: the engine's headless renderer keeps a mesh's surfaces.
## Must print TREETEST PASS.

var fails: Array[String] = []


func run(main: Node) -> void:
	var visuals: ParkVisuals = main.visuals
	if main.map.tree_dirty_all or not main.map.tree_dirty.is_empty():
		visuals._rebuild_trees()
	if visuals._tree_kernel == null:
		visuals._make_tree_parts()
	_variants(visuals)
	var best := Vector2i(-1, -1)
	var most := 0
	for c: Vector2i in visuals._tree_rows:
		var n := 0
		for k in ParkVisuals.MERGED_KINDS:
			n += (visuals._tree_rows[c][0][k] as Array).size()
		if n > most:
			most = n
			best = c
	print("TREETEST busiest chunk %s with %d ordinary trees, levels at %s m" % [best, most, visuals._tree_levels_at])
	_check(most > 20, "a chunk with trees")
	if most > 0:
		for whole in [true, false]:
			_compare(visuals, visuals._tree_rows[best], whole)
	_switching(main, visuals, best)
	print("TREETEST %s" % ("PASS" if fails.is_empty() else "FAIL"))
	for f in fails:
		print("  " + f)


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails.append(what)


func _variants(visuals: ParkVisuals) -> void:
	var count := ParkVisuals.TREE_KEYS.size()
	_check(ParkVisuals.TREE_START[-1] == count, "the family ranges cover the atlas")
	_check(Looks.tree_far().get_shader_parameter("tree_count") == count, "distant shader uses every tree")
	for param in [&"views_tex", &"normals_tex"]:
		var atlas: Texture2D = Looks.tree_far().get_shader_parameter(param)
		_check(atlas.get_size() == Vector2(8, 3 * count) * 128, "%s has 24 views per model" % param)
	_check(visuals._tree_stack.count() == ParkVisuals.MERGED_KINDS, "one texture per ordinary tree")
	_check(visuals._tree_stack.count() <= 8, "layers fit TreeKernel’s three bits")
	for k in count:
		var total := 0
		for c: Vector2i in visuals._tree_rows:
			total += (visuals._tree_rows[c][0][k] as Array).size()
		var key := ParkVisuals.TREE_KEYS[k]
		_check(total > 0, "the demo draws %s" % key)
		if k >= ParkVisuals.MERGED_KINDS:
			_check(visuals._tree_meshes[k].get_aabb().size.y >= ParkMap.GIANT_CROWN, "%s reaches crown height" % key)
		print("TREETEST %s: %d trees" % [key, total])


## The kernel's surface against the engine's from the same trees.
func _compare(visuals: ParkVisuals, rows: Array, whole: bool) -> void:
	var job := ParkVisuals.MergeJob.new()
	job.rows = rows
	job.whole = whole
	var t0 := Time.get_ticks_usec()
	visuals._merge_work(job)
	var kernel_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var ours: Dictionary = job.surface
	t0 = Time.get_ticks_usec()
	var ref := _reference(visuals, rows, whole)
	var engine_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var label := "whole" if whole else "simple"
	print("TREETEST %s: %d vertices, kernel %.1f ms (worker), engine's conversion %.1f ms" % [label, job.verts, kernel_ms, engine_ms])
	for key in ["format", "vertex_count", "index_count"]:
		_check(ours.get(key) == ref.get(key), "%s: %s %s, the engine's %s" % [label, key, ours.get(key), ref.get(key)])
	var vc: int = ref.get("vertex_count", 0)
	var vd: PackedByteArray = ours.get("vertex_data", PackedByteArray())
	var rd: PackedByteArray = ref.get("vertex_data", PackedByteArray())
	_check(vd.size() == rd.size(), "%s: vertex data %d bytes, the engine's %d" % [label, vd.size(), rd.size()])
	if vd.size() == rd.size() and vc > 0:
		var a := vd.slice(0, vc * 12).to_float32_array()
		var b := rd.slice(0, vc * 12).to_float32_array()
		var worst := 0.0
		for i in a.size():
			worst = maxf(worst, absf(a[i] - b[i]))
		_check(worst < 1e-5, "%s: points differ by up to %f m" % [label, worst])
		var na := vd.slice(vc * 12)
		var nb := rd.slice(vc * 12)
		var off := 0
		var steps := 0
		for i in range(0, na.size(), 2):
			var d := absi(na.decode_u16(i) - nb.decode_u16(i))
			steps = maxi(steps, d)
			if d > 1:
				off += 1
		_check(off == 0, "%s: %d normal or tangent values more than one step off (worst %d)" % [label, off, steps])
		print("TREETEST %s: points within %.7f m, normals and tangents within %d steps" % [label, worst, steps])
	for key in ["attribute_data", "index_data"]:
		_check(ours.get(key) == ref.get(key), "%s: %s differs from the engine's" % [label, key])
	var lods_a: Array = ours.get("lods", [])
	var lods_b: Array = ref.get("lods", [])
	_check(lods_a.size() == lods_b.size(), "%s: %d levels of detail, the engine's %d" % [label, lods_a.size(), lods_b.size()])
	for l in mini(lods_a.size(), lods_b.size()):
		_check(is_equal_approx(float(lods_a[l]["edge_length"]), float(lods_b[l]["edge_length"])), "%s: level %d's error" % [label, l])
		_check(lods_a[l]["index_data"] == lods_b[l]["index_data"], "%s: level %d's index differs" % [label, l])
	var box_a: AABB = ours.get("aabb", AABB())
	var box_b: AABB = ref.get("aabb", AABB())
	_check(box_a.position.distance_to(box_b.position) < 1e-3 and box_a.size.distance_to(box_b.size) < 1e-3, "%s: box %s, the engine's %s" % [label, box_a, box_b])
	# And the engine takes it.
	var mesh := ArrayMesh.new()
	RenderingServer.mesh_add_surface(mesh.get_rid(), ours)
	var back: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), 0)
	_check(int(back.get("vertex_count", -1)) == job.verts, "%s: the engine holds %s vertices of %d" % [label, back.get("vertex_count"), job.verts])


## The same surface the plain way: arrays in GDScript, converted by the engine.
func _reference(visuals: ParkVisuals, rows: Array, whole: bool) -> Dictionary:
	var packed := visuals.tree_input(rows, whole)
	var trees: PackedFloat32Array = packed[0]
	var mf := visuals._tree_model_f
	var mi := visuals._tree_model_i
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var levels: Array[PackedInt32Array] = []
	var n_levels := visuals._tree_levels_at.size() if whole else 0
	for _l in n_levels:
		levels.append(PackedInt32Array())
	var c0 := PackedFloat32Array()
	var S := ParkVisuals.TREE_SLOT
	for t in trees.size() / 14:
		var slot := int(trees[t * 14])
		var xf := Transform3D(Basis(Vector3(trees[t * 14 + 1], trees[t * 14 + 4], trees[t * 14 + 7]),
			Vector3(trees[t * 14 + 2], trees[t * 14 + 5], trees[t * 14 + 8]),
			Vector3(trees[t * 14 + 3], trees[t * 14 + 6], trees[t * 14 + 9])),
			Vector3(trees[t * 14 + 10], trees[t * 14 + 11], trees[t * 14 + 12]))
		var turn := Transform3D(Basis(Vector3.UP, trees[t * 14 + 13]), Vector3.ZERO)
		var v0 := mi[slot * S]
		var nv := mi[slot * S + 1]
		var base := points.size()
		# The tree's root, then its layer, size and turn packed in one (foliage_merged.gdshader).
		var size := clampi(roundi(xf.basis.x.length() * 128.0), 1, 255)
		var spin := roundi(trees[t * 14 + 13] / TAU * 4096.0) % 4096
		var code := float((clampi(mi[slot * S + 6], 0, 7) << 20) | (size << 12) | spin)
		var custom := PackedFloat32Array([xf.origin.x, xf.origin.y, xf.origin.z, code])
		for k in nv:
			var f := (v0 + k) * 8
			points.append(xf * Vector3(mf[f], mf[f + 1], mf[f + 2]))
			normals.append(turn * Vector3(mf[f + 3], mf[f + 4], mf[f + 5]))
			uvs.append(Vector2(mf[f + 6], mf[f + 7]))
			c0.append_array(custom)
		var own := mi.slice(mi[slot * S + 2], mi[slot * S + 2] + mi[slot * S + 3])
		var simple := mi.slice(mi[slot * S + 4], mi[slot * S + 4] + mi[slot * S + 5])
		for v in own:
			index.append(v + base)
		for l in n_levels:
			var use: PackedInt32Array = simple if (visuals._tree_masks[slot] >> l) & 1 else own
			for v in use:
				levels[l].append(v + base)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_INDEX] = index
	var lods := {}
	for l in n_levels:
		lods[visuals._tree_levels_at[l]] = levels[l]
	if points.is_empty():
		return {}
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, ParkVisuals.TREE_FLAGS)
	return RenderingServer.mesh_get_surface(mesh.get_rid(), 0)


## Whole near the camera, simple further off, MultiMeshes after a change.
func _switching(main: Node, visuals: ParkVisuals, c: Vector2i) -> void:
	var cam: Camera3D = visuals.get_viewport().get_camera_3d()
	_check(cam != null, "a camera")
	if cam == null or c.x < 0:
		return
	visuals._merging = true
	var side := ParkVisuals.CHUNK * Game.CELL
	var middle := Vector3((c.x + 0.5) * side, 0, (c.y + 0.5) * side)
	middle.y = main.terrain.height_at(middle.x, middle.z) + 3.0
	cam.global_position = middle
	_settle(visuals)
	_check(visuals._tree_state.get(c, -1) == ParkVisuals.FROM_WHOLE, "the chunk under the camera is drawn whole from its mesh (state %s)" % visuals._tree_state.get(c, -1))
	_check(_drawn_right(visuals, c), "the chunk under the camera: its mesh shown, its MultiMeshes hidden")
	var simple := 0
	for other: Vector2i in visuals._tree_state:
		if visuals._tree_state[other] == ParkVisuals.FROM_SIMPLE:
			simple += 1
			_check(_drawn_right(visuals, other), "chunk %s: its simple mesh shown, its MultiMeshes hidden" % other)
	_check(simple > 0, "chunks further off drawn from their simple meshes")
	var whole_mesh: MeshInstance3D = visuals._tree_merged[c][1]
	var before := int(whole_mesh.mesh.get_meta("verts", 0)) if whole_mesh.mesh != null else 0
	# A tree more in the chunk: back to its MultiMeshes, then merged again with it.
	var map: ParkMap = main.map
	var planted := Vector2i(-1, -1)
	for z in range(c.y * ParkVisuals.CHUNK, (c.y + 1) * ParkVisuals.CHUNK):
		for x in range(c.x * ParkVisuals.CHUNK, (c.x + 1) * ParkVisuals.CHUNK):
			if planted.x < 0 and map.can_place_tree(Vector2i(x, z)):
				planted = Vector2i(x, z)
	_check(planted.x >= 0, "a free cell for a tree")
	if planted.x < 0:
		return
	map.add_tree(planted)
	visuals._rebuild_trees()
	visuals._tree_levels()
	_check(visuals._tree_state.get(c, -1) == ParkVisuals.FROM_MULTIMESH, "after a change the chunk is drawn by its MultiMeshes until made again")
	_settle(visuals)
	_check(visuals._tree_state.get(c, -1) == ParkVisuals.FROM_WHOLE, "made again, the chunk is drawn whole from its mesh")
	var after := int(whole_mesh.mesh.get_meta("verts", 0)) if whole_mesh.mesh != null else 0
	_check(after > before, "the new mesh holds the new tree (%d vertices, %d before)" % [after, before])
	print("TREETEST switching: %d chunks whole, %d simple, whole within %.0f m, %d vertices in the chunk before the tree and %d after" % [
		visuals._tree_state.values().count(ParkVisuals.FROM_WHOLE), simple, visuals._merge_r, before, after])
	map.remove_tree(planted)


## Every wanted mesh made (the worker waited for), as frames would.
func _settle(visuals: ParkVisuals) -> void:
	for _i in 400:
		visuals._trees_dirty = true
		visuals._tree_levels()
		if visuals._merge_task >= 0:
			while not WorkerThreadPool.is_task_completed(visuals._merge_task):
				OS.delay_msec(1)
		elif visuals._merge_next.is_empty():
			return


func _drawn_right(visuals: ParkVisuals, c: Vector2i) -> bool:
	var how: int = visuals._tree_state[c]
	for k in ParkVisuals.MERGED_KINDS:
		var mmi: MultiMeshInstance3D = visuals._tree_chunks.get(Vector3i(c.x, c.y, k))
		if mmi != null and mmi.visible:
			return false
	var pair: Array = visuals._tree_merged.get(c, [])
	if pair.is_empty():
		return false
	var shown: MeshInstance3D = pair[1 if how == ParkVisuals.FROM_WHOLE else 0]
	var other: MeshInstance3D = pair[0 if how == ParkVisuals.FROM_WHOLE else 1]
	return shown.visible and shown.mesh != null and not other.visible
