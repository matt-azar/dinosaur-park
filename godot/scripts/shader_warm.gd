class_name ShaderWarm
extends RefCounted
## Pre-warms every model ArrayMesh part and pre-compiles both orbit (split
## parallel) and walk (orthogonal) shadow variants of every active Compatibility
## shader — matching MultiMesh, exact vertex attribute formats, all shadow-cast
## modes, and Omni/Spot forward-light variants — during the park's first frames
## and after any shadow-quality change (0.3.1 scripts/util/shader_warm.gd).

const TexLib = preload("res://scripts/tex.gd")

var _done := false
var _frame := 0
var _unshadowed := false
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
## The warm-up's states in order: the other shadow mode first, then the
## park's own, each with the warm-up lights on, then off (built at frame 1).
var _states: Array[Dictionary] = []
var _state := 0
## How many of this state's things (`_things`) are shown so far, and how many
## more the next frame shows (doubled after a quick frame, halved after a slow
## one, so the bar moves several times a second even where compiles are slow).
var _shown := 0
var _batch := 1
var _last_us := 0
var _usual_ms := 0.0
## Original visual layers of the park's nodes, put back when done.
var _layers := {}
## The camera and sun masks put back when done.
var _cam_mask := -1
var _sun_mask := -1

## The specks' own visual layer, and the layer added to whatever this frame
## shows. While warming, the camera and the sun see only these two, so the
## park compiles a few shaders a frame instead of all in one long frame.
const WARM_BIT := 1 << 18
const SHOWN_BIT := 1 << 17
## A frame quicker than this (or than three usual warm-up frames, on slow
## hardware) shows twice as many things the next time.
const BUDGET_MS := 120.0
## The most new things a frame shows: one compile can take seconds.
const MAX_BATCH := 64


func is_done() -> bool:
	return _done


func cleanup(_host_node: Node = null) -> void:
	_free_specks()
	_speck_mats.clear()
	_model_speck_mesh = null
	_ground_speck_mesh = null
	_overlay_speck_mesh = null
	_quad_speck_mesh = null
	_dummy_white = null
	_dummy_inst = null
	_dummy_bones = null
	_dummy_far = null


func reset(host_node: Node = null, _clear_parts: bool = false) -> void:
	_free_specks()
	_restore(host_node)
	_done = false
	_frame = 0
	_unshadowed = false
	_states.clear()


## How far the warm-up has come, 0 to 1 (1 once done). The loading screen
## stays over the park until this reaches 1 (host.gd `set_warm`).
func progress() -> float:
	if _done:
		return 1.0
	if _states.is_empty():
		return 0.0
	var count := maxi(1, _count)
	return clampf((float(_state) + float(_shown) / float(count)) / float(_states.size()), 0.0, 0.99)


var _count := 0


## The specks, then the park's nodes and model slots, in a fixed order.
func _things(host_node: Node) -> Array:
	var out := []
	# First the specks, one for each shader and shadow setting, so the
	# park's own things mostly find their variants built. A speck goes in
	# as [node]: shown by its visibility, on its own layer.
	for n: Node3D in _specks:
		out.append([n])
	for n: Node3D in _mm_specks:
		out.append([n])
	for group: Array in [host_node.terrain_chunks, host_node.cover_chunks, host_node.water_chunks]:
		for n: Node3D in group:
			if n != null and is_instance_valid(n):
				out.append(n)
	for n: Node3D in [host_node.sky_dome, host_node.far_tree_inst, host_node.world_overlay]:
		if n != null and is_instance_valid(n):
			out.append(n)
	var keys: Array = host_node.slots.keys()
	keys.sort()
	for key in keys:
		out.append(host_node.slots[key])
	return out


## Shows the first `shown` things to the camera and the sun, hides the rest.
func _show_first(host_node: Node, things: Array, shown: int) -> void:
	var cam: Camera3D = host_node.cam
	var sun: DirectionalLight3D = host_node.sun
	if _cam_mask < 0 and cam != null:
		_cam_mask = cam.cull_mask
	if _sun_mask < 0 and sun != null:
		_sun_mask = sun.light_cull_mask
	if cam != null:
		cam.cull_mask = WARM_BIT | SHOWN_BIT
	# Own shadows keep the sun off every instance (cull mask 0).
	if sun != null and sun.light_cull_mask != 0:
		sun.light_cull_mask = WARM_BIT | SHOWN_BIT
	# A light is drawn only where the camera sees its layer: the sun and
	# the warm-up's lights join the shown layer, or nothing compiles lit.
	for light in _lights(host_node):
		if not _layers.has(light):
			_layers[light] = light.layers
		light.layers = int(_layers[light]) | SHOWN_BIT
	var i := 0
	for t in things:
		var on := i < shown
		i += 1
		if t is Dictionary:
			var slot: Dictionary = t
			# A slot drawn nowhere (an own-shadow shadow-only slot) keeps 0.
			var own_shadow_only: bool = host_node.sun_shadow.active() and slot.cast == RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			if not own_shadow_only:
				RenderingServer.instance_set_layer_mask(slot.inst, (1 | SHOWN_BIT) if on else 1)
		elif t is Array:
			var speck: Node3D = (t as Array)[0]
			if speck != null and is_instance_valid(speck):
				speck.visible = on
		else:
			var n: VisualInstance3D = t
			if not _layers.has(n):
				_layers[n] = n.layers
			var base: int = _layers[n]
			n.layers = (base | SHOWN_BIT) if on else (base & ~SHOWN_BIT)


func _lights(host_node: Node) -> Array[Light3D]:
	var out: Array[Light3D] = []
	for parent: Node in [host_node, host_node.scene_root]:
		if parent == null:
			continue
		for ch in parent.get_children():
			if ch is Light3D:
				out.append(ch)
	return out


## Puts back the masks and layers the warm-up changed.
func _restore(host_node: Node) -> void:
	for n in _layers:
		if is_instance_valid(n):
			(n as VisualInstance3D).layers = _layers[n]
	_layers.clear()
	if host_node == null:
		return
	# _show_all showed every chunk and the overlay. The host sets their
	# visibility only on change (item-214): have it set them all again.
	host_node.terrain_vis_mode = -1
	host_node.cover_boxes_dirty = true
	if host_node.host != null:
		host_node.host.overlay_dirty()
	for key in host_node.slots:
		host_node._slot_layers(host_node.slots[key])
	var cam: Camera3D = host_node.cam
	var sun: DirectionalLight3D = host_node.sun
	if _cam_mask >= 0 and cam != null:
		cam.cull_mask = _cam_mask
	# _apply_shadows sets the sun's mask itself. Put back only the warm-up's.
	if _sun_mask >= 0 and sun != null and sun.light_cull_mask == (WARM_BIT | SHOWN_BIT):
		sun.light_cull_mask = _sun_mask
	_cam_mask = -1
	_sun_mask = -1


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


## The specks: one small triangle for each shader and shadow-cast setting the
## park draws, with the park's vertex formats and MultiMesh use, on `layer`.
## Not yet in a tree. Shared by this warm-up and the title's (ShaderStage).
## The ground, cover and water materials appear with the first terrain, so
## before that the specks carry their own materials of the same shaders: a
## variant belongs to the shader, not to the material.
func make_specks(host_node: Node, layer: int) -> Array[GeometryInstance3D]:
	_ensure_dummy_resources(host_node)
	var out: Array[GeometryInstance3D] = []
	# Single-mesh terrain/water/overlay/sky specks matching exact vertex formats.
	var single_entries: Array[Dictionary] = []
	var ground: Material = host_node.ground_mat if host_node.ground_mat != null else _own_mat(host_node.ground_solid_shader)
	var cover: Material = host_node.cover_mat if host_node.cover_mat != null else _own_mat(host_node.ground_shader)
	var water: Material = host_node.water_mat if host_node.water_mat != null else _own_mat(host_node.water_shader)
	if ground != null:
		single_entries.append({"mat": ground, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_ON})
		# Medium and below: the ground casts no sun shadow (host._terrain_cast).
		single_entries.append({"mat": ground, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if cover != null:
		single_entries.append({"mat": cover, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if water != null:
		single_entries.append({"mat": water, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if host_node.overlay_mat != null:
		single_entries.append({"mat": host_node.overlay_mat, "mesh": _overlay_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	if host_node.sky_mat != null:
		single_entries.append({"mat": host_node.sky_mat, "mesh": _ground_speck_mesh, "cast": GeometryInstance3D.SHADOW_CASTING_SETTING_OFF})
	for e: Dictionary in single_entries:
		var s := MeshInstance3D.new()
		s.mesh = e.mesh
		s.material_override = e.mat
		s.cast_shadow = int(e.cast)
		s.extra_cull_margin = 16000.0
		s.layers = layer
		out.append(s)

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
		mmi.layers = layer
		out.append(mmi)
	return out


func _own_mat(sh: Shader) -> ShaderMaterial:
	if sh == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _spawn_specks(host_node: Node) -> void:
	_free_specks()
	var cam: Camera3D = host_node.cam
	var parent: Node = host_node.scene_root
	if cam == null or parent == null:
		return
	for s: GeometryInstance3D in make_specks(host_node, WARM_BIT):
		parent.add_child(s)
		if s is MultiMeshInstance3D:
			_mm_specks.append(s)
		else:
			_specks.append(s)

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
##
## Every shader variant the park can draw is compiled here, under the loading
## screen, so none compiles the first time the camera meets it (a cover-shader
## compile stalled the exhibit view 550 ms on mjapc, 2026-12-20). Godot keys a
## variant by shadow mode and by whether point or spot lights touch the object,
## so the park and the specks are drawn in both shadow modes, once with the
## warm-up lights on and once with them off.
##
## Under the loading screen (`covered`), in each of those four states the
## park is shown a few things at a time (the specks, then the ground chunks,
## sky, far trees, overlay and model slots), so each frame compiles a few
## shaders and the loading bar moves while they compile, instead of the screen freezing for many seconds (Matt, 2026-12-20:
## the bar sat at 92% through a 42 s load). Cover, water, far trees and the
## overlay are forced on in every warm frame (host.gd sets their visibility
## again each frame before this runs, so nothing has to be put back).
func step(host_node: Node, covered: bool = false) -> bool:
	if _done:
		return false
	if _frame <= 4:
		# Models finish loading over the park's first frames: catch the parts
		# that appear after the first call instead of building them mid-play.
		host_node.warm_all_parts()
	var sun: DirectionalLight3D = host_node.sun
	if DisplayServer.get_name() == "headless" or sun == null:
		TexLib.warm_up()
		_done = true
		return false
	_frame += 1
	var now := Time.get_ticks_usec()
	if _frame == 1:
		_unshadowed = not sun.shadow_enabled
		TexLib.warm_up()
		_spawn_specks(host_node)
		_states.clear()
		# The game cannot save compiled programs in the browser: only the
		# park's own shadow mode here, the other one on first use.
		for other: bool in ([false] if _unshadowed or OS.has_feature("web") else [true, false]):
			for lit: bool in [true, false]:
				_states.append({"other": other, "lit": lit})
		_state = 0
		_shown = 0
		_batch = 1
		_usual_ms = 0.0
		_enter_state(host_node, -1)
	else:
		# The frame just drawn: slow when it compiled (well over a usual frame
		# of the warm-up), so the next shows fewer new things. A usual frame
		# grows as more of the park is shown, so it follows every frame, a
		# compile counting only as twice a usual one.
		var spent := (now - _last_us) / 1000.0
		if spent > maxf(BUDGET_MS, 3.0 * _usual_ms):
			_batch = maxi(1, _batch / 4)
		else:
			_batch = mini(_batch * 2, MAX_BATCH)
		_usual_ms = spent if _usual_ms <= 0.0 else lerpf(_usual_ms, minf(spent, 2.0 * _usual_ms), 0.3)
	_last_us = now
	var things := _things(host_node)
	_count = things.size()
	if _shown >= _count:
		_state += 1
		_shown = 0
		if _state >= _states.size():
			_free_specks()
			_restore(host_node)
			_done = true
			return false
		# A new state compiles everything anew: start small again.
		_batch = 1
		_enter_state(host_node, _state - 1)
	if not covered:
		# In play (a new preset, or a park opened with no loading screen)
		# the park stays whole: each state in one frame, as before.
		_batch = _count
	_shown = mini(_count, _shown + _batch)
	_show_all(host_node)
	_place_specks(host_node)
	_show_first(host_node, things, _shown)
	return true


## Sets the sun's shadow mode and the warm-up lights for `_state`.
func _enter_state(host_node: Node, before: int) -> void:
	var sun: DirectionalLight3D = host_node.sun
	var at: Dictionary = _states[_state]
	if before < 0 or _states[before].other != at.other:
		if at.other:
			# The mode the park is not in now: walk mode's maps in orbit
			# view, the orbit view's in walk mode.
			sun.directional_shadow_mode = host_node.shadow_mode(host_node.shadow_level, not host_node.shadow_walking)
		elif not _unshadowed:
			host_node._apply_shadows(host_node.shadow_level, host_node.shadow_walking)
	_light_specks(bool(at.lit))


func _light_specks(lit: bool) -> void:
	if _warm_omni != null and is_instance_valid(_warm_omni):
		_warm_omni.visible = lit
	if _warm_spot != null and is_instance_valid(_warm_spot):
		_warm_spot.visible = lit


func _show_all(host_node: Node) -> void:
	for n: MeshInstance3D in host_node.cover_chunks:
		n.visible = true
	for n: MeshInstance3D in host_node.water_chunks:
		n.visible = true
	if host_node.far_tree_inst != null:
		host_node.far_tree_inst.visible = true
	if host_node.world_overlay != null:
		host_node.world_overlay.visible = true
