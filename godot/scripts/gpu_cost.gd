class_name GpuCost
extends RefCounted
## `--gpucost`: what each part of the picture costs the GPU, on the player's
## own machine and park (2026-12-20, Matt's Intel UHD laptop ran Medium at
## 17-18 fps in the map view, GPU-bound, and nothing said which part).
##
## Once a park is open and has settled, the probe holds the view where it is
## (keep hands off the mouse and keys), turns vsync and the frame cap off and
## measures the frame and Godot's GPU timer with everything drawn, then with
## one part taken away at a time, and once more with everything to show the
## drift. Each phase lets SETTLE frames pass and averages MEASURE frames
## (`--gpucost_frames N` sets MEASURE, for software rendering).
## Lines start with `[gpucost]`; the last one is a one-line summary. Then
## vsync and the frame cap are put back and the game carries on, or quits
## with `--gpucost quit`.

var SETTLE := 60
var MEASURE := 120
const START_AFTER_S := 6.0

## name, what is taken away
const PHASES: Array = [
	["all", "nothing"],
	["sun_shadow", "the sun's shadows"],
	["ground", "the ground"],
	["grass", "grass and ground cover"],
	["water", "water"],
	["models_opaque", "solid models (buildings, animals, people, rocks)"],
	["models_cutout", "cut-out models (tree crowns, leaves, fences' mesh)"],
	["far_trees", "far tree pictures"],
	["sky", "the sky dome"],
	["overlay", "map overlays"],
	["half_res", "half the 3D resolution (how much is per pixel)"],
	["everything", "every 3D part (what is left: clear, tone map, UI)"],
	["all_again", "nothing (drift check)"],
]

var host_node: Node
var quit_after := false
var _phase := -1
var _frame := 0
var _waited := 0.0
var _gpu := 0.0
var _wall := 0.0
var _draws := 0
var _tris := 0
var _last_us := 0
var _results := {}
var _done := false
var _vsync := DisplayServer.VSYNC_ENABLED
var _max_fps := 0


func setup(node: Node, arg: String) -> void:
	host_node = node
	quit_after = arg == "quit"
	if node.args.has("gpucost_frames"):
		MEASURE = maxi(10, int(node.args.gpucost_frames))
		SETTLE = maxi(5, MEASURE / 4)


func is_done() -> bool:
	return _done


## Called every frame after the host has placed this frame's drawing.
func step(delta: float, at_title: bool) -> void:
	if _done:
		return
	if _phase < 0:
		if at_title:
			_waited = 0.0
			return
		_waited += delta
		if _waited < START_AFTER_S:
			return
		_vsync = DisplayServer.window_get_vsync_mode() if DisplayServer.get_name() != "headless" else DisplayServer.VSYNC_DISABLED
		_max_fps = Engine.max_fps
		if DisplayServer.get_name() != "headless":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		RenderingServer.viewport_set_measure_render_time(host_node._viewport().get_viewport_rid(), true)
		var vp: Viewport = host_node._viewport()
		var size := vp.get_visible_rect().size
		print("[gpucost] start: %s, window %dx%d, 3D scale %.3f, MSAA %d, glow %s, %d+%d frames a phase" % [
			RenderingServer.get_video_adapter_name(), int(size.x), int(size.y), vp.scaling_3d_scale,
			vp.msaa_3d, host_node.env.glow_enabled, SETTLE, MEASURE])
		_begin(0)
	_apply(PHASES[_phase][0])
	var now := Time.get_ticks_usec()
	var wall := (now - _last_us) / 1000.0
	_last_us = now
	_frame += 1
	if _frame <= SETTLE:
		return
	var vp_rid: RID = host_node._viewport().get_viewport_rid()
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	_wall += wall
	_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_tris += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	if _frame < SETTLE + MEASURE:
		return
	var name: String = PHASES[_phase][0]
	var r := {gpu = _gpu / MEASURE, wall = _wall / MEASURE, draws = _draws / MEASURE, tris = _tris / MEASURE}
	_results[name] = r
	var base: Dictionary = _results.get("all", r)
	print("[gpucost] %-14s gpu %6.1f ms (%+6.1f)  frame %6.1f ms (%+6.1f)  %4d draws  %7d triangles   without %s" % [
		name, r.gpu, r.gpu - base.gpu, r.wall, r.wall - base.wall, r.draws, r.tris, PHASES[_phase][1]])
	if _phase + 1 < PHASES.size():
		_begin(_phase + 1)
	else:
		_finish()


func _begin(i: int) -> void:
	_restore()
	_phase = i
	_frame = 0
	_gpu = 0.0
	_wall = 0.0
	_draws = 0
	_tris = 0
	_last_us = Time.get_ticks_usec()


## Takes one part away for this frame, after the host placed its drawing.
## The host sets chunk and overlay visibility only on change, so _restore
## asks it to set them all again.
func _apply(name: String) -> void:
	var h := host_node
	var everything := name == "everything"
	if name == "sun_shadow" or everything:
		h.sun.shadow_enabled = false
	if name == "ground" or everything:
		for node: MeshInstance3D in h.terrain_chunks:
			node.visible = false
	if name == "grass" or everything:
		for node: MeshInstance3D in h.cover_chunks:
			node.visible = false
	if name == "water" or everything:
		for node: MeshInstance3D in h.water_chunks:
			node.visible = false
	if name == "models_opaque" or name == "models_cutout" or everything:
		var want_cutout := name == "models_cutout"
		for key in h.slots:
			var slot: Dictionary = h.slots[key]
			var mat: ShaderMaterial = slot.get("mat")
			var cutout: bool = mat != null and mat.shader == h.cutout_shader
			if everything or cutout == want_cutout:
				h.hide_slot(slot)
	if (name == "far_trees" or everything) and h.far_tree_inst != null:
		h.far_tree_inst.visible = false
	if (name == "sky" or everything) and h.sky_dome != null:
		h.sky_dome.visible = false
	if (name == "overlay" or everything) and h.world_overlay != null:
		h.world_overlay.visible = false
	if name == "half_res":
		h._viewport().scaling_3d_scale = 0.5


## Puts back what the last phase took away that the host does not set again
## every frame.
func _restore() -> void:
	var h := host_node
	if h.shadow_level > 0 and not h.args.has("own-shadow"):
		h.sun.shadow_enabled = true
	if h.sky_dome != null:
		h.sky_dome.visible = true
	if h.world_overlay != null:
		h.world_overlay.visible = true
	h.terrain_vis_mode = -1
	h.cover_boxes_dirty = true
	h.host.overlay_dirty()


func _finish() -> void:
	_restore()
	_done = true
	var base: Dictionary = _results.get("all", {gpu = 0.0, wall = 0.0})
	var parts := PackedStringArray()
	for p in PHASES:
		var name: String = p[0]
		if name.begins_with("all") or name == "everything" or name == "half_res" or not _results.has(name):
			continue
		parts.append("%s %.1f" % [name, base.gpu - _results[name].gpu])
	print("[gpucost] summary: all %.1f ms gpu, %.1f ms frame; saved by taking away: %s; half res saves %.1f; left with no 3D %.1f; drift %+.1f" % [
		base.gpu, base.wall, ", ".join(parts),
		base.gpu - _results.get("half_res", base).gpu, _results.get("everything", base).gpu,
		_results.get("all_again", base).gpu - base.gpu])
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(_vsync)
	Engine.max_fps = _max_fps
	if quit_after:
		host_node.get_tree().quit(0)
