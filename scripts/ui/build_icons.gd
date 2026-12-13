class_name BuildIcons
## Pictures for the build menu (2026-12-12, from the UI review Matt approved):
## each building, entrance, tree, rock, fence, dinosaur and farm animal the menu
## offers is photographed once from its own model and kept as a small PNG in
## `assets/icons/build/`. Nothing is drawn while the game runs: `texture(id)`
## only loads the picture. The tools that shape the ground (raise, paths, roads
## and so on) have no model and draw a glyph in code (`BuildGlyph`).
##
## Baking: `--demo --bakeicons` on screen (it needs a renderer, so not headless):
##     env -u WAYLAND_DISPLAY xvfb-run -a -s "-screen 0 1280x720x24" godot --path . \
##         --display-driver x11 --rendering-driver opengl3 -- --demo --bakeicons [--only=ID,ID]
## then `godot --headless --path . --import`. A new building, species or
## livestock kind needs a run of it: `--icontest` fails while one is missing.

const DIR := "res://assets/icons/build/"
const SIZE := 128          # the stored picture, pixels a side
const RENDER := 256        # drawn at this size and scaled down, for smooth edges
const YAW := 0.62          # the camera's turn from the model's front (+Z), radians
const PITCH := 0.5         # and its look down

static var _cache := {}


## The picture's name for a menu entry, "" for a tool drawn as a glyph.
static func icon_id(tool: String, arg: String) -> String:
	match tool:
		"building":
			return arg
		"entrance":
			return "entrance"
		"tree":
			return "tree_giant" if arg == "giant" else "tree"
		"rock":
			return "rock"
		"fence":
			return "fence_high" if arg == "high" else "fence"
		"dino":
			return "dino_" + arg
		"stock":
			return "stock_" + arg
		"bollard":
			return "bollard"
		"gate":
			return "gate"
	return String(BuildGlyph.IDS.get(tool, ""))


## The baked picture, or null if it has not been baked.
static func texture(id: String) -> Texture2D:
	if id.is_empty():
		return null
	if not _cache.has(id):
		var path := DIR + id + ".png"
		_cache[id] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[id]


## Every picture the menus can ask for, park and reserve.
static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for g: String in BuildGlyph.IDS.values():
		ids.append(g)
	ids.append_array(["entrance", "tree", "tree_giant", "rock", "fence", "fence_high", "bollard", "gate"])
	for key: String in Game.BUILDINGS:
		if not Game.BUILDINGS[key].get("hidden", false) and not ids.has(key):
			ids.append(key)
	for sp: String in Game.SPECIES:
		ids.append("dino_" + sp)
	for kind: String in Livestock.KINDS:
		ids.append("stock_" + kind)
	return ids


## The ids with no picture yet.
static func missing() -> Array[String]:
	var out: Array[String] = []
	for id in all_ids():
		if not ResourceLoader.exists(DIR + id + ".png"):
			out.append(id)
	return out


# --- Baking -------------------------------------------------------------------

## Photographs every subject (or `only`) and writes the PNGs. Awaits frames.
static func bake(host: Node, only: Array = []) -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var vp := SubViewport.new()
	vp.size = Vector2i(RENDER, RENDER)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.95, 0.55, 0.0)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.current = true
	vp.add_child(cam)
	var made := 0
	for id in all_ids():
		if not only.is_empty() and not only.has(id):
			continue
		if id.begins_with("g_"):
			await _bake_glyph(host, id)
			made += 1
			continue
		var subject := _subject(id)
		if subject == null:
			print("ICON skipped ", id)
			continue
		vp.add_child(subject)
		_frame(cam, subject)
		sun.shadow_enabled = not id.begins_with("dino_")
		for _i in 4:
			await host.get_tree().process_frame
		var img := vp.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		img.save_png(ProjectSettings.globalize_path(DIR + id + ".png"))
		subject.queue_free()
		await host.get_tree().process_frame
		made += 1
		print("ICON ", id)
	vp.queue_free()
	return made


## Draws a tool's glyph (BuildGlyph) at twice the size and scales it down.
static func _bake_glyph(host: Node, id: String) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE * 2, SIZE * 2)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var g := BuildGlyph.new()
	g.kind = id
	g.scale = Vector2(2, 2)
	vp.add_child(g)
	host.add_child(vp)
	for _i in 3:
		await host.get_tree().process_frame
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	img.save_png(ProjectSettings.globalize_path(DIR + id + ".png"))
	vp.queue_free()
	print("ICON ", id)


## Aims an orthographic camera from the front-right, above, and fits the
## subject's points (its corners for a skinned model) to the picture.
static func _frame(cam: Camera3D, subject: Node3D) -> void:
	var dir := Vector3(sin(YAW) * cos(PITCH), sin(PITCH), cos(YAW) * cos(PITCH))
	var basis := Basis.looking_at(-dir, Vector3.UP)
	var pts := _points(subject)
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for p in pts:
		var q := basis.inverse() * p
		lo = lo.min(q)
		hi = hi.max(q)
	var mid := basis * ((lo + hi) * 0.5)
	var span := maxf(hi.x - lo.x, hi.y - lo.y)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(0.5, span * 1.1)
	var depth := maxf(1.0, hi.z - lo.z)
	cam.transform = Transform3D(basis, mid + dir * (depth + 10.0))
	cam.near = 1.0
	cam.far = depth * 2.0 + 20.0


## Points spanning what is drawn: mesh vertices (a few thousand at most; a
## dinosaur's in its modeled stance, which is close to how it stands).
static func _points(n: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for gi in n.find_children("*", "GeometryInstance3D", true, false):
		var g := gi as GeometryInstance3D
		var xf := n.global_transform.affine_inverse() * g.global_transform
		var mesh: Mesh = null
		if g is MeshInstance3D:
			mesh = (g as MeshInstance3D).mesh
		elif g is MultiMeshInstance3D:
			var mm := (g as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			xf = xf * mm.get_instance_transform(0)
		if mesh is ArrayMesh:
			for si in mesh.get_surface_count():
				var verts: PackedVector3Array = (mesh as ArrayMesh).surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
				var step := maxi(1, verts.size() / 4000)
				for i in range(0, verts.size(), step):
					out.append(xf * verts[i])
		else:
			var b := g.get_aabb()
			for i in 8:
				out.append(xf * b.get_endpoint(i))
	return out


static func _mesh_node(mesh: Mesh, xf := Transform3D()) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = xf
	return mi


## A node holding what the picture shows, at the origin.
static func _subject(id: String) -> Node3D:
	var root := Node3D.new()
	if id.begins_with("dino_"):
		var sp := id.substr(5)
		var data: Dictionary = Game.SPECIES[sp]
		var model := DinoModel.new()
		root.add_child(model)
		model.build(sp, data, 0)
		model.set_size(float(data["scale"]))
		model.rotation.y = YAW + 0.8   # three-quarters to the camera: a long tail foreshortens
		for _i in 40:
			model.animate(0.05, 0.0, false, 0.0, false)
		return root
	if id.begins_with("stock_"):
		var mesh: ArrayMesh = load("res://assets/environment/%s.res" % id.substr(6))
		if mesh == null:
			return null
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D(Basis(Vector3.UP, YAW + 0.8), Vector3.ZERO))
		mm.set_instance_color(0, Color.WHITE)
		mm.set_instance_custom_data(0, Color(0, 0, 0, 0))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		root.add_child(mmi)
		return root
	match id:
		"tree":
			root.add_child(_mesh_node(ParkArt.mesh("conifer_a")))
			return root
		"tree_giant":
			root.add_child(_mesh_node(ParkArt.mesh("giant_a")))
			return root
		"rock":
			var mb := MeshBuilder.new()
			mb.mat = Tex.S_STONE
			Rocks.add(mb, Rocks.code(0, 5), Vector2i(3, 7), Vector3.ZERO)
			Rocks.add(mb, Rocks.code(0, 2), Vector2i(9, 2), Vector3(-2.2, 0, 1.4))
			root.add_child(_mesh_node(mb.commit()))
			return root
		"bollard":
			# A row of three across a path.
			for i in 3:
				root.add_child(_mesh_node(Bollards.post_mesh(), Transform3D(Basis(), Vector3((i - 1) * 1.1, 0, 0))))
			return root
		"fence", "fence_high":
			root.add_child(_mesh_node(_fence(id == "fence_high")))
			return root
		"gate":
			# Two leaves meeting in the middle, as a built gate stands closed.
			var leaf := Gates.leaf_mesh("gate_slide")
			for i in 2:
				root.add_child(_mesh_node(leaf, Transform3D(Basis.from_scale(Vector3(1.03, 1.2, 1.0)), Vector3((i - 0.5) * 1.98, 0, 0))))
			return root
		"entrance":
			id = "entrance"
	if not Game.BUILDINGS.has(id):
		return null
	var b := Building.new()
	b.type = id
	b.data = Game.BUILDINGS[id]
	b.food_theme = VenueDesign.resolve(VenueDesign.DEFAULT)
	var mesh := b.shared_model()
	b.free()
	root.add_child(_mesh_node(mesh))
	if Game.BUILDINGS[id].has("balloon"):
		Balloon._build_meshes()
		var box := mesh.get_aabb()
		root.add_child(_mesh_node(Balloon._mesh, Transform3D(Basis.from_scale(Vector3.ONE * 0.75), Vector3(box.get_center().x, box.end.y, box.get_center().z))))
	return root


## Two sections of fence meeting at a corner, the park's own parts.
static func _fence(high: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var pts: Array[Vector3] = [Vector3(-4, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, -4)]
	var w := 0.4 if high else 0.26
	var h := 5.9 if high else 3.2
	for p in pts:
		mb.mat = Tex.S_CONCRETE
		mb.add_box(Transform3D(Basis(), p + Vector3(0, 0.04, 0)), Vector3(w + 0.16, 0.28, w + 0.16), Color(0.7, 0.68, 0.64), MeshBuilder.NO_BOTTOM)
		mb.add_art("high_post" if high else "fence_post", Transform3D(Basis.from_scale(Vector3(w, h, w)), p))
	for i in 2:
		var a := pts[i]
		var b := pts[i + 1]
		var span := b - a
		var bottom := 0.58 if high else 0.6
		var height := 4.4 if high else 2.05
		var depth := 0.2 if high else 0.14
		if high:
			mb.mat = Tex.S_CONCRETE
			mb.add_beam(a + Vector3(0, 0.05, 0), b + Vector3(0, 0.05, 0), 0.5, 0.9, Color(0.7, 0.68, 0.64))
		var basis := Basis(span, Vector3.UP * height, span.cross(Vector3.UP).normalized() * depth)
		mb.add_art("high_panel" if high else "fence_panel", Transform3D(basis, (a + b) * 0.5 + Vector3.UP * bottom))
	return mb.commit()
