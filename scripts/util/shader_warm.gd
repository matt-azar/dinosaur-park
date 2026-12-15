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
## skipped. Its shader used to compile the first time one took off. They also
## draw one goat, one pig, one vulture and one fish
## (`Livestock.present_for_compile`, `present_fish`): those meshes stay at
## zero instances until something is close, so the first one used to compile
## in the middle of a shot.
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
		_present()
		if DisplayServer.get_name() == "headless" or sun == null or not sun.shadow_enabled:
			return
		_shadows = true
		var walking: bool = _main.rig != null and _main.rig.walking()
		if walking:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if Settings.shadows >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	elif _shadows and _frame == 2:
		# This frame draws the specks with the shadow mode play actually uses.
		# The livestock draw already cleared them, so they go back up.
		_main._apply_shadows()
		_present()
	else:
		Flight.stow_after_compile()
		Livestock.stow_after_compile()
		stow_fish()
		queue_free()


func _present() -> void:
	Flight.present_for_compile(_main)
	Livestock.present_for_compile(_main)
	present_fish(_main)


## One fish in front of the camera. `Fishery` only draws them within 80 m and
## only from low down, so the high warm-up view never compiles
## `shaders/fish.gdshader`. Left alone when fish are already in the picture.
static var _fish: Array = []

static func present_fish(main: Node) -> void:
	if DisplayServer.get_name() == "headless" or Game.fishery == null:
		return
	var mmi: MultiMeshInstance3D = Game.fishery._mm
	if mmi == null or mmi.multimesh == null:
		return
	var cam := main.get_viewport().get_camera_3d()
	if cam == null and main.get("rig") != null and main.rig != null:
		cam = main.rig.camera
	if cam == null:
		return
	stow_fish()
	var mm := mmi.multimesh
	var shown := mm.visible_instance_count
	if shown < 0:
		shown = mm.instance_count
	if shown > 0:
		return
	var count := mm.instance_count
	var at := cam.global_position - cam.global_transform.basis.z * 8.0
	# The fish box only covers the water (about 100 m of height). A strategy
	# camera sits above that, and a speck left outside the box is culled, so
	# the shader would not compile. Grow the box for this one frame.
	var box := mmi.custom_aabb
	var local_at := mmi.to_local(at)
	_fish.append([mm, count, mm.visible_instance_count, mmi, box])
	mmi.custom_aabb = box.expand(local_at - Vector3.ONE).expand(local_at + Vector3.ONE)
	if count < 1:
		mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), at))
	mm.set_instance_color(0, Color.WHITE)
	mm.set_instance_custom_data(0, Color(0.4, 0.3, 0.0, 0.0))
	mm.visible_instance_count = 1


static func stow_fish() -> void:
	for row: Array in _fish:
		var mm: MultiMesh = row[0]
		if row.size() >= 5 and is_instance_valid(row[3]):
			(row[3] as MultiMeshInstance3D).custom_aabb = row[4]
		if mm == null:
			continue
		var count := maxi(int(row[1]), 1)
		if mm.instance_count == count and mm.visible_instance_count == 1:
			mm.instance_count = int(row[1])
			mm.visible_instance_count = int(row[2])
	_fish.clear()
