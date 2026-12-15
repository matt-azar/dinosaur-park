extends SceneTree
## Run with godot --headless --fixed-fps 60 -s tools/profile/engine_overhead.gd -- --showcase --preset=1 --crowd=350 --framecost=1500
## Sample before the cost window so the tree walk does not count as game work.

var mark_script: Script
var meshes := {}
var frames := 0
var next_sample_ms := 0

func _initialize() -> void:
	change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene"))

func _process(_delta: float) -> bool:
	if current_scene == null:
		return false
	frames += 1
	if frames == 290:
		var kinds := {}
		var processing := {}
		# Inner classes have no resource path. Resolve after the autoloads start.
		var sim_script: Script = root.get_node("Sim").get_script()
		mark_script = sim_script.get_script_constant_map()["Mark"]
		_count(root, kinds, processing)
		_rank("nodes", kinds)
		_rank("processing", processing)
		_rank("meshes", meshes)
	if frames >= 300 and Time.get_ticks_msec() >= next_sample_ms:
		next_sample_ms = Time.get_ticks_msec() + 1000
		print("PROFILE frame=%d physics_us=%.1f 2D=%d/%d/%d 3D=%d/%d/%d" % [
			frames, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1e6,
			Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
			Performance.get_monitor(Performance.PHYSICS_2D_COLLISION_PAIRS),
			Performance.get_monitor(Performance.PHYSICS_2D_ISLAND_COUNT),
			Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
			Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
			Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT)])
	return false

func _count(node: Node, kinds: Dictionary, processing: Dictionary) -> void:
	var script := node.get_script() as Script
	var kind := node.get_class() if script == null else script.resource_path.get_file()
	if script == mark_script:
		kind = "Sim.Mark"
	elif kind.is_empty():
		kind = node.get_class()
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		var parent := node.get_parent()
		while parent != null and parent.get_script() == null:
			parent = parent.get_parent()
		var owner_kind := "unscripted" if parent == null else (parent.get_script() as Script).resource_path.get_file()
		meshes[owner_kind] = meshes.get(owner_kind, 0) + 1
	kinds[kind] = kinds.get(kind, 0) + 1
	if node.is_processing() and node.can_process():
		processing[kind] = processing.get(kind, 0) + 1
	for child in node.get_children(true):
		_count(child, kinds, processing)

func _rank(label: String, counts: Dictionary) -> void:
	var keys := counts.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return counts[a] > counts[b] if counts[a] != counts[b] else a < b)
	var total := 0
	for key: String in keys:
		total += counts[key]
		print("TREE %s %s %d" % [label, key, counts[key]])
	print("TREE %s total %d" % [label, total])
