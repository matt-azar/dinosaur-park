class_name ShaderWarm
extends RefCounted
## Pre-compiles both orbit (split parallel) and walk (orthogonal) shadow
## variants of every active Compatibility shader during the park's first frames
## and after any shadow-quality change, preventing multi-second stalls on first
## entry into walk mode or after changing graphics presets
## (0.3.1 scripts/util/shader_warm.gd).

const TexLib = preload("res://scripts/tex.gd")

var _done := false
var _frame := 0
var _unshadowed := false
var _saved_cover: Array[bool] = []
var _saved_water: Array[bool] = []
var _saved_far_visible := false
var _saved_overlay_visible := false
var _has_saved := false
var _specks: Array[MeshInstance3D] = []
var _dummy_white: ImageTexture
var _dummy_inst: ImageTexture
var _dummy_bones: ImageTexture
var _dummy_far: ImageTexture
var _speck_mesh: QuadMesh
var _speck_mats: Array[Dictionary] = []


func is_done() -> bool:
	return _done


func cleanup(host_node: Node = null) -> void:
	_restore_saved(host_node)
	_free_specks()
	_speck_mats.clear()
	_speck_mesh = null
	_dummy_white = null
	_dummy_inst = null
	_dummy_bones = null
	_dummy_far = null


func reset(host_node: Node = null) -> void:
	_restore_saved(host_node)
	_free_specks()
	_done = false
	_frame = 0
	_unshadowed = false


func _restore_saved(host_node: Node) -> void:
	if not _has_saved or host_node == null:
		_saved_cover.clear()
		_saved_water.clear()
		_has_saved = false
		return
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
	_has_saved = false


func _free_specks() -> void:
	for s: MeshInstance3D in _specks:
		if s != null and is_instance_valid(s):
			s.material_override = null
			s.mesh = null
			if s.get_parent() != null:
				s.get_parent().remove_child(s)
			s.free()
	_specks.clear()


func _ensure_dummy_resources(host_node: Node) -> void:
	if _speck_mesh != null:
		return
	_speck_mesh = QuadMesh.new()
	_speck_mesh.size = Vector2(1.0, 1.0)
	var wimg := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	wimg.set_pixel(0, 0, Color(1.0, 1.0, 1.0, 1.0))
	_dummy_white = ImageTexture.create_from_image(wimg)

	var iimg := Image.create(4, 1, false, Image.FORMAT_RGBAF)
	iimg.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 0.0))
	iimg.set_pixel(1, 0, Color(0.0, 0.0, 0.0, 0.0))
	iimg.set_pixel(2, 0, Color(1.0, 1.0, 1.0, 1.0))
	iimg.set_pixel(3, 0, Color(0.0, 0.0, 0.0, 0.0))
	_dummy_inst = ImageTexture.create_from_image(iimg)

	var bimg := Image.create(3, 1, false, Image.FORMAT_RGBAF)
	bimg.set_pixel(0, 0, Color(1.0, 0.0, 0.0, 0.0))
	bimg.set_pixel(1, 0, Color(0.0, 1.0, 0.0, 0.0))
	bimg.set_pixel(2, 0, Color(0.0, 0.0, 1.0, 0.0))
	_dummy_bones = ImageTexture.create_from_image(bimg)

	var fimg := Image.create(2, 1, false, Image.FORMAT_RGBAF)
	fimg.set_pixel(0, 0, Color(0.0, 0.0, 0.0, 1.0))
	fimg.set_pixel(1, 0, Color(1.0, 1.0, 1.0, 1.0))
	_dummy_far = ImageTexture.create_from_image(fimg)

	_speck_mats.clear()
	for entry: Dictionary in [
		{"shader": host_node.model_shader, "shadow": true},
		{"shader": host_node.cutout_shader, "shadow": true},
		{"shader": host_node.glass_shader, "shadow": false},
	]:
		var sh: Shader = entry.shader
		if sh == null:
			continue
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("albedo_tex", _dummy_white)
		m.set_shader_parameter("normal_tex", _dummy_white)
		m.set_shader_parameter("orm_tex", _dummy_white)
		m.set_shader_parameter("inst_tex", _dummy_inst)
		m.set_shader_parameter("bones_tex", _dummy_bones)
		m.set_shader_parameter("surface_tex", host_node.surface_tex)
		m.set_shader_parameter("scale_tex", host_node.scale_tex)
		m.set_shader_parameter("scale_normal", host_node.scale_normal_tex)
		_speck_mats.append({"mat": m, "shadow": bool(entry.shadow)})

	if host_node.far_tree_shader != null and host_node.far_tree_mat != null:
		var fm: ShaderMaterial = host_node.far_tree_mat.duplicate()
		fm.set_shader_parameter("far_tree_tex", _dummy_far)
		_speck_mats.append({"mat": fm, "shadow": false})


func _spawn_specks(host_node: Node) -> void:
	_free_specks()
	var cam: Camera3D = host_node.cam
	var parent: Node = host_node.scene_root
	if cam == null or parent == null:
		return
	_ensure_dummy_resources(host_node)
	var entries: Array[Dictionary] = []
	if host_node.ground_mat != null:
		entries.append({"mat": host_node.ground_mat, "shadow": true})
	if host_node.cover_mat != null:
		entries.append({"mat": host_node.cover_mat, "shadow": false})
	if host_node.water_mat != null:
		entries.append({"mat": host_node.water_mat, "shadow": false})
	if host_node.overlay_mat != null:
		entries.append({"mat": host_node.overlay_mat, "shadow": false})
	for e: Dictionary in _speck_mats:
		entries.append(e)
	for e: Dictionary in entries:
		var s := MeshInstance3D.new()
		s.mesh = _speck_mesh
		s.material_override = e.mat
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(e.shadow) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.extra_cull_margin = 16000.0
		parent.add_child(s)
		_specks.append(s)
	_place_specks(host_node)


func _place_specks(host_node: Node) -> void:
	var cam: Camera3D = host_node.cam
	if cam == null or _specks.is_empty():
		return
	var basis := cam.global_transform.basis.scaled(Vector3.ONE * 0.001)
	var pos := cam.global_position - cam.global_transform.basis.z * 2.0
	var xf := Transform3D(basis, pos)
	for s: MeshInstance3D in _specks:
		if s != null and is_instance_valid(s):
			s.global_transform = xf


## Call once per frame while in an active park. Returns true while warming.
func step(host_node: Node) -> bool:
	if _done:
		return false
	var sun: DirectionalLight3D = host_node.sun
	if DisplayServer.get_name() == "headless" or sun == null:
		TexLib.warm_up()
		_done = true
		return false
	_frame += 1
	if not sun.shadow_enabled and _frame == 1:
		_unshadowed = true
		TexLib.warm_up()
		_spawn_specks(host_node)
		return true
	if _unshadowed:
		_free_specks()
		_done = true
		return false
	if _frame == 1:
		TexLib.warm_up()
		_spawn_specks(host_node)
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
		_has_saved = true
		if host_node.shadow_walking:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if host_node.shadow_level >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		return true
	if _frame == 2:
		# Frame 2: restore active shadow mode while keeping specks drawn for one
		# more frame. host.gd recomputes chunk/far_tree/overlay visibility each
		# frame before step(), so drop saved booleans instead of overwriting it.
		host_node._apply_shadows(host_node.shadow_level, host_node.shadow_walking)
		_saved_cover.clear()
		_saved_water.clear()
		_has_saved = false
		_place_specks(host_node)
		return true
	# Frame 3: remove warm-up specks and finish.
	_free_specks()
	_done = true
	return false
