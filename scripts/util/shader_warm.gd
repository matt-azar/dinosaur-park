class_name ShaderWarm
extends Node
## Walk mode lights the park with another kind of sun shadow than the park
## view (`main._apply_shadows`: one unsplit shadow map instead of two or four
## splits), and the Compatibility renderer compiles each material's shader for
## each kind the first time it draws with it. So the first step into walk mode
## stalled one frame while every material in view compiled again: 4.5 s in the
## cloud's software rendering, the next time nothing (2026-12-13, found by the
## benchmark's walk shot). Now the park's first frames, drawn under the
## loading screen (`Loading.done`), draw once with the other kind as well:
## the first frame with it, the second as the settings say.
##
## The same frames draw one Quetzalcoatlus glide in front of the camera
## (`Flight.present_for_compile`), on Low too, where the shadow flip is
## skipped. Its shader used to compile the first time one took off.
##
##   add_child(ShaderWarm.new(main))   # main.gd, right after Loading.done()

var _main: Node
var _frame := 0
var _shadows := false


func _init(main_node: Node) -> void:
	_main = main_node
	name = "ShaderWarm"


func _process(_delta: float) -> void:
	var sun: DirectionalLight3D = _main.sun
	_frame += 1
	if _frame == 1:
		Flight.present_for_compile(_main)
		if DisplayServer.get_name() == "headless" or sun == null or not sun.shadow_enabled:
			return
		_shadows = true
		var walking: bool = _main.rig != null and _main.rig.walking()
		if walking:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if Settings.shadows >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	elif _shadows and _frame == 2:
		# This frame draws the glide with the shadow mode play actually uses.
		_main._apply_shadows()
	else:
		Flight.stow_after_compile()
		queue_free()
