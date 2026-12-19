class_name ShaderWarm
extends RefCounted
## Pre-warms every model ArrayMesh part and pre-compiles both orbit (split
## parallel) and walk (orthogonal) shadow variants of every active Compatibility
## shader — matching MultiMesh, exact vertex attribute formats, all shadow-cast
## modes, and Omni/Spot forward-light variants — during the park's first frames
## and after any shadow-quality change (0.3.1 scripts/util/shader_warm.gd).

const TexLib = preload("res://scripts/tex.gd")

var _done := false
var _parts_warmed := false
var _frame := 0
var _unshadowed := false
var _saved_cover: Array[bool] = []
var _saved_water: Array[bool] = []
var _saved_far_visible := false
var _saved_overlay_visible := false
var _has_saved := false
var _specks: Array[Node3D] = []
var _mm_specks: Array[MultiMeshInstance3D] = []
var _warm_omni: OmniLight3D
var _warm_spot: SpotLight3D
var _dummy_white: ImageTexture
var _dummy_inst: ImageTexture
var _dummy_bones: ImageTexture
var _dummy_far: ImageTexture
var _model_speck_mesh: ArrayMesh
var _ground_speck_mesh: ArrayMesh
var _overlay_speck_mesh: ArrayMesh
var _quad_speck_mesh: QuadMesh
var _speck_mats: Array[Dictionary] = []


func is_done() -> bool:
	return _done


func cleanup(host_node: Node = null) -> void:
	_restore_saved(host_node)
	_free_specks()
	_parts_warmed = false
	_speck_mats.clear()
	_model_speck_mesh = null
	_ground_speck_mesh = null
	_overlay_speck_mesh = null
	_quad_speck_mesh = null
	_dummy_white = null
	_dummy_inst = null
	_dummy_bones = null
	_dummy_far = null


func reset(host_node: Node = null, clear_parts: bool = false) -> void:
	_restore_saved(host_node)
	_free_specks()
	if clear_parts:
		_parts_warmed = false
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
	for s: MultiMeshInstance3D in _mm_specks:
		if s != null and is_instance_valid(s):
			s.material_override = null
			s.multimesh = null
			if s.get_parent() != null:
				s.get_parent().remove_child(s)
			s.free()
	_mm_specks.clear()
	for s: Node3D in _specks:
		if s != null and is_instance_valid(s):
			if s is MeshInstance3D:
				(s as MeshInstance3D).material_override = null
				(s as MeshInstance3D).mesh = null
			if s.get_parent() != null:
				s.get_parent().remove_child(s)
			s.free()
	_specks.clear()
	if _warm_omni != null and is_instance_valid(_warm_omni):
		if _warm_omni.get_parent() != null:
			_warm_omni.get_parent().remove_child(_warm_omni)
		_warm_omni.free()
	_warm_omni = null
	if _warm_spot != null and is_instance_valid(_warm_spot):
		if _warm_spot.get_parent() != null:
			_warm_spot.get_parent().remove_child(_warm_spot)
		_warm_spot.free()
	_warm_spot = null


func _make_model_speck_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0.0), Vector3(0.5, -0.5, 0.0), Vector3(0.0, 0.5, 0.0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.5, 1.0)])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, 0.0), Vector2(0.0, 0.0)])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	arrays[Mesh.ARRAY_CUSTOM1] = PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var m := ArrayMesh.new()
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return m


func _make_ground_speck_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0.0), Vector3(0.5, -0.5, 0.0), Vector3(0.0, 0.5, 0.0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([0.5, 0.5, 0.5, 0.0, 0.5, 0.5, 0.5, 0.0, 0.5, 0.5, 0.5, 0.0])
	var m := ArrayMesh.new()
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return m


func _make_overlay_speck_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0.0), Vector3(0.5, -0.5, 0.0), Vector3(0.0, 0.5, 0.0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array([1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0])
	arrays[Mesh.ARRAY_CUSTOM1] = PackedFloat32Array([0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0])
	var m := ArrayMesh.new()
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return m


func _ensure_dummy_resources(host_node: Node) -> void:
	if _model_speck_mesh != null:
		return
	_model_speck_mesh = _make_model_speck_mesh()
	_ground_speck_mesh = _make_ground_speck_mesh()
	_overlay_speck_mesh = _make_overlay_speck_mesh()
	_quad_speck_mesh = QuadMesh.new()
	_quad_speck_mesh.size = Vector2(1.0, 1.0)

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
		{"shader": host_node.model_shader, "casts": [
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		], "is_glass": false},
		{"shader": host_node.cutout_shader, "casts": [
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		], "is_glass": false},
		{"shader": host_node.glass_shader, "casts": [
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		], "is_glass": true},
	]:
		var sh: Shader = entry.shader
		if sh == null:
			continue
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("albedo_tex", _dummy_white)
		m.set_shader_parameter("normal_tex", _dummy_white)
		m.set_shader_parameter("orm_tex", _dummy_white)
		m.set_shader_parameter("noise_tex", host_node.noise_tex)
		m.set_shader_parameter("inst_tex", _dummy_inst)
		m.set_shader_parameter("bones_tex", _dummy_bones)
		if not bool(entry.is_glass):
			m.set_shader_parameter("surface_tex", host_node.surface_tex)
			m.set_shader_parameter("scale_tex", host_node.scale_tex)
			m.set_shader_parameter("scale_normal", host_node.scale_normal_tex)
		for cast_mode: int in entry.casts:
			_speck_mats.append({"mat": m, "mesh": _model_speck_mesh, "cast": cast_mode})

	if host_node.far_tree_shader != null and host_node.far_tree_mat != null:
		var fm: ShaderMaterial = host_node.far_tree_mat.duplicate()
		fm.set_shader_parameter("far_tree_tex", _dummy_far)
		_speck_mats.append({"mat": fm, "mesh": _quad_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})


func _spawn_specks(host_node: Node) -> void:
	_free_specks()
	var cam: Camera3D = host_node.cam
	var parent: Node = host_node.scene_root
	if cam == null or parent == null:
		return
	_ensure_dummy_resources(host_node)

	# Single-mesh terrain/water/overlay specks matching exact vertex formats.
	var single_entries: Array[Dictionary] = []
	if host_node.ground_mat != null:
		single_entries.append({"mat": host_node.ground_mat, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_ON})
	if host_node.cover_mat != null:
		single_entries.append({"mat": host_node.cover_mat, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if host_node.water_mat != null:
		single_entries.append({"mat": host_node.water_mat, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if host_node.overlay_mat != null:
		single_entries.append({"mat": host_node.overlay_mat, "mesh": _overlay_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	for e: Dictionary in single_entries:
		var s := MeshInstance3D.new()
		s.mesh = e.mesh
		s.material_override = e.mat
		s.cast_shadow = int(e.cast)
		s.extra_cull_margin = 16000.0
		parent.add_child(s)
		_specks.append(s)

	# MultiMesh specks matching _draw_models() and _draw_far_trees() specialization keys.
	var big_box := AABB(Vector3(-8000.0, -8000.0, -8000.0), Vector3(16000.0, 16000.0, 16000.0))
	for e: Dictionary in _speck_mats:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.use_custom_data = false
		mm.mesh = e.mesh
		mm.instance_count = 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = e.mat
		mmi.cast_shadow = int(e.cast)
		mmi.custom_aabb = big_box
		mmi.extra_cull_margin = 16000.0
		mmi.transform = Transform3D.IDENTITY
		parent.add_child(mmi)
		_mm_specks.append(mmi)

	# Tiny Omni/Spot lights at the specks to pre-compile forward-light variants.
	_warm_omni = OmniLight3D.new()
	_warm_omni.light_energy = 0.001
	_warm_omni.omni_range = 4.0
	_warm_omni.shadow_enabled = false
	parent.add_child(_warm_omni)

	_warm_spot = SpotLight3D.new()
	_warm_spot.light_energy = 0.001
	_warm_spot.spot_range = 4.0
	_warm_spot.spot_angle = 45.0
	_warm_spot.shadow_enabled = false
	parent.add_child(_warm_spot)

	_place_specks(host_node)


func _place_specks(host_node: Node) -> void:
	var cam: Camera3D = host_node.cam
	if cam == null:
		return
	var basis := cam.global_transform.basis.scaled(Vector3.ONE * 0.001)
	var pos := cam.global_position - cam.global_transform.basis.z * 2.0
	var xf := Transform3D(basis, pos)
	for s: Node3D in _specks:
		if s != null and is_instance_valid(s):
			s.global_transform = xf
	for mmi: MultiMeshInstance3D in _mm_specks:
		if mmi != null and is_instance_valid(mmi) and mmi.multimesh != null:
			mmi.global_transform = Transform3D.IDENTITY
			mmi.multimesh.set_instance_transform(0, xf)
	if _warm_omni != null and is_instance_valid(_warm_omni):
		_warm_omni.global_position = pos
	if _warm_spot != null and is_instance_valid(_warm_spot):
		_warm_spot.global_transform = Transform3D(cam.global_transform.basis, cam.global_position)


## Call once per frame while in an active park. Returns true while warming.
func step(host_node: Node) -> bool:
	if _done:
		return false
	if not _parts_warmed:
		_parts_warmed = true
		host_node.warm_all_parts()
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
	# Frame 3: remove warm-up specks/lights and finish.
	_free_specks()
	_done = true
	return false
