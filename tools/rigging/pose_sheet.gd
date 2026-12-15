extends SubViewport
## Optional pictures from check_hunt. Keep just the best sample per column,
## then replay its local bone transforms without stepping the animal again.
const TILE := Vector2i(480, 360)
const STAGES := ["Stalk", "Rush", "Open", "Close", "Pull", "Feed"]
# Two points along the lower rim in the installed meshes' rest coordinates.
# Snap to real vertices so reordering on import does not change the probes.
const LIPS := {
	"raptor": [Vector3(3.43, 2.32, 2.39), Vector3(3.43, 2.32, 2.55)],
	"theropod": [Vector3(-0.06, 2.08, 3.87), Vector3(0.16, 2.08, 3.87)],
	"crocodilian": [Vector3(-0.29, 1.51, 4.86), Vector3(0.28, 1.51, 4.86)],
	"tyrannosaur": [Vector3(-0.17, 3.81, 5.84), Vector3(0.22, 3.81, 5.84)],
	"spinosaur": [Vector3(-0.12, 3.88, 5.69), Vector3(0.16, 3.88, 5.69)],
	"pterosaur": [Vector3(-0.04, 3.20, 4.13), Vector3(0.05, 3.20, 4.13)],
}

var samples := {}
var camera := Camera3D.new()
var title := Label.new()
var dots := Control.new()
var points := PackedVector3Array()


func _ready() -> void:
	size = TILE
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("d7dfdc")
	add_child(camera)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, 45, 0)
	add_child(light)
	add_child(title)
	title.position = Vector2(12, 6)
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color("142f32"))
	add_child(dots)
	dots.draw.connect(_mark)


func _mark() -> void:
	for point in points:
		var at := camera.unproject_position(point)
		dots.draw_circle(at, 5, Color.BLACK)
		dots.draw_circle(at, 3, Color.YELLOW)


func sample(a: DinoModel, stage: String, frame: int, score := 0.0) -> void:
	if samples.has(stage) and samples[stage].score >= score:
		return
	var pose: Array[Transform3D] = []
	for b in a._skel.get_bone_count():
		pose.append(a._skel.get_bone_pose(b))
	samples[stage] = {"sign": signf(a._jaw_open), "score": score, "frame": frame, "pose": pose}


func _tile(sheet: Image, col: int, row: int, center: Vector3, height: float) -> void:
	camera.size = height
	camera.look_at_from_position(center + (Vector3.BACK if row == 2 else Vector3.RIGHT) * 30, center)
	title.visible = row == 0
	dots.visible = row != 0
	dots.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var tile := get_texture().get_image()
	tile.convert(sheet.get_format())
	sheet.blit_rect(tile, Rect2i(Vector2i.ZERO, TILE), Vector2i(col, row) * TILE)


func save(a: DinoModel, data: Dictionary, path: String) -> bool:
	var model: String = data.model
	if not LIPS.has(model) or samples.size() != STAGES.size():
		push_error("Missing lip landmarks or hunting samples for " + model)
		return false
	var mesh := a.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var rest: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var indices: Array[int] = []
	for target: Vector3 in LIPS[model]:
		var best := -1
		var distance := 0.1
		for i in rest.size():
			var delta := target.distance_to(rest[i])
			if delta < distance:
				best = i
				distance = delta
		if best < 0 or indices.has(best):
			push_error("Check lower lip landmarks for " + model)
			return false
		indices.append(best)
	var bounds := mesh.mesh.get_aabb()
	var sk := a._skel
	var head := sk.get_bone_global_rest(a._head).origin
	var reach := head.distance_to(rest[indices[0]]) * a._size
	var sheet := Image.create_empty(TILE.x * STAGES.size(), TILE.y * 3, false, Image.FORMAT_RGB8)
	for col in STAGES.size():
		var stage: String = STAGES[col]
		var pose: Array[Transform3D] = samples[stage].pose
		for b in pose.size():
			sk.set_bone_pose(b, pose[b])
		var skull := sk.global_transform * sk.get_bone_global_pose(a._head)
		var to_rest := sk.get_bone_global_rest(a._head) * skull.affine_inverse()
		var skin: PackedVector3Array = HitTest._skinned(a)[0]
		points.clear()
		var travel := 0.0
		for i in indices:
			points.append(skin[i])
			travel += (to_rest * skin[i]).distance_to(rest[i]) * a._size / indices.size()
		var rotation := sk.get_bone_pose_rotation(a._jaw)
		var angle := rad_to_deg(rotation.angle_to(a._rest_rot[a._jaw])) * float(samples[stage].sign)
		title.text = "%s   /   %s   ·   f%d\nJaw %+.1f°     Lip %.1f mm" % [
			data.name, stage, samples[stage].frame, angle, travel * 1000]
		print("POSE ", title.text.replace("\n", "  "))
		var center := skull.origin.lerp((points[0] + points[1]) * 0.5, 0.5)
		var height := maxf(bounds.size.z * 0.95, bounds.size.y * 1.55) * a._size
		await _tile(sheet, col, 0, sk.global_transform * bounds.get_center() + Vector3.UP * height * 0.08, height)
		await _tile(sheet, col, 1, center, reach * 1.65)
		await _tile(sheet, col, 2, center, reach * 1.65)
	if sheet.save_png(path) != OK:
		push_error("Cannot write " + path)
		return false
	return true
