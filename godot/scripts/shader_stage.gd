class_name ShaderStage
extends RefCounted
## Compiles every shader variant the park can draw at the current preset
## while the title screen is up, so the first park load after a build
## compiles nothing (Matt, 2026-12-20: "a several-second-long hitch on the
## first load"). Godot keeps the compiled programs in user://shader_cache and
## the driver in its own cache, so later launches only reload them.
##
## Godot 4.7's Compatibility renderer compiles a variant the first time it
## draws a material with a new set of switches (docs/handoffs/title-shader-warm.md):
## whether fog is on, whether a sun is drawn and with which shadow map
## (orthogonal in walk mode, 2 or 4 splits in orbit view, none on Low), whether
## the fog has sun scatter (day) or not (night), whether point or spot lights
## touch the object, whether tone mapping runs in the scene or after it (glow,
## 3D scale), and for shadow casters the depth passes. Each state is drawn
## here with ShaderWarm's specks in an offscreen SubViewport with its own
## world, a copy of the park's environment and its own sun, so the title's
## own look never changes. A few specks a frame keep the title responsive:
## one compile can take a second on a slow laptop.

## A frame quicker than this, or than twice the usual frame (on software
## rendering a frame takes longer), compiled nothing: the next shows twice as
## many specks. Any slower frame goes back to one speck.
const QUICK_MS := 40.0
const MAX_BATCH := 64

var _vp: SubViewport
var _cam: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
var _omni: OmniLight3D
var _spot: SpotLight3D
var _specks: Array[GeometryInstance3D] = []
var _warm: ShaderWarm
var _states: Array[Dictionary] = []
var _state := -1
var _shown := 0
var _batch := 1
var _last_us := 0
var _start_us := 0
var _delay := 6 if OS.has_feature("web") else 0
var _longest_ms := 0.0
var _usual_ms := 0.0
var _longest_at := ""
var _last_batch := 0
var _frames := 0
var _done := false
var _level := -1
## The preset the stage was built for: a change on the title starts again.
var _sig := ""
var _host: Node


func is_done() -> bool:
	return _done


## Call once per title frame. Returns true while warming. `c` is the host's
## camera() array: the preset's 3D scale, MSAA, glow and shadow level.
func step(host_node: Node, c: PackedFloat32Array) -> bool:
	var sig := "%.3f %d %d %d" % [c[55], int(c[56]), int(c[57] > 0.5), _shadow_setting(c)]
	if sig != _sig and (_done or _vp != null):
		# A new preset chosen on the title: its variants differ.
		stop()
		_done = false
	_sig = sig
	if _done:
		return false
	var now := Time.get_ticks_usec()
	if _vp == null:
		if DisplayServer.get_name() == "headless":
			_done = true
			return false
		if _delay > 0:
			# Browser: draw the title's own first frames (each compiles for
			# seconds) before the warm-up adds its own compiles.
			_delay -= 1
			return true
		_build(host_node, c)
		_start_us = now
		_last_us = now
		_enter(0)
		_show()
		return true
	_frames += 1
	var spent := (now - _last_us) / 1000.0
	_last_us = now
	if spent > _longest_ms:
		_longest_ms = spent
		_longest_at = "state %d, specks %d-%d" % [_state, _shown - _last_batch, _shown - 1]
	# Grow only while nothing compiles: specks differ a lot in cost (the
	# sun's additive pass is the dearest), so after any compile go back to
	# one speck a frame.
	if _usual_ms <= 0.0 or spent < _usual_ms:
		_usual_ms = spent
	if spent > maxf(QUICK_MS, 2.0 * _usual_ms):
		_batch = 1
	else:
		_batch = mini(_batch * 2, MAX_BATCH)
		_usual_ms = lerpf(_usual_ms, spent, 0.1)
	if _shown >= _specks.size():
		if _state + 1 >= _states.size():
			print("[warm] title stage: %d states x %d specks in %.1f s, %d frames, longest frame %.0f ms (%s)" % [
				_states.size(), _specks.size(), (now - _start_us) / 1000000.0, _frames, _longest_ms, _longest_at])
			stop()
			_done = true
			return false
		_enter(_state + 1)
	_show()
	return true


## Frees the stage (the player left the title, or it is done). Unless done,
## the next step builds it again from the first state.
func stop() -> void:
	_states.clear()
	_state = -1
	_frames = 0
	_longest_ms = 0.0
	_usual_ms = 0.0
	if _vp != null and _host != null and is_instance_valid(_host):
		# Back to the filter the park's own shadow level wants.
		RenderingServer.directional_soft_shadow_filter_set_quality(_host.shadow_filter(maxi(0, _host.shadow_level)))
	if _vp != null and is_instance_valid(_vp):
		if _vp.get_parent() != null:
			_vp.get_parent().remove_child(_vp)
		_vp.free()
	_vp = null
	_specks.clear()
	_cam = null
	_sun = null
	_omni = null
	_spot = null
	if _warm != null:
		_warm.cleanup()
	_warm = null


func _build(host_node: Node, c: PackedFloat32Array) -> void:
	_host = host_node
	_level = _shadow_setting(c)
	# The soft-shadow filter is a variant switch too (host._apply_shadows).
	RenderingServer.directional_soft_shadow_filter_set_quality(host_node.shadow_filter(_level))
	_vp = SubViewport.new()
	_vp.size = Vector2i(64, 64)
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# host._place_camera's range: above 100% tone mapping moves to a post pass too.
	_vp.scaling_3d_scale = clampf(c[55], 0.5, 1.25)
	_vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(int(c[56]), 0, 2)]
	_vp.positional_shadow_atlas_size = 0
	host_node.add_child(_vp)
	# The park's environment as play sets it (host._light): fog on, glow by
	# the preset (the title itself has none).
	_env = (host_node.env as Environment).duplicate() as Environment
	_env.fog_enabled = true
	_env.glow_enabled = c[57] > 0.5
	_cam = Camera3D.new()
	_cam.environment = _env
	_cam.near = 0.05
	_cam.far = 50.0
	_vp.add_child(_cam)
	_cam.current = true
	_sun = DirectionalLight3D.new()
	_sun.shadow_blur = (host_node.sun as DirectionalLight3D).shadow_blur
	_sun.global_transform = Transform3D(Basis.looking_at(Vector3(-0.4, -0.8, -0.45)), Vector3.ZERO)
	_vp.add_child(_sun)
	_omni = OmniLight3D.new()
	_omni.light_energy = 0.001
	_omni.omni_range = 4.0
	_omni.shadow_enabled = false
	_omni.position = Vector3(0.0, 0.0, -2.0)
	_vp.add_child(_omni)
	_spot = SpotLight3D.new()
	_spot.light_energy = 0.001
	_spot.spot_range = 4.0
	_spot.spot_angle = 45.0
	_spot.shadow_enabled = false
	_vp.add_child(_spot)
	_warm = ShaderWarm.new()
	_specks = _warm.make_specks(host_node, 1)
	var at := Transform3D(Basis(), Vector3(0.0, 0.0, -2.0))
	for s in _specks:
		_vp.add_child(s)
		if s is MultiMeshInstance3D:
			(s as MultiMeshInstance3D).multimesh.set_instance_transform(0, at)
		else:
			s.transform = at
		s.visible = false
	# The states the park can be in at this preset. Shadow maps: two splits
	# (walk mode, and orbit view below Ultra) and four (orbit view on Ultra,
	# host.shadow_mode); none on Low. Outdoors the fog always has some sun scatter, day and night
	# (host.SUN_SCATTER_FLOOR); indoors there is no sun and no scatter. Each
	# with no warm-up light, the point light, the spot light and both.
	# The game cannot save compiled programs in the browser (only Chromium's
	# own cache helps, on later visits), so it compiles only the outdoor states with no extra light or both lights here; the
	# rest compile the first time play needs them (a one-off hitch).
	var browser := OS.has_feature("web")
	var maps: Array = [-1] if _level <= 0 else ([DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS] if _level >= 3 else [DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS])
	var skies: Array[Dictionary] = []
	for m in maps:
		skies.append({"sun": true, "map": m, "scatter": true})
	if not browser:
		skies.append({"sun": false, "map": -1, "scatter": false})
	for sky in skies:
		for lights in ([0, 3] if browser else [0, 1, 2, 3]):
			var st := sky.duplicate()
			st.omni = lights & 1 != 0
			st.spot = lights & 2 != 0
			_states.append(st)


## The preset's sun shadow level, as host._place_camera reads it.
func _shadow_setting(c: PackedFloat32Array) -> int:
	var sh_setting := int(c[62]) if c.size() > 62 else int(c[59])
	return clampi(sh_setting, 0, 3)


func _enter(i: int) -> void:
	_state = i
	_shown = 0
	_batch = 1
	var st: Dictionary = _states[i]
	_sun.visible = st.sun
	_sun.shadow_enabled = st.map >= 0
	if st.map >= 0:
		_sun.directional_shadow_mode = st.map
		var walking: bool = _level >= 3 and st.map == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_sun.directional_shadow_max_distance = ([50.0, 50.0, 70.0, 90.0] if walking else [110.0, 110.0, 170.0, 260.0])[_level]
	# host._light: at least SUN_SCATTER_FLOOR outdoors, 0 indoors.
	_env.fog_sun_scatter = 0.22 if st.scatter else 0.0
	_omni.visible = st.omni
	_spot.visible = st.spot


## Shows the next batch of specks alone: each compiles its variants once.
func _show() -> void:
	var upto := mini(_specks.size(), _shown + _batch)
	_last_batch = upto - _shown
	for i in _specks.size():
		_specks[i].visible = i >= _shown and i < upto
	_shown = upto
