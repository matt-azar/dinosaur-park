extends SceneTree
# Pictures of the owner model: godot --path . --script tools/people/owner_look.gd -- CLIP[,TIME] OUT.png [YAW]
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var clip := args[0].split(",")
	var root := Node3D.new()
	get_root().add_child(root)
	var scene: PackedScene = load("res://assets/people/owner.glb")
	var model := scene.instantiate()
	root.add_child(model)
	var yaw := float(args[2]) if args.size() > 2 else 0.6
	model.rotation.y = yaw
	if OS.get_environment("OWNER_PLAIN") != "":
		var mi: MeshInstance3D = model.find_child("Owner", true, false)
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/people/owner_0.jpg")
		m.roughness = 1.0
		if OS.get_environment("OWNER_NEAREST") != "": m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		if OS.get_environment("OWNER_PLAIN") == "unshaded":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		if OS.get_environment("OWNER_PLAIN") == "uv":
			var sm := ShaderMaterial.new()
			sm.shader = Shader.new()
			sm.shader.code = "shader_type spatial; render_mode unshaded; void fragment(){ ALBEDO = vec3(UV, 0.0); }"
			mi.material_override = sm
	var ap: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	print("clips ", ap.get_animation_list())
	ap.play(clip[0])
	ap.seek(float(clip[1]) if clip.size() > 1 else 0.0, true)
	ap.pause()
	var cam := Camera3D.new()
	root.add_child(cam)
	var dist := float(args[3]) if args.size() > 3 else 2.4
	cam.position = Vector3(0, 1.0, dist)
	cam.transform = Transform3D(Basis.looking_at(Vector3(0, 0.85, 0) - cam.position), cam.position)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0)
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(1, 0, 0) if OS.get_environment("OWNER_RED") != "" else Color(0.55, 0.6, 0.65)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	root.add_child(env)
	var floor := MeshInstance3D.new()
	floor.mesh = PlaneMesh.new()
	floor.mesh.size = Vector2(6, 6)
	root.add_child(floor)
	for i in 8:
		await process_frame
	get_root().get_texture().get_image().save_png(args[1])
	quit()
