class_name ShaderWarm
extends RefCounted
## Pre-compiles both orbit (split parallel) and walk (orthogonal) shadow
## variants of every active Compatibility shader during the park's first two
## frames, preventing the multi-second stall on first entry into walk mode
## (0.3.1 scripts/util/shader_warm.gd).

const TexLib = preload("res://scripts/tex.gd")

var _done := false
var _frame := 0
var _saved_cover: Array[bool] = []
var _saved_water: Array[bool] = []
var _saved_far_visible := false
var _saved_overlay_visible := false


func is_done() -> bool:
	return _done


func reset() -> void:
	_done = false
	_frame = 0
	_saved_cover.clear()
	_saved_water.clear()


## Call once per frame while in an active park. Returns true while warming.
func step(host_node: Node) -> bool:
	if _done:
		return false
	var sun: DirectionalLight3D = host_node.sun
	if DisplayServer.get_name() == "headless" or sun == null or not sun.shadow_enabled:
		TexLib.warm_up()
		_done = true
		return false
	_frame += 1
	if _frame == 1:
		TexLib.warm_up()
		_saved_cover.clear()
		for n: MeshInstance3D in host_node.cover_chunks:
			_saved_cover.append(n.visible)
			n.visible = true
		_saved_water.clear()
		for n: MeshInstance3D in host_node.water_chunks:
			_saved_water.append(n.visible)
			n.visible = true
		if host_node.far_tree_inst != null:
			_saved_far_visible = host_node.far_tree_inst.visible
			host_node.far_tree_inst.visible = true
		if host_node.world_overlay != null:
			_saved_overlay_visible = host_node.world_overlay.visible
			host_node.world_overlay.visible = true
		if host_node.shadow_walking:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if host_node.shadow_level >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		return true
	# Frame 2: restore normal shadow mode and chunk visibility.
	host_node._apply_shadows(host_node.shadow_level, host_node.shadow_walking)
	for i in mini(_saved_cover.size(), host_node.cover_chunks.size()):
		host_node.cover_chunks[i].visible = _saved_cover[i]
	for i in mini(_saved_water.size(), host_node.water_chunks.size()):
		host_node.water_chunks[i].visible = _saved_water[i]
	if host_node.far_tree_inst != null:
		host_node.far_tree_inst.visible = _saved_far_visible
	if host_node.world_overlay != null:
		host_node.world_overlay.visible = _saved_overlay_visible
	_saved_cover.clear()
	_saved_water.clear()
	_done = true
	return false
